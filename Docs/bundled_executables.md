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

No C compiler is involved. The output is a byte-for-byte copy of the
frontend that wrote it, followed by the program's compiled bytecode and a
short trailer. When a frontend starts, it looks for that trailer at the end
of its own executable. If it is there, the frontend runs the bundled program
and reads no options of its own: every word on the command line, `--help`
and `-v` included, goes to the program (`ParamStr`, `args()`, `$1`...).

In an exsh bundle `$0` and `BASH_SOURCE` give the path the bundle was
started by, where a source run gives the script's path. A
bundled script has no separate interpreter to call, so one that starts its
shell again with another script (the shell found through
`ps -o args= -p $$`, say) gets the bundle back, which runs itself. Call
`exsh` by name for that.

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

## What cannot be bundled yet

A program whose compiled constants include a record value cannot be
written to bytecode at all yet, so `--bundle` refuses it and names the type
("the program has a RECORD value (a constant) that bytecode files cannot
hold yet"). In Pascal that is any call passing a non-empty `array of const`
to a routine of the program's or a unit's (`procedure Log(const Args: array
of const)` called as `Log([x])`): the compiler pools TVarRec records for it.
The same programs also miss the bytecode cache on every run and cannot be
written with `--emit-bytecode`.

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
[ trailer, 64 bytes, little-endian ]
    u64 chunk_offset      from the start of the file
    u64 chunk_length
    u64 source_offset     0, with source_length 0, when there is no text
    u64 source_length
    u64 payload_hash      FNV-1a 64 over the bytecode, then the text
    u32 frontend_kind     1 pascal, 2 rea, 3 aether, 4 clike, 5 exsh
    u32 trailer_version   1
    u32 trailer_size      64
    u32 reserved          0
    u8  magic[8]          "PSCALBDL"
```

The PSB3 container is the same one `clike --emit-bytecode` writes for
`pscalvm`, so `tail -c +<chunk_offset+1> ./hello | head -c <chunk_length>`
extracts a file `pscalvm` can run.
