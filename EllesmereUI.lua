--[[
  Forever Auto Roll: "Leave it" on EllesmereUI's loot roll list
  EllesmereUI (EllesmereUIQoL) can replace the game's roll popups with its own list. While
  that list shows a roll we're about to make, our button sits beside its row and the
  countdown window leaves that roll out.

  EllesmereUI has no API for this, so we look its list up by name and read which roll each
  row is for. We only read: nothing of EllesmereUI's is changed or copied. If an update
  changes those parts, no row is found and the countdown window shows the roll instead.
]]

local ADDON_NAME, ns = ...

local WIDTH, GAP = 96, 8
local buttons = {}
ns.ellesmereButtons = buttons

-- rollID -> EllesmereUI's row for it
local function FindRows()
    local found = {}
    local list = _G.EllesmereUILootRolls
    if not (type(list) == "table" and list.GetChildren and list:IsVisible()) then return found end
    for _, row in ipairs({ list:GetChildren() }) do
        local data, rowButtons = row.data, row.buttons
        if type(data) == "table" and data.rollID and type(rowButtons) == "table" and rowButtons.pass
            and row:IsVisible() then
            found[data.rollID] = row
        end
    end
    return found
end

local function NewButton()
    local b = CreateFrame("Button", nil, UIParent, "UIPanelButtonTemplate")
    b:SetSize(WIDTH, 24)
    b:SetFrameStrata("HIGH")
    b:SetScript("OnClick", function(self)
        ns.LeaveRoll(self.rollID)
        ns.UpdateCountdown()
    end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Leave it to me", 1, 1, 1)
        GameTooltip:AddLine("Forever Auto Roll is about to roll " .. (self.action or "") .. ". Click to stop it.", nil, nil, nil, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
end

-- Right of the row, beside Pass; left of it when that would be off the screen.
local function Place(b, row)
    local right, edge = row:GetRight(), UIParent:GetRight()
    local noRoom = right and edge
        and right * row:GetEffectiveScale() + (WIDTH + GAP) * UIParent:GetEffectiveScale() > edge * UIParent:GetEffectiveScale()
    b:ClearAllPoints()
    if noRoom then b:SetPoint("RIGHT", row, "LEFT", -GAP, 0)
    else b:SetPoint("LEFT", row, "RIGHT", GAP, 0) end
end

-- Puts a button on each of these rolls that EllesmereUI shows; returns the rest.
function ns.PlaceOnEllesmere(rolls)
    local ok, rows = pcall(FindRows)
    if not ok then rows = {} end
    local rest, n = {}, 0
    for _, r in ipairs(rolls) do
        local row = rows[r.rollID]
        if row then
            n = n + 1
            local b = buttons[n]
            if not b then b = NewButton(); buttons[n] = b end
            b.rollID, b.action = r.rollID, r.action
            b:SetText(string.format("Leave it %ds", r.left))
            Place(b, row)
            b:Show()
        else
            rest[#rest + 1] = r
        end
    end
    for i = n + 1, #buttons do buttons[i]:Hide() end
    return rest
end
