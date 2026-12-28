-- The window every raider gets when the loot lead calls a roll: roll or pass with a click, and watch the rolls arrive.
local SQ, UI, W = SideQuest, SideQuest.UI, SideQuest.RollWatch
if not CreateFrame then return end
local C = UI.Colors
local WIDTH, ROW, SHOWN = 330, 20, 8

local function text(parent, size, color, align)
    local fs = UI.MakeFontString(parent, UI.FontBody, size, color or C.ink, align or "LEFT")
    fs:SetWordWrap(false)
    return fs
end

local popup, dismissed, asked

-- SetEnabled repaints the button, which would drop its hover glow on every tick.
local function enable(button, on)
    if button.__enabled ~= on then button:SetEnabled(on) end
end

local function build()
    local f = UI.CreateChamber(UIParent, "SideQuestRollPopup")
    popup, UI.rollPopup = f, f
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relative, x, y = self:GetPoint(1)
        SideQuestDB.ui.rollPopup = { point, relative, x, y }
    end)
    local saved = SideQuestDB.ui.rollPopup
    if saved then f:SetPoint(saved[1], UIParent, saved[2], saved[3], saved[4])
    else f:SetPoint("TOP", UIParent, "TOP", 0, -180) end

    f.icon = CreateFrame("Button", nil, f)
    f.icon:SetSize(38, 38)
    f.icon:SetPoint("TOPLEFT", 18, -18)
    f.icon.texture = f.icon:CreateTexture(nil, "ARTWORK")
    f.icon.texture:SetAllPoints()
    UI.ApplyPlaneSkin("item", f.icon.texture, { size = 38 })
    f.icon:SetScript("OnEnter", function(self)
        if not f.watched or not f.watched.link then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetHyperlink(f.watched.link)
        GameTooltip:Show()
    end)
    f.icon:SetScript("OnLeave", function() GameTooltip:Hide() end)
    f.name = text(f, 15)
    f.name:SetPoint("TOPLEFT", 66, -19)
    f.name:SetWidth(WIDTH - 104)
    f.rule = text(f, 12, C.mist)
    f.rule:SetPoint("TOPLEFT", 66, -40)
    f.rule:SetWidth(WIDTH - 84)
    f.close = UI.CreateButton(f, "quiet", "X", 22, 20)
    f.close:SetPoint("TOPRIGHT", -14, -14)
    f.close:SetScript("OnClick", function()
        dismissed = f.watched
        f:Hide()
    end)
    local function choice(label, x, width, primary, action)
        local b = UI.CreateButton(f, primary and "primary" or "quiet", label, width, 25)
        b:SetPoint("TOPLEFT", x, -66)
        b:SetScript("OnClick", action)
        return b
    end
    local function roll(off)
        -- The server answers in a moment. Until then a second click would spend a second roll.
        if asked and GetTime() - asked < 2 then return end
        if W.Roll(off) then asked = GetTime(); UI.RefreshRollPopup() end
    end
    f.need = choice("Need", 18, 104, true, function() roll(false) end)
    f.off = choice("Off spec", 128, 92, false, function() roll(true) end)
    f.pass = choice("Pass", 226, 86, false, function() W.Pass() end)
    f.said = text(f, 13, C.goldHi)
    f.said:SetPoint("TOPLEFT", 18, -71)
    f.said:SetWidth(WIDTH - 36)
    f.rows = {}
    f.foot = text(f, 12, C.mist)
    f.foot:SetWidth(WIDTH - 36)
    f:SetScript("OnUpdate", function(self, elapsed)
        self.tick = (self.tick or 0) + elapsed
        if self.tick >= 0.2 then self.tick = 0; UI.RefreshRollPopup() end
    end)
end

local function row(i)
    local r = popup.rows[i]
    if not r then
        r = { text(popup, 13), text(popup, 12, C.mist), text(popup, 13, C.ink, "RIGHT") }
        r[1]:SetWidth(170)
        r[2]:SetWidth(70)
        r[3]:SetWidth(44)
        for column, x in ipairs({ 18, 194, 268 }) do r[column]:SetPoint("TOPLEFT", x, -102 - (i - 1) * ROW) end
        popup.rows[i] = r
    end
    for _, cell in ipairs(r) do cell:Show() end
    return r
end

