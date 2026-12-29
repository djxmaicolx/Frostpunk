-- Request the dependent technology first and let the SDK order the plan.
local tech = FFCore.get("FrostTech")
return tech.plan("construction", {
    {id="frames", base="R 1_Sawmill", title="Laminated frames", requires={"@mill"}},
    {id="mill", base="R 1_Sawmill", title="Timber workshop"}
})
