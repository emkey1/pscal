# If App Review rejects PSCAL under 2.5.2

Written in advance, as AOK-Workstation's was. Nothing sent.

1. **Rejection:** reply in the Resolution Center with text A, answering first
   whatever Apple named.
2. **If Apple stands by it:** build and test the fallback, then appeal to the
   App Review Board with text B.
3. **If the Board wants the restricted build:** submit it, with section 2 of the
   review notes rewritten to describe it.

Don't mention other apps' removals, and claim nothing that isn't built.

## A. Resolution Center reply

```
Thank you for reviewing PSCAL. [Answer what Apple named, here.]

PSCAL is a programming environment for learners. It does not download, install or execute code that changes its features or functionality:

- All of its own code is in the signed binary. Nothing is downloaded, loaded or linked at runtime, and there is no package manager or catalogue.
- Programs compile to bytecode, which the virtual machine reads as data and carries out with routines already in the app. It generates no machine code and requests no executable memory.
- The programs are the user's own, or the examples in the app. Their source can be read and edited in the app.

If a particular feature prompted this decision, could you tell us which one? We would rather change it than lose the app.
```

## B. App Review Board appeal

```
PSCAL [version and build] was rejected under guideline 2.5.2 on [date]. [Apple's reason in one line.]

PSCAL is a programming environment for learners: four compilers, a bytecode virtual machine and a shell, all in the signed binary. Guideline 2.5.2 allows apps that teach, develop or let people test executable code, when the source is viewable and editable by the user. In PSCAL it is: every example ships as source, and the app has editors to read and change any program.

If the Board's concern is compiled programs brought in from elsewhere, whose source cannot be read, we will ship a version that runs only what was compiled inside the app from source. [That version is built and tested, and we can submit it as soon as you reply. Send this sentence only once it is true.]

Thank you for considering this.
```

## The fallback: only bytecode compiled here

Not built. `pscalvm`, and every other route that loads a bytecode file, refuses
one this install did not compile. The likely shape: a random key made at first
launch and kept in the Keychain, where programs can't read it, and a keyed hash
of the bytecode in its header, written by the compilers and checked by the
loader. `pscaljson2bc` and `pscalasm`, which make bytecode without source, are
left out. It is a compile-time setting of the App Store build, not a hidden
switch.

It must refuse: a `.pbc` made on a Mac, one from another install, and a local
one with a byte changed. The same files must run in the ordinary build, so that
a refusal shows the check works.
