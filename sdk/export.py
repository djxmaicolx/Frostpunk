"""Export trusted Lua balance scripts for the English r4.21 preview."""
import argparse
import ctypes as ct
import hashlib
import json
import os
from pathlib import Path
import tempfile
import zipfile


def execute(lib,code,results=8):
    lua = ct.CDLL(str(lib.resolve()))
    state, string, integer = ct.c_void_p, ct.c_char_p, ct.c_int
    lua.luaL_newstate.restype = state
    lua.luaL_openlibs.argtypes = [state]
    lua.luaL_openlibs.restype = None
    lua.luaL_loadbuffer.argtypes = [state,string,ct.c_size_t,string]
    lua.lua_pcall.argtypes = [state,integer,integer,integer]
    lua.lua_tolstring.argtypes = [state,integer,ct.POINTER(ct.c_size_t)]
    lua.lua_tolstring.restype = string
    lua.lua_close.argtypes = [state]
    lua.lua_close.restype = None
    blob=code.encode()
    vm=lua.luaL_newstate()
    if not vm:
        raise MemoryError("luaL_newstate")
    try:
        lua.luaL_openlibs(vm)
        if lua.luaL_loadbuffer(vm,blob,len(blob),b"FrostSDK") or lua.lua_pcall(vm,0,results,0):
            message = lua.lua_tolstring(vm,-1,None)
            raise ValueError(message.decode(errors="replace") if message else "Lua execution failed")
        return [lua.lua_tolstring(vm,i,None).decode() for i in range(1,results+1)]
    finally:
        lua.lua_close(vm)


def preview(lib, code, scripts):
    code += """
jit.off()
local function run(source, name)
    local f, message = loadstring(source, name)
    if not f then error(message) end
    setfenv(f, {FFCore={get=FFCore.get}})
    debug.sethook(function() error("Preview instruction limit") end, "", 2000000)
    f()
    debug.sethook()
end
"""
    for i, script in enumerate(scripts):
        if script.suffix != ".lua" or not script.is_file() or script.stat().st_size > 65536:
            raise ValueError("Expected local Lua source up to 64 KiB")
        raw = script.read_bytes()
        if b"\x00" in raw or raw.startswith(b"\x1b"):
            raise ValueError("Expected Lua text")
        raw.decode("utf-8")
        literal = "".join(f"\\{byte:03d}" for byte in raw)
        code += f'run("{literal}", "mod_{i+1}")\n'
    code += 'return export(FFCore.get("FrostBuildings").changes())'
    return execute(lib, code, 1)[0]


def decode_changes(text):
    for line in text.splitlines():
        owner, guid, group, resource, before, after = line.split()
        yield owner, (guid, group, resource, float(before), float(after))


def preset(profile, text):
    fingerprint = hashlib.sha256(json.dumps(profile, sort_keys=True, separators=(",",":"),
                                             allow_nan=False).encode()).hexdigest()
    mods = {}
    for owner, (guid, group, resource, before, after) in decode_changes(text):
        name = ".".join((guid, group, resource))
        _, _, fmt, expected = profile["fields"][name]
        if before != expected:
            raise ValueError("Different base for "+name)
        mod = mods.setdefault(owner, {"enabled":False, "changes":{}})
        mod["changes"][name] = int(after) if fmt == "<i" else after
    return {"schema":"FrostGameplay/1", "profile":fingerprint, "mods":mods}


def export_plan(destination, plan):
    if not plan["mods"] or len(plan["mods"]) > 64:
        raise ValueError("Expected 1 to 64 mod identifiers")
    with tempfile.TemporaryDirectory(dir=destination.parent) as tmp:
        path = Path(tmp)/"plan"
        path.write_text(json.dumps(plan, sort_keys=True, indent=2, allow_nan=False)+"\n")
        path.chmod(0o600)
        os.link(path, destination)



def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--luajit", type=Path, required=True, help="Trusted local LuaJIT 2.1 library")
    parser.add_argument("--framework", type=Path, required=True, help="Original English preview ZIP")
    parser.add_argument("--output", type=Path, default=Path("Gameplay.json"))
    parser.add_argument("scripts", nargs="+", type=Path)
    args = parser.parse_args()
    digest = "48ef7974b2f3a104348432d73d589fc2dde48d9c24aeea9248ce829a57ec2e76"
    with args.framework.open("rb") as stream:
        if hashlib.sha256(stream.read()).hexdigest() != digest:
            parser.error("Expected the English FrostFramework r4.21 preview ZIP")
        stream.seek(0)
        with zipfile.ZipFile(stream) as archive:
            lua = archive.read("FrostFramework/Core/Content.lua").decode()
            profile = json.loads(archive.read("FrostFramework/Developer/AppEntry/GameplayProfile.json"))
    code = """
local registry = {}
FFCore = {ready=true, version="0.1.0",
    register=function(k,v) registry[k]=v end,
    get=function(k) return registry[k] end}
""" + lua + r"""
local function export(rows)
    local lines = {}
    for i, v in ipairs(rows) do
        lines[i] = string.format("%s %s %s %s %.17g %.17g", v.owner, v.id, v.group, v.resource, v.before, v.after)
    end
    return table.concat(lines, "\n")
end
"""
    text = preview(args.luajit, code, args.scripts)
    plan = preset(profile, text)
    export_plan(args.output, plan)
    print(text)
    print("Wrote", args.output, "with all entries disabled.")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, zipfile.BadZipFile) as exc:
        raise SystemExit(f"Export failed: {exc}")
