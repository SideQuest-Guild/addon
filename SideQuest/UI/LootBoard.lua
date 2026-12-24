-- Console > Loot. The queue belongs to the opener. Everyone on the council
-- can compare bids and vote; votes never change SQL priority or spend GP.
local SQ, UI, Loot = SideQuest, SideQuest.UI, SideQuest.Loot
if not CreateFrame then return end
local C = UI.Colors
local ROW = 26
local function text(parent, width, color, size, align)
    local fs = UI.MakeFontString(parent, UI.FontBody, size or 12, color, align or "LEFT")
    fs:SetWidth(width)
    fs:SetWordWrap(false)
    return fs
end

local function button(parent, label, width, action, primary)
    local btn = UI.CreateButton(parent, primary and "primary" or "quiet", label, width, 22)
    btn:SetScript("OnClick", action)
    return btn
end

-- Inventory slot IDs, not bag slots. Compare both possible replacements
-- without assuming the player wants to discard the lower-level one.
local slots = {
    INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 },
    INVTYPE_CHEST = { 5 }, INVTYPE_ROBE = { 5 }, INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 },
    INVTYPE_FEET = { 8 }, INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 }, INVTYPE_FINGER = { 11, 12 },
    INVTYPE_TRINKET = { 13, 14 }, INVTYPE_CLOAK = { 15 }, INVTYPE_WEAPON = { 16, 17 },
    INVTYPE_WEAPONMAINHAND = { 16 }, INVTYPE_2HWEAPON = { 16 }, INVTYPE_WEAPONOFFHAND = { 17 },
    INVTYPE_HOLDABLE = { 17 }, INVTYPE_SHIELD = { 17 }, INVTYPE_RANGED = { 18 },
    INVTYPE_RANGEDRIGHT = { 18 }, INVTYPE_THROWN = { 18 }, INVTYPE_RELIC = { 18 },
}

