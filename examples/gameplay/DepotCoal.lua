-- Increase the coal capacity of a standard depot from 900 to 1200.
local E = FFCore.get("FrostEconomy")
E.apply("demo_depot_coal", {
    E.modify("ResourceDepot", {capacity={coal=1200}})
})