local function winners(watched)
    local lines = {}
    for _, result in ipairs(watched.results) do
        lines[#lines + 1] = type(result) == "string" and result
            or UI.DisplayName(result.character) .. " won   /   " .. result.how
    end
    return lines
end

function UI.RefreshRollPopup()
    local watched = W.Current()
    if not watched or watched == dismissed or SideQuestDB.softres.rollPopup == false then
        if popup then popup:Hide() end
        return
    end
    if not popup then build() end
    local f, me = popup, SQ.NormalizeUnit("player")
    if f.watched ~= watched then
        f.watched, asked = watched, nil
        local info = UI.ResolveItemInfo(watched.link or watched.name)
        f.icon.texture:SetTexture(info.icon or 134400)
        f.name:SetText(watched.name .. (watched.copies > 1 and "   x" .. watched.copies or ""))
        f.name:SetTextColor(unpack(UI.QualityColor[info.quality] or C.ink))
    end
    local mine, allowed = watched.rolls[me], W.Allowed(me)
    if mine and asked and mine.count ~= f.seen then asked = nil end
    f.seen = mine and mine.count
    local used = mine and mine.count or 0
    local more = allowed == nil and used == 0 or allowed ~= nil and used < allowed
    local open = not watched.closed and more and not watched.passed[me]
    local waiting = asked ~= nil and GetTime() - asked < 2
    f.need:SetShown(open)
    f.need:SetText(allowed and allowed > 1 and "Roll (" .. allowed - used .. " left)" or watched.off and "Need" or "Roll")
    enable(f.need, not waiting)
    f.off:SetShown(open and watched.off)
    enable(f.off, not waiting)
    f.pass:SetShown(open and used == 0)
    f.said:SetShown(not open)
    local left = math.max(0, watched.deadline - GetServerTime())
    f.rule:SetText((watched.tie and "Tie: roll again" or watched.restricted and "Reserved" or watched.off and "Main spec beats off spec"
        or "Highest roll wins") .. (watched.copies > 1 and ", top " .. watched.copies .. " win" or "")
        .. ((watched.closed or watched.untimed) and "" or "   /   " .. left .. "s"))
    f.said:SetText(mine and ("You rolled " .. mine.value .. (mine.off and " off spec" or ""))
        or watched.passed[me] and "You passed"
        or watched.closed and "You didn't roll"
        or watched.tie and "Only the tied players roll again"
        or "You didn't reserve this")
    if allowed == nil and open then f.rule:SetText("Roll only if you reserved it   /   " .. left .. "s") end

    local rolls, won = W.Rolls(), {}
    for _, result in ipairs(watched.results) do if type(result) == "table" then won[result.character] = true end end
    for i = 1, math.min(#rolls, SHOWN) do
        local entry, r = rolls[i], row(i)
        r[1]:SetText(UI.DisplayName(entry.character))
        r[1]:SetTextColor(unpack(UI.ClassColor[entry.class] or C.ink))
        r[2]:SetText(won[entry.character] and "Won" or watched.off and (entry.off and "Off spec" or "Main spec") or "")
        r[2]:SetTextColor(unpack(won[entry.character] and C.goldHi or C.mist))
        r[3]:SetText(tostring(entry.value))
    end
    for i = math.min(#rolls, SHOWN) + 1, #f.rows do for _, cell in ipairs(f.rows[i]) do cell:Hide() end end
    local passed = 0
    for _ in pairs(watched.passed) do passed = passed + 1 end
    local foot = winners(watched)
    if #foot == 0 then
        if watched.closed then foot[1] = "Rolls closed. Waiting for the loot lead."
        elseif #rolls == 0 then foot[1] = "No rolls yet" end
        if #rolls > SHOWN then foot[#foot + 1] = "+" .. #rolls - SHOWN .. " more" end
        if passed > 0 then foot[#foot + 1] = passed .. " passed" end
    end
    local shown = math.min(#rolls, SHOWN)
    f.foot:ClearAllPoints()
    f.foot:SetPoint("TOPLEFT", 18, -108 - shown * ROW)
    f.foot:SetText(table.concat(foot, "\n"))
    f.foot:SetTextColor(unpack(#watched.results > 0 and C.goldHi or C.mist))
    f:SetSize(WIDTH, 124 + shown * ROW + math.max(1, #foot) * 16)
    UI.ApplyWindowScale(f)
    f:Show()
end

SQ.On("SQ_ROLL_WATCH", UI.RefreshRollPopup)
