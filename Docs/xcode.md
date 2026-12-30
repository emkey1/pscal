# Working on the command-line programs in Xcode

CMake makes the Xcode project:

```sh
cmake -G Xcode -S . -B build/xcode
open build/xcode/pscal.xcodeproj
```

Choose the scheme of the program to build (`pascal`, `clike`, `rea`, `aether`, `exsh`, `pscalvm` and so on). In
Edit Scheme, Run, Arguments, give it a program to run, and set breakpoints as usual. The options are the same as in
any other build, such as `-DSDL=ON` ([README.md](../README.md)). After a source file was added, run the first line
again. The programs land in `build/xcode/bin/Debug`, or in the folder of the configuration that the scheme names.

This is for the programs of a terminal. The iPhone, iPad and Mac apps have a project of their own:
[ios_build.md](ios_build.md).

`xcode/Pscal.xcodeproj` and the script that made it, `tools/generate_xcodeproj.py`, are from before the languages moved
to repositories of their own (2026). They name files that aren't there any more and don't build.
