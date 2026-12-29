# Decisions

## 2026-12-29 · Live preview in the editor

The Godot 4.8 editor owns the UI and renders validated results. FTLC compiles a standalone C++ program. The plugin starts it separately so it can cancel compilation and execution independently. FTLC 0.5.4 on Apple silicon cannot build the dynamic libraries used by GDExtension. A small GDScript editor adapter keeps installation independent of a native build. This is the first implementation.

## 2026-12-29 · Explicit start, temporary results

Each editor session starts stopped. A user explicitly starts the chosen file because the program runs with their local account permissions. A complete successful result replaces the previous preview. The editor never serializes it into the user's scene. This establishes the first execution and preview policy.

## 2026-12-29 · Distribution

The owner chose a standalone public repository, godot-ftlc-live, and the MIT license for the plugin and examples. The compiler and Godot are separate prerequisites. This replaces the initial local-only setup.

## 2026-12-29 · Packed geometry for large previews

Version 0.2 replaces per-shape text as the editor SDK default. The 100,000-box trial identified decimal parsing, grouping, transform construction and automatic framing as the largest CPU costs on the editor thread. The FTLC program now prepares validated row-major transforms, material groups, scene bounds and the default camera framing. Small palettes share a material per color. More than 16 distinct colors in a mesh and glow group switch to per-instance RGBA to bound the number of draw calls. This threshold is a heuristic. A separate reader and validation tasks check the result before the GDScript adapter uploads whole buffers. The UI, file watching, camera interaction and temporary scene layer stay in Godot. Plain output and version 1 keep their previous limits.

## 2026-12-29 · Opt-in process reuse

The editor can request additional complete frames from a program using `ftlc::serve`. This avoids paying for a new process for every slider event. It replaces the always-relaunch rule only for callbacks that explicitly opt in. Ordinary `Frame` programs still require a successful exit. Reused programs commit one complete validated response per sequence number, retain global state across requests and are stopped on a rebuild, source switch, Stop or plugin shutdown. Both modes keep explicit Start, timeouts and the last valid preview.

## 2026-12-30 · Reuse identical native executables across source saves

Native FTLC remains the only compiler and runtime path. Launch measurements on Apple silicon showed the first launch of a fresh executable was much slower than rerunning the same file. Version 0.3 replaces the per-build compiler output name with a stable staging name and keeps up to eight byte-verified images of at most 2 MiB each per session. Every edit still compiles, but compilation can begin during the quiet period. Only a validated build may run. Every source save starts a fresh process so program state resets.

The optional `FTLC_LIVE` macro lets the compiler pass named literals through its own preprocessing notes. This keeps common tuning edits from changing the executable. The editor verifies the inputs and passes them through the existing argument channel. Ordinary C++ calculations, direct program output and slider-only process reuse retain their previous semantics. No system security settings or additional runtimes are required.

## 2026-12-30 · Preserve host state during live native steps

Version 0.4 adds an opt-in runtime node alongside the editor's frame protocol. A game sends the current state and inputs to a pure C++ function in a persistent process. Compiling, launching and probing a replacement may take several frames, so the active worker continues to answer until a validated candidate can take over between steps. The first gameplay reply must pass the same decoder before the previous working process is retired. If that reply fails, the old worker receives that input once. Side effects belong in the game after validation.

This replaces the editor-only scope for projects that explicitly use the new API. Existing editor previews retain their lifecycle. Shipping a separately compiled executable keeps the compiler and filesystem watcher out of the player workflow. The demo launches native code only after an explicit button press. Native steps share the existing named-literal path so tuning a value can reuse an identical on-disk executable while still launching a fresh worker.

## 2026-12-30 · Resume writes on small pipes

Version 0.4.1 replaces single writes for runtime steps and reused preview requests on macOS, Linux and the BSD targets listed in the writer. A local nonblocking pipe accepted 512 bytes of a 513-byte write after a short probe. [Godot 4.8](https://github.com/godotengine/godot/blob/4.8-stable/drivers/unix/file_access_unix_pipe.cpp#L159-L174) reports only a boolean, so resending the whole line could duplicate its prefix. The [macOS atomic write bound](https://github.com/apple-oss-distributions/xnu/blob/main/bsd/sys/syslimits.h) is 512 bytes. The sender advances only on a complete atomic write and yields on backpressure. Retries share the original deadline. On other backends an ambiguous failure still ends the request. The wire format, opt-in execution and application-level validation are unchanged.
