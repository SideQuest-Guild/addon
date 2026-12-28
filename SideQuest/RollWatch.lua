-- Follows the group's current loot roll on every raider's client, from chat alone. The loot lead's call, the server's
-- roll results and the lead's result line all reach every raider, while addon messages can be blocked in a raid.
-- PugLoot.lua writes the lines read here.
local SQ, P, R = SideQuest, SideQuest.PugLoot, SideQuest.PugRoster
local W = {}
SQ.RollWatch = W

local KEEP_RESULT = 10 -- seconds the outcome stays up
local current

local function now() return GetServerTime() end
local function changed() SQ.Fire("SQ_ROLL_WATCH", current) end

--- The roll being followed: { id, link, name, copies, restricted, off, tie, allowed, deadline, closed, rolls, passed,
--- results }, or nil.
function W.Current()
    return current
end

-- Only the leader, an assistant or the master looter calls rolls. Anyone else's look-alike line is ignored.
local function callsRolls(sender)
    local member = R.Resolve(R.Members(), sender)
    if not member then return false end
    if SQ.Unsecret(UnitIsGroupLeader(member.unit)) == true then return true end
    if UnitIsGroupAssistant and SQ.Unsecret(UnitIsGroupAssistant(member.unit)) == true then return true end
    return R.IsMasterLooter(member.unit)
end

-- "[Item] x2 (top 2 win) · Reservers only: /roll once per reserve - Blue-Moon x2, Red-Fox (30s)"
local function parseCall(message)
    local head, instruction, seconds = message:match("^(.-) · (.+) %((%d+)s%)$")
    if not head or not instruction:find("/roll", 1, true) then return end
    local copies = tonumber(head:match(" x(%d+) %(top %d+ win%)$")) or 1
    local link = head:match("(|c.-|Hitem:.-|h%[.-%]|h|r)")
    local name = link and link:match("|h%[(.-)%]|h") or head:gsub(" x%d+ %(top %d+ win%)$", "")
    local tie = instruction:find("^Tie") ~= nil
    local names = tie and instruction:match(", (.+)$") or instruction:match("^Reservers only.- %- (.+)$")
    local allowed
    if names and not names:find("/roll", 1, true) then
        allowed = {}
        for entry in names:gmatch("[^,]+") do
            local who, count = entry:match("^%s*(%S+) x(%d+)%s*$")
            allowed[who or entry:match("^%s*(.-)%s*$")] = tonumber(count) or 1
        end
    end
    return { link = link, id = link and tonumber(link:match("|Hitem:(%d+)")), name = name, copies = copies,
        restricted = tie or instruction:find("^Reservers only") ~= nil or instruction:find("^Listed players") ~= nil,
        off = instruction:find("/roll 99", 1, true) ~= nil, tie = tie, allowed = allowed, instruction = instruction,
        deadline = now() + tonumber(seconds), rolls = {}, passed = {}, results = {} }
end

local function expire(watched, delay)
    C_Timer.After(delay, function()
        if current == watched and (watched.closed or now() >= watched.deadline) and now() >= (watched.keepUntil or 0) then
            current = nil
            changed()
        end
    end)
end

