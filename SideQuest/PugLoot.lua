-- Pickup raids use server rolls and group chat. Never write to the guild's
-- bidding session, standings, pending awards or sync export.
local SQ, R = SideQuest, SideQuest.PugRoster
local P = {}
SQ.PugLoot = P

P.modes = {
    { "open", "Open roll", "Highest /roll wins." },
    { "msos", "MS > OS", "Main /roll beats off /roll 99. Highest roll wins within each spec. No +1." },
    { "plus", "MS +1", "Main /roll beats off /roll 99. Fewest main wins first, then highest roll." },
    { "sr", "SoftRes", "One /roll per reserve. Unreserved: MS /roll beats OS /roll 99." },
    { "boost", "Boosted", "Roll 1–100 plus your bonus. Winning spends 10 bonus points, down to zero." },
    { "prio", "TMB / DFT", "Use /roll. Priority beats wishlist, then lowest rank, then highest roll." },
    { "dkp", "DKP", "Bid !bid 25 in group chat. Highest bid wins. Default: 100 points each." },
    { "sales", "AH Split", "Sell tradeable drops or disenchant materials on the AH. Split net gold equally." },
    { "gold", "GDKP", "Whole gold bids: !bid 25. Split the pot equally; settle trades by hand." },
}
local modes = {}
for _, mode in ipairs(P.modes) do modes[mode[1]] = mode end
local active
local GRACE = 10
P.MAX_COPIES = 5 -- of an item already in someone's bags; a loot window has as many as it shows
local early = {}
-- A SoftRes run always uses the sheet open in Reserves. A roll in progress keeps the one it started with.
local function follow()
    local sheet = SQ.SoftRes.ActiveSheet()
    if active and active.mode == "sr" and not active.round and sheet and active.sheet ~= sheet.code then
        active.sheet = sheet.code
        SQ.SoftRes.Note(sheet, "Loot run now uses this sheet")
    end
end
local function changed()
    follow()
    SQ.Fire("SQ_PUG_CHANGED")
end
SQ.On("SQ_SOFTRES_IMPORTED", follow)
SQ.On("SQ_SOFTRES_ACTIVE_CHANGED", follow)
local function now() return GetServerTime() end
local function grouped() return IsInGroup() or IsInRaid() end

-- On Forever, NA/EU prohibit gold bids. Don't assume a missing or unknown
-- region permits them. DKP balances are run-local and never cash out.
function P.GoldAllowed()
    local region = GetCurrentRegion and SQ.Unsecret(GetCurrentRegion())
    return region == 2 or region == 4 or region == 5
end

function P.Saved()
    return SideQuestDB and SideQuestDB.pugRuns and SideQuestDB.pugRuns[SQ.NormalizeUnit("player")]
end

function P.Run()
    if active and active == P.Saved() and grouped() then return active end
end

local function canLead()
    if not grouped() then return false, "Join a party or raid first." end
    if not R.CanRunLoot() then return false, "Only the group leader or master looter can run the roll." end
    if SQ.Loot.activeBid then return false, "Close the guild bid first." end
    return true
end
P.CanLead = canLead

-- The sheet's change log also shows when its rolls started and stopped.
local function noteRun(run, text)
    local sheet = SQ.SoftRes.ActiveSheet()
    if sheet and run.sheet == sheet.code then SQ.SoftRes.Note(sheet, text) end
end

function P.Start(mode, resume)
    if P.Run() then return false, "End this run first." end
    early = {}
    local ok, reason = canLead()
    if not ok then return false, reason end
    local owner = SQ.NormalizeUnit("player")
    if not owner then return false, "Waiting for your character name." end
    local saved = P.Saved()
    if resume and saved then mode = saved.mode end
    if not modes[mode] then return false, "Select a loot method." end
    if mode == "gold" and not P.GoldAllowed() then return false, "Gold bidding is unavailable here. Use DKP." end
    if resume then
        if not saved then return false, "No saved run." end
        local reopened = saved.ended
        if reopened and saved.mode == "gold" then saved.finalRoster = nil end
        saved.round, saved.ended = nil, nil
        active = saved
        noteRun(active, reopened and "Loot run reopened" or "Loot run resumed")
    else
        local sheet = SQ.SoftRes.ActiveSheet()
        if mode == "sr" and not sheet then return false, "Start or import a sheet on Reserves first." end
        SideQuestDB.pugRuns = SideQuestDB.pugRuns or {}
        active = { mode = mode, started = now(), wins = {}, points = {}, rolls = {}, history = {}, pot = 0,
            sheet = mode == "sr" and sheet.code or nil }
        if mode == "sales" then
            active.sales = {}
            active.finalRoster = R.Members()
        end
        SideQuestDB.pugRuns[owner] = active
        noteRun(active, "Loot run started")
    end
    changed()
    R.Scan()
    return true
end

