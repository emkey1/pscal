# PSCAL documentation

What is in this folder. To read one of these, open it in the Workspace's
Markdown reader, or type `md` and its name in the shell.

## Languages

- [The Aether guide](Aether/aether_for_llms_and_others.md): the whole language,
  with every builtin.
- [A Go-style program in Pascal](go_style_closure_interface_demo.md): closures,
  records and interfaces, from the example `GoStyleClosureInterfaceDemo`.
- [Adding to the Tiny language](tiny_language_expansion_tutorial.md): how a small
  compiler is built, and how to extend it.
- [Threads](threading.md): threads and the worker pool.

The Pascal, CLike, Rea and exsh references are at
<https://github.com/emkey1/pscal>.

## Examples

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
