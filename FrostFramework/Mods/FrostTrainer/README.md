# FrostTrainer 1.4.0

[Download for macOS and Windows](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/downloads/FrostTrainer-1.4.0.zip) · [Checksums](../../../downloads/SHA256SUMS) · [Install FrostFramework 0.6](../../../docs/install.md)

With [FrostFramework 0.6](../../../docs/install.md) installed, extract the complete `FrostTrainer` folder into `FrostFramework/Mods/` and start the game. The folder contains one manifest and both native libraries. In a city, use the hammer below Settings. On Windows, use a borderless window and a mouse.

Try resource and morale changes on a disposable save. Set research and gathering back to ×1 for normal speed. Removing the mod leaves changes already saved in a city in place.

## Windows gathering fix

This revision keeps the 1.4.0 version number. Its [ZIP checksum](../../../downloads/SHA256SUMS) starts with `ae8d26f0`. The updated Windows library reads the gathering multiplier from the hourly accumulator and checks for new work assignments each tick. The waiting message means no gathering sources are active. The macOS library is unchanged.

The macOS host targets Steam 1.6.1 on x86_64, including Rosetta. The Windows host targets Steam 1.6.2 x64 build 20303936. Offline tests confirmed package discovery on both platforms. A previous Windows city test covered the hammer, panel and nine actions. The new download still needs in-game checks, including hourly production at ×1, ×2 and ×1 under the same shift and staffing, and camera controls.

## Build from the repository root

Use macOS with Apple Command Line Tools, Python 3.12 and Zig 0.14.1. Choose an empty output directory.

```sh
mkdir build-trainer
python3.12 -IB FrostFramework/Mods/FrostTrainer/build.py build-trainer
cmp build-trainer/FrostTrainer-1.4.0.zip downloads/FrostTrainer-1.4.0.zip
```
