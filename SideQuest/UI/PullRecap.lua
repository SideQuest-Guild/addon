-- SideQuest/UI/PullRecap.lua
-- The post-pull recap window: reads SideQuestCompanionPullRecap, the global SideQuest Companion's own
-- SideQuest_Inbox/PullRecap.lua sets after a boss pull (companion-addon-contract.md section 4). SideQuest_Inbox
-- depends on SideQuest, so WoW finishes loading it -- and sets the global -- before PLAYER_LOGIN fires in this
-- addon; a fresh pull shows up after a plain /reload, no special handling needed. Lets the raid leader tick which
-- lines to post ("X stood in fire"), then sends them to RAID (in a raid), PARTY (in a party), or prints them
-- locally. Raids > Pulls and the standalone `/sq recap` window share the same controls.

SideQuest = SideQuest or {}
SideQuest.UI = SideQuest.UI or {}
local UI = SideQuest.UI

SideQuest.PullRecap = SideQuest.PullRecap or {}
local PullRecap = SideQuest.PullRecap

local MAX_MSG_LEN = 255
local MSG_SPACING = 0.4 -- seconds between posted chat messages

local function roundPct(n)
    return math.floor((tonumber(n) or 0) + 0.5)
end

--- "wipe 5 (37%)" or "kill" -- the raid-chat prefix and the login notice share this wording.
function PullRecap.FightLabel(recap)
    if not recap then
        return ""
    end
    if recap.success then
        return "kill"
    end
    local pct = recap.boss_hp_pct
    return "wipe " .. tostring(recap.attempt or "?") .. " (" .. (pct and (roundPct(pct) .. "%") or "?") .. ")"
end

--- "Wipe 5 at 37%" or "Kill" -- the recap window's header line.
function PullRecap.HeaderLabel(recap)
    if not recap then
        return ""
    end
    if recap.success then
        return "Kill"
    end
    local pct = recap.boss_hp_pct
    return "Wipe " .. tostring(recap.attempt or "?") .. " at " .. (pct and (roundPct(pct) .. "%") or "?")
end

--- "11:53" from a fight length in seconds.
function PullRecap.FormatClock(seconds)
    seconds = math.max(0, math.floor(tonumber(seconds) or 0))
    return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
end

--- "SideQuest recap -- Onyxia wipe 5 (37%):" glued onto the first posted message.
function PullRecap.Prefix(recap)
    return "SideQuest recap -- " .. tostring(recap and recap.encounter or "Unknown") .. " " .. PullRecap.FightLabel(recap) .. ":"
end

--------------------------------------------------------------------------
-- Posting: RAID in a raid, PARTY in a party, else printed locally.
--------------------------------------------------------------------------

local function chatChannel()
    if IsInRaid and IsInRaid() then
        return "RAID"
    end
    if IsInGroup and IsInGroup() then
        return "PARTY"
    end
    return nil
end
PullRecap.ChatChannel = chatChannel

--- Turns `lines` (plain strings, in post order) into chat messages no longer than 255 characters each;
-- `prefix` is glued onto the first line only, never sent as a message of its own.
function PullRecap.BuildMessages(prefix, lines)
    local messages = {}
    for i, text in ipairs(lines or {}) do
        local msg = (i == 1) and ((prefix or "") .. " " .. text) or text
        if #msg > MAX_MSG_LEN then
            msg = msg:sub(1, MAX_MSG_LEN)
        end
        table.insert(messages, msg)
    end
    return messages
end

--- Posts `lines` to RAID (in a raid), PARTY (in a party with no raid), or prints each one locally with no
-- group. Messages go out at least MSG_SPACING seconds apart. Returns the channel used, or nil when printed.
function PullRecap.Post(prefix, lines)
    if not lines or #lines == 0 then
        return nil
    end
    local messages = PullRecap.BuildMessages(prefix, lines)
    local channel = chatChannel()
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    if not channel or not send then
        for _, msg in ipairs(messages) do
            SideQuest.Print(msg)
        end
        return nil
    end
    for i, msg in ipairs(messages) do
        local delay = (i - 1) * MSG_SPACING
        if C_Timer and C_Timer.After then
            C_Timer.After(delay, function()
                send(msg, channel)
            end)
        else
            send(msg, channel)
        end
    end
    return channel
end

--------------------------------------------------------------------------
-- Login notice
--------------------------------------------------------------------------

--- Prints the "ready" chat line once per new recap id, remembered in the saved variables.
function PullRecap.CheckForNewRecap()
    local recap = SideQuestCompanionPullRecap
    if type(recap) ~= "table" or not recap.id then
        return
    end
    SideQuestDB.pullRecap = SideQuestDB.pullRecap or {}
    if SideQuestDB.pullRecap.lastShownId == recap.id then
        return
    end
    SideQuestDB.pullRecap.lastShownId = recap.id
    SideQuest.Print("recap for " .. tostring(recap.encounter or "Unknown") .. " " .. PullRecap.FightLabel(recap)
        .. " is ready -- /sq recap")
end

