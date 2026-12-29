-- Reduce Bathhouse coal upkeep from 3 to 2.
local E = FFCore.get("FrostEconomy")
E.apply("demo_bathhouse_fuel", {
    E.modify("Bathhouse", {upkeep={coal=2}})
})
