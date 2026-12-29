-- Build a Medical Post for 20 wood instead of 25.
local B = FFCore.get("FrostBuildings")
B.apply("demo_medical_post", {
    B.modify("MedicalPost", {construction={wood=20}})
})
