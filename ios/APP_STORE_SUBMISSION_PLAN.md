# PSCAL on the App Store: submission plan

Status, 2026-12-22: the code fixes are done on branch `claude/app-store-fixes` (section
"Where it stands"); nothing has been sent to App Store Connect. The rest of this file is
the plan as written on 2026-12-17, with corrections marked.

This file is in `ios/`, not in `Docs/`, because the Xcode target used to copy the whole
top-level `Docs/` folder into the app bundle. Since 2026-12-22 the app ships only the pages
that `ios/AppDocs/README.md` links to. (It still copies `Examples/`, `lib/`, `etc/`, `fonts/`
and `Tests/libs` whole.)

What was checked, at umbrella `4b986c64`: `ios/PSCAL.xcodeproj/project.pbxproj`,
`ios/Sources/App/Info.plist`, the entitlements, `ios/Tools/embed_tool_runner.sh`,
`RuntimeAssetInstaller.swift`, the location provider in `PscalRuntimeBootstrap.swift`,
`CMakeLists.txt` (SDL options), `NOTICE`, and a source scan for required-reason APIs.
Apple's current requirements were checked on the web on the same day (sources at the
end). Where this plan relies on memory rather than a source, it says so.

---

## Where it stands, 2026-12-22

| Item | State |
|---|---|
| Hidden executable (`pscal_tool_runner.deflate`) | **Removed**, with its build phases and stager. Nothing ran it on any platform, Catalyst included |
| Licences | **Ship now**: 13 texts in `Docs/Licenses`, shown by a Licences screen and by `licenses`. They were copied before the Docs copy, whose `rsync --delete` removed them |
| Privacy manifest | **Added**. The APIs build 35's binary imports match what it declares |
| Uptime | **Fixed**: the Workspace monitor shows how long the app has been running |
| Info.plist | **Done**: `ITSAppUsesNonExemptEncryption` NO, purpose strings rewritten |
| Version 1.35, no "Designed for iPad" on Mac | **Set** |
| Release check | **Added**: `ios/Tools/check_app_bundle.sh PSCAL.app`, in CI too. Build 35 fails it on all four counts |
| Review notes, appeal, metadata | **Drafted** in `ios/AppStore/`, for the owner to edit |
| Store name | **PSCAL** (owner, 2026-12-22) |
| Privacy page | **Published** 2026-12-22 at `https://emkey1.github.io/pscal/privacy/` by `tools/publish_pages.sh`; run that after every change to the policy. The app links to it in the terminal settings, under About |
| Restricted fallback build | Designed in `ios/AppStore/appeal.md`, not built |
| Bundled `Docs/` | **Trimmed** to user pages, with the language guides, listed in `ios/AppDocs/README.md`; plans, specifications and internal notes stay in the repository |
| Screenshots | Not taken |
| `altool --validate-app` on the first 1.35 IPA | Not run; needs an archive |

Corrections to the plan below:

- **libgit2 does contain LGPL code:** LibXDiff, under LGPL 2.1. Its text is in libgit2's
  `COPYING`, which now ships, and since all of PSCAL's source is public anyone can relink
  the app with a changed copy, which is what the LGPL asks for.
- **No LGPL audio decoder is linked:** build 35's binary has no symbol or string of
  mpg123, FluidSynth, ModPlug or Timidity.
- **Roboto is under the SIL Open Font License**, not Apache 2.0. dvtm is not in the app.
- **`uptime` in the shell keeps reading `KERN_BOOTTIME`.** That `sysctl` is not on Apple's
  required-reason list; `systemUptime` is.
- **`etc/words`** is a list of about 3,100 common English words of unknown origin, in the
  repository since 2025-04. Low risk; replacing it with a public domain list would settle it.
- **AOK-Workstation 1.3 was approved on 2026-11-29**, two days after it was submitted. It
  was missing from all 27 EU countries until the account's trader status was declared on
  2026-11-30, which is per account, so PSCAL should only need checking (Q13).
- **Age rating:** the owner wants teens to be able to use PSCAL (2026-12-22). So the
  Workspace's browser shows only local files and servers on the device, and sends
  websites to Safari, and "unrestricted web access" is answered no. This replaces the
  16+ below. BlackJack and DiceGame have no betting, so "simulated gambling" is no.

---

## Owner's decisions, 2026-12-17

