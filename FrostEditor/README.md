# FrostEditor 0.39.0

The macOS application uses Swift, AppKit, WebKit and Metal. [Windows](Windows/) contains the x64 launcher and local browser editor. Both editions share editable project and mod export formats for supported data changes. See the [download and compatibility table](../README.md#source-and-downloads).

## Build inputs

- macOS arm64 requires macOS 14 or later, Apple Command Line Tools, Python 3.12 and the local b7 and b8 framework contract archives. `python3.12 -B FrostEditor/build.py --help` lists the inputs, including the local Creator reference and a separate output app path. The historical contract archives and Creator reference are local build inputs.
- The Windows data editor builder takes the [Windows b12 ZIP](../downloads/FrostFramework-0.6-b12-Windows.zip), a catalog generated from a compatible local game installation and a new output ZIP path. It uses Python and Zig. The [reader](Readers/catalog_export.py) reads the catalog from the game app selected with `FROSTPUNK_APP` and the prepared local index selected with `FROST_INDEX`.

The macOS source preview uses local game resources at runtime. The Windows download is the data edition. The Windows and macOS tools have different native features.
