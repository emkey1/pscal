# The iOS, iPadOS and Mac apps

This folder has the part of the apps that is written in Swift and Objective-C, the scripts
that build and pack them, and their tests. How to build them is in
[Docs/ios_build.md](../Docs/ios_build.md).

```
ios/
  PSCAL.xcodeproj         the project; its schemes are PscalApp (iPhone, iPad) and PscalMac
  Sources/App/            what both apps share: the tabs, the terminal page, Workspace, the Code
                          Explorer, the settings, and what is copied to ~ at the first start
  Sources/Mac/            the Mac app's windows, menus and keys
  Sources/Bridge/         PSCALRuntime.mm, which starts the shell and passes input, output and
                          the window's size between Swift and C
  Tools/                  the build's scripts, app_smoke_test.py, workspace_test.py
  MacTests/, KeyTests/    tests that work the Mac app, or type at the app's prompt
  UITests/                the Workspace tests that Xcode runs
  AppDocs/                the index of the documents that ship in the app
  AppStore/               the texts for the App Store
```

A tab is one shell. Swift makes a session (`ShellRuntimeSession.swift`), `PSCALRuntime.mm`
starts `exsh_main` on a thread of its own with a pseudo-terminal, and the terminal page
(`Sources/App/TerminalWeb`) draws what arrives there. Every command a shell starts runs in the
app as well, because an iPhone or iPad lets no app start another program:
[Docs/vproc_pty_overview.md](../Docs/vproc_pty_overview.md) says how. The languages, `pscalvm`,
`pscald`, `pscalasm`, `pscaljson2bc` and all of SmallCLUE's tools are commands of that shell.

## In-App Command Test
**Run this on a Release simulator build before any TestFlight upload.** CI does it, too,
for every change that touches the apps. The suites for the computer don't replace it: code
can be badly broken in the app with all of them green.

```sh
xcodebuild -project ios/PSCAL.xcodeproj -scheme PscalApp -configuration Release \
    -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' \
    -derivedDataPath build/DerivedData-ios-sim CODE_SIGNING_ALLOWED=NO build
ios/Tools/app_smoke_test.py
```

`app_smoke_test.py` runs about 1400 commands inside the app and compares their output:
applets, pipelines, redirections, absolute paths, subshells and background groups,
every language in sequence and in pipelines, programs reading a file or pipe, scripts, Tiny and local `rsync`.
The `net_` rows run `curl`, `wget`, `git` and Aether's `http_request` against a web server the script
itself runs on the Mac (HTTP, HTTPS under a certificate made for the run, and a repository over git's
smart HTTP), so they need no other host. It drives no UI. It installs the app fresh, makes
`~/.exshrc` in the app's container run the commands, and reads their result files
from the host. When it finishes it uninstalls the app and shuts down any simulator
it booted.

With `--platform mac` it runs the same commands in the Mac app (scheme `PscalMac`) on this
Mac, in a folder made for the run. Someone has to be logged in at the screen.
`MacTests/run.sh` works the Mac app's keyboard, mouse, menus and windows; with `--sandbox`, those of
a build made with `PSCAL_MAC_HOST_SHELL=NO`, which is the Mac App Store's.
`Tools/release_mac.sh` makes both Mac apps for release.

`KeyTests/keys.sh` types at the app's real prompt instead, for what only keys can show:
lines typed while a program reads, Ctrl-C, Ctrl-D. See `KeyTests/README.md`.

It takes the newest Release simulator build and a shut-down iPad or iPhone simulator
that does not have the app. Use `--app` and `--device <udid or name>` to choose.

It exits 0 on a clean run. It exits 1 on an unexpected result or a new crash report,
or if the app dies or stops making progress, and prints each of them. It exits 2 if
the run could not be set up. Failures listed under Known Issues in the release notes
are marked as expected in `KNOWN` in the script. Keep that table in step with the
notes of the release you are building.

To look into a failure:

- `--only a,b` runs just those tests (`--list` prints the names).
- `--probe <test or command>` gives each command a launch of its own, so a crash
  points at the command that caused it.
- `--bisect <test>` finds which earlier test makes a test fail.
- `--keep` leaves the app installed and the simulator booted, and `-v` prints the
  known failures too.
