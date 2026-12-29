-- Define two local actions for a selector. A host must handle the actions.
local ui = FFCore.get("FrostUI")
return ui.selector({
    template="ui/menu/mainmenuendlessmodeselection.binarytemplate",
    title="Choose a route",
    options={
        {action="ridge", title="Ridge", light="ui/menu/endless/city_choise_buildeers_left.texture"},
        {action="valley", title="Valley", light="ui/menu/endless/city_choise_buildeers_right.texture"}
    }
})
