# Bundled executables: one file per program

Every frontend (`pascal`, `clike`, `rea`, `aether`, `exsh`) can write a
program as a single executable that runs without the source and without
PSCAL installed:

```sh
pascal --bundle hello.pas -o hello
./hello first "second arg"

exsh --bundle deploy.sh -o deploy
./deploy --dry-run
```

`-o` is optional; without it the output is the source's name minus its
extension (`hello.pas` gives `hello`), written in the working directory.
`--bundle` compiles the program and does not run it. Options that only
shape a run (`--deny`, `--fx-record`, `--vm-trace-head`, `-O0`'s VM side)
are not stored: a bundle always runs with the defaults.

`--bundle` involves no C compiler. The output is a byte-for-byte copy of the
frontend that wrote it, followed by the program's compiled bytecode and a
short trailer. When a frontend starts, it looks for that trailer at the end
of its own executable. If it is there, the frontend runs the bundled program
and reads no options of its own: every word on the command line, `--help`
and `-v` included, goes to the program (`ParamStr`, `args()`, `$1`...).

In an exsh bundle `$0` and `BASH_SOURCE` give the path the bundle was
started by, where a source run gives the script's path. `$BASH` is the
bundle as well: there is no separate shell to call. A script that starts its
shell again (`"$BASH" -c '...'`, `exec "$BASH" other.sh`) starts the
bundle, which runs the same script from its beginning, again and again. Call
`exsh` or `sh` by name for that. Other scripts, with or without a `#!` line,
run as usual when they are called by their path or read with `source`.

A run-time error from a Rea or Aether bundle starts with the source's file
name and line (`prog.aether:3: ...`), as a run from source does. The bundle
keeps only the name, not the directories it was built in.

## `--build`: the program translated to C inside

`--build` writes the same kind of file, with one more part: the program
translated to C and compiled into a shared library, as `--native` does
(see "Speed" in the README). The executable runs that library instead of
the bytecode, with no C compiler needed where it runs.

```sh
pascal --build nbody.pas -o nbody
./nbody 1000000
```

- A C compiler is needed where it is built (`$PSCAL_CC`, else `$CC`, else
  `cc`). Desktop only, like `--native`.
- The library is built against the frontend that writes the file, so the
  two always match. At its first run the library is written to
  `~/.pscal/native_cache` under the hash of its bytes and loaded from
  there.
- `-O0` is not supported yet; use `--bundle` for an unoptimized program.

## Distribution, not protection

A bundle is a way to hand someone a program as one file. It does not hide
the program:

- The bytecode keeps every string literal, every routine, type and field
  name, and the line numbers runtime errors report. `strings ./hello` shows
  most of it, and the PSB3 format is documented in the VM manual.
- An exsh bundle also carries the script's text, verbatim. The shell needs
  it at run time for what bash does after a command it abandons part way
  (`${x?}` and the like) and for a syntax error late in a script, so the
  whole script is readable in the file.
- The source path the program was compiled from can appear in runtime error
  messages.

Do not put secrets in a program because it is bundled.

## What a bundle depends on

- **The same platform.** A bundle is the frontend binary, so it runs where
  that binary runs: same OS, same CPU architecture, and the same shared
  libraries (SDL, libcurl, SQLite and libgit2 when the build links them
  dynamically). Bundle with a build made for the machines you ship to.
- **Nothing from PSCAL's install.** Pascal units, Rea and Aether imports
  and CLike imports are compiled into the bytecode when the bundle is
  written, so no `lib/` directory is read when it runs. Data files the
  program opens at run time are its own business, as always.
- **Its own frontend version.** The bytecode is tied to the VM it was
  compiled for, and a bundle carries that VM, so the two always match.
  Rebuild bundles after upgrading PSCAL to pick up fixes.

The trailer records which frontend wrote the bundle and a hash of the
bytecode; a bundle that was truncated or edited is refused with a message
rather than run.

## macOS code signing

Appending data leaves the frontend's existing signature in place but no
longer valid under strict checks: `codesign --verify` reports "main
executable failed strict validation", and `codesign -f -s` refuses to
re-sign the file for the same reason (the bytes after the Mach-O image are
not covered by any segment). The bundle still runs, here and on another Mac
it is copied to without a quarantine flag (scp, rsync, tar), because the
signed code pages are unchanged. A file downloaded through a browser carries
the quarantine flag and Gatekeeper blocks it; remove the flag with
`xattr -d com.apple.quarantine ./hello`. A bundle cannot be notarized.

## Not on iOS

The iOS app never writes or runs an executable of its own, so there is no
bundle support in it: `--bundle` reports that it is unavailable, and the
app's frontends never look for a trailer.

## Format

For tools that want to read a bundle (`pscal-core/src/core/bundle.c` has
the reference reader and writer):

```
[ frontend executable ]
[ PSB3 container: the program's bytecode, pre-link, no META section ]
[ program text (exsh only) ]
[ the source's file name, no directory ]
[ trailer, 64 bytes, little-endian ]
    u64 chunk_offset      from the start of the file
    u64 chunk_length
    u64 source_offset     0, with source_length 0, when there is no text
    u64 source_length
    u64 payload_hash      FNV-1a 64 over the bytecode, the text, the name
    u32 frontend_kind     1 pascal, 2 rea, 3 aether, 4 clike, 5 exsh
    u32 trailer_version   1
    u32 trailer_size      64
    u32 name_length       the file name's (0 in bundles from before 2026-12-14)
    u8  magic[8]          "PSCALBDL"
```

A `--build` file has the shared library after the file name, and a 96-byte
trailer, version 2: these 32 bytes, then the 64 above with
`trailer_version` 2 and `trailer_size` 96, and `payload_hash` also covering
the library.

```
    u64 native_offset
    u64 native_length
    u64 reserved[2]       0
```

The PSB3 container is the same one `clike --emit-bytecode` writes for
`pscalvm`, so `tail -c +<chunk_offset+1> ./hello | head -c <chunk_length>`
extracts a file `pscalvm` can run.
