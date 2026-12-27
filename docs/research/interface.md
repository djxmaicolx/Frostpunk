# Menus, HUD and input

<!-- FrostLibrary topics: MainMenu, HUD, Input, Panels, UIRecipes, UIProperties, Localization, Audio -->

## Main menu and gameplay HUD

FrostEditor can inspect main-menu and scenario views with assets from a local game. The macOS 0.39.0 menu bench checked campaign and Endless selectors, return navigation and settings in a local WebKit view. Interactive behavior in the live game has its own acceptance tests.

FrostFramework composes supported menu and HUD additions from declared recipes. UI element identity, ancestry, visibility and transitions govern which element can be selected. A runtime test should open the game menu or city HUD, interact with the new control, return to its original screen and repeat after a scene change. [Menu templates](../../FrostFramework/Developer/AppEntry/menu_templates.py) · [FrostUI implementation](../../FrostFramework/Developer/AppEntry/frost_ui.py)

FrostEditor's menu authoring tests reconstructed campaign and Endless selectors with local images and UI recipes, including difficulty views. A ninth Endless entry loaded in Endurance alongside the original eight in a macOS development run. Serenity and Builders still need play tests. Development builds also exercised a map selection opening a panel for the selected instance. The remaining work is to check control receivers, navigation transitions and native layout against the individual game destinations.

### Switching campaign groups

In one macOS campaign trial, the selector showed 14 main entries, switched to one custom entry and restored all 14. The same setup restored three material counters from a day-one save. [Measured values and test sequence](play-tests.md#building-materials-after-a-reload)

The shared selector for multiple campaign mods has separate evidence. Offline tests composed `FrostMenu/2` and FrostUI with one shared selector. A live test combining several menus, worlds and campaigns is still pending. [Menu composition](../../FrostFramework/Developer/AppEntry/frostmenu.py)

## Input, panels and property updates

Keyboard and pointer events reach the active screen when the game accepts input. Focus and control ownership can change when a mod switches between the map, city or native HUD. Panel opening, text input and command execution are separate paths. Validate each action on the screen that owns it. [Native input ownership](../../FrostFramework/Developer/AppEntry/Native/InputOwnership.h)

Recipes describe UI structure and properties. A live property update follows the binding and notification path to a control. Opening a screen and locating a property do not establish that a write will be observable. Check the displayed value and restoration after the screen closes. [Recipe reader](../../FrostEditor/Readers/recipe_reader.py) · [Recipe serializer](../../FrostEditor/Readers/recipe_roundtrip.py)

A development trial added a steam control tab to an existing building panel. An early version overlapped the workforce view. A later in-game check showed all three tabs in the same panel, with four rows and two visible actions in the new tab. The city had no coal. Timed resource consumption and action effects were tested separately against simulated inventory. This test establishes the layout for that building.

## The local resource library

FrostEditor 0.40.0 on macOS reads the local resource index in a native SwiftUI library. The reference setup had **40,408 entries, 44,516 paths and 3,566 linked icons**. Rebuilding the index and migrating the previous one produced the same entry count. The local inventory includes historical data, so counts can vary with available inputs. The game assets remain local.

A bilingual search found the House in English and Spanish. The language reader paired 12,944 unambiguous strings by their game keys. Ambiguous names can use context from the laws or events tables. Project identifiers remain stable when the display language changes. The companion HTML view was tested at five window sizes. [Library](../../FrostEditor/NativeLibrary.swift) · [Game labels](../../FrostEditor/GameLabels.swift)

## Localization and sound

Language files carry key bytes and UTF-16 text. Localization validation should cover the real language fallback, and interface tests should check both word length and wrapping at the target scale. Keep user strings and stable resource keys separate. [Localization reader](../../FrostEditor/Readers/frostarchive.py) · [Language table parser](../../FrostFramework/Updates/Frost162/archive_tables.py)

Static audio work identified separate device initialization, a worker queue and a main-thread return path. These observations help place diagnostics. Timing, sound quality and behavior after changing scenes need direct playback checks.

[Research library](README.md)
