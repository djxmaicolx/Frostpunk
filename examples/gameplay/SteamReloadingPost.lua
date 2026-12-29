-- Change only coal gathering at the Steam Reloading Post.
local E = FFCore.get("FrostEconomy")
E.apply("demo_steam_reloading_post", {
    E.modify("ReloadingPostUniversalSteam", {gathering={coal=36}})
})
