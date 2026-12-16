# 3p-KhronosGroup-glTF-Validator

Autobuild package for the [Khronos glTF Validator][upstream], a command-line
tool that checks glTF 2.0 assets (`.gltf` / `.glb`) against the glTF
specification and its ratified extensions. It is packaged for use by the
Second Life viewer and simulator.

`build-cmd.sh` fetches the validator source at a pinned upstream release commit
and compiles a standalone native executable with `dart compile exe`. Each
platform builds on its own OS, so no Dart runtime is needed to run the result.

## Package contents

| Platform  | Files |
|-----------|-------|
| windows64 | `bin/gltf_validator.exe` |
| darwin64  | `bin/gltf_validator` |
| linux64   | `bin/gltf_validator` |
| all       | `LICENSES/gltf_validator.txt`, `LICENSES/gltf_validator_NOTICES.txt` |

Package versions look like `2.0.0-dev.3.10-gbcd52cc4ba.<build>`: the upstream
`pubspec.yaml` version, the upstream commit that was built, and the autobuild
build ID.

## Building locally

### Requirements

* [autobuild](https://github.com/secondlife/autobuild)
* git
* **Dart SDK 2.19.x** (2.19.6 recommended, matching upstream CI).
  The validator predates null safety (`sdk: '>=2.11.99 <3.0.0'`), so
  **Dart 3 cannot build it**; the build script checks the version and stops
  with an error if it is wrong. Either put Dart 2.19 on `PATH` or point the
  script at it with `DART=/path/to/dart-sdk/bin/dart`.
  * macOS: `brew install dart-lang/dart/dart@2.19`
  * Windows / Linux: download 2.19.6 from the
    [Dart SDK archive](https://dart.dev/get-dart/archive)
* Windows only: run autobuild from Git Bash or Cygwin.

### Build and package

```sh
autobuild build -A 64
autobuild package -A 64
```

The build finishes with a smoke test: the new binary must accept a minimal
valid glTF and reject an invalid one, so a successful build means a working
executable.

## Choosing the upstream revision

The default repository and revision are set near the top of `build-cmd.sh`
(`GLTF_VALIDATOR_REPO` / `GLTF_VALIDATOR_REF`). Either can be overridden
from the environment for one-off builds:

```sh
GLTF_VALIDATOR_REF=main autobuild build -A 64            # branch
GLTF_VALIDATOR_REF=2.0.0-dev.3.8 autobuild build -A 64   # tag
GLTF_VALIDATOR_REF=<full commit sha> autobuild build -A 64
GLTF_VALIDATOR_REPO=https://github.com/<you>/glTF-Validator.git autobuild build -A 64
```

The default is currently commit `bcd52cc4ba5f333b2999a58f67cc05ddf28b4fb1`,
the upstream tag `2.0.0-dev.3.10`. To move the package to a new upstream
release, change the default `GLTF_VALIDATOR_REF` in **both** `build-cmd.sh`
and `.github/workflows/build.yaml` (two places), build and test locally, and
commit. Pin the release's full commit SHA rather than its tag or a branch:
tags can be moved upstream, so only a SHA makes builds reproducible. Upstream
source is fetched shallowly into `glTF-Validator/`, which is git-ignored and
reused between builds.

## CI and releases

`.github/workflows/build.yaml` builds on `windows-2022`, `macos-15` and
`ubuntu-22.04` on every push, installing Dart 2.19.6 with
`secondlife-3p/setup-dart`. The workflow passes the upstream revision to
`build-cmd.sh` through the `GLTF_VALIDATOR_REF` environment variable; it can
also be run manually from the Actions tab ("Run workflow") with a different
tag, branch or SHA. Pushing a tag that starts with `v` (e.g. `v1.0.0`)
also publishes a GitHub release with the packages from all three platforms.

The workflow is locked down: the token is read-only except in the `release`
job, which gets `contents: write`. Actions from `secondlife` and
`secondlife-3p` are trusted and referenced by tag or branch; third-party
actions (`actions/checkout`) are pinned to full commit SHAs, and Dependabot
proposes updates to those pins monthly. The Dart SDK cache is turned off
(`cache: false`): setup-dart restores a cached SDK without verifying it, and
downloading one SDK is cheap.

On macOS, the binary is codesigned when the build-secrets checkout is
available (`build_secrets_checkout`); otherwise signing is skipped.

## Known limitations

* **macOS binaries match the build machine's architecture only.** Dart 2.19
  cannot cross-compile, so the
  `macos-15` (Apple Silicon) runner produces an arm64-only
  binary that will not run on Intel Macs.
* Upstream must keep building with Dart 2.19. If it migrates to null safety /
  Dart 3, update the version check in `build-cmd.sh` and the `sdk` in the
  workflow.

## Using the validator

```sh
gltf_validator model.glb                 # writes model.glb.report.json
gltf_validator --stdout model.gltf       # JSON report to stdout
gltf_validator --all --messages dir/     # validate a directory, print all issues
```

The exit code is non-zero if any errors are found. Run
`gltf_validator --help` for all options (note that `--help` itself also exits
non-zero).

## License

The glTF Validator is Copyright The Khronos Group Inc. and licensed under the
Apache License 2.0; see `LICENSES/` in the package for the license and
third-party notices.

[upstream]: https://github.com/KhronosGroup/glTF-Validator
