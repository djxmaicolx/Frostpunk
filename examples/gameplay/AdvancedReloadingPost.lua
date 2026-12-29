-- Change the advanced post without affecting the regular post.
local E = FFCore.get("FrostEconomy")
E.apply("demo_advanced_reloading_post", {
    E.modify("ReloadingPostUniversalAdvanced", {gathering={wood=32, steel=14}})
})
