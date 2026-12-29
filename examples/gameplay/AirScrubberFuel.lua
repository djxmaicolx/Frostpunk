-- Reduce Air Scrubber coal upkeep from 25 to 20.
local E = FFCore.get("FrostEconomy")
E.apply("demo_air_scrubber_fuel", {
    E.modify("AirScrubber", {upkeep={coal=20}})
})
