-- Increase all five standard depot capacities by half.
local B = FFCore.get("FrostBuildings")
B.apply("demo_depot_expansion", {
    B.modify("ResourceDepot", {capacityMultiplier=1.5})
})
