-- SideQuest/UI/RecruitPopup.lua
-- Each recruiting whisper gets a read-only command in our own frame, never in Blizzard's chat edit box.

SideQuest = SideQuest or {}
SideQuest.UI = SideQuest.UI or {}
local UI = SideQuest.UI

if not CreateFrame then
    return UI
end

local C = UI.Colors
local makeFontString = UI.MakeFontString
local FONT_BODY = UI.FontBody

local WIDTH = 464
local ROW_WIDTH = WIDTH - 32
local SHOWN_ROWS = 5
local ROW_H = 56
local TOP_PAD, BOTTOM_PAD = 68, 52
local BUTTON_GAP, DONE_W, SKIP_W = 8, 64, 56
local SLASH = _G.SLASH_GUILD_INVITE1 or "/ginvite"

local function buildRow(parent, index)
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(ROW_WIDTH, ROW_H)
    row:SetPoint("TOPLEFT", 8, -(TOP_PAD + (index - 1) * ROW_H))

    row.command = UI.CreateLinkBox(row, "")
    row.command:SetSize(ROW_WIDTH - DONE_W - SKIP_W - 2 * BUTTON_GAP, 26)
    row.command:SetPoint("TOPLEFT")
    row.command:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    row.command:HookScript("OnMouseUp", function(self) self:HighlightText() end)
    row.doneBtn = UI.CreateButton(row, "primary", "Done", DONE_W, 26)
    row.doneBtn:SetPoint("LEFT", row.command, "RIGHT", BUTTON_GAP, 0)
    row.skipBtn = UI.CreateButton(row, "quiet", "Skip", SKIP_W, 26)
    row.skipBtn:SetPoint("LEFT", row.doneBtn, "RIGHT", BUTTON_GAP, 0)

    row.msgText = makeFontString(row, FONT_BODY, 12, C.mist, "LEFT")
    row.msgText:SetPoint("TOPLEFT", 8, -28)
    row.msgText:SetSize(ROW_WIDTH - 16, 18)
    row.msgText:SetWordWrap(false)

    row.doneBtn:SetScript("OnClick", function()
        SideQuest.RecruitInvite.Done(row.key)
    end)
    row.skipBtn:SetScript("OnClick", function()
        SideQuest.RecruitInvite.Skip(row.key)
    end)
    return row
end

function UI.BuildRecruitPopup()
    if UI.recruitPopup then
        return UI.recruitPopup
    end
    local popup = UI.CreateChamber(UIParent, "SideQuestRecruitPopup")
    popup:SetSize(WIDTH, TOP_PAD + ROW_H + BOTTOM_PAD)
    -- over the main window (HIGH)
    popup:SetFrameStrata("DIALOG")
    popup:SetToplevel(true)
    popup:SetClampedToScreen(true)
    popup:SetPoint("TOP", 0, -160)
    popup:EnableMouse(true)
    popup:SetMovable(true)
    popup:RegisterForDrag("LeftButton")
    popup:SetScript("OnDragStart", popup.StartMoving)
    popup:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        if popup.planeMover then popup.planeMover:Capture() end
    end)
    popup:Hide()
    -- Escape closes it; OnHide clears whoever is left, so it never reopens with stale rows.
    if UISpecialFrames then
        table.insert(UISpecialFrames, "SideQuestRecruitPopup")
    end
    popup:SetScript("OnHide", function()
        SideQuest.RecruitInvite.Clear()
    end)
    UI.CreateRibbon(popup, "Recruiting")

    local inner = popup.inner
    local intro = makeFontString(inner, FONT_BODY, 12, C.mist, "LEFT")
    intro:SetPoint("TOPLEFT", 8, -20)
    intro:SetSize(ROW_WIDTH, 40)
    intro:SetText("Click a command, copy it, then press Esc.\nOpen chat with Enter, paste the command and press Enter.")

    popup.rows = {}
    for i = 1, SHOWN_ROWS do
        popup.rows[i] = buildRow(inner, i)
    end

    local moreText = makeFontString(inner, FONT_BODY, 11, C.mist2, "LEFT")
    moreText:SetPoint("BOTTOMLEFT", 8, 12)
    moreText:SetSize(ROW_WIDTH - 80, 20)
    moreText:SetWordWrap(false)
    local closeBtn = UI.CreateButton(inner, "quiet", "Close", 70, 22)
    closeBtn:SetPoint("BOTTOMRIGHT", -8, 10)
    closeBtn:SetScript("OnClick", function()
        popup:Hide()
    end)

    popup.intro, popup.moreText, popup.closeBtn = intro, moreText, closeBtn

    -- Only ever shown while recruit whispers are queued -- visibleOnly so Unlock Mode skips it the
    -- rest of the session.
    if _G.SideQuestPlane and type(_G.SideQuestPlane.RegisterMover) == "function" then
        popup.planeMover = _G.SideQuestPlane.RegisterMover("SideQuestRecruitPopup", "SideQuest recruit invites",
            popup, { flowOrder = 100, visibleOnly = true, isHidden = function() return not UI.PlaneActive() end })
    end

    UI.recruitPopup = popup
    return popup
end

--- Redraw from RecruitInvite's queue: shows the popup while anyone waits, hides it once the queue is empty.
function UI.RefreshRecruitPopup()
    local queue = SideQuest.RecruitInvite.Queue()
    if #queue == 0 then
        if UI.recruitPopup and UI.recruitPopup:IsShown() then
            UI.recruitPopup:Hide()
        end
        return
    end
    local popup = UI.BuildRecruitPopup()
    local shown = math.min(#queue, SHOWN_ROWS)
    for i, row in ipairs(popup.rows) do
        local entry = queue[i]
        -- Keep a selection across repeat whispers, but never transfer it to the next recruit.
        if row.key ~= (entry and entry.key) then
            row.command:ClearFocus()
            row.key = entry and entry.key
            row.command:SetLinkText(entry and (SLASH .. " " .. entry.name) or "")
        end
        if entry then
            row.msgText:SetText((entry.text:gsub("[\r\n]", " "):gsub("|", "||")))
        end
        row:SetShown(entry ~= nil)
    end
    local waiting = #queue > shown and string.format("+%d waiting. ", #queue - shown) or ""
    popup.moreText:SetText(waiting .. "Done: this session. Skip: permanent.")
    popup:SetHeight(TOP_PAD + shown * ROW_H + BOTTOM_PAD)
    popup:Show()
end

-- Never opens in combat: a whisper mid-fight waits until it ends.
SideQuest.On("SQ_RECRUIT_INVITES_UPDATED", function()
    SideQuest.WhenOutOfCombat(UI.RefreshRecruitPopup)
end)

return UI
