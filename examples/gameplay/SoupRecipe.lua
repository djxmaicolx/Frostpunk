-- Set soup output to six rations for the same two raw food.
local E = FFCore.get("FrostEconomy")
E.apply("demo_soup_recipe", {
    E.modify("recipe/Canteen_FoodRations_soup", {production={food_rations=6}})
})
