-- Raids > PUG Loot. The leader runs one item at a time. Raiders need only
-- the game's roll command or party/raid chat, not an addon message channel.
local SQ, UI, P, R = SideQuest, SideQuest.UI, SideQuest.PugLoot, SideQuest.PugRoster
if not CreateFrame then return end
local C = UI.Colors
local function label(parent, x, y, width, size, color, align)
    local fs = UI.MakeFontString(parent, UI.FontBody, size or 13, color or C.ink, align or "LEFT")
    fs:SetPoint("TOPLEFT", x, -y)
    fs:SetWidth(width)
    fs:SetWordWrap(false)
    return fs
end

local function button(parent, title, x, y, w, action, primary)
    local b = UI.CreateButton(parent, primary and "primary" or "quiet", title, w, 24)
    b:SetPoint("TOPLEFT", x, -y)
    b:SetScript("OnClick", action)
    return b
end

local function edit(parent, placeholder, x, y, w)
    local box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    box:SetSize(w, 22)
    box:SetPoint("TOPLEFT", x, -y)
    box:SetAutoFocus(false)
    UI.SkinEditBox(box, placeholder)
    return box
end

-- Hovering a button that posts shows its message first. `args` returns what P.Preview needs, starting with the action.
local function previews(b, args)
    UI.PreviewPost(b, function()
        if type(args) == "string" then return P.Preview(args) end
        return P.Preview(args())
    end)
end

local function page(parent, top)
    local frame = CreateFrame("Frame", nil, parent)
    frame:SetPoint("TOPLEFT", 0, -(top or 0))
    frame:SetPoint("BOTTOMRIGHT")
    frame:Hide()
    return frame
end

-- A setting: its button, and beside it what it's for.
local NOTE_X = 290
local function note(parent, y, text)
    local fs = label(parent, NOTE_X, y + 5, 300, 13, C.mist)
    fs:SetPoint("TOPRIGHT", -14, -y - 5)
    fs:SetText(text)
    return fs
end

-- On the Method page a message takes the heading's place. A long one pushes the choices down, never under it.
local function placeSetup(panel)
    local f = panel.setup
    local shown = panel.setup:IsShown() and (panel.error:GetText() or "") ~= ""
    f.title:SetShown(not shown)
    local extra = shown and math.max(0, math.ceil(panel.error:GetStringHeight() or 0) - 16) or 0
    f.body:ClearAllPoints()
    f.body:SetPoint("TOPLEFT", 0, -extra)
    f.body:SetPoint("BOTTOMRIGHT", 0, -extra)
end

local function result(panel, ok, message)
    panel.error:SetText(ok and "" or message)
    placeSetup(panel)
    return ok
end

local function refresh()
    local panel = UI.panels and UI.panels["PUG Loot"]
    if panel and panel:IsShown() and UI.main:IsShown() then UI.RefreshPugLoot() end
end

local function sheetName(sheet)
    return sheet.title or sheet.raid or sheet.code
end

-- A paused run already on this sheet.
local function pausedOnSheet(sheet)
    local saved = P.Saved()
    return sheet and saved and not saved.ended and saved.mode == "sr" and saved.sheet == sheet.code
end