| # | Question | Decision |
|---|---|---|
| Q1 | Version | **1.35** |
| Q2 | Category | **Education** primary (Developer Tools secondary, proposed) |
| Q4 | Background location | **Keep it.** PSCAL is an education tool first; `/dev/location` stays as it is. AOK-Workstation ships the same feature (`location` mode, asked for only when a program opens `/dev/location`). |
| Q5 | Downloaded bytecode, and the review approach in general | **Follow AOK-Workstation's model**: `pscalvm` keeps running any bytecode; review notes explain it; an appeal text with a fallback build is written before submitting, not after (section 1.1). Support and privacy pages, the Licences screen and the metadata follow AOK's pattern too (section 5). |
| Q7 | Mac and Vision Pro | **No "Designed for iPad" on Mac, no Vision Pro.** Owner, 2026-12-17 (through the macOS plan session): a native Mac app comes later as a universal purchase on the same App Store record, free (`Docs/macos_app_plan.md`). For this submission: `SUPPORTS_MAC_DESIGNED_FOR_IPHONE_IPAD = NO` on the PSCALApp target, untick "iPhone and iPad Apps on Apple Silicon Macs" and Vision Pro in App Store Connect, and keep the bundle ID `com.pscal.PSCAL` unchanged so the Mac app can join the record. |
| Q8 | France | **Left out.** No ANSSI declaration. |
| Q9 | Encryption | **Standard algorithms only, as in any Linux distribution.** With France out, `ITSAppUsesNonExemptEncryption = NO`, which AOK-Workstation checked with Apple's validator (section 1.3). |
| Q11 | App Privacy | **Data Not Collected.** |
| Q12 | Price | **Free**, no in-app purchases. |

Still open: Q3 (the store name, explained in section 6), Q6 (where the support and
privacy pages live; AOK's model suggests `emkey1.github.io/PSCAL/...`), Q10 (age
rating; AOK answered the same questions and got 16+), Q13 (EU trader status) and
Q14 (curating the bundled `Docs/`).

### What AOK-Workstation already learned

AOK-Workstation (`~/git/ish-AOK`) went through this in November 2026 and was
submitted on 2026-11-27. Its `docs/app_store_assessment.md`,
`app_store_metadata.md`, `app_store_review_notes.md` and `app_store_appeal.md` are
the model to copy. The findings that carry over to PSCAL:

- **Encryption key:** `ITSAppUsesNonExemptEncryption = YES` without an
  `ITSEncryptionExportComplianceCode` is refused at upload (error 90592). With France
  out, `NO` passed `xcrun altool --validate-app`. If France is ever turned on, the key
  goes back to YES with the code.
- **BIS year-end report:** 15 CFR 740.17(e)(3) (read on eCFR 2026-11-26) limits the
  report to mass-market *components* and "executable software" in its narrow sense,
  not complete apps, so none is needed.
- **Age rating:** every content question "none", unrestricted web access "yes": 16+.
- **2.5.2:** Apple removed Open Minis (an agent with a shell on an iSH fork) around
  2026-11-28, citing executable code. AOK wrote its Resolution Center reply and Review
  Board appeal in advance, with a restricted fallback build ready to go. PSCAL should
  do the same (section 1.1).
- **Location docs:** AOK's audit found shipped documentation recommending location
  updates as a keep-alive, and removed it. PSCAL's `Docs/` has no such text today
  (checked); keep it that way.
- **Reviewer checklist:** a table of what a reviewer will try and what should happen,
  checked before submitting. Expect a request for a demo video of the location and
  background audio features.

---

## 0. Summary: what blocks a public release today

Must fix before the first submission (code or configuration):

1. **A compressed executable ships in the bundle.** `embed_tool_runner.sh` deflates
   `pscal_tool_runner` (a full Mach-O with every compiler, the VM and ssh/scp/sftp)
   into `PSCAL.app/pscal_tool_runner.deflate`: 12.6 MB in the build 34 IPA that went
   to TestFlight (39.2 MB in all). On iOS it is never run: the code only checks that it is present
   (`AppDiagnosticsView.toolRunnerCheck`). The script's own comment says the raw
   binary was removed because "App Store rejects extra binaries". A hidden,
   compressed executable is exactly what guidelines 2.3.1 (hidden features) and
   2.5.2 look for, and it is a third of the IPA. Drop it from iOS and iPadOS builds
   (keep it for Mac Catalyst, where it is staged and run) and change the diagnostics
   check to match.
2. **No privacy manifest.** There is no `PrivacyInfo.xcprivacy` in the app. The app
   and its libraries use required-reason APIs (file timestamps, disk space, boot
   time, UserDefaults; section 3.2). App Store Connect rejects an upload that uses
   these APIs without declared reasons.
3. **Device uptime has no approved reason.** The Workspace status applet shows
   `ProcessInfo.systemUptime`, and smallclue reads `KERN_BOOTTIME`. Apple's approved
   reasons for boot time cover measuring elapsed time and bug reports, not showing
   the device's uptime. Show the app's or session's uptime instead, or drop it.
4. **Location purpose strings.** Background location stays (owner, Q4), but the
   strings ("feed /dev/location with live updates") must say what the user gets,
   and the review notes must explain the feature (section 1.2).
5. **MARKETING_VERSION is 0.1.** Set it to 1.35 (Q1) before the archive.
6. **Export compliance key.** `ITSAppUsesNonExemptEncryption` is missing from
   Info.plist, so every build asks again. Set it to NO, with France left out of the
   storefronts (section 1.3).
