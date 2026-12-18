local B, E = FFCore.get("FrostBuildings"), FFCore.get("FrostEconomy")
return B.apply("winter_balance", {
    B.modify("Tent", {construction={wood=5, timeMultiplier=0.5}}),
    B.modify("ResourceDepot", {capacityMultiplier=2}),
    E.modify("Sawmill", {gathering={wood=10}}),
    E.modify("recipe/Canteen_FoodRations_standard", {
        consumption={raw_food=3}, production={food_rations=7}
    }),
    E.modify("recipe/[Reconquest]Vault_Multitasking", {production={steel=6}}),
})
