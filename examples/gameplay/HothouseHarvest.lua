-- Double the standard Hothouse recipe output.
local E = FFCore.get("FrostEconomy")
E.apply("demo_hothouse_harvest", {
    E.modify("recipe/Plantation_Food", {production={raw_food=2}})
})
