# App Review notes

The block below goes into App Store Connect's review notes field as it stands:
plain ASCII, under its 4,000-character limit. The model is AOK-Workstation's
notes, approved on 2026-11-29. Not sent.

Check before every submission, since Apple can test these claims: no `MAP_JIT`,
`PROT_EXEC` or `VM_PROT_EXECUTE` in our code (none on 2026-12-22), no JIT
entitlement, no `dlopen` of anything but system libraries (the plugin loader and
`--native` are compiled out on iOS), no connection the app makes by itself, and
`ios/Tools/check_app_bundle.sh` passes on the archived app.

```
Thank you for reviewing PSCAL.

1. WHAT THIS APP IS

PSCAL is an environment for learning to program on iPhone and iPad. It has compilers for four languages (Pascal, CLike, Rea and Aether), a virtual machine that runs what they compile, a Unix-style shell with its everyday commands, text editors, over 200 example programs with source, and a windowed Workspace. No account or demo login is needed. The app opens at a shell prompt.

To try it, type:
  ls Examples/pascal/base
  pascal Examples/pascal/base/hello
  micro Examples/pascal/base/hello
The last one opens the program in an editor: every example can be read, changed and run again.

2. CODE (2.5.2)

- All of the app's own code is in the signed binary: the compilers, the virtual machine, the shell and its commands. Nothing is downloaded, loaded or linked at runtime, and there is no package manager or catalogue of add-ons.
- Programs are compiled to bytecode, which the virtual machine reads as data and carries out with routines already in the binary. It never generates machine code. The app requests no executable memory: no MAP_JIT and no JIT entitlement.
- A user can write a program, or bring one in with the Files app, git or curl, as in any programming app. Such a program runs inside the virtual machine or the shell. It cannot add to or change the app's features.

3. BACKGROUND MODES

Both are used only on the user's initiative:
- Location: asked for only when a program reads /dev/location, and stopped when it ends. To see it, type: cat /dev/location
- Audio: the Workspace's music player keeps playing when the app is not in front. To see it, open the Workspace and choose Music.

4. ACCOUNTS INSIDE THE SHELL

The shell has users, including root, with su and sudo. They exist only inside the app, to teach how a Unix system works. They give no access to iOS or to anything outside the app's own container.

5. NETWORK

The app makes no connection by itself. ssh, curl, git and rsync connect to the hosts the user names. The Workspace's browser shows only the user's own pages: local files, and servers on the device (localhost). It cannot open websites; links to them go to Safari.

6. PRIVACY

The app collects nothing and contains no analytics, advertising or tracking code.

7. ENCRYPTION

The app includes OpenSSL and OpenSSH, so it uses standard encryption beyond what iOS provides. It is not offered in France.
```

## What a reviewer is likely to try

Run through this on the build being submitted, on an iPhone and an iPad.

| Action | Expected |
|---|---|
| First launch | A shell prompt, no questions |
| The three commands in section 1 | A listing, the program's output, the editor |
| `cat /dev/location` | The iOS prompt with our wording, then coordinates; ^C stops it |
| `sudo`, `su` | Work inside the app only |
| Workspace, Music, then the Home Screen | Sound goes on |
| An SDL example | Draws, takes touches, closes |
| Settings, About, Licences | A list of 13; each opens |
| Workspace, Browser: type `example.com` | Safari opens; the browser never shows a website |
| Airplane mode | Everything but the network commands works |

Apple may ask for a video of the two background modes. Have one ready.