SideQuest.On("PLAYER_LOGIN", function()
    PullRecap.CheckForNewRecap()
end)
SideQuest.RegisterGameEvent("PLAYER_LOGIN")

--------------------------------------------------------------------------
-- Shared recap controls
--------------------------------------------------------------------------

if not CreateFrame then
    return UI -- headless (no Blizzard UI environment); nothing to build
end

local C = UI.Colors
local makeFontString = UI.MakeFontString
local FONT_DISPLAY, FONT_BODY, FONT_BODY_ITALIC = UI.FontDisplay, UI.FontBody, UI.FontBodyItalic
local createCheckbox = UI.CreateCheckbox
local createButton = UI.CreateButton
local buildScroll = UI.BuildScroll
local setScrollContentHeight = UI.SetScrollContentHeight

local WIDTH, HEIGHT = 460, 460
local ROW_H = 22
local SCROLL_TOP = -136

local function buildRow(parent)
    local row = CreateFrame("Frame", nil, parent)
    row:SetHeight(ROW_H)
    row.cb = createCheckbox(row, 14)
    row.cb:SetPoint("TOPLEFT", 0, -3)
    row.text = makeFontString(row, FONT_BODY, 12, C.ink, "LEFT")
    row.text:SetPoint("TOPLEFT", row.cb, "TOPRIGHT", 8, 3)
    row.text:SetPoint("TOPRIGHT", -4, 0)
    if row.text.SetWordWrap then
        row.text:SetWordWrap(false)
    end
    return row
end

local function buildControls(popup, inner, standalone)
    local bossText = makeFontString(inner, FONT_DISPLAY, 16, C.gold, "LEFT")
    bossText:SetPoint("TOPLEFT", 14, standalone and -28 or -14)
    bossText:SetPoint("TOPRIGHT", -14, standalone and -28 or -14)

    local metaText = makeFontString(inner, FONT_BODY, 12, C.mist, "LEFT")
    metaText:SetPoint("TOPLEFT", bossText, "BOTTOMLEFT", 0, -4)
    metaText:SetPoint("TOPRIGHT", bossText, "BOTTOMRIGHT", 0, -4)

    local headlineText = makeFontString(inner, FONT_BODY_ITALIC, 12, C.mist2, "LEFT")
    headlineText:SetPoint("TOPLEFT", metaText, "BOTTOMLEFT", 0, -8)
    headlineText:SetPoint("TOPRIGHT", metaText, "BOTTOMRIGHT", 0, -8)
    if headlineText.SetWordWrap then
        headlineText:SetWordWrap(true)
    end

    local emptyText = makeFontString(inner, FONT_BODY, 12, C.mist, "LEFT")
    emptyText:SetPoint("TOPLEFT", bossText, "BOTTOMLEFT", 0, -10)
    emptyText:SetPoint("TOPRIGHT", bossText, "BOTTOMRIGHT", 0, -10)
    if emptyText.SetWordWrap then
        emptyText:SetWordWrap(true)
    end
    emptyText:Hide()

    local selectAllBtn = createButton(inner, "quiet", "Select all", 86, 20)
    selectAllBtn:SetPoint("TOPLEFT", 14, -108)
    local selectNoneBtn = createButton(inner, "quiet", "None", 60, 20)
    selectNoneBtn:SetPoint("LEFT", selectAllBtn, "RIGHT", 6, 0)

    local postBtn = createButton(inner, "primary", "Post to raid", 110, 22)
    if standalone then
        local closeBtn = createButton(inner, "quiet", "Close", 60, 22)
        closeBtn:SetPoint("TOPRIGHT", -8, -106)
        closeBtn:SetScript("OnClick", function() popup:Hide() end)
        popup.closeBtn = closeBtn
        postBtn:SetPoint("RIGHT", closeBtn, "LEFT", -8, 0)
    else
        postBtn:SetPoint("TOPRIGHT", -24, -106)
    end

    local scroll, content = buildScroll(inner, SCROLL_TOP)

    popup.bossText, popup.metaText, popup.headlineText, popup.emptyText = bossText, metaText, headlineText, emptyText
    popup.selectAllBtn, popup.selectNoneBtn, popup.postBtn = selectAllBtn, selectNoneBtn, postBtn
    popup.scroll, popup.content, popup.rows = scroll, content, {}

    selectAllBtn:SetScript("OnClick", function()
        for _, row in ipairs(popup.rows) do
            if row:IsShown() then
                row.cb:SetChecked(true)
            end
        end
    end)
    selectNoneBtn:SetScript("OnClick", function()
        for _, row in ipairs(popup.rows) do
            if row:IsShown() then
                row.cb:SetChecked(false)
            end
        end
    end)
    local function chosen()
        local lines = {}
        for _, row in ipairs(popup.rows) do
            if row:IsShown() and row.cb:GetChecked() then
                table.insert(lines, row.lineText)
            end
        end
        return lines
    end
    postBtn:SetScript("OnClick", function()
        if not popup.currentRecap then
            return
        end
        PullRecap.Post(PullRecap.Prefix(popup.currentRecap), chosen())
    end)
    UI.PreviewPost(postBtn, function()
        if not popup.currentRecap then return end
        local lines = chosen()
        if #lines == 0 then return nil, "Tick the lines to post." end
        return chatChannel() or "Shows only to you:", PullRecap.BuildMessages(PullRecap.Prefix(popup.currentRecap), lines)
    end)

