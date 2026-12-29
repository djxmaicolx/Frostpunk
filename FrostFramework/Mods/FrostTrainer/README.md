# FrostTrainer 1.4.0

[Download for macOS and Windows](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/downloads/FrostTrainer-1.4.0.zip) · [Checksums](../../../downloads/SHA256SUMS) · [Install FrostFramework 0.6](../../../docs/install.md)

1. Close Frostpunk and FrostShell. Move older copies of FrostTrainer out of `Mods`.
2. Extract the entire `FrostTrainer` folder into `FrostFramework/Mods`. Keep `mod.json`, `mod.dll` and `mod.dylib` together. The game selects the library for your platform.
3. Launch Frostpunk normally. On Windows, use a borderless window and a mouse. In a city, use the hammer below Settings. On a fresh installation the mod loads automatically. Check earlier preferences in `Mods/Enabled.json` if you previously disabled it.

Use a disposable save to try resource or morale changes. Restore research and gathering to ×1 for normal speed. Removing the mod does not undo changes saved in a city.

The macOS host targets Steam 1.6.1 on x86_64, including Rosetta. The Windows host targets Steam 1.6.2 x64 build 20303936. The Windows city test covered the hammer, panel and nine actions. Rate multipliers and camera behavior still need testing on Windows.

## Build from the repository root

Use macOS with Apple Command Line Tools, Python 3.12 and Zig 0.14.1. Choose an empty output directory.

```sh
mkdir build-trainer
python3.12 -IB FrostFramework/Mods/FrostTrainer/build.py build-trainer
cmp build-trainer/FrostTrainer-1.4.0.zip downloads/FrostTrainer-1.4.0.zip
```
