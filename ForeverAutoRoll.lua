--[[
  Forever Auto Roll
  Rolls on group loot for you, using Forever Leveling BiS (ForeverLevelingBiS_API v2)
  to decide whether an item is an upgrade for your main spec.

  Per roll, in order:
    1. Profession material (if enabled and its category is ticked) -> materials action
    2. gain > minGain                                              -> "upgrade" action (default Need)
    3. anything else                                               -> "other" action   (default Greed)
    4. item data never loaded in time                              -> "unknown" action (default Greed)

  Settings can be account-wide or per character (see /far profile).
]]

local ADDON_NAME, ns = ...
local FAR = CreateFrame("Frame")
local PREFIX = "|cff33ff99FAR|r: "

local ROLL = { pass = 0, need = 1, greed = 2, disenchant = 3 }
local ROLL_NAME = { [0] = "Pass", [1] = "Need", [2] = "Greed", [3] = "Disenchant" }
local QUALITY_NAME = { [0] = "poor", [1] = "common", [2] = "uncommon", [3] = "rare", [4] = "epic", [5] = "legendary" }
local QUALITY_BY_NAME = {
    poor = 0, gray = 0, grey = 0,
    common = 1, white = 1,
    uncommon = 2, green = 2,
    rare = 3, blue = 3,
    epic = 4, purple = 4,
    legendary = 5, orange = 5,
}

------------------------------------------------------------------------
-- Profession material categories
-- match = list of { itemClassID [, itemSubClassID] }; no subclass = any.
-- Class 7 = Trade Goods, class 3 = Gems. Use "/far item <link>" to check
-- how an item is classified on your client.
------------------------------------------------------------------------

local MATERIAL_CATEGORIES = {
    { key = "cloth",       label = "Cloth",                match = { { 7, 5 } } },
    { key = "leather",     label = "Leather",              match = { { 7, 6 } } },
    { key = "metal",       label = "Metal & Stone",        match = { { 7, 7 } } },
    { key = "herb",        label = "Herbs",                match = { { 7, 9 } } },
    { key = "elemental",   label = "Elemental",            match = { { 7, 10 } } },
    { key = "enchanting",  label = "Enchanting",           match = { { 7, 12 } } },
    { key = "cooking",     label = "Cooking",              match = { { 7, 8 } } },
    { key = "engineering", label = "Engineering",          match = { { 7, 1 }, { 7, 2 }, { 7, 3 } } },
    { key = "gems",        label = "Gems & Jewelcrafting", match = { { 3 }, { 7, 4 } } },
    { key = "other",       label = "Other trade goods",    match = { { 7, 0 }, { 7, 11 }, { 7, 13 } } },
}
ns.MATERIAL_CATEGORIES = MATERIAL_CATEGORIES

local MATERIAL_LOOKUP, MATERIAL_LABEL = {}, {}
for _, cat in ipairs(MATERIAL_CATEGORIES) do
    MATERIAL_LABEL[cat.key] = cat.label
    for _, m in ipairs(cat.match) do
        local byClass = MATERIAL_LOOKUP[m[1]]
        if not byClass then byClass = {}; MATERIAL_LOOKUP[m[1]] = byClass end
        byClass[m[2] or "any"] = cat.key
    end
end

local GetInstant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant

local function MaterialCategory(link)
    if not (GetInstant and link) then return nil end
    local _, _, _, _, _, classID, subClassID = GetInstant(link)
    if not classID then return nil end
    local byClass = MATERIAL_LOOKUP[classID]
    if not byClass then return nil end
    return byClass[subClassID] or byClass.any
end

------------------------------------------------------------------------
-- Settings: defaults, account/character profiles
------------------------------------------------------------------------

