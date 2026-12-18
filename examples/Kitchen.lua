-- Keep the standard recipe at two raw food and change only the output.
local E = FFCore.get("FrostEconomy")
E.apply("kitchen_output", {E.modify("recipe/Canteen_FoodRations_standard", {production={food_rations=7}})})
