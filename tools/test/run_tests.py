"""Run Forever Auto Roll's tests in Lua 5.1 (the game's Lua version), outside the game.

Needs:  py -m pip install lupa
Run:    py -I tools/test/run_tests.py      (from the addon folder; exit code = failures)
"""
import os
import sys

try:
    import lupa.lua51 as lupa
except ImportError:
    sys.exit("lupa with Lua 5.1 is missing: py -m pip install lupa")

HERE = os.path.dirname(os.path.abspath(__file__))
ADDON_DIR = os.path.dirname(os.path.dirname(HERE))


def read(name):
    with open(os.path.join(HERE, name), encoding="utf-8") as f:
        return f.read()


def main():
    lua = lupa.LuaRuntime(unpack_returned_tuples=True)
    print(lua.eval("_VERSION"))
    lua.globals().ADDON_DIR = ADDON_DIR.replace("\\", "/")
    lua.execute(read("mock_wow.lua"))
    failures = lua.execute(read("tests.lua"))
    sys.exit(1 if failures else 0)


if __name__ == "__main__":
    main()
