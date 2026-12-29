-- Change construction costs while keeping the Steam Core requirement.
local B = FFCore.get("FrostBuildings")
B.apply("demo_air_scrubber", {
    B.modify("AirScrubber", {construction={steel=40, wood=20}})
})
