-- Reduce the wood and steel needed for a House.
local B = FFCore.get("FrostBuildings")
B.apply("demo_house_materials", {
    B.modify("House", {construction={wood=30, steel=20}})
})