local function buildSetup(panel)
    local f = panel.setup
    f.title = label(f, 14, 12, 480, 18, C.goldHi)
    f.body = page(f)
    f.body:Show()
    f.choices, f.descriptions = {}, {}
    local function choose(mode)
        local saved = P.Saved()
        if mode == "sr" then
            -- Neither path discards the paused run's awards, so neither asks.
            local sheet = SQ.SoftRes.ActiveSheet()
            if not sheet then return UI.ShowTab("Reserves") end
            if pausedOnSheet(sheet) then return result(panel, P.Start(nil, true)) end
            if P.SheetToUse() then return result(panel, P.UseSheet()) end
        end
        if saved and (not saved.ended or (saved.sales and #saved.sales > 0)) and panel.replace ~= mode then
            panel.replace = mode
            panel.error:SetText("")
            return refresh()
        end
        panel.replace = nil
        if result(panel, P.Start(mode)) then panel.drop = nil end
    end
    local y = 37
    for _, mode in ipairs(P.modes) do
        if mode[1] == "gold" and not P.GoldAllowed() then break end
        f.choices[mode[1]] = button(f.body, mode[2], 14, y, 100, function() choose(mode[1]) end)
        local description = label(f.body, 126, y + 4, 463, 13, C.mist)
        description:SetPoint("TOPRIGHT", -14, -y - 4)
        f.descriptions[mode[1]] = description
        y = y + 26
    end
    f.start = button(f.body, "", 14, y + 2, 460, function()
        if SQ.SoftRes.ActiveSheet() then choose("sr") else UI.ShowTab("Reserves") end
    end, true)
    f.start.label:SetWidth(440)
    f.start.label:SetWordWrap(false)
    f.sheet = button(f.body, "Next sheet", 482, y + 2, 106, function()
        local sheets, current = SQ.SoftRes.Sheets(), SQ.SoftRes.ActiveSheet()
        for i, sheet in ipairs(sheets) do
            if sheet == current then SQ.SoftRes.SetActive(sheets[i % #sheets + 1].code); break end
        end
        refresh()
    end)
end

local function rollLabel(run)
    return (run.mode == "dkp" or run.mode == "gold") and "Start bids" or "Start roll"
end

-- A live view of this loot window only. Never infer a slot from a bag link
-- or an item ID: two identical drops can have different candidates.
local lootOpen, dismissed
local resolved = {}
local function showRolls()
    UI.Show()
    if UI.main and UI.main:IsShown() then
        UI.panels["PUG Loot"].view = nil
        UI.ShowTab("PUG Loot")
    end
end

-- Every slot still holding this exact drop, the given one first, so duplicates go out in one roll.
local function matchingSlots(drop)
    local slots = { drop.slot }
    for _, other in ipairs(SQ.Loot.GetLootWindowItems()) do
        local done = resolved[other.slot]
        if other.slot ~= drop.slot and other.link == drop.link and not (done and done.link == other.link) then
            slots[#slots + 1] = other.slot
        end
    end
    return slots
end

local function modeName(mode)
    for _, entry in ipairs(P.modes) do if entry[1] == mode then return entry[2] end end
end

local function reserveText(sheet, id)
    if not sheet then return end
    if SQ.SoftRes.IsHard(sheet, id) then return SQ.SoftRes.HardLabel(sheet, id) end
    local names = {}
    for _, p in ipairs(SQ.SoftRes.Claims(sheet, id)) do
        names[#names + 1] = UI.DisplayName(p.character) .. (p.count > 1 and (" x" .. p.count) or "")
    end
    return #names > 0 and ("SR: " .. table.concat(names, ", ")) or nil
end

-- Everything that hands out loot asks first: the same button again, for the same item and player. The second click of
-- an accidental double click doesn't count.
local asked = {}
local function confirmed(key)
    local at = GetTime()
    if asked.key == key then
        if at - asked.at < 0.4 then return false end
        asked = {}
        return true
    end
    asked = { key = key, at = at }
    SQ.Fire("SQ_PUG_CHANGED")
    return false
end

-- The player picked for a drop, waiting for Confirm: { slot, link, who, at }.
local chosen
local function chosenFor(drop)
    return chosen and chosen.slot == drop.slot and chosen.link == drop.link and chosen.who or nil
end
local function choose(drop, who)
    chosen = who and { slot = drop.slot, link = drop.link, who = who, at = GetTime() } or nil
    asked = {}
    SQ.Fire("SQ_PUG_CHANGED")
end

local function giveKey(row)
    return table.concat({ row.drop.slot, row.drop.link, row.winner or "" }, "|")
end

local function quickAction(row, shortcut)
    local run = P.Run()
    local round = run and run.round
    local drop = row.drop
    if not lootOpen or run ~= row.run or not drop or not row:IsVisible() then return end
    local fail = UI.quickLoot.Say
    fail(nil)
    if SQ.Unsecret(GetLootSlotLink(drop.slot)) ~= drop.link
        or (row.source and SQ.Unsecret(GetLootSourceInfo(drop.slot)) ~= row.source) then
        return fail("Drop changed. Reopen the loot window.")
    end
    -- Alt still starts a roll on a drop with a single reserver, and Alt+Shift gives it to them.
    local action = row.action
    if action == "give" and shortcut then action = shortcut == "award" and "give" or shortcut == "roll" and "roll" or nil end
    if shortcut and shortcut ~= action and not (shortcut == "de" and action == "send") and action ~= "give" then return fail("Use the action shown beside this drop.") end
    if not run then
        if row.action == "resume" then
            local ok, reason = P.Start(nil, true)
            if not ok then fail(reason) end
        elseif row.action == "sheet" then
            local ok, reason = P.UseSheet()
            if not ok then fail(reason) end
        else
            showRolls()
        end
        return
    end
    if action == "review" then return showRolls() end
    if action == "assign" then
        if GetTime() - chosen.at < 0.4 then return end
        local who = chosen.who
        chosen, resolved[drop.slot] = nil, { link = drop.link }
        local ok, message
        if round and round.slot == drop.slot then ok, message = P.Award(who, true, true)
        else ok, message = P.Assign(who, row.id, drop.slot) end
        if not ok then resolved[drop.slot] = nil; fail(message) end
        return
    end
    if round ~= row.round or (round and (round.slot ~= drop.slot or round.link ~= drop.link)) then
        return fail("Finish the current roll first.")
    end
    local ok, message
    if shortcut == "de" and row.action == "send" then action = "send" end
    if (action == "give" or action == "award" or action == "send") and not confirmed(giveKey(row)) then return end
    if action == "roll" then
        ok, message = P.Open(row.id, matchingSlots(drop))
    elseif action == "give" then
        resolved[drop.slot] = { link = drop.link }
        ok, message = P.GiveReserver(row.winner, row.id, drop.slot)
        if not ok then resolved[drop.slot] = nil end
    elseif action == "send" then
        resolved[drop.slot] = { link = drop.link, de = true, sent = true }
        ok, message = P.SendDE(row.winner, row.id, drop.slot)
        if not ok then resolved[drop.slot] = nil end
    elseif row.action == "stop" then
        P.Close()
        return
    elseif row.action == "award" or row.action == "de" then
        -- The round closes before the client clears a given slot. A DE
        -- decision leaves the item in the window for a manual handoff.
        resolved[drop.slot] = { link = drop.link, de = row.action == "de" }
        if row.action == "award" then ok, message = P.Award(row.winner, true)
        else ok, message = P.MarkDE() end
        if not ok then resolved[drop.slot] = nil end
    elseif row.action == "hr" then
        ok, message = P.CallHardReserve(row.id, drop.slot)
        if ok then return end
    else
        return
    end
    if not ok then fail(message) end
end

local ROW_W, ROW_H, ROLL_H, MAX_ROLLS = 418, 52, 22, 5

-- One player under the drop being rolled. Click to pick them for it.
local function rollLine(row, i)
    local line = CreateFrame("Button", nil, row)
    line:SetSize(ROW_W - 48, ROLL_H)
    line:SetPoint("TOPLEFT", 48, -ROW_H - (i - 1) * ROLL_H)
    line.band = line:CreateTexture(nil, "BACKGROUND")
    line.band:SetPoint("TOPLEFT", -6, 0)
    line.band:SetPoint("BOTTOMRIGHT", 6, 0)
    line.band:SetColorTexture(1, 1, 1, 0.08)
    line.band:Hide()
    line.name = label(line, 0, 4, 200, 13)
    line.spec = label(line, 204, 4, 100, 12, C.mist)
    line.score = label(line, 308, 4, 62, 13, C.ink, "RIGHT")
    line:SetScript("OnEnter", function(self)
        self.band:Show()
        if not self.who or not row.assign:IsShown() then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Click to give it to " .. UI.DisplayName(self.who) .. ". You confirm it next.")
        GameTooltip:Show()
    end)
    line:SetScript("OnLeave", function(self) self.band:Hide(); GameTooltip:Hide() end)
    line:SetScript("OnClick", function(self)
        if self.who and row.assign:IsShown() then choose(row.drop, self.who) else showRolls() end
    end)
    row.rolls[i] = line
    return line
end

-- Lists who has rolled on this drop, best first, and returns the height it takes.
local function showRollLines(row, rows)
    local ranked = {}
    for _, data in ipairs(rows or {}) do if data.value then ranked[#ranked + 1] = data end end
    local shown = math.min(#ranked, #ranked > MAX_ROLLS and MAX_ROLLS - 1 or MAX_ROLLS)
    for i = 1, shown do
        local data, line = ranked[i], row.rolls[i] or rollLine(row, i)
        -- Only someone the game lets us hand it to can be picked.
        local candidates = row.round.candidates
        line.who = candidates and candidates[data.character] and data.character or nil
        line.name:SetText(UI.DisplayName(data.character))
        line.name:SetTextColor(unpack(UI.ClassColor[data.class] or C.ink))
        line.spec:SetText(data.reason or data.off and "Off spec" or data.spec or "")
        line.score:SetText(tostring(data.score))
        line.score:SetTextColor(unpack(i == 1 and C.goldHi or C.mist))
        line:Show()
    end
    local lines = shown
    if #ranked > shown then
        lines = shown + 1
        local line = row.rolls[lines] or rollLine(row, lines)
        line.who = nil
        line.name:SetText("+" .. #ranked - shown .. " more")
        line.name:SetTextColor(unpack(C.mist))
        line.spec:SetText("")
        line.score:SetText("")
        line:Show()
    end
    for i = lines + 1, #row.rolls do row.rolls[i]:Hide() end
    return lines > 0 and lines * ROLL_H + 8 or 0
end

local function quickRow(f, index)
    local row = CreateFrame("Button", nil, f.content)
    row:SetSize(ROW_W, ROW_H)
    row.rolls = {}
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(38, 38)
    row.icon:SetPoint("TOPLEFT", 0, -6)
    UI.ApplyPlaneSkin("item", row.icon, { size = 38 })
    row.name = label(row, 48, 6, ROW_W - 48, 14)
    row.detail = label(row, 48, 28, 196, 12, C.mist)
    row.assign = button(row, "Assign…", 250, 23, 66, function(self)
        local drop = row.drop
        if chosenFor(drop) then return choose(drop, nil) end
        local members, rows = R.Members(), {}
        local candidates = R.Eligibility(row.id, drop.slot, members).candidates or {}
        for _, member in ipairs(members) do
            if candidates[member.character] then
                rows[#rows + 1] = { UI.DisplayName(member.character), function() choose(drop, member.character) end }
            end
        end
        UI.ShowMenu(self, rows)
    end)
    row.button = button(row, "Roll", 320, 23, 98, function() quickAction(row) end)
    UI.PreviewPost(row.button, function()
        local action, drop, round = row.action, row.drop, row.round
        if action == "review" then return end
        if action == "assign" then
            if round then return P.Preview("award", chosenFor(drop), true) end
            return P.Preview("assign", drop.link, chosenFor(drop))
        end
        if round and (round.slot ~= drop.slot or round.link ~= drop.link) then return nil, "Finish the current roll first." end
        if action == "roll" then return P.Preview("open", row.id, matchingSlots(drop))
        elseif action == "hr" then return P.Preview("hard", row.id, drop.slot)
        elseif action == "give" then return P.Preview("reserver", drop.link, row.winner)
        elseif action == "send" then return P.Preview("send", drop.link, row.winner)
        elseif action == "award" then return P.Preview("award", row.winner)
        elseif action == "stop" then return P.Preview("close")
        elseif action == "de" then return P.Preview("de") end
    end)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetHyperlink(self.drop.link)
        if P.Run() then
            GameTooltip:AddLine("Alt-click to roll. Alt-Shift-click gives it to the winner. Ctrl-Shift-click sets it aside to disenchant.",
                C.mist[1], C.mist[2], C.mist[3], true)
        end
        GameTooltip:Show()
    end)
    local function leave(self)
        if GameTooltip and GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end
    row:SetScript("OnLeave", leave)
    row:SetScript("OnHide", leave)
    row:SetScript("OnClick", function(self, mouse)
        if mouse == "RightButton" then
            dismissed = true
            f:Hide()
            return
        end
        if _G.IsAltKeyDown() then
            quickAction(self, _G.IsShiftKeyDown() and "award" or "roll")
        elseif _G.IsControlKeyDown() and _G.IsShiftKeyDown() then
            quickAction(self, "de")
        elseif IsModifiedClick("CHATLINK") then
            UI.LinkInChat(self.drop.link)
        else
            _G.SetItemRef("item:" .. self.id, self.drop.link, mouse, self)
        end
    end)
    f.rows[index] = row
    return row
end

-- Greens and blues go to one person: the repair fund, or whoever disenchants. Epics nobody wants have their own.
local function choosePlayer(owner, set, fail)
    local function pick(character)
        local ok, message = set(character)
        if not ok then fail(message) end
    end
    local rows = { { "Nobody", function() pick(nil) end } }
    for _, member in ipairs(R.Members()) do
        rows[#rows + 1] = { UI.DisplayName(member.character), function() pick(member.character) end }
    end
    UI.ShowMenu(owner, rows)
end

-- The two choices, for the loot window and the PUG Loot page. `fail` shows why one didn't work.
local function recipientButtons(f, fail)
    f.cheap = button(f, "", 0, 0, 262, function(self) choosePlayer(self, P.SetCheapTo, fail) end)
    previews(f.cheap, "cheap")
    f.disenchanter = button(f, "", 0, 0, 262, function(self) choosePlayer(self, P.SetDisenchanter, fail) end)
    f.disenchanter:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Who gets drops nobody wants, and items marked for disenchant. Post rules names them.")
        GameTooltip:Show()
    end)
end

local function showRecipients(f, run)
    f.cheap:SetText(run.cheapTo and "Greens & blues to: " .. UI.DisplayName(run.cheapTo) or "Greens & blues to…")
    f.disenchanter:SetText(run.disenchanter and "Disenchanter: " .. UI.DisplayName(run.disenchanter) or "Disenchanter…")
end

-- What the group agrees on for this run, and what Post rules tells them.
local function buildRules(panel)
    local f = panel.rules
    label(f, 14, 56, 100, 13, C.goldHi):SetText("Discord invite")
    f.discord = edit(f, "https://discord.gg/…", 118, 52, 250)
    f.saveDiscord = button(f, "Save", 376, 51, 60, function()
        if result(panel, SQ.SoftRes.SetDiscord(f.discord:GetText())) then
            f.discord:ClearFocus()
            refresh()
        end
    end)
    f.discord:HookScript("OnEnterPressed", function() f.saveDiscord:GetScript("OnClick")() end)
    f.postDiscord = button(f, "Post link", 442, 51, 78, function()
        if P.Discord(P.Run()) then return result(panel, P.PostDiscord()) end
        f.discord:SetFocus()
    end)
    previews(f.postDiscord, "discord")
    f.discordNote = label(f, 530, 56, 176, 12, C.mist)
    f.timer = button(f, "", 14, 87, 262, function()
        local run = P.Run()
        run.seconds = (run.seconds or 30) % 60 + 15
        refresh()
    end)
    f.timerNote = note(f, 87, "How long a roll or bid stays open.")
    recipientButtons(f, function(message) result(panel, false, message) end)
    f.cheap:SetPoint("TOPLEFT", 14, -117)
    f.cheapNote = note(f, 117, "Gets every green and blue, for repairs or disenchanting.")
    f.disenchanter:SetPoint("TOPLEFT", 14, -147)
    f.disenchanterNote = note(f, 147, "Gets what nobody wants, and items marked for disenchant.")
    f.mats = button(f, "", 14, 177, 262, function(self)
        local rows = {}
        for i, choice in ipairs(P.MATS) do rows[i] = { choice[2], function() P.SetMats(choice[1]) end } end
        rows[#rows + 1] = { "Don't say", function() P.SetMats(nil) end }
        UI.ShowMenu(self, rows)
    end)
    f.mats:HookScript("OnEnter", function(self)
        local mats = P.Mats()
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(mats and "Post rules says: " .. mats[3]
            or "Who gets the shards and crystals. Post rules tells the group.")
        GameTooltip:Show()
    end)
    f.matsNote = note(f, 177, "Where the shards and crystals go.")
    -- The methods with points or a priority list have no disenchanter, so these share the room.
    f.special = page(f)
    f.member = edit(f.special, "Full player name", 14, 156, 213)
    f.points = edit(f.special, "Points", 235, 156, 93)
    f.set = button(f.special, "Set points", 336, 155, 128, function()
        if result(panel, P.SetPoints(f.member:GetText(), f.points:GetText())) then
            f.member:ClearFocus(); f.points:ClearFocus()
        end
    end)
    f.priority = page(f)
    local viewport = CreateFrame("ScrollFrame", nil, f.priority)
    viewport:SetSize(345, 24)
    viewport:SetPoint("TOPLEFT", 14, -156)
    f.data = edit(viewport, "Paste TMB / DFT priorities", 0, 0, 345)
    f.data:ClearAllPoints()
    f.data:SetMaxLetters(SQ.PugPriority.MAX_INPUT_LEN + 1)
    f.data:SetMultiLine(true)
    viewport:SetScrollChild(f.data)
    f.data:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    f.import = button(f.priority, "Import", 369, 155, 96, function()
        if result(panel, P.Import(f.data:GetText())) then f.data:SetText(""); f.data:ClearFocus() end
    end, true)
    f.help = label(f, 14, 188, 566, 12, C.mist)
    f.scroll, f.content = UI.BuildScroll(f, -212)
    f.content:SetWidth(568)
    f.entries = {}
end

local WAIT = "Wait for the item to close."

local function listLines(f, lines)
    table.sort(lines)
    for i, text in ipairs(lines) do
        f.entries[i] = f.entries[i] or label(f.content, 0, (i - 1) * 22, 560)
        f.entries[i]:SetText(text)
        f.entries[i]:Show()
    end
    for i = #lines + 1, #f.entries do f.entries[i]:Hide() end
    UI.SetScrollContentHeight(f.scroll, #lines * 22)
end

local function showRules(f, run)
    local saved, own = SideQuestDB.softres.discord, P.Discord(run)
    if not f.discord:HasFocus() then f.discord:SetText(saved or "") end
    f.discordNote:SetText(own ~= saved and "This sheet has its own." or "")
    local rolls, de = not run.sales, P.UsesDisenchanter(run)
    for _, name in ipairs({ "timer", "cheap" }) do
        f[name]:SetShown(rolls)
        f[name .. "Note"]:SetShown(rolls)
        f[name]:SetEnabled(not run.round, WAIT)
    end
    for _, name in ipairs({ "disenchanter", "mats" }) do
        f[name]:SetShown(de)
        f[name .. "Note"]:SetShown(de)
        f[name]:SetEnabled(not run.round, WAIT)
    end
    f.timer:SetText("Timer: " .. (run.seconds or 30) .. "s")
    showRecipients(f, run)
    local mats = P.Mats()
    f.mats:SetText(mats and "DE mats: " .. mats[2]:gsub("^%u", string.lower) or "DE mats…")
    f.special:SetShown(run.mode == "boost" or run.mode == "dkp")
    f.priority:SetShown(run.mode == "prio")
    f.set:SetEnabled(not run.round, WAIT)
    f.import:SetEnabled(not run.round, WAIT)
    local lines = {}
    if run.mode == "dkp" or run.mode == "boost" then
        f.help:SetText(run.mode == "dkp" and "Points left for bids" or "Bonus added to each /roll. A win costs up to 10 bonus points.")
        for _, member in ipairs(SQ.PugRoster.Members()) do
            local pts = run.points[member.character] or (run.mode == "dkp" and 100 or 0)
            lines[#lines + 1] = UI.DisplayName(member.character) .. "  ·  " .. pts .. " points"
        end
    elseif run.mode == "prio" then
        local count = 0
        for _ in pairs(run.priority or {}) do count = count + 1 end
        f.help:SetText(count .. " items loaded. Import replaces the list for this run.")
    else f.help:SetText("") end
    listLines(f, lines)
end

-- How the addon behaves for whoever runs the loot. Nobody else is told about these.
local function buildOptions(panel, acceptLinks, parseItem)
    local f = panel.options
    f.channel = button(f, "", 14, 51, 262, function()
        local run = P.Run()
        run.chatOnly = not run.chatOnly
        refresh()
    end)
    note(f, 51, "Where your rolls are called.")
    f.countdown = button(f, "", 14, 81, 262, function()
        local run = P.Run()
        run.quietCountdown = not run.quietCountdown
        refresh()
    end)
    note(f, 81, "Counts down the end of every roll in chat.")
    f.drops = button(f, "", 14, 111, 262, function()
        local run = P.Run()
        if not run then return end
        run.hideDrops = not run.hideDrops
        dismissed = false
        panel.RefreshLoot()
        refresh()
    end)
    note(f, 111, "The window that lists every drop when you open loot.")
    f.loot = UI.CreateCheckbox(f, 18)
    f.loot:SetPoint("TOPLEFT", 14, -147)
    f.loot:SetScript("OnClick", function(self)
        local run = P.Run()
        if run then run.autoLoot = not not self:GetChecked() end
    end)
    label(f, 39, 147, 525):SetText("Auto loot currency and safe, low-quality drops this run")
    label(f, 14, 181, 560, 13, C.goldHi):SetText("Your own roll   /   When the game asks you to roll on this item, answer for me:")
    f.item = edit(f, "Shift-click item or type ID", 14, 205, 213)
    acceptLinks(f.item)
    f.actions = {}
    for i, action in ipairs({ "Ask", "Pass", "Greed", "Need" }) do
        f.actions[i] = button(f, action, 235 + 80 * (i - 1), 204, 74, function()
            local run, id = P.Run(), parseItem(f.item)
            if not run or not id then return result(panel, false, "Enter an item first.") end
            run.rolls[id] = action ~= "Ask" and action:lower() or nil
            f.item:ClearFocus()
            panel.error:SetText("")
            refresh()
        end)
    end
    label(f, 14, 236, 566, 12, C.mist):SetText("Only answers your own Group Loot pop-ups, and stops when the run ends. Ask brings the pop-up back.")
    f.scroll, f.content = UI.BuildScroll(f, -260)
    f.content:SetWidth(568)
    f.entries = {}
end

local function showOptions(f, run)
    local channel = P.RollChannel(run)
    f.channel:SetText(channel == "RAID_WARNING" and "Raid warning" or channel == "RAID" and "Raid chat" or "Party chat")
    f.countdown:SetText(run.quietCountdown and "Countdown: off" or "Countdown: last 5s")
    f.drops:SetText(run.hideDrops and "Drop list: off" or "Drop list: on")
    local blocked = run.sales and "AH Split has no rolls." or run.round and WAIT or nil
    f.channel:SetEnabled(not blocked and (channel == "RAID_WARNING" or (run.chatOnly and IsInRaid())) or false,
        blocked or "Raid warnings require raid leader or assistant.")
    f.countdown:SetEnabled(not blocked, blocked)
    f.drops:SetEnabled(not run.sales, blocked)
    f.loot:SetChecked(run.autoLoot or false)
    local lines = {}
    for id, action in pairs(run.rolls) do lines[#lines + 1] = SQ.ItemName(id) .. "  (#" .. id .. ")  ·  " .. action end
    if #lines == 0 then lines[1] = "No answers saved. The game will ask you on each drop." end
    listLines(f, lines)
end

local QUICK_W, QUICK_TOP, QUICK_LIST = 460, 74, 340

local function buildQuickLoot()
    local f = UI.CreateChamber(UIParent, "SideQuestQuickLoot")
    UI.quickLoot = f
    f:SetFrameStrata("DIALOG")
    f:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 340, -132)
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f.rows = {}
    f.title = label(f, 18, 17, 190, 17, C.goldHi)
    f.post = button(f, "Post loot", 222, 14, 84, function()
        local ok, reason = SQ.SoftRes.Post(SQ.SoftRes.DropLines(f.drops))
        f.Say(not ok and reason or nil)
    end)
    UI.PreviewPost(f.post, function()
        local channel, reason = SQ.SoftRes.PostChannel()
        if not channel then return nil, reason end
        return channel, SQ.SoftRes.DropLines(f.drops)
    end)
    f.manage = button(f, "Rolls", 312, 14, 64, showRolls)
    button(f, "Hide", 382, 14, 60, function() dismissed = true; f:Hide() end)
    f.sheet = label(f, 18, 46, 320, 12, C.mist)
    f.useSheet = button(f, "Use sheet", 352, 42, 90, function() f.Say(select(2, P.UseSheet())) end, true)
    f.topRule = UI.Hairline(f)
    f.topRule:SetPoint("TOPLEFT", 18, -QUICK_TOP + 2)
    f.topRule:SetPoint("TOPRIGHT", -18, -QUICK_TOP + 2)
    f.scroll, f.content = UI.BuildScroll(f, -QUICK_TOP)
    f.scroll:ClearAllPoints()
    f.scroll:SetPoint("TOPLEFT", 18, -QUICK_TOP)
    f.content:SetWidth(ROW_W)
    -- Why something didn't work. Only there when there's something to say.
    f.hint = UI.MakeFontString(f, UI.FontBody, 12, C.errorC, "LEFT")
    f.hint:SetWidth(QUICK_W - 36)
    f.hint:SetWordWrap(false)
    function f.Say(message)
        if (f.hint:GetText() or "") == (message or "") then return end
        f.hint:SetText(message or "")
        SQ.Fire("SQ_PUG_CHANGED")
    end
    recipientButtons(f, f.Say)
    f.cheap:ClearAllPoints()
    f.cheap:SetPoint("BOTTOMLEFT", 18, 16)
    f.disenchanter:ClearAllPoints()
    f.disenchanter:SetPoint("BOTTOMRIGHT", -18, 16)
    f.bottomRule = UI.Hairline(f)
    f.bottomRule:SetPoint("BOTTOMLEFT", 18, 50)
    f.bottomRule:SetPoint("BOTTOMRIGHT", -18, 50)
    f.giveCheap = button(f, "", 0, 0, QUICK_W - 36, function()
        local run = P.Run()
        local slots = P.CheapSlots()
        if run and run.cheapTo and #slots > 0 and not confirmed("cheap|" .. run.cheapTo .. "|" .. #slots) then return end
        local ok, message = P.GiveCheap()
        f.Say(not ok and message or nil)
    end)
    f.giveCheap:ClearAllPoints()
    f:SetScript("OnUpdate", function(_, elapsed)
        f.tick = (f.tick or 0) + elapsed
        if f.tick < 0.2 then return end
        f.tick = 0
        local run = P.Run()
        local round = run and run.round
        for _, row in ipairs(f.rows) do
            if row:IsShown() and row.action == "stop" and round then
                row.detail:SetText(math.max(0, round.deadline - GetServerTime()) .. "s left")
            end
        end
    end)
    return f
end

local function quickState(row, run, round, sheet)
    local drop = row.drop
    local picked = chosenFor(drop)
    if picked and run then return "assign", "Confirm", "Give to " .. UI.DisplayName(picked) .. "?" end
    local function sendDE()
        local who, index = P.ToDisenchant(row.id, drop.slot)
        if not who or not index then return end
        row.winner = who
        local sure = asked.key == giveKey(row)
        return "send", sure and "Confirm" or "Give to DE", (sure and "Give to " or "Disenchanter: ") .. UI.DisplayName(who) .. (sure and "?" or "")
    end
    if round and round.slot == drop.slot and round.link == drop.link then
        local _, winner, tied = P.Results()
        if not round.closed then
            return "stop", round.auction and "Stop bids" or "Stop roll", math.max(0, round.deadline - GetServerTime()) .. "s left"
        end
        if #round.outside > 0 then return "review", "Review", "Check early or late rolls" end
        if tied then return "review", "Review", "Tie: " .. #tied .. " players" end
        if winner then
            row.winner = winner.character
            if not winner.candidate then
                return "review", "Record…", "Won: " .. UI.DisplayName(winner.character) .. "   " .. winner.score
            end
            local sure = asked.key == giveKey(row)
            return "award", sure and "Confirm" or "Give", (sure and "Give to " or "Won: ") .. UI.DisplayName(winner.character)
                .. (sure and "?" or "   " .. winner.score)
        end
        local action, caption, text = sendDE()
        if action then return action, caption, text end
        if P.CanMarkDE(round) then return "de", "Mark DE", "Unclaimed · manual handoff" end
        return "review", "Review", "No eligible winner"
    end
    local done = resolved[drop.slot]
    if done and done.link == drop.link then
        return nil, done.sent and "Sent to DE" or done.de and "For DE" or "Awarded", done.de and not done.sent and "Hand to your enchanter" or "Check the transfer"
    end
    local detail = _G["ITEM_QUALITY" .. row.info.quality .. "_DESC"] or "Item"
    if row.info.slotWord then detail = detail .. " · " .. row.info.slotWord end
    local reserved = reserveText(sheet, row.id)
    if not run then
        local saved = P.Saved()
        if saved and not saved.ended then
            return "resume", "Resume", reserved or ("Paused · " .. modeName(saved.mode))
        end
        if P.SheetToUse() then return "sheet", "Use sheet", reserved or "No SR · MS > OS" end
        return "setup", "Set up", "Choose a loot method"
    end
    if run.mode == "sr" then
        if not sheet or sheet.code ~= run.sheet then return nil, "Locked", "This run uses another sheet" end
        if SQ.SoftRes.IsHard(sheet, row.id) then
            local action, caption, text = sendDE()
            if action and not round then return action, caption, text end
            return "hr", SQ.SoftRes.Fate(sheet, row.id) == "de" and "Call DE" or "Call HR", reserved
        end
        detail = reserved or "No SR · MS > OS"
    elseif reserved then
        detail = "Not used · " .. reserved
    end
    if round then
        for i, slot in ipairs(round.slots) do
            if i > 1 and round.slot and slot == drop.slot and round.link == drop.link then
                return nil, "Same roll", "Goes to the next best roll"
            end
        end
        local _, winner, tied = P.Results()
        if round.link == drop.link and not round.slot then
            return "review", "See roll", winner and ((round.closed and "Won: " or "Leading: ") .. UI.DisplayName(winner.character) .. "   " .. winner.score)
                or tied and "Tie: " .. #tied .. " players" or round.closed and "Roll closed" or "Rolling now"
        end
        -- With its roll on show above or below, there's nothing to open.
        if round.slot then return nil, nil, "After " .. SQ.ItemName(round.id) end
        return "review", "See roll", (round.closed and "First finish " or "Rolling ") .. SQ.ItemName(round.id)
    end
    local only, index = P.OnlyReserver(row.id, drop.slot)
    if only and index then
        row.winner = only
        local sure = asked.key == giveKey(row)
        return "give", sure and "Confirm" or "Give", (sure and "Give to " or "Only reserver: ") .. UI.DisplayName(only)
            .. (sure and "?" or "")
    end
    local copies = #matchingSlots(drop)
    return "roll", rollLabel(run) .. (copies > 1 and " x" .. copies or ""), detail
end

local function wantsDrops(run)
    if run then return not run.sales and not run.hideDrops end
    if not IsInRaid() or not SQ.PugRoster.CanRunLoot() or SQ.Loot.activeBid then return false end
    local saved = P.Saved()
    return not saved or saved.ended or not (saved.hideDrops or saved.sales)
end

local function raidEpic(drop)
    local quality = _G.GetLootSlotInfo and SQ.Unsecret(select(5, _G.GetLootSlotInfo(drop.slot)))
    return (quality or UI.ResolveItemInfo(drop.link).quality or 0) >= 4
end

local function refreshLoot()
    local run = P.Run()
    local f = UI.quickLoot
    if not lootOpen or dismissed or not wantsDrops(run) then
        if f then f:Hide() end
        return
    end
    local drops = SQ.Loot.GetLootWindowItems()
    local count, y, sheet, listed = 0, 0, SQ.SoftRes.ActiveSheet(), {}
    local giver = run ~= nil and R.MasterLoot()
    for _, drop in ipairs(drops) do
        local id = tonumber(drop.link:match("|Hitem:(%d+)"))
        -- A reload pauses the run. Offer a way back in on raid epics only;
        -- never turn rules back on automatically in a different group.
        if id and (run or raidEpic(drop)) then
            count = count + 1
            f = f or buildQuickLoot()
            local row = f.rows[count] or quickRow(f, count)
            if not row.drop or row.drop.link ~= drop.link or not row.info.icon then
                local info = UI.ResolveItemInfo(drop.link)
                -- A fresh drop can be visible before the item cache fills.
                if _G.GetLootSlotInfo then
                    local icon, name, _, _, quality = _G.GetLootSlotInfo(drop.slot)
                    info.icon = SQ.Unsecret(icon) or info.icon
                    info.name = SQ.Unsecret(name) or info.name
                    info.quality = SQ.Unsecret(quality) or info.quality
                end
                row.info = info
                row.icon:SetTexture(info.icon or 134400)
                row.name:SetText(drop.link:match("|h%[(.-)%]|h") or info.name)
                row.name:SetTextColor(unpack(UI.QualityColor[info.quality] or C.ink))
            end
            row.id, row.run, row.round, row.drop, row.winner = id, run, run and run.round, drop, nil
            row.source = GetLootSourceInfo and SQ.Unsecret(GetLootSourceInfo(drop.slot))
            local action, caption, detail = quickState(row, run, row.round, sheet)
            row.action = action
            row.detail:SetText(detail)
            row.button:SetShown(caption ~= nil)
            row.button:SetText(caption or "")
            row.button:SetEnabled(action ~= nil)
            row.button:SetSelected(action == "assign" or action == "award" or action == "give" or action == "send")
            local mine = row.round and row.round.slot == drop.slot and row.round.link == drop.link
            row.assign:SetShown(action ~= nil and giver and (mine or not row.round))
            row.assign:SetText(action == "assign" and "Cancel" or "Assign…")
            row.detail:SetWidth(row.assign:IsShown() and 196 or caption and 266 or ROW_W - 48)
            row:SetPoint("TOPLEFT", 0, -y)
            y = y + ROW_H + showRollLines(row, mine and P.Results() or nil)
            listed[count] = { link = drop.link, quality = row.info.quality }
            row:Show()
        end
    end
    if not f then return end
    for i = count + 1, #f.rows do f.rows[i]:Hide() end
    if count == 0 then f:Hide(); return end
    f.drops = listed
    local de = run ~= nil and P.UsesDisenchanter(run)
    local cheap = run and run.cheapTo and #P.CheapSlots() or 0
    f.cheap:SetShown(run ~= nil)
    f.disenchanter:SetShown(de)
    f.bottomRule:SetShown(run ~= nil)
    f.giveCheap:SetShown(cheap > 0)
    if run then
        local half = (QUICK_W - 36 - 8) / 2
        f.cheap:SetWidth(de and half or QUICK_W - 36)
        f.disenchanter:SetWidth(half)
        f.cheap:SetText(run.cheapTo and "Greens: " .. UI.DisplayName(run.cheapTo) or "Greens & blues to…")
        f.disenchanter:SetText(run.disenchanter and "DE: " .. UI.DisplayName(run.disenchanter) or "Disenchanter…")
    end
    if cheap > 0 then
        local to = UI.DisplayName(run.cheapTo)
        f.giveCheap:SetText(asked.key == "cheap|" .. run.cheapTo .. "|" .. cheap and "Click again to give them to " .. to
            or "Give " .. cheap .. (cheap == 1 and " green or blue to " or " greens & blues to ") .. to)
    end
    -- From the bottom up: the two choices, then what they'd hand over now, then a problem if there is one.
    local bottom = run and 58 or 12
    f.giveCheap:SetPoint("BOTTOMLEFT", 18, bottom)
    if cheap > 0 then bottom = bottom + 32 end
    f.hint:SetPoint("BOTTOMLEFT", 18, bottom + 2)
    f.hint:SetShown((f.hint:GetText() or "") ~= "")
    if f.hint:IsShown() then bottom = bottom + 22 end
    f.scroll:SetPoint("BOTTOMRIGHT", -24, bottom)
    f:SetSize(QUICK_W, QUICK_TOP + math.min(QUICK_LIST, y) + bottom)
    UI.ApplyWindowScale(f)
    UI.SetScrollContentHeight(f.scroll, y)
    f.title:SetText(count .. (count == 1 and " drop" or " drops"))
    f.manage:SetText(run and "Rolls" or "Method")
    local current = run or P.Saved()
    if current and current.ended then current = nil end
    local using = sheet and current and current.mode == "sr" and current.sheet == sheet.code
    f.sheet:SetText(not sheet and "No sheet selected"
        or using and ("Sheet: " .. sheetName(sheet))
        or current and (modeName(current.mode) .. " run · not using " .. sheetName(sheet))
        or ("Sheet: " .. sheetName(sheet)))
    -- With no run, each row already offers the sheet.
    f.useSheet:SetShown(current ~= nil and P.SheetToUse() ~= nil)
    f:Show()
end

SQ.On("LOOT_OPENED", function()
    lootOpen, dismissed = true, false
    resolved, asked, chosen = {}, {}, nil
    if UI.quickLoot then
        UI.quickLoot.scroll:SetVerticalScroll(0)
        UI.quickLoot.hint:SetText("")
    end
    refreshLoot()
    -- The client can fire LOOT_OPENED before it has populated the item links.
    if (not UI.quickLoot or not UI.quickLoot:IsShown()) and wantsDrops(P.Run()) then
        local window = resolved
        C_Timer.After(0.25, function()
            if lootOpen and resolved == window then refreshLoot() end
        end)
    end
end)
SQ.On("LOOT_CLOSED", function()
    lootOpen, asked, chosen = false, {}, nil
    if UI.quickLoot then UI.quickLoot:Hide() end
end)
SQ.On("LOOT_SLOT_CLEARED", function(slot)
    if slot then resolved[slot] = nil end
    if not P.Run() then refreshLoot() end
end)
SQ.On("SQ_PUG_CHANGED", refreshLoot)
SQ.On("SQ_SOFTRES_CHANGED", refreshLoot)
SQ.On("SQ_SOFTRES_IMPORTED", refreshLoot)
SQ.On("SQ_SOFTRES_ACTIVE_CHANGED", refreshLoot)

local function buildOpenButton(panel, f, parseItem)
    local pending
    local function stopLoading()
        if not pending then return end
        f.open:UnregisterEvent("ITEM_DATA_LOAD_RESULT")
        f.open:SetScript("OnUpdate", nil)
        f.open:SetText(f.OpenLabel(pending.run))
        f.open:Enable()
        pending = nil
    end
    function f.OpenLabel(run)
        return P.HardReserved(parseItem(f.item)) and "Call HR" or rollLabel(run)
    end

    local function selected()
        local drop = panel.drop
        return drop and f.item:GetText() == drop.link and matchingSlots(drop) or nil
    end
    function f.Copies()
        local slots = selected()
        return math.min(panel.copies or slots and #slots or 1, slots and #slots or P.MAX_COPIES), slots
    end
    f.copies = button(f, "x1", 482, 51, 40, function()
        local count, slots = f.Copies()
        panel.copies = count % (slots and #slots or P.MAX_COPIES) + 1
        refresh()
    end)
    f.copies:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Copies in this roll. Each goes to a different player, best roll first.")
        GameTooltip:Show()
    end)

    local function open(id, slots, retry)
        local ok, message, missing
        if P.HardReserved(id) then ok, message, missing = P.CallHardReserve(id, slots and slots[1])
        else ok, message, missing = P.Open(id, slots, (f.Copies())) end
        if missing and not retry and C_Item.RequestLoadItemDataByID then
            pending = { id = missing, run = P.Run(), text = f.item:GetText(), message = message }
            panel.error:SetText("")
            f.open:Disable()
            f.open:SetText("Loading…")
            f.open:RegisterEvent("ITEM_DATA_LOAD_RESULT")
            local remaining = 10
            f.open:SetScript("OnUpdate", function(_, elapsed)
                remaining = remaining - elapsed
                if remaining <= 0 then
                    panel.error:SetText(pending.message)
                    stopLoading()
                end
            end)
            C_Item.RequestLoadItemDataByID(missing)
        elseif result(panel, ok, message) then
            f.item:ClearFocus(); f.item:SetText(""); panel.drop, panel.copies = nil, nil
        end
    end

    f.open = button(f, "Start roll", 370, 51, 106, function()
        open(parseItem(f.item), selected())
    end, true)
    previews(f.open, function() return "open", parseItem(f.item), selected(), (f.Copies()) end)
    f.open:SetScript("OnEvent", function(_, _, id, success)
        local request = pending
        if not request or id ~= request.id then return end
        stopLoading()
        if not f.item:IsVisible() or request.run ~= P.Run() or request.text ~= f.item:GetText() then return end
        if success then open(id, nil, true) else panel.error:SetText(request.message) end
    end)
    f.item:HookScript("OnHide", stopLoading)
    f.item:HookScript("OnTextChanged", function(_, user)
        stopLoading()
        if user then panel.drop, panel.copies = nil, nil; panel.error:SetText("") end
        local hard = P.HardReserved(parseItem(f.item))
        if hard ~= f.hard then f.hard = hard; refresh() end
    end)
end

local COLUMNS = { 14, 166, 252, 358, 446 }

local function buildBoard(panel, acceptLinks, parseItem)
    local f = panel.board
    f.item = edit(f, "Shift-click item, ID or name", 14, 52, 245)
    acceptLinks(f.item)
    buildOpenButton(panel, f, parseItem)
    f.next = button(f, "Pick drop", 267, 51, 95, function()
        local drops = SQ.Loot.GetLootWindowItems()
        if #drops == 0 then return result(panel, false, "Open the loot window or shift-click a bag item.") end
        panel.index = (panel.index or 0) % #drops + 1
        panel.drop = drops[panel.index]
        panel.copies = nil
        f.item:SetText(panel.drop.link)
        panel.error:SetText("")
        refresh()
    end)
    f.cancel = button(f, "Cancel", 482, 51, 90, function()
        if f.pick then f.pick = nil; refresh() else P.Cancel() end
    end)
    UI.PreviewPost(f.cancel, function() if not f.pick then return P.Preview("cancel") end end)
    -- The leader's own call, whatever the rolls say. It asks twice.
    f.force = button(f, "Disenchant", 348, 87, 104, function()
        if not f.confirmDE then f.confirmDE = true; return refresh() end
        result(panel, P.MarkDE(true))
    end)
    previews(f.force, "de")
    f.title = label(f, 14, 54, 275, 16, C.goldHi)
    f.clock = label(f, 293, 54, 69, 14, C.mist, "RIGHT")
    f.useSheet = button(f, "Use sheet", 0, 0, 102, function() result(panel, P.UseSheet()) end, true)
    f.useSheet:ClearAllPoints()
    f.useSheet:SetPoint("TOPRIGHT", -14, -81)
    f.warn = button(f, "Warn again", 460, 87, 112, function() result(panel, P.Warn()) end)
    previews(f.warn, "warn")
    f.close = button(f, "Stop roll", 370, 51, 106, function() P.Close() end)
    previews(f.close, "close")
    f.runoff = button(f, "Roll off tie", 370, 51, 106, function() result(panel, P.Runoff()) end, true)
    previews(f.runoff, "runoff")
    f.de = button(f, "Mark for DE", 370, 51, 106, function() result(panel, P.MarkDE()) end)
    previews(f.de, "de")
    f.status = label(f, 14, 92, 565, 15, C.goldHi)
    f.reason = label(f, 14, 116, 565, 12, C.mist)
    f.record = button(f, "Record win", 370, 51, 106, function() result(panel, P.Award(f.expected, false, f.pick ~= nil)) end, true)
    f.give = button(f, "Give & record", 460, 87, 112, function()
        if f.giveKey and confirmed(f.giveKey) then result(panel, P.Award(f.expected, true, f.pick ~= nil)) end
    end)
    for _, b in ipairs({ f.record, f.give }) do previews(b, function() return "award", f.expected, f.pick ~= nil end) end
    f.headers = {}
    for i, x in ipairs(COLUMNS) do
        f.headers[i] = label(f, x, 147, i == 4 and 76 or 120, 12, C.mist2, i == 4 and "RIGHT" or "LEFT")
    end
    f.scroll, f.content = UI.BuildScroll(f, -169)
    f.content:SetWidth(562)
    f.rows, f.pending = {}, {}
    f.scores = CreateFrame("Frame", nil, f.content)
    f.clockDriver = function(_, elapsed)
        f.tick = (f.tick or 0) + elapsed
        if f.tick < 0.15 then return end
        f.tick = 0
        local run = P.Run()
        local round = run and run.round
        if not round or round.closed then return end
        local left = round.deadline - GetServerTime()
        if left <= 0 then P.Close()
        elseif f.last ~= left then f.clock:SetText(left .. "s"); f.last = left end
    end
end

local function money(copper)
    return string.format("%dg %ds %dc", math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100)
end

local function editSale(f, entry)
    f.selected = entry
    f.item:SetText(entry and tostring(entry.id) or "")
    f.net:SetText(entry and entry.net and money(entry.net) or "")
    f.de:SetChecked(entry and entry.kind == "de" or false)
    f.save:SetText(entry and "Update" or "Add drop")
    f.cancel:SetShown(entry ~= nil)
end

local function buildSales(panel, acceptLinks, parseItem)
    local f = panel.sales
    f.item = edit(f, "Shift-click drop or type ID", 14, 53, 185)
    acceptLinks(f.item)
    f.de = UI.CreateCheckbox(f, 18)
    f.de:SetPoint("TOPLEFT", 208, -55)
    label(f, 231, 55, 70):SetText("DE mats")
    f.net = edit(f, "Net: 12g50s", 302, 53, 101)
    f.save = button(f, "Add drop", 411, 52, 84, function()
        if result(panel, P.SaveSale(parseItem(f.item), f.de:GetChecked() and "de" or "ah", f.net:GetText(), f.selected)) then
            f.item:ClearFocus()
            f.net:ClearFocus()
            editSale(f)
        end
    end, true)
    f.cancel = button(f, "Cancel", 501, 52, 72, function() editSale(f); panel.error:SetText("") end)
    label(f, 14, 84, 580, 12, C.mist):SetText("Leave net blank until paid. For DE, enter the total received for the materials after AH fees.")
    f.balance = label(f, 14, 114, 580, 14, C.goldHi)
    label(f, 14, 147, 204, 12, C.mist2):SetText("Drop")
    label(f, 234, 147, 96, 12, C.mist2):SetText("Sold as")
    label(f, 330, 147, 110, 12, C.mist2):SetText("Net received")
    f.scroll, f.content = UI.BuildScroll(f, -169)
    f.rows = {}
    editSale(f)
end

local function showSales(f, run)
    local total, pending = P.SaleTotal(run)
    f.balance:SetText(money(total) .. " received   /   " .. pending .. " pending   /   " .. #run.finalRoster .. " players")
    for i = 1, #run.sales do
        local entry = run.sales[#run.sales - i + 1]
        local row = f.rows[i]
        if not row then
            local y = (i - 1) * 30
            row = CreateFrame("Frame", nil, f.content)
            row:SetPoint("TOPLEFT", 0, -y)
            row:SetSize(560, 28)
            row.item = label(row, 0, 4, 212)
            row.kind = label(row, 220, 4, 92)
            row.net = label(row, 316, 4, 104)
            row.edit = button(row, "Edit", 424, 0, 58, function()
                editSale(f, row.entry)
                f.net:SetFocus()
            end)
            row.remove = button(row, "Remove", 488, 0, 72, function()
                if not row.confirm then row.confirm = true; row.remove:SetText("Confirm"); return end
                if f.selected == row.entry then editSale(f) end
                P.RemoveSale(row.entry)
            end)
            f.rows[i] = row
        end
        if row.entry ~= entry then row.confirm = nil; row.remove:SetText("Remove") end
        row.entry = entry
        row.item:SetText(SQ.ItemName(entry.id))
        row.kind:SetText(entry.kind == "de" and "DE mats" or "Item")
        row.net:SetText(entry.net and money(entry.net) or "Pending")
        row:Show()
    end
    for i = #run.sales + 1, #f.rows do f.rows[i]:Hide() end
    UI.SetScrollContentHeight(f.scroll, #run.sales * 30)
end

local function drawPending(f, pending, list)
    local count = pending and #pending or 0
    for i = 1, count do
        local roll = pending[i]
        local r = f.pending[i]
        if not r then
            r = CreateFrame("Frame", nil, f.content)
            r:SetPoint("TOPLEFT", 0, -(i - 1) * 28)
            r:SetSize(560, 28)
            r.name = label(r, 0, 4, 149)
            r.class = label(r, 152, 4, 82)
            r.timing = label(r, 238, 4, 102, 13, C.goldHi)
            r.value = label(r, 344, 4, 76, 13, C.goldHi, "RIGHT")
            r.add = button(r, "Add roll", 432, 0, 112, function()
                result(UI.panels["PUG Loot"], P.AddRoll(r.roll))
            end)
            previews(r.add, function() return "add", r.roll end)
            f.pending[i] = r
        end
        local class, reason = nil, "Left group"
        for _, data in ipairs(list) do
            if data.character == roll.character then class, reason = data.class, data.reason; break end
        end
        r.roll = roll
        r.name:SetText(UI.DisplayName(roll.character))
        r.name:SetTextColor(unpack(UI.ClassColor[class] or C.ink))
        r.class:SetText(UI.ClassWord[class] or "Unknown")
        r.timing:SetText(roll.timing)
        r.value:SetText(roll.value .. "/" .. roll.high)
        r.add:SetEnabled(not reason, reason)
        r:Show()
    end
    for i = count + 1, #f.pending do f.pending[i]:Hide() end
    local offset = count * 28
    if f.scoreOffset ~= offset then
        f.scoreOffset = offset
        f.scores:ClearAllPoints()
        f.scores:SetPoint("TOPLEFT", 0, -offset)
        f.scores:SetPoint("TOPRIGHT", 0, -offset)
    end
    return offset
end

-- The loot log's row for a win that still has to be traded over.
local function owedRow(data)
    for _, row in ipairs(SQ.SoftRes.Owed()) do
        if row.id == data.id and row.character == data.character and row.at == data.at then return row end
    end
end

local function timeLeft(row)
    local minutes = math.floor(SQ.SoftRes.TradeLeft(row) / 60)
    return minutes >= 60 and math.floor(minutes / 60) .. "h " .. minutes % 60 .. "m" or minutes .. "m"
end

local function drawRows(f, list, history, winner, split, pending)
    local pickable = not history and not split
    local offset = drawPending(f, pending, list)
    local headers = { "Player", "Class", offset > 0 and "Spec / timing" or "Spec",
        split and "Spent" or history and "Result" or "Score",
        split and "Net trade" or history and "Item" or "Eligibility" }
    for i, text in ipairs(headers) do
        f.headers[i]:SetText(text)
        f.headers[i]:SetShown(#list + offset > 0)
    end
    for i = 1, #list do
        local data = list[history and #list - i + 1 or i]
        local row = f.rows[i]
        if not row then
            local y = (i - 1) * 24
            row = { label(f.scores, 0, y, 149), label(f.scores, 152, y, 82), label(f.scores, 238, y, 102),
                label(f.scores, 344, y, 76, 13, C.ink, "RIGHT"), label(f.scores, 432, y, 128, 12) }
            row[5]:SetPoint("TOPRIGHT", -2, -y)
            local hit = CreateFrame("Button", nil, f.scores)
            hit:SetSize(564, 24)
            hit:SetPoint("TOPLEFT", -4, 4 - y)
            hit.band = hit:CreateTexture(nil, "BACKGROUND")
            hit.band:SetAllPoints()
            hit.band:SetColorTexture(1, 1, 1, 0.1)
            hit:SetScript("OnEnter", function(self) self.band:Show() end)
            hit:SetScript("OnLeave", function(self) self.band:SetShown(f.pick == self.character) end)
            hit:SetScript("OnClick", function(self)
                if self.owed then
                    if confirmed("owed|" .. self.owed.id .. "|" .. self.owed.character .. "|" .. self.owed.at) then
                        SQ.SoftRes.HandedOver(self.owed)
                    end
                    return
                end
                f.pick = f.pick ~= self.character and self.character or nil
                f.confirmDE = nil
                refresh()
            end)
            row.hit = hit
            f.rows[i] = row
        end
        row.hit.character = data.character
        row.hit.owed = history and data.character and not data.de and owedRow(data) or nil
        row.hit:SetShown(pickable or row.hit.owed ~= nil)
        row.hit.band:SetShown(pickable and f.pick == data.character)
        local color = UI.ClassColor[data.class] or C.ink
        row[1]:SetTextColor(unpack(color))
        row[1]:SetText(data.de and "Disenchant" or UI.DisplayName(data.character))
        row[2]:SetText(data.de and "-" or UI.ClassWord[data.class] or "Unknown")
        row[3]:SetText(data.de and "-" or data.spec or R.Spec(data.character) or "Unknown")
        if split then
            local net = data.cut - data.spent * 10000
            row[4]:SetText(data.spent .. "g")
            row[5]:SetText((net >= 0 and "Gets " or "Owes ") .. money(math.abs(net)))
        else
            local score = data.score
            if not history and not data.value then score = "-"
            elseif not history and data.value ~= score then score = data.value .. " / " .. score end
            row[4]:SetText(data.de and "DE" or data.given and "Given" or tostring(score))
            row[5]:SetText(history and SQ.ItemName(data.id) or data.reason or data.detail)
            local owed = row.hit.owed
            if owed then
                local sure = asked.key == "owed|" .. owed.id .. "|" .. owed.character .. "|" .. owed.at
                row[4]:SetText(sure and "Traded?" or timeLeft(owed) .. " left")
            end
        end
        row[4]:SetTextColor(unpack(row.hit.owed and C.goldHi or C.ink))
        row[5]:SetTextColor(unpack(data.reason and C.errorC or (data == winner or data.leading) and C.goldHi or C.mist))
        for _, cell in ipairs(row) do cell:Show() end
    end
    for i = #list + 1, #f.rows do
        f.rows[i].hit:Hide()
        for _, cell in ipairs(f.rows[i]) do cell:Hide() end
    end
    f.scores:SetHeight(math.max(1, #list * 24))
    UI.SetScrollContentHeight(f.scroll, offset + #list * 24)
end

-- Where a page's lines go: the status, the explanation, the column names and the list. A roll has its buttons above them.
local PLACES = {
    ready = { 54, 86, 116, 138 },
    past = { 54, 78, 108, 130 },
    round = { 92, 116, 147, 169 },
}

-- `view` is "roll", or "history" or "pot" for what the run recorded.
local function showBoard(f, run, view)
    local split, history = view == "pot", view ~= "roll"
    local round = not history and run.round
    local rows, winner, tied, winners
    if round then rows, winner, tied, winners = P.Results() end
    local waiting, answered, copiesLeft = 0, 0, nil
    for _, row in ipairs(rows or {}) do
        if row.value or round.passed[row.character] then answered = answered + 1
        elseif not row.reason then waiting = waiting + 1 end
    end
    if winners and round.total > 1 then
        local names = {}
        for i, row in ipairs(winners) do
            row.leading = true
            names[i] = UI.DisplayName(row.character) .. " " .. row.score
        end
        copiesLeft = (round.copies == 1 and "1 copy left" or round.copies .. " copies left")
            .. (#names > 0 and ": " .. table.concat(names, ", ") or "")
            .. (round.closed and (#names > 1 and ". Award them one at a time." or #names == 1 and "" or ". Give it to a player below, or disenchant it.") or "")
    end
    if f.pickRound ~= round then f.pickRound, f.pick, f.confirmDE = round, nil, nil end
    local pick
    for _, row in ipairs(rows or {}) do if row.character == f.pick then pick = row end end
    f.pick = pick and pick.character
    f.expected = f.pick or (winner and winner.character)
    f.item:SetShown(not history and not round)
    f.next:SetShown(not history and not round)
    f.open:SetShown(not history and not round)
    f.copies:SetShown(not history and not round and not f.hard)
    if f.copies:IsShown() then f.copies:SetText("x" .. f.Copies()) end
    if not f.open:IsEventRegistered("ITEM_DATA_LOAD_RESULT") then f.open:SetText(f.OpenLabel(run)) end
    local ready = not history and not round
    local rolling = round and not round.closed or false
    local place = PLACES[history and "past" or round and "round" or "ready"]
    local sheet = SQ.SoftRes.ActiveSheet()
    local unused = ready and P.SheetToUse()
    f.useSheet:SetShown(not not unused)
    f.status:SetPoint("TOPLEFT", 14, -place[1])
    f.reason:SetPoint("TOPLEFT", 14, -place[2])
    f.reason:SetPoint("TOPRIGHT", unused and -126 or -14, -place[2])
    for i, x in ipairs(COLUMNS) do f.headers[i]:SetPoint("TOPLEFT", x, -place[3]) end
    f.scroll:SetPoint("TOPLEFT", 14, -place[4])
    f.status:SetShown(not ready)
    f.warn:SetShown(rolling and not pick)
    if rolling then
        f.close:SetText(round.auction and "Stop bids" or "Stop roll")
        f.clock:SetText(math.max(0, round.deadline - GetServerTime()) .. "s")
    end
    f.cancel:SetShown(not not round)
    f.cancel:SetText(pick and "Back" or "Cancel")
    f.title:SetShown(not not round)
    f.clock:SetShown(round and not round.closed or false)
    f:SetScript("OnUpdate", round and not round.closed and f.clockDriver or nil)
    f.close:SetShown(rolling and not pick)
    f.runoff:SetShown(round and round.closed and tied ~= nil and not pick or false)
    f.de:SetShown(P.CanMarkDE(round) and not pick or false)
    f.record:SetShown(pick ~= nil or (round and round.closed and winner ~= nil) or false)
    f.record:SetText(pick and "Award" or "Record win")
    local give = round and round.slot
    if pick then give = give and round.candidates and round.candidates[pick.character]
    else give = give and round.closed and winner and winner.candidate end
    f.give:SetShown(not not give)
    f.giveKey = give and table.concat({ "board", round.slot, round.link, f.expected }, "|") or nil
    local sure = f.giveKey ~= nil and asked.key == f.giveKey
    f.give:SetText(sure and "Confirm give" or "Give & record")
    f.force:SetShown(round and not pick and not P.CanMarkDE(round) or false)
    f.force:SetText(f.confirmDE and "Confirm DE" or "Disenchant")
    f.status:SetWidth(round and (pick and 438 or 328) or 560)
    f.last = nil
    if split then
        local payouts, share, remainder = P.Settlement(run)
        f.status:SetText(money(share) .. " each   /   " .. remainder .. "c left in the pot")
        f.reason:SetText(run.sales and "Starting roster only. Pending sales are excluded. Pay each player by hand."
            or "Net amounts include winning bids. Only the closing roster receives a share. Trade by hand.")
        drawRows(f, payouts, false, nil, true)
    elseif history or not round then
        local last = run.history[#run.history]
        f.status:SetText(last and ((last.de and "For DE" or "Last win: " .. UI.DisplayName(last.character))
            .. "   /   " .. SQ.ItemName(last.id)) or "No awards yet")
        local owed = SQ.SoftRes.Owed()
        if #owed > 0 then
            f.status:SetText("Still to hand over: " .. #owed .. (#owed == 1 and " item" or " items"))
        end
        f.reason:SetText(#owed > 0 and history and "A trade ticks it off. If you gave it another way, click the row twice. The time is what's left to trade it."
            or history and "These awards do not change guild points."
            or unused and ("This run is not using your sheet, " .. sheetName(unused) .. ". Click Use sheet to roll by reserves.")
            or f.hard and "Hard reserved. Call HR tells the group that nobody rolls on it."
            or run.mode == "sr" and sheet and ("Rolling by reserves on " .. sheetName(sheet) .. ".")
            or "Pick a drop for master loot. Shift-click a bag item for a manual handoff.")
        drawRows(f, run.history, true)
    else
        f.title:SetText(SQ.ItemName(round.id) .. (round.total == 1 and "" or round.copies < round.total and "  " .. round.copies .. " left" or "  x" .. round.copies))
        if pick then f.status:SetText("Give it to " .. UI.DisplayName(pick.character) .. "?")
        elseif winner then
            f.status:SetText((round.closed and "Winner: " or "Leading: ") .. UI.DisplayName(winner.character) .. "   /   " .. winner.score)
        elseif tied then f.status:SetText(#tied .. " tied at " .. tied[1].score .. (round.closed and ". Roll off the tie." or ""))
        elseif #round.outside > 0 then f.status:SetText("No counted rolls. Review early or late rolls.")
        elseif P.CanMarkDE(round) then f.status:SetText("No main or off-spec rolls.")
        else f.status:SetText(round.closed and "No eligible result. Cancel to start another roll." or "Waiting for eligible players") end
        f.reason:SetText(sure and "Click Confirm give to hand it to " .. UI.DisplayName(f.expected) .. "."
            or pick and "Your choice replaces the rolls. Group chat is told, and no points or bids are charged."
            or f.confirmDE and "Click again to set it aside for disenchanting, whatever the rolls say."
            or #round.outside > 0 and "Early and late rolls do not count until you click Add roll. Check them before awarding."
            or copiesLeft
            or rolling and answered > 0 and waiting == 0 and "Everyone who can roll has answered. Stop the roll to award it."
            or P.CanMarkDE(round) and "Mark for DE records the decision. Hand the item to your enchanter yourself."
            or round.missing > 0 and (round.missing .. " listed names unmatched. Check the roster before awarding.")
            or round.closed and "Record win logs the handoff, then trade it yourself. Click another player to give it to them instead."
            or round.auction and "Group chat: !bid followed by a whole number. Highest valid bid wins."
            or run.mode == "sr" and sheet and (reserveText(sheet, round.id) or "No SR on this item. Main /roll beats off /roll 99.")
            or "Only server rolls count. Spec is informational. Unknown is not a disqualification.")
        drawRows(f, rows, false, winner, false, round.outside)
    end
end

-- The same tabs for every method. Pot split is there when the gold is shared out.
local TABS = {
    { "method", "Method", "How this group shares loot." },
    { "roll", "Roll", "Call a roll on a drop and award it." },
    { "rules", "Rules", "The timer, who gets greens and disenchants, points, and the Discord invite." },
    { "history", "History", "Who won what, and what's still to hand over." },
    { "options", "Options", "Where rolls are called, the drop list, and answers to your own loot pop-ups." },
    { "pot", "Pot split", "What everyone gets from the pot." },
}

-- Why a tab can't be opened now, or nil.
local function blockedTab(key, run, data)
    if key == "method" then return end
    if not data then return "Choose a loot method first." end
    if key == "history" then return data.sales and "AH Split has sales instead of wins." or nil end
    if key == "pot" or key == "roll" and data.sales then return end
    return not run and "Start or resume the run first." or nil
end

function UI.BuildPugLoot(body, sectionChamber, acceptLinks, parseItem, fitListWidth)
    local panel = page(body)
    UI.panels["PUG Loot"] = panel
    local chamber = sectionChamber(panel, "SideQuestPugLootChamber")
    local parent = chamber.inner
    panel.strip = UI.CreateTabStrip(panel, chamber, TABS, function(key)
        panel.view = key
        panel.error:SetText("")
        refresh()
    end)
    panel.RefreshLoot = refreshLoot
    panel.setup = page(parent, 58)
    panel.rules, panel.options, panel.board, panel.sales = page(parent, 21), page(parent, 21), page(parent, 21), page(parent, 21)
    panel.post, panel.finish = panel.strip.main, panel.strip.side
    panel.post:SetText("Post rules")
    panel.post:SetScript("OnClick", function() result(panel, P.PostRules()) end)
    previews(panel.post, "rules")
    panel.finish:SetScript("OnClick", function()
        if not P.Run() then return result(panel, P.Start(nil, true)) end
        if not panel.confirm then panel.confirm = true; panel.finish:SetText("Confirm end"); return end
        panel.confirm = nil
        if result(panel, P.End()) then panel.view = nil; refresh() end
    end)
    local function linked(box)
        -- Even the very same item link from a bag is a manual handoff, not the selected loot slot.
        if box == panel.board.item then panel.drop, panel.copies = nil, nil end
        panel.error:SetText("")
    end
    local function acceptPugLinks(box)
        acceptLinks(box, linked)
    end
    buildSetup(panel)
    buildRules(panel)
    buildOptions(panel, acceptPugLinks, parseItem)
    buildBoard(panel, acceptPugLinks, parseItem)
    buildSales(panel, acceptPugLinks, parseItem)
    fitListWidth(panel.sales.scroll, panel.sales.content)
    fitListWidth(panel.board.scroll, panel.board.content)
    panel.error = UI.MakeFontString(parent, UI.FontBody, 12, C.errorC, "LEFT")
    panel.error:SetPoint("BOTTOMLEFT", 14, 5)
    panel.error:SetWidth(565)
    for f, top in pairs({ [panel.rules] = 212, [panel.options] = 260, [panel.board] = 169, [panel.sales] = 169 }) do
        f.scroll:ClearAllPoints()
        f.scroll:SetPoint("TOPLEFT", 14, -top)
        f.scroll:SetPoint("BOTTOMRIGHT", -24, 26)
    end
end

function UI.RefreshPugLoot()
    local panel = UI.panels["PUG Loot"]
    local run, saved, sheet = P.Run(), P.Saved(), SQ.SoftRes.ActiveSheet()
    if panel.run ~= run then
        panel.run, panel.view, panel.replace, panel.drop = run, nil, nil, nil
        panel.board.item:SetText(run and panel.wanted or "")
        if run then panel.wanted = nil end
        editSale(panel.sales)
        panel.rules.data:SetText("")
        panel.error:SetText("")
    end
    local data = run or saved
    local pot = data ~= nil and (data.sales ~= nil or data.mode == "gold")
    if panel.view and (blockedTab(panel.view, run, data) or panel.view == "pot" and not pot) then panel.view = nil end
    local view = panel.view or run and "roll" or "method"
    local sales = view == "roll" and data.sales ~= nil
    panel.setup:SetShown(view == "method")
    panel.rules:SetShown(view == "rules")
    panel.options:SetShown(view == "options")
    panel.sales:SetShown(sales)
    panel.board:SetShown(view == "history" or view == "pot" or view == "roll" and not sales)
    local ready, reason = P.CanLead()

    local strip, meta = panel.strip, ""
    if run and run.mode == "sr" then meta = sheet and sheet.code == run.sheet and sheetName(sheet) or run.sheet
    elseif run and run.mode == "gold" then meta = run.pot .. "g pot"
    elseif not run and saved then meta = saved.ended and "Ended" or "Paused" end
    strip.title:SetText(data and modeName(data.mode) or "PUG loot")
    strip.meta:SetText(meta)
    panel.confirm = nil
    panel.post:SetShown(run ~= nil)
    panel.finish:SetShown(data ~= nil)
    panel.finish:SetText(run and "End run" or saved and saved.ended and "Reopen run" or "Resume run")
    if run then panel.finish:SetEnabled(not run.round, "Cancel or award this drop first.")
    else panel.finish:SetEnabled(ready, reason) end
    strip:Select(view, function(key)
        return key ~= "pot" or pot, key == "roll" and data and data.sales and "Sales" or nil, blockedTab(key, run, data)
    end)

    -- Method's buttons sit far above the footer, so its messages take the heading's place.
    panel.error:ClearAllPoints()
    if view == "method" then panel.error:SetPoint("TOPLEFT", panel.setup, "TOPLEFT", 14, -12)
    else panel.error:SetPoint("BOTTOMLEFT", 14, 5) end
    if view == "method" then
        local f, use = panel.setup, run and P.SheetToUse()
        if not ready then
            panel.replace = nil
            panel.error:SetText("")
        end
        f.title:SetText(not ready and reason or run and "End the run to choose another method." or "How will this group share loot?")
        f.title:SetTextColor(unpack(ready and C.goldHi or C.errorC))
        -- Starting over drops the last run's awards, so the button that was clicked asks first.
        for _, mode in ipairs(P.modes) do
            local choice, asking = f.choices[mode[1]], panel.replace == mode[1]
            if choice then
                choice:SetSelected(run ~= nil and run.mode == mode[1])
                choice:SetEnabled(ready and (not run or mode[1] == "sr" and use ~= nil), reason or "End this run first.")
                choice:SetText(asking and "Confirm" or mode[2])
                f.descriptions[mode[1]]:SetText(asking and "This deletes your last run and its awards." or mode[3])
                f.descriptions[mode[1]]:SetTextColor(unpack(asking and C.errorC or C.mist))
            end
        end
        f.start:SetShown(not run or use ~= nil)
        f.start:SetEnabled(ready or not sheet, reason)
        f.start:SetText(not sheet and "Add a soft-reserve sheet"
            or run and "Switch this run to SoftRes: " .. sheetName(sheet)
            or panel.replace == "sr" and "Confirm: delete the last run and start " .. sheetName(sheet)
            or (pausedOnSheet(sheet) and "Resume SoftRes: " or "Start SoftRes: ") .. sheetName(sheet))
        f.sheet:SetShown(f.start:IsShown())
        f.sheet:SetEnabled(#SQ.SoftRes.Sheets() > 1, "Import another sheet under Reserves, in Sheets.")
        placeSetup(panel)
    elseif view == "rules" then showRules(panel.rules, run)
    elseif view == "options" then showOptions(panel.options, run)
    elseif sales then showSales(panel.sales, data)
    else showBoard(panel.board, data, view) end
end

-- Alt-click a bag item to line it up for a roll. With no run yet, the item waits
-- on the setup page. It never starts the roll: that calls the item to the raid.
local function altClicked(link)
    link = SQ.Unsecret(link)
    if not _G.IsAltKeyDown() or _G.IsShiftKeyDown() or _G.IsControlKeyDown() then return end
    if type(link) ~= "string" or not link:find("|Hitem:", 1, true) or not P.CanLead() then return end
    showRolls()
    local panel = UI.panels and UI.panels["PUG Loot"]
    if not panel or not panel:IsShown() then return end
    local run = P.Run()
    if not run then panel.wanted = link; return end
    if run.sales then return end
    if run.round then return result(panel, false, "Finish the current roll first.") end
    panel.view, panel.drop = nil, nil
    for _, drop in ipairs(lootOpen and SQ.Loot.GetLootWindowItems() or {}) do
        if drop.link == link then panel.drop = drop end
    end
    panel.error:SetText("")
    panel.board.item:SetText(link)
    refresh()
end
if hooksecurefunc and _G.HandleModifiedItemClick then hooksecurefunc("HandleModifiedItemClick", altClicked) end

for _, event in ipairs({ "SQ_PUG_CHANGED", "SQ_PUG_SPEC", "SQ_SOFTRES_IMPORTED", "SQ_SOFTRES_ACTIVE_CHANGED",
    "GROUP_LEFT", "GROUP_ROSTER_UPDATE", "PARTY_LOOT_METHOD_CHANGED", "SQ_BID_CHANGED", "SQ_SOFTRES_CHANGED" }) do
    SQ.On(event, refresh)
end
