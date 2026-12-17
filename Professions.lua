--[[
  Forever Auto Roll: profession detection and reagent learning

  WoW: Forever uses the modern profession window (C_TradeSkillUI), not the old
  TradeSkill/Craft functions, so that is what this file reads. Method adapted from
  the UsedIn addon (GPL-3.0, see CREDITS.md).

  - MaterialsData.lua already holds every known reagent per profession.
  - Opening a profession window (or /far scan) reads its recipes and adds any reagent
    the static list lacks to root.learned[skillLineID][itemID]. Account-wide.
  - ns.GetMyProfessions() tells which professions this character has.
]]

local ADDON_NAME, ns = ...

local scanner = CreateFrame("Frame")

-- Skill lines we track (set from MaterialsData.lua, loaded first).
local function IsTracked(id)
    return id ~= nil and ns.ProfessionNames ~= nil and ns.ProfessionNames[id] ~= nil
end

-- Some windows report a specialisation skill line; its parent is the profession.
local function BaseProfession(id, parent)
    if IsTracked(id) then return id end
    if IsTracked(parent) then return parent end
    if id and C_TradeSkillUI and C_TradeSkillUI.GetProfessionInfoBySkillLineID then
        local ok, info = pcall(C_TradeSkillUI.GetProfessionInfoBySkillLineID, id)
        if ok and type(info) == "table" and IsTracked(info.parentProfessionID) then
            return info.parentProfessionID
        end
    end
end

-- Display name: the game's own (localised) when available, else English.
function ns.ProfName(id)
    if C_TradeSkillUI and C_TradeSkillUI.GetTradeSkillDisplayName then
        local ok, name = pcall(C_TradeSkillUI.GetTradeSkillDisplayName, id)
        if ok and type(name) == "string" and name ~= "" then return name end
    end
    return (ns.ProfessionNames and ns.ProfessionNames[id]) or ("#" .. tostring(id))
end

------------------------------------------------------------------------
-- Which professions does this character have?
------------------------------------------------------------------------

function ns.GetMyProfessions()
    local found, any = {}, false
    if C_SkillInfo and C_SkillInfo.GetNumSkillLines and C_SkillInfo.GetSkillLineInfo then
        local ok = pcall(function()
            for i = 1, C_SkillInfo.GetNumSkillLines() do
                local info = C_SkillInfo.GetSkillLineInfo(i)
                if info and not info.isHeader and info.skillID then
                    local id = BaseProfession(info.skillID)
                    if id then found[id] = true end
                end
            end
        end)
        any = any or ok
    end
    if GetProfessions and GetProfessionInfo then
        pcall(function()
            for _, idx in pairs({ GetProfessions() }) do
                local _, _, _, _, _, _, skillLine = GetProfessionInfo(idx)
                local id = skillLine and BaseProfession(skillLine)
                if id then found[id] = true end
            end
        end)
    end
    -- If the game gave no skill list at all, fall back on windows this character opened.
    if next(found) == nil and ns.GetSeen then
        for id in pairs(ns.GetSeen()) do found[id] = true end
    end
    return found
end

------------------------------------------------------------------------
-- Reading the open window
------------------------------------------------------------------------

local function Record(prof, itemID, counter)
    if not itemID or itemID == 0 then return end
    if ns.IsStaticReagent(prof, itemID) then return end
    local learned = ns.GetLearned()
    local set = learned[prof]
    if not set then set = {}; learned[prof] = set end
    if not set[itemID] then set[itemID] = true; counter.new = counter.new + 1 end
end

-- Returns profession id, recipes read, new reagents.  On failure: nil, reason.
local function ScanOpenProfession()
    local T = C_TradeSkillUI
    if not (T and T.GetAllRecipeIDs and T.GetRecipeSchematic) then
        return nil, "this client has no C_TradeSkillUI recipe functions"
    end
    if T.IsTradeSkillLinked and T.IsTradeSkillLinked() then
        return nil, "that window is someone else's linked profession"
    end
    if T.IsTradeSkillGuild and T.IsTradeSkillGuild() then
        return nil, "that window is a guild member's profession"
    end

    local base = T.GetBaseProfessionInfo and T.GetBaseProfessionInfo()
    if type(base) ~= "table" or not base.professionID or base.professionID == 0 then
        return nil, "no profession window is open (the game reports no profession)"
    end
    local prof = BaseProfession(base.professionID, base.parentProfessionID)
    if not prof then
        return nil, string.format("%s (id %s) is not a profession I track", tostring(base.professionName), tostring(base.professionID))
    end
    if ns.MarkSeen then ns.MarkSeen(prof) end

    local ids = T.GetAllRecipeIDs() or {}
    local basicType = Enum and Enum.CraftingReagentType and Enum.CraftingReagentType.Basic
    local counter, recipes = { new = 0 }, 0
    for _, recipeID in ipairs(ids) do
        local info = T.GetRecipeInfo and T.GetRecipeInfo(recipeID)
        local schem = T.GetRecipeSchematic(recipeID, false)
        if schem and not (info and info.isRecraft) then
            recipes = recipes + 1
            for _, slot in ipairs(schem.reagentSlotSchematics or {}) do
                if not basicType or slot.reagentType == basicType then
                    for _, reagent in ipairs(slot.reagents or {}) do
                        Record(prof, reagent.itemID, counter)
                    end
                end
            end
        end
    end
    return prof, recipes, counter.new
end

-- /far scan: always says what happened.
function ns.ScanOpenWindows()
    local ok, prof, a, b = pcall(ScanOpenProfession)
    if not ok then
        ns.Print("scan failed: " .. tostring(prof))
        return
    end
    if not prof then
        ns.Print("nothing scanned: " .. tostring(a) .. ". Open a profession window (Alchemy, Tailoring...) and try again.")
        -- Linked Inn mutes profession events while it reads other players' links in the background,
        -- and closes a profession you open meanwhile ("Please open your profession again").
        local isLoaded = C_AddOns and C_AddOns.IsAddOnLoaded
        if isLoaded and isLoaded("LinkedInn") then
            ns.Print("Linked Inn can close your profession window while it reads others' professions. "
                .. "If it asked you to open your profession again, do that, then /far scan.")
        end
        return
    end
    ns.Print(string.format("scanned %s: %d recipes, %d new reagent%s (the built-in list has %d).",
        ns.ProfName(prof), a, b, b == 1 and "" or "s", ns.StaticCount(prof)))
    if ns.RefreshOptions then ns.RefreshOptions() end
end

-- Window events fire a lot: wait half a second, then scan once.
local scanQueued = false
local function QueueScan()
    if scanQueued then return end
    scanQueued = true
    C_Timer.After(0.5, function()
        scanQueued = false
        local ok, prof, a, b = pcall(ScanOpenProfession)
        if ok and prof then
            if b and b > 0 and ns.Say then
                ns.Say(string.format("learned %d new %s reagent%s from your window.", b, ns.ProfName(prof), b == 1 and "" or "s"))
            end
            if ns.RefreshOptions then ns.RefreshOptions() end
        end
    end)
end

scanner:SetScript("OnEvent", function() QueueScan() end)
for _, ev in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE" }) do
    pcall(scanner.RegisterEvent, scanner, ev)
end
