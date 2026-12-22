# Tools, recorded observations and community work

<!-- FrostLibrary topics: GameSystems, FrostFramework, FrostTrainer, FrostMultiplayer, BridgeAndTransport, SaveSystem, Observation, Community -->

## Framework and platform scope

FrostFramework 0.6 b12 has a macOS host for Steam 1.6.1 and a Windows x64 host for Steam 1.6.2 build 20303936. The Windows host and utility panels were tested under CrossOver and in isolated checks. Native Windows and current in-game checks remain pending. A compatible data mod can target both readers, while a native library uses the ABI of the host for which it was built. [Release downloads](../../README.md#source-and-downloads) · [Framework checks](../../FrostFramework/README.md#verify-the-published-files)

## FrostTrainer

The macOS build exposes resource adjustments and city controls in the HUD. A recorded command is evidence that the action was accepted. Comparing inventory in the same window and during pause helps attribute the actual resource change. Research or gathering multipliers need separate measurements for workforce and elapsed time. The Windows utility exports a supported configuration change for the next launch. [FrostTrainer](../../FrostFramework/Mods/FrostTrainer/)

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