local DEFAULTS = {
    enabled = true,
    upgradeAction = "need",   -- need | greed
    otherAction = "greed",    -- greed | disenchant | pass | ignore
    unknownAction = "greed",  -- greed | pass | ignore
    minQuality = 2,           -- only auto-roll on items at or above this quality
    maxQuality = 4,           -- ...and at or below this one (others are left to you)
    minGain = 0,              -- gain must be greater than this to count as an upgrade
    confirmBind = true,       -- auto-click the "this item will bind" popup for rolls we made
    verbose = true,
    dryRun = false,           -- print what would happen, don't roll

    matEnabled = false,       -- handle profession materials separately
    matAction = "need",       -- need | greed | pass | ignore
    matUseCats = true,        -- match materials by item type (matCats below)
    matCats = {},             -- category key -> true/false (filled below: all on)
    matProfs = {},            -- profession skill line ID -> true: its reagents count as materials
}
for _, cat in ipairs(MATERIAL_CATEGORIES) do DEFAULTS.matCats[cat.key] = true end

local function DeepCopy(v)
    if type(v) ~= "table" then return v end
    local t = {}
    for k, x in pairs(v) do t[k] = DeepCopy(x) end
    return t
end

local function FillDefaults(t)
    for k, v in pairs(DEFAULTS) do
        if t[k] == nil then
            t[k] = DeepCopy(v)
        elseif type(v) == "table" and type(t[k]) == "table" then
            for k2, v2 in pairs(v) do
                if t[k][k2] == nil then t[k][k2] = DeepCopy(v2) end
            end
        end
    end
end

-- Saved variable layout (version 2):
--   account  = settings used by every character that hasn't opted out
--   chars    = ["Name-Realm"] = that character's own settings
--   useChar  = ["Name-Realm"] = true when that character uses its own settings
local root, charKey
local db   -- the active settings table (account's or this character's)

local function Migrate(saved)
    if saved.version == 2 then return saved end
    -- Version 1 stored settings flat in the root. Move them into "account".
    local account = {}
    for k in pairs(DEFAULTS) do
        if saved[k] ~= nil then account[k] = saved[k]; saved[k] = nil end
    end
    saved.account, saved.chars, saved.useChar, saved.version = account, {}, {}, 2
    return saved
end

local function Nonblank(s) if type(s) == "string" and s ~= "" then return s end end

