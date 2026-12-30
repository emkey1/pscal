# Building the iOS, iPadOS and Mac apps

Both apps come from one Xcode project, `ios/PSCAL.xcodeproj`:

| Scheme | App | Runs on |
| --- | --- | --- |
| `PscalApp` | iPhone and iPad | iOS and iPadOS 15.6 or later |
| `PscalMac` | Mac | macOS 13 or later |

The VM, the languages, the shell and its tools, and the libraries they need are C code.
CMake builds them into static libraries, and Xcode builds the Swift part and links
everything into one program: the apps start no other. [`ios/README.md`](../ios/README.md)
says what is where in that part and how the apps are tested.

## What you need

- Xcode, with the SDK of the platform you build for.
- CMake, Ninja and Go, which builds the editor `micro`: `brew install cmake ninja go`.
- The submodules: `git submodule update --init --recursive`.
- curl's source, which isn't in the repository. CMake looks for it in
  `third-party/curl-8.24.0`; the step "Fetch bundled libcurl source" in
  `.github/workflows/ci.yml` has the address and the checksum.

SDL and OpenSSL are in `third-party/`.

## Building

Open the project in Xcode, choose a scheme and a destination, and press Run. Or, in a
terminal, for the simulator and for this Mac:

```sh
xcodebuild -project ios/PSCAL.xcodeproj -scheme PscalApp -configuration Release \
    -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' \
    -derivedDataPath build/DerivedData-ios build
xcodebuild -project ios/PSCAL.xcodeproj -scheme PscalMac -configuration Debug \
    -destination 'generic/platform=macOS' \
    -derivedDataPath build/DerivedData-mac CODE_SIGN_IDENTITY=- build
```

A build phase calls `ios/Tools/ensure_static_libs.sh` every time, so a change in the C code
is in the next build without another step. The first build takes long, because OpenSSL, curl
and SDL are built, too.

To build only the libraries, as CI does before it calls Xcode:

```sh
SDK_NAME=iphonesimulator CONFIGURATION=Release bash ios/Tools/ensure_static_libs.sh
```

`SDK_NAME` is `iphonesimulator`, `iphoneos` or `macosx`. The script picks the preset in
`CMakePresets.json` that belongs to it (`ios-simulator-release`, `ios-device-debug`,
`macos-app-release` and so on), builds in `build/<preset>`, and stops with a message when a
library or one of the entry points that the apps need is missing.

## The libraries

| Library | Entry point | What it is |
| --- | --- | --- |
| `libpscal_core_static.a` | | The VM, the compiler, the runtime and the tools; the others need it. |
| `libpscal_exsh_static.a` | `exsh_main` | The shell, which every tab runs. |
| `libpscal_pascal_static.a` | `pascal_main` | Pascal |
| `libpscal_clike_static.a` | `clike_main` | CLike |
| `libpscal_clike_repl_static.a` | `clike_repl_main` | CLike's prompt |
| `libpscal_rea_static.a` | `rea_main` | Rea |
| `libpscal_aether_static.a` | `aether_main` | Aether |
| `libpscal_dascal_static.a` | `dascal_main` | Pascal with debug output; only with `-DBUILD_DASCAL=ON` |
| `libpscal_vm_static.a` | `pscalvm_main` | Runs a bytecode file |
| `libpscal_pscald_static.a` | `pscald_main` | Shows a bytecode file |
| `libpscal_pscalasm_static.a` | `pscalasm_main` | The assembler |
| `libpscal_json2bc_static.a` | `pscaljson2bc_main` | Compiles a syntax tree in JSON |

The entry points take `argc` and `argv` as a program does and return its exit status. In the
libraries the usual `main` is left out (`PSCAL_NO_CLI_ENTRYPOINTS`). Another program can use
them the same way: configure with `-DPSCAL_BUILD_STATIC_LIBS=ON`.

## What the app carries

- The examples, the pages that `ios/AppDocs/README.md` links to, `etc/`, `lib/`, the fonts
  and Tiny are copied into the bundle by scripts in `ios/Tools` (`bundle_docs.sh`,
  `bundle_examples.sh`, `bundle_tiny_assets.sh`, `bundle_mac_resources.sh`).
- When a new build starts for the first time, `RuntimeAssetInstaller.swift` puts them where
  the shell sees them: `~/Examples`, `~/Docs`, `/etc`, `/bin` and `/fonts`. The libraries of
  the languages are read from the bundle, and `PASCAL_LIB_DIR`, `CLIKE_LIB_DIR` and
  `REA_LIB_DIR` say where.
- An update keeps what its owner did. `.examples.version` beside the folder names the build
  that last wrote it, and `.examples.shipped` has the SHA-256 of each file the app put
  there. A file that is still as shipped gets the new build's copy, or goes if the build
  dropped it, and one that was changed or added stays. `ios/Tools/asset_upgrade_check.py`
  checks this without a simulator.

`bash ios/Tools/check_app_bundle.sh PATH/PSCAL.app` looks at a finished app for what App
Review and the licences ask for: the privacy manifest, every licence text, no second program,
and no page in `Docs` that its index doesn't list.

## Looking for a mistake

These settings are environment variables. In Xcode they go into the scheme (Edit Scheme, Run,
Arguments).

- `PSCALI_PTY_OUTPUT_LOG=1` writes what programs print to `/var/log/pscal_runtime.log` as
  well. It slows the terminal down, so it is off by default.
- `PSCALI_IO_DEBUG=1`, `PSCALI_VPROC_DEBUG=1` and `PSCALI_SSH_DEBUG=1` log what the terminal,
  the virtual processes and ssh do, in Xcode's console and the system's log.
- `PSCALI_EDITOR_WINDOW_MODE=window` or `inline` sets where the editor opens when it hasn't
  been chosen in the app's settings yet.

`nextvi` and `micro` have rules of their own, which are in
[ios_micro_nextvi_integration_contract.md](ios_micro_nextvi_integration_contract.md).
