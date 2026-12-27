# FrostLibrary research notes

FrostLibrary 2.0 documents how the original Frostpunk stores data, starts a game session and applies changes from mods. This public edition collects the findings by topic and links to the readers, examples and tools available in this repository. Most engine findings use Steam macOS 1.6.1. Windows observations identify their own builds and test environment.

## December update

- **In play.** A day-one save restored three construction materials after their quantities changed. The campaign selector returned to the original group, and the game closed normally. [Test sequence and limits](play-tests.md#building-materials-after-a-reload)
- **In the editor.** The macOS 0.40.0 tests cover [building and recipe changes](city.md#block-programs-and-project-review), [campaign branches](campaigns.md#campaign-authoring) and [streets and extraction sites](maps.md#streets-and-extraction-sites). Each still needs a game test with its own export.
- **In the framework.** The macOS 0.6 reader composed five kinds of changes together and detected overlapping edits. [Composition and conflicts](engine.md#combining-mods-on-macos)
- **In the catalog.** The [200-system review](../progress.md) found 83 systems with a specific result in play and 20 with an observed mod change. The [58 capabilities](../progress.md#capability-inventory) measure individual operations across eight areas.

## Chapters

| Chapter | Topics |
| --- | --- |
| [Gameplay test record](play-tests.md) | Storage, recipes, industry, construction, research, evacuation and reloads, with evidence for the public examples |
| [Development milestones](milestones.md) | Versioned results from the original entry point through the current public releases |
| [Coverage and evidence](../progress.md) | Score, scoring method, play observations and representative mod tests |
| [The 200-system catalog](systems.md) | Engine class, play evidence, structural evidence and modification evidence for every system ID |
| [Engine and resources](engine.md) | Research method, lifecycle, native integration, event receivers, Lua bridges, archives, diagnostics and compatibility |
| [City systems](city.md) | Buildings, recipes, economy, difficulty, weather, population, abilities, behavior and simulation |
| [Campaign rules](campaigns.md) | Scenarios, laws, technology, unlocks, game events, dilemmas, quests, tutorials and messages |
| [Maps, models and rendering](maps.md) | Scenes, templates, building placement, material previews and FrostMapEditor |
| [User interface](interface.md) | Front end, HUD, input, city panels, recipes, property binding and localization |
| [Tools, observations and community work](tools.md) | Framework, Trainer, Multiplayer, saves, interoperability and examples |

## Reading the evidence

- **Static** findings come from a known file format or the inspected game build.
- **Offline** findings include round-trip serialization, local generation, simulations and isolated installation checks.
- **In play** means a result was witnessed or measured during a game session. Comparisons carry their own scenario, mod version and control conditions.

The documentation uses aggregate data and versioned observations. The underlying recordings can include save, machine and account information. The [installation guide](../install.md) explains how to run the public examples using a local Steam installation.

[Back to the project](../../README.md)
