-- Reduce the wood cost of a Bunkhouse from 20 to 16.
local B = FFCore.get("FrostBuildings")
B.apply("demo_bunkhouse_timber", {
    B.modify("Bunkhouse", {construction={wood=16}})
})
