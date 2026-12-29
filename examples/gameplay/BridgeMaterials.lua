-- Reduce the wood and steel needed to build a bridge.
local B = FFCore.get("FrostBuildings")
B.apply("demo_bridge_materials", {
    B.modify("Bridge", {construction={wood=180, steel=120}})
})
