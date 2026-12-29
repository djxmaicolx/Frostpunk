-- Set three gathering rates for the regular reloading post.
local E = FFCore.get("FrostEconomy")
E.apply("demo_reloading_post", {
    E.modify("ReloadingPostUniversal", {gathering={wood=16, steel=6, coal=25}})
})
