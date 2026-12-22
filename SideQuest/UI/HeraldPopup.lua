-- The Herald arrives sealed. Only the viewport and the rollers move; the print never scales.
SideQuest = SideQuest or {}
SideQuest.UI = SideQuest.UI or {}
local UI = SideQuest.UI
if not CreateFrame then return UI end

local MEDIA = "Interface\\AddOns\\SideQuest\\Media\\"
local WIDTH, ROLLED, PAPER, COLUMN = 640, 108, 540, 438
local INK, RED, SEPIA = { .16, .085, .045 }, { .42, .065, .07 }, { .34, .17, .08 }
local label = UI.MakeFontString

local function image(parent, name, w, h, layer)
    local region = parent:CreateTexture(nil, layer or "ARTWORK")
    region:SetTexture(MEDIA .. "Skin\\" .. name)
    region:SetSize(w, h)
    return region
end

local function centered(parent, font, size, color, x, y, text)
    local fs = label(parent, font, size, color, "CENTER")
    fs:SetPoint("CENTER", parent, "TOP", x, -y)
    fs:SetText(text or "")
    return fs
end

local function copyField(parent, multi)
    local field = UI.CreateLinkBox(parent, "", true)
    field:SetFont(UI.FontBody, 17, "")
    field:SetTextColor(unpack(INK))
    field:SetMultiLine(multi)
    field:SetJustifyH(multi and "LEFT" or "CENTER")
    field:SetTextInsets(8, 8, 0, 0)
    field:SetWidth(COLUMN)
    field:HookScript("OnMouseUp", function(self) self:HighlightText() end)
    field:SetScript("OnHide", function(self) self:ClearFocus() end)
    if multi then
        local tint = field:CreateTexture(nil, "BACKGROUND")
        tint:SetAllPoints(field)
        tint:SetColorTexture(.42, .16, .035, .10)
    end
    return field
end

local function paragraph(parent, font, size, color, align)
    local fs = label(parent, font, size, color, align or "LEFT")
    fs:SetWidth(COLUMN)
    fs:SetJustifyV("TOP")
    fs:SetWordWrap(true)
    fs:SetSpacing(3)
    return fs
end

-- Remove the previous height constraint before measuring a reused, possibly longer issue.
local function printAt(fs, top, text, size, inset)
    fs:ClearAllPoints()
    fs:SetPoint("TOPLEFT", inset or 0, -top)
    fs:SetHeight(0)
    fs:SetText(text or "")
    if not text or text == "" then return top end
    local _, breaks = text:gsub("\n", "")
    local h = math.max((size + 3) * (breaks + 1), math.ceil(fs:GetStringHeight()))
    fs:SetHeight(h)
    return top + h
end

local function getRow(content, rows, i, y, macro)
    local row = rows[i]
    if not row then
        row = CreateFrame("Frame", nil, content)
        row:SetWidth(COLUMN)
        if macro then
            row.title = paragraph(row, UI.FontDisplay, 21, RED)
            row.detail = paragraph(row, UI.FontBody, 18, INK)
            row.code = copyField(row, true)
        else
            row.heading = paragraph(row, UI.FontDisplay, 23, RED)
            row.body = paragraph(row, UI.FontBody, 20, INK)
            row.entries = { row.body }
        end
        rows[i] = row
    end
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", 0, -y)
    row:Show()
    return row
end

