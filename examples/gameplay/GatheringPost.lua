-- Adjust wood and steel gathering at the same post.
local E = FFCore.get("FrostEconomy")
E.apply("demo_gathering_post", {
    E.modify("GatheringPost", {gathering={wood=9, steel=6}})
})
