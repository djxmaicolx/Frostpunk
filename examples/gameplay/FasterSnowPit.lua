-- Shorten Snow Pit construction by 25 percent.
local B = FFCore.get("FrostBuildings")
B.apply("demo_faster_snow_pit", {
    B.modify("SnowPit", {construction={timeMultiplier=0.75}})
})
