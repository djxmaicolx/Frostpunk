# FrostMultiplayer 0.16.1 · Experimental alpha

Use two Macs with Steam Frostpunk 1.6.1, separate Steam accounts, matching expansions, FrostFramework r4.21 in AUTO mode and this same build. Play only with someone you trust. **Back up your saves and use disposable new cities.** Both games can autosave. A peer can affect your inventory and place buildings. Disconnecting does not undo those changes.

![FrostMultiplayer two-city lobby preview](images/multiplayer-preview.png)

The lobby supports separate Join and Create flows.

![FrostMultiplayer join screen](images/multiplayer-join.png)

![FrostMultiplayer create screen](images/multiplayer-create.png)

## Install and check the menu

Close the game. Move any previous FrostMultiplayer folder out of Mods. Extract the archive and place `FrostMultiplayer` in `FrostFramework/Mods/` with `mod.json`, `mod.dylib` and `README.md` directly inside. Launch normally. The framework respects exclusions and pinned versions.

Try Multiplayer from the main menu. You can inspect both modes, browse Join and return with Esc without connecting. Under Create, check that the carousel has six stories and eight Endless maps. Both players need the chosen content. Endless supports Endurance, The Builders and Serenity where available. Customize the difficulty before creating a lobby. Survivor is outside this test.

## Two Cities

1. Choose Two Cities on both Macs. The host creates a lobby for A New Home. The guest opens Join. Use Steam friends or exchange Steam IDs privately. The guest must accept the invitation while on Join. Invitations expire after 45 seconds. For a trusted private LAN use the other Mac's private IPv4 address and start LAN hosting before joining. Keep port 27020 off the public Internet.
2. Check both players and the scenario. The guest confirms readiness, authorizing a new game when the host starts. Keep both windows in the foreground and leave the selector alone while loading. Allow up to five minutes. Each player keeps a separate simulation, clock and save.
3. Try Chat. For Trade, wait for both balances, keep storage free and offer one wood. The recipient has six seconds to accept. Stay in the city until the result arrives. Compare both inventories. A lost acknowledgement can leave the deduction in place. A refund may fail when storage is full. **Never repeat an uncertain transfer.**
4. Disconnect from MP when no transfer is pending. Leaving the city view can break the connection.

## One City

Two local simulations run independently. The host is the reference for six resource balances. The guest's stock can increase or decrease in steps of up to 50. Guest changes can be lost. Close the MP panel and keep both cities visible to resume adjustments. Compare a host increase and decrease while paused. If using the trainer, use it only on the host.

Test one tent in clear ground. Compare placement, cost, workers and completion on both screens. Do not retry an unconfirmed placement. A local order can stand even if its peer rejects it. The host controls laws. Effects, streets, upgrades, demolition, heat, research, AI, events and exact time can diverge. There is no single authoritative simulation. Full two-Mac validation of this alpha remains pending.

## Privacy and troubleshooting

Steam and LAN connections expose identifiers or addresses to peers. The optional address book stores up to 128 contacts per account in unencrypted JSON in `~/Library/Application Support/FrostMultiplayer/`. It does not edit your Steam friends. Keep this folder, screenshots, chats and logs private. Removing the mod leaves the address book in place.

After closing, check `FrostFramework/Logs/FrostFramework.log` locally for `MENU_ATTACHED`, `LOBBY_CONNECTED` and `BOTH_CITIES_READY`. Compare `BUILD_SENT` with `BUILD_ACK`. For inventory look for `HOST_STOCK_ROLE`, `HOST_STOCK_APPLY` and `HOST_STOCK_ACK`. States 1–4 mean matched, partial, blocked and uncertain. Stop testing on uncertainty. To remove, close the game, move the mod folder out of Mods and restart in AUTO.

Independent implementation for FrostFramework's mod API. Protocol reference [Fitchers/Frostpunk_multiplayer](https://github.com/Fitchers/Frostpunk_multiplayer/tree/9a059a4), FBP1 v16. The lobby includes custom illustrations. No Steam client or game files are bundled. Cross-platform play is unverified.