-- One feed entry can contain an entire class's patch notes. Keep percentages
-- and decimals intact, and never break up a contributor's quoted story.
local function newsLines(section, headline)
    local lines = {}
    for _, line in ipairs(section.lines or {}) do
        local text = line.text
        if text and text ~= headline then
            if section.title == "Classes" or section.title == "Professions" then
                text = text:gsub("([.!?%%])%s+(%u)", "%1\n%2")
            end
            for part in text:gmatch("[^\r\n]+") do lines[#lines + 1] = part end
        end
    end
    return lines
end

local function printList(row, top, lines)
    for i, text in ipairs(lines) do
        local body = row.entries[i]
        if not body then
            body = paragraph(row, UI.FontBody, 20, INK)
            row.entries[i] = body
        end
        if not body.bullet then
            body.bullet = label(row, UI.FontBody, 20, RED, "LEFT")
            body.bullet:SetText("•")
            body.bullet:SetPoint("TOPLEFT", body, "TOPLEFT", -17, 0)
        end
        body.bullet:Show()
        body:SetWidth(COLUMN - 17)
        body:Show()
        top = printAt(body, top + 6, text, 20, 17)
    end
    return top
end

local function printIssue(popup, issue)
    local y = printAt(popup.headline, 0, issue.headline, 29) + 6
    if issue.intro and issue.intro ~= "" then
        y = printAt(popup.intro, y, issue.intro, 19) + 6
    else
        popup.intro:SetText("")
    end
    local count = 0
    local function addSection(title, text)
        count = count + 1
        local row = getRow(popup.content, popup.sectionRows, count, y + 9)
        local h = printAt(row.heading, 0, title, 23)
        for i, body in ipairs(row.entries) do
            body:SetShown(i == 1)
            if body.bullet then body.bullet:Hide() end
        end
        if type(text) == "table" then
            h = printList(row, h, text)
        else
            row.body:SetWidth(COLUMN)
            h = printAt(row.body, h + 5, text, 20)
        end
        row:SetHeight(h)
        y = y + h + 13
    end
    for _, section in ipairs(issue.sections or {}) do
        local lines = newsLines(section, issue.headline)
        if #lines > 0 then addSection(section.title, lines) end
    end
    local lesson = issue.lesson
    if lesson then
        local text = table.concat(lesson.body or {}, "\n\n")
        if lesson.tip then text = text .. "\n\nTip: " .. lesson.tip end
        addSection(lesson.title == issue.headline and "Handbook" or lesson.title, text)
    end
    if issue.quiz then
        addSection("Weekly trivia", issue.quiz.question .. "\nUse the link below to answer on the guild site.")
    end

    local macros = SideQuest.Herald.MacrosForPlayer(issue)
    if #macros == 0 then
        popup.noMacrosText:ClearAllPoints()
        popup.noMacrosText:SetPoint("TOPLEFT", 0, -y - 14)
        popup.noMacrosText:Show()
        return y + 42
    end
    addSection("Macros for you", "Click a macro to select it, then copy it.")
    for i, macro in ipairs(macros) do
        local row = getRow(popup.content, popup.macroRows, i, y + 10, true)
        local h = printAt(row.title, 0, macro.title, 21)
        h = printAt(row.detail, h + 2, macro.detail, 18)
        local code = row.code
        code:ClearAllPoints()
        code:SetPoint("TOPLEFT", 0, -h - 4)
        code:SetLinkText(macro.code)
        popup.measure:SetText(macro.code)
        local _, breaks = macro.code:gsub("\n", "")
        local boxHeight = 10 + math.max(19 * (breaks + 1), math.ceil(popup.measure:GetStringHeight()))
        code:SetHeight(boxHeight)
        row:SetHeight(h + 4 + boxHeight)
        y = y + h + boxHeight + 18
    end
    return y
end

local MONTHS = { "January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December" }
local function editionDate(week)
    local year, month, day = week:match("^(%d+)%-(%d+)%-(%d+)$")
    local name = MONTHS[tonumber(month)]
    return name and (name .. " " .. tonumber(day) .. ", " .. year) or week
end

function UI.RefreshHerald()
    local p = UI.heraldPopup
    if not p then return end
    local issue = SideQuest.Herald.Latest()
    p.issue = issue
    for _, row in ipairs(p.sectionRows) do row:Hide() end
    for _, row in ipairs(p.macroRows) do row:Hide() end
    p.noMacrosText:Hide()
    p.emptyText:SetShown(not issue)
    p.linkBox:SetShown(issue ~= nil)
    p.copyHint:SetShown(issue ~= nil)
    p.linkBox:SetLinkText(issue and SideQuest.Herald.PermaLink(issue.week) or "")
    local number = issue and issue.number and ("No. " .. issue.number) or "Guild edition"
    local dateText = issue and editionDate(issue.week) or "Awaiting delivery"
    p.edition:SetText(number)
    p.date:SetText(dateText)
    p.weekText:SetText(issue and (number .. "     /     " .. dateText) or "")
    local height = 0
    if issue then
        height = printIssue(p, issue)
    else
        p.headline:SetText("")
        p.intro:SetText("")
    end
    UI.SetScrollContentHeight(p.scroll, height)
    p.scroll:SetVerticalScroll(0)
end

local function buildPage(p)
    local clip = CreateFrame("Frame", nil, p)
    clip:SetPoint("CENTER")
    clip:SetWidth(554)
    clip:SetClipsChildren(true)
    local page = CreateFrame("Frame", nil, clip)
    page:SetSize(544, PAPER)
    page:SetPoint("TOP")
    image(page, "HeraldPage", 544, PAPER, "BACKGROUND"):SetPoint("CENTER")
    centered(page, UI.FontDisplay, 39, INK, 0, 33, "The SideQuest Herald")
    p.weekText = centered(page, UI.FontBodyItalic, 18, SEPIA, 0, 63)
    p.emptyText = centered(page, UI.FontBody, 21, INK, 0, 241, "No Herald issue yet. Check back on Monday evening.")
    p.copyHint = centered(page, UI.FontBodyItalic, 17, RED, 0, 492, "Click the link to select it, then copy it")
    p.linkBox = copyField(page, false)
    p.linkBox:SetHeight(23)
    p.linkBox:SetPoint("TOP", 0, -501)
    local scroll, content = UI.BuildScroll(page)
    scroll:ClearAllPoints()
    scroll:SetPoint("TOPLEFT", 53, -95)
    scroll:SetSize(COLUMN, 367)
    content:SetWidth(COLUMN)
    p.clip, p.scroll, p.content = clip, scroll, content
    p.headline = paragraph(content, UI.FontDisplay, 29, INK, "CENTER")
    p.intro = paragraph(content, UI.FontBodyItalic, 19, SEPIA, "CENTER")
    p.noMacrosText = paragraph(content, UI.FontBodyItalic, 18, SEPIA)
    p.noMacrosText:SetText("No macros for your class in this issue.")
    p.measure = paragraph(content, UI.FontBody, 17, INK)
    p.measure:SetWidth(COLUMN - 16)
    p.measure:Hide()
    p.sectionRows, p.macroRows = {}, {}
end

local function setOpening(p, fraction)
    local span = PAPER * fraction
    p:SetHeight(ROLLED + span)
    p.clip:SetHeight(math.max(1, span))
    p.clip:SetShown(span > 0)
    p.fraction = fraction
end

local function stopFoley(p)
    if p.sound and StopSound then StopSound(p.sound, 50) end
    p.sound = nil
end

local function animate(p, opening)
    stopFoley(p)
    local start, elapsed = p.fraction, 0
    local duration = opening and .65 or .24
    local function finish()
        p:SetScript("OnUpdate", nil)
        if not opening then
            p.sound = nil -- let the final knock decay
            p:Hide()
            return
        end
        p.wrapper:Hide()
        setOpening(p, 1)
        if SideQuest.Herald.IsUnread(p.issue) then
            SideQuest.Herald.MarkSeen(p.issue)
            SideQuest.Fire("SQ_HERALD_UPDATED")
        end
    end
    if not UI.MotionAllowed() then return finish() end
    if PlaySoundFile then
        local _, handle = PlaySoundFile(MEDIA .. "Sounds\\" .. (opening and "Unseal" or "RollUp") .. ".ogg", "SFX")
        p.sound = handle
    end
    p:SetScript("OnUpdate", function(self, dt)
        elapsed = elapsed + dt
        if elapsed >= duration or not UI.MotionAllowed() then return finish() end
        if opening then
            local snap = math.min(1, elapsed / .12)
            self.wax:SetSize(96 + 16 * snap, 96 + 16 * snap)
            self.wrapper:SetAlpha(1 - snap * snap)
            if snap == 1 then self.wrapper:Hide() end
            local t = math.max(0, (elapsed - .075) / (duration - .075))
            setOpening(self, 1 - (1 + 4*t) * (1 - t)^4)
        else
            local t = elapsed / duration
            setOpening(self, start * (1 - t*t*(3 - 2*t)))
        end
    end)
end

function UI.BuildHeraldPopup()
    if UI.heraldPopup then return UI.heraldPopup end
    local p = CreateFrame("Frame", "SideQuestHeraldFrame", UIParent)
    p:Hide()
    p:SetFrameStrata("DIALOG")
    p:SetToplevel(true)
    p:SetClampedToScreen(true)
    p:SetPoint("CENTER")
    p:SetWidth(WIDTH)
    p:SetMovable(true)
    p:EnableMouse(true)
    p:RegisterForDrag("LeftButton")
    p:SetScript("OnDragStart", p.StartMoving)
    p:SetScript("OnDragStop", p.StopMovingOrSizing)
    if UISpecialFrames then table.insert(UISpecialFrames, "SideQuestHeraldFrame") end
    buildPage(p)
    local rods = CreateFrame("Frame", nil, p)
    rods:SetAllPoints(p)
    rods:SetFrameLevel(p.scroll:GetFrameLevel() + 3)
    image(rods, "HeraldRoll", WIDTH, 64):SetPoint("TOP")
    image(rods, "HeraldRoll", WIDTH, 64):SetPoint("BOTTOM")
    local wrapper = CreateFrame("Button", nil, rods)
    wrapper:SetSize(454, 90)
    wrapper:SetPoint("CENTER")
    wrapper:RegisterForDrag("LeftButton")
    wrapper:SetScript("OnDragStart", function() p:StartMoving() end)
    wrapper:SetScript("OnDragStop", function() p:StopMovingOrSizing() end)
    centered(wrapper, UI.FontDisplay, 21, INK, -135, 21, "SideQuest Herald")
    p.edition = centered(wrapper, UI.FontDisplay, 21, INK, 135, 21)
    p.date = centered(wrapper, UI.FontBodyItalic, 18, SEPIA, -135, 65)
    centered(wrapper, UI.FontBodyItalic, 19, RED, 135, 65, "Click to break the seal")
    image(wrapper, "HeraldSash", 128, 128, "BACKGROUND"):SetPoint("TOP", 0, 2)
    p.wax = image(wrapper, "HeraldSeal", 96, 96)
    p.wax:SetPoint("CENTER")
    wrapper:SetScript("OnMouseDown", function() p.wax:SetSize(91, 91) end)
    wrapper:SetScript("OnMouseUp", function() p.wax:SetSize(96, 96) end)
    wrapper:SetScript("OnEnter", function() p.wax:SetVertexColor(1, 1, 1) end)
    wrapper:SetScript("OnLeave", function() p.wax:SetVertexColor(.9, .86, .86) end)
    wrapper:SetScript("OnClick", function()
        if p:GetScript("OnUpdate") then return end
        if p.issue ~= SideQuest.Herald.Latest() then UI.RefreshHerald() end
        animate(p, true)
    end)
    p.wrapper = wrapper
    local close = CreateFrame("Button", nil, rods)
    close:SetSize(32, 32)
    close:SetPoint("TOPRIGHT", -24, -16)
    image(close, "HeraldClose", 32, 32):SetPoint("CENTER")
    close:SetScript("OnEnter", function(self) self:SetScale(1.08) end)
    close:SetScript("OnLeave", function(self) self:SetScale(1) end)
    close:SetScript("OnClick", function()
        if p.fraction == 0 then p:Hide() else animate(p, false) end
    end)
    p.close = close
    p:SetScript("OnHide", function(self)
        self:SetScript("OnUpdate", nil)
        stopFoley(self)
    end)
    UI.heraldPopup = p
    return p
end

local function fitScroll(p)
    local width, height = UIParent:GetWidth(), UIParent:GetHeight()
    if width > 0 and height > 0 then
        p:SetScale(math.min(1.48, .95 * width / WIDTH, .93 * height / (ROLLED + PAPER)))
    end
end

function UI.ShowHerald()
    SideQuest.WhenOutOfCombat(function()
        local p = UI.BuildHeraldPopup()
        if p:IsShown() and p.issue == SideQuest.Herald.Latest() then return end
        if p:IsShown() then p:Hide() end
        fitScroll(p)
        setOpening(p, 0)
        p.wrapper:SetAlpha(1)
        p.wax:SetSize(96, 96)
        p.wax:SetVertexColor(.9, .86, .86)
        p.wrapper:Show()
        UI.RefreshHerald()
        p:Show()
    end)
end

SideQuest.On("UI_SCALE_CHANGED", function()
    if UI.heraldPopup and UI.heraldPopup:IsShown() then fitScroll(UI.heraldPopup) end
end)
SideQuest.RegisterGameEvent("UI_SCALE_CHANGED")

SideQuest.On("SQ_SHOW_HERALD", UI.ShowHerald)
return UI
