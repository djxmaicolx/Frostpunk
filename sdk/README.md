# FrostFramework SDK

Use the [examples](../examples/) to build one data mod, or the [gameplay guide](../docs/gameplay.md) to create and combine numeric presets. Run the commands below from the repository root using Python 3.9 or later.

```sh
python3 -B sdk/pack_example.py InsulatedFrames InsulatedFrames.zip
python3 -B sdk/export.py --framework downloads/FrostFramework-0.6-macOS.zip --plans examples/Gameplay.json
python3 -B -m unittest discover -s sdk -p 'test_*.py'
```

The [exporter](export.py) verifies the macOS ZIP checksum before reading its profile. A JSON check runs offline. Exporting trusted Lua scripts also requires a local LuaJIT 2.1 library that matches the Python process. The [Lua registry](../FrostFramework/Core/Content.lua) defines the building and economy operations. The [reader](../FrostFramework/Developer/AppEntry/gameplay_resources.py) validates enabled values against the profile and tracks the owner of each field.

## Choose a format

| Goal | Start here | Output |
| --- | --- | --- |
| Change a cost or recipe | [Tent](../examples/Tent.lua) · [Kitchen](../examples/Kitchen.lua) | A single `Gameplay.json` with one or more owners. Exports start disabled. |
| Add a law, research project, street or menu layout | [Source examples](../examples/) · [Packer](pack_example.py) | A ZIP with one folder named after the mod ID, a manifest and the declared data. |
| Inspect a HUD integration | [CityHUD](CityHUD.h) · [FrostTrainer](../FrostFramework/Mods/FrostTrainer/) | A native module for the target platform. |
| Test building logic | [Behavior VM](Behaviors/) · [Building checks](Behaviors/check_building.py) | Programs for the dedicated Lua 5.4.8 runtime. The Windows builds retain their 256-node graph limit. |

### Conflicts

Combine JSON presets with `--plans` to check every entry together, including disabled ones. A duplicate owner or two changes to the same field stop the merge. At game startup, [SessionComposer](../FrostFramework/Developer/AppEntry/session_composer.py) also tracks conflicts across packages. Preserve the two owner IDs in any issue report.

The SDK can validate a data package without launching the game. Only a play test can establish its actual effects, save compatibility and removal behavior. [Verification commands](../FrostFramework/README.md#verify-the-published-files)
