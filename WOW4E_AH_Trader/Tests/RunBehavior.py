"""Execute the addon with Lua 5.1 and deterministic WoW API/frame doubles.

pip install -r Tests/requirements.txt (prefer an isolated venv).
This proves Lua behavior, not real-client rendering or protected API permission.
"""
from pathlib import Path
from lupa.lua51 import LuaRuntime

root = Path(__file__).resolve().parent.parent
lua = LuaRuntime(unpack_returned_tuples=True)
compile_lua = lua.eval("function(s, name) local f, e = loadstring(s, name); assert(f, e); return f end")
entries = [line.strip() for line in (root / "WOW4E_AH_Trader.toc").read_text(encoding="utf-8-sig").splitlines() if line.strip() and not line.startswith("#")]
for entry in entries:
    compile_lua((root / entry).read_text(encoding="utf-8-sig"), "@" + entry)
print(f"Lua 5.1 compiler: {len(entries)} addon files passed")
lua.execute((root / "Tests" / "WoWMock.lua").read_text(encoding="utf-8-sig"))
for entry in entries:
    compile_lua((root / entry).read_text(encoding="utf-8-sig"), "@" + entry)()
lua.execute((root / "Tests" / "Behavior.lua").read_text(encoding="utf-8-sig"))
lua.execute((root / "Tests" / "Compatibility.lua").read_text(encoding="utf-8-sig"))

# Keep fee edge cases isolated from the persistence/restart fixtures below.
fees = LuaRuntime(unpack_returned_tuples=True)
fees.execute((root / "Tests" / "WoWMock.lua").read_text(encoding="utf-8-sig"))
for entry in entries:
    fees.execute((root / entry).read_text(encoding="utf-8-sig"))
fees.execute("WOW4E_AHT_DB = {}; assert(WOW4E_AHT:Initialize()); TEST.Flush()")
fees.execute((root / "Tests" / "Fees.lua").read_text(encoding="utf-8-sig"))

# Sniping fixtures must not alter the persistence/restart or fee scenarios.
sniping = LuaRuntime(unpack_returned_tuples=True)
sniping.execute((root / "Tests" / "WoWMock.lua").read_text(encoding="utf-8-sig"))
for entry in entries:
    sniping.execute((root / entry).read_text(encoding="utf-8-sig"))
sniping.execute("WOW4E_AHT_DB = {}; assert(WOW4E_AHT:Initialize()); TEST.Flush()")
sniping.execute((root / "Tests" / "Sniping.lua").read_text(encoding="utf-8-sig"))

# Browse pagination and scan timing use an independent AH/server scenario.
scanning = LuaRuntime(unpack_returned_tuples=True)
scanning.execute((root / "Tests" / "WoWMock.lua").read_text(encoding="utf-8-sig"))
for entry in entries:
    scanning.execute((root / entry).read_text(encoding="utf-8-sig"))
scanning.execute("WOW4E_AHT_DB = {}; assert(WOW4E_AHT:Initialize()); TEST.Flush()")
scanning.execute((root / "Tests" / "Scanning.lua").read_text(encoding="utf-8-sig"))

# WoW does not preserve table aliases across serialization: mimic its emitted
# Lua literals and initialize a completely fresh interpreter, not the old table.
serialization_code = """
function TEST.Serialize(value, stack)
    local kind = type(value)
    if kind == 'string' then return string.format('%q', value) end
    if kind == 'number' or kind == 'boolean' then return tostring(value) end
    if kind ~= 'table' then error('Nonserializable SavedVariable: ' .. kind) end
    stack = stack or {}; assert(not stack[value], 'SavedVariables cycle'); stack[value] = true
    local fields = {}
    for key, child in pairs(value) do table.insert(fields, '[' .. TEST.Serialize(key, stack) .. ']=' .. TEST.Serialize(child, stack)) end
    stack[value] = nil
    return '{' .. table.concat(fields, ',') .. '}'
end
assert(WOW4E_AHT.Store:Save())
"""
lua.execute(serialization_code)
snapshot = lua.eval("TEST.Serialize(WOW4E_AHT_DB)")
fresh = LuaRuntime(unpack_returned_tuples=True)
fresh.execute((root / "Tests" / "WoWMock.lua").read_text(encoding="utf-8-sig"))
fresh.execute("WOW4E_AHT_DB = " + snapshot)
for entry in entries:
    fresh.execute((root / entry).read_text(encoding="utf-8-sig"))
