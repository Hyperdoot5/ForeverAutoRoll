--[[
  Minimal fake WoW: Forever API for testing Forever Auto Roll outside the game.
  Only what the addon touches is modelled. Everything here is test scaffolding;
  it proves logic and syntax, not that the real client behaves the same.

  Mock.Reset() builds a fresh world; Mock.LoadAddon() loads the .toc files into it.
]]

Mock = {}
local M = Mock

-- WoW's xpcall passes extra arguments to the function (Ace3 and other installed
-- addons rely on it); stock Lua 5.1's drops them. Match the game.
local rawXpcall = xpcall
xpcall = function(f, handler, ...)
    local n, args = select("#", ...), { ... }
    return rawXpcall(function() return f(unpack(args, 1, n)) end, handler)
end

------------------------------------------------------------------------
-- Widgets: any unknown method is a no-op, so UI code runs.
------------------------------------------------------------------------

local function noop() end

local Widget = {}
function Widget.SetScript(self, name, fn) self._scripts[name] = fn end
function Widget.GetScript(self, name) return self._scripts[name] end
function Widget.HookScript(self, name, fn)
    local old = self._scripts[name]
    self._scripts[name] = function(...) if old then old(...) end fn(...) end
end
function Widget.RegisterEvent(self, ev)
    if M.unknownEvents[ev] then error("Attempt to register unknown event \"" .. ev .. "\"") end
    self._events[ev] = true
end
function Widget.UnregisterEvent(self, ev) self._events[ev] = nil end
function Widget.IsEventRegistered(self, ev) return self._events[ev] == true end
function Widget.SetText(self, t) self._text = t end
function Widget.GetText(self) return self._text end
function Widget.SetChecked(self, v) self._checked = v and true or false end
function Widget.GetChecked(self) return self._checked end
function Widget.Enable(self) self._enabled = true end
function Widget.Disable(self) self._enabled = false end
function Widget.IsEnabled(self) return self._enabled end
function Widget.Show(self) self._shown = true; local f = self._scripts.OnShow; if f then f(self) end end
function Widget.Hide(self) self._shown = false end
function Widget.IsVisible(self) return self._shown end
function Widget.IsShown(self) return self._shown end
function Widget.SetSize(self, w, h) self._w, self._h = w, h end
function Widget.SetWidth(self, w) self._w = w end
function Widget.SetPoint(self, ...) self._point = { ... } end
function Widget.GetPoint(self) if self._point then return unpack(self._point) end end
function Widget.GetName(self) return self._name end
function Widget.CreateFontString(self, name) return M.NewWidget("FontString", name) end
function Widget.CreateTexture(self) return M.NewWidget("Texture") end
function Widget.Click(self) local f = self._scripts.OnClick; if f then f(self, "LeftButton") end end

local WidgetMeta = { __index = function(_, k) return Widget[k] or noop end }