-- Keys this character may be saved under, best first. On WoW: Forever GetRealmName() returns ""
-- (and GetNormalizedRealmName() sometimes does too), so try every source, ending with the
-- realm ID in the player's GUID ("Player-6922-..."), which is always there.
local function CharKeys()
    local name = Nonblank(UnitName("player"))
    if not name then return {} end
    local _, fullRealm = UnitFullName and UnitFullName("player")
    local realm = Nonblank(fullRealm)
        or Nonblank(GetNormalizedRealmName and GetNormalizedRealmName())
        or Nonblank(GetRealmName and GetRealmName())
    local guid = UnitGUID and UnitGUID("player")
    local realmID = type(guid) == "string" and guid:match("^Player%-(%d+)%-")
    local keys = {}
    if realm then keys[#keys + 1] = name .. "-" .. realm end
    if realmID then keys[#keys + 1] = name .. "-" .. realmID end
    return keys
end

-- The key to use: one this character already has settings under, else the best one.
local function CharKey()
    local keys = CharKeys()
    for _, k in ipairs(keys) do
        if root and (root.useChar[k] or root.chars[k]) then return k end
    end
    return keys[1]
end

local function SelectProfile()
    if not root then return end
    charKey = CharKey()
    if charKey and root.useChar[charKey] then
        root.chars[charKey] = root.chars[charKey] or DeepCopy(root.account)
        FillDefaults(root.chars[charKey])
        db = root.chars[charKey]
    else
        db = root.account
    end
end

ns.DEFAULTS = DEFAULTS
ns.GetDB = function() return db end
ns.GetCharKey = function() return charKey end

local warnedNoAPI = false

------------------------------------------------------------------------
-- Helpers
------------------------------------------------------------------------

local function Print(msg) DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. msg) end
local function Say(msg) if db.verbose then Print(msg) end end
ns.Print, ns.Say = Print, Say

local function GetFLB()
    local api = _G.ForeverLevelingBiS_API
    if api and (api.version or 1) >= 2 and api.GetGain then
        return api
    end
end
ns.GetFLB = GetFLB

-- Forever Leveling BiS counts an item as an upgrade from UPGRADE_GAIN (0.05) up,
-- the same line as its green bag arrow. Our own minimum can only raise that bar.
function ns.GetThreshold()
    local FLB = GetFLB()
    return math.max((db and db.minGain) or 0, (FLB and FLB.UPGRADE_GAIN) or 0)
end

function ns.IsCharProfile()
    return root ~= nil and charKey ~= nil and root.useChar[charKey] == true
end

function ns.GetProfileLabel()
    if ns.IsCharProfile() then return "this character (" .. charKey .. ")" end
    return "account-wide"
end

function ns.SetCharProfile(on)
    if root and not charKey then SelectProfile() end   -- name/realm may have loaded since login
    if not (root and charKey) then Print("Character info isn't available yet, try again in a moment."); return end
    if on then
        if not root.chars[charKey] then root.chars[charKey] = DeepCopy(root.account) end
        root.useChar[charKey] = true
    else
        root.useChar[charKey] = nil
    end
    SelectProfile()
    Print("now using " .. ns.GetProfileLabel() .. " settings.")
    if ns.RefreshOptions then ns.RefreshOptions() end
end

function ns.CopyAccountToChar()
    if not ns.IsCharProfile() then return end
    root.chars[charKey] = DeepCopy(root.account)
    SelectProfile()
    Print("copied the account-wide settings to this character.")
    if ns.RefreshOptions then ns.RefreshOptions() end
end

function ns.ResetActive()
    for k, v in pairs(DEFAULTS) do db[k] = DeepCopy(v) end
end

-- Reagents seen in the player's own profession windows that the built-in list lacks:
-- learned[skillLineID][itemID] = true. Account-wide, shared by all characters.
function ns.GetLearned()
    if not root then return {} end
    root.learned = root.learned or {}
    return root.learned
end

-- Professions this character has opened a window for (fallback for ns.GetMyProfessions).
function ns.GetSeen()
    if not (root and charKey) then return {} end
    root.seen = root.seen or {}
    root.seen[charKey] = root.seen[charKey] or {}
    return root.seen[charKey]
end
function ns.MarkSeen(id) ns.GetSeen()[id] = true end

-- Built-in reagent lists (MaterialsData.lua), as sets.
local staticSets = {}
local function StaticSet(prof)
    local set = staticSets[prof]
    if not set then
        set = {}
        local list = ns.ProfessionReagents and ns.ProfessionReagents[prof]
        if list then for _, id in ipairs(list) do set[id] = true end end
        staticSets[prof] = set
    end
    return set
end
function ns.IsStaticReagent(prof, itemID) return StaticSet(prof)[itemID] == true end
function ns.StaticCount(prof)
    local n = 0
    for _ in pairs(StaticSet(prof)) do n = n + 1 end
    return n
end
function ns.ReagentCount(prof)
    local n = ns.StaticCount(prof)
    local l = root and root.learned and root.learned[prof]
    if l then for _ in pairs(l) do n = n + 1 end end
    return n
end

-- Old versions keyed professions by name and learned reagents per name. Convert what can
-- be converted (names we know) and drop the rest.
local function MigrateProfessions()
    if not root then return end
    local byName = {}
    for id, name in pairs(ns.ProfessionNames or {}) do byName[name:lower()] = id end
    local function fixProfs(t)
        if type(t) ~= "table" or type(t.matProfs) ~= "table" then return end
        local out = {}
        for k, v in pairs(t.matProfs) do
            local id = type(k) == "number" and k or byName[tostring(k):lower()]
            if id and ns.ProfessionNames and ns.ProfessionNames[id] and v then out[id] = true end
        end
        t.matProfs = out
    end
    fixProfs(root.account)
    for _, c in pairs(root.chars or {}) do fixProfs(c) end
    if root.learned then
        for k in pairs(root.learned) do
            if type(k) ~= "number" then root.learned[k] = nil end
        end
    end
end

-- Name of the first ticked profession whose reagent list holds this item.
-- Gear is skipped on purpose: weapons and armor are judged by Forever Leveling BiS.
local function ProfessionReagentOf(link)
    local id = tonumber(link:match("item:(%d+)"))
    if not (id and db.matProfs) then return nil end
    if GetInstant then
        local classID = select(6, GetInstant(link))
        if classID == 2 or classID == 4 then return nil end
    end
    for prof, on in pairs(db.matProfs) do
        if on then
            local l = root and root.learned and root.learned[prof]
            if ns.IsStaticReagent(prof, id) or (l and l[id]) then
                return ns.ProfName and ns.ProfName(prof) or tostring(prof)
            end
        end
    end
end

-- Turn a wanted action into a roll type the item actually allows.
-- Returns nil for "ignore" (leave it to the player).
local function Resolve(action, canNeed, canGreed, canDE)
    if action == "ignore" then return nil end
    if action == "need" and canNeed then return ROLL.need end
    if action == "disenchant" and canDE then return ROLL.disenchant end
    if action ~= "pass" and canGreed then return ROLL.greed end
    return ROLL.pass
end

local function Describe(p)
    return p.link or p.name or "item"
end

------------------------------------------------------------------------
-- Rolling
------------------------------------------------------------------------

local pending = {}   -- rollID -> { link, name, deadline, canNeed, canGreed, canDE }
local ours = {}      -- rollID -> rollType we sent (so we only auto-confirm our own rolls)

local function Finish(rollID, p, rollType, why)
    pending[rollID] = nil
    if rollType == nil then
        Say("Leaving " .. Describe(p) .. " for you (" .. why .. ").")
        return
    end
    if db.dryRun then
        Say("[dry run] would " .. ROLL_NAME[rollType] .. " on " .. Describe(p) .. " (" .. why .. ").")
        return
    end
    ours[rollID] = rollType
    Say(ROLL_NAME[rollType] .. " on " .. Describe(p) .. " (" .. why .. ").")
    RollOnLoot(rollID, rollType)
end

-- Returns true when the roll has been handled (or can no longer be).
local function Process(rollID, p)
    if not p.link then
        p.link = GetLootRollItemLink(rollID)   -- can be nil for a moment after the roll starts
    end
    local expired = GetTime() >= p.deadline

    if not p.link then
        if expired then
            Finish(rollID, p, Resolve(db.unknownAction, p.canNeed, p.canGreed, p.canDE), "item never loaded")
            return true
        end
        return false
    end

    -- 1. Profession materials (needs no Forever Leveling BiS data)
    if db.matEnabled then
        local why
        local cat = db.matUseCats and MaterialCategory(p.link)
        if cat and db.matCats[cat] then
            why = MATERIAL_LABEL[cat]
        else
            local prof = ProfessionReagentOf(p.link)
            if prof then why = prof .. " reagent" end
        end
        if why then
            Finish(rollID, p, Resolve(db.matAction, p.canNeed, p.canGreed, p.canDE),
                "profession material: " .. why)
            return true
        end
    end

    -- 2/3. Gear upgrades via Forever Leveling BiS
    local FLB = GetFLB()
    if not FLB then
        Finish(rollID, p, nil, "Forever Leveling BiS not available")
        return true
    end

    local gain, loading = FLB.GetGain(p.link)
    if loading then
        if not expired then return false end
        Finish(rollID, p, Resolve(db.unknownAction, p.canNeed, p.canGreed, p.canDE), "item data never loaded")
        return true
    end

    if gain and gain > 0 and gain >= ns.GetThreshold() then
        Finish(rollID, p, Resolve(db.upgradeAction, p.canNeed, p.canGreed, p.canDE),
            string.format("upgrade, +%.2f", gain))
    elseif gain == nil then
        Finish(rollID, p, Resolve(db.otherAction, p.canNeed, p.canGreed, p.canDE), "not usable for your spec")
    else
        Finish(rollID, p, Resolve(db.otherAction, p.canNeed, p.canGreed, p.canDE),
            string.format("not an upgrade, %+.2f", gain))
    end
    return true
end

local function ProcessAll()
    for rollID, p in pairs(pending) do
        Process(rollID, p)
    end
end

------------------------------------------------------------------------
-- Events
------------------------------------------------------------------------

local function OnStartLootRoll(rollID, rollTime)
    if not (db and db.enabled) then return end

    if not GetFLB() and not db.matEnabled then
        if not warnedNoAPI then
            warnedNoAPI = true
            Print("Forever Leveling BiS (API v2+) not found, so I'm leaving rolls to you.")
        end
        return
    end

    local _, name, _, quality, _, canNeed, canGreed, canDE = GetLootRollItemInfo(rollID)
    quality = quality or 0
    if quality < db.minQuality or quality > db.maxQuality then return end

    -- rollTime is in milliseconds on classic clients; guard against seconds.
    local seconds = (rollTime or 60000)
    if seconds > 1000 then seconds = seconds / 1000 end

    local p = {
        link = GetLootRollItemLink(rollID),
        name = name,
        canNeed = canNeed, canGreed = canGreed, canDE = canDE,
        deadline = GetTime() + math.max(seconds - 5, 1), -- decide with a safety margin
    }
    pending[rollID] = p
    Process(rollID, p)
end

local function OnConfirmRoll(rollID, rollType)
    if not (db and db.enabled and db.confirmBind) then return end
    if ours[rollID] and ours[rollID] == rollType then
        ConfirmLootRoll(rollID, rollType)
        ours[rollID] = nil
        -- Blizzard's own handler may open the popup after this one runs, so hide it a moment later too.
        local function hide()
            StaticPopup_Hide("CONFIRM_LOOT_ROLL")
        end
        hide()
        if C_Timer and C_Timer.After then C_Timer.After(0.1, hide) end
    end
end

FAR:SetScript("OnEvent", function(_, event, ...)
    if event == "ADDON_LOADED" then
        if (...) ~= ADDON_NAME then return end
        ForeverAutoRollDB = ForeverAutoRollDB or {}
        root = Migrate(ForeverAutoRollDB)
        FillDefaults(root.account)
        MigrateProfessions()
        SelectProfile()
        if ns.InitOptions then ns.InitOptions() end
    elseif event == "PLAYER_LOGIN" then
        SelectProfile()   -- the character name/realm are guaranteed to be known by now
        local FLB = GetFLB()
        if FLB and FLB.OnChanged then
            FLB.OnChanged(ProcessAll)
        elseif not FLB then
            Print("Forever Leveling BiS (API v2+) not detected. Install/enable it for gear auto-rolling to work.")
        end
        if ns.RefreshOptions then ns.RefreshOptions() end
    elseif event == "START_LOOT_ROLL" then
        OnStartLootRoll(...)
    elseif event == "CANCEL_LOOT_ROLL" then
        local rollID = ...
        pending[rollID] = nil
        ours[rollID] = nil
    elseif event == "CONFIRM_LOOT_ROLL" or event == "CONFIRM_DISENCHANT_ROLL" then
        OnConfirmRoll(...)
    elseif event == "GET_ITEM_INFO_RECEIVED" then
        ProcessAll()
    end
end)

FAR:RegisterEvent("ADDON_LOADED")
FAR:RegisterEvent("PLAYER_LOGIN")
FAR:RegisterEvent("START_LOOT_ROLL")
FAR:RegisterEvent("CANCEL_LOOT_ROLL")
FAR:RegisterEvent("CONFIRM_LOOT_ROLL")
FAR:RegisterEvent("GET_ITEM_INFO_RECEIVED")
pcall(FAR.RegisterEvent, FAR, "CONFIRM_DISENCHANT_ROLL") -- not present on every client

-- Retry pending rolls while item data is still loading, and enforce the deadline.
local elapsed = 0
FAR:SetScript("OnUpdate", function(_, dt)
    elapsed = elapsed + dt
    if elapsed < 0.25 then return end
    elapsed = 0
    if next(pending) then ProcessAll() end
end)

------------------------------------------------------------------------
-- Slash commands
------------------------------------------------------------------------

local function OnOff(arg)
    arg = (arg or ""):lower()
    if arg == "on" or arg == "1" or arg == "true" then return true end
    if arg == "off" or arg == "0" or arg == "false" then return false end
end

local function ParseQuality(s)
    if not s then return nil end
    s = s:lower()
    return QUALITY_BY_NAME[s] or tonumber(s)
end

local function Status()
    Print(string.format("%s | settings: %s", db.enabled and "|cff00ff00ON|r" or "|cffff0000OFF|r", ns.GetProfileLabel()))
    Print(string.format("upgrade: %s | other: %s | unknown: %s", db.upgradeAction, db.otherAction, db.unknownAction))
    Print(string.format("quality %s to %s | upgrade at gain >= %s | confirm bind: %s | verbose: %s | dry run: %s",
        QUALITY_NAME[db.minQuality] or db.minQuality, QUALITY_NAME[db.maxQuality] or db.maxQuality,
        ns.GetThreshold(), tostring(db.confirmBind), tostring(db.verbose), tostring(db.dryRun)))
    Print(string.format("profession materials: %s%s", db.matEnabled and ("ON, " .. db.matAction) or "off",
        db.matEnabled and " (categories in the settings panel)" or ""))
    if not GetFLB() then Print("|cffff8800Forever Leveling BiS API v2+ not detected.|r") end
end

local function Help()
    Print("commands (/far or /autoroll):")
    print("  /far config                    open the settings panel")
    print("  /far on | off")
    print("  /far profile character|account  use per-character or account-wide settings")
    print("  /far upgrade need|greed        what to do with upgrades")
    print("  /far other greed|disenchant|pass|ignore   what to do with non-upgrades")
    print("  /far unknown greed|pass|ignore  if item data won't load in time")
    print("  /far materials on|off|need|greed|pass|ignore   profession materials")
    print("  /far materials mine            tick the professions this character has")
    print("  /far professions               reagent counts per profession")
    print("  /far scan                      read the open profession window (reports what it found)")
    print("  /far item <link or ID>         show how an item is classified and its BiS gain")
    print("  /far debug                     show what the client supports (for bug reports)")
    print("  /far quality <min> [max]       e.g. green epic, or 2 4")
    print("  /far gain <number>             raise the bar for an upgrade above the addon's own")
    print("  /far confirm|verbose|dry on|off")
    print("  /far reset                     reset the active settings")
end

SLASH_FOREVERAUTOROLL1 = "/far"
SLASH_FOREVERAUTOROLL2 = "/autoroll"

local function ItemCommand(msg)
    -- Take the item from a shift-clicked link, a bare item ID, or "item:1234".
    local id = tonumber(msg:match("item:(%d+)")) or tonumber(msg:match("^%S+%s+(%d+)"))
    -- Colour code is |cffRRGGBB on old clients, |cnIQ4: (quality colour) on this one.
    local link = msg:match("|c[^|]+|Hitem:.-|h%[.-%]|h|r") or msg:match("|Hitem:.-|h%[.-%]|h")
    if not id then
        Print("Usage: /far item <shift-click an item, or an item ID>")
        return
    end
    if not GetInstant then
        Print("this client has no GetItemInfoInstant, so I can't classify items.")
        return
    end
    local target = link or id
    local _, itemType, subType, _, _, classID, subClassID = GetInstant(target)
    if not classID then
        Print("item " .. id .. ": the game has no data for it (wrong ID?).")
        return
    end
    local cat = MaterialCategory(target)
    local label = link or ("item " .. id)
    Print(string.format("%s: %s (%s) / %s (%s)", label, tostring(itemType), tostring(classID), tostring(subType), tostring(subClassID)))
    Print("item type match: " .. (cat and MATERIAL_LABEL[cat] or "none"))
    local mine = {}
    for prof in pairs(ns.ProfessionNames or {}) do
        local l = root and root.learned and root.learned[prof]
        if ns.IsStaticReagent(prof, id) or (l and l[id]) then
            mine[#mine + 1] = ns.ProfName(prof) .. ((db.matProfs and db.matProfs[prof]) and " (ticked)" or "")
        end
    end
    table.sort(mine)
    Print("reagent of: " .. (#mine > 0 and table.concat(mine, ", ") or "no tracked profession")
        .. ((classID == 2 or classID == 4) and "  [gear: judged by BiS, not as a material]" or ""))
    local FLB = GetFLB()
    if not FLB then
        Print("Forever Leveling BiS gain: API not detected.")
    else
        local ok, gain, loading = pcall(FLB.GetGain, link or id)   -- FLB takes a link or a numeric ID
        if not ok then Print("Forever Leveling BiS error: " .. tostring(gain))
        elseif loading then Print("Forever Leveling BiS gain: still loading, try again.")
        else Print("Forever Leveling BiS gain: " .. (gain ~= nil and string.format("%+.2f", gain) or "none (not usable)")) end
    end
end

local function Debug()
    Print("version " .. tostring(GetAddOnMetadata and GetAddOnMetadata(ADDON_NAME, "Version") or (C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON_NAME, "Version")) or "?"))
    local function yes(v) return v and "yes" or "NO" end
    Print("settings loaded: " .. yes(db) .. " | profile: " .. ns.GetProfileLabel())
    Print("GetItemInfoInstant: " .. yes(GetInstant) .. " | Forever Leveling BiS API: " .. yes(GetFLB()))
    local T = C_TradeSkillUI
    Print(string.format("C_TradeSkillUI: %s | GetAllRecipeIDs: %s | GetRecipeSchematic: %s | GetBaseProfessionInfo: %s | C_Timer: %s",
        yes(T), yes(T and T.GetAllRecipeIDs), yes(T and T.GetRecipeSchematic), yes(T and T.GetBaseProfessionInfo), yes(C_Timer and C_Timer.After)))
    if T and T.GetBaseProfessionInfo then
        local ok, base = pcall(T.GetBaseProfessionInfo)
        if ok and type(base) == "table" then
            Print(string.format("open window reports: %s (id %s, parent %s)", tostring(base.professionName), tostring(base.professionID), tostring(base.parentProfessionID)))
        else
            Print("open window reports: nothing")
        end
    end
    local mine = {}
    for id in pairs(ns.GetMyProfessions and ns.GetMyProfessions() or {}) do mine[#mine + 1] = ns.ProfName(id) .. " (" .. id .. ")" end
    table.sort(mine)
    Print("your professions: " .. (#mine > 0 and table.concat(mine, ", ") or "none found"))
end

local function ProfessionsCommand()
    local mine = ns.GetMyProfessions and ns.GetMyProfessions() or {}
    for _, id in ipairs(ns.ProfessionOrder or {}) do
        local extra = 0
        local l = root and root.learned and root.learned[id]
        if l then for _ in pairs(l) do extra = extra + 1 end end
        Print(string.format("%s: %d reagents (%d learned from your windows)%s%s", ns.ProfName(id), ns.ReagentCount(id), extra,
            mine[id] and " [yours]" or "", (db.matProfs and db.matProfs[id]) and " [counted as materials]" or ""))
    end
end

local function HandleSlash(msg)
    msg = msg or ""
    if not db then
        Print("settings aren't loaded yet. Wait for the game to finish loading and try again.")
        return
    end
    local cmd, a, b = msg:lower():match("^%s*(%S*)%s*(%S*)%s*(%S*)")
    local function pick(field, valid)
        if valid[a] then db[field] = a; Print(field .. " = " .. a)
        else Print("Use one of: " .. table.concat((function() local t = {} for k in pairs(valid) do t[#t+1] = k end table.sort(t) return t end)(), ", ")) end
    end

    if cmd == "" or cmd == "status" then
        Status()
    elseif cmd == "help" or cmd == "?" then
        Help()
    elseif cmd == "config" or cmd == "options" or cmd == "settings" then
        if ns.OpenOptions then ns.OpenOptions() end
    elseif cmd == "on" or cmd == "off" then
        db.enabled = (cmd == "on"); Status()
    elseif cmd == "profile" then
        if a == "char" or a == "character" then ns.SetCharProfile(true)
        elseif a == "account" or a == "shared" then ns.SetCharProfile(false)
        else Print("Usage: /far profile character|account  (currently " .. ns.GetProfileLabel() .. ")") end
    elseif cmd == "upgrade" then
        pick("upgradeAction", { need = true, greed = true })
    elseif cmd == "other" then
        pick("otherAction", { greed = true, disenchant = true, pass = true, ignore = true })
    elseif cmd == "unknown" then
        pick("unknownAction", { greed = true, pass = true, ignore = true })
    elseif cmd == "materials" or cmd == "mats" then
        local v = OnOff(a)
        if v ~= nil then
            db.matEnabled = v; Print("profession materials handling = " .. (v and "on" or "off"))
        elseif a == "need" or a == "greed" or a == "pass" or a == "ignore" then
            db.matAction = a; Print("materials action = " .. a)
        elseif a == "mine" then
            local names = ns.TickMyProfessions and ns.TickMyProfessions() or {}
            Print(#names > 0 and ("ticked your professions: " .. table.concat(names, ", ")) or "no professions found on this character.")
        else
            Print("Usage: /far materials on|off|need|greed|pass|ignore|mine  (item types are in the settings panel)")
        end
    elseif cmd == "scan" or cmd == "learn" then
        ns.ScanOpenWindows()
    elseif cmd == "professions" or cmd == "profs" then
        ProfessionsCommand()
    elseif cmd == "item" then
        ItemCommand(msg)
    elseif cmd == "debug" then
        Debug()
    elseif cmd == "quality" then
        local lo, hi = ParseQuality(a), ParseQuality(b) or ParseQuality(a)
        if lo and hi and lo <= hi then
            db.minQuality, db.maxQuality = lo, hi
            Print("auto-rolling " .. (QUALITY_NAME[lo] or lo) .. " to " .. (QUALITY_NAME[hi] or hi) .. " items")
        else
            Print("Usage: /far quality <min> [max]  (poor, common, uncommon, rare, epic, legendary or 0-5)")
        end
    elseif cmd == "gain" then
        local n = tonumber(a)
        if n then db.minGain = n; Print("minimum gain = " .. n .. " (never below the addon's own upgrade threshold, now " .. ns.GetThreshold() .. ")") else Print("Usage: /far gain <number>") end
    elseif cmd == "confirm" or cmd == "verbose" or cmd == "dry" then
        local v = OnOff(a)
        local field = (cmd == "confirm" and "confirmBind") or (cmd == "dry" and "dryRun") or "verbose"
        if v == nil then Print("Usage: /far " .. cmd .. " on|off") else db[field] = v; Print(field .. " = " .. tostring(v)) end
    elseif cmd == "reset" then
        ns.ResetActive()
        Print("settings reset (" .. ns.GetProfileLabel() .. ")."); Status()
    else
        Help()
    end
    if ns.RefreshOptions then ns.RefreshOptions() end
end

-- Never fail silently: any Lua error in a command is printed to chat.
SlashCmdList["FOREVERAUTOROLL"] = function(msg)
    local ok, err = xpcall(HandleSlash, function(e) return tostring(e) end, msg)
    if not ok then Print("|cffff4444error:|r " .. tostring(err) .. "  (please report this)") end
end

-- Used by the settings panel and /far materials mine.
function ns.TickMyProfessions()
    local names = {}
    if not db then return names end
    db.matProfs = db.matProfs or {}
    for id in pairs(ns.GetMyProfessions and ns.GetMyProfessions() or {}) do
        db.matProfs[id] = true
        names[#names + 1] = ns.ProfName(id)
    end
    table.sort(names)
    return names
end
