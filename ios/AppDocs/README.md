# PSCAL documentation

What is in this folder. To read one of these, open it in the Workspace's
Markdown reader, or type `md` and its name in the shell.

## Languages

Some of these were written for PSCAL on a desktop, and start with how to build
it. Skip that part: everything is already installed here. The example programs
they mention are in `~/Examples`.

- Aether: [the guide](Aether/aether_for_llms_and_others.md), the whole language
  with every builtin.
- Pascal: [overview](pascal_overview.md),
  [language reference](pascal_language_reference.md) and
  [closures](pascal_closures_for_dummies.md).
- CLike: [tutorial](clike_tutorial.md), [overview](clike_overview.md) and
  [language reference](clike_language_reference.md).
- Rea: [programmer's guide](rea_programmers_guide.md),
  [language reference](rea_language_reference.md) and
  [tutorial](rea_tutorial.md), which explains a graphics program line by line.
- exsh, the shell: [overview](exsh_overview.md).
- Tiny: [the compiler](clike_tiny_compiler.md), and
  [adding to the language](tiny_language_expansion_tutorial.md).
- [The builtin functions](pscal_vm_builtins.md) that these languages share.
- [A Go-style program in Pascal](go_style_closure_interface_demo.md): closures,
  records and interfaces, from the example `GoStyleClosureInterfaceDemo`.
- [Threads](threading.md): threads and the worker pool.

## Examples

Change the programs in `~/Examples` as you like, and add your own. An update of the
app replaces only the ones you have not changed.

- [A Turing machine](turing_machine_example.md)
- [A simple web server](simple_web_server.md)
- [Terrain explorer](demos/terrain_explorer.md): 3D graphics

## Network programs

- [HTTP security](http_security.md)
- [Network troubleshooting](network_troubleshooting.md)

## Tools

- [Nextvi](NextVi.md): the `vi` editor's manual

## How it works

- [PSCAL and education](the_pitch.md)
- [The virtual machine](pscal_vm_manual/pscal_vm_manual.md), a technical manual:
  [architecture](pscal_vm_manual/pscal_vm_manual_ch1.md),
  [the bytecode file](pscal_vm_manual/pscal_vm_manual_ch2.md),
  [instructions](pscal_vm_manual/pscal_vm_manual_ch3.md) and
  [builtins](pscal_vm_manual/pscal_vm_manual_ch4.md). It covers PSCAL on every
  system; the app has no plugins.
- [Writing a compiler for the virtual machine](standalone_vm_frontends.md)
- [The extended builtins](extended_builtins.md)

## Licences

[Licenses](Licenses/index.tsv) holds the licence of everything in the app. The
`licenses` command shows them, and so do the terminal's settings.
