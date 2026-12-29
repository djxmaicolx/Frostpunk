-- Reduce coal consumption for the first upgraded Automaton recipe.
local E = FFCore.get("FrostEconomy")
E.apply("demo_factory_upgrades", {
    E.modify("recipe/Automatons_upgraded", {consumption={coal=35}})
})