end

function UI.BuildPullsPanel(body, sectionChamber, fitListWidth)
    local panel = CreateFrame("Frame", nil, body)
    panel:SetAllPoints(body)
    panel:Hide()
    UI.panels.Pulls = panel
    local chamber = sectionChamber(panel, "SideQuestPullsChamber")
    buildControls(panel, chamber.inner, false)
    fitListWidth(panel.scroll, panel.content)
end

function UI.BuildPullRecap()
    if UI.pullRecap then return UI.pullRecap end
    local popup = UI.CreateChamber(UIParent, "SideQuestPullRecapFrame")
    popup:SetSize(WIDTH, HEIGHT)
    popup:SetFrameStrata("DIALOG")
    popup:SetToplevel(true)
    popup:SetClampedToScreen(true)
    popup:SetPoint("CENTER")
    popup:EnableMouse(true)
    popup:SetMovable(true)
    popup:RegisterForDrag("LeftButton")
    popup:SetScript("OnDragStart", popup.StartMoving)
    popup:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        if popup.planeMover then popup.planeMover:Capture() end
    end)
    popup:Hide()
    if UISpecialFrames then
        table.insert(UISpecialFrames, "SideQuestPullRecapFrame")
    end
    UI.CreateRibbon(popup, "Pull recap")
    buildControls(popup, popup.inner, true)
    popup.content:SetWidth(WIDTH - 60)

    -- Shown briefly after each pull and closed via Escape -- visibleOnly so Unlock Mode skips it the
    -- rest of the session.
    if _G.SideQuestPlane and type(_G.SideQuestPlane.RegisterMover) == "function" then
        popup.planeMover = _G.SideQuestPlane.RegisterMover("SideQuestPullRecap", "SideQuest pull recap",
            popup, { flowOrder = 102, visibleOnly = true, isHidden = function() return not UI.PlaneActive() end })
    end

    UI.pullRecap = popup
    return popup
end

--- Redraws the window from SideQuestCompanionPullRecap: every tick box starts unticked.
function UI.RefreshPullRecap(popup)
    local recap = SideQuestCompanionPullRecap
    if type(recap) ~= "table" then
        popup.currentRecap = nil
        popup.bossText:SetText("No pull recap yet")
        popup.metaText:SetText("")
        popup.headlineText:Hide()
        popup.emptyText:SetText(
            "After a boss pull, wait for SideQuest Companion to finish the review, then type /reload.")
        popup.emptyText:Show()
        popup.selectAllBtn:Hide()
        popup.selectNoneBtn:Hide()
        popup.postBtn:Hide()
        for _, row in ipairs(popup.rows) do
            row:Hide()
        end
        setScrollContentHeight(popup.scroll, 0)
        return
    end

    popup.currentRecap = recap
    popup.bossText:SetText(tostring(recap.encounter or "Unknown"))
    popup.metaText:SetText(PullRecap.HeaderLabel(recap) .. "  --  " .. PullRecap.FormatClock(recap.fight_s))
    if recap.headline and recap.headline ~= "" then
        popup.headlineText:SetText(recap.headline)
        popup.headlineText:Show()
    else
        popup.headlineText:Hide()
    end
    popup.emptyText:Hide()
    popup.selectAllBtn:Show()
    popup.selectNoneBtn:Show()
    local channel = chatChannel()
    popup.postBtn:SetText(channel == "RAID" and "Post to raid" or channel == "PARTY" and "Post to party" or "Print locally")
    popup.postBtn:Show()

    local lineTexts = {}
    for _, line in ipairs(recap.lines or {}) do
        table.insert(lineTexts, line.text)
    end
    if recap.url and recap.url ~= "" then
        table.insert(lineTexts, "Full review: " .. recap.url)
    end

    for _, row in ipairs(popup.rows) do
        row:Hide()
    end
    for i, text in ipairs(lineTexts) do
        local row = popup.rows[i]
        if not row then
            row = buildRow(popup.content)
            popup.rows[i] = row
        end
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 0, -ROW_H * (i - 1))
        row:SetPoint("TOPRIGHT", 0, -ROW_H * (i - 1))
        row.cb:SetChecked(false)
        row.text:SetText(text)
        row.lineText = text
        row:Show()
    end
    setScrollContentHeight(popup.scroll, ROW_H * #lineTexts)
end

--- Opens the window, built on first use.
function UI.ShowPullRecap()
    UI.BuildPullRecap()
    UI.RefreshPullRecap(UI.pullRecap)
    UI.pullRecap:Show()
end

SideQuest.RegisterSlash("recap", function()
    UI.ShowPullRecap()
end, "recap - open the pull recap window")

return UI
