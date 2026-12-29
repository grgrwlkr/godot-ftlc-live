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
