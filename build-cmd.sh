#!/usr/bin/env bash

cd "$(dirname "$0")"

# turn on verbose debugging output for parabuild logs.
exec 4>&1; export BASH_XTRACEFD=4; set -x

# make errors fatal
set -e

# complain about unset env variables
set -u

if [ -z "${AUTOBUILD:-}" ] ; then
    echo "AUTOBUILD not set; run this via 'autobuild build'" >&2
    exit 1
fi

if [ "$OSTYPE" = "cygwin" ] ; then
    autobuild="$(cygpath -u $AUTOBUILD)"
else
    autobuild="$AUTOBUILD"
fi

top="$(pwd)"
stage="$(pwd)/stage"

# Upstream source to build. GLTF_VALIDATOR_REF may be a commit SHA, a tag or
# a branch name; override either value from the environment to build
# something else, e.g.
#   GLTF_VALIDATOR_REF=main autobuild build
GLTF_VALIDATOR_REPO="${GLTF_VALIDATOR_REPO:-https://github.com/KhronosGroup/glTF-Validator.git}"
# Default: upstream tag 2.0.0-dev.3.10, pinned by commit because tags can move.
# Keep in sync with the default in .github/workflows/build.yaml.
GLTF_VALIDATOR_REF="${GLTF_VALIDATOR_REF:-bcd52cc4ba5f333b2999a58f67cc05ddf28b4fb1}"
GLTF_VALIDATOR_DIR="$top/glTF-Validator"

# Dart executable to use. Must be a Dart 2.x SDK (2.12 - 2.19): the validator
# declares 'sdk: >=2.11.99 <3.0.0' and is not null safe, so Dart 3 refuses to
# build it. Upstream CI uses 2.19.6. Point DART at a specific SDK if the dart
# on PATH is the wrong version, e.g. DART=/opt/dart-2.19.6/bin/dart
DART="${DART:-dart}"

# load autobuild provided shell functions and variables
source_environment_tempfile="$stage/source_environment.sh"
"$autobuild" source_environment > "$source_environment_tempfile"
. "$source_environment_tempfile"

build=${AUTOBUILD_BUILD_ID:=0}

# Convert a path for consumption by native (non-cygwin/msys) Windows tools
# such as dart.exe. No-op elsewhere.
native_path() {
    case "$AUTOBUILD_PLATFORM" in
        windows*)
            if command -v cygpath >/dev/null 2>&1 ; then
                cygpath -m "$1"
                return
            fi
        ;;
    esac
    echo "$1"
}

# Verify the Dart SDK before spending time fetching anything.
if ! command -v "$DART" >/dev/null 2>&1 ; then
    echo "Dart SDK not found ('$DART'). Install Dart 2.19.x or set DART." >&2
    exit 1
fi
# 'dart --version' writes to stderr on some 2.x releases
dart_version="$("$DART" --version 2>&1 | sed -n 's/^Dart SDK version: \([0-9][0-9.]*\).*/\1/p')"
case "$dart_version" in
    2.1[2-9].*)
    ;;
    *)
        echo "Unsupported Dart SDK version '$dart_version'; glTF-Validator needs 2.12 - 2.19 (2.19.6 recommended)." >&2
        exit 1
    ;;
esac

# Fetch the requested ref. Fetching by name works for branches, tags and (on
# GitHub) full commit SHAs, so a shallow fetch is all we need.
if [ ! -d "$GLTF_VALIDATOR_DIR/.git" ] ; then
    rm -rf "$GLTF_VALIDATOR_DIR"
    mkdir -p "$GLTF_VALIDATOR_DIR"
    # init from inside the directory: native Windows git does not understand
    # msys-style paths such as /d/a/...
    (cd "$GLTF_VALIDATOR_DIR" && git init -q)
fi
pushd "$GLTF_VALIDATOR_DIR"
git remote remove origin 2>/dev/null || true
git remote add origin "$GLTF_VALIDATOR_REPO"
git fetch --depth 1 origin "$GLTF_VALIDATOR_REF"
git checkout -q --force --detach FETCH_HEAD
git clean -q -fdx
GLTF_VALIDATOR_SHA="$(git rev-parse --short=10 HEAD)"
popd

# Version is upstream's pubspec version plus the commit we actually built.
pubspec_version="$(sed -n 's/^version:[[:space:]]*\([^[:space:]]*\).*/\1/p' "$GLTF_VALIDATOR_DIR/pubspec.yaml")"
GLTF_VALIDATOR_VERSION="${pubspec_version:-0.0.0}-g$GLTF_VALIDATOR_SHA"

# prepare the staging dirs
mkdir -p "$stage/LICENSES"
mkdir -p "$stage/bin"

case "$AUTOBUILD_PLATFORM" in
    windows*)
        exe_name="gltf_validator.exe"
    ;;
    *)
        exe_name="gltf_validator"
    ;;
esac

# Dart AOT compiles for the host OS/arch only, so each platform builds itself.
pushd "$GLTF_VALIDATOR_DIR"
"$DART" pub get
"$DART" compile exe bin/gltf_validator.dart -o "$(native_path "$stage/bin/$exe_name")"
popd

case "$AUTOBUILD_PLATFORM" in
    darwin*)
        # Note: the binary is host-arch only (arm64 on Apple Silicon runners).
        pushd "$stage/bin"
        if [[ -z "${build_secrets_checkout:-}" ]]
        then
            echo '$build_secrets_checkout not set; skipping codesign' >&2
        else
            CONFIG_FILE="$build_secrets_checkout/code-signing-osx/config.sh"
            if [[ ! -f "$CONFIG_FILE" ]]; then
                echo "No config file found; skipping codesign."
            else
                source $CONFIG_FILE
                codesign --force --timestamp --sign "$APPLE_SIGNATURE" "$exe_name"
            fi
        fi
        popd
    ;;
esac

# Smoke test (after any signing): a minimal valid asset must pass and an
# invalid one must fail. (--help exits non-zero, so it is no use here.)
# Relative file names avoid path translation for native Windows binaries.
smoke_dir="$(mktemp -d)"
pushd "$smoke_dir"
echo '{"asset":{"version":"2.0"}}' > valid.gltf
echo '{"asset":{}}' > invalid.gltf
"$stage/bin/$exe_name" --stdout valid.gltf > /dev/null
if "$stage/bin/$exe_name" --stdout invalid.gltf > /dev/null ; then
    echo "gltf_validator accepted an invalid asset" >&2
    exit 1
fi
popd
rm -rf "$smoke_dir"

echo "$GLTF_VALIDATOR_VERSION.$build" > "$stage/VERSION.txt"
cp "$GLTF_VALIDATOR_DIR/LICENSE" "$stage/LICENSES/gltf_validator.txt"
cp "$GLTF_VALIDATOR_DIR/NOTICES" "$stage/LICENSES/gltf_validator_NOTICES.txt"
