-- Register an edit, inspect the proposed cost and remove the owner.
local buildings = FFCore.get("FrostBuildings")
local original = buildings.get("Tent").construction.wood
buildings.apply("timber_test", {
    buildings.modify("Tent", {construction={wood=7}})
})
local preview = buildings.preview("Tent").construction.wood
local removed = buildings.remove("timber_test")
local restored = buildings.preview("Tent").construction.wood
return {original=original, preview=preview, removed=removed, restored=restored}
