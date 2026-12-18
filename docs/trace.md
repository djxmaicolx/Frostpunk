# FrostTrace 0.9.0 · Experimental local recorder

For Steam Frostpunk 1.6.1 x86_64 on macOS with FrostFramework r4.21 in AUTO mode. Install only if you intend to record sessions. **Recording begins automatically when the interface is ready.** No manual console command is required. Sampling can affect performance.

## Setup

1. Close Frostpunk. Verify that `/opt/homebrew/bin/python3` is an executable Python 3.11 or newer. Keep ample free disk space beyond the 512 MiB reserve.
2. Extract the archive. Place the single `FrostTrace` folder inside `FrostFramework/Mods/`. Keep `mod.json`, `mod.dylib`, `Trace.json`, `README.md` and `collector.py` together. The library checks the collector's SHA-256 before launching it.
3. Create a private directory you own with mode 0700 outside the game and any shared or synced folder. In the mod folder create a plain text `CaptureRoot.txt` containing its absolute, canonical path on one line. The package intentionally omits this machine-specific file. For a first installation, run the following from the installed `FrostFramework/Mods/FrostTrace` directory.

```sh
(
  set -eC
  umask 077
  mkdir -m 700 "$HOME/FrostTraceCaptures"
  (cd "$HOME/FrostTraceCaptures" && pwd -P) > CaptureRoot.txt
)
```

On upgrade, wait for the previous capture to finish. Move the old mod folder out of Mods and transfer your existing private `CaptureRoot.txt` to the replacement. Keep the capture volume mounted.

## Check a session

Start the game, enter a disposable city, place a building and quit normally. Wait for `manifest.json` in the new session directory before moving files. Inspect `session.json` and `native.jsonl` locally. Check for completion, dropped events and observer errors before interpreting a run. A missing event can result from loading, sampling intervals, shutdown or queue limits. An observed component change alone cannot establish player intent.

The gameplay profile follows building work, placement, resources and campaign activity. Coverage varies by scenario. Inspect `Trace.json` before use. Detailed records may include object identifiers, geometry and timing. `FrostFramework.log` and `ConsoleOutput.html` can contain names, paths, identifiers and free text. Treat the entire folder as sensitive. Never attach raw captures, configuration paths or logs to public issues. Share only reviewed aggregate counts.

To stop recording, close the game, wait for the manifest and move FrostTrace out of Mods. Existing recordings remain on disk under your control.
