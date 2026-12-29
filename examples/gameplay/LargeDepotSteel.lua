-- Increase large depot steel capacity from 1200 to 1500.
local E = FFCore.get("FrostEconomy")
E.apply("demo_large_depot_steel", {
    E.modify("ResourceDepotBig", {capacity={steel=1500}})
})
