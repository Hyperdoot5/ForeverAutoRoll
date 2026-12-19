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

-- Boots with no roll delay, so a roll is decided at once; bootDelay keeps the default delay.
local function bootDelay(before) M.Boot(DIR, before) end
local function boot(before) M.Boot(DIR, before); Mock.ns.GetDB().rollDelay = 0 end

-- Gear item 1000 (class 4 armor), materials 2000 (cloth 7/5), 3000 (unclassified 15/0).
local function stock()
    M.items[1000] = { classID = 4, subClassID = 2 }
    M.items[1001] = { classID = 4, subClassID = 2 }
    M.items[2000] = { classID = 7, subClassID = 5 }
    M.items[3000] = { classID = 15, subClassID = 0 }
    M.items[4000] = { classID = 1, subClassID = 0 }    -- bag
    M.items[4001] = { classID = 11, subClassID = 2 }   -- quiver
    M.items[5000] = { classID = 9, subClassID = 2 }    -- recipe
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
    eq(#files, 6, "files in .toc")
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

out("Gear for a higher level")
test("an upgrade you can't wear yet is left to you by default", function()
    boot(stock); M.laterGains[1000] = { gain = 0.4 }
    roll(1, 1000)
    eq(#M.rolled, 0)
    contains(M.ChatText(), "higher level")
end)
test("it follows its own setting", function()
    boot(stock); M.Slash("later need"); M.laterGains[1000] = { gain = 0.4 }
    roll(1, 1000); eq(lastRoll()[2], NEED)
end)
test("later gear that's no upgrade, and gear you can't use at all, follow non-upgrades", function()
    boot(stock); M.Slash("later need"); M.laterGains[1000] = { gain = 0.01 }
    roll(1, 1000); eq(lastRoll()[2], GREED)
    roll(2, 1001); eq(lastRoll()[2], GREED)
end)
test("later gain still loading: waits for it", function()
    boot(stock); M.Slash("later need"); M.laterGains[1000] = { loading = true }
    roll(1, 1000); eq(#M.rolled, 0)
    M.laterGains[1000] = { gain = 0.4 }; M.Advance(0.5)
    eq(lastRoll()[2], NEED)
end)
test("an old FLB without the later option is never asked for it", function()
    boot(stock); ForeverLevelingBiS_API.version = 3; M.laterGains[1000] = { gain = 0.4 }
    roll(1, 1000); eq(lastRoll()[2], GREED)
end)

out("Off-spec upgrades")
local function offSpecs()
    stock()
    M.specLines[2] = { spec = "protection", label = "|TInterface\\Icons\\X:14|t |cffc79c6eProtection|r" }
    M.specLines[3] = { spec = "arms", label = "Arms" }
    M.lineGains = { [2] = {}, [3] = {} }
end
test("an off-spec upgrade is left to you by default, and chat names the spec", function()
    boot(offSpecs); M.gains[1000] = { gain = -0.2 }; M.lineGains[2][1000] = { gain = 0.3 }
    roll(1, 1000)
    eq(#M.rolled, 0)
    contains(M.ChatText(), "off-spec upgrade: |cffc79c6eProtection|r, +0.30")
end)
test("off-spec upgrades follow their own setting, also for gear the main spec can't use", function()
    boot(offSpecs); M.Slash("offspec need")
    M.gains[1000] = { gain = 0 }; M.lineGains[3][1000] = { gain = 0.2 }
    roll(1, 1000); eq(lastRoll()[2], NEED)
    M.lineGains[2][1001] = { gain = 0.2 }
    roll(2, 1001); eq(lastRoll()[2], NEED)
end)
test("the off spec that gains most is the one named", function()
    boot(offSpecs); M.gains[1000] = { gain = 0 }
    M.lineGains[2][1000] = { gain = 0.1 }; M.lineGains[3][1000] = { gain = 0.6 }
    roll(1, 1000); contains(M.ChatText(), "off-spec upgrade: Arms, +0.60")
end)
test("a main-spec upgrade comes before the off specs, and they before a higher level", function()
    boot(offSpecs); M.Slash("offspec pass"); M.Slash("later need")
    M.gains[1000] = { gain = 0.1 }; M.lineGains[2][1000] = { gain = 0.9 }
    roll(1, 1000); eq(lastRoll()[2], NEED)
    M.laterGains[1001] = { gain = 0.4 }; M.lineGains[2][1001] = { gain = 0.3 }
    roll(2, 1001); eq(lastRoll()[2], PASS)
end)
test("your item list beats the off-spec setting", function()
    boot(offSpecs); M.Slash("offspec need"); M.Slash("never 1000")
    M.lineGains[2][1000] = { gain = 0.9 }
    roll(1, 1000); eq(lastRoll()[2], PASS)
end)
test("an off-spec gain under the upgrade line, or no off spec at all, follows non-upgrades", function()
    boot(offSpecs); M.Slash("offspec need"); M.gains[1000] = { gain = -0.2 }
    M.lineGains[2][1000] = { gain = 0.01 }
    roll(1, 1000); eq(lastRoll()[2], GREED)
    M.specLines = { M.specLines[1] }; M.lineGains[2][1000] = { gain = 0.9 }
    roll(2, 1000); eq(lastRoll()[2], GREED)
end)
test("off-spec gain still loading: waits for it, but not past the deadline", function()
    boot(offSpecs); M.Slash("offspec need"); M.gains[1000] = { gain = 0 }; M.gains[1001] = { gain = 0 }
    M.lineGains[2][1000] = { loading = true }
    roll(1, 1000); eq(#M.rolled, 0)
    M.lineGains[2][1000] = { gain = 0.4 }; M.Advance(0.5)
    eq(lastRoll()[2], NEED)
    M.lineGains[2][1001] = { loading = true }
    roll(2, 1001); M.Advance(120); eq(lastRoll()[1], 2); eq(lastRoll()[2], GREED)
end)
test("an FLB without spec lines still works", function()
    boot(offSpecs); ForeverLevelingBiS_API.version = 3; ForeverLevelingBiS_API.GetSpecLines = nil
    M.gains[1000] = { gain = -0.2 }; M.lineGains[2][1000] = { gain = 0.4 }
    roll(1, 1000); eq(lastRoll()[2], GREED); noErrors()
end)
test("/far offspec, status, /far item and the settings menu know about it", function()
    boot(offSpecs); M.lineGains[2][1000] = { gain = 0.3 }
    eq(Mock.ns.GetDB().offSpecAction, "ignore")
    M.Slash("offspec greed"); eq(Mock.ns.GetDB().offSpecAction, "greed")
    M.Slash("offspec banana"); eq(Mock.ns.GetDB().offSpecAction, "greed")
    M.Slash("status"); contains(M.ChatText(), "off-spec upgrade: greed")
    M.Slash("item 1000"); contains(M.ChatText(), "Protection|r gain: +0.30")
    Mock.ns.RefreshOptions(); eq(_G.ForeverAutoRollDD_offspec._text, "Greed")
end)

out("Always / never list")
test("a listed item beats every other rule", function()
    boot(stock); M.gains[1000] = { gain = 0.5 }
    M.Slash("never " .. M.Link(1000, "Item 1000"))
    M.Slash("always need 4000")
    roll(1, 1000); eq(lastRoll()[2], PASS)
    roll(2, 4000); eq(lastRoll()[2], NEED)
    contains(M.ChatText(), "your item list")
end)
test("a listed item is handled outside the quality range and without FLB", function()
    boot(stock); ForeverLevelingBiS_API = nil; M.Slash("always greed 1000")
    roll(1, 1000, { quality = 1 }); eq(lastRoll()[2], GREED)
    roll(2, 1001, { quality = 1 }); eq(#M.rolled, 1, "unlisted item")
end)
test("outside the quality range with a late link: rolled only if listed", function()
    boot(stock); M.Slash("always need 1000")
    local a = roll(1, 1000, { quality = 1, link = false })
    local b = roll(2, 1001, { quality = 1, link = false })
    a.link, b.link = M.Link(1000, "A"), M.Link(1001, "B")
    M.Advance(60)
    eq(#M.rolled, 1); eq(lastRoll()[1], 1)
end)
test("outside the quality range and the link never loads: left alone", function()
    boot(stock); M.Slash("always need 1000")
    roll(1, 1001, { quality = 1, link = false })
    M.Advance(70)
    eq(#M.rolled, 0)
end)
test("/far forget, /far list and bad input", function()
    boot(stock); M.items[1000].name = "Fine Gloves"
    M.Slash("always need 1000"); M.ClearChat(); M.Slash("list")
    contains(M.ChatText(), "Fine Gloves")
    M.Slash("forget 1000"); eq(next(Mock.ns.GetDB().itemRules), nil)
    M.Slash("always need 424242"); eq(next(Mock.ns.GetDB().itemRules), nil)
    M.Slash("always maybe 1000"); eq(next(Mock.ns.GetDB().itemRules), nil)
    M.Slash("always need"); M.Slash("never"); M.Slash("forget"); noErrors()
end)
test("reset keeps the list", function()
    boot(stock); M.Slash("always need 1000"); M.Slash("reset")
    eq(Mock.ns.GetDB().itemRules[1000], "need")
end)
test("list page: shift-click adds, the row shows and edits it, Remove deletes it", function()
    boot(stock); M.items[1000].name = "Fine Gloves"
    local page = _G.ForeverAutoRollItemList
    ChatFrameUtil.InsertLink(M.Link(1001, "X"))
    eq(Mock.ns.GetDB().itemRules[1001], nil, "added while the page is closed")
    page:Show()
    M.chatBoxOpen = true; ChatFrameUtil.InsertLink(M.Link(1001, "X")); M.chatBoxOpen = false
    eq(Mock.ns.GetDB().itemRules[1001], nil, "added while typing in chat")
    ChatFrameUtil.InsertLink(M.Link(1000, "Fine Gloves"))
    eq(Mock.ns.GetDB().itemRules[1000], "ignore", "new item starts as leave it to me")
    local row = page.rows[1]
    contains(row.name:GetText(), "Fine Gloves", "row name")
    M.ddButtons = {}; row.action._init(); M.ddButtons[1].func()
    eq(Mock.ns.GetDB().itemRules[1000], "need"); eq(row.action._text, "Need")
    ChatFrameUtil.InsertLink(M.Link(1000, "Fine Gloves"))
    eq(Mock.ns.GetDB().itemRules[1000], "need", "adding again keeps its setting")
    row.remove:Click()
    eq(next(Mock.ns.GetDB().itemRules), nil); eq(row:IsShown(), false)
end)
test("list page: adding by ID, and names that load later", function()
    boot(stock); local page = _G.ForeverAutoRollItemList; page:Show()
    local eb = _G.ForeverAutoRollItemBox
    eb:SetText("1000"); eb:GetScript("OnEnterPressed")(eb)
    contains(page.rows[1].name:GetText(), "1000"); eq(M.requested[1000], true)
    M.items[1000].name = "Fine Gloves"; M.Fire("GET_ITEM_INFO_RECEIVED", 1000, true)
    contains(page.rows[1].name:GetText(), "Fine Gloves")
    noErrors()
end)

out("Delay before rolling")
test("default: waits 10 s, announces the roll, then makes it", function()
    bootDelay(stock); M.gains[1000] = { gain = 0.3 }
    roll(1, 1000)
    contains(M.ChatText(), "in 10s")
    M.Advance(9)
    eq(#M.rolled, 0, "rolled too early")
    M.Advance(1.5)
    eq(#M.rolled, 1); eq(lastRoll()[2], NEED)
    local _, n = M.ChatText():gsub("in 10s", "")
    eq(n, 1, "announcements")
end)
test("rolling yourself during the delay stops ours, and its bind popup stays yours", function()
    bootDelay(stock); M.gains[1000] = { gain = 0.3 }
    roll(1, 1000)
    RollOnLoot(1, PASS)
    M.Fire("CONFIRM_LOOT_ROLL", 1, NEED)
    M.Advance(30)
    eq(#M.rolled, 1, "rolls"); eq(lastRoll()[2], PASS); eq(#M.confirmed, 0)
end)
test("our own delayed roll still confirms its bind popup", function()
    bootDelay(stock); M.gains[1000] = { gain = 0.3 }
    roll(1, 1000); M.Advance(11)
    M.Fire("CONFIRM_LOOT_ROLL", 1, NEED)
    eq(#M.confirmed, 1)
end)
test("a long delay never outlasts the roll timer", function()
    bootDelay(stock); M.Slash("delay 30"); M.gains[1000] = { gain = 0.3 }
    roll(1, 1000, { ms = 20000 })
    M.Advance(14); eq(#M.rolled, 0)
    M.Advance(2); eq(#M.rolled, 1)
end)
test("turning the addon off during the delay cancels the roll", function()
    bootDelay(stock); M.gains[1000] = { gain = 0.3 }
    roll(1, 1000); M.Slash("off"); M.Advance(30)
    eq(#M.rolled, 0)
end)
test("the choice is made again when the delay ends", function()
    bootDelay(stock); M.gains[1000] = { gain = 0.3 }
    roll(1, 1000); M.gains[1000] = { gain = 0 }; M.Advance(11)
    eq(lastRoll()[2], GREED)
end)
test("/far delay takes 0 to 30 only", function()
    bootDelay(stock)
    M.Slash("delay 5"); eq(Mock.ns.GetDB().rollDelay, 5)
    M.Slash("delay 31"); eq(Mock.ns.GetDB().rollDelay, 5)
    M.Slash("delay -1"); eq(Mock.ns.GetDB().rollDelay, 5)
    contains(M.ChatText(), "Usage: /far delay")
end)

out("Countdown window and cancel")
local function window() return _G.ForeverAutoRollCountdown end
test("window shows each pending roll and hides when they are done", function()
    bootDelay(stock); M.gains[1000] = { gain = 0.3 }
    eq(window():IsShown(), false, "shown with nothing pending")
    roll(1, 1000); M.Advance(0.5)
    eq(window():IsShown(), true)
    local row = window().rows[1]
    contains(row.name:GetText(), "Item 1000", "row name")
    contains(row.plan:GetText(), "Need in", "row plan")
    M.Advance(11)
    eq(#M.rolled, 1); eq(window():IsShown(), false, "still shown after the roll")
end)
test("a row has room for a long item name", function()
    bootDelay(stock); M.Slash("window")
    local row = window().rows[1]
    -- Gaps and icon: 2 + 24 + 6 on the left, 4 + 6 + 2 + 2 between the parts on the right.
    local room = window()._w - 46 - row.plan._w - row.leave._w - row.now._w
    -- In game 152 px showed about 22 letters; long item names reach about 33.
    if room < 230 then error("only " .. room .. " px for the name") end
end)
test("Leave it stops only that roll", function()
    bootDelay(stock); roll(1, 1000); roll(2, 1001); M.Advance(0.5)
    window().rows[1].leave:Click()
    M.Advance(30)
    eq(#M.rolled, 1); eq(lastRoll()[1], 2)
    contains(M.ChatText(), "Leaving")
end)
test("Roll now rolls at once, and its bind popup is confirmed", function()
    bootDelay(stock); M.gains[1000] = { gain = 0.3 }
    roll(1, 1000); M.Advance(0.5)
    window().rows[1].now:Click()
    eq(#M.rolled, 1); eq(lastRoll()[2], NEED)
    M.Fire("CONFIRM_LOOT_ROLL", 1, NEED); eq(#M.confirmed, 1)
    M.Advance(30); eq(#M.rolled, 1, "rolled twice")
end)
test("rows keep their place when another roll ends, so clicks can't land on the wrong item", function()
    bootDelay(stock); roll(1, 1000); roll(2, 1001); M.Advance(0.5)
    M.Fire("CANCEL_LOOT_ROLL", 1); M.Advance(0.5)
    eq(window().rows[1]:IsShown(), false)
    eq(window().rows[2]:IsShown(), true); eq(window().rows[2].rollID, 2)
end)
test("a click on a row whose roll just ended does nothing", function()
    bootDelay(stock); roll(1, 1000); M.Advance(0.5)
    RollOnLoot(1, PASS)
    window().rows[1].now:Click(); window().rows[1].leave:Click()
    eq(#M.rolled, 1); noErrors()
end)
test("/far cancel stops every pending roll, loading ones too", function()
    bootDelay(stock); M.gains[1001] = { loading = true }
    roll(1, 1000); roll(2, 1001); M.Advance(0.5)
    M.Slash("cancel"); contains(M.ChatText(), "2 rolls")
    M.Advance(60)
    eq(#M.rolled, 0); eq(window():IsShown(), false)
    M.Slash("cancel"); contains(M.ChatText(), "nothing to cancel")
end)
test("window can be turned off; rolls still happen", function()
    bootDelay(stock); Mock.ns.GetDB().showCountdown = false
    roll(1, 1000); M.Advance(0.5); eq(window():IsShown(), false)
    M.Advance(11); eq(#M.rolled, 1)
end)
test("/far window shows a sample to move, remembers the place, and never rolls", function()
    bootDelay(stock); M.Slash("window"); eq(window():IsShown(), true)
    window().GetLeft = function() return 5 end
    window().GetTop = function() return 700 end
    window():GetScript("OnDragStop")(window())
    window().rows[1].now:Click()
    eq(window():IsShown(), false, "sample closed by its buttons"); eq(#M.rolled, 0)
    local saved = ForeverAutoRollDB
    bootDelay(function() stock(); ForeverAutoRollDB = saved end)
    local p, _, _, x, y = window():GetPoint()
    eq(p, "TOPLEFT"); eq(x, 5); eq(y, 700)
end)

out("EllesmereUI roll list")
-- The parts of EllesmereUI's list that we read: a named frame whose child rows hold
-- data.rollID and buttons.pass.
local function euiRow(rollID)
    local r = M.NewWidget("Frame")
    r.data = { rollID = rollID }
    r.buttons = { pass = M.NewWidget("Button") }
    return r
end
local function euiList(...)
    local rows = { ... }
    local f = M.NewWidget("Frame", "EllesmereUILootRolls")
    f.GetChildren = function() return unpack(rows) end
    return f
end
local function euiButton(i) return Mock.ns.ellesmereButtons[i] end
local function bootEUI() bootDelay(function() stock(); _G.EllesmereUILootRolls = nil end) end
test("Leave it sits on the matching row and the window stays away", function()
    bootEUI(); local a, b = euiRow(1), euiRow(2); euiList(a, b)
    roll(2, 1001); M.Advance(0.5)
    eq(window():IsShown(), false, "window shown too")
    eq(euiButton(1):IsShown(), true); eq(euiButton(2), nil)
    local _, anchor = euiButton(1):GetPoint(); eq(anchor, b, "row")
    contains(euiButton(1):GetText(), "Leave it")
    euiButton(1):Click(); M.Advance(0.5)
    eq(euiButton(1):IsShown(), false)
    M.Advance(30); eq(#M.rolled, 0)
end)
test("the button goes when the roll is made, and is used again", function()
    bootEUI(); euiList(euiRow(1), euiRow(2))
    roll(1, 1000); M.Advance(11)
    eq(#M.rolled, 1); eq(euiButton(1):IsShown(), false)
    roll(2, 1001); M.Advance(0.5)
    eq(euiButton(1):IsShown(), true); eq(euiButton(1).rollID, 2); eq(euiButton(2), nil)
end)
test("rolls without a row, or a hidden list, use the window", function()
    bootEUI(); local f = euiList(euiRow(1))
    roll(1, 1000); roll(2, 1001); M.Advance(0.5)
    eq(euiButton(1).rollID, 1); eq(window().rows[1].rollID, 2)
    f:Hide(); M.Advance(0.5)
    eq(euiButton(1):IsShown(), false)
    eq(window().rows[2].rollID, 1)
end)
test("an EllesmereUI update that changes its rows falls back to the window, without errors", function()
    for _, broken in ipairs({
        function(r) r.data = nil end, function(r) r.data = "x" end,
        function(r) r.buttons = nil end, function(r, f) f.GetChildren = function() error("changed") end end,
    }) do
        bootEUI(); local r = euiRow(1); local f = euiList(r); broken(r, f)
        roll(1, 1000); M.Advance(0.5)
        eq(window():IsShown(), true); eq(euiButton(1), nil); noErrors()
        M.Advance(11); eq(#M.rolled, 1)
    end
end)
test("turning the countdown window off hides the EllesmereUI button too", function()
    bootEUI(); euiList(euiRow(1)); Mock.ns.GetDB().showCountdown = false
    roll(1, 1000); M.Advance(0.5); eq(euiButton(1), nil)
end)

out("Bags and other non-gear")
test("bags, quivers and recipes are left to you by default", function()
    boot(stock)
    roll(1, 4000); roll(2, 4001); roll(3, 5000); roll(4, 3000)
    eq(#M.rolled, 0)
    contains(M.ChatText(), "Leaving")
    contains(M.ChatText(), "bag")
end)
test("bags and other non-gear follow their own settings", function()
    boot(stock); M.Slash("bags need"); M.Slash("nongear pass")
    roll(1, 4000); eq(lastRoll()[2], NEED)
    roll(2, 5000); eq(lastRoll()[2], PASS)
end)
test("bag settings work without FLB", function()
    boot(stock); ForeverLevelingBiS_API = nil; M.Slash("bags need")
    roll(1, 4000); eq(lastRoll()[2], NEED)
end)

out("Profession materials")
local LINEN = 2589   -- a Tailoring reagent, not a Mining one
local function matStock() stock(); M.items[LINEN] = { classID = 7, subClassID = 5 } end
test("materials follow the non-upgrades setting by default", function()
    boot(matStock); M.myProfessions = { 197 }
    roll(1, LINEN); eq(lastRoll()[2], GREED)
end)
test("my professions: reagents use the materials action, others follow non-upgrades", function()
    boot(matStock); M.myProfessions = { 197 }; M.Slash("materials need")
    roll(1, LINEN); eq(lastRoll()[2], NEED)
    contains(M.ChatText(), "Tailoring reagent")
    M.myProfessions = { 186 }
    roll(2, LINEN); eq(lastRoll()[2], GREED)
end)
test("a profession learned later counts at once", function()
    boot(matStock); M.Slash("materials need")
    roll(1, LINEN); eq(lastRoll()[2], GREED)
    M.myProfessions = { 197 }
    roll(2, LINEN); eq(lastRoll()[2], NEED)
end)
test("let me choose: starts with your professions ticked, then uses the ticks", function()
    boot(matStock); M.myProfessions = { 197 }; M.Slash("materials need"); M.Slash("materials pick")
    eq(ForeverAutoRollDB.account.matProfs[197], true)
    roll(1, LINEN); eq(lastRoll()[2], NEED)
    ForeverAutoRollDB.account.matProfs = { [186] = true }
    roll(2, LINEN); eq(lastRoll()[2], GREED)
end)
test("all materials: any trade good counts, without FLB too", function()
    boot(matStock); ForeverLevelingBiS_API = nil
    M.Slash("materials need"); M.Slash("materials all")
    roll(1, 2000)
    eq(lastRoll()[2], NEED)
    contains(M.ChatText(), "Cloth")
end)
test("a reagent that isn't a trade good counts; gear never does", function()
    boot(stock); M.myProfessions = { 197 }; M.Slash("materials need")
    local reagents = Mock.ns.ProfessionReagents[197]
    M.items[reagents[1]] = { classID = 15, subClassID = 0 }
    M.items[reagents[2]] = { classID = 4, subClassID = 1 }
    roll(1, reagents[1]); eq(lastRoll()[2], NEED)
    roll(2, reagents[2]); eq(lastRoll()[2], GREED)
end)

out("Carrying over older materials settings")
local function old(t) return function() matStock(); ForeverAutoRollDB = { version = 2, account = t, chars = {}, useChar = {} } end end
test("handling off -> same as non-upgrades", function()
    boot(old({ matEnabled = false, matAction = "need", matUseCats = true, matCats = { cloth = true } }))
    local d = Mock.ns.GetDB()
    eq(d.matAction, "other"); eq(d.matWhich, "mine"); eq(d.matEnabled, nil); eq(d.matCats, nil)
end)
test("ticked professions, item types off -> let me choose, same ticks", function()
    boot(old({ matEnabled = true, matAction = "need", matUseCats = false, matProfs = { [197] = true } }))
    local d = Mock.ns.GetDB()
    eq(d.matAction, "need"); eq(d.matWhich, "pick"); eq(d.matProfs[197], true)
    roll(1, LINEN); eq(lastRoll()[2], NEED)
end)
test("every item type ticked -> all materials", function()
    boot(old({ matEnabled = true, matAction = "greed", matUseCats = true, matCats = { cloth = true, herb = true } }))
    eq(Mock.ns.GetDB().matWhich, "all"); eq(Mock.ns.GetDB().matAction, "greed")
end)
test("some item types unticked, no professions -> my professions", function()
    boot(old({ matEnabled = true, matAction = "need", matUseCats = true, matCats = { cloth = true, herb = false } }))
    eq(Mock.ns.GetDB().matWhich, "mine")
end)
test("a character's own settings and v1 flat settings carry over too", function()
    boot(function() ForeverAutoRollDB = { version = 2, account = {}, useChar = { ["Tester-Realm"] = true },
        chars = { ["Tester-Realm"] = { matEnabled = true, matAction = "need", matUseCats = false, matProfs = { [186] = true } } } } end)
    eq(Mock.ns.GetDB().matWhich, "pick"); eq(Mock.ns.GetDB().matAction, "need")
    boot(function() ForeverAutoRollDB = { matEnabled = true, matAction = "pass", matUseCats = true } end)
    eq(Mock.ns.GetDB().matWhich, "all"); eq(Mock.ns.GetDB().matAction, "pass"); eq(ForeverAutoRollDB.matEnabled, nil)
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
    contains(M.ChatText(), "handled as: crafting material (Cloth)")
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
        "upgrade greed", "unknown pass", "materials mine", "materials off", "materials on", "delay 3", "bags", "nonsense" }) do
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
test("which materials: the profession list shows only for Let me choose, pre-ticked", function()
    boot(stock); M.myProfessions = { 197 }
    Mock.ns.RefreshOptions()
    contains(_G.ForeverAutoRollMine:GetText(), "Tailoring", "my professions line")
    local box = _G.ForeverAutoRollCB_prof197
    eq(box:IsShown(), false, "box shown for My professions")
    M.ddButtons = {}; _G.ForeverAutoRollDD_matwhich._init()
    for _, b in ipairs(M.ddButtons) do if b.value == "pick" then b.func() end end
    eq(box:IsShown(), true, "box shown for Let me choose")
    eq(box:GetChecked(), true, "own profession pre-ticked")
    eq(_G.ForeverAutoRollCB_prof186:GetChecked(), false)
end)

out(string.format("\n%d passed, %d failed", results.pass, results.fail))
return results.fail
