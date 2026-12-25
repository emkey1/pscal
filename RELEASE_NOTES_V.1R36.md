# PSCAL V.1R36 Release Notes

Base: `V.1R35`

Status: released 2026-12-25 (GitHub release and TestFlight build 37, version 0.1); validated at umbrella `c879ea430`. TestFlight build 37 is this release stamped version 0.1 so it goes to testers without a new beta review; the project says 1.35, the version the App Store submission will use. A build 36 stamped 1.35 was uploaded first and is not for testers.

## Highlights
- **HTTPS certificate pins are enforced.** This was build 35's Known Issue. A request whose `pin_sha256` doesn't match now fails, and every TLS option is applied to every request.
- **libgit2 2.0.0**, upstream's release, replaces 2.0.0-rc.1. It brings bounds fixes in NTLM, the smart protocol, chunk lengths and hashsig, and refuses control characters in URLs.
- **Terminal fixes in the iOS app.** A program's output stays on a short page. A terminal is no longer blank after Workspace. A terminal question is answered once.
- **Ready for the App Store.** The app ships its licences, with a Licences screen. It also has a privacy manifest and a privacy policy, and the Workspace browser opens only local pages. Its version for the store is 1.35.
- **`--explore=FILE` and `--step`** in Pascal, CLike, Rea and Aether (on the Mac and Linux): what a compile did and what a run does, step by step, as JSON.

## Fixed in the iOS app
- `curl -s URL | head -1` no longer hangs the app. When `head` ended, the threads curl had started were cancelled while one held a lock that curl's cleanup then waited for. A killed program's helper threads now stay until its own thread has unwound.
- A short program's output is no longer scrolled out of a low terminal page. Shrinking the terminal no longer drops text that sits above blank rows.
- A terminal is no longer blank, with a grid two rows short, after coming back from Workspace.
- A program that asks for the cursor's place or the terminal's kind gets one answer. The second answer used to be read as typing.
- `vi` no longer runs its last command again when the terminal is resized (a `p` pasted twice), and a resize no longer ends an insert.
- A session that ends right after it writes no longer loses its last output.
- `ssh -i key host` looks for the key where it was typed, not in the home directory. A relative `UserKnownHostsFile` is made there too.
- A file in a mounted folder opens by its whole path (`cat ~/m/file`). `umount` finds a long mount point, and `-o ro` holds, for root too.
- A Workspace window dragged slowly keeps up with the finger.

## New in the iOS app
- **Licences**, under About in the terminal settings. Builds up to 35 shipped no licence files: a later copy step deleted them.
- **Privacy**: a privacy manifest (nothing collected) and a link to the privacy policy under About.
- **The Workspace browser opens your own pages**: files and servers on the device (`localhost`, `127.x.x.x`, `::1`). Every other web address opens in Safari. Unrestricted web access would rate the app 16+.
- The Pascal, CLike, Rea and exsh guides are in `~/Docs`, beside Aether's. Only the user pages ship now, not the project's plans and notes.
- The app's name on the store is PSCAL, and its version for the store is 1.35. TestFlight builds stay 0.1 until the submission.
- A 15 MB compressed executable that nothing ran is gone from the app.

## Every language
- **HTTP:** `pin_sha256` is enforced, so a wrong pin fails with error 4 (SSL). `HttpRequest` honours `tls_min`, `tls_max` and `ciphers`, and a `tls_max` no longer cancels the `tls_min`. `HttpRequestAsyncToFile` keeps the session's pin, TLS options, proxy login and `resolve_add`. `alpn` can be turned off. If libcurl can't apply a pin, a limit or a cipher list, the request is not made.
- **`--explore=FILE`** (Pascal, CLike, Rea, Aether) writes the tokens, the trees with lines and columns, the bytecode and the runs the VM fuses at load, as JSON.
- **`--step` and `--step-from`** run a program one instruction at a time and print its state as JSON. It costs nothing when off.
- Neither option is in the iOS app.

## CLike
- An escaped quote no longer ends a string: `"a \"b\" c"` was a parse error.
- `if`, `for`, `while`, `return` and expression statements are placed on the line where they start, so a run-time error names the right line.

## Aether
`aether --version` prints `2026-12-17-3 (1.22-dev)`. The language is the same as 1.21: the label is Aether's development label after the 1.21 tag. `--explore` now records the tokens as the parser gets them.

## Documentation
- The documentation describes the faster VM (fused instructions, fast paths, builtins resolved at load), translation to C (`--native`, `--build`) and the options every frontend shares.
- The VM manual counts 106 opcodes plus 43 fused ones. The pscal-core VM overview no longer describes the retired name-addressed global opcodes.

## Third-party updates
- libgit2 2.0.0, was 2.0.0-rc.1 plus upstream fixes to 2026-12-07.
- OpenSSH is 10.6p2, still the latest portable release. OpenSSL 4.1.1, curl 8.24.0, SDL2 2.32.10, SDL2_image 2.8.12, SDL2_mixer 2.8.2 and SDL2_ttf 2.24.0 are each upstream's latest.

## Validation
Run on umbrella `c879ea430` on macOS (Xcode 27.2), with the iOS 27.2 simulators:
- Host build and the core, library and scope suites pass. The only core failures are the reference bash 5.3 crashing on scripts with no `#!` on that Mac (bash_parity_export_big, exec_program, call_stack, export_script); each passes when run alone.
- The iOS host tests pass, statics and vproc checks included. bash_parity_own_group failed once under load and passed 6 of 6 alone.
- The iOS static libraries and the simulator app build.
- `app_smoke_test.py` on a Release simulator build: 19 iPad passes, 1369 of 1369 each, no crash reports. More iPad and iPhone passes were still running at release.
- libgit2 2.0.0 against the old copy: the git test suites give the same results on both (one remote case fails on both because of the system git).
- The archive is built on the release Mac with Xcode 27.3.
- The Mac menu fix (`facc82bc2`, `6c93a3fc0`) landed after validation. It changes only the Mac app, nothing in the iOS app.
- CI passed on the same commit.

## Known Issues
- An SDL program makes iOS itself log `Unbalanced calls to begin/end appearance transitions` into the tab it was started from. This is UIKit noise only.
- `scp`'s password prompt against a real server is untested.
- This build's validation ran on iOS 27 simulators only. The device and iOS 26 runs that build 35 had were not repeated, because the Mac that runs them was offline.
