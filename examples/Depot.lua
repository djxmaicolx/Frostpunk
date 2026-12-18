-- Double wood storage in a standard depot. Keep other capacities unchanged.
local E = FFCore.get("FrostEconomy")
E.apply("depot_wood", {E.modify("ResourceDepot", {capacity={wood=600}})})