function UI.EquippedItems(equipLoc)
    local ids = {}
    if slots[equipLoc] and GetInventoryItemID then
        for _, slot in ipairs(slots[equipLoc]) do
            local id = SQ.Unsecret(GetInventoryItemID("player", slot))
            if id and id > 0 then ids[#ids + 1] = id end
        end
    end
    return ids
end

function UI.CompareGear(info, equipped)
    if not equipped or not equipped[1] then return "No equipped item reported" end
    local labels = {}
    for i, id in ipairs(equipped) do
        local name, _, _, level = SQ.GetItemInfo(id)
        local delta = info.level and SQ.Unsecret(level) and string.format(" (%+d ilvl)", info.level - level) or ""
        labels[i] = (name or SQ.ItemName(id)) .. delta
    end
    return "Equipped: " .. table.concat(labels, "  /  ")
end

local function buildQueue(chamber, acceptLinks, parseItem, submitOnEnter)
    local page = CreateFrame("Frame", nil, chamber.inner)
    page:SetPoint("TOPLEFT", 0, -48)
    page:SetPoint("BOTTOMRIGHT")
    local box = CreateFrame("EditBox", nil, page, "InputBoxTemplate")
    box:SetAutoFocus(false)
    box:SetSize(226, 22)
    box:SetPoint("TOPLEFT", 14, -12)
    UI.SkinEditBox(box, "Shift-click an item or enter its ID")
    acceptLinks(box)
    page.itemBox = box
    page.add = button(page, "Add item", 90, function()
        if not Loot.CanManage() then return end
        local id = parseItem(box)
        if not id or id <= 0 then
            SQ.Print("Shift-click an item or enter a valid item ID.")
            return
        end
        local link = box:GetText()
        box:SetText("")
        Loot.OpenBid(UI.ParseItemId(link) == id and link:find("item:", 1, true) and link or ("item:" .. id))
    end, true)
    page.add:SetPoint("LEFT", box, "RIGHT", 6, 0)
    submitOnEnter(box, page.add)
    page.clear = button(page, "Clear queue", 100, function() Loot.ClearQueue() end)
    page.clear:SetPoint("TOPRIGHT", -22, -12)
    page.hint = text(page, 550, C.mist)
    page.hint:SetPoint("TOPLEFT", 14, -46)
    page.scroll, page.content = UI.BuildScroll(page, -73)
    page.content:SetWidth(556)
    page.rows = {}
    chamber.queuePage = page
end

local function showQueue(page, bid)
    page.add:SetText(bid and "Add item" or "Start bid")
    page.clear:SetEnabled(#Loot.queue > 0, "No items waiting.")
    page.hint:SetText(bid and ("Bidding now: " .. UI.ResolveItemInfo(bid.itemLink).name .. ". Waiting items open in order.")
        or "Start with one item here or use the loot window to open all drops in order.")
    for i, queued in ipairs(Loot.queue) do
        local row = page.rows[i]
        if not row then
            row = CreateFrame("Frame", nil, page.content)
            row:SetSize(556, ROW)
            row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW)
            row.name = text(row, 450, C.ink, 13)
            row.name:SetPoint("LEFT")
            row.remove = button(row, "Remove", 88, function() Loot.RemoveQueued(i) end)
            row.remove:SetPoint("RIGHT")
            page.rows[i] = row
        end
        local info = UI.ResolveItemInfo(queued.itemLink)
        row.name:SetText(i .. ".   " .. info.name .. "   /   " .. queued.timeout .. "s")
        row:Show()
    end
    for i = #Loot.queue + 1, #page.rows do page.rows[i]:Hide() end
    UI.SetScrollContentHeight(page.scroll, #Loot.queue * ROW)
end

local function compare(chamber, entry)
    local pane = chamber.comparison
    pane:SetShown(entry ~= nil)
    chamber.selected = entry and entry.character
    if not entry then return end
    local who = entry.character
    pane.name:SetText(UI.DisplayName(who) .. "   /   " .. SQ.LootHistory.ResponseWord(entry.response))
    pane.gear:SetText(UI.CompareGear(chamber.info, entry.equipped))
    pane.note:SetText(entry.note and ("Note: " .. entry.note) or "No note")
    -- Reuse the candidate's result as votes arrive; scanning imported sheets
    -- and sorting the entire history on every incoming message is expensive.
    if pane.character ~= who then
        pane.character = who
        local awards = SQ.LootHistory.LootHistoryFor(who)
        local latest = awards[1]
        pane.recent:SetText(latest and ("Last award: " .. latest.item_name .. "  /  " .. latest.gp .. " GP  (" .. #awards .. " on file)")
            or "No awards on file for this character")
    end
end

local function buildComparison(chamber)
    local pane = CreateFrame("Frame", nil, chamber.board)
    pane:SetPoint("BOTTOMLEFT", 14, 12)
    pane:SetPoint("BOTTOMRIGHT", -22, 12)
    pane:SetHeight(105)
    local rule = pane:CreateTexture(nil, "ARTWORK")
    rule:SetPoint("TOPLEFT")
    rule:SetPoint("TOPRIGHT")
    rule:SetHeight(1)
    UI.SetColor(rule, C.stone)
    pane.name = text(pane, 390, C.goldHi, 15)
    pane.name:SetPoint("TOPLEFT", 0, -9)
    pane.gear = text(pane, 546, C.ink, 13)
    pane.gear:SetPoint("TOPLEFT", 0, -35)
    pane.note = text(pane, 546, C.mist, 13)
    pane.note:SetPoint("TOPLEFT", 0, -57)
    pane.recent = text(pane, 430, C.mist)
    pane.recent:SetPoint("TOPLEFT", 0, -80)
    pane.history = button(pane, "Past awards", 106, function() UI.ShowLootHistory(chamber.selected) end)
    pane.history:SetPoint("BOTTOMRIGHT", 0, 1)
    chamber.comparison = pane
end

local columns = {
    -- field, heading, offset, width, alignment
    { "rank", "#", 0, 22 }, { "name", "Candidate", 25, 146 }, { "response", "Bid", 176, 57 },
    { "pr", "PR", 236, 49, "RIGHT" }, { "ep", "EP", 290, 43, "RIGHT" },
    { "gp", "GP", 340, 39, "RIGHT" }, { "votes", "Votes", 385, 40, "RIGHT" },
}
local function cells(parent, header)
    for _, col in ipairs(columns) do
        local cell = text(parent, col[4], header and C.mist2 or (col[1] == "pr" and C.goldHi or C.ink), header and 11 or 13, col[5])
        cell:SetPoint("LEFT", col[3], 0)
        if header then cell:SetText(col[2]) else parent[col[1] .. "Text"] = cell end
    end
end

local function makeBidRow(chamber, index)
    local row = CreateFrame("Button", nil, chamber.content)
    row:SetPoint("TOPLEFT", 0, -(index - 1) * ROW)
    row:SetPoint("TOPRIGHT", 0, -(index - 1) * ROW)
    row:SetHeight(ROW)
    row.highlight = row:CreateTexture(nil, "BACKGROUND")
    row.highlight:SetAllPoints()
    UI.SetColor(row.highlight, C.stone2)
    cells(row)
    row.awardBtn = button(row, "Award", 68, function()
        local bid, entry = row.bid, row.entry
        if not bid or bid ~= Loot.activeBid or bid.owner ~= SQ.NormalizeUnit("player") or not Loot.CanManage() or chamber.councilMode
            or bid.responses[entry.character] ~= entry.response then return end
        local info = UI.ResolveItemInfo(bid.itemLink)
        if not info.gp and (entry.response == "ms" or entry.response == "os") then
            SQ.Print("Can't price this item yet. Wait for item data, or use Council award for a tier token.")
            return
        end
        local id = Loot.AwardLoot({ item_id = UI.ParseItemId(bid.itemLink), item_name = info.name,
            quality = info.quality, inv_type = info.equipLoc }, entry.character, entry.response, bid.sessionId, bid.encounterRowId)
        if id then Loot.CloseBid() end
    end, true)
    row.awardBtn:SetPoint("RIGHT")
    row.voteBtn = button(row, "Vote", 62, function()
        if row.bid == Loot.activeBid and not Loot.Vote(row.entry.character) then
            SQ.Print("Vote not sent. Check officer chat access and try again.")
        end
    end)
    row.voteBtn:SetPoint("RIGHT", row.awardBtn, "LEFT", -4, 0)
    row.note = UI.MakeFontString(row, UI.FontBody, 12, C.mist, "LEFT")
    row.note:SetWordWrap(false)
    row.note:SetPoint("LEFT", 441, 0)
    row.note:SetPoint("RIGHT", row.voteBtn, "LEFT", -6, 0)
    row:SetScript("OnClick", function()
        if row.bid ~= Loot.activeBid then return end
        if chamber.councilMode then
            chamber.councilWinnerBox:SetText(UI.DisplayName(row.entry.character))
        end
        chamber.selected = row.entry.character
        UI.RefreshBidRanking()
    end)
    return row
end

local function updateTime(chamber)
    local bid = chamber.bid
    if not bid then return end
    local left = math.max(0, bid.startedAt + bid.timeout - GetServerTime())
    if chamber.remaining == left then return end
    chamber.remaining = left
    chamber.timer:SetText(left > 0 and (left .. "s remaining") or "Responses closed")
    chamber.respond:SetEnabled(left > 0, "The response window has closed.")
end

function UI.BuildLootBoard(chamber, acceptLinks, parseItem, submitOnEnter)
    local inner = chamber.inner
    chamber.open = button(inner, "Open drops", 102, function()
        if Loot.OpenLootWindow() == 0 then SQ.Print("No new loot. Open the loot window or add an item in Queue.") end
    end, true)
    chamber.open:SetPoint("TOPLEFT", 14, -15)
    chamber.queueBtn = button(inner, "Queue", 86, function()
        chamber.showQueue = not chamber.showQueue
        UI.RefreshBidRanking()
    end)
    chamber.queueBtn:SetPoint("LEFT", chamber.open, "RIGHT", 5, 0)
    chamber.respond = button(inner, "Respond", 78, function()
        local bid = Loot.activeBid
        if bid then UI.ShowBidPopup(bid.itemLink, bid.timeout) end
    end)
    chamber.respond:SetPoint("LEFT", chamber.queueBtn, "RIGHT", 5, 0)
    chamber.close = button(inner, "End bid", 80, function()
        if chamber.bid and chamber.bid == Loot.activeBid and chamber.bid.owner == SQ.NormalizeUnit("player") then
            Loot.CloseBid()
        end
    end)
    chamber.close:SetPoint("LEFT", chamber.respond, "RIGHT", 5, 0)
    chamber.history = button(inner, "Loot history", 110, function() UI.ShowLootHistory() end)
    chamber.history:SetPoint("TOPRIGHT", -22, -15)
    buildQueue(chamber, acceptLinks, parseItem, submitOnEnter)
    local board = CreateFrame("Frame", nil, inner)
    chamber.board = board
    board:SetAllPoints(inner)
    chamber.item = text(board, 350, C.ink, 15)
    chamber.item:SetPoint("TOPLEFT", 57, -50)
    chamber.icon = board:CreateTexture(nil, "ARTWORK")
    chamber.icon:SetSize(30, 30)
    chamber.icon:SetPoint("TOPLEFT", 16, -52)
    chamber.iconRim = board:CreateTexture(nil, "OVERLAY")
    chamber.iconRim:SetTexture(UI.MediaTex .. "IconFrame")
    chamber.iconRim:SetSize(36, 36)
    chamber.iconRim:SetPoint("CENTER", chamber.icon)
    chamber.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    UI.ApplyPlaneSkin("item", chamber.icon, { rim = chamber.iconRim, size = 36 })
    chamber.progress = text(board, 415, C.mist)
    chamber.progress:SetPoint("TOPLEFT", 57, -71)
    chamber.timer = text(board, 145, C.goldHi, 13, "RIGHT")
    chamber.timer:SetPoint("TOPRIGHT", -22, -50)
    chamber.council = button(board, "Council award", 120, function()
        chamber.councilMode = not chamber.councilMode
        if chamber.councilMode then
            chamber.councilItemBox:SetText(tostring(UI.ParseItemId(chamber.bid.itemLink)))
            chamber.councilWinnerBox:SetText(chamber.selected and UI.DisplayName(chamber.selected) or "")
        end
        UI.RefreshBidRanking()
    end)
    chamber.council:SetPoint("TOPRIGHT", -22, -71)
    local header = CreateFrame("Frame", nil, board)
    header:SetSize(430, 16)
    header:SetPoint("TOPLEFT", 14, -96)
    cells(header, true)
    chamber.header = header
    chamber.scroll, chamber.content = UI.BuildScroll(board, -115)
    chamber.scroll:SetPoint("BOTTOMRIGHT", -24, 136)
    chamber.content:SetWidth(730)
    chamber.bidRows = {}
    chamber.noteHeading = text(header, 60, C.mist2, 11)
    chamber.noteHeading:SetPoint("LEFT", 441, 0)
    chamber.scroll:HookScript("OnSizeChanged", function(_, width)
        chamber.content:SetWidth(math.max(580, width))
        chamber.noteHeading:SetShown(width >= 630)
        for _, row in ipairs(chamber.bidRows) do row.note:SetShown(width >= 630) end
    end)
    chamber.noteHeading:SetText("Note")
    chamber.empty = text(chamber.content, 550, C.mist)
    chamber.empty:SetPoint("TOPLEFT", 0, -4)
    buildComparison(chamber)
    local elapsed = 0
    board:SetScript("OnUpdate", function(_, seconds)
        if not chamber.bid then return end
        elapsed = elapsed + seconds
        if elapsed >= 0.25 then
            elapsed = 0
            updateTime(chamber)
        end
    end)
end

local responseNames = { ms = "Main", os = "Off", alt = "Alt", de = "DE" }
function UI.RefreshLootBoard(chamber, bid)
    if chamber.bid ~= bid then
        chamber.selected, chamber.remaining, chamber.comparison.character = nil, nil, nil
        chamber.showQueue, chamber.councilMode = false, false
        chamber.councilKind, chamber.councilSlot = nil, nil
        chamber.councilItemBox:SetText("")
        chamber.councilWinnerBox:SetText("")
        chamber.councilReasonBox:SetText("")
        chamber.scroll:SetVerticalScroll(0)
        chamber.bid = bid
    end
    -- An abandoned remote session can be replaced, never awarded a second time.
    local canOpen = Loot.CanManage()
    local me = SQ.NormalizeUnit("player")
    local owner = canOpen and (not bid or bid.owner == me)
    local queue = canOpen and chamber.showQueue or false
    chamber.queueBtn:SetText(queue and "Back" or ("Queue (" .. #Loot.queue .. ")"))
    chamber.queueBtn:SetSelected(queue)
    chamber.queueBtn:SetEnabled(canOpen, "Only the opener manages the queue.")
    chamber.open:SetEnabled(canOpen, "Another officer is running this bid.")
    chamber.close:SetEnabled(owner and bid ~= nil, "Only the opener can end an active bid.")
    chamber.close:SetText(#Loot.queue > 0 and "Skip to next" or "End bid")
    chamber.queuePage:SetShown(queue)
    chamber.board:SetShown(not queue)
    chamber.form:SetShown(not queue and owner and (not bid or chamber.councilMode))
    if queue then showQueue(chamber.queuePage, bid) end
    if not bid then
        chamber.item:SetText("No active bid")
        chamber.progress:SetText("Open drops from the loot window or start a bid from Queue.")
        chamber.timer:SetText("")
        chamber.icon:Hide()
        chamber.iconRim:Hide()
        chamber.respond:SetEnabled(false, "No bid is open.")
        chamber.header:Hide()
        chamber.council:Hide()
        chamber.scroll:Hide()
        chamber.comparison:Hide()
        return
    end
    updateTime(chamber)
    if queue then return end
    chamber.header:Show()
    chamber.scroll:Show()
    chamber.council:SetShown(owner)
    chamber.council:SetSelected(chamber.councilMode)
    chamber.council:SetText(chamber.councilMode and "Compare bids" or "Council award")
    local info = UI.ResolveItemInfo(bid.itemLink)
    chamber.info = info
    chamber.icon:SetTexture(info.icon)
    chamber.icon:SetShown(info.icon ~= nil)
    local quality = UI.QualityColor[info.quality] or UI.QualityColor[1]
    chamber.iconRim:SetVertexColor(quality[1], quality[2], quality[3])
    chamber.iconRim:Show()
    chamber.item:SetText(info.name)
    local count, passes, votes = 0, 0, {}
    for _, response in pairs(bid.responses) do
        count = count + 1
        if response == "pass" then passes = passes + 1 end
    end
    for _, target in pairs(bid.votes) do votes[target] = (votes[target] or 0) + 1 end
    local total = GetNumGroupMembers()
    local answered = total >= count and total > 0 and (count .. "/" .. total) or tostring(count)
    chamber.progress:SetText((info.slotWord or "Unknown slot") .. "   /   " .. answered .. " answered, " .. passes .. " passed   /   Lead: " .. UI.DisplayName(bid.owner))
    local ranked, selected = Loot.RankedResponses(bid), nil
    local canVote = Loot.CanVote()
    for i, entry in ipairs(ranked) do
        local row = chamber.bidRows[i] or makeBidRow(chamber, i)
        chamber.bidRows[i] = row
        row.bid, row.entry = bid, entry
        row.rankText:SetText(tostring(i))
        row.nameText:SetText(UI.DisplayName(entry.character))
        row.responseText:SetText(responseNames[entry.response])
        row.prText:SetText(string.format("%.3f", entry.pr))
        row.epText:SetText(string.format("%.0f", entry.ep))
        local unpriced = not info.gp and (entry.response == "ms" or entry.response == "os")
        row.gpText:SetText(unpriced and "?" or tostring(SQ.Rules.ComputeGP(info.equipLoc, entry.response)))
        row.votesText:SetText(tostring(votes[entry.character] or 0))
        row.voteBtn:SetEnabled(canVote, "Only officers can vote.")
        row.voteBtn:SetSelected(bid.votes[me] == entry.character)
        row.voteBtn:SetText(bid.votes[me] == entry.character and "Retract" or "Vote")
        row.awardBtn:SetEnabled(owner and not chamber.councilMode, "Only the opener can award. Council awards require a reason below.")
        row.note:SetText(entry.note or "")
        row.note:SetShown(chamber.noteHeading:IsShown())
        row:Show()
        if entry.character == chamber.selected then selected = entry end
    end
    for i = #ranked + 1, #chamber.bidRows do chamber.bidRows[i]:Hide() end
    if not selected and chamber.councilMode and chamber.selected
        and chamber.councilWinnerBox:GetText() == UI.DisplayName(chamber.selected) then
        chamber.councilWinnerBox:SetText("")
    end
    selected = selected or ranked[1]
    for i, entry in ipairs(ranked) do chamber.bidRows[i].highlight:SetShown(selected == entry) end
    chamber.empty:SetText(count > 0 and "No bids yet. All responses so far are passes." or "Waiting for raiders to respond.")
    chamber.empty:SetShown(#ranked == 0)
    UI.SetScrollContentHeight(chamber.scroll, math.max(1, #ranked) * ROW)
    compare(chamber, selected)
    if chamber.councilMode then chamber.comparison:Hide() end
end
