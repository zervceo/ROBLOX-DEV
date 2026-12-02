"""Run the StatManager logic tests under Lua 5.4+ (pip install lupa) with a tiny Luau->Lua preprocessor.
Usage: python3 tools/tests/run_lupa.py . tools/tests/statmanager_test.luau"""
import re, sys
from lupa import LuaRuntime

def luau_to_lua(src):
    # compound assignment: `a.b[c] += expr` -> `a.b[c] = a.b[c] + (expr)`
    def repl(m):
        lhs, op, rhs = m.group(1), m.group(2), m.group(3)
        return f"{lhs} = {lhs} {op} ({rhs})"
    src = re.sub(r"^(\s*)([\w\.\[\]\"']+)\s*([\+\-\*/]|\.\.)=\s*(.+)$",
                 lambda m: m.group(1) + repl(type("M", (), {"group": lambda self, i: (m.group(2), m.group(3), m.group(4))[i-1]})()),
                 src, flags=re.M)
    return src

PRELUDE = r"""
Vector3 = { new = function(x, y, z) return { X = x, Y = y, Z = z } end }
Color3 = { fromRGB = function(r, g, b) return { r, g, b } end }
warn = print
math.clamp = function(v, lo, hi) return math.max(lo, math.min(hi, v)) end
table.find = function(t, v) for i, x in ipairs(t) do if x == v then return i end end return nil end
table.clone = function(t) local o = {} for k, v in pairs(t) do o[k] = v end return o end
"""

def load_module(L, path, name, env_script):
    src = PRELUDE + f"local script = {env_script}\n" + luau_to_lua(open(path).read())
    fn = L.execute(f"return function() {src} end")
    mod = fn()
    L.globals()["__mods"][name] = mod
    return mod

L = LuaRuntime(unpack_returned_tuples=True)
L.execute("__mods = {} ; __require = function(n) return __mods[n] end")
L.execute("require = function(n) local m = __mods[n] if m == nil then error('missing module '..tostring(n)) end return m end")
root = sys.argv[1]
load_module(L, f"{root}/src/ReplicatedStorage/Modules/Config.lua", "./Config", "{ Parent = { Config = './Config' } }")
load_module(L, f"{root}/src/ReplicatedStorage/Modules/StatManager.lua", "./StatManager", "{ Parent = { Config = './Config' } }")
for test in sys.argv[2:]:
    src = luau_to_lua(open(test).read())
    L.execute(src)
