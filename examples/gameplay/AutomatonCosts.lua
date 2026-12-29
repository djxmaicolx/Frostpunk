-- Change the basic Automaton recipe while retaining the Steam Core.
local E = FFCore.get("FrostEconomy")
E.apply("demo_automaton_costs", {
    E.modify("recipe/Automatons", {consumption={wood=80, steel=80, coal=40}})
})
