--[[
  Tests for Forever Auto Roll against the fake client in mock_wow.lua.
  Run with: py -I tools/test/run_tests.py   (from the addon folder)
]]

local out = print   -- the mock replaces print to capture chat
local DIR = ADDON_DIR
local M = Mock
local NEED, GREED, PASS = 1, 2, 0

local results = { pass = 0, fail = 0, failures = {} }

local function test(name, fn)
    local ok, err = xpcall(fn, function(e) return tostring(e) .. "\n" .. debug.traceback("", 2) end)
    if ok then
        results.pass = results.pass + 1
        out("  ok    " .. name)
    else
        results.fail = results.fail + 1
        results.failures[#results.failures + 1] = name
        out("  FAIL  " .. name .. "\n        " .. err:gsub("\n", "\n        "))
        out("        chat was:\n          " .. table.concat(M.chat, "\n          "))
    end
end

local function eq(a, b, what)
    if a ~= b then error((what or "value") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end
end
local function contains(text, needle, what)
    if not text:find(needle, 1, true) then
        error((what or "chat") .. " should contain \"" .. needle .. "\"", 2)
    end
end
local function noErrors()
    local t = M.ChatText()
    if t:find("error:", 1, true) then error("an error was printed to chat", 2) end
end
local function lastRoll() return M.rolled[#M.rolled] end

local function boot(before) M.Boot(DIR, before) end

-- Gear item 1000 (class 4 armor), materials 2000 (cloth 7/5), 3000 (unclassified 15/0).
local function stock()
    M.items[1000] = { classID = 4, subClassID = 2 }
    M.items[1001] = { classID = 4, subClassID = 2 }
    M.items[2000] = { classID = 7, subClassID = 5 }
    M.items[3000] = { classID = 15, subClassID = 0 }
end
local function roll(rollID, itemID, opts)
    opts = opts or {}
    local r = {
        link = (opts.link ~= false) and M.Link(itemID, "Item " .. itemID, { quality = opts.quality or 2 }) or nil,
        name = "Item " .. itemID, quality = opts.quality or 2,
        canNeed = opts.canNeed ~= false, canGreed = opts.canGreed ~= false, canDE = opts.canDE or false,
    }
    M.StartRoll(rollID, r, opts.ms)
    return r
end

out("Loading and login")
test("addon files load without syntax errors", function()
    M.Reset()
    local files = M.LoadAddon(DIR)
    eq(#files, 4, "files in .toc")
end)
test("login: settings, options panel and FLB hook set up", function()
    boot(stock)
    noErrors()
    eq(type(ForeverAutoRollDB), "table", "saved variables")
    eq(ForeverAutoRollDB.version, 2, "db version")
    eq(M.registeredCategory ~= nil, true, "settings category registered")
    eq(type(M.flbOnChanged), "function", "FLB OnChanged hooked")
end)
test("old flat (v1) settings move into the account profile", function()
    boot(function() stock(); ForeverAutoRollDB = { enabled = false, upgradeAction = "greed" } end)
    eq(ForeverAutoRollDB.version, 2)
    eq(ForeverAutoRollDB.account.enabled, false)
    eq(ForeverAutoRollDB.account.upgradeAction, "greed")
    eq(ForeverAutoRollDB.enabled, nil, "flat key removed")
end)

out("Rolling on gear")
test("upgrade (gain >= 0.05) -> Need", function()
    boot(stock); M.gains[1000] = { gain = 0.10 }
    roll(1, 1000)
    eq(#M.rolled, 1); eq(lastRoll()[1], 1); eq(lastRoll()[2], NEED)
    contains(M.ChatText(), "upgrade, +0.10")
end)
test("small gain below FLB's line -> Greed", function()
    boot(stock); M.gains[1000] = { gain = 0.02 }
    roll(1, 1000)
    eq(lastRoll()[2], GREED)
end)
test("gain 0 (already worn) -> Greed", function()
    boot(stock); M.gains[1000] = { gain = 0 }
    roll(1, 1000)
    eq(lastRoll()[2], GREED)
end)
test("unusable (gain nil) -> Greed", function()
    boot(stock)
    roll(1, 1000)
    eq(lastRoll()[2], GREED)
    contains(M.ChatText(), "not usable")
end)
test("upgrade but Need not allowed -> Greed", function()
    boot(stock); M.gains[1000] = { gain = 0.5 }
    roll(1, 1000, { canNeed = false })
    eq(lastRoll()[2], GREED)
end)
test("other = disenchant uses DE when allowed, Greed when not", function()
    boot(stock); M.Slash("other disenchant")
    roll(1, 1000, { canDE = true }); eq(lastRoll()[2], 3)
    roll(2, 1001, { canDE = false }); eq(lastRoll()[2], GREED)
end)
test("/far gain raises the bar above FLB's line", function()
    boot(stock); M.Slash("gain 0.2"); M.gains[1000] = { gain = 0.1 }
    roll(1, 1000)
    eq(lastRoll()[2], GREED)
end)
test("quality outside range is left alone", function()
    boot(stock); M.gains[1000] = { gain = 0.5 }
    roll(1, 1000, { quality = 1 })
    eq(#M.rolled, 0)
end)
test("FLB still loading: waits, then rolls once data arrives", function()
    boot(stock); M.gains[1000] = { loading = true }
    roll(1, 1000)
    eq(#M.rolled, 0, "rolls while loading")
    M.gains[1000] = { gain = 0.3 }
    M.Advance(0.5)
    eq(#M.rolled, 1); eq(lastRoll()[2], NEED)
end)
test("FLB never loads: unknown action (Greed) before the timer ends", function()
    boot(stock); M.gains[1000] = { loading = true }
    roll(1, 1000, { ms = 20000 })
    M.Advance(14)
    eq(#M.rolled, 0, "too early")
    M.Advance(2)
    eq(#M.rolled, 1); eq(lastRoll()[2], GREED)
    contains(M.ChatText(), "never loaded")
end)
test("item link missing at first is picked up later", function()
    boot(stock); M.gains[1000] = { gain = 0.3 }
    local r = roll(1, 1000, { link = false })
    eq(#M.rolled, 0)
    r.link = M.Link(1000, "Item 1000")
    M.Advance(0.5)
    eq(#M.rolled, 1); eq(lastRoll()[2], NEED)
end)
test("rollTime in seconds is handled too", function()
    boot(stock); M.gains[1000] = { loading = true }
    roll(1, 1000, { ms = 60 })   -- 60 "seconds" if a client ever sends that
    M.Advance(50)
    eq(#M.rolled, 0, "deadline should be ~55 s away")
end)
test("cancelled roll is dropped", function()
    boot(stock); M.gains[1000] = { loading = true }
    roll(1, 1000)
    M.Fire("CANCEL_LOOT_ROLL", 1)
    M.gains[1000] = { gain = 0.3 }
    M.Advance(1)
    eq(#M.rolled, 0)
end)
test("dry run prints but does not roll", function()
    boot(stock); M.Slash("dry on"); M.gains[1000] = { gain = 0.3 }
    roll(1, 1000)
    eq(#M.rolled, 0)
    contains(M.ChatText(), "[dry run] would Need")
end)
test("disabled: does nothing", function()
    boot(stock); M.Slash("off"); M.gains[1000] = { gain = 0.3 }
    roll(1, 1000)
    eq(#M.rolled, 0)
end)
test("no FLB and materials off: warns once, leaves rolls", function()
    boot(function() stock() end)
    ForeverLevelingBiS_API = nil
    M.ClearChat()
    roll(1, 1000); roll(2, 1001)
    eq(#M.rolled, 0)
    local _, n = M.ChatText():gsub("not found", "")
    eq(n, 1, "warnings")
end)

out("Bind confirm")
test("confirms the popup for our own roll only", function()
    boot(stock); M.gains[1000] = { gain = 0.3 }
    roll(1, 1000)
    M.Fire("CONFIRM_LOOT_ROLL", 1, NEED)
    M.Fire("CONFIRM_LOOT_ROLL", 99, NEED)
    eq(#M.confirmed, 1); eq(M.confirmed[1][1], 1)
end)
test("confirm off: never confirms", function()
    boot(stock); M.Slash("confirm off"); M.gains[1000] = { gain = 0.3 }
    roll(1, 1000)
    M.Fire("CONFIRM_LOOT_ROLL", 1, NEED)
    eq(#M.confirmed, 0)
end)

out("Profession materials")
test("material by item type uses the materials action", function()
    boot(stock); M.Slash("materials on"); M.Slash("materials need")
    roll(1, 2000)
    eq(lastRoll()[2], NEED)
    contains(M.ChatText(), "profession material: Cloth")
end)
test("materials work without FLB", function()
    boot(stock); ForeverLevelingBiS_API = nil
    M.Slash("materials on"); M.Slash("materials need")
    roll(1, 2000)
    eq(lastRoll()[2], NEED)
end)
test("unticked category falls through to the gear rules", function()
    boot(stock); M.Slash("materials on"); M.Slash("materials need")
    ForeverAutoRollDB.account.matCats.cloth = false
    roll(1, 2000)
    eq(lastRoll()[2], GREED)
end)
test("reagent of a ticked profession counts; gear never does", function()
    boot(stock)
    M.Slash("materials on"); M.Slash("materials need")
    local tailoringReagent = Mock.ns.ProfessionReagents[197][1]
    M.items[tailoringReagent] = { classID = 15, subClassID = 0 }
    ForeverAutoRollDB.account.matProfs[197] = true
    roll(1, tailoringReagent)
    eq(lastRoll()[2], NEED)
    contains(M.ChatText(), "reagent")
end)

out("Slash commands")
test("/far item with this client's |cnIQ link passes the full link to FLB", function()
    boot(stock); M.gains[1000] = { gain = 0.12 }
    local link = M.Link(1000, "Gloves of the Bear", { quality = 2, suffix = "1234" })
    M.Slash("item " .. link)
    noErrors()
    eq(M.gainCalls[#M.gainCalls], link, "GetGain argument")
    contains(M.ChatText(), "+0.12")
    contains(M.ChatText(), "(4)")
end)
test("/far item with an old |cff link works too", function()
    boot(stock); M.gains[1000] = { gain = 0.12 }
    local link = M.Link(1000, "Gloves", { oldColor = true })
    M.Slash("item " .. link)
    eq(M.gainCalls[#M.gainCalls], link)
end)
test("/far item <ID> passes a number to FLB", function()
    boot(stock); M.gains[2000] = { gain = nil }
    M.Slash("item 2000")
    noErrors()
    eq(M.gainCalls[#M.gainCalls], 2000)
    contains(M.ChatText(), "item type match: Cloth")
end)
test("/far item with unknown ID says so", function()
    boot(stock)
    M.Slash("item 424242")
    noErrors()
    contains(M.ChatText(), "no data")
end)
test("/far item with nothing prints usage", function()
    boot(stock)
    M.Slash("item")
    contains(M.ChatText(), "Usage")
end)
test("status, help, debug, professions, config run cleanly", function()
    boot(stock)
    for _, c in ipairs({ "", "help", "debug", "professions", "config", "quality green epic", "verbose off",
        "upgrade greed", "unknown pass", "materials mine", "nonsense" }) do
        M.Slash(c)
    end
    noErrors()
    eq(M.openedCategory, 42, "config opened the settings category")
    eq(ForeverAutoRollDB.account.minQuality, 2)
    eq(ForeverAutoRollDB.account.maxQuality, 4)
end)
test("/far profile character keeps separate settings", function()
    boot(stock)
    M.Slash("profile character")
    M.Slash("upgrade greed")
    eq(ForeverAutoRollDB.chars["Tester-Realm"].upgradeAction, "greed")
    eq(ForeverAutoRollDB.account.upgradeAction, "need")
    M.Slash("profile account")
    eq(Mock.ns.GetDB().upgradeAction, "need")
end)
test("character settings toggle works when GetRealmName() is empty (WoW: Forever)", function()
    boot(function() stock(); M.player.realm = "" end)
    Mock.ns.SetCharProfile(true)
    noErrors()
    eq(Mock.ns.IsCharProfile(), true, "toggle ticked")
    eq(ForeverAutoRollDB.useChar["Tester-Realm"], true, "realm taken from UnitFullName")
    for _, line in ipairs(M.chat) do
        assert(not line:find("isn't available"), "refused: " .. line)
    end
end)
test("character key falls back to the GUID's realm ID when no realm name is known", function()
    boot(function()
        stock()
        M.player.realm, M.player.normalizedRealm, M.player.fullRealm = "", "", nil
    end)
    Mock.ns.SetCharProfile(true)
    eq(Mock.ns.IsCharProfile(), true, "toggle ticked")
    eq(ForeverAutoRollDB.useChar["Tester-6922"], true)
end)
test("a character keeps its own settings if the realm name shows up in a later session", function()
    boot(function()
        stock()
        M.player.realm, M.player.normalizedRealm, M.player.fullRealm = "", "", nil
    end)
    Mock.ns.SetCharProfile(true)
    M.Slash("upgrade greed")
    local saved = ForeverAutoRollDB
    boot(function() stock(); ForeverAutoRollDB = saved end)   -- realm name known this time
    eq(Mock.ns.IsCharProfile(), true, "still on the character profile")
    eq(Mock.ns.GetDB().upgradeAction, "greed")
end)

out("Profession window scan")
local function tailoring(extra)
    local p = { id = 197, name = "Tailoring", recipes = {
        [1] = { slots = { { items = { 2589 } } } },                     -- linen cloth: in the built-in list
        [2] = { slots = { { items = { 999001, 999002 } } } },           -- two unknown reagents
        [3] = { slots = { { type = 1, items = { 999003 } } } },          -- modifying slot: ignored
        [4] = { isRecraft = true, slots = { { items = { 999004 } } } },  -- recraft: ignored
    } }
    for k, v in pairs(extra or {}) do p[k] = v end
    return p
end
test("/far scan reads the open window and learns new reagents", function()
    boot(stock)
    M.profession = tailoring()
    M.Slash("scan")
    noErrors()
    contains(M.ChatText(), "scanned Tailoring: 3 recipes, 2 new reagents")
    local learned = ForeverAutoRollDB.learned[197]
    eq(learned[999001], true); eq(learned[999002], true)
    eq(learned[999003], nil, "modifying reagent"); eq(learned[999004], nil, "recraft reagent")
end)
test("/far scan with no window open explains", function()
    boot(stock)
    M.Slash("scan")
    contains(M.ChatText(), "nothing scanned: no profession window")
    eq(M.ChatText():find("Linked Inn", 1, true), nil, "Linked Inn hint without Linked Inn")
end)
test("/far scan with no window names Linked Inn when it is loaded", function()
    -- Linked Inn mutes profession events and closes the window it didn't see open
    -- ("Please open your profession again"); the scan then finds no profession.
    boot(function() stock(); M.otherAddons.LinkedInn = true end)
    M.Slash("scan")
    contains(M.ChatText(), "nothing scanned: no profession window")
    contains(M.ChatText(), "Linked Inn")
end)
test("/far scan refuses a linked window", function()
    boot(stock)
    M.profession = tailoring({ linked = true })
    M.Slash("scan")
    contains(M.ChatText(), "someone else's")
end)
test("/far scan maps a specialisation line to its parent", function()
    boot(stock)
    M.profession = tailoring({ id = 99999, name = "Tailoring Spec", parent = 197 })
    M.Slash("scan")
    contains(M.ChatText(), "scanned Tailoring")
end)
test("opening a profession window scans by itself", function()
    boot(stock)
    M.profession = tailoring()
    M.Fire("TRADE_SKILL_SHOW"); M.Fire("TRADE_SKILL_LIST_UPDATE")
    M.Advance(1)
    noErrors()
    eq(ForeverAutoRollDB.learned[197][999001], true)
    contains(M.ChatText(), "learned 2 new")
end)
test("/far materials mine ticks professions from the skill list", function()
    boot(stock)
    M.myProfessions = { 197, 186 }
    M.Slash("materials mine")
    eq(ForeverAutoRollDB.account.matProfs[197], true)
    eq(ForeverAutoRollDB.account.matProfs[186], true)
end)

out("Settings panel")
test("every control refreshes, dropdown and checkbox handlers work", function()
    boot(stock)
    Mock.ns.RefreshOptions()
    local cb = _G.ForeverAutoRollCB_dry
    cb:SetChecked(true); cb:Click()
    eq(ForeverAutoRollDB.account.dryRun, true, "checkbox wrote the setting")
    local dd = _G.ForeverAutoRollDD_upgrade
    M.ddButtons = {}
    dd._init()
    eq(#M.ddButtons, 2, "upgrade dropdown entries")
    M.ddButtons[2].func()
    eq(ForeverAutoRollDB.account.upgradeAction, "greed", "dropdown wrote the setting")
    eq(dd._text, "Greed", "dropdown label")
    local eb = _G.ForeverAutoRollGain
    eb:SetText("0.3"); eb:GetScript("OnEnterPressed")(eb)
    eq(ForeverAutoRollDB.account.minGain, 0.3)
    noErrors()
end)

out(string.format("\n%d passed, %d failed", results.pass, results.fail))
return results.fail
