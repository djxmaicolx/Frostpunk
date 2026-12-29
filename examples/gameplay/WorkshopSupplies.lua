-- Set input and output quantities for the basic augmentation parts recipe.
local E = FFCore.get("FrostEconomy")
E.apply("demo_workshop_supplies", {
    E.modify("recipe/Augmentation_parts", {consumption={steel=8}, production={augmentation_parts=2}})
})