7. **No third-party licences ship at all.** The build 34 IPA has no
   `Docs/Licenses` folder and no licence file anywhere in the bundle, although
   `embed_tool_runner.sh` is meant to copy ten of them. BSD, MIT, ISC, Apache and
   OpenSSL-style licences all require their notices to go with the binary. Section
   4.2 has the full list.

Owner-only items before "Ready for Sale": privacy policy and support URLs, the App
Privacy answers, the age rating questionnaire, the export compliance answers (and
France), the EU DSA trader status, the app's price and storefronts, screenshots
sign-off, the submission itself. See section 5.

The main review risk is guideline 2.5.2, and it is manageable: PSCAL has no package
manager, does not download code itself, has no JIT, and ships its compilers,
libraries and examples inside the binary. Comparable apps were approved on the same
basis. Section 1.1 has the argument and the one weak spot (running downloaded
bytecode).

---

## 1. App Review risks

### 1.1 Guideline 2.5.2: downloading and running code

What 2.5.2 says, in short: an app must be self-contained in its bundle, and may not
download, install or execute code that introduces or changes the app's features or
functionality. Educational apps designed to teach, develop, or let students test
executable code may, in limited circumstances, download code, as long as it is used
for nothing else and the source is fully viewable and editable by the user. (The
live guidelines were not quoted verbatim by any source found today. Read the current
text at <https://developer.apple.com/app-store/review/guidelines/#software-requirements>
before submitting.) Guideline 4.7 also allows software not embedded in the binary,
such as mini apps, game emulators and plug-ins, under its own conditions. PSCAL does
not need 4.7 and should not argue it.

What PSCAL does, from the code:

| Behaviour | Risk | Notes |
|---|---|---|
| Compiles and runs code the user types (Pascal, CLike, Rea, Aether, exsh scripts) | Low | The core of every approved coding app. The VM interprets bytecode; there is no JIT and no writable executable memory. |
| Compilers, the VM, `lib/` units and `Examples/` are all in the bundle | Low | Everything the app can do is in the reviewed binary. |
| No package manager, no plugin store, no automatic download | Low | `plugin_loader.c` compiles its `dlopen` path out on iOS (`PSCAL_TARGET_IOS`). No `pkg`/`apk` equivalent was found. |
| `curl`, `git`, `ssh`, `scp`, `sftp`, `rsync` let a user fetch source and run it | Low to medium | The same as a-Shell, iSH and Blink. The user does it on purpose, and the source can be opened in the bundled editors (micro, nextvi, MotePad), which meets the "viewable and editable" condition. |
| `pscalvm` runs a downloaded `.pbc` bytecode file; `pscaljson2bc` turns JSON into bytecode | **Medium** | The one place where code that cannot be viewed or edited can be fetched and run. Owner: keep it, as AOK-Workstation keeps running downloaded programs. The fallback build below covers it. |
| `pscal_tool_runner.deflate`, a compressed executable in the bundle | **High** | See section 0, item 1. Remove it from iOS builds. |
| `PSCALInterpose.c` rebinds libc symbols in the app's own image at run time (fishhook style) | Low | Common in App Store apps (fishhook is widely used) and uses no private API. Do not describe it in review notes as "interposition" of the system. |
| Mac Catalyst code `dlopen`s IOKit | None on iOS | Guarded by `TARGET_OS_OSX`; not compiled into the iOS app. |

How comparable apps got through (from public history and memory; check details
before quoting them to App Review):

- **iSH** (Alpine Linux in an x86 emulator): in 2020 Apple told iSH it would be
  removed under 2.5.2. iSH published its objection, and the app stayed. It now ships
  `apk` with a package mirror its developers run, and is listed 17+ under the old
  ratings. That is a much wider surface than PSCAL's.
- **a-Shell**: a local shell with Python, Lua, JavaScript, and C/C++ compiled to
  WebAssembly, plus `pkg` to download more WebAssembly commands. On the App Store
  for years.
- **Pythonista** and **Codea**: approved since 2012, when Apple at first restricted
  importing code into them; the restriction relaxed and the education clause in
  2.5.2 came later.
- **Swift Playgrounds**: Apple's own; downloads lessons and runs Swift on device.
- **Blink Shell** and **Termius**: ssh/mosh clients. Blink also runs local commands
  and WebAssembly. Their crypto is the same kind as PSCAL's.
- **Working Copy**: a git client on libgit2, relevant to the licence question in 4.1.

What made those apps acceptable: the code is the user's, or fetched by the user on
purpose; the interpreter is in the binary; the app does not change its own features
by downloading; there is no store for executable add-ons. PSCAL meets all four once
the tool runner payload is gone.

Mitigations to put in place:

- **Review notes** (App Store Connect, App Review Information) that say plainly: a
  learning and development environment for four teaching languages plus a POSIX-style
  shell; everything is interpreted by a bytecode VM inside the app; no JIT; no
  downloaded code changes the app; network tools exist so users can reach their own
  servers and repositories. Include three or four commands the reviewer can type to
  see it work (for example `pascal Examples/pascal/...`, `ls`, `micro hello.pas`).