-- The active sheet, when the current, paused or next run could use it but
-- does not yet. Bids, sales and priority runs keep their own rules.
local canSwitch = { open = true, msos = true, plus = true, sr = true }
function P.SheetToUse()
    local sheet = SQ.SoftRes.ActiveSheet()
    if not sheet or (#sheet.entries == 0 and not next(sheet.hard_reserves)) then return end
    local running = P.Run()
    local run = running or P.Saved()
    if not run then return sheet end
    if run.ended then return not run.sales and sheet or nil end
    if (running and run.round) or not canSwitch[run.mode] then return end
    if run.mode ~= "sr" or run.sheet ~= sheet.code then return sheet end
end

-- Starts a SoftRes run, or moves the current or paused one onto the active
-- sheet with its awards intact. Never opens a roll.
function P.UseSheet()
    local sheet = P.SheetToUse()
    if not sheet then return false, "This run can't use the sheet." end
    local ok, reason = canLead()
    if not ok then return false, reason end
    if not P.Run() then
        local saved = P.Saved()
        if not saved or saved.ended then return P.Start("sr") end
        ok, reason = P.Start(nil, true)
        if not ok then return false, reason end
    end
    active.mode, active.sheet = "sr", sheet.code
    noteRun(active, "Loot run switched to this sheet")
    changed()
    return true
end

-- AH proceeds can arrive after disband. Keep this roster fixed from the
-- start and count only recorded receipts, never estimates or pending sales.
function P.SaleTotal(run)
    local total, pending = 0, 0
    for _, sale in ipairs(run.sales) do
        if sale.net then total = total + sale.net else pending = pending + 1 end
    end
    return total, pending
end

function P.SaveSale(id, kind, amount, previous)
    local run = P.Saved()
    if not run or run.mode ~= "sales" then return false, "Start AH Split first." end
    if not id or id < 1 or id > 2147483647 or id ~= math.floor(id) then return false, "Enter a drop or its item ID." end
    if kind ~= "ah" and kind ~= "de" then return false, "Choose an item or disenchant sale." end
    if kind == "ah" then
        local _, _, _, _, _, _, _, _, _, _, _, _, _, bind = SQ.GetItemInfo(id)
        if bind == 1 then return false, "Bind on pickup. Sell the disenchant materials instead." end
    end
    local net
    local text = amount:lower():gsub("%s+", "")
    if text ~= "" then
        local units = text:gsub("^%d+g", ""):gsub("^%d+s", ""):gsub("^%d+c", "")
        if units == "" or text:match("^%d+%.?%d*$") then net = SQ.Market.ParsePrice(text) end
        if not net or net <= 0 or net > 99999999999 then return false, "Enter net proceeds like 15g40s, or leave blank for pending." end
    end
    local index = #run.sales + 1
    if previous then
        for i, sale in ipairs(run.sales) do
            if sale == previous then index = i; break end
        end
        if not run.sales[index] then return false, "This entry is no longer in the ledger." end
    end
    run.sales[index] = { id = id, kind = kind, net = net }
    changed()
    return true
end

function P.RemoveSale(entry)
    local run = P.Saved()
    if not run or not run.sales then return end
    for i, sale in ipairs(run.sales) do
        if sale == entry then table.remove(run.sales, i); changed(); return end
    end
end

-- For gold bids include leavers' unpaid bids without granting them a share.
function P.Settlement(run)
    local members = run.finalRoster or R.Members()
    local total = run.sales and P.SaleTotal(run) or run.pot * 10000
    local share = math.floor(total / math.max(1, #members))
    local rows, byName = {}, {}
    local function add(member, cut)
        local row = { character = member.character, class = member.class, spec = member.spec, cut = cut, spent = 0 }
        rows[#rows + 1], byName[member.character] = row, row
        return row
    end
    for _, member in ipairs(members) do add(member, share) end
    for _, award in ipairs(run.history) do
        if not award.de then
            local row = byName[award.character] or add(award, 0)
            row.spent = row.spent + award.score
        end
    end
    return rows, share, total - share * #members
end

function P.End()
    local run = P.Run()
    if not run or run.round then return false, "Close or cancel the current item first." end
    if run.mode == "gold" then run.finalRoster = R.Members() end
    run.ended, run.rolls, run.autoLoot, run.priority = now(), {}, nil, nil
    active = nil
    noteRun(run, "Loot run ended")
    changed()
    return true
end

-- Keep the ledger through /reload but never auto-enable roll rules in another party.
local function pause()
    if not active then return end
    active.round, active = nil, nil
    changed()
end
SQ.On("GROUP_LEFT", pause)
SQ.RegisterGameEvent("GROUP_LEFT")
local function checkAuthority()
    if active and (not grouped() or not R.CanRunLoot()) then pause() elseif P.Run() then changed() end
end
SQ.On("GROUP_ROSTER_UPDATE", checkAuthority)
SQ.On("PARTY_LOOT_METHOD_CHANGED", checkAuthority)
SQ.RegisterGameEvent("PARTY_LOOT_METHOD_CHANGED")
SQ.On("SQ_BID_CHANGED", function() if SQ.Loot.activeBid then pause() end end)

function P.SetPoints(name, value)
    local run = P.Run()
    if not run or run.round or (run.mode ~= "boost" and run.mode ~= "dkp") then return false, "Set points between drops." end
    local member = R.Resolve(R.Members(), name)
    if not member then return false, "Use the player's full group name." end
    value = tonumber(value)
    if not value or value < 0 or value > 999999 or value ~= math.floor(value) then return false, "Enter 0 to 999999 points." end
    run.points[member.character] = value
    changed()
    return true
end

function P.Import(text)
    local run = P.Run()
    if not run or run.mode ~= "prio" or run.round then return false, "Import priorities between drops." end
    local data, reason = SQ.PugPriority.Import(text)
    if not data then return false, reason end
    run.priority = data
    changed()
    return true
end

function P.RollChannel(run)
    if not IsInRaid() then return "PARTY" end
    if run and not run.chatOnly and (SQ.IsGroupLeader()
        or (UnitIsGroupAssistant and SQ.Unsecret(UnitIsGroupAssistant("player")) == true)) then
        return "RAID_WARNING"
    end
    return "RAID"
end

local function announce(message, run)
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    if send and #message <= 255 then
        local channel = P.RollChannel(run)
        local ok, result = pcall(send, message, channel)
        if channel == "RAID_WARNING" and (not ok or result == false) then
            ok, result = pcall(send, message, "RAID")
        end
        if ok and result ~= false then return true end
    end
    SQ.Print("Post in group chat: " .. message)
    return false
end

--- Only main spec / off spec rolls can end with nobody wanting the item. The rest sell it or let anyone roll.
function P.UsesDisenchanter(run) return run.mode == "msos" or run.mode == "plus" or run.mode == "sr" end

--- The Discord invite for this run, if there is one.
function P.Discord(run)
    local sheet = SQ.SoftRes.ActiveSheet()
    return SQ.SoftRes.Discord(run.mode == "sr" and sheet and sheet.code == run.sheet and sheet or nil)
end

function P.PostDiscord()
    local run = P.Run()
    local link = run and P.Discord(run)
    if not link then return false, "Save a Discord invite under Rules first." end
    local ok, reason = canLead()
    if not ok then return false, reason end
    if not announce("Discord: " .. link) then return false, "Could not post. Check chat." end
    return true
end

-- What happens to the materials: the choice, then what the group is told. Kept for the next run.
P.MATS = {
    { "roll", "Rolled off at the end", "DE mats are rolled off at the end." },
    { "split", "Split at the end", "DE mats are split evenly at the end." },
    { "disenchanter", "Disenchanter keeps them", "The disenchanter keeps the DE mats." },
    { "leader", "Raid leader keeps them", "The raid leader keeps the DE mats." },
    { "bank", "Guild bank", "DE mats go to the guild bank." },
}

function P.Mats()
    for _, choice in ipairs(P.MATS) do if choice[1] == SideQuestDB.softres.mats then return choice end end
end

function P.SetMats(key)
    SideQuestDB.softres.mats = key
    changed()
end

-- What Post rules sends. A SoftRes post invites whispers, so with `listen` it's written as if they're on; the second
-- result says they still have to be turned on.
local function rulesLines(run, listen)
    local mode, lines = modes[run.mode], {}
    local message, link, whisper = "Loot rules • " .. mode[2] .. ": " .. mode[3], nil, nil
    if run.sales then
        message = message .. " Starting roster only. No player bids. Pending sales don’t count until paid."
    else
        if run.mode == "sr" then
            local sheet = SQ.SoftRes.ActiveSheet()
            if not sheet or sheet.code ~= run.sheet then return nil, "Select the run's sheet on Reserves." end
            message = message .. " " .. sheet.reserves .. " SR each."
            link = sheet.url
            listen = listen and not SQ.SoftRes.Listening() and not sheet.locked and not SQ.LootReserve.IsOpen()
            whisper = (listen or SQ.SoftRes.Listening()) and "whisper me !sr [item link]" or nil
        elseif run.mode == "prio" then message = message .. " Unlisted items use open rolls." end
        message = message .. " Tied players reroll with /roll."
    end
    if link then message = message .. " Reserves: " .. link end
    local both = whisper and (message .. (link and " or " or " To reserve, ") .. whisper)
    lines[1] = both and #both <= 255 and both or message
    if both and #both > 255 then lines[2] = "To reserve, you can also " .. whisper .. "." end
    local extra = run.mode == "sr" and SQ.SoftRes.RulesText(SQ.SoftRes.ActiveSheet()) or ""
    if run.mode == "sr" then
        for _, line in ipairs(SQ.SoftRes.HardLines(SQ.SoftRes.ActiveSheet())) do lines[#lines + 1] = line end
    end
    if extra ~= "" then lines[#lines + 1] = extra end
    local leftovers = {}
    if run.cheapTo then leftovers[1] = "Greens and blues go to " .. run.cheapTo .. "." end
    if P.UsesDisenchanter(run) then
        if run.disenchanter then leftovers[#leftovers + 1] = "Drops nobody wants go to " .. run.disenchanter .. " for disenchanting." end
        local mats = P.Mats()
        if mats then leftovers[#leftovers + 1] = mats[3] end
    end
    if #leftovers > 0 then lines[#lines + 1] = table.concat(leftovers, " ") end
    local discord = P.Discord(run)
    if discord then lines[#lines + 1] = "Discord: " .. discord end
    return lines, run.mode == "sr" and listen
end

function P.PostRules()
    local run = P.Run()
    if not run then return false, "Start a run first." end
    local ok, reason = canLead()
    if not ok then return false, reason end
    local lines, listen = rulesLines(run, true)
    if not lines then return false, listen end
    if listen then
        -- Each request still waits for the leader's yes.
        local on, said = SQ.SoftRes.SetListening(true)
        if on then SQ.Print(said) else lines = rulesLines(run) end
    end
    for _, line in ipairs(lines) do announce(line) end
    return true
end

local function cheapText(run, character)
    local sheet = SQ.SoftRes.ActiveSheet()
    local on, de = nil, nil
    if run.mode == "sr" and sheet and sheet.code == run.sheet then on, de = SQ.SoftRes.KindOn(sheet, "cheap") end
    return "Greens and blues go to " .. character .. (on and SQ.SoftRes.Why(sheet, de and "de" or "hr", "cheap") or "") .. "."
end

--- Who gets the greens and blues, for repairs or disenchanting. Tells the group once. Empty clears it.
function P.SetCheapTo(character)
    local run = P.Run()
    if not run then return false, "Start a run first." end
    local member = character and R.Resolve(R.Members(), character)
    if character and not member then return false, "Pick someone in your group." end
    if not member then run.cheapTo = nil
    elseif run.cheapTo ~= member.character then
        run.cheapTo = member.character
        announce(cheapText(run, member.character))
    end
    changed()
    return true
end

--- Loot slots holding greens and blues nobody has a claim on, highest slot first so earlier slots don't move.
function P.CheapSlots()
    local run, sheet, slots = P.Run(), SQ.SoftRes.ActiveSheet(), {}
    if not run then return slots end
    if run.mode ~= "sr" or not sheet or sheet.code ~= run.sheet then sheet = nil end
    local drops = SQ.Loot.GetLootWindowItems()
    -- Greens and blues kept for the group, or set for disenchant, are the very ones to hand over.
    local function claimed(id)
        if not sheet then return false end
        if #SQ.SoftRes.Claims(sheet, id) > 0 then return true end
        local fate, key = SQ.SoftRes.Fate(sheet, id)
        return fate == "hr" and key ~= "cheap"
    end
    for i = #drops, 1, -1 do
        local drop = drops[i]
        local link = SQ.Unsecret(drop.link)
        local id = link and tonumber(link:match("|Hitem:(%d+)"))
        local quality = id and (_G.GetLootSlotInfo and SQ.Unsecret(select(5, _G.GetLootSlotInfo(drop.slot)))
            or select(3, SQ.GetItemInfo(link)))
        local rolling = run.round and run.round.id == id
        if (quality == 2 or quality == 3) and not rolling
            and not claimed(id) then
            slots[#slots + 1] = { slot = drop.slot, id = id, link = link }
        end
    end
    return slots
end

--- Hands every unclaimed green and blue in the open loot window to the chosen player.
function P.GiveCheap()
    local run = P.Run()
    if not run or not run.cheapTo then return false, "Choose who gets the greens and blues first." end
    if not R.MasterLoot() then return false, "Needs master loot with you as the looter." end
    local members, given, slots = R.Members(), 0, P.CheapSlots()
    if #slots == 0 then return false, "No unclaimed greens or blues here." end
    for _, drop in ipairs(slots) do
        local check = R.Eligibility(drop.id, drop.slot, members)
        local index = check.candidates and check.candidates[run.cheapTo]
        if index and SQ.Loot.GiveMasterLoot(drop.slot, index) then given = given + 1 end
    end
    changed()
    if given == 0 then return false, run.cheapTo .. " can't be given this loot. Check that they're close enough." end
    return true, "Sent " .. given .. (given == 1 and " item" or " items") .. " to " .. run.cheapTo .. "."
        .. (given < #slots and " " .. #slots - given .. " could not be given." or "")
end

-- Only the client can supply a link safe to send to the group, never the edit
-- box text or a placeholder. A third result is an item ID to load and retry.
local function safeLink(id, slot)
    if not id or id < 1 or id > 2147483647 or id ~= math.floor(id) then return nil, "Shift-click an item or enter its ID." end
    if slot then
        local link = SQ.Unsecret(GetLootSlotLink(slot))
        if not link or tonumber(link:match("|Hitem:(%d+)")) ~= id then return nil, "The drop changed. Pick it again." end
        return link
    end
    local _, cached = SQ.GetItemInfo(id)
    local link = SQ.Unsecret(cached)
    if not link then
        if C_Item.DoesItemExistByID and not C_Item.DoesItemExistByID(id) then
            return nil, "No item with ID " .. id .. ". Use ItemID, not IconID, or Shift-click the item."
        end
        -- The UI can request this item and retry once, before the clock starts.
        return nil, "Couldn't load item " .. id .. ". Check the ID or Shift-click the item.", id
    end
    if tonumber(link:match("|Hitem:(%d+)")) ~= id then return nil, "No matching item link. Shift-click the item." end
    return link
end

function P.HardReserved(id)
    local run, sheet = P.Run(), SQ.SoftRes.ActiveSheet()
    return id and run and run.mode == "sr" and sheet and sheet.code == run.sheet and SQ.SoftRes.IsHard(sheet, id) or false
end

local function hardText(link, id)
    local sheet = SQ.SoftRes.ActiveSheet()
    local fate = SQ.SoftRes.Fate(sheet, id)
    return link .. (fate == "de" and " is for disenchant" or " is hard reserved") .. SQ.SoftRes.WhyItem(sheet, id) .. ". No rolls on this one."
end

--- Tells the group a drop is hard reserved, so nobody waits for a roll.
function P.CallHardReserve(id, slot)
    local ok, reason = canLead()
    if not ok then return false, reason end
    if not P.HardReserved(id) then return false, "This item is not hard reserved." end
    local link, message, missing = safeLink(id, slot)
    if not link then return false, message, missing end
    if not announce(hardText(link, id), P.Run()) then
        return false, "Could not send the call. Check chat."
    end
    return true
end

local function sheetRules(round, run, members)
    if run.mode == "sr" then
        local sheet = SQ.SoftRes.ActiveSheet()
        if not sheet or sheet.code ~= run.sheet then return false, "Select the run's sheet on Reserves: " .. run.sheet end
        if SQ.SoftRes.IsHard(sheet, round.id) then return false, "Hard reserved. Do not roll this item." end
        local aliases = SideQuestDB.softres.aliases[sheet.code] or {}
        for _, entry in ipairs(SQ.SoftRes.Claims(sheet, round.id)) do
            round.restricted = true
            local member = R.Resolve(members, aliases[entry.character:lower()] or entry.character)
            if member then
                round.rules[member.character] = { count = sheet.allow_double and entry.count or 1 }
            else
                round.missing = round.missing + 1
            end
        end
    elseif run.mode == "prio" then
        if not run.priority then return false, "Import the priority list first." end
        for _, entry in ipairs(run.priority[round.id] or {}) do
            round.restricted = true
            local member = R.Resolve(members, entry.character)
            if member then
                local tier = entry.kind == "priority" and 1 or 2
                local old = round.rules[member.character]
                if not old or tier < old.tier or (tier == old.tier and entry.rank < old.rank) then
                    round.rules[member.character] = { tier = tier, rank = entry.rank }
                end
            else
                round.missing = round.missing + 1
            end
        end
    end
    if round.restricted and not next(round.rules) then return false, "No listed player matched. Check the roster and names." end
    return true
end

-- RollWatch reads this call on every raider's client. Change both together.
local function callText(round, left)
    local several = round.copies > 1 and (" x" .. round.copies .. " (top " .. round.copies .. " win)") or ""
    local message = round.link .. several .. " · " .. round.instruction .. " (" .. left .. "s)"
    if #message > 255 then
        local brief = round.runoff and "Tied players: /roll again" or round.instruction
        message = SQ.ItemName(round.id):gsub("[|%c]", "") .. several .. " · " .. brief .. " (" .. left .. "s)"
    end
    return message
end

function P.Warn()
    local run = P.Run()
    local round = run and run.round
    local ok, reason = canLead()
    if not ok then return false, reason end
    local left = round and round.deadline - now()
    if not left or left <= 0 or round.closed then return false, "Start a roll first." end
    if not announce(callText(round, left), run) then return false, "Could not send the call. Check chat." end
    return true
end

local function rollLimit(round, key)
    if round.runoff then return round.runoff[key] and 1 or 0 end
    local rule = round.rules[key]
    if round.restricted and not rule then return 0 end
    return rule and rule.count or 1
end

-- Keep these separate from the score until the loot lead admits them. Limit
-- repeats in arrival order, so rerolling can't create a menu of better scores.
local function queueRoll(round, roll, timing, seconds)
    if roll.high == 99 and (not round.msos or round.runoff) then return end
    local key = roll.character
    local left = rollLimit(round, key) - (round.rolls[key] and round.rolls[key].count or 0)
    for _, pending in ipairs(round.outside) do
        if pending.character == key then left = left - 1 end
    end
    if left <= 0 then return end
    roll.timing = seconds .. "s " .. timing
    round.outside[#round.outside + 1] = roll
    return true
end

local function startWindow(round, instruction)
    local run = P.Run()
    local duration = run.seconds or 30
    local started = now()
    -- The server clock only has whole seconds and timers run a little late, so the calls go by the game's own clock.
    local ends = GetTime() + duration
    round.deadline, round.instruction = started + duration, instruction
    round.closedAt, round.outside = nil, {}
    if not round.auction and not round.runoff then
        for _, roll in ipairs(early) do
            local age = started - roll.at
            if age <= GRACE then queueRoll(round, roll, "early", age) end
        end
    end
    early = {}
    -- A runoff can reuse both the round and the same second as the original.
    round.window = (round.window or 0) + 1
    local window = round.window
    local function current()
        return P.Run() == run and run.round == round and round.window == window and not round.closed
    end
    if not run.quietCountdown then
        for seconds = 5, 1, -1 do
            C_Timer.After(duration - seconds, function()
                local left = ends - GetTime()
                if current() and left < seconds + 0.5 and left > seconds - 1 and canLead() then
                    announce(seconds .. (round.auction and "s to bid" or "s to roll"))
                end
            end)
        end
    end
    C_Timer.After(duration, function()
        if current() and GetTime() > ends - 0.5 then P.Close() end
    end)
    P.Warn()
    if not round.auction then
        local players, reserved = {}, round.restricted and not round.runoff
        for _, member in ipairs(R.Members()) do
            local key = member.character
            for _ = 1, round.won[key] and 0 or rollLimit(round, key) do players[#players + 1] = key end
        end
        SQ.LootReserve.CallRoll({ id = round.id, players = players, reserved = reserved and run.mode == "sr", seconds = duration,
            stages = round.msos and not round.runoff and { "Main Spec", "Off Spec" } or nil })
    end
    changed()
end

-- The round a roll on this item would start with, and its instruction. Or nil, why not, and an item ID to load.
local function newRound(id, slots, copies)
    if type(slots) ~= "table" then slots = { slots } end
    local slot = slots[1]
    local run = P.Run()
    if not run or run.round then return nil, "Start a run and finish the previous item first." end
    if run.sales then return nil, "AH Split records sales, not bids or rolls." end
    local ok, reason = canLead()
    if not ok then return nil, reason end
    local link, message, missing = safeLink(id, slot)
    if not link then return nil, message, missing end
    copies = math.max(1, math.min(copies or #slots, slot and #slots or P.MAX_COPIES))
    for i = copies + 1, #slots do slots[i] = nil end
    local round = { id = id, slot = slot, slots = slots, copies = copies, total = copies, won = {}, passed = {}, source = slot and GetLootSourceInfo and SQ.Unsecret(GetLootSourceInfo(slot)),
        link = link, rules = {}, rolls = {}, missing = 0,
        auction = run.mode == "dkp" or run.mode == "gold" }
    local members = R.Members()
    ok, reason = sheetRules(round, run, members)
    if not ok then return nil, reason end
    round.msos = run.mode == "msos" or run.mode == "plus" or (run.mode == "sr" and not round.restricted)
    if slot then round.candidates = R.Eligibility(id, slot, members).candidates end
    local instruction = modes[run.mode][2] .. ": /roll"
    if round.msos then
        instruction = (run.mode == "sr" and "No SR: MS > OS" or modes[run.mode][2]) .. ": /roll main, /roll 99 off"
    elseif run.mode == "boost" then instruction = "Boosted: /roll + bonus, winner spends 10 bonus"
    elseif round.auction then instruction = modes[run.mode][2] .. ": type !bid <amount> in group chat"
    elseif run.mode == "sr" or run.mode == "prio" then
        if not round.restricted then instruction = "Unlisted: open /roll"
        elseif run.mode == "sr" then
            instruction = "Reservers only: /roll once per reserve"
            if SideQuestDB.softres.rollNames ~= false then
                local names = {}
                for name, rule in pairs(round.rules) do
                    names[#names + 1] = name .. (rule.count > 1 and (" x" .. rule.count) or "")
                end
                table.sort(names)
                local list = table.concat(names, ", ")
                if #link + #instruction + #list < (copies > 1 and 218 or 236) then instruction = instruction .. " - " .. list end
            end
        else instruction = "Listed players: /roll, priority then wishlist" end
    end
    return round, instruction
end

--- Opens a roll. `slots` is the loot slot, or every slot holding another copy of the same drop: each copy goes to a
--- different player, best roll first. `copies` sets the number for items already in someone's bags.
function P.Open(id, slots, copies)
    local round, instruction, missing = newRound(id, slots, copies)
    if not round then return false, instruction, missing end
    P.Run().round = round
    startWindow(round, instruction)
    R.Scan()
    return true
end

-- Everyone who may still roll has used all of theirs or passed. Only when that's a known few: reservers, or a tie.
local function allAnswered(round)
    if round.auction or not (round.restricted or round.runoff) or not (next(round.rolls) or next(round.passed)) then return false end
    for _, member in ipairs(R.Members()) do
        local key = member.character
        if member.online and not round.won[key] and not round.passed[key]
            and (round.rolls[key] and round.rolls[key].count or 0) < rollLimit(round, key) then
            return false
        end
    end
    return true
end

local function passed(round, key)
    if not round or round.closed or round.rolls[key] then return end
    round.passed[key] = true
    if allAnswered(round) then P.Close() else changed() end
end

local function countRoll(round, key, value, high)
    local entry = round.rolls[key]
    if entry then
        if entry.count >= rollLimit(round, key) then return false end
        entry.count = entry.count + 1
        entry.value = math.max(entry.value, value)
    else
        round.rolls[key] = { value = value, count = 1, off = high == 99 }
    end
    round.passed[key] = nil
    -- A valid on-time roll takes a slot ahead of pending exceptions.
    local remaining = rollLimit(round, key) - round.rolls[key].count
    for i, pending in ipairs(round.outside) do
        if pending.character == key then
            if remaining <= 0 then
                table.remove(round.outside, i)
                break
            end
            remaining = remaining - 1
        end
    end
    if not round.closed and allAnswered(round) then P.Close() else changed() end
    return true
end

local function receive(name, value, high, auction)
    local run = P.Run()
    if not run or not value or not high or value < 1 or value > high or not canLead() then return end
    local round, at = run.round, now()
    if not auction and high ~= 100 and high ~= 99 then return end
    if round and round.auction ~= auction then return end
    local member = R.Resolve(R.Members(), name)
    if not member then return end
    local key = member.character
    if not round then
        if auction or run.sales or run.mode == "dkp" or run.mode == "gold" then return end
        local copies = 0
        for i = #early, 1, -1 do
            if at - early[i].at > GRACE then table.remove(early, i)
            elseif early[i].character == key and early[i].high == high then copies = copies + 1 end
        end
        if copies < (run.mode == "sr" and 4 or 1) then
            early[#early + 1] = { character = key, value = value, high = high, at = at }
        end
        return
    end
    if not auction and high == 99 and (not round.msos or round.runoff) then return end
    local late = at - (round.closedAt or round.deadline)
    if late >= 0 then
        if not auction and late <= GRACE and queueRoll(round, { character = key, value = value, high = high }, "late", late) then
            changed()
        end
        return
    end
    if not auction then return countRoll(round, key, value, high) end
    if run.mode == "dkp" and value > (run.points[key] or 100) then
        SQ.Print(key .. ": bid exceeds remaining DKP.")
        return
    end
    local entry = round.rolls[key]
    if entry and value <= entry.value then return end
    round.rolls[key] = { value = value, count = 1, off = false }
    changed()
end

-- Match only the client's localized, server-generated roll result. Positional
-- format arguments may reorder the four fields (name, value, low, high).
local function rollPattern(format)
    local parts, order, pos, field = {}, {}, 1, 0
    while true do
        local a, b, index, kind = format:find("%%(%d*)%$?([sd])", pos)
        local literal = format:sub(pos, a and a - 1 or -1)
        parts[#parts + 1] = literal:gsub("(%W)", "%%%1")
        if not a then break end
        field = field + 1
        order[tonumber(index) or field] = field
        parts[#parts + 1] = kind == "s" and "(.+)" or "(%d+)"
        pos = b + 1
    end
    return "^" .. table.concat(parts) .. "$", order
end
local pattern, order = rollPattern(RANDOM_ROLL_RESULT or "%s rolls %d (%d-%d)")

--- Name, value and top of a server roll that starts at 1, or nil for any other message.
function P.ParseRoll(message)
    local fields = { message:match(pattern) }
    if tonumber(fields[order[3]]) == 1 then
        return fields[order[1]], tonumber(fields[order[2]]), tonumber(fields[order[4]])
    end
end
SQ.On("CHAT_MSG_SYSTEM", function(message)
    if not active or (active.round and active.round.auction) or not SQ.Unsecret(message) then return end
    local name, value, high = P.ParseRoll(message)
    if name then receive(name, value, high, false) end
end)
-- A pass can't come from a server roll, so it is only a courtesy to the loot lead and never decides anything.
SQ.On("SQ_COMM_MESSAGE", function(kind, payload, sender)
    local round = kind == "PUG_PASS" and active and active.round
    if not round or round.closed or tonumber(payload) ~= round.id then return end
    local member = R.Resolve(R.Members(), sender)
    if member then passed(round, member.character) end
end)
SQ.On("SQ_LR_PASS", function(character, id)
    local round = active and active.round
    if round and round.id == id then passed(round, character) end
end)
SQ.RegisterGameEvent("CHAT_MSG_SYSTEM")
for _, event in ipairs({ "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER" }) do
    SQ.RegisterGameEvent(event)
    SQ.On(event, function(message, sender)
        if not active or not active.round or not active.round.auction or not SQ.Unsecret(message) or not SQ.Unsecret(sender) then return end
        local value = message:match("^!bid%s+(%d+)%s*$")
        if value then receive(sender, tonumber(value), 999999, true) end
    end)
end

local function better(a, b)
    if a.tier ~= b.tier then return a.tier < b.tier end
    if a.rank ~= b.rank then return a.rank < b.rank end
    return a.score > b.score
end

local function classify(run, round, member, entry, check)
    local key, mode = member.character, run.mode
    local rule = round.rules[key]
    local row = { character = key, class = member.class, spec = member.spec, tier = 1, rank = 0,
        score = entry and entry.value or 0, value = entry and entry.value, detail = "Eligible" }
    if round.runoff and not round.won[key] then
        if not round.runoff[key] then row.reason = "Not tied" end
        row.detail = "Runoff"
    elseif round.won[key] then row.reason = "Won a copy"
    elseif round.restricted and not rule then
        row.reason = mode == "sr" and "Not reserved" or "Not listed"
    elseif mode == "sr" and rule then
        row.detail = string.format("Reserved %d/%d", entry and entry.count or 0, rule.count)
    elseif mode == "prio" and rule then
        row.tier, row.rank = rule.tier, rule.rank
        row.detail = (rule.tier == 1 and "Priority " or "Wishlist ") .. rule.rank
    elseif round.msos then
        row.off = entry and entry.off
        row.tier = row.off and 2 or 1
        if mode == "plus" and not row.off then row.rank = run.wins[key] or 0 end
        row.detail = row.off and "Off spec" or mode == "plus" and "Main +" .. row.rank or entry and "Main spec" or "Eligible"
    elseif mode == "boost" then
        local bonus = run.points[key] or 0
        row.score = row.score + bonus
        row.detail = "Bonus +" .. bonus
    elseif mode == "dkp" then
        row.detail = (run.points[key] or 100) .. " DKP left"
    elseif mode == "gold" then row.detail = "Gold bid" end
    if not row.reason and round.passed[key] then row.detail = "Passed" end
    if not row.reason then row.reason, row.candidate = R.Check(member, check) end
    if round.runoff and (mode == "dkp" or mode == "gold") then
        row.detail = "Tied bid: " .. round.runoffScore
    end
    return row
end

-- Recheck the live roster and master-loot list even after closing. A stale
-- winner must never redirect an award when someone leaves or a slot moves.
-- Returns every player's row, then the next winner, or the players tied for
-- more places than there are copies. The fourth value lists all winners so far
-- decided, one per copy left.
function P.Results()
    local run = P.Run()
    local round = run and run.round
    local rows, entries, winners = {}, {}, {}
    if not round then return rows end
    local members = R.Members()
    local check = R.Eligibility(round.id, round.slot, members)
    if round.slot then
        if check.candidates then round.candidates = check.candidates end
    else
        check.candidates = round.candidates
    end
    for _, member in ipairs(members) do
        local entry = round.rolls[member.character]
        local row = classify(run, round, member, entry, check)
        if entry and not row.reason then entries[#entries + 1] = row end
        rows[#rows + 1] = row
    end
    table.sort(rows, function(a, b)
        if (not a.reason) ~= (not b.reason) then return not a.reason end
        if (not a.value) ~= (not b.value) then return not b.value end
        if better(a, b) then return true end
        if better(b, a) then return false end
        return a.character < b.character
    end)
    table.sort(entries, better)
    local at = 1
    while entries[at] and #winners < round.copies do
        local group = {}
        while entries[at] and not better(entries[at - #group], entries[at]) do
            group[#group + 1] = entries[at]
            at = at + 1
        end
        if #winners + #group > round.copies then
            return rows, winners[1], #winners == 0 and group or nil, winners
        end
        for _, row in ipairs(group) do winners[#winners + 1] = row end
    end
    return rows, winners[1], nil, winners
end

-- One copy is settled. The round ends with the last one; until then the next
-- best roll wins the next copy, from the next loot slot.
local function settle(run, round, key)
    if key then round.won[key] = true end
    round.copies = round.copies - 1
    if round.copies == 0 then run.round = nil; return end
    if round.slot then
        table.remove(round.slots, 1)
        round.slot = round.slots[1]
        round.source = round.slot and GetLootSourceInfo and SQ.Unsecret(GetLootSourceInfo(round.slot))
    end
end

-- " (1 of 2)" while several copies are going out.
local function which(round)
    return round.total > 1 and (" (" .. round.total - round.copies + 1 .. " of " .. round.total .. ")") or ""
end

local function addedText(roll)
    return roll.character .. ": counted " .. roll.value .. "/" .. roll.high .. " (" .. roll.timing .. ")."
end

function P.AddRoll(roll)
    local run = P.Run()
    local round = run and run.round
    local ok, reason = canLead()
    if not ok then return false, reason end
    local index
    for i, pending in ipairs(round and round.outside or {}) do
        if pending == roll then index = i; break end
    end
    if not index then return false, "That roll is no longer available." end
    for _, row in ipairs(P.Results()) do
        if row.character == roll.character then
            if row.reason then return false, row.reason end
            table.remove(round.outside, index)
            if not countRoll(round, row.character, roll.value, roll.high) then return false, "No rolls remaining." end
            announce(addedText(roll))
            return true
        end
    end
    return false, "That player left the group."
end

local function closeText(round) return round.auction and "Bidding closed." or "Rolls closed." end
local function cancelText(round) return round.auction and "Bidding cancelled." or "Roll cancelled." end

function P.Close()
    local run = P.Run()
    if run and run.round and not run.round.closed then
        run.round.closed = true
        run.round.closedAt = math.min(now(), run.round.deadline)
        if canLead() then
            announce(closeText(run.round))
            if not run.round.auction then SQ.LootReserve.EndRoll() end
        end
        changed()
    end
end

function P.Cancel()
    local run = P.Run()
    if run and run.round then
        if not run.round.closed and canLead() then
            announce(cancelText(run.round))
            if not run.round.auction then SQ.LootReserve.EndRoll() end
        end
        run.round = nil
        changed()
    end
end

-- A disposition, not a loot transfer or a spell cast. Never offer this for a
-- tie, an unmatched SR or an ineligible player's disputed roll.
function P.CanMarkDE(round)
    if not round or not round.closed or not round.msos or round.runoff then return false end
    for key in pairs(round.rolls) do if not round.won[key] then return false end end
    return true
end

local function deText(round)
    return round.link .. (next(round.rolls) and "" or " - No rolls.") .. " Set aside for disenchanting." .. which(round)
end

-- `override` is the leader's own call: it sets the item aside whatever the rolls say.
function P.MarkDE(override)
    local run = P.Run()
    local ok, reason = canLead()
    if not ok then return false, reason end
    local round = run and run.round
    if override then
        if not round then return false, "Start a roll first." end
        P.Close()
    elseif not P.CanMarkDE(round) then return false, "Close an unclaimed MS > OS roll first." end
    run.history[#run.history + 1] = { id = round.id, de = true, at = now() }
    SQ.SoftRes.LogAward(run.sheet, { id = round.id, name = SQ.ItemName(round.id), de = true, at = now() })
    local text = deText(round)
    settle(run, round)
    announce(text)
    changed()
    return true
end

-- Nobody else had a claim on it, so the roll says nothing worth posting.
local function onlyReserver(run, round, key)
    return run.mode == "sr" and round.restricted and round.missing == 0 and round.rules[key] ~= nil
        and next(round.rules, next(round.rules)) == nil
end

--- The one group member with a claim on this drop, when nobody else has any, and their master loot index.
function P.OnlyReserver(id, slot)
    local run = P.Run()
    if not run or run.mode ~= "sr" or run.round then return end
    local round, members = { id = id, rules = {}, missing = 0 }, R.Members()
    if not sheetRules(round, run, members) or not round.restricted or round.missing > 0 then return end
    local key = next(round.rules)
    if next(round.rules, key) then return end
    local candidates = R.Eligibility(id, slot, members).candidates
    return key, candidates and candidates[key]
end

--- Who disenchants for this run. Empty clears it.
function P.SetDisenchanter(character)
    local run = P.Run()
    if not run then return false, "Start a run first." end
    local member = character and R.Resolve(R.Members(), character)
    if character and not member then return false, "Pick someone in your group." end
    run.disenchanter = member and member.character or nil
    changed()
    return true
end

--- The disenchanter, and their place in the loot list, when `id` in this slot can go to them: it's marked for disenchant,
-- or its roll closed with nobody left.
function P.ToDisenchant(id, slot)
    local run = P.Run()
    if not run or not run.disenchanter or not slot then return end
    if run.round then
        if run.round.id ~= id or not P.CanMarkDE(run.round) then return end
        slot = run.round.slot
        if not slot then return end
    else
        local sheet = run.mode == "sr" and SQ.SoftRes.ActiveSheet()
        if not sheet or sheet.code ~= run.sheet or not SQ.SoftRes.IsHard(sheet, id) or SQ.SoftRes.Fate(sheet, id) ~= "de" then return end
    end
    local candidates = R.Eligibility(id, slot, R.Members()).candidates
    return run.disenchanter, candidates and candidates[run.disenchanter], slot
end

local function sentText(link, key) return link .. " goes to " .. key .. " · for disenchanting" end
local function reserverText(link, key) return link .. " won by " .. key .. " · only reserver" end

--- Master-loots the item to the disenchanter and records it.
function P.SendDE(expected, id, slot)
    local ok, reason = canLead()
    if not ok then return false, reason end
    local key, index, from = P.ToDisenchant(id, slot)
    if not key or key ~= expected then return false, "That changed. Check it again." end
    if not index then return false, "The game won't let you give it to them. Check that they're close enough." end
    local link, message = safeLink(id, from)
    if not link then return false, message end
    if not SQ.Loot.GiveMasterLoot(from, index) then return false, "Give failed. Hand it out manually." end
    local run = P.Run()
    run.history[#run.history + 1] = { id = id, character = key, de = true, given = true, at = now() }
    SQ.SoftRes.LogAward(run.sheet, { id = id, name = SQ.ItemName(id), character = key, de = true, at = now() })
    if run.round then settle(run, run.round) end
    announce(sentText(link, key))
    changed()
    return true
end

local function chosenText(link, key) return link .. " goes to " .. key .. " · leader's choice" end

-- Master-loots a drop to someone without a roll and records it. `index` is their place in the loot list.
local function handOut(key, index, id, slot, detail, text)
    if not index then return false, "The game won't let you give it to them. Check that they're close enough." end
    local link, message = safeLink(id, slot)
    if not link then return false, message end
    if not SQ.Loot.GiveMasterLoot(slot, index) then return false, "Give failed. Hand it out manually." end
    local run, member = P.Run(), R.Resolve(R.Members(), key)
    run.history[#run.history + 1] = { id = id, character = key, class = member.class, spec = member.spec,
        score = 0, given = true, at = now() }
    SQ.SoftRes.LogAward(run.sheet, { id = id, name = SQ.ItemName(id), character = key, at = now(), detail = detail })
    SQ.LootReserve.SayWinner(id, key, {}, nil, true)
    announce(text(link, key))
    changed()
    return true
end

local function canHandOut()
    local ok, reason = canLead()
    if not ok then return false, reason end
    local run = P.Run()
    if not run then return false, "Start a run first." end
    if run.round then return false, "Finish the current roll first." end
    return true
end

--- Hands a drop straight to its only reserver. There is nobody to roll against.
function P.GiveReserver(expected, id, slot)
    local ok, reason = canHandOut()
    if not ok then return false, reason end
    local key, index = P.OnlyReserver(id, slot)
    if not key or key ~= expected then return false, "The reserves changed. Check them again." end
    return handOut(key, index, id, slot, "Only reserver", reserverText)
end

--- Hands a drop to anyone in the group without a roll. The leader's own call, and chat says so.
function P.Assign(character, id, slot)
    local ok, reason = canHandOut()
    if not ok then return false, reason end
    local members = R.Members()
    local member = R.Resolve(members, character)
    if not member then return false, "That player left the group." end
    local candidates = R.Eligibility(id, slot, members).candidates
    return handOut(member.character, candidates and candidates[member.character], id, slot, "Given by the leader", chosenText)
end

-- LootReserve cheers the winner and tells the others they lost.
local function tellWinner(round, key, value)
    if round.auction then return end
    local losers = {}
    for name in pairs(round.rolls) do
        if name ~= key and not round.won[name] then losers[#losers + 1] = name end
    end
    table.sort(losers)
    SQ.LootReserve.SayWinner(round.id, key, losers, value, round.restricted)
end

local function runoffText(tied)
    local names = {}
    for i, row in ipairs(tied) do names[i] = row.character end
    return "Tie: /roll again, " .. table.concat(names, ", ")
end

function P.Runoff()
    local run = P.Run()
    local round = run and run.round
    if not round or not round.closed or not canLead() then return false, "Close the roll first." end
    local _, _, tied = P.Results()
    if not tied then return false, "No tie remains." end
    round.runoff, round.rolls, round.closed, round.auction = {}, {}, false, false
    for _, row in ipairs(tied) do
        if round.runoffScore == nil then round.runoffScore, round.runoffOff = row.score, row.off end
        round.runoff[row.character] = true
    end
    startWindow(round, runoffText(tied))
    return true
end

-- Who an award would go to, and whether that's the leader's choice over the rolls. Or nil and why not.
local function awardee(round, expected, override)
    local rows, winner = P.Results()
    if not override or (round.closed and winner and winner.character == expected) then
        if not winner or winner.character ~= expected then return nil, "The result changed. Review the winner again." end
        return winner, false
    end
    for _, row in ipairs(rows) do
        if row.character == expected then
            row.candidate = round.candidates and round.candidates[expected]
            return row, true
        end
    end
    return nil, "That player left the group."
end

-- What chat hears about an award, and the winning result on its own.
local function awardText(run, round, winner, override)
    local key = winner.character
    local only = onlyReserver(run, round, key)
    if override then
        return round.link .. (only and " won by " .. key .. " · only reserver" or " goes to " .. key .. " · leader's choice") .. which(round)
    end
    local result = tostring(round.runoffScore or winner.score)
    if run.mode == "gold" then result = result .. "g"
    elseif run.mode == "dkp" then result = result .. " DKP"
    elseif round.runoffOff or winner.off then result = result .. " off spec" end
    if round.runoff then result = result .. " (runoff " .. winner.value .. ")" end
    return round.link .. " won by " .. key .. " · " .. (only and "only reserver" or result) .. which(round), result
end

--- Awards the closed roll to its winner. With `override`, hands the item to any group member
--- instead: the rolls, points and costs don't apply, and chat says the leader chose.
function P.Award(expected, give, override)
    local run = P.Run()
    local round = run and run.round
    local ok, reason = canLead()
    if not ok then return false, reason end
    if not round or not (round.closed or override) then return false, "Close the roll first." end
    if run.mode == "gold" and not P.GoldAllowed() then return false, "Gold bidding is unavailable here." end
    local winner
    winner, override = awardee(round, expected, override)
    if not winner then return false, override end
    local key = winner.character
    local text, result = awardText(run, round, winner, override)
    if give then
        if not round.slot or not winner.candidate or SQ.Unsecret(GetLootSlotLink(round.slot)) ~= round.link
            or (round.source and SQ.Unsecret(GetLootSourceInfo(round.slot)) ~= round.source) then
            return false, "The drop or candidate changed. Hand it out manually."
        end
        if not SQ.Loot.GiveMasterLoot(round.slot, winner.candidate) then return false, "Give failed. Hand it out manually." end
    end
    if override then
        P.Close()
        run.history[#run.history + 1] = { id = round.id, character = key, class = winner.class, spec = winner.spec,
            score = 0, given = true, at = now() }
        SQ.SoftRes.LogAward(run.sheet, { id = round.id, name = SQ.ItemName(round.id), character = key, at = now(),
            handOver = not give or nil, detail = onlyReserver(run, round, key) and "Only reserver" or "Given by the leader" })
        settle(run, round, key)
        tellWinner(round, key)
        announce(text)
        changed()
        return true
    end
    local score = round.runoffScore or winner.score
    local off = round.runoffOff or winner.off
    if run.mode == "plus" and not off then run.wins[key] = (run.wins[key] or 0) + 1
    elseif run.mode == "boost" then run.points[key] = math.max(0, (run.points[key] or 0) - 10)
    elseif run.mode == "dkp" then run.points[key] = (run.points[key] or 100) - score
    elseif run.mode == "gold" then run.pot = run.pot + score end
    run.history[#run.history + 1] = { id = round.id, character = key, class = winner.class, spec = winner.spec,
        score = score, off = off, at = now(), runoff = round.runoff and winner.value }
    SQ.SoftRes.LogAward(run.sheet, { id = round.id, name = SQ.ItemName(round.id), character = key, at = now(), handOver = not give or nil,
        detail = (run.mode == "gold" or run.mode == "dkp") and result
            or (run.mode == "sr" and round.restricted and "SR roll " or off and "OS roll "
                or round.msos and "MS roll " or "Roll ") .. score })
    settle(run, round, key)
    tellWinner(round, key, winner.value)
    announce(text)
    changed()
    return true
end

-- What each button would post right now: its lines and a note, or nil and why not. Nothing here may change the run.
local previews = {}
function previews.rules(run)
    local lines, listen = rulesLines(run, true)
    if not lines then return nil, listen end
    return lines, listen and "Also turns whispers on. You approve each request." or nil
end
function previews.discord(run)
    local link = P.Discord(run)
    if not link then return nil, "Add a Discord invite. Then this posts it, and so does Post rules." end
    return { "Discord: " .. link }, "Change it under Rules."
end
function previews.open(run, id, slots, copies)
    if P.HardReserved(id) then return previews.hard(run, id, slots and slots[1]) end
    local round, reason = newRound(id, slots, copies)
    if not round then return nil, reason end
    round.instruction = reason
    return { callText(round, run.seconds or 30) }, not run.quietCountdown and "Then counts down the last 5 seconds." or nil
end
function previews.hard(_, id, slot)
    local link, reason = safeLink(id, slot)
    if not link then return nil, reason end
    return { hardText(link, id) }
end
function previews.warn(run)
    local round = run.round
    return round and not round.closed and { callText(round, math.max(0, round.deadline - now())) } or nil
end
function previews.close(run) return run.round and not run.round.closed and { closeText(run.round) } or nil end
function previews.cancel(run) return run.round and not run.round.closed and { cancelText(run.round) } or nil end
function previews.runoff(run)
    local round = run.round
    local _, _, tied = P.Results()
    if not round or not tied then return end
    return { callText({ id = round.id, link = round.link, copies = round.copies, runoff = true, instruction = runoffText(tied) },
        run.seconds or 30) }, not run.quietCountdown and "Then counts down the last 5 seconds." or nil
end
function previews.de(run)
    local round = run.round
    if not round then return end
    return round.closed and { deText(round) } or { closeText(round), deText(round) }
end
function previews.award(run, expected, override)
    local round = run.round
    if not round then return end
    local winner, chosen = awardee(round, expected, override)
    if not winner then return nil, chosen end
    local text = awardText(run, round, winner, chosen)
    return round.closed and { text } or { closeText(round), text }
end
function previews.send(_, link, key) return { sentText(link, key) } end
function previews.reserver(_, link, key) return { reserverText(link, key) } end
function previews.assign(_, link, key) return { chosenText(link, key) } end
function previews.add(_, roll) return { addedText(roll) } end
function previews.cheap(run) return { cheapText(run, "[player]") }, "Posted once you pick a player." end

-- Only the calls players act on are raid warnings.
local WARNS = { open = true, hard = true, warn = true, runoff = true }

--- For UI.PreviewPost: the channel, the lines a button would send and a note, or nil and why it can't.
function P.Preview(what, ...)
    local run = P.Run()
    if not run then return end
    local ok, reason = canLead()
    if not ok then return nil, reason end
    local lines, note = previews[what](run, ...)
    if not lines then return nil, note end
    return P.RollChannel(WARNS[what] and run), lines, note
end

SQ.On("LOOT_CLOSED", function()
    local run = P.Run()
    if run and run.round and run.round.slot then
        run.round.slot = nil
    end
    if run then changed() end
end)
-- Closing the loot window ends a roll's hold on its slot. The same drop from the same corpse gets it back, so the roll
-- can still be stopped and given from there. A copy from anywhere else never does.
local function findDrop()
    local run = P.Run()
    local round = run and run.round
    if not round or round.slot or not round.source then return end
    local slots = {}
    for _, drop in ipairs(SQ.Loot.GetLootWindowItems()) do
        if #slots < round.copies and SQ.Unsecret(drop.link) == round.link
            and SQ.Unsecret(GetLootSourceInfo(drop.slot)) == round.source then slots[#slots + 1] = drop.slot end
    end
    if #slots == 0 then return end
    round.slot, round.slots = slots[1], slots
    round.candidates = R.Eligibility(round.id, round.slot, R.Members()).candidates
    return true
end
SQ.On("LOOT_OPENED", function()
    if not P.Run() then return end
    findDrop()
    changed()
    -- The window can open before the client has filled in its links.
    C_Timer.After(0.25, function() if findDrop() then changed() end end)
end)
SQ.On("LOOT_SLOT_CLEARED", function() if P.Run() then changed() end end)
SQ.RegisterGameEvent("LOOT_SLOT_CLEARED")
SQ.RegisterSlash("pug", function()
    SQ.UI.Show()
    if SQ.UI.main and SQ.UI.main:IsShown() then SQ.UI.ShowTab("PUG Loot") end
end, "open PUG loot rolls and run history")
