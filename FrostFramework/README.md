# FrostFramework 0.6 b12 source

- [Bootstrap](Bootstrap/), [Lua core](Core/), and [loader](loader.lua) implement the common runtime.
- [AppEntry](Developer/AppEntry/) contains the macOS host source, native interfaces, and data preparation.
- [Windows](Windows/) contains the x64 host and the [shared native panel and browser utilities](Windows/Utilities/).
- [Frost162](Updates/Frost162/) is the optional, unofficial 1.6.2 update for macOS.
- [Mods](Mods/) contains the native macOS utilities and FrostMultiplayer. The [SDK](../sdk/) and [examples](../examples/) contain authoring interfaces and presets.

For installation, use the [download table](../README.md#source-and-downloads) and [installation guide](../docs/install.md). This checkout contains the released macOS runtime sources and the development sources for the Windows host. Rebuilding the complete macOS distribution also requires the local release inputs and original game files used by the build. Installation uses the packaged profiles and helpers.

## Verify the published files

Run these commands from the repository root.

```sh
python3 -B FrostFramework/check.py
(cd downloads && shasum -a 256 -c SHA256SUMS)
python3 -B sdk/export.py --framework downloads/FrostFramework-0.6-b12-macOS.zip --plans examples/Gameplay.json
```

The check validates the published ZIP inventory, package manifests, the Windows tool sources embedded in the utility packages and the example preset. See [third-party notices](Notices.txt) and the [Windows loader license](Windows/LICENSE-UAL.txt).

## Build on Windows x64 or cross-compile

The framework builder takes the matching macOS b12 package, the pinned embeddable Python ZIP from python.org, the pinned Ultimate ASI Loader x64 ZIP and an existing output directory. It uses Zig and the [Lua behavior source](../sdk/Behaviors/).

```sh
python3 -B FrostFramework/Windows/build.py downloads/FrostFramework-0.6-b12-macOS.zip \
  /path/to/python-3.13.12-embed-amd64.zip /path/to/Ultimate-ASI-Loader-NoPDB_x64.zip /path/to/output
python3 -B FrostFramework/Windows/Utilities/build.py --help
```

The utility builder uses the released Windows framework ZIP and compiles the corresponding native panel with Zig.
