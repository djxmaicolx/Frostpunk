"""Inspect a trusted Lua SDK example using a local LuaJIT library."""
import argparse
from pathlib import Path

from export import execute

SDK = Path(__file__).resolve().parent
EXAMPLES = SDK.parent / "examples/preview"


def inspect(lib, name):
    """Run one preview in a fresh registry and print the resulting data."""
    script = (EXAMPLES / (name + ".lua")).read_text(encoding="utf-8")
    profile = (SDK / "Profile.lua").read_text(encoding="utf-8")
    content = (SDK / "Content.lua").read_text(encoding="utf-8")
    code = """
local registry = {}
local core = {ready=true, version="0.1.0",
    register=function(k,v) registry[k]=v end,
    get=function(k) return registry[k] end}
local function profile()
""" + profile + """
end
local function install(...)
""" + content + """
end
install(core, profile())
local function run()
""" + script + """
end
setfenv(run, {FFCore={get=core.get}})
local function render(item)
    if type(item) ~= "table" then return tostring(item) end
    local keys = {}
    for key in pairs(item) do keys[#keys+1]=key end
    table.sort(keys)
    local result = {}
    for _, key in ipairs(keys) do
        result[#result+1] = tostring(key) .. " = " .. render(item[key])
    end
    return "{ " .. table.concat(result, ", ") .. " }"
end
return render(run())
"""
    return execute(lib, code, 1)[0]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--luajit", type=Path, required=True, help="Local LuaJIT 2.1 library")
    parser.add_argument("example", choices=sorted(f.stem for f in EXAMPLES.glob("*.lua")))
    args = parser.parse_args()
    try:
        print(inspect(args.luajit, args.example))
    except (OSError, ValueError, RuntimeError) as error:
        parser.error(str(error))


if __name__ == "__main__":
    main()
