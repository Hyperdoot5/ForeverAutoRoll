--[[
  Forever Auto Roll: countdown window
  Lists the rolls waiting for their delay, each with "Leave it" and "Roll now".
  A roll keeps its row until the window closes, so a row never changes under the mouse.
  Rolls shown by EllesmereUI's own list get a button there instead (EllesmereUI.lua).
]]

local ADDON_NAME, ns = ...

local WIDTH, ROW_HEIGHT = 440, 30
local window
local slots = {}        -- rollID -> row number
local sample = false    -- showing a made-up roll, so the window can be moved

local SAMPLE = { rollID = "sample", text = "Sample item (drag to move)", icon = 134400, action = "Greed", left = 10 }

local function NewButton(row, text, width)
    local b = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    b:SetSize(width, 22)
    b:SetText(text)
    return b
end

local function Act(row, action)
    if row.rollID == SAMPLE.rollID then sample = false else action(row.rollID) end
    ns.UpdateCountdown()
end

local function NewRow(i)
    local row = CreateFrame("Frame", nil, window)
    row:SetSize(WIDTH, ROW_HEIGHT - 2)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_HEIGHT)
    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    row.bg:SetColorTexture(0, 0, 0, 0.7)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(24, 24)
    row.icon:SetPoint("LEFT", 2, 0)

    row.now = NewButton(row, "Roll now", 76)
    row.now:SetPoint("RIGHT", -2, 0)
    row.now:SetScript("OnClick", function() Act(row, ns.RollNow) end)
    row.leave = NewButton(row, "Leave it", 76)
    row.leave:SetPoint("RIGHT", row.now, "LEFT", -2, 0)
    row.leave:SetScript("OnClick", function() Act(row, ns.LeaveRoll) end)

    row.plan = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    row.plan:SetPoint("RIGHT", row.leave, "LEFT", -6, 0)
    row.plan:SetWidth(90)
    row.plan:SetJustifyH("RIGHT")
    row.name = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
    row.name:SetPoint("RIGHT", row.plan, "LEFT", -4, 0)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    return row
end

local function Build()
    window = CreateFrame("Frame", "ForeverAutoRollCountdown", UIParent)
    window.rows = {}
    window:Hide()
    window:SetFrameStrata("HIGH")
    window:SetClampedToScreen(true)
    window:SetSize(WIDTH, ROW_HEIGHT)
    local pos = ns.WindowPos()
    -- Always held by its top edge: it grows downwards, so rows stay where they are.
    if pos then window:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", pos.left, pos.top)
    else window:SetPoint("TOP", UIParent, "CENTER", 0, 165) end
    window:SetMovable(true)
    window:EnableMouse(true)
    window:RegisterForDrag("LeftButton")
    window:SetScript("OnDragStart", function(self) self:StartMoving() end)
    window:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local left, top = self:GetLeft(), self:GetTop()
        if not (left and top) then return end
        self:ClearAllPoints()
        self:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
        ns.WindowPos({ left = left, top = top })
    end)
end

function ns.InitCountdown()
    if not window then Build() end
end

function ns.ToggleSampleCountdown()
    sample = not sample
    ns.UpdateCountdown()
end

-- Called four times a second and after every change.
function ns.UpdateCountdown()
    if not window then return end
    local db = ns.GetDB()
    local rolls = (db and db.showCountdown) and ns.GetCountdowns() or {}
    rolls = ns.PlaceOnEllesmere(rolls)   -- those get their button on EllesmereUI's own list
    if sample then rolls[#rolls + 1] = SAMPLE end

    if #rolls == 0 then
        if window:IsShown() then
            for _, row in ipairs(window.rows) do row:Hide() end
            window:Hide()
            slots = {}
        end
        return
    end

    local live, used, last = {}, {}, 0
    for _, r in ipairs(rolls) do live[r.rollID] = r end
    for rollID, i in pairs(slots) do
        if live[rollID] then used[i] = true else slots[rollID] = nil end
    end
    for _, r in ipairs(rolls) do
        local i = slots[r.rollID]
        if not i then
            i = 1
            while used[i] do i = i + 1 end
            slots[r.rollID], used[i] = i, true
        end
        local row = window.rows[i]
        if not row then row = NewRow(i); window.rows[i] = row end
        row.rollID = r.rollID
        row.icon:SetTexture(r.icon)
        row.name:SetText(r.text)
        row.plan:SetText(string.format("%s in %ds", r.action, r.left))
        row:Show()
        last = math.max(last, i)
    end
    for i, row in ipairs(window.rows) do
        if not used[i] then row:Hide() end
    end
    window:SetHeight(last * ROW_HEIGHT)
    window:Show()
end
