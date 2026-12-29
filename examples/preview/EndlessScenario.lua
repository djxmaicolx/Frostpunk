-- Inspect a scenario plan with a law and a research project.
local scenarios = FFCore.get("FrostScenarios")
return scenarios.plan("north", {
    id="ridge", base="endless/Endurance", title="North Ridge",
    laws={{id="kitchen", base="[Adaptation- level 0] Poor Soup", title="Community kitchens"}},
    tech={{id="saw", base="R 1_Sawmill", title="Winter sawmill"}}
})
