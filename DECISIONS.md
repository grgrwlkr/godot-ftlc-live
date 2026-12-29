# Decisions

## 2026-12-29 · Live preview in the editor

The Godot 4.8 editor owns the UI and renders validated results. FTLC compiles a standalone C++ program. The plugin starts it separately so it can cancel compilation and execution independently. FTLC 0.5.4 on Apple silicon cannot build the dynamic libraries used by GDExtension. A small GDScript editor adapter keeps installation independent of a native build. This is the first implementation.

## 2026-12-29 · Explicit start, temporary results

Each editor session starts stopped. A user explicitly starts the chosen file because the program runs with their local account permissions. A complete successful result replaces the previous preview. The editor never serializes it into the user's scene. This establishes the first execution and preview policy.

## 2026-12-29 · Distribution

The owner chose a standalone public repository, godot-ftlc-live, and the MIT license for the plugin and examples. The compiler and Godot are separate prerequisites. This replaces the initial local-only setup.
