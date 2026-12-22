# FrostLibrary research notes

FrostLibrary documents how the original Frostpunk stores data, starts a game session and applies changes from mods. This public edition collects the findings by topic and links to the readers, examples and tools available in this repository. Most engine findings use Steam macOS 1.6.1. Windows observations identify their own builds and test environment.

| Chapter | Topics |
| --- | --- |
| [Gameplay test record](play-tests.md) | Measured storage, recipes, industry, construction, research and evacuation; evidence for the public examples |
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

The documentation uses aggregate data and versioned observations. The underlying recordings can include save, machine and account information. To run the public examples, use your own Steam installation and the [installation guide](../install.md).

[Back to the project](../../README.md)