fresh.execute("""
assert(WOW4E_AHT:Initialize())
assert(WOW4E_AHT.Store:GetPrice(800) == 50)
assert(#WOW4E_AHT.Recipes:GetList() == 1)
assert(WOW4E_AHT.DB.shoppingLists.Test)
assert(#WOW4E_AHT.DB.postingHistory == 1)
assert(WOW4E_AHT.DB.production.orders)
TEST.Flush()
print('PASS fresh-interpreter SavedVariables serialization and restart')
""")

fresh.execute((root / "Tests" / "ResetMarket.lua").read_text(encoding="utf-8-sig"))
fresh.execute(serialization_code)
reset_snapshot = fresh.eval("TEST.Serialize(WOW4E_AHT_DB)")
after_reset = LuaRuntime(unpack_returned_tuples=True)
after_reset.execute((root / "Tests" / "WoWMock.lua").read_text(encoding="utf-8-sig"))
after_reset.execute("WOW4E_AHT_DB = " + reset_snapshot)
for entry in entries:
    after_reset.execute((root / entry).read_text(encoding="utf-8-sig"))
after_reset.execute("""
assert(WOW4E_AHT:Initialize())
assert(WOW4E_AHT.Store:GetPrice(800) == nil)
assert(next(WOW4E_AHT.DB.market) == nil)
assert(next(WOW4E_AHT.DB.history) == nil)
assert(WOW4E_AHT.DB.settings.useAuctionator == false)
assert(WOW4E_AHT.DB.scan.status == 'never')
assert(WOW4E_AHT.DB.lastCompletedMarketScanAt == nil)
assert(#WOW4E_AHT.Recipes:GetList() == 1)
assert(WOW4E_AHT.DB.shoppingLists.Test)
assert(WOW4E_AHT.DB.production.purchases.resetTest.total == 84)
assert(WOW4E_AHT.DB.production.orders['reset-test'].requirements[1].spent == 84)
for _, pool in pairs(WOW4E_AHT.DB.marketPools) do
    assert(next(pool.market) == nil and next(pool.history) == nil)
end
TEST.Flush()
print('PASS fresh-interpreter reset stays empty and preserves recipes and paid purchases')
""")

after_reset.execute((root / "Tests" / "ResetAll.lua").read_text(encoding="utf-8-sig"))
after_reset.execute(serialization_code)
empty_snapshot = after_reset.eval("TEST.Serialize(WOW4E_AHT_DB)")
empty = LuaRuntime(unpack_returned_tuples=True)
empty.execute((root / "Tests" / "WoWMock.lua").read_text(encoding="utf-8-sig"))
empty.execute("WOW4E_AHT_DB = " + empty_snapshot)
for entry in entries:
    empty.execute((root / entry).read_text(encoding="utf-8-sig"))
empty.execute("""
assert(WOW4E_AHT:Initialize())
local db = WOW4E_AHT.DB
for _, key in ipairs({'market', 'history', 'dailyHistory', 'recipes', 'recipeIndex', 'professions',
        'materials', 'shoppingLists', 'recentSearches', 'postingHistory'}) do
    assert(next(db[key]) == nil, key .. ' was restored after complete reset')
end
assert(next(db.production.orders) == nil and next(db.production.purchases) == nil)
assert(db.inventory.characters.beta == nil)
assert(db.settings.budgetCopper == 0 and db.settings.minMarginPercent == 10)
assert(db.unknownBetaData == nil and db.recoveryValues == nil)
assert(#WOW4E_AHT.Recipes:GetList() == 0)
TEST.Flush()
print('PASS fresh-interpreter complete reset keeps professions and recipes empty')
""")