local function finish(line)
    current.closed, current.keepUntil = true, now() + KEEP_RESULT
    if line then current.results[#current.results + 1] = line end
    expire(current, KEEP_RESULT)
    changed()
end

-- Rolls on things you reserved, by themselves. Off unless the player asked for it.
local function autoRoll()
    local mine = SideQuestDB.softres.autoRoll and current.restricted and not current.tie and current.allowed
        and current.allowed[SQ.NormalizeUnit("player")]
    if not mine or not RandomRoll then return end
    SQ.Print("Rolling for " .. (current.link or current.name) .. ", which you reserved.")
    for _ = 1, mine do RandomRoll(1, 100) end
end

local function follow(call)
    current = call
    if not call.untimed then
        C_Timer.After(call.deadline - now(), function()
            if current == call and not call.closed and now() >= call.deadline then finish() end
        end)
    end
    autoRoll()
end

local function onChat(message, sender)
    message, sender = SQ.Unsecret(message), SQ.Unsecret(sender)
    if not message or not sender then return end
    local call = parseCall(message)
    if call then
        if not callsRolls(sender) then return end
        -- "Warn again" repeats the same call with less time left. Keep the rolls already in.
        if current and not current.closed and current.name == call.name and current.instruction == call.instruction then
            current.deadline = call.deadline
        else
            follow(call)
        end
        return changed()
    end
    if not current or not callsRolls(sender) then return end
    if message == "Rolls closed." then return finish() end
    if message == "Roll cancelled." then return finish("Cancelled") end
    local about = current.link and message:sub(1, #current.link) == current.link and message:sub(#current.link + 1)
        or not current.link and message
    if not about then return end
    local winner, how = about:match("won by (%S+) · (.+)$")
    if winner then return finish({ character = winner, how = how }) end
    winner = about:match("goes to (%S+) · ")
    if winner then return finish({ character = winner, how = "Leader's choice" }) end
    if about:find("Set aside for disenchanting", 1, true) then finish("For disenchanting") end
end
for _, event in ipairs({ "CHAT_MSG_RAID_WARNING", "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER", "CHAT_MSG_PARTY",
    "CHAT_MSG_PARTY_LEADER" }) do
    SQ.RegisterGameEvent(event)
    SQ.On(event, onChat)
end

-- A LootReserve host's roll: its popup message instead of a chat line. Item 0 closes it.
local latest
local function onForeign(sender, p, tries)
    if tries and latest ~= p or not callsRolls(sender) then return end -- another message came while the item loaded
    latest = p
    local id = tonumber((p[1] or ""):match("^%d+"))
    if not id then return end
    if id == 0 then
        if current and current.foreign and not current.closed then finish() end
        return changed()
    end
    local name, link = SQ.GetItemInfo(id)
    if not name and (tries or 0) < 4 then
        if C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end
        C_Timer.After(0.5, function() onForeign(sender, p, (tries or 0) + 1) end)
        return
    end
    local allowed, seconds, stages = {}, tonumber(p[4]) or 0, {}
    for who in (p[2] or ""):gmatch("[^,]+") do
        local character = SQ.NormalizeName(who)
        if character then allowed[character] = (allowed[character] or 0) + 1 end
    end
    for stage in (p[6] or ""):gmatch("[^,]+") do stages[#stages + 1] = stage end
    follow({ foreign = sender, link = link, id = id, name = name or SQ.ItemName(id), copies = 1, restricted = p[3] ~= "1",
        off = p[8] == "1" and #stages > 1, allowed = allowed, instruction = "LootReserve", untimed = seconds <= 0,
        deadline = now() + math.floor(seconds), rolls = {}, passed = {}, results = {} })
    changed()
end
SQ.On("SQ_LR_ROLL", function(member, p) onForeign(member.character, p) end)
SQ.On("SQ_LR_WINNER", function(member, p)
    if not current or current.foreign ~= member.character or not callsRolls(member.character) then return end
    if tonumber((p[1] or ""):match("^%d+")) ~= current.id then return end
    local value = tonumber(p[4])
    for who in (p[2] or ""):gmatch("[^,]+") do
        finish({ character = SQ.NormalizeName(who) or who, how = value and tostring(value) or p[7] == "1" and "raid roll" or "awarded" })
    end
end)

--- How many times this character may roll: 0 when the call names others, nil when it doesn't say.
function W.Allowed(character)
    if not current then return 0 end
    if current.allowed then return current.allowed[character] or 0 end
    if current.restricted then return nil end
    return 1
end

SQ.On("CHAT_MSG_SYSTEM", function(message)
    if not current or current.closed or not SQ.Unsecret(message) then return end
    local name, value, high = P.ParseRoll(message)
    if not name or (high ~= 100 and not (high == 99 and current.off)) then return end
    local member = R.Resolve(R.Members(), name)
    if not member then return end
    local key = member.character
    local entry = current.rolls[key] or { character = key, class = member.class, count = 0, value = 0 }
    if entry.count >= (W.Allowed(key) or 4) then return end
    if entry.count == 0 then entry.off = high == 99 end
    entry.count, entry.value = entry.count + 1, math.max(entry.value, value)
    current.rolls[key], current.passed[key] = entry, nil
    changed()
end)

SQ.On("SQ_COMM_MESSAGE", function(kind, payload, sender)
    if kind ~= "PUG_PASS" or not current or current.closed or tonumber(payload) ~= current.id then return end
    local member = R.Resolve(R.Members(), sender)
    if member and not current.rolls[member.character] then
        current.passed[member.character] = true
        changed()
    end
end)

--- Rolls so far: main spec before off spec, highest first.
function W.Rolls()
    local rows = {}
    for _, entry in pairs(current and current.rolls or {}) do rows[#rows + 1] = entry end
    table.sort(rows, function(a, b)
        if a.off ~= b.off then return not a.off end
        if a.value ~= b.value then return a.value > b.value end
        return a.character < b.character
    end)
    return rows
end

--- A real /roll, so the number comes from the server. `off` rolls 1-99.
function W.Roll(off)
    if not current or current.closed or not RandomRoll then return false end
    RandomRoll(1, off and 99 or 100)
    return true
end

--- Tells the loot lead not to wait. It may not arrive in a raid, and nothing depends on it.
function W.Pass()
    if not current or current.closed then return false end
    local me = SQ.NormalizeUnit("player")
    current.passed[me] = true
    if current.foreign then SQ.LootReserve.PassRoll(current.foreign, current.id)
    elseif current.id then SQ.Comm.SendRaw("PUG_PASS|" .. current.id, IsInRaid() and "RAID" or "PARTY") end
    changed()
    return true
end

SQ.On("GROUP_LEFT", function()
    if current then current = nil; changed() end
end)

return W
