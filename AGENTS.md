# Project rules

- Support the Windows and macOS CLIs from the same source tree. Windows must run on restricted workstations.
- The Windows operator path must not require PowerShell, Git, Python, Node.js, package managers, admin rights, registry writes, or unsigned custom executables.
- Prefer Windows inbox tooling. v0.0.1 is `cmd.exe` + `curl.exe` + `findstr.exe`.
- Keep runtime/downloaded data under `runtime/`.
- Fail closed when expected Fortinet HTML markers are absent.
- Preserve the Fortinet terminal ASCII silhouette for human-operated CLI output.
- Do not introduce a PowerShell helper for convenience.

## macOS

Use the system Bash 3.2, BSD utilities, and `/usr/bin/osascript -l JavaScript`. Keep parser, metadata index, and migration rules in the JavaScript files shared with Windows. Keep host-specific I/O in `scripts/macos-host.js` or the Windows entry point. Preserve the existing state schemas and Windows-readable relative paths.

From the repository root, run `./run.sh selftest`, `/bin/bash tests/macos-sources.sh`, `/bin/bash tests/macos-update.sh`, and `/bin/bash tests/macos-migration.sh`. Both native validation workflows exercise the shared JavaScript.
