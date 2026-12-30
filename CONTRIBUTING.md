# Contributing

Thanks for your interest in PSCAL. This page says where the code is, how to build and test it, and how a change gets in.

## Where the code lives

This repository is a thin umbrella. The virtual machine and the languages are repositories of their own, here as git
submodules: `components/pscal-core`, `components/pascal`, `components/clike`, `components/rea`, `components/aether`,
`components/exsh`, and `src/smallclue` for the tools of the apps' shell. What is in this repository itself is the build,
the tests over all languages, the library units in `lib`, the documentation in `Docs` and the iOS and Mac apps in `ios`.

```sh
git clone --recurse-submodules https://github.com/emkey1/pscal.git
```

The build compiles the submodules' files as they stand, so you can edit `components/rea` and build again without any
step in between.

## Building

```sh
cmake -S . -B build [-DSDL=ON]
cmake --build build --parallel
```

The programs land in `build/bin`. `-DSDL=ON` adds the graphics and sound routines. The [README](README.md) has the
packages that each system needs, and [Docs/ios_build.md](Docs/ios_build.md) says how to build the apps.

## Testing

```sh
ctest --test-dir build --parallel 8 --output-on-failure
```

runs every suite, and `-R rea` those with `rea` in their names. A fix comes with a test that fails without it. Most
languages have a table for that, where a test takes a few lines: `components/pascal/tests/programs.txt`,
`components/clike/tests/c_programs.txt`, `components/rea/tests/one_liners.txt`. In exsh a test is a script in
`components/exsh/tests/tests`, and most of them are compared with bash.

A new suite needs a line in `CMakeLists.txt` (`pscal_add_suite`): CI runs that list.

`Tests/docs/run.py` checks that the files, folders and headings which the documentation names are there. If you change
what a program does, change what its manual says in the same commit.

[AGENTS.md](AGENTS.md) has more on the tests: the slow ones, those for the apps, and which to run after which change.

## Sending a change

- `main` is the branch to start from and the one to send pull requests to. CI builds on Linux and macOS, runs the
  suites, compiles the examples and builds the apps for every pull request.
- A change to a language or to the VM goes to that component's own repository. The umbrella records which commit of each
  component it uses, so a second, small change here takes the new one in. If a change needs two components, give the
  branch the same name in both: the CI of each then takes the other's.
- `lib/pascal`, `lib/rea` and `lib/clike` are copied into the languages' own repositories by
  `tools/sync_frontend_units.sh`. Run it after a change to a unit; CI compares the copies.
- Releases are tags on `main`. Their notes are the `RELEASE_NOTES_*.md` files.

## Style

- C11, four spaces, braces on the same line, camelCase for functions, capitals for macros.
- Keep a change small and about one thing.
- Add no new warnings.

## Environment variables

- `CLIKE_LIB_DIR`: where CLike looks for imported modules.
- `PASCAL_LIB_DIR`: where Pascal looks for units (`.pl`).
- `REA_IMPORT_PATH`: where Rea looks for modules, with `:` between the folders.
- `SDL_VIDEODRIVER`, `SDL_AUDIODRIVER`: `dummy` for a run without a screen or sound.
- `RUN_SDL=1`: also run the tests that open windows.
- `RUN_NET_TESTS=1`: also run the tests that need a network.

Thank you for contributing!
