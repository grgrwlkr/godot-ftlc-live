# FTLC Live for Godot

The deployable editor plugin lives in `addons/ftlc_live`. The project at the root is its working example. Read [README.md](README.md) for the workflow and [DECISIONS.md](DECISIONS.md) for the design.

Keep the editor responsive during compilation and execution. Execute only a source the user has chosen to run. Reject incomplete results, leave the last valid preview intact on failure and keep temporary nodes out of saved scenes.

Use a disposable copy on the designated build host for integration tests. The tests edit C++ sources in the copy. Cover a changed input, a failed compilation, recovery in the same editor process and plugin shutdown. Keep generated builds and the editor cache out of Git.
