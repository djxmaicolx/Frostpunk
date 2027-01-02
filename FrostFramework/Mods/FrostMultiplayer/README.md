# FrostMultiplayer 0.17.0 alpha for macOS

Two Cities lets each player run a separate Frostpunk city. Send messages, ask for help and trade resources with a trusted partner. The game clocks, decisions and saves remain local to each Mac. One City is experimental and the two simulations can diverge.

[Download the Mac alpha](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/downloads/FrostMultiplayer-0.17.0-alpha-macOS.zip) · [Check the ZIP](../../../downloads/SHA256SUMS) · [Multiplayer guide](../../../docs/multiplayer.md)

## Play a test session

Both players need the same Mac alpha and compatible FrostFramework 0.6 installations. This release uses FBP1 v17 and rejects 0.16.1 clients. Use separate Steam accounts, a trusted connection and disposable saves. A peer can affect inventory or place buildings. Disconnecting does not undo those changes. Scenario selectors such as Site113 conflict with the multiplayer lobby. Use a separate profile for those campaigns.

1. With the game closed, extract the ZIP into `FrostFramework/Mods/` and open Frostpunk. The ZIP contains `FrostMultiplayer/mod.json` and `FrostMultiplayer/mod.dylib`.
2. Both players choose **Multiplayer → Two Cities**. In the Spanish menu, choose **Multijugador → Dos ciudades**.
3. The host chooses **Create game → A New Home → Create room**. The guest opens **Join → Invitations**. Send an invitation and check the player, mode and scenario before accepting. A Steam invitation expires after 45 seconds. For a trusted private LAN, use the other Mac's private IPv4 address and TCP port 27020.
4. The guest marks their city ready. The host starts the game. Wait until both cities have loaded and the Trade tab shows two resource columns. A dash means that the reading is missing or stale.
5. Pause both cities, check the balances and offer one unit of wood. With space available, an accepted trade should debit the sender once and credit the recipient once. Reject a second offer and verify that neither balance changes.

Trade receipts and pending deliveries last only for the current session. If the connection fails after a debit, compare both inventories before sending again. The sender cannot infer a refund from a timeout. Paired saves and recovery across sessions are outside this alpha.

## What has been checked

The room opened on one Mac with an earlier framework and Frost162 1.0.0. The current reader pair needs a new in-game check on two Macs with Frost162 1.0.1. The checks below cover packaging, room options and simulated transfers. They do not establish multiplayer save compatibility or a complete two-player session.

## Build and test

From this directory on a Mac with Python 3.12 and Apple Command Line Tools, choose an unused output directory. The packaging check also reads the matching FrostTrainer 1.4.0 ZIP in `downloads/`. It verifies the multiplayer mod both alone and alongside the trainer.

```sh
mkdir build
python3.12 -B package_alpha.py build
cmp build/FrostMultiplayer-0.17.0-alpha-macOS.zip ../../../downloads/FrostMultiplayer-0.17.0-alpha-macOS.zip
for name in room_options endurance session
do
  clang -arch x86_64 -Wall -Wextra -Werror -Wno-unused-function \
    -fsanitize=address,undefined -fno-sanitize-recover=all \
    "tests/$name.c" -o "build/$name"
done
build/room_options
build/endurance
python3.12 -B tests/view.py build --compile-only 0
```

The room test covers 229,376 combinations. The endurance test uses two simulated peers and includes lost receipts, duplicates, full stores, delayed acceptance and disconnection. The view test builds an offline fixture with synthetic addresses and account numbers. Run the separate `session` test with the path to your own Mac game's x86_64 `libsteam_api.dylib` to check exported functions and loopback transport. The fixture library in the build directory is for view tests only.
