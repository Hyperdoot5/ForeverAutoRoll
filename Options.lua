--[[
  Forever Auto Roll: settings panels
    AddOns > Forever Auto Roll                       (general + per-character switch)
    AddOns > Forever Auto Roll > Bags & Materials
    AddOns > Forever Auto Roll > Always / Never List
  Every control reads/writes the ACTIVE settings table (account-wide or this
  character's) through ns.GetDB(), so changes apply immediately.
]]

local ADDON_NAME, ns = ...

local mainPanel, matPanel, listPanel
local controls = {}

------------------------------------------------------------------------
-- Widget helpers
------------------------------------------------------------------------

local function Label(parent, text, x, y, font)
    local fs = parent:CreateFontString(nil, "ARTWORK", font or "GameFontNormal")
    fs:SetPoint("TOPLEFT", x, y)
    fs:SetJustifyH("LEFT")
    fs:SetText(text)
    return fs
end

local function MakeCheckbox(parent, id, text, tip, x, y, get, set)
    local cb = CreateFrame("CheckButton", "ForeverAutoRollCB_" .. id, parent, "UICheckButtonTemplate")
    cb:SetPoint("TOPLEFT", x, y)
    cb.label = cb:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    cb.label:SetPoint("LEFT", cb, "RIGHT", 4, 1)
    cb.label:SetText(text)
    cb:SetScript("OnClick", function(self)
        set(self:GetChecked() and true or false)
        ns.RefreshOptions()
    end)
    cb:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(text, 1, 1, 1)
        GameTooltip:AddLine(tip, nil, nil, nil, true)
        GameTooltip:Show()
    end)
    cb:SetScript("OnLeave", function() GameTooltip:Hide() end)
    function cb:Refresh() self:SetChecked(get() and true or false) end
    controls[#controls + 1] = cb
    return cb
end

local function MakeDropdown(parent, id, text, y, options, get, set)
    Label(parent, text, 16, y - 8)
    local dd = CreateFrame("Frame", "ForeverAutoRollDD_" .. id, parent, "UIDropDownMenuTemplate")
    dd:SetPoint("TOPLEFT", 190, y + 2)
    UIDropDownMenu_SetWidth(dd, 150)

    UIDropDownMenu_Initialize(dd, function()
        for _, o in ipairs(options) do
            local info = UIDropDownMenu_CreateInfo()
            info.text = o.text
            info.value = o.value
            info.checked = (get() == o.value)
            info.func = function()
                set(o.value)
                CloseDropDownMenus()
                ns.RefreshOptions()
            end
            UIDropDownMenu_AddButton(info)
        end
    end)

    function dd:Refresh()
        local cur = get()
        for _, o in ipairs(options) do
            if o.value == cur then UIDropDownMenu_SetText(self, o.text) return end
        end
        UIDropDownMenu_SetText(self, tostring(cur))
    end
    controls[#controls + 1] = dd
    return dd
end

-- For anything that isn't a plain upgrade or non-upgrade
local ACTIONS = {
    { value = "need", text = "Need" },
    { value = "greed", text = "Greed" },
    { value = "pass", text = "Pass" },
    { value = "ignore", text = "Leave it to me" },
}

local function NewPanel(name, parentName)
    local panel = CreateFrame("Frame", nil, UIParent)
    panel.name = name
    panel:Hide()   -- the settings window shows it when its page is opened
    if parentName then panel.parent = parentName end   -- used by the old Interface Options
    -- Standard hooks for both the new Settings UI and the old Interface Options
    panel.OnRefresh = function() ns.RefreshOptions() end
    panel.refresh = panel.OnRefresh
    panel.OnCommit = function() end
    panel.okay = panel.OnCommit
    panel:SetScript("OnShow", function() ns.RefreshOptions() end)
    return panel
end

local function QualityOptions()
    local t = {}
    for q = 0, 5 do
        local color = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q] and ITEM_QUALITY_COLORS[q].hex or ""
        local name = _G["ITEM_QUALITY" .. q .. "_DESC"] or tostring(q)
        t[#t + 1] = { value = q, text = color .. name .. "|r" }
    end
    return t
end

------------------------------------------------------------------------
-- Main panel
------------------------------------------------------------------------

local function BuildMain()
    local panel = NewPanel("Forever Auto Roll")
    mainPanel = panel
    local function db() return ns.GetDB() end

    Label(panel, "Forever Auto Roll", 16, -16, "GameFontNormalLarge")
    Label(panel, "Rolls on group loot for you, using Forever Leveling BiS to spot upgrades.", 16, -38, "GameFontHighlightSmall")
    panel.apiStatus = Label(panel, "", 16, -54, "GameFontHighlightSmall")

    local prof = MakeCheckbox(panel, "profile", "Use separate settings for this character", 
        "When on, this character keeps its own copy of every setting (including Bags & Materials). " ..
        "Other characters keep using the account-wide settings. Turning it on starts from a copy of the account-wide settings.",
        12, -72,
        function() return ns.IsCharProfile() end,
        function(v) ns.SetCharProfile(v) end)
    local baseRefresh = prof.Refresh
    function prof:Refresh()
        baseRefresh(self)
        local key = ns.GetCharKey()
        self.label:SetText("Use separate settings for this character" .. (key and (" |cff999999(" .. key .. ")|r") or ""))
    end

    MakeCheckbox(panel, "enabled", "Enable auto-rolling",
        "Master switch. When off, every roll is left to you.", 12, -98,
        function() return db().enabled end, function(v) db().enabled = v end)

    Label(panel, "What to roll", 16, -130, "GameFontNormalLarge")

    MakeDropdown(panel, "upgrade", "Upgrades:", -150, {
        { value = "need", text = "Need" },
        { value = "greed", text = "Greed" },
    }, function() return db().upgradeAction end, function(v) db().upgradeAction = v end)

    MakeDropdown(panel, "other", "Gear that's no upgrade:", -180, {
        { value = "greed", text = "Greed" },
        { value = "disenchant", text = "Disenchant (if allowed)" },
        { value = "pass", text = "Pass" },
        { value = "ignore", text = "Leave it to me" },
    }, function() return db().otherAction end, function(v) db().otherAction = v end)

    MakeDropdown(panel, "offspec", "Off-spec upgrades:", -210, ACTIONS,
        function() return db().offSpecAction end, function(v) db().offSpecAction = v end)

    MakeDropdown(panel, "later", "Upgrades at a higher level:", -240, ACTIONS,
        function() return db().laterAction end, function(v) db().laterAction = v end)

    MakeDropdown(panel, "unknown", "If item data won't load:", -270, {
        { value = "greed", text = "Greed" },
        { value = "pass", text = "Pass" },
        { value = "ignore", text = "Leave it to me" },
    }, function() return db().unknownAction end, function(v) db().unknownAction = v end)

    MakeDropdown(panel, "delay", "Wait before rolling:", -300, {
        { value = 0, text = "Don't wait" },
        { value = 3, text = "3 seconds" },
        { value = 5, text = "5 seconds" },
        { value = 10, text = "10 seconds" },
        { value = 15, text = "15 seconds" },
        { value = 20, text = "20 seconds" },
        { value = 30, text = "30 seconds" },
    }, function() return db().rollDelay end, function(v) db().rollDelay = v end)

    Label(panel, "Which items", 16, -338, "GameFontNormalLarge")
    local qopts = QualityOptions()

    MakeDropdown(panel, "minq", "Lowest quality:", -358, qopts,
        function() return db().minQuality end,
        function(v)
            db().minQuality = v
            if db().maxQuality < v then db().maxQuality = v end
        end)

    MakeDropdown(panel, "maxq", "Highest quality:", -388, qopts,
        function() return db().maxQuality end,
        function(v)
            db().maxQuality = v
            if db().minQuality > v then db().minQuality = v end
        end)

    Label(panel, "Items outside this range are left to you (this includes bags and materials).", 16, -420, "GameFontHighlightSmall")

    -- Minimum gain
    Label(panel, "Minimum gain for an upgrade:", 16, -446)
    local eb = CreateFrame("EditBox", "ForeverAutoRollGain", panel, "InputBoxTemplate")
    eb:SetSize(60, 20)
    eb:SetPoint("TOPLEFT", 210, -442)
    eb:SetAutoFocus(false)
    eb:SetMaxLetters(8)
    local function commit(self)
        local n = tonumber(self:GetText())
        if n then db().minGain = n end
        self:SetText(tostring(db().minGain))
    end
    eb:SetScript("OnEnterPressed", function(self) commit(self) self:ClearFocus() end)
    eb:SetScript("OnEscapePressed", function(self) self:SetText(tostring(db().minGain)) self:ClearFocus() end)
    eb:SetScript("OnEditFocusLost", commit)
    function eb:Refresh() self:SetText(tostring(db().minGain)) end
    controls[#controls + 1] = eb
    Label(panel, "Raises the bar above Forever Leveling BiS's own upgrade line (its green arrow). 0 = use its line.",
        16, -466, "GameFontHighlightSmall")

    MakeCheckbox(panel, "confirm", "Auto-confirm bind prompts for my rolls",
        "Clicks Blizzard's \"this item will bind\" popup, but only for rolls this addon made. Your manual rolls still ask.",
        12, -488, function() return db().confirmBind end, function(v) db().confirmBind = v end)
    MakeCheckbox(panel, "verbose", "Show roll decisions in chat",
        "Prints what was rolled, on which item, and why.",
        12, -514, function() return db().verbose end, function(v) db().verbose = v end)
    MakeCheckbox(panel, "dry", "Dry run (don't actually roll)",
        "Prints what would be rolled without rolling. Good for testing your settings.",
        340, -98, function() return db().dryRun end, function(v) db().dryRun = v end)

    -- Second column, beside the tick boxes
    MakeCheckbox(panel, "countdown", "Show countdown window",
        "Lists rolls that are about to be made, each with Leave it and Roll now buttons. " ..
        "If EllesmereUI shows the rolls, a Leave it button sits beside its Pass button instead.",
        340, -488, function() return db().showCountdown end, function(v) db().showCountdown = v end)
    local move = CreateFrame("Button", "ForeverAutoRollMoveWindow", panel, "UIPanelButtonTemplate")
    move:SetSize(190, 22)
    move:SetPoint("TOPLEFT", 344, -518)
    move:SetText("Show sample to move it")
    move:SetScript("OnClick", function() ns.ToggleSampleCountdown() end)

    local reset = CreateFrame("Button", "ForeverAutoRollReset", panel, "UIPanelButtonTemplate")
    reset:SetSize(150, 24)
    reset:SetPoint("TOPLEFT", 16, -552)
    reset:SetText("Reset to defaults")   -- keeps the always/never list
    reset:SetScript("OnClick", function() ns.ResetActive() ns.RefreshOptions() end)

    local copy = CreateFrame("Button", "ForeverAutoRollCopy", panel, "UIPanelButtonTemplate")
    copy:SetSize(220, 24)
    copy:SetPoint("LEFT", reset, "RIGHT", 8, 0)
    copy:SetText("Copy account settings here")
    copy:SetScript("OnClick", function() ns.CopyAccountToChar() end)
    function copy:Refresh()
        if ns.IsCharProfile() then self:Enable() else self:Disable() end
    end
    controls[#controls + 1] = copy

    panel.OnDefault = function() ns.ResetActive() ns.RefreshOptions() end
    panel.default = panel.OnDefault
end

------------------------------------------------------------------------
-- Bags and materials panel
------------------------------------------------------------------------

local function BuildMaterials()
    local panel = NewPanel("Bags & Materials", "Forever Auto Roll")
    matPanel = panel
    local function db() return ns.GetDB() end

    Label(panel, "Bags & Materials", 16, -16, "GameFontNormalLarge")
    Label(panel, "Forever Leveling BiS only scores gear, so choose here what to do with everything else.",
        16, -38, "GameFontHighlightSmall")
    panel.profileStatus = Label(panel, "", 16, -54, "GameFontHighlightSmall")

    Label(panel, "Not gear", 16, -84, "GameFontNormalLarge")
    MakeDropdown(panel, "bags", "Bags:", -104, ACTIONS,
        function() return db().bagAction end, function(v) db().bagAction = v end)
    MakeDropdown(panel, "nongear", "Other non-gear:", -134, ACTIONS,
        function() return db().nonGearAction end, function(v) db().nonGearAction = v end)
    Label(panel, "Other non-gear: recipes, mounts, quest items and so on. Crafting materials are set below.",
        16, -168, "GameFontHighlightSmall")

    Label(panel, "Crafting materials", 16, -198, "GameFontNormalLarge")
    local matActions = { { value = "other", text = "Same as non-upgrades" } }
    for _, o in ipairs(ACTIONS) do matActions[#matActions + 1] = o end
    MakeDropdown(panel, "mataction", "Roll on materials:", -218, matActions,
        function() return db().matAction end, function(v) db().matAction = v end)
    MakeDropdown(panel, "matwhich", "Which materials:", -248, {
        { value = "mine", text = "My professions" },
        { value = "pick", text = "Let me choose" },
        { value = "all", text = "All materials" },
    }, function() return db().matWhich end, function(v) ns.SetMatWhich(v) end)
    Label(panel, "Materials outside this choice are rolled on like gear that's no upgrade.",
        16, -282, "GameFontHighlightSmall")

    -- One line that says what the choice means; the tick boxes below it show for "Let me choose".
    local mine = panel:CreateFontString("ForeverAutoRollMine", "ARTWORK", "GameFontHighlight")
    mine:SetPoint("TOPLEFT", 16, -306)
    mine:SetJustifyH("LEFT")
    function mine:Refresh()
        local which = db().matWhich
        if which == "pick" then
            self:SetText("Reagents of these professions:")
        elseif which == "all" then
            self:SetText("Every trade good, gem and profession reagent.")
        else
            local names = {}
            for id in pairs(ns.GetMyProfessions()) do names[#names + 1] = ns.ProfName(id) end
            table.sort(names)
            self:SetText("This character: " .. (#names > 0 and table.concat(names, ", ") or "no crafting professions found"))
        end
    end
    controls[#controls + 1] = mine

    for i, id in ipairs(ns.ProfessionOrder or {}) do
        local col, row = (i - 1) % 3, math.floor((i - 1) / 3)
        local cb = MakeCheckbox(panel, "prof" .. id, ns.ProfessionNames[id],
            "Treat the reagents of " .. ns.ProfessionNames[id] .. " as materials.",
            12 + col * 180, -326 - row * 24,
            function() return db().matProfs[id] end,
            function(v) db().matProfs[id] = v or nil end)
        local base = cb.Refresh
        function cb:Refresh()
            base(self)
            self.label:SetText(ns.ProfName(id) .. " |cff999999(" .. ns.ReagentCount(id) .. ")|r")
            if db().matWhich == "pick" then self:Show() else self:Hide() end
        end
    end

    Label(panel, "Open a profession window once and its recipes are read, adding any reagent the built-in list lacks.",
        16, -432, "GameFontHighlightSmall")
    Label(panel, "Not sure how an item is handled? Type /far item and shift-click it into the chat box.",
        16, -448, "GameFontHighlightSmall")
end

------------------------------------------------------------------------
-- Always / never list
------------------------------------------------------------------------

local ROW_HEIGHT = 30

-- Adds an item, keeping its setting if it's already listed.
local function AddToList(id)
    if ns.GetDB().itemRules[id] then return end
    ns.SetItemRule(id, "ignore")
end

local function ListRow(panel, i)
    local row = CreateFrame("Frame", nil, panel.content)
    row:SetSize(600, ROW_HEIGHT)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_HEIGHT)
    row:EnableMouse(true)
    row:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if GameTooltip.SetItemByID then GameTooltip:SetItemByID(self.id) end
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)

    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(24, 24)
    row.icon:SetPoint("LEFT", 2, 0)
    row.name = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
    row.name:SetWidth(270)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)

    row.action = CreateFrame("Frame", "ForeverAutoRollRowDD" .. i, row, "UIDropDownMenuTemplate")
    row.action:SetPoint("LEFT", 300, -2)
    UIDropDownMenu_SetWidth(row.action, 110)
    UIDropDownMenu_Initialize(row.action, function()
        for _, o in ipairs(ACTIONS) do
            local info = UIDropDownMenu_CreateInfo()
            info.text, info.value = o.text, o.value
            info.checked = (ns.GetDB().itemRules[row.id] == o.value)
            info.func = function()
                CloseDropDownMenus()
                ns.SetItemRule(row.id, o.value)
            end
            UIDropDownMenu_AddButton(info)
        end
    end)

    row.remove = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    row.remove:SetSize(80, 22)
    row.remove:SetPoint("LEFT", 460, 0)
    row.remove:SetText("Remove")
    row.remove:SetScript("OnClick", function() ns.SetItemRule(row.id, nil) end)
    return row
end

function ns.RefreshItemList()
    local panel = listPanel
    if not (panel and panel:IsVisible()) then return end
    local items = {}
    for id, action in pairs(ns.GetDB().itemRules) do
        local text, icon, name = ns.ItemDisplay(id)
        items[#items + 1] = { id = id, action = action, text = text, icon = icon, sort = (name or "~" .. id):lower() }
    end
    table.sort(items, function(a, b)
        if a.sort ~= b.sort then return a.sort < b.sort end
        return a.id < b.id
    end)
    for i, item in ipairs(items) do
        local row = panel.rows[i]
        if not row then row = ListRow(panel, i); panel.rows[i] = row end
        row.id = item.id
        row.icon:SetTexture(item.icon)
        row.name:SetText(item.text)
        for _, o in ipairs(ACTIONS) do
            if o.value == item.action then UIDropDownMenu_SetText(row.action, o.text) end
        end
        row:Show()
    end
    for i = #items + 1, #panel.rows do panel.rows[i]:Hide() end
    panel.content:SetHeight(math.max(1, #items * ROW_HEIGHT))
    panel.empty:SetText(#items == 0 and "No items yet." or "")
end

local function BuildItemList()
    local panel = NewPanel("Always / Never List", "Forever Auto Roll")
    listPanel = panel
    _G.ForeverAutoRollItemList = panel
    panel.rows = {}

    Label(panel, "Always / Never List", 16, -16, "GameFontNormalLarge")
    Label(panel, "Items here always get their own roll, whatever the other settings say (quality range included).",
        16, -38, "GameFontHighlightSmall")
    panel.profileStatus = Label(panel, "", 16, -54, "GameFontHighlightSmall")
    Label(panel, "To add an item, shift-click it in chat or your bags while this page is open, or type its ID:",
        16, -80, "GameFontHighlightSmall")

    local eb = CreateFrame("EditBox", "ForeverAutoRollItemBox", panel, "InputBoxTemplate")
    eb:SetSize(120, 20)
    eb:SetPoint("TOPLEFT", 24, -98)
    eb:SetAutoFocus(false)
    local function add()
        local text = eb:GetText() or ""
        local id = ns.ItemID(text) or tonumber(text:match("^%s*(%d+)%s*$"))
        if id then AddToList(id) elseif text ~= "" then ns.Print("type an item ID (a number), or shift-click an item.") end
        eb:SetText("")
    end
    eb:SetScript("OnEnterPressed", function(self) add() self:ClearFocus() end)
    eb:SetScript("OnEscapePressed", function(self) self:SetText("") self:ClearFocus() end)
    local button = CreateFrame("Button", "ForeverAutoRollItemAdd", panel, "UIPanelButtonTemplate")
    button:SetSize(80, 22)
    button:SetPoint("LEFT", eb, "RIGHT", 8, 0)
    button:SetText("Add")
    button:SetScript("OnClick", add)

    local scroll = CreateFrame("ScrollFrame", "ForeverAutoRollItemScroll", panel, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 16, -132)
    scroll:SetPoint("BOTTOMRIGHT", -32, 12)
    panel.content = CreateFrame("Frame", nil, scroll)
    panel.content:SetSize(600, 1)
    scroll:SetScrollChild(panel.content)
    panel.empty = Label(panel, "", 24, -140, "GameFontDisable")

    -- Shift-clicked links go to an open chat box first; otherwise they land here.
    local function onLink(link)
        if not panel:IsVisible() then return end
        if ChatFrameUtil and ChatFrameUtil.GetActiveWindow and ChatFrameUtil.GetActiveWindow() then return end
        local id = ns.ItemID(link)
        if id then AddToList(id) end
    end
    if hooksecurefunc then
        if ChatFrameUtil and ChatFrameUtil.InsertLink then
            hooksecurefunc(ChatFrameUtil, "InsertLink", onLink)
        elseif ChatEdit_InsertLink then
            hooksecurefunc("ChatEdit_InsertLink", onLink)
        end
    end
end

------------------------------------------------------------------------
-- Refresh / registration
------------------------------------------------------------------------

function ns.RefreshOptions()
    if not mainPanel then return end
    for _, c in ipairs(controls) do c:Refresh() end
    if ns.GetFLB and ns.GetFLB() then
        mainPanel.apiStatus:SetText("|cff00ff00Forever Leveling BiS detected.|r")
    else
        mainPanel.apiStatus:SetText("|cffff8800Forever Leveling BiS (API v2+) not detected. Gear auto-rolling is paused.|r")
    end
    matPanel.profileStatus:SetText("Editing: " .. ns.GetProfileLabel() .. " settings")
    listPanel.profileStatus:SetText("Editing: " .. ns.GetProfileLabel() .. " settings")
    ns.RefreshItemList()
end

function ns.InitOptions()
    if mainPanel then return end
    BuildMain()
    BuildMaterials()
    BuildItemList()

    if Settings and Settings.RegisterCanvasLayoutCategory then
        local category = Settings.RegisterCanvasLayoutCategory(mainPanel, mainPanel.name)
        Settings.RegisterAddOnCategory(category)
        if Settings.RegisterCanvasLayoutSubcategory then
            Settings.RegisterCanvasLayoutSubcategory(category, matPanel, matPanel.name)
            Settings.RegisterCanvasLayoutSubcategory(category, listPanel, listPanel.name)
        end
        ns.category = category
    elseif InterfaceOptions_AddCategory then
        InterfaceOptions_AddCategory(mainPanel)
        InterfaceOptions_AddCategory(matPanel)   -- nested via matPanel.parent
        InterfaceOptions_AddCategory(listPanel)
    end
    ns.RefreshOptions()
end

function ns.OpenOptions()
    if not mainPanel then return end
    if ns.category and Settings and Settings.OpenToCategory then
        local id = (ns.category.GetID and ns.category:GetID()) or ns.category.ID
        Settings.OpenToCategory(id)
    elseif InterfaceOptionsFrame_OpenToCategory then
        -- called twice: the first call often just opens the frame on the wrong page
        InterfaceOptionsFrame_OpenToCategory(mainPanel)
        InterfaceOptionsFrame_OpenToCategory(mainPanel)
    end
end
