# Pscal Documentation Index

Start here to explore the available guides and references in this directory.

The iOS and iPadOS app ships only the pages that its own index, `ios/AppDocs/README.md`, links to.

## Project overview
- [project_overview.md](project_overview.md): high-level architecture, features, and build instructions.
- [Architecture](Architecture): Mermaid diagram of system components (rendered as [Architecture.png](Architecture.png)).

## Pascal front end
The Pascal language docs now live in the [pascal](https://github.com/emkey1/pascal) repo under [`components/pascal/docs/`](../components/pascal/docs).
- [go_style_closure_interface_demo.md](go_style_closure_interface_demo.md): walkthrough of PSCAL's composition-first record/interface model and how closures fit into it.

## C-like front end
The CLike language docs now live in the [clike](https://github.com/emkey1/clike) repo under [`components/clike/docs/`](../components/clike/docs).

## exsh front end
The exsh docs now live in the [exsh](https://github.com/emkey1/exsh) repo under [`components/exsh/docs/`](../components/exsh/docs).

## Rea front end
The Rea language docs now live in the [rea](https://github.com/emkey1/rea) repo under [`components/rea/docs/`](../components/rea/docs).

## Aether front end
The Aether language docs now live in the [aether](https://github.com/emkey1/aether) repo under [`components/aether/docs/`](../components/aether/docs). Its benchmark and fine-tuning material is in the same repo, under `bench/`, `training/`, `tools/` and `docs/benchmarks/`.

## Tiny compiler
- [tools/tiny](../tools/tiny): educational Python-based compiler front end.
- [clike_tiny_compiler.md](../components/clike/docs/clike_tiny_compiler.md): Tiny compiler implemented in CLike (`bin/tiny.clike`) and wrapper usage (`bin/tiny`).
- [tiny_language_expansion_tutorial.md](tiny_language_expansion_tutorial.md): practical guide for adding new Tiny language features to `bin/tiny.clike`.

## Virtual machine
The VM reference (overview, builtins, assembler) now lives in the [pscal-core](https://github.com/emkey1/pscal-core) repo under [`components/pscal-core/docs/`](../components/pscal-core/docs).
- [pscal_vm_manual/pscal_vm_manual.md](pscal_vm_manual/pscal_vm_manual.md): the VM technical manual: the dispatch loop, the value model, the bytecode format, every opcode (the fused ones included) and the builtin subsystems.
- [c_backend_scope.md](c_backend_scope.md): translating programs to C (`--native`, `--build`): design, measurements and status.
- [bundled_executables.md](bundled_executables.md): one-file executables (`--bundle`, `--build`) and their format.
- [extended_builtins.md](extended_builtins.md): how to add custom built-in routines.
- [standalone_vm_frontends.md](standalone_vm_frontends.md): writing external frontends that emit Pscal bytecode.

## Networking and security
- [http_security.md](http_security.md): TLS, pinning, and proxy configuration for the HTTP APIs.
- [network_troubleshooting.md](network_troubleshooting.md): common issues when using the network APIs.
- [simple_web_server.md](simple_web_server.md): minimal CLike HTTP server for demos and local testing.

## Object model
- [object_layout.md](../components/pscal-core/docs/object_layout.md): runtime memory layout of objects.

## The iOS and iPadOS app
- [ios_build.md](ios_build.md) and [xcode.md](xcode.md): building the app.
- [ipados_scope.md](ipados_scope.md): what the app sets out to be.
- [pty_limitations.md](pty_limitations.md): the terminal layer, what it does and what still differs from Linux.
- [vproc_pty_overview.md](vproc_pty_overview.md): virtual processes, sessions and terminals.
- [ios_output_pipeline.md](ios_output_pipeline.md): how output gets from a program to the screen, stage by stage.
- [clean-room/](clean-room/README.md): the specifications the terminal layer and the terminal page were rewritten from, for the licence change.
- [ios_vproc_kernel_control_plane.md](ios_vproc_kernel_control_plane.md) and [ios_vproc_proc_emulation.md](ios_vproc_proc_emulation.md): the vproc "kernel" and its `/proc`.
- [ios_terminal_scrollback.md](ios_terminal_scrollback.md): scrollback in the terminal view.
- [ios_micro_nextvi_integration_contract.md](ios_micro_nextvi_integration_contract.md) and [NextVi.md](NextVi.md): the editors.
- [ios_ssh_debug_race_retest.md](ios_ssh_debug_race_retest.md) and [scp_ios_challenges.md](scp_ios_challenges.md): ssh and scp in the app.
- [notes_smallclu_ios.md](notes_smallclu_ios.md): SmallCLUE's applets in the app.
- [ish_guest_stage0.md](ish_guest_stage0.md): PSCAL as a guest under iSH.

## The Mac app
- [macos_app_plan.md](macos_app_plan.md): the native Mac app, which shares the iOS app's interface: its plan and what is done.

## Other notes
- [threading.md](threading.md): threads in the VM.
- [pscal_ext_plugin_guide.md](pscal_ext_plugin_guide.md): extension plugins.
- [pscal_vm2_plan.md](pscal_vm2_plan.md) and [vm2_architecture_diagram.svg](vm2_architecture_diagram.svg): the VM 2 plan.
- [turing_machine_example.md](turing_machine_example.md) and [the_pitch.md](the_pitch.md).
