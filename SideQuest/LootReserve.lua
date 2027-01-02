-- SideQuest/LootReserve.lua
-- Picking soft reserves in game. The leader opens picks on the active sheet; everyone else picks in a window.
-- The messages are the LootReserve addon's own (github.com/Anonomit/LootReserve, Comm.lua, MIT), so either side can
-- run either addon: a SideQuest leader hosts for LootReserve players, and SideQuest players pick from a LootReserve
-- host. A host's picks are kept as a local sheet, so tooltips, drop calls and PUG Loot use them like any other.

local SQ, LR = SideQuest, {}
SQ.LootReserve = LR
local sr = SQ.SoftRes
local deflate = LibStub("LibDeflate")

local PREFIX, PREFIXES = "LootReserve", 40 -- it spreads its messages over 41 prefixes: the game throttles each one
local OP = { Version = 1, Hello = 3, SessionInfo = 4, SessionStop = 5, SessionReset = 6, ReserveItem = 7,
    ReserveResult = 8, ReserveInfo = 9, CancelReserve = 10, CancelResult = 11, RequestRoll = 12, PassRoll = 13, OptOut = 15, OptIn = 16,
    OptResult = 17, OptInfo = 18, SendWinner = 19, Totals = 20 }
local PLAIN = 3 -- opcodes up to here are sent uncompressed
local RESERVE = { ok = 0, closed = 3, item = 5, already = 6, limit = 7, kept = 9, copies = 11, class = 13, full = 15, usable = 17 }
local CANCEL = { ok = 0, closed = 3, none = 6, forced = 7, kept = 8 }
local REFUSED = { [1] = "You're not in the raid.", [2] = "No reserves are open.", [3] = "Picks are closed right now.",
    [4] = "You're not on the list for this raid.", [5] = "That item can't be reserved.", [6] = "You already have that one.",
    [7] = "You've used all your reserves.", [8] = "You can't reserve that item.", [9] = "Your picks are locked in.",
    [10] = "You don't have enough reserves left.", [11] = "You can't reserve that item again.",
    [12] = "You can't reserve that item again.", [13] = "Your class can't reserve that item.",
    [14] = "Your faction can't reserve that item.", [15] = "That item has all the reserves it can take.",
    [16] = "That item has all the reserves it can take.", [17] = "You can't use that item." }
-- LootReserve's own raid numbers (its Data.lua, Forever section).
local CATEGORY = { ["Barrow Deeps"] = 60010, ["Hyjal Summit"] = 60020, ["Onyxia's Lair"] = 60030 }
local RAID = {}
for raid, id in pairs(CATEGORY) do RAID[id] = raid end

local host -- our open picks: { code, start, accepting, out = { [character] = true }, sent = snapshot, members }
local session -- someone else's: see onSessionInfo
local pending, seen = {}, {}

local function changed() SQ.Fire("SQ_RESERVES_CHANGED") end
local function me() return SQ.NormalizeUnit("player") end
local function loaded() return type(_G.LootReserve) == "table" and _G.LootReserve.Server ~= nil end

-- LootReserve knows players by the name the game shows: "First Surname" on Forever, the bare name elsewhere.
local function wire(character)
    return SQ.IsForever() and (character:gsub("%-", " ", 1)) or character:match("^[^-]+")
end

-- Addon whispers take that same form; it's the one LootReserve and the layer addons send to on Forever.
local function address(character)
    return SQ.IsForever() and wire(character) or SQ.GameName(character)
end

