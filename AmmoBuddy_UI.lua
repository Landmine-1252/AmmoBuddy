local _, A = ...
local panel

function A.money(copper)
    local parts = {}
    if copper >= 10000 then parts[#parts + 1] = math.floor(copper / 10000) .. "g" end
    if copper >= 100 and copper % 10000 >= 100 then parts[#parts + 1] = math.floor(copper / 100) % 100 .. "s" end
    if copper % 100 > 0 or #parts == 0 then parts[#parts + 1] = copper % 100 .. "c" end
    return table.concat(parts, " ")
end

local function button(parent, width)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 24)
    b:RegisterForClicks("LeftButtonUp")
    return b
end

local function build()
    local f = CreateFrame("Frame", "AmmoBuddyDialog", UIParent, "BackdropTemplate")
    f:Hide()
    f:SetWidth(330)
    f:SetPoint("TOP", UIParent, "TOP", 0, -75)
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border", edgeSize = 18,
        insets = {left = 4, right = 4, top = 4, bottom = 4} })

    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetPoint("TOPLEFT", 16, -15)
    f.icon:SetSize(24, 24)
    local hover = CreateFrame("Frame", nil, f)
    hover:SetAllPoints(f.icon)
    hover:EnableMouse(true)
    hover:SetScript("OnEnter", function(self)
        if f.itemLink then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetHyperlink(f.itemLink)
            GameTooltip:Show()
        end
    end)
    hover:SetScript("OnLeave", function() GameTooltip:Hide() end)
    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    f.title:SetPoint("LEFT", f.icon, "RIGHT", 8, 0)
    f.title:SetText("AmmoBuddy")
    f.body = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.body:SetPoint("TOPLEFT", 16, -49)
    f.body:SetWidth(298)
    f.body:SetJustifyH("LEFT")
    f.confirm = button(f, 185)
    f.confirm:SetPoint("BOTTOMLEFT", 15, 13)
    f.confirm:SetScript("OnClick", function() A.confirm() end)
    f.cancel = button(f, 103)
    f.cancel:SetPoint("BOTTOMRIGHT", -15, 13)
    f.cancel:SetText("Not Now")
    f.cancel:SetScript("OnClick", function() A.dismiss() end)
    f.choose = button(f, 185)
    f.choose:SetPoint("BOTTOMLEFT", f.confirm, "TOPLEFT", 0, 5)
    f.choose:SetScript("OnClick", function() A.nextChoice() end)
    f:SetScript("OnHide", function() A.dismiss() end)
    tinsert(UISpecialFrames, "AmmoBuddyDialog")
    return f
end

local function label(item)
    return item.link or item.name
end

function A.show(v)
    panel = panel or build()
    local p, s = v.choices[v.index], v.snapshot
    local order = v.order
    local text = {}
    local item = p.item
    local current = p.current
    local held = current and (s.carried[current.id] or 0)
    local choose = #v.choices > 1 and not order
    local action
    if p.mode == "Withdraw" then
        text[1] = "Refill your " .. s.holderName .. " from the bank."
        text[2] = "In your " .. s.holderName .. ": " .. (s.inside[p.id] or 0) .. " " .. label(item)
        if (s.carried[p.id] or 0) > (s.inside[p.id] or 0) then
            text[2] = text[2] .. (" (%d carried)"):format(s.carried[p.id])
        end
        if current and current.id ~= p.id then
            text[2] = text[2] .. "\nSelected: " .. held .. " " .. label(current)
        end
        text[3] = ("Bank: %d    Free space: %d"):format(p.stock - (order and order.done or 0), A.capacity(s, item))
        local op = A.bankStep(order or {plan = p, left = p.qty}, s)
        local left = order and order.left or p.qty
        text[4] = ("Withdraw %d %s."):format(left, label(item))
        if op.amount ~= left then text[5] = ("This click moves %d into your %s."):format(op.amount, s.holderName) end
        if choose then
            text[#text + 1] = ("Item %d   Level %d"):format(item.id, item.required)
                .. (item.damage and ("   %g DPS"):format(item.damage) or "")
        end
        action = "Withdraw " .. op.amount
    else
        text[1] = p.mode == "Upgrade" and "Upgrade your ammunition." or "Restock your " .. s.holderName .. "."
        if p.mode == "Backup" then text[1] = "Backup ammunition for your " .. s.holderName .. "." end
        text[2] = "Current: " .. (current and (held .. " " .. label(current)) or "None")
        local remaining = order and order.left or p.qty
        text[3] = ("Buy %d %s for %s."):format(remaining, label(item), A.money(p.cost - (order and order.spent or 0)))
        if p.mode == "Backup" then
            text[4] = "|cffffb04dWeaker than " .. p.compare.name .. ". Buy as backup ammunition?|r"
        elseif p.mode == "Upgrade" then
            text[4] = ("Ammo damage: %g to %g DPS."):format(current.damage, item.damage)
        end
        local count = v.perClick and math.min(remaining, p.row.limit) or remaining
        if count < remaining then
            text[#text + 1] = ("This click buys %d for %s."):format(count, A.money(A.callCost(p.row, count)))
        end
        action = p.mode == "Backup" and "Buy Backup Ammo" or ("Buy %d %s"):format(count, s.kind)
    end
    panel.icon:SetTexture(item.icon)
    panel.itemLink = item.link
    panel.body:SetText(table.concat(text, "\n\n"))
    panel.choose:SetShown(choose)
    if choose then panel.choose:SetText(("Next ammo (%d of %d)"):format(v.index, #v.choices)) end
    panel:SetHeight(102 + panel.body:GetStringHeight() + (choose and 29 or 0))
    panel.confirm:SetText(action)
    panel.cancel:SetText(order and "Stop" or "Not Now")
    panel.confirm:Enable()
    panel:Show()
end

function A.busy()
    if panel then
        panel.cancel:SetText("Stop")
        panel.confirm:Disable()
        panel.confirm:SetText("Verifying...")
        panel.choose:Hide()
    end
end

function A.hide()
    if panel then panel:Hide() end
end

function A.message(text)
    DEFAULT_CHAT_FRAME:AddMessage("|cffffd100AmmoBuddy:|r " .. text)
end
