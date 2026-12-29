# Tools, recorded observations and community work

<!-- FrostLibrary topics: GameSystems, FrostFramework, FrostTrainer, FrostMultiplayer, BridgeAndTransport, SaveSystem, Observation, Community -->

## Framework and platform scope

On macOS, FrostFramework 0.6 targets Steam 1.6.1. The compatibility field stays at `build=14`. The [SHA-256 checksums](../../downloads/SHA256SUMS) identify the exact public package. The source-only ZIP contains 206 files. Isolated checks covered local compilation, helper signatures, the behavior VM, installation and recovery. With Frost162 1.0.1, the Winterhome introduction played through to the city. Both processes exited normally and the integrity checks passed. The log recorded two video resync events with no visible playback issue. The [day-one reload](play-tests.md#building-materials-after-a-reload) ran with Frost162 1.0.0. The larger [composition tests](engine.md#combining-mods-on-macos) ran offline.

Windows x64 targets Steam 1.6.2 build 20303936. A ROG Ally on NTFS automatically loaded FrostTrainer 1.4.0 in a city. When a library remained in use at exit, the next launch removed the previous session before starting a new one.

Both b12 readers accepted the same compatible single-mod data ZIP directly in `Mods`. The comparison ran nine unchanged export packages through both readers and checked composition against the target installation. The tested packages included scenes, building types and behavior data. Each native library uses the ABI of its host.

On 21 December, the earlier r4.60 Windows build showed the readiness indicator on a ROG Ally. It loaded Test Canyon and Pass of the Dreadnought in separate Endurance sessions and removed the supplements at each exit. The macOS reader also composed both city ZIPs in an isolated installation with Frost162. In-game construction and save/reload were outside those Windows runs.

The earlier b12 installation checks verified 129 files on the Mac and 94 on the Ally. The Windows editor and companion utilities were exercised under CrossOver and in isolated tests. The two Windows 0.1.0 companion utilities require the earlier interpreter layout. [Release downloads](../../README.md#source-and-downloads) · [Framework checks](../../FrostFramework/README.md#verify-the-published-files)

## FrostTrainer

The macOS build exposes resource adjustments and city controls in the HUD. A recorded command is evidence that the action was accepted. Comparing inventory in the same window and during pause helps attribute the actual resource change. Research or gathering multipliers need separate measurements for workforce and elapsed time. The Windows native panel opened in a city and logged nine successful resource and morale actions. Camera behavior and rate multipliers still need separate checks. [FrostTrainer](../../FrostFramework/Mods/FrostTrainer/)

## FrostMultiplayer and transport

Two Cities runs a local simulation on each Mac. One City shares selected operations while the local simulations continue to execute separately. The host can serve as the reference for supported resource exchanges. Acknowledgements describe transfer outcomes and are important when a peer disconnects. Matching balances at one point are insufficient to establish agreement on weather, jobs, laws or future events. [FrostMultiplayer guide](../multiplayer.md) · [Transport source](../../FrostFramework/Mods/FrostMultiplayer/Transport.h)

## Saves and observation

A save block can change size or content between comparable snapshots. A same-size block can hold different values. Compare across the same game build and a continuous session segment before assigning a difference to a system. A reload is separate from an independent run. Use stable building or entity identity to distinguish placement, an upgrade, an entity restored from a save and dismantling.

In the historical 14-session sample, the review counted 514 construction starts, 97 upgrades, eight stage completions and 117 confirmed dismantlements. Of the 514 starts, 460 completed, 53 were cancelled and one had no recorded outcome. One On The Edge sample reconciled a count of four initial buildings, 63 starts and 22 removals with 45 final buildings. Twenty upgrades retained their existing identities.

A later save review matched 248 complete reports across 13 sessions and 222 intervals. It counted only chronological comparisons within the same continuous segment. A report of serialization sizes is evidence about the sampled blocks and interval.

Report a representative result with the build, scenario, difficulty, action and observed result. The public notes give aggregates and matched outcomes from recorded sessions. [Coverage methodology and the Tent comparison](../progress.md)

## Community interoperability

Community mods and format notes help identify compatibility questions. Match the target edition and version before comparing archives. In a Windows Solitude 5.1 comparison, an adapted local profile reconstructed 49 of 51 selected target configurations byte for byte. Automatons and Modifiers remained separate gaps. The result supports those format checks for that input. Use the mod author's distribution and respect its terms. [Third-party notices](../../FrostFramework/Notices.txt)

[Research library](README.md)
