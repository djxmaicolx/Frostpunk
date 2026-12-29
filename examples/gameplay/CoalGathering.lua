-- Raise the coal gathering value from 24 to 30.
local E = FFCore.get("FrostEconomy")
E.apply("demo_coal_gathering", {
    E.modify("GatheringPost", {gathering={coal=30}})
})