function M.NewWidget(kind, name, parent, template)
    local w = setmetatable({ _kind = kind, _name = name, _template = template, _scripts = {}, _events = {},
        _enabled = true, _shown = true }, WidgetMeta)
    M.frames[#M.frames + 1] = w
    if name then _G[name] = w end
    return w
end

------------------------------------------------------------------------
-- Driving the world
------------------------------------------------------------------------

function M.Fire(event, ...)
    for _, f in ipairs(M.frames) do
        if f._events[event] and f._scripts.OnEvent then f._scripts.OnEvent(f, event, ...) end
    end
end

-- Advance time by `seconds`, in 0.1 s steps: runs OnUpdate scripts and due timers.
function M.Advance(seconds)
    local steps = math.max(1, math.floor(seconds / 0.1 + 0.5))
    for _ = 1, steps do
        M.now = M.now + 0.1
        for _, f in ipairs(M.frames) do
            local u = f._scripts.OnUpdate
            if u then u(f, 0.1) end
        end
        local due = {}
        for i = #M.timers, 1, -1 do
            if M.timers[i].at <= M.now then due[#due + 1] = table.remove(M.timers, i) end
        end
        for i = #due, 1, -1 do due[i].fn() end
    end
end

function M.Slash(msg)
    SlashCmdList["FOREVERAUTOROLL"](msg)
end

function M.ChatText() return table.concat(M.chat, "\n") end
function M.ClearChat() M.chat = {} end

-- An item link, in the client's quality-colour format (|cnIQ4:) or the old one.
function M.Link(id, name, opts)
    opts = opts or {}
    local q = opts.quality or 2
    local color = opts.oldColor and "|cff1eff00" or ("|cnIQ" .. q .. ":")
    local suffix = opts.suffix or ""
    return color .. "|Hitem:" .. id .. "::::::" .. suffix .. "::60:::::|h[" .. name .. "]|h|r"
end

-- A group-loot roll. Fields: link, name, quality, canNeed, canGreed, canDE.
function M.StartRoll(rollID, r, rollTimeMs)
    M.rolls[rollID] = r
    M.Fire("START_LOOT_ROLL", rollID, rollTimeMs or 60000, 0)
end

------------------------------------------------------------------------
-- The world
------------------------------------------------------------------------

function M.Reset()
    M.frames, M.timers, M.chat = {}, {}, {}
    M.now = 1000
    M.rolls = {}            -- rollID -> roll data
    M.rolled = {}           -- list of { rollID, rollType }
    M.confirmed = {}        -- list of { rollID, rollType }
    M.items = {}            -- itemID -> { classID, subClassID, type, subType }
    M.gains = {}            -- itemID -> { gain, loading }
    M.laterGains = {}       -- itemID -> { gain, loading } for GetGain with opts.later
    M.specLines = { { spec = "fury", label = "Fury" } }   -- line 1 is the main spec
    M.lineGains = {}        -- line number -> itemID -> { gain, loading }, for the off specs
    M.requested = {}        -- item IDs asked of the server
    M.gainCalls = {}        -- args GetGain was called with
    M.openedCategory = nil
    M.unknownEvents = {}
    M.profession = nil      -- the open profession window (see below)

    ForeverAutoRollDB = nil
    SlashCmdList = {}
    SLASH_FOREVERAUTOROLL1, SLASH_FOREVERAUTOROLL2 = nil, nil

    DEFAULT_CHAT_FRAME = { AddMessage = function(_, msg) M.chat[#M.chat + 1] = msg end }
    print = function(...)
        local t = {}
        for i = 1, select("#", ...) do t[i] = tostring((select(i, ...))) end
        M.chat[#M.chat + 1] = table.concat(t, " ")
    end

    CreateFrame = function(kind, name, parent, template) return M.NewWidget(kind, name, parent, template) end
    UIParent = M.NewWidget("Frame", "UIParent")
    GameTooltip = M.NewWidget("GameTooltip", "GameTooltip")
    GetTime = function() return M.now end
    -- The player's identity. On WoW: Forever GetRealmName() (and sometimes GetNormalizedRealmName())
    -- return "", so tests can blank any of these.
    M.player = { name = "Tester", realm = "Realm", normalizedRealm = "Realm", fullRealm = "Realm",
                 guid = "Player-6922-0000ABCD" }
    UnitName = function() return M.player.name end
    UnitFullName = function() return M.player.name, M.player.fullRealm end
    GetRealmName = function() return M.player.realm end
    GetNormalizedRealmName = function() return M.player.normalizedRealm end
    UnitGUID = function() return M.player.guid end
    C_Timer = { After = function(sec, fn) M.timers[#M.timers + 1] = { at = M.now + sec, fn = fn } end }
    M.otherAddons = {}      -- name -> true for other loaded addons
    C_AddOns = {
        GetAddOnMetadata = function(_, field) if field == "Version" then return "test" end end,
        IsAddOnLoaded = function(name) return M.otherAddons[name] == true, M.otherAddons[name] == true end,
    }
    GetAddOnMetadata = nil                -- removed on modern clients
    GetItemInfoInstant = nil              -- C_Item's is used
    Enum = { CraftingReagentType = { Basic = 0, Modifying = 1, Finishing = 2 } }
    ITEM_QUALITY_COLORS = nil
    for q = 0, 5 do _G["ITEM_QUALITY" .. q .. "_DESC"] = "Q" .. q end

    local function ItemID(item)
        if type(item) == "number" then return item end
        if type(item) == "string" then return tonumber(item:match("item:(%d+)")) end
    end
    M.ItemID = ItemID

    C_Item = {
        GetItemInfoInstant = function(item)
            local id = ItemID(item)
            local d = id and M.items[id]
            if not d then return nil end
            return id, d.type or "Type", d.subType or "SubType", "", 134400, d.classID, d.subClassID
        end,
        -- nil until the item is loaded (d.name set), as in the game
        GetItemInfo = function(item)
            local id = ItemID(item)
            local d = id and M.items[id]
            if not (d and d.name) then return nil end
            return d.name, M.Link(id, d.name, { quality = d.quality }), d.quality or 2
        end,
        RequestLoadItemDataByID = function(id) M.requested[id] = true end,
    }

    -- Loot
    GetLootRollItemInfo = function(rollID)
        local r = M.rolls[rollID]
        if not r then return nil end
        return 134400, r.name, 1, r.quality, r.bop or false, r.canNeed, r.canGreed, r.canDE,
            nil, nil, nil, nil, r.canTransmog or false
    end
    GetLootRollItemLink = function(rollID) local r = M.rolls[rollID]; return r and r.link end
    RollOnLoot = function(rollID, rollType) M.rolled[#M.rolled + 1] = { rollID, rollType } end
    hooksecurefunc = function(tbl, name, fn)   -- runs fn after the original, as the game does
        if type(tbl) ~= "table" then tbl, name, fn = _G, tbl, name end
        local orig = tbl[name]
        tbl[name] = function(...) orig(...); fn(...) end
    end
    M.chatBoxOpen = false
    ChatFrameUtil = {
        InsertLink = function() return M.chatBoxOpen end,
        GetActiveWindow = function() return M.chatBoxOpen and {} or nil end,
    }
    ConfirmLootRoll = function(rollID, rollType) M.confirmed[#M.confirmed + 1] = { rollID, rollType } end
    StaticPopup_Hide = noop

    -- Forever Leveling BiS API (v7 shape; only what the addon calls)
    ForeverLevelingBiS_API = {
        version = 7,
        UPGRADE_GAIN = 0.05,
        GetGain = function(link, line, opts)
            M.gainCalls[#M.gainCalls + 1] = link
            local id = ItemID(link)
            -- FLB's own rule (API.lua ItemArgs): strings must contain item:<id>, else numbers.
            if type(link) ~= "string" and type(link) ~= "number" then return nil end
            local g
            if line and line ~= 1 then
                g = id and M.specLines[line] and M.lineGains[line] and M.lineGains[line][id]
            else
                g = id and ((opts and opts.later) and M.laterGains or M.gains)[id]
            end
            if not g then return nil end
            return g.gain, g.loading
        end,
        GetSpecLines = function() return M.specLines end,
        OnChanged = function(fn) M.flbOnChanged = fn end,
    }

    -- Settings UI
    Settings = {
        RegisterCanvasLayoutCategory = function(panel, name)
            return { ID = 42, name = name, panel = panel, GetID = function(self) return self.ID end }
        end,
        RegisterCanvasLayoutSubcategory = function(cat, panel, name) return { name = name, panel = panel } end,
        RegisterAddOnCategory = function(cat) M.registeredCategory = cat end,
        OpenToCategory = function(id) M.openedCategory = id end,
    }
    InterfaceOptions_AddCategory = nil
    UIDropDownMenu_SetWidth = noop
    UIDropDownMenu_SetText = function(dd, t) dd._text = t end
    UIDropDownMenu_Initialize = function(dd, fn) dd._init = fn end
    UIDropDownMenu_CreateInfo = function() return {} end
    UIDropDownMenu_AddButton = function(info) M.ddButtons[#M.ddButtons + 1] = info end
    CloseDropDownMenus = noop
    M.ddButtons = {}

    -- Skills / professions
    M.myProfessions = {}    -- list of skill line IDs
    C_SkillInfo = {
        GetNumSkillLines = function() return #M.myProfessions end,
        GetSkillLineInfo = function(i) return { skillID = M.myProfessions[i], isHeader = false, rank = 100 } end,
    }
    GetProfessions = function() return nil, nil end
    GetProfessionInfo = function() return nil end

    -- M.profession = { id, name, parent, linked, guild, recipes = { [recipeID] = { learned, isRecraft, slots = { { type, items = {...} } } } } }
    C_TradeSkillUI = {
        GetBaseProfessionInfo = function()
            local p = M.profession
            if not p then return { professionID = 0 } end
            return { professionID = p.id, professionName = p.name, parentProfessionID = p.parent }
        end,
        GetAllRecipeIDs = function()
            local ids = {}
            for id in pairs(M.profession and M.profession.recipes or {}) do ids[#ids + 1] = id end
            table.sort(ids)
            return ids
        end,
        GetRecipeInfo = function(id)
            local r = M.profession and M.profession.recipes[id]
            return r and { recipeID = id, name = "Recipe " .. id, learned = r.learned ~= false, isRecraft = r.isRecraft or false }
        end,
        GetRecipeSchematic = function(id, isRecraft)
            local r = M.profession and M.profession.recipes[id]
            if not r then return nil end
            local slots = {}
            for _, s in ipairs(r.slots) do
                local reagents = {}
                for _, itemID in ipairs(s.items) do reagents[#reagents + 1] = { itemID = itemID } end
                slots[#slots + 1] = { reagentType = s.type or 0, reagents = reagents, quantityRequired = 1 }
            end
            return { recipeID = id, reagentSlotSchematics = slots, outputItemID = 0 }
        end,
        IsTradeSkillLinked = function() return M.profession ~= nil and M.profession.linked == true end,
        IsTradeSkillGuild = function() return M.profession ~= nil and M.profession.guild == true end,
        GetTradeSkillDisplayName = function(id) return nil end,
        GetProfessionInfoBySkillLineID = function(id) return { professionID = id } end,
    }
end

------------------------------------------------------------------------
-- Loading the addon (files in .toc order, with `...` = name, ns)
------------------------------------------------------------------------

function M.LoadAddon(dir)
    local toc = assert(io.open(dir .. "/ForeverAutoRoll.toc", "r"))
    local files = {}
    for line in toc:lines() do
        line = line:gsub("\r", "")
        if line ~= "" and not line:match("^##") and not line:match("^#") then files[#files + 1] = line end
    end
    toc:close()
    M.ns = {}
    for _, file in ipairs(files) do
        local f = assert(io.open(dir .. "/" .. file:gsub("\\", "/"), "rb"))
        local src = f:read("*a")
        f:close()
        local chunk, err = loadstring(src, "@" .. file)
        if not chunk then error("syntax error: " .. err, 0) end
        chunk("ForeverAutoRoll", M.ns)
    end
    return files
end

-- Reset, load, and run the login events, as the game does.
function M.Boot(dir, before)
    M.Reset()
    if before then before() end
    M.LoadAddon(dir)
    M.Fire("ADDON_LOADED", "ForeverAutoRoll")
    M.Fire("PLAYER_LOGIN")
end
