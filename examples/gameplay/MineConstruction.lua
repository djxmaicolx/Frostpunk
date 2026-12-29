-- Reduce the Coal Mine construction cost while keeping its Steam Core requirement.
local B = FFCore.get("FrostBuildings")
B.apply("demo_mine_construction", {
    B.modify("CoalMine", {construction={wood=20, steel=8}})
})
