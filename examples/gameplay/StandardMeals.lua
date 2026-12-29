-- Change both sides of the standard cookhouse recipe.
local E = FFCore.get("FrostEconomy")
E.apply("demo_standard_meals", {
    E.modify("recipe/Canteen_FoodRations_standard", {consumption={raw_food=3}, production={food_rations=6}})
})
