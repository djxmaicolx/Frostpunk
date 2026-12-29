-- Change both material costs of the Public House.
local B = FFCore.get("FrostBuildings")
B.apply("demo_public_house", {
    B.modify("PublicHouse", {construction={wood=15, steel=8}})
})
