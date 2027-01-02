# FrostFramework SDK

Use the [examples](../examples/) to build one data mod, or the [gameplay guide](../docs/gameplay.md) to create and combine numeric presets. Run the commands below from the repository root using Python 3.9 or later.

```sh
python3 -B sdk/pack_example.py InsulatedFrames InsulatedFrames.zip
python3 -B sdk/export.py --framework downloads/FrostFramework-0.6-macOS.zip --plans examples/Gameplay.json
python3 -B -m unittest discover -s sdk -p 'test_*.py'
```

The [exporter](export.py) checks the exact [macOS 0.6 ZIP](../downloads/FrostFramework-0.6-macOS.zip) before reading its profile. The matching Windows package uses the same core files. A build number alone cannot identify the correct revision. A JSON check runs offline. Exporting trusted Lua scripts also requires a local LuaJIT 2.1 library that matches the Python process. The [Lua registry](../FrostFramework/Core/Content.lua) defines the building and economy operations. The [reader](../FrostFramework/Developer/AppEntry/gameplay_resources.py) validates enabled values against the profile and tracks the owner of each field.

## Choose a format

| Goal | Start here | Output |
| --- | --- | --- |
| Change a cost or recipe | [Tent](../examples/Tent.lua) · [Kitchen](../examples/Kitchen.lua) | A single `Gameplay.json` with one or more owners. Exports start disabled. |
| Change a configuration field | [System recipes](#build-a-configuration-template-from-code) · [Packer](pack_system.py) | One ZIP for a selected system on macOS. |
| Inspect a plan, asset or recipe | [Preview examples](../examples/README.md#inspect-a-lua-plan) | Data returned by the SDK in memory. |
| Simulate a timer or a city event | [Behavior examples](../examples/README.md#simulate-a-behavior) | A trace of states and messages. |
| Add a law, research project, street or menu layout | [Source examples](../examples/) · [Packer](pack_example.py) | A ZIP with one folder named after the mod ID, a manifest and the declared data. |
| Inspect a HUD integration | [CityHUD](CityHUD.h) · [FrostTrainer](../FrostFramework/Mods/FrostTrainer/) | A native module for the target platform. |
| Test building logic | [Behavior VM](Behaviors/) · [Building checks](Behaviors/check_building.py) | Programs for the dedicated Lua 5.4.8 runtime. The two framework builds share [runtime.lua](Behaviors/runtime.lua). Only the separate Windows 0.39.0 editor uses the [earlier runtime](Behaviors/runtime_editor_039.lua) with its 256-node limit. |

## Build a configuration template from code

[System recipes](../FrostEditor/Build/Systems.json) define 149 individual settings for Steam Frostpunk 1.6.1 on macOS. The [system packer](pack_system.py) reads that catalog directly. You can build the published example values with Python 3.9 or later, without a game installation.

```sh
python3 -B sdk/pack_system.py --list
python3 -B sdk/pack_system.py 002 StartingCoal.zip
```

The list shows each ID, field, original value and example value. System 002 changes the starting coal bonus on Easy in A New Home from 60 to 600. The ZIP contains `system_002/mod.json` and one [FrostConfig/1](../FrostFramework/Developer/AppEntry/frostconfig.py) document. To build the same example in Python, run this from the repository root with `sdk` on your module search path.

```python
from pathlib import Path
from pack_system import build

with Path("StartingCoal.zip").open("xb") as output:
    output.write(build("002"))
```

For a custom value, pass the path to your installed macOS framework. The packer reads the original resource, checks the field and value range, and computes the resulting hash. It writes only the requested ZIP. Replace the path below with your own.

```sh
python3 -B sdk/pack_system.py 002 CustomCoal.zip --value 425 --framework "/path/to/Frostpunk/FrostFramework"
```

Use a new output file. Keep only one ZIP per system ID in `FrostFramework/Mods`. With FrostFramework installed, copy the finished ZIP into `FrostFramework/Mods` while the game is closed and start the game. Test the change in a fresh city on the intended scenario and difficulty. For system 002, compare the starting coal with the same scenario and difficulty before and after the change.

The 149 examples passed offline composition with FrostFramework 0.6 on macOS and Frost162 1.0.1. The checks cover the package, resource hashes and edits. The game effects need individual play tests. These recipes target macOS 1.6.1. System 139 changes the building limit. Use a single owner for that field.

## Conflicts

As the author, combine JSON presets with `--plans` to check every entry together, including disabled ones. A duplicate owner or two changes to the same field stop the merge. The export is a draft with all owners disabled. Set `enabled` to `true` for the intended owners before sharing the finished `Gameplay.json`. A player can then place it in `FrostFramework/Mods` and start the game. At game startup, [SessionComposer](../FrostFramework/Developer/AppEntry/session_composer.py) also tracks conflicts across packages. Preserve the two owner IDs in any issue report.

The SDK can validate a data package without launching the game. Only a play test can establish its actual effects, save compatibility and removal behavior. [Verification commands](../FrostFramework/README.md#verify-the-published-files)
