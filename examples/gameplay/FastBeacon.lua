-- Halve Beacon construction time from 1.5 hours to 45 minutes.
local B = FFCore.get("FrostBuildings")
B.apply("demo_fast_beacon", {
    B.modify("Beacon", {construction={timeMultiplier=0.5}})
})
