-- Reduce the Beacon steel cost from 35 to 30.
local B = FFCore.get("FrostBuildings")
B.apply("demo_beacon_steel", {
    B.modify("Beacon", {construction={steel=30}})
})