- **Description and screenshots that lead with learning and coding**, not with
  "Linux in your pocket" or "run anything". Wording that sounds like a general
  software platform invites a 2.5.2 or 4.7 reading.
- **Category** Education or Developer Tools (Q2). The target already sets
  `LSApplicationCategoryType = public.app-category.education`.
- **Write the appeal before submitting**, as AOK-Workstation did
  (`~/git/ish-AOK/docs/app_store_appeal.md`): a Resolution Center reply (A), a
  Review Board appeal (B), and a fallback build ready to test the same day. For PSCAL
  the natural fallback is: in the App Store build, `pscalvm` runs only bytecode this
  install compiled itself (for example a per-install key in the bytecode header),
  and the network tools stay. Order: reply; if Apple stands by it, build and test
  the fallback first, then appeal; submit the fallback if the Board asks for it.
  Don't mention other apps' removals; name iSH Shell only as a fact.

### 1.2 Other guidelines likely to come up

- **2.5.4 background modes.** `UIBackgroundModes` has `audio` and `location`.
  `audio` is defensible: the Workspace audio engine and video player use the
  `.playback` category, so music and video keep playing in the background. Nothing
  was found that plays silent audio to keep the app alive; keep it that way.
  `location` stays by the owner's decision (Q4); it is requested only when a program
  opens `/dev/location`, the same as AOK-Workstation and iSH. Explain it in the
  review notes and expect a request for a demo video.
