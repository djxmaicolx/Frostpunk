-- Raise the steel-only output in On The Edge from 8 to 10.
local E = FFCore.get("FrostEconomy")
E.apply("demo_steel_shipment", {
    E.modify("recipe/[Reconquest]Vault_Steel", {production={steel=10}})
})