local function split(text, sep)
    local out, from = {}, 1
    while true do
        local at = text:find(sep, from, true)
        out[#out + 1] = text:sub(from, at and at - 1)
        if not at then return out end
        from = at + 1
    end
end
local function list(text, sep) return text ~= "" and text and split(text, sep) or {} end

--------------------------------------------------------------------------
-- Transport: LootReserve's message format inside AceComm's framing.
--------------------------------------------------------------------------

local function memberOf(sender)
    local character = SQ.NormalizeName(sender)
    for _, member in ipairs(SQ.PugRoster.Members()) do
        if member.character == character then return member end
    end
end

local queue, draining, nextPrefix = {}, false, 0

local function drain()
    for _ = 1, 4 do
        local item = queue[1]
        if not item then draining = false; return end
        local result = C_ChatInfo.SendAddonMessage(item.prefix, item.text, item.channel, item.target)
        local R = Enum and Enum.SendAddonMessageResult or {}
        if result ~= nil and (result == R.AddonMessageThrottle or result == R.ChannelThrottle) then
            C_Timer.After(1, drain) -- the rest waits too: the pieces must arrive in order
            return
        end
        table.remove(queue, 1)
    end
    C_Timer.After(0.25, drain)
end

local function encode(op, ...)
    local parts = {}
    for i = 1, select("#", ...) do
        local value = select(i, ...)
        if type(value) == "boolean" then value = value and 1 or 0 end
        parts[i] = tostring(value) .. "|"
    end
    local text = table.concat(parts)
    if op > PLAIN then
        local size = #text
        if size > 20 then text = deflate:EncodeForWoWAddonChannel(deflate:CompressDeflate(text)) else size = -size end
        text = size .. "|" .. text
    end
    return op .. "|" .. text
end
LR.Encode = encode -- for tests

local function send(target, op, ...)
    if not (C_ChatInfo and C_ChatInfo.SendAddonMessage) or not IsInGroup() then return end
    local channel = target and "WHISPER"
        or (LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) and "INSTANCE_CHAT")
        or (IsInRaid() and "RAID" or "PARTY")
    local prefix = PREFIX
    if op > PLAIN then
        nextPrefix = nextPrefix % PREFIXES + 1
        prefix = PREFIX .. nextPrefix
    end
    local text = encode(op, ...)
    local function push(piece)
        queue[#queue + 1] = { prefix = prefix, text = piece, channel = channel, target = target }
    end
    if #text <= 255 then
        push(text)
    else
        local count = math.ceil(#text / 254)
        for i = 1, count do
            push((i == 1 and "\001" or i == count and "\003" or "\002") .. text:sub((i - 1) * 254 + 1, i * 254))
        end
    end
    if not draining then draining = true; drain() end
end

--- (opcode, parameters) of a whole message, or nil when it's damaged.
local function decode(text)
    local op, body = text:match("^(%d+)|(.*)$")
    op = tonumber(op)
    if not op then return end
    if op > PLAIN then
        local size, rest = body:match("^(%-?%d+)|(.*)$")
        size = tonumber(size)
        if not size then return end
        if size > 0 then
            rest = deflate:DecodeForWoWAddonChannel(rest)
            rest = rest and deflate:DecompressDeflate(rest)
        end
        if not rest or #rest ~= math.abs(size) then return end
        body = rest
    end
    return op, split(body, "|")
end
LR.Decode = decode

--------------------------------------------------------------------------
-- What can be reserved.
--------------------------------------------------------------------------

local raidItems = {}
for raid, bosses in pairs(SQ.Data.RAID_DROPS) do
    raidItems[raid] = {}
    for _, boss in ipairs(bosses) do
        for _, id in ipairs(boss.items) do raidItems[raid][id] = true end
    end
end

-- Anything that isn't hard reserved can be picked: LootReserve's window also offers patterns and trash drops our loot
-- list doesn't have.
--------------------------------------------------------------------------
-- Host: the leader's active sheet, open for picks.
--------------------------------------------------------------------------

local function hostSheet()
    local sheet = host and sr.ActiveSheet()
    return sheet and sheet.code == host.code and sheet or nil
end

local function left(sheet, entry, character)
    return math.max(0, sr.PickLimit(sheet, entry, character) - (entry and #entry.items or 0))
end

-- What LootReserve shows as left: "#" when every pick is made and none can be taken back.
local function shown(sheet, entry, character)
    local n = left(sheet, entry, character)
    return n == 0 and entry and sr.IsKept(sheet, character) and "#" or n
end

-- LootReserve's class numbers are the game's, as bits.
local CLASS_BIT = { WARRIOR = 1, PALADIN = 2, HUNTER = 4, ROGUE = 8, PRIEST = 16, SHAMAN = 64, MAGE = 128, WARLOCK = 256, DRUID = 1024 }

-- What LootReserve should know about one item, in its own shorthand: "-" can't be reserved, "+" isn't in its list,
-- C = classes, L = most reserves. It counts reserves and we count players, so L only goes out when that's the same.
-- "N" is ours, and LootReserve skips it: it can't be reserved because everyone rolls, not because it's hard reserved.
local function condition(sheet, id, known)
    if sr.IsHard(sheet, id) then return "-" end
    if sr.IsOpen(sheet, id) then return "-N" end
    local text, rule, mask = known and "" or "+", sheet.itemRules and sheet.itemRules[id], 0
    for _, class in ipairs(rule and rule.classes or {}) do mask = mask + (CLASS_BIT[class] or 0) end
    local cap = sr.CopyLimit(sheet) == 1 and sr.Cap(sheet, id)
    return text .. (mask > 0 and "C" .. mask or "") .. (cap and "L" .. cap or "")
end

-- Everything a pick can change: each item's reservers (repeated for a double), what each member has left, and the
-- rules (limit, hard reserves). Comparing two of these tells what to send.
local function snapshot(sheet)
    local s = { items = {}, online = {}, left = {}, shown = {}, max = {}, members = {}, total = 0, missing = 0 }
    local entries, names = sr.EntriesByMember(sheet), {}
    for _, member in ipairs(SQ.PugRoster.Members()) do
        local entry = entries[member.character]
        s.members[#s.members + 1] = member.character
        s.online[member.character] = member.online
        s.left[member.character] = left(sheet, entry, member.character)
        s.shown[member.character] = shown(sheet, entry, member.character)
        s.max[member.character] = sr.PickLimit(sheet, entry, member.character)
        s.total = s.total + 1
        if s.left[member.character] > 0 and not host.out[member.character] then s.missing = s.missing + 1 end
        if entry then names[entry] = member.character end
    end
    for _, entry in ipairs(sheet.entries) do
        for _, id in ipairs(entry.items) do
            s.items[id] = s.items[id] or {}
            table.insert(s.items[id], names[entry] or entry.character)
        end
    end
    local rules = { tostring(sheet.allow_double), sheet.reserves or 2, tostring(sheet.blind), tostring(sheet.usable), sheet.copies or 0 }
    s.conditions = {}
    local known = raidItems[sheet.raid] or {}
    for id in pairs(known) do
        local text = condition(sheet, id, true)
        if text ~= "" then s.conditions[#s.conditions + 1] = id .. "=" .. text end
    end
    for id in pairs(sheet.items) do
        if not known[id] then s.conditions[#s.conditions + 1] = id .. "=" .. condition(sheet, id, false) end
    end
    table.sort(s.conditions)
    s.rules = table.concat(rules, "/") .. "/" .. table.concat(s.conditions, ";")
    return s
end

--- Seconds until our open picks close by themselves, or nil without a timer.
function LR.Remaining()
    return host and host.ends and math.max(0, host.ends - GetServerTime()) or nil
end

-- Most reserves one player may put on an item.
local function multi(sheet) return sheet.allow_double and (sheet.copies or sheet.reserves or 2) or 1 end

local function sendInfo(target, starting)
    local sheet = hostSheet()
    if not sheet then return end
    local s = host.sent
    if sheet.blind and not target then
        -- Hidden picks: everyone gets a message with only their own.
        for _, character in ipairs(s.members) do
            if character ~= me() and s.online[character] then sendInfo(character, starting) end
        end
        return
    end
    local info, opt, index, items = {}, {}, {}, {}
    for _, character in ipairs(s.members) do
        if not target or character == target then
            local name = wire(character)
            info[#info + 1] = string.format("%s=%s,%d", name, s.shown[character], s.max[character])
            opt[#opt + 1] = name .. "=" .. (host.out[character] and 1 or 0)
            index[character] = #info
        end
    end
    for id, names in pairs(s.items) do
        local who = {}
        for _, character in ipairs(names) do
            if not sheet.blind or character == target then who[#who + 1] = index[character] or wire(character) end
        end
        if #who > 0 then items[#items + 1] = id .. "=" .. table.concat(who, ",") end
    end
    send(target and address(target), OP.SessionInfo, starting == true, host.start, host.accepting,
        table.concat(info, ";"), CATEGORY[sheet.raid] or "", string.format("%.2f", LR.Remaining() or 0), host.length or 0,
        table.concat(items, ";"), table.concat(s.conditions, ";"), sheet.usable == true, sheet.blind == true, multi(sheet),
        table.concat(opt, ";"), s.total, s.missing)
end

local function count(names, character)
    local n = 0
    for _, name in ipairs(names or {}) do if name == character then n = n + 1 end end
    return n
end

-- Tells the raid what changed on the sheet. `asked` is the player whose own click did it.
local function sync(asked)
    local sheet = hostSheet()
    if not sheet then return end
    local before, s = host.sent, snapshot(sheet)
    host.sent = s
    -- Members whose limit or lock changed: a pick's own answer doesn't carry that.
    local changedFor, picked = {}, {}
    for _, id in ipairs(LR.Union(before.items, s.items)) do
        local was, is = before.items[id], s.items[id]
        for _, character in ipairs(s.members) do
            picked[character] = picked[character] or count(is, character) ~= count(was, character)
        end
    end
    for _, character in ipairs(s.members) do
        if character ~= me() and before.max[character] and (before.max[character] ~= s.max[character]
            or not picked[character] and before.shown[character] ~= s.shown[character]) then
            changedFor[#changedFor + 1] = character
        end
    end
    if before.rules ~= s.rules or #changedFor > 5 then
        -- The whole session again, which reopens LootReserve's window: once for a row of clicks.
        if host.resend then return end
        host.resend = true
        local mine = host
        C_Timer.After(2, function()
            mine.resend = nil
            if host == mine then sendInfo() end
        end)
        return
    end
    if host.resend then return end -- on its way with everything
    for _, id in ipairs(LR.Union(before.items, s.items)) do
        local was, is = before.items[id], s.items[id]
        if table.concat(was or {}, ",") ~= table.concat(is or {}, ",") then
            for _, character in ipairs(s.members) do
                local diff = count(is, character) - count(was, character)
                local own = character == asked
                if diff ~= 0 and sheet.blind and character ~= me() and s.online[character] then
                    local mine = {}
                    for i = 1, count(is, character) do mine[i] = wire(character) end
                    send(address(character), OP.ReserveInfo, id, table.concat(mine, ","), s.total, s.missing)
                end
                if character ~= me() and diff > 0 then
                    send(address(character), OP.ReserveResult, id, RESERVE.ok, s.shown[character], not own)
                elseif character ~= me() and diff < 0 then
                    send(address(character), OP.CancelResult, id, own and CANCEL.ok or CANCEL.forced,
                        s.shown[character], -diff, false)
                end
            end
            if not sheet.blind then
                local names = {}
                for i, character in ipairs(is or {}) do names[i] = wire(character) end
                send(nil, OP.ReserveInfo, id, table.concat(names, ","), s.total, s.missing)
            end
        end
    end
    -- Someone new in the group needs the whole session.
    local had = {}
    for _, character in ipairs(before.members) do had[character] = true end
    for _, character in ipairs(s.members) do
        if not had[character] and character ~= me() then sendInfo(character, true) end
    end
    for _, character in ipairs(changedFor) do sendInfo(character) end
    if #before.members ~= #s.members or before.missing ~= s.missing then send(nil, OP.Totals, s.total, s.missing) end
end

--- The keys of both tables, sorted.
function LR.Union(a, b)
    local keys, had = {}, {}
    for _, t in ipairs({ a, b }) do
        for key in pairs(t) do
            if not had[key] then had[key] = true; keys[#keys + 1] = key end
        end
    end
    table.sort(keys)
    return keys
end

local function remember()
    SideQuestDB.softres.open = host and { code = host.code, start = host.start, accepting = host.accepting, out = host.out,
        ends = host.ends, length = host.length } or nil
end

local function closeHost(quiet)
    if not host then return end
    host = nil
    remember()
    if not quiet then send(nil, OP.SessionReset) end
    changed()
end

--- True while our own picks are open.
function LR.IsOpen() return host ~= nil and host.accepting and hostSheet() ~= nil end

-- Closes picks when their time is up, also after a /reload in between.
local function startTimer()
    local mine, ends = host, host.ends
    if not ends or not host.accepting then return end
    C_Timer.After(math.max(0, ends - GetServerTime()), function()
        if host == mine and mine.accepting and mine.ends == ends then LR.SetOpen(false) end
    end)
end

local function closedText()
    local waiting, raid = host.sent and host.sent.missing or 0, hostSheet().raid
    return "Soft reserves are closed" .. (raid and " for " .. raid or "") .. ". No more picks or changes."
        .. (waiting > 0 and " " .. waiting .. (waiting == 1 and " player has" or " players have") .. " reserves left over." or "")
end

--- What opening picks on `sheet`, or closing them, tells the group.
function LR.SetOpenLines(on, sheet, seconds)
    if not on then return { closedText() } end
    return sr.LinkLines(sheet, host ~= nil and host.code == sheet.code, true, seconds)
end

--- Opens or closes picks on the active sheet for the whole group, and says so in chat. `seconds` closes them again.
function LR.SetOpen(on, seconds, quiet)
    if not on then
        if not LR.IsOpen() then return false, "Picks aren't open." end
        local text = closedText()
        host.accepting, host.ends, host.length = false, nil, nil
        remember()
        send(nil, OP.SessionStop)
        sr.Post({ text }, true)
        changed()
        return true, "Picks are closed. Open them again any time."
    end
    if not IsInGroup() or not SQ.PugRoster.CanRunLoot() then return false, "Lead a group or be its master looter." end
    local sheet = sr.ActiveSheet()
    if LR.Theirs() or sheet and sheet.live then
        local ok, message = LR.TakeOver()
        if not ok then return false, message end
        if LR.IsOpen() then
            if not quiet then sr.PostLinks(sr.ActiveSheet()) end
            return true, "SideQuest has the picks now. SideQuest and LootReserve players can still pick."
        end
        sheet = sr.ActiveSheet()
    end
    if not sheet then return false, "Start or import a sheet first." end
    if session and session.accepting then return false, session.host .. " is already taking picks." end
    local again = host ~= nil and host.code == sheet.code
    if again then
        host.accepting = true
    else
        host = { code = sheet.code, start = GetServerTime(), accepting = true, out = {}, chatting = {}, told = {} }
    end
    host.length = seconds and seconds > 0 and seconds or nil
    host.ends = host.length and GetServerTime() + host.length or nil
    host.sent = snapshot(sheet)
    remember()
    -- Someone will ask for an item by name (ReserveChat.lua). Have the names here by then.
    for _, id in ipairs(LR.Items(sheet)) do
        if not SQ.GetItemInfo(id) and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end
    end
    sendInfo(nil, true)
    if not quiet then sr.PostLinks(sheet, again) end
    startTimer()
    changed()
    return true, "Picks are open. SideQuest and LootReserve players can pick now."
end

local WHY = { class = RESERVE.class, usable = RESERVE.usable, full = RESERVE.full }

-- Players reserving in chat can't see who else wants their item, so tell them. Off unless the leader turned it on.
local function tellOthers(sheet, character, id)
    local once = character .. id -- someone who keeps changing their mind doesn't whisper everyone again
    if not SideQuestDB.softres.contested or sheet.blind or host.told[once] then return end
    host.told[once] = true
    local reservers, name, link = sr.Reservers(sheet, id), SQ.GetItemInfo(id)
    for _, r in ipairs(reservers) do
        if r.character ~= character and host.chatting[r.character] then
            SQ.SendWhisper(r.character, wire(character) .. " also reserved " .. (link or name or SQ.ItemName(id)) .. ". "
                .. #reservers .. " of you have it now.")
        end
    end
end

-- (LootReserve result, message) for `character` taking `id`.
local function take(character, id)
    local sheet = hostSheet()
    if not sheet or not host.accepting then return RESERVE.closed end
    if sr.IsHard(sheet, id) then return RESERVE.item end
    if sr.IsOpen(sheet, id) then return RESERVE.item, "Nobody can reserve that one. Everyone rolls for it." end
    local member = memberOf(character)
    local entry = sr.EntryFor(sheet, character)
    local blocked = sr.Blocked(sheet, member or { class = entry and entry.class }, entry, id)
    if blocked == "copies" then return sheet.allow_double and RESERVE.copies or RESERVE.already end
    if blocked then return WHY[blocked] end
    if left(sheet, entry, character) == 0 then
        return entry and character ~= me() and sr.IsKept(sheet, character) and RESERVE.kept or RESERVE.limit
    end
    host.out[character] = nil
    host.asked = character
    local ok, message = sr.ChangePick(sheet, { id = id, name = SQ.ItemName(id) }, character, false, "Picked in game")
    host.asked = nil
    if ok and not (entry and count(entry.items, id) > 1) then tellOthers(sheet, character, id) end
    return ok and RESERVE.ok or RESERVE.closed, message
end

local function drop(character, id)
    local sheet = hostSheet()
    if not sheet or not host.accepting then return CANCEL.closed end
    local entry = sr.EntryFor(sheet, character)
    if not entry or count(entry.items, id) == 0 then return CANCEL.none end
    if character ~= me() and sr.IsKept(sheet, character) then return CANCEL.kept end
    host.asked = character
    local ok, message = sr.ChangePick(sheet, { id = id }, entry.character, true)
    host.asked = nil
    return ok and CANCEL.ok or CANCEL.closed, message
end

local function opt(character, out)
    host.out[character] = out or nil
    remember()
    sync()
    changed()
end

-- What a player hears about a refused request: their own remaining picks, from the sheet as it is now.
local function remaining(character)
    local sheet = hostSheet()
    return sheet and shown(sheet, sr.EntryFor(sheet, character), character) or 0
end

local hosting = {
    [OP.Hello] = function(member, raw)
        send(raw, OP.Version, "0", "0") -- older than any real one, so nobody is told to update
        sendInfo(member.character, true)
    end,
    [OP.ReserveItem] = function(member, raw, p)
        local id = tonumber(p[1])
        if not id then return end
        local result = take(member.character, id)
        if result ~= RESERVE.ok then
            send(raw, OP.ReserveResult, id, result, remaining(member.character), false)
        end
    end,
    [OP.CancelReserve] = function(member, raw, p)
        local id = tonumber(p[1])
        if not id then return end
        local result = drop(member.character, id)
        if result ~= CANCEL.ok then
            local now = remaining(member.character)
            send(raw, OP.CancelResult, id, result, now, 1, false)
            -- LootReserve closes its whole window on that answer. They may still have picks to make.
            if result == CANCEL.kept and now ~= "#" then sendInfo(member.character) end
        end
    end,
    [OP.OptOut] = function(member, raw) opt(member.character, true); send(raw, OP.OptResult, 0, false); send(raw, OP.OptInfo, true) end,
    [OP.OptIn] = function(member, raw) opt(member.character, false); send(raw, OP.OptResult, 0, false); send(raw, OP.OptInfo, false) end,
}

--------------------------------------------------------------------------
-- Guest: picks someone else has open, in SideQuest or LootReserve.
--------------------------------------------------------------------------

local function mirror()
    local entries, index = {}, {}
    for _, id in ipairs(LR.Union(session.items, {})) do
        for _, character in ipairs(session.items[id]) do
            local entry = index[character]
            if not entry then
                entry = { character = character, items = {} }
                index[character], entries[#entries + 1] = entry, entry
            end
            table.insert(entry.items, id)
        end
    end
    sr.Mirror({ start = session.start, host = session.host, raid = session.raid, reserves = session.max,
        allow_double = session.multi > 1, hard = session.hard, entries = entries })
end

local function conditions(text)
    local hard, custom, classes, caps, open = {}, {}, {}, {}, {}
    for _, row in ipairs(list(text, ";")) do
        local id, packed = row:match("^(%d+)=(.*)$")
        id = tonumber(id)
        if id and packed == "-N" then open[id] = true
        elseif id and packed:find("-", 1, true) then hard[id] = true
        elseif id and packed:find("+", 1, true) then custom[id] = true end
        if id then classes[id], caps[id] = tonumber(packed:match("C(%d+)")), tonumber(packed:match("L(%d+)")) end
    end
    return hard, custom, classes, caps, open
end

local function onSessionInfo(member, raw, p)
    if not (UnitIsGroupLeader(member.unit) or SQ.PugRoster.IsMasterLooter(member.unit)) then return end
    if host and host.accepting then return end -- ours is open
    local start = tonumber(p[2])
    if not start or (session and session.host ~= member.character and session.start > start) then return end
    local s = { host = member.character, raw = raw, start = start, accepting = p[3] == "1", items = {}, left = 0, max = 0,
        blind = p[11] == "1", multi = math.max(1, tonumber(p[12]) or 1), total = tonumber(p[14]) or 0,
        missing = tonumber(p[15]) or 0 }
    local duration = tonumber(p[6]) or 0
    if (tonumber(p[7]) or 0) > 0 and duration > 0 then s.ends = GetServerTime() + math.floor(duration) end
    local names, mine = {}, me()
    for _, row in ipairs(list(p[4], ";")) do
        local name, now, max = row:match("^(.-)=([^,]*),?(%d*)$")
        names[#names + 1] = name and SQ.NormalizeName(name) or "?"
        if name and names[#names] == mine then
            s.left, s.max, s.locked = tonumber(now) or 0, tonumber(max) or 0, now == "#"
        end
    end
    local raids = list(p[5], ";")
    s.raid = #raids == 1 and RAID[tonumber(raids[1])] or nil
    s.raids = {}
    for _, id in ipairs(raids) do s.raids[#s.raids + 1] = RAID[tonumber(id)] end
    for _, row in ipairs(list(p[8], ";")) do
        local id, who = row:match("^(%d+)=(.*)$")
        id = tonumber(id)
        if id then
            s.items[id] = {}
            for _, ref in ipairs(list(who, ",")) do
                table.insert(s.items[id], names[tonumber(ref)] or SQ.NormalizeName(ref))
            end
        end
    end
    s.hard, s.custom, s.classes, s.caps, s.openRoll = conditions(p[9] or "")
    for _, row in ipairs(list(p[13], ";")) do
        local name, out = row:match("^(.-)=(%d)")
        if name and SQ.NormalizeName(name) == mine then s.out = out == "1" end
    end
    session, pending = s, {}
    local key = s.host .. s.start
    if not seen[key] then
        seen[key] = true
        -- LootReserve whispers chat instructions to anyone it hasn't heard a current version from.
        if not loaded() then send(raw, OP.Hello) end
        if s.accepting then
            SQ.Print(wire(s.host) .. " opened soft reserves" .. (s.raid and " for " .. s.raid or "")
                .. ". Pick yours in /sq sr > Pick items.")
            if not loaded() then SQ.Fire("SQ_RESERVES_OPENED", true) end
        end
    end
    mirror()
    changed()
end

local function result(id, code, now, ok, text)
    pending[id] = nil
    session.locked, session.left = now == "#", tonumber(now) or 0
    if code == 0 then session.out = nil end
    LR.note = code ~= ok and (REFUSED[code] or "That didn't work.") or text
    LR.noteBad = code ~= ok
    changed()
end

local visiting = {
    [OP.SessionStop] = function() session.accepting = false; changed() end,
    [OP.SessionReset] = function() session = nil; sr.EndMirror(); changed() end,
    [OP.ReserveResult] = function(p)
        local id = tonumber(p[1])
        result(id, tonumber(p[2]), p[3], 0, p[4] == "1" and "The leader reserved " .. SQ.ItemName(id) .. " for you."
            or "Reserved " .. SQ.ItemName(id) .. ".")
    end,
    [OP.CancelResult] = function(p)
        local id, code = tonumber(p[1]), tonumber(p[2])
        local forced = code == CANCEL.forced
        if code == 6 then code = 5 elseif code == 8 then code = 9 end -- its cancel codes differ from its reserve codes
        result(id, forced and 0 or code, p[3], 0, forced and "The leader removed your reserve on " .. SQ.ItemName(id) .. "."
            or "Removed " .. SQ.ItemName(id) .. ".")
    end,
    [OP.ReserveInfo] = function(p)
        local id = tonumber(p[1])
        if not id then return end
        local names = list(p[2], ",")
        for i, name in ipairs(names) do names[i] = SQ.NormalizeName(name) end
        session.items[id] = #names > 0 and names or nil
        session.total, session.missing = tonumber(p[3]) or session.total, tonumber(p[4]) or session.missing
        mirror()
        changed()
    end,
    [OP.OptInfo] = function(p) session.out = p[1] == "1" or nil; changed() end,
    [OP.Totals] = function(p)
        session.total, session.missing = tonumber(p[1]) or 0, tonumber(p[2]) or 0
        changed()
    end,
}

--------------------------------------------------------------------------
-- Rolls: a popup for players who have LootReserve, and theirs for us.
--------------------------------------------------------------------------

local SELF = "SQ" -- a field LootReserve ignores, so SideQuest players don't get the same roll twice

--- Shows LootReserve's roll popup. call = { id, players = { character, once per roll they have }, reserved, stages,
-- seconds }. It takes a reserve roll only from the host of its session; anything else is an "offer" to roll.
function LR.CallRoll(call)
    local names, reserved = {}, call.reserved and hostSheet() ~= nil
    for i, character in ipairs(call.players) do names[i] = wire(character) end
    local stages = call.stages or call.reserved and not reserved and { "Reserved" } or {}
    send(nil, OP.RequestRoll, call.id .. ",0", table.concat(names, ","), not reserved, string.format("%.2f", call.seconds),
        call.seconds, table.concat(stages, ","), false, #stages > 1, false, SELF)
end

--- Closes that popup.
function LR.EndRoll()
    send(nil, OP.RequestRoll, "0,0", "", true, "0.00", 0, "", false, false, false, SELF)
end

--- Tells LootReserve players who won, for its win and loss messages.
function LR.SayWinner(id, winner, losers, value, reserved)
    local names = {}
    for i, character in ipairs(losers) do names[i] = wire(character) end
    reserved = reserved and hostSheet() ~= nil
    send(nil, OP.SendWinner, id .. ",0", wire(winner), table.concat(names, ","), value or "", not reserved, "", false, SELF)
end

--- Passes on a roll a LootReserve host called.
function LR.PassRoll(character, id) send(address(character), OP.PassRoll, id .. ",0") end

--------------------------------------------------------------------------
-- Receiving.
--------------------------------------------------------------------------

local pieces = {}
local function onMessage(prefix, text, channel, sender)
    text, sender = SQ.Unsecret(text), SQ.Unsecret(sender)
    if not text or not sender or not IsInGroup() then return end
    local mark, rest = text:match("^([\001-\009])(.*)$")
    if mark then
        local key = prefix .. "\t" .. channel .. "\t" .. sender
        if mark == "\001" then pieces[key] = { rest }; return end
        if mark ~= "\004" then
            local got = pieces[key]
            if not got then return end
            got[#got + 1] = rest
            if mark ~= "\003" then return end
            pieces[key] = nil
            rest = table.concat(got)
        end
        text = rest
    end
    local member = memberOf(sender)
    if not member or member.character == me() then return end
    local op, params = decode(text)
    if not op then return end
    if op == OP.Version then
        if session and session.host == member.character and not loaded() and params[1] ~= "0" then
            send(sender, OP.Version, params[1], "0")
        end
    elseif op == OP.SessionInfo then
        onSessionInfo(member, sender, params)
    elseif op == OP.RequestRoll or op == OP.SendWinner then
        -- LootReserve on this computer shows its own popup, and SideQuest's calls are read from chat (RollWatch.lua).
        if not loaded() and params[op == OP.RequestRoll and 10 or 8] ~= SELF then
            SQ.Fire(op == OP.RequestRoll and "SQ_LR_ROLL" or "SQ_LR_WINNER", member, params)
        end
    elseif op == OP.PassRoll then
        SQ.Fire("SQ_LR_PASS", member.character, tonumber((params[1] or ""):match("^%d+")))
    elseif hosting[op] then
        if hostSheet() then hosting[op](member, sender, params) end
    elseif visiting[op] and session and session.host == member.character then
        visiting[op](params)
    end
end

local listener = CreateFrame("Frame")
listener:SetScript("OnEvent", function(_, _, prefix, text, channel, sender)
    if type(prefix) == "string" and prefix:sub(1, #PREFIX) == PREFIX then onMessage(prefix, text, channel, sender) end
end)

local registered, greeted = false, false
local function enterGroup()
    if not IsInGroup() then
        greeted = false
        return
    end
    if not registered then
        registered = true
        for i = 0, PREFIXES do C_ChatInfo.RegisterAddonMessagePrefix(PREFIX .. (i > 0 and i or "")) end
        listener:RegisterEvent("CHAT_MSG_ADDON")
    end
    if not greeted then
        greeted = true
        -- Whoever has picks open answers with them. LootReserve asks for itself.
        C_Timer.After(3, function() if not loaded() and not host then send(nil, OP.Hello) end end)
    end
end

-- LootReserve on this computer, running its own session: read it instead of listening to ourselves.
function LR.Theirs()
    local server = loaded() and _G.LootReserve.Server
    local s = server and server.CurrentSession
    return s and s.AcceptingReserves and s or nil
end

local function readTheirs()
    local s = _G.LootReserve.Server.CurrentSession
    if not s then return sr.EndMirror() end
    local entries, hard, settings = {}, {}, s.Settings or {}
    for name, member in pairs(s.Members or {}) do
        if #(member.ReservedItems or {}) > 0 then
            local items = {}
            for i, id in ipairs(member.ReservedItems) do items[i] = id end
            entries[#entries + 1] = { character = SQ.NormalizeName(name), items = items }
        end
    end
    table.sort(entries, function(a, b) return a.character < b.character end)
    for id, c in pairs(s.ItemConditions or {}) do if c.Hidden or c.BossHidden then hard[id] = true end end
    local raids = settings.LootCategories or {}
    sr.Mirror({ start = s.StartTime or 0, host = me(), raid = #raids == 1 and RAID[raids[1]] or nil,
        reserves = settings.MaxReservesPerPlayer or 2, allow_double = (settings.Multireserve or 1) > 1, hard = hard,
        entries = entries })
end

--- Moves the picks from LootReserve on this computer into SideQuest: its sheet becomes an ordinary one, its session
-- ends without a word in chat, and ours goes on with the same limits and the time that was left.
function LR.TakeOver()
    local sheet, server = nil, loaded() and _G.LootReserve.Server
    for _, s in ipairs(sr.Sheets()) do if s.live then sheet = s end end
    if sheet and sheet.host ~= me() then
        return false, wire(sheet.host) .. " is taking these picks. Ask them to change one."
    end
    if not IsInGroup() or not SQ.PugRoster.CanRunLoot() then return false, "Lead a group or be its master looter." end
    local s = server and server.CurrentSession
    if not s then
        if sheet then sheet.live = nil end
        return true
    end
    local roll = server.RequestedRoll
    if roll and not roll.Custom and not roll.RaidRoll then return false, "Finish the roll in LootReserve first." end
    if not sheet then
        readTheirs()
        for _, m in ipairs(sr.Sheets()) do if m.live then sheet = m end end
    end
    local open, settings = s.AcceptingReserves == true, s.Settings or {}
    local seconds = open and (s.Duration or 0) > 0 and math.max(1, math.ceil(s.Duration)) or nil
    s.AcceptingReserves = false -- it won't end a session that still takes picks
    pcall(server.ResetSession, server)
    if server.CurrentSession then
        s.AcceptingReserves = open
        return false, "LootReserve is holding on to these picks. Stop its session, then try again."
    end
    if not sheet then return true end
    sheet.live, sheet.host, sheet.taken = nil, nil, true
    sheet.keep, sheet.blind = settings.Lock or nil, settings.Blind or nil
    sheet.usable = settings.Equip or nil
    for name, member in pairs(s.Members or {}) do
        if (tonumber(member.ReservesDelta) or 0) > 0 then
            sheet.extra = sheet.extra or {}
            sheet.extra[SQ.NormalizeName(name)] = member.ReservesDelta
        end
    end
    if open and sheet == sr.ActiveSheet() then
        LR.SetOpen(true, seconds, true)
        -- Its goodbye can arrive after our hello, and would clear the players' windows.
        local mine = host
        C_Timer.After(4, function() if mine and host == mine and mine.accepting then sendInfo(nil, true) end end)
    else
        SQ.Fire("SQ_SOFTRES_CHANGED")
    end
    return true, "SideQuest has the picks now."
end

--------------------------------------------------------------------------
-- For the window.
--------------------------------------------------------------------------

--- What the pick window shows, or nil when nobody has a sheet open: { host, mine, accepting, raids, left, max, locked,
-- out, multi, total, missing, hard(id), openRoll(id), names(id), custom }.
function LR.View()
    local sheet = hostSheet()
    if not sheet and not session and sr.ActiveSheet() and IsInGroup() and SQ.PugRoster.CanRunLoot()
        and (not sr.ActiveSheet().live or sr.ActiveSheet().host == me()) then
        sheet = sr.ActiveSheet() -- not open yet: the leader can already set hard reserves and pick
    end
    if sheet then
        local s = host and host.sent or nil
        local entry = sr.EntryFor(sheet, me())
        return { mine = true, host = me(), sheet = sheet, accepting = LR.IsOpen(), raids = { sheet.raid },
            left = left(sheet, entry, me()), max = sr.PickLimit(sheet, entry, me()), multi = multi(sheet),
            ends = LR.IsOpen() and host.ends or nil, out = host and host.out[me()], total = s and s.total or 0, missing = s and s.missing or 0, custom = sheet.items,
            hard = function(id) return sr.IsHard(sheet, id) end, openRoll = function(id) return sr.IsOpen(sheet, id) end,
            classes = function(id) return sr.Classes(sheet, id) end, cap = function(id) return sr.Cap(sheet, id) end,
            names = function(id)
                local names = {}
                for _, r in ipairs(sr.Reservers(sheet, id)) do
                    for _ = 1, r.count do names[#names + 1] = r.character end
                end
                return names
            end }
    end
    if not session then return end
    local custom = {}
    for _, t in ipairs({ session.custom, session.items }) do for id in pairs(t) do custom[id] = true end end
    return { host = session.host, accepting = session.accepting, raids = session.raids, left = session.left,
        max = session.max, locked = session.locked, out = session.out, multi = session.multi, total = session.total,
        missing = session.missing, blind = session.blind, custom = custom, ends = session.accepting and session.ends or nil,
        hard = function(id) return session.hard[id] == true end, cap = function(id) return session.caps[id] end,
        openRoll = function(id) return session.openRoll[id] == true end,
        classes = function(id)
            local mask, classes = session.classes[id] or 0, {}
            for _, class in ipairs(SQ.PugRoster.CLASSES) do
                if mask % (CLASS_BIT[class] * 2) >= CLASS_BIT[class] then classes[#classes + 1] = class end
            end
            return #classes > 0 and classes or SQ.PugRoster.ItemClasses(id)
        end,
        names = function(id) return session.items[id] or {} end }
end

--- Copies of `id` you have reserved.
function LR.Mine(view, id) return count(view.names(id), me()) end

local function ask(op, id)
    if not session or not session.accepting then return false, "Picks are closed right now." end
    if session.locked then return false, REFUSED[9] end
    pending[id] = true
    C_Timer.After(10, function()
        if pending[id] then
            pending[id] = nil
            LR.note, LR.noteBad = "No answer from " .. wire(session and session.host or "the host") .. ". Try again.", true
            changed()
        end
    end)
    send(session.raw, op, id)
    changed()
    return true
end

function LR.Pending(id) return pending[id] == true end

--- Reserves `id` for you: on your own sheet right away, otherwise the host answers.
function LR.Pick(id)
    local view = LR.View()
    if not view then return false, "No reserves are open." end
    if not view.mine then return ask(OP.ReserveItem, id) end
    if view.hard(id) then return false, REFUSED[5] end
    return sr.ChangePick(view.sheet, { id = id, name = SQ.ItemName(id) }, me(), false, "Picked in game")
end

function LR.Unpick(id)
    local view = LR.View()
    if not view then return false, "No reserves are open." end
    if not view.mine then return ask(OP.CancelReserve, id) end
    local entry = sr.EntryFor(view.sheet, me())
    if not entry then return false, "No matching reserve." end
    return sr.ChangePick(view.sheet, { id = id }, entry.character, true)
end

--- "I don't want to reserve anything" (or the opposite), so the leader stops waiting for you.
function LR.Pass(out)
    if hostSheet() then
        opt(me(), out)
        return true
    end
    if not session then return false, "No reserves are open." end
    send(session.raw, out and OP.OptOut or OP.OptIn)
    return true
end

--------------------------------------------------------------------------
-- For chat commands (ReserveChat.lua).
--------------------------------------------------------------------------

LR.Wire, LR.Address = wire, address

--- The sheet we host, and whether it takes picks right now.
function LR.Hosting()
    local sheet = hostSheet()
    return sheet, sheet ~= nil and host.accepting
end

--- Whether we could open picks here: in a group we run, with nobody else taking them.
function LR.CanHost()
    return IsInGroup() and SQ.PugRoster.CanRunLoot() and not LR.Theirs() and not (session and session.accepting)
end

--- The group member who has picks open, when that isn't us.
function LR.Host() return session and session.host end

--- True while anyone in the group takes picks in game, so the approval inbox stays out of it.
function LR.Taking() return LR.IsOpen() or session ~= nil and session.accepting or LR.Theirs() ~= nil end

--- Reserves or cancels one copy of `id` for a player who asked in chat: the same checks as their own click.
function LR.Take(character, id)
    if host then host.chatting[character] = true end
    local code, message = take(character, id)
    if code == RESERVE.ok then return true end
    return false, message or REFUSED[code]
end
function LR.Drop(character, id)
    local code, message = drop(character, id)
    if code == CANCEL.ok then return true end
    return false, message or code == CANCEL.none and "You don't have that one." or code == CANCEL.kept and REFUSED[9]
        or REFUSED[3]
end
LR.Opt = opt

--- What can be picked by name on `sheet`: its raid's loot and anything added to it.
function LR.Items(sheet)
    return LR.Union(raidItems[sheet.raid] or {}, sheet.items)
end

--------------------------------------------------------------------------
-- Events.
--------------------------------------------------------------------------

SQ.On("SQ_SOFTRES_CHANGED", function()
    if not host then return end
    if not hostSheet() then return closeHost() end
    sync(host.asked)
end)
SQ.On("SQ_SOFTRES_ACTIVE_CHANGED", function() if host and not hostSheet() then closeHost() end end)
SQ.On("SQ_SOFTRES_IMPORTED", function() if host and not hostSheet() then closeHost() end end)

local function onRoster()
    enterGroup()
    if session and (not IsInGroup() or not memberOf(session.host)) then
        session, pending = nil, {}
        sr.EndMirror()
        changed()
    end
    if host then
        if not IsInGroup() then closeHost(true)
        elseif not SQ.PugRoster.CanRunLoot() then closeHost()
        else sync() end
    end
end
SQ.On("GROUP_ROSTER_UPDATE", onRoster)
SQ.On("GROUP_LEFT", onRoster)
SQ.On("PARTY_LOOT_METHOD_CHANGED", onRoster)
SQ.RegisterGameEvent("GROUP_ROSTER_UPDATE")
SQ.RegisterGameEvent("GROUP_LEFT")

-- A leader types /reload to send the sheet to the website. The picks stay open through it.
SQ.On("PLAYER_ENTERING_WORLD", function()
    enterGroup()
    if loaded() and _G.LootReserve.RegisterListener then
        pcall(_G.LootReserve.RegisterListener, _G.LootReserve, "RESERVES", "SideQuest", function() pcall(readTheirs) end)
    end
    local open, sheet = SideQuestDB.softres.open, sr.ActiveSheet()
    if host or not open then return end
    C_Timer.After(2, function()
        sheet = sr.ActiveSheet()
        if host or not sheet or sheet.code ~= open.code or not IsInGroup() or not SQ.PugRoster.CanRunLoot() then
            SideQuestDB.softres.open = nil
            return
        end
        host = { code = open.code, start = open.start, accepting = open.accepting, out = open.out or {}, chatting = {}, told = {},
            ends = open.ends, length = open.length }
        host.sent = snapshot(sheet)
        sendInfo()
        startTimer()
        changed()
    end)
end)
SQ.RegisterGameEvent("PLAYER_ENTERING_WORLD")

function LR.Reset() -- for tests
    host, session, pending, seen, queue, pieces, draining = nil, nil, {}, {}, {}, {}, false
    greeted, LR.note, LR.noteBad = false, nil, nil
end

return LR
