-- Build a two-step law plan. The second law depends on the first.
local laws = FFCore.get("FrostLaws")
return laws.plan("shelter", {
    {id="canteen", base="[Adaptation- level 0] Poor Soup", title="Shared kitchens"},
    {id="night", base="[Adaptation- level 0] Poor Soup", title="Night meals", requires={"@canteen"}}
})