- **5.1.1 and 5.1.5 location.** The purpose string ("Location is used to feed
  /dev/location with live updates") will mean nothing to a reviewer or a user. Say
  what the user gets: "Programs you run can read your location from /dev/location.
  PSCAL asks only when a program does." Same for Bluetooth (the key is there
  because SDL's game-controller code links CoreBluetooth; say "game controllers")
  and local network ("to reach computers on your network with ssh, telnet and ping").
- **2.3.1 hidden features and accurate metadata.** Developer-only features should not
  be reachable in the release build, or should be described. Check that
  `AppDiagnosticsView` and the `PSCALI_*` debug variables are fine for users to find.
  The `root`, `su`, `sudo` and `/etc/shadow` in the app are emulation inside the
  VM's own process model; a sentence in the review notes stops a reviewer reading
  them as privilege escalation.
- **2.1 completeness.** The reviewer will try it on an iPad and an iPhone, likely the
  newest models, and on the iOS version current at review time. The validation runs
  on simulators with Xcode 26.6 and iOS 26.5 on the build Mac; the archive is built with
  Xcode 27.1. One run of the smoke test on the newest simulator runtime before
  submitting is cheap insurance.
- **4.2 minimum functionality / 4.1 copycats.** Not a concern; the app is original.
- **5.2 intellectual property.** The bundled fonts, examples and docs must be
  redistributable (section 4). "Pascal" is a language name, not a trademark issue.
- **App Store availability on Mac and Vision Pro.** By default App Store Connect
  offers an iPad app on Apple silicon Macs and on Apple Vision Pro. Either test it
  there or untick both in Pricing and Availability. Decided (Q7): both off; the Mac gets a native app later on the same record. The Mac Catalyst build is a
  separate product and out of scope for this plan; if it ever ships on the Mac App
  Store it needs `com.apple.security.app-sandbox`, which
  `PSCAL.maccatalyst.entitlements` lacks.

### 1.3 Export compliance (encryption)

The app links OpenSSL (`third-party/openssl-4.1.1`), libcurl with OpenSSL, and
OpenSSH, and uses them for TLS and SSH. That is standard encryption used in
addition to Apple's, so it is not exempt under Apple's simplest answer, but it is a
mass-market item.

Plan:

Decided (Q8, Q9), following what AOK-Workstation verified in November 2026:

1. Every algorithm is IETF or NIST standard, so on Apple's table the app is in the
   middle row (standard algorithms not provided by the OS). That row needs only the
   French declaration, and only for distribution in France. No CCATS.
2. **France is left out** of the storefronts (Pricing and Availability), so no
   documentation is needed.
3. Set `ITSAppUsesNonExemptEncryption` to **NO** in Info.plist, with a comment saying
   why. AOK found YES without an `ITSEncryptionExportComplianceCode` is refused at
   upload (90592), while NO passed `altool --validate-app`. Run the same validation on
   PSCAL's first 1.35 IPA before uploading. If France is ever turned on, the key goes
   back to YES with the code Apple issues.
4. **BIS year-end report: none needed.** 15 CFR 740.17(e)(3) limits it to mass-market
   components and narrowly defined "executable software", not complete apps (AOK
   read the eCFR text on 2026-11-26). The source of every crypto library is public,
   as in any Linux distribution.

---

## 2. App Store Connect metadata

The app record exists (TestFlight needs one), so the name on it is already reserved
for this account. Fields to fill for the first public version:

| Field | Limit | State and proposal |
|---|---|---|
| Name | 30 chars | The record's name (Q3). "PSCAL" alone says little in search; for example "PSCAL: Pascal & Code Shell". |
| Subtitle | 30 chars | For example "Learn to code in four languages". |
| Promotional text | 170 chars | Optional; editable without a review. |
| Description | 4,000 chars | To write. Lead with learning and coding; list the languages, the shell, the editors, ssh/git as tools to reach the user's own machines. No "run any Linux binary". |
| Keywords | 100 chars, comma-separated | For example `pascal,compiler,shell,terminal,ssh,programming,coding,learn,bytecode,editor`. |
| Category | primary and secondary | Education and Developer Tools (Q2). |
| Support URL | required | Needs a real page with contact details: GitHub issues or a page on the project site (Q6). |
| Marketing URL | optional | Project site or GitHub repository. |
| Privacy policy URL | required for every app | Needs writing and hosting (Q6). It can be short: the app collects nothing; location is read on device only when a program asks; network connections go only where the user points them. |
| Copyright | required | For example "2024-2026 Mike Miller". |
| Age rating | questionnaire, required | Apple's ratings are now 4+, 9+, 13+, 16+ and 18+, with new questions on in-app controls and capabilities (the answers were due by 31 January 2026 for existing apps, so this record may already need them). The in-app web browser and `curl` give unrestricted web access, which historically forced the top rating (iSH shows 17+). AOK-Workstation answered the same way (web access yes, all else none) and got 16+. Owner answers (Q10). |
| App Privacy ("nutrition label") | required | Expected answer: **Data Not Collected**, because nothing leaves the device to the developer: no analytics or crash SDK was found, location goes only to `/dev/location` on the device, and network traffic goes where the user sends it. Apple's definition of "collect" is transmitting off the device in a way the developer or partners can access, so user-directed ssh and curl don't count. Decided (Q11). |
| Screenshots | required | iPhone: the 6.9-inch display, 1320 x 2868 or 1290 x 2796 portrait (or landscape equivalents); a 6.5-inch set may be accepted instead, so check the live table. iPad: 13-inch, 2064 x 2752 or 2048 x 2732 portrait (or landscape). 1 to 10 per set, PNG or JPEG, no alpha. Smaller devices are scaled from these. Make them in the simulator (iPhone 17 Pro Max and iPad Pro 13-inch) with `xcrun simctl io booted screenshot`, after seeding a demo state. Suggested set: an editor with a Pascal program, it running, the Workspace on iPad, an SDL graphics example, ssh to a host, git log. Strip host names and user names from anything on screen. |
| App preview video | optional | 15 to 30 s, up to 3 per device size, same pixel sizes as screenshots. Worth it later, not needed for launch. |
| What's New | per version | Not shown for a first release. |
| App Review Information | required | Contact name, phone, email; notes (section 1.1); no sign-in, so no demo account. |
| Accessibility labels | optional | Apple added Accessibility Nutrition Labels in 2025. Skip for launch or answer honestly; VoiceOver in the terminal is likely limited. |
| Pricing and availability | required | Free (Q12); every storefront but France (Q8); EU depends on trader status (Q13); Mac (Designed for iPad) and Vision Pro both off (Q7). |
| Content rights | required | "Does the app contain, show or access third-party content?" Yes: it shows web content and bundles open-source software, all with rights to use. |

---

## 3. Technical requirements

### 3.1 SDK, deployment target, devices

- **SDK:** since 28 April 2026, uploads must be built with Xcode 26 or later and the
  iOS 26 SDK. The laptop archives with Xcode 27.1, so this is met. The next bump
  usually comes each April; check <https://developer.apple.com/news/upcoming-requirements/>
  before each release.
- **Deployment target:** the app target is iOS 15.6 (the memory note says 15.0; the
  project file says 15.6). Apple's floor for uploads is iOS 13 since 9 September 2026,
  so 15.6 is fine. The owner's iPadOS 17.7 test iPad is covered.
- **Devices:** `TARGETED_DEVICE_FAMILY = 1,2`, all four orientations on both, multiple
  scenes, no `UIRequiresFullScreen`. Good for iPad multitasking. An empty
  `UILaunchScreen` dictionary is valid.
- **App icon:** the asset catalog has the per-size iPhone and iPad PNGs and a
  1024 px marketing icon without an alpha channel (checked with `sips`), as App Store
  Connect requires. Xcode 26 and later also offer single-size icons and the new
  layered icon format; optional.

### 3.2 Privacy manifest (`PrivacyInfo.xcprivacy`)

Add `ios/Sources/App/PrivacyInfo.xcprivacy` to the app target's resources:

- `NSPrivacyTracking`: false. `NSPrivacyTrackingDomains`: empty.
- `NSPrivacyCollectedDataTypes`: empty (matches "Data Not Collected").
- `NSPrivacyAccessedAPITypes`, from today's source scan of `ios/Sources`,
  `components/`, `src/smallclue/` and the vendored libraries:

| Category | Who uses it | Reasons to declare |
|---|---|---|
| File timestamp (`stat`, `fstat`, `lstat`, `fstatat`, `futimes`, `utimensat`, `modificationDate`, `creationDate`) | smallclue (`ls`, `stat`, `find`, `cp -p`, `touch`, `tar`, `make`-like tools), pscal-core (bytecode cache), OpenSSH, libgit2, openrsync, SDL, Swift file manager applet | `DDA9.1` (shown to the user), `C617.1` (files in the app container), `3B52.1` (files the user picked, via the document picker and Files sharing) |
| System boot time (`mach_absolute_time`, `systemUptime`) | SDL timers, curl, libgit2, smallclue; `systemUptime` in the Workspace status applet | `35F9.1` (elapsed time). The uptime display does not fit any reason; see section 0, item 3. |
| Disk space (`statfs`, `statvfs`, `fstatfs`, `volumeAvailableCapacity...`) | smallclue (`df`), pscal-core, OpenSSH (sftp `statvfs`), curl | `85F4.1` (shown to the user), `E174.1` (check space before writing) |
| User defaults (`UserDefaults`) | Swift settings (fonts, theme, ssh windows, launcher), SDL | `CA92.1` (the app's own defaults) |
| Active keyboards | not used | none |

Then verify instead of trusting the scan: archive, export, and let App Store
Connect's upload check report anything missing (it emails ITMS-91053 warnings per
category). Xcode's "Generate Privacy Report" on the archive shows what was declared.

On third-party SDK signatures: Apple's list of commonly used SDKs that must carry
their own signed manifest covers binary SDKs such as BoringSSL; nothing in PSCAL is a
prebuilt binary SDK from that list (OpenSSL, curl, OpenSSH, libgit2 and SDL are built
from source into the app), so the app's own manifest covers them. Check the list
again at submission time: <https://developer.apple.com/support/third-party-SDK-requirements/>.

### 3.3 Info.plist and entitlements

- Add `ITSAppUsesNonExemptEncryption` (section 1.3).
- Location: keep the keys and the background mode (Q4); rewrite the three strings.
- Rewrite the purpose strings for users (section 1.2).
- `NSAppTransportSecurity` allows arbitrary loads in web content and media only,
  which suits an in-app browser and video player; no App Review justification is
  needed for those two keys.
- `UIFileSharingEnabled` and `LSSupportsOpeningDocumentsInPlace` are fine.
- iOS entitlements: none beyond what automatic signing adds, and none needed. No
  extended virtual addressing, no JIT. Leave it so.

### 3.4 Version and build numbers

- `MARKETING_VERSION = 0.1` in both configurations, `CURRENT_PROJECT_VERSION = 34`
  (35 at archive time). App Store version strings are up to three period-separated
  integers, and each released version must be higher than the last. `0.1` would be
  accepted but reads as unfinished on the store page.
- Decided: release as **1.35** (Q1), matching the internal release names (`V.1R35`).
  Keep the build number counting up. Changing the version starts a new train in App
  Store Connect; build numbers only need to be unique within a train, so nothing
  breaks. Later releases go 1.36, 1.37, ... and the bump becomes part of each release.
- The bump is in two places in `project.pbxproj`; the TestFlight release steps
  (memory `ios-testflight-release`) say "MARKETING_VERSION stays 0.1", which must change.

### 3.5 Bundle contents to tidy

- Remove `pscal_tool_runner.deflate` from iOS builds (section 0).
- `Docs/` is copied whole into the bundle: internal plans and debugging notes
  (`ios_ssh_debug_race_retest.md`, `pscal_vm2_plan.md`, `the_pitch.md`, `archive/`
  and so on) ship to users. Copy a curated user-facing set instead (the VM manual,
  language guides, licences). Not a guideline issue, but it is what users see.
- `Tests/libs` ships as `TestsLibs`. Check whether users need it.

---

## 4. Licensing

### 4.1 Is anything in the app GPL or otherwise App Store-incompatible?

From the code at `4b986c64`:

- **The iSH-derived GPL code is gone.** The terminal page and host were replaced by
  an Apache 2.0 rewrite (umbrella `882dcd81` removed the iSH-derived page, `f5a61e56`
  added the new one; `HtermTerminalView.swift` now carries an Apache header), and
  `pscal-core/src/runtime/vproc/tty/*` carries Apache headers after the clean-room
  rewrite. No first-party source under `ios/Sources`, `components/*/src` or
  `src/smallclue/src` mentions the GPL or LGPL.
- **libgit2** is GPLv2 with the linking exception, linked unmodified. The exception
  lets the combined app be distributed under any terms, which is why libgit2-based
  apps such as Working Copy are on the App Store. Two conditions are worth meeting:
  ship its licence text (done: `libgit2_LICENSE.txt`), and keep pointing to the exact
  upstream source used (the gitlink in this repository does that; say so in the
  notices). Owner's earlier decision (2026-11-04) was to keep it. Low risk.
- **SDL2_mixer** is built with FLAC, GME, MOD, MIDI, Opus and WavPack off, so no LGPL
  decoder (such as libmpg123 or FluidSynth) is linked; its defaults use public-domain
  or permissively licensed decoders (stb_vorbis, minimp3/dr_libs). Confirm with the
  link map (`-Wl,-map`) that no `mpg123`, `fluidsynth` or `modplug` symbols are in the
  binary.
- **FreeType** (through SDL2_ttf) is dual FTL or GPLv2; the app uses it under the FTL,
  which needs a credit in the documentation.
- `third-party/SDL` (the untracked SDL_mixer checkout with GPL FLAC tools) is not used
  by the build; the iOS build uses `third-party/SDL2/*`.
- Everything else is permissive: OpenSSL 3.x/4.x (Apache 2.0), curl (curl licence,
  MIT-style), OpenSSH (BSD-style), SDL2, SDL2_image and SDL2_ttf (zlib), hterm
  (BSD-3), nextvi (ISC-style), micro and its Go runtime (MIT and BSD-3), dvtm
  (MIT/X), openrsync (ISC), yyjson (MIT), Roboto (Apache 2.0), first-party repos
  (Apache 2.0).
- `etc/words`: check its source and licence (Unix word lists are usually public
  domain, but some are not).

Verdict: no GPL-only or LGPL code was found in the app. Two checks remain before
saying so publicly: the link map for SDL_mixer's decoders, and a look at `etc/words`.

### 4.2 Notices the app must show

Permissive licences (BSD, MIT, ISC, zlib credit optional, Apache NOTICE, FTL) require
their copyright notice and licence text to go with the binary. The intent is that
`embed_tool_runner.sh` copies licences into `PSCAL.app/Docs/Licenses` and
`RuntimeAssetInstaller.ensureLicensesFromBundle` installs them into the workspace,
where the shell's help can show them. **In practice none arrive:** `unzip -l` of the
build 34 IPA finds no `Docs/Licenses` and no `*_LICENSE.txt` (the August Release
build on the laptop has none either). A likely cause is the `Docs` folder reference
being copied after the script runs and replacing the folder; find out and add a
build-time check that fails when a licence is missing. Gaps beyond that:

- Missing: SDL2_image, SDL2_mixer, SDL2_ttf, FreeType (FTL credit), dvtm, openrsync,
  Roboto, the Go runtime and micro's Go dependencies, the first-party Apache
  `LICENSE` and `NOTICE` files of each component (pscal-core, exsh, smallclue,
  pascal, clike, rea, aether), stb, minimp3/dr_libs.
- Broken copy: `third-party/nextvi/LICENSE` does not exist at that path (nextvi lives
  at `src/smallclue/third-party/nextvi` and `components/pscal-core/third-party/nextvi`).
  The `|| true` after every copy hides failures like this one.
- Visibility: the licences are only reachable from the shell. Add an
  "Acknowledgements" screen in the app's settings that lists each component and shows
  its licence. Not strictly required by the licences, but it is the convention and
  what a reviewer or a lawyer looks for.
- The App Store page needs no licence text.

---

## 5. Checklist from now to "Ready for Sale"

**[O]** = only the owner can do it. **[C]** = Claude can prepare it in a session.

Phase A: decisions (this week)

1. [O] Answer the open questions in section 6.
2. [O] Confirm the Apple Developer Program membership is current and the latest
   agreements are accepted in App Store Connect (Business, Agreements). A free app
   needs only the standard agreement; the Paid Apps agreement, tax forms and banking
   are needed only for a price or in-app purchases.

Phase B: code and configuration (one release cycle, through the normal gate)

3. [C] Remove `pscal_tool_runner.deflate` from iOS and iPadOS builds; update the
   diagnostics check.
4. [C] Add `PrivacyInfo.xcprivacy` with the reasons in section 3.2.
5. [C] Replace the device-uptime display with app or session uptime; remove
   `KERN_BOOTTIME` use on iOS.
6. [C] Write the 2.5.2 reply, appeal and fallback design (`pscalvm` runs only bytecode
   this install compiled), as AOK did; build the fallback only if asked.
7. [C] Rewrite the location, Bluetooth and local network purpose strings.
8. [C] Add `ITSAppUsesNonExemptEncryption = NO`; validate the IPA with `altool --validate-app`.
9. [C] Set `SUPPORTS_MAC_DESIGNED_FOR_IPHONE_IPAD = NO` on the PSCALApp target (it is
   unset today, so the default YES applies). Keep `com.pscal.PSCAL`.
9a. [C] Set `MARKETING_VERSION = 1.35` and update the release steps in the TestFlight memory note.
10. [C] Make the licences actually ship (4.2), complete the set, fix the nextvi path,
    add a build check, and add a Licences screen generated from the shipped trees as
    AOK does (`tools/gen-licences.py` builds `app/Licences.json` there).
11. [C] Curate the bundled `Docs/`.
12. [C] Check the link map for LGPL decoders; check `etc/words`.
13. [C] Run the full validation (gate, smoke loops) and one run on the newest
    simulator runtime; ship it as a TestFlight build first.

Phase C: App Store Connect (in parallel with B)

14. [C][O] Privacy policy and support pages: Claude drafts them on AOK's model
    (`~/git/ish-AOK/docs/privacy-policy.md`, published at
    `emkey1.github.io/AOK-Workstation/privacy/`), with a link from the app's settings;
    the owner approves and publishes.
15. [O] Untick France in Pricing and Availability (1.3).
16. [O] EU Digital Services Act trader status: since February 2025, apps without a
    declared trader status are not shown in EU storefronts. A trader's address, phone
    and email are shown publicly on the store page.
17. [O] Age rating questionnaire (AOK's answers gave 16+).
18. [O] App Privacy: "Data Not Collected" (decided).
19. [C][O] Name, subtitle, description, keywords, categories: Claude drafts, owner
    approves and enters them.
20. [C][O] Screenshots: Claude makes them in the simulator on the build Mac at the required
    sizes; owner picks and uploads.
21. [O] Price Free; all storefronts but France; untick "iPhone and iPad Apps on Apple
    Silicon Macs" (on by default) and Apple Vision Pro.
22. [C][O] App Review notes and a reviewer checklist (what they will try, what should
    happen), on AOK's model (`app_store_review_notes.md`). AOK sent its metadata
    through the App Store Connect API from a markdown file, after the owner read it;
    PSCAL can do the same.

Phase D: submit

23. [C] Archive and export the IPA from the validated pin (as for TestFlight).
24. [O] Upload with Transporter; the build must finish processing.
25. [O] In the new App Store version, select the build, check every field, choose
    manual or automatic release, and submit for review. Review usually takes one to
    three days; expect questions on 2.5.2 and location the first time.
26. [O] Answer App Review in Resolution Center if needed (Claude can draft replies).
27. [O] On approval, release (if manual). The app shows "Ready for Sale"; storefronts
    can take up to 24 hours.
28. [C] Tag the release, publish the GitHub Release with notes (standing rule), and
    record the version and build in the release notes' Status line.

After launch: TestFlight keeps working for betas alongside the store version. Every
update goes through review; the privacy manifest, export compliance and purpose
strings carry over.

---

## 6. Open questions for the owner

Answered 2026-12-17: Q1, Q2, Q4, Q5, Q7, Q8, Q9, Q11, Q12 (see the decisions table at
the top). Still open:

3. **Store name.** The App Store listing shows a name of up to 30 characters, which
   must be unique across the whole store and is what search matches first. It is
   separate from the Home Screen name under the icon (`CFBundleDisplayName`, about 12
   characters visible), which can stay "PSCAL". The record's name today is the
   one the TestFlight record was created with. "PSCAL" alone tells a stranger
   nothing, so the question is whether to add a descriptive part, for example
   "PSCAL: Learn to Code" or "PSCAL Pascal & Shell" (AOK-Workstation keeps
   "Workstation" on the Home Screen and the long name on the store). Keeping
   "PSCAL" is fine too; the subtitle can carry the description.
6. **Support and privacy pages:** publish them on GitHub Pages as AOK does (for
   example `emkey1.github.io/PSCAL/privacy/` and a support page, or the repository's
   issues page)?
10. **Age rating:** answer as AOK did (unrestricted web access yes, everything else
    none, giving 16+)?
13. **EU trader status:** declared for the account on 2026-11-30, for AOK. Check in App
    Store Connect that it covers PSCAL; without it the app is not offered in the EU.
14. **Docs in the bundle:** ship a curated user-facing subset of `Docs/` instead of
    the whole folder?

---

## Sources (checked 2026-12-17)

- SDK minimum requirements: <https://developer.apple.com/news/upcoming-requirements/>,
  <https://developer.apple.com/news/upcoming-requirements/?id=04282026a>
- App Review Guidelines: <https://developer.apple.com/app-store/review/guidelines/>;
  a 2.5.2 rejection of an educational coding app:
  <https://developer.apple.com/forums/thread/835555>
- Screenshot specifications:
  <https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications>
- Age rating updates: <https://developer.apple.com/support/upcoming-requirements/requirement-20260131a>,
  <https://developer.apple.com/news/upcoming-requirements?id=07242025a>
- Privacy manifests and third-party SDKs:
  <https://developer.apple.com/support/third-party-SDK-requirements>,
  <https://developer.apple.com/documentation/bundleresources/privacy-manifest-files>
- Encryption: <https://www.bis.gov/learn-support/encryption-controls/annual-self-classification>,
  <https://www.law.cornell.edu/cfr/text/15/740.17>,
  <https://www.wsgr.com/en/insights/us-department-of-commerces-bureau-of-industry-and-security-relaxes-several-classification-and-reporting-requirements-for-encryption-items.html>
- iSH and 2.5.2: <https://ish.app/app-store-removal>,
  <https://ish.app/blog/default-repository-update>
