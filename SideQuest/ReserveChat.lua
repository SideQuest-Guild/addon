-- SideQuest/ReserveChat.lua
-- Reserving in chat while picks are open: !reserve, !cancel, !myreserves, !reserves and !opt, the commands LootReserve
-- answers. Whisper the leader or the master looter, or type in group chat. Picks go straight onto the sheet with the
-- same checks as a click. Whoever gets the whisper but doesn't have the sheet passes it to the one who does.

local SQ, Chat = SideQuest, {}
SQ.ReserveChat = Chat
local lr, sr = SQ.LootReserve, SQ.SoftRes

local WORDS = {
    reserve = "reserve", res = "reserve", sr = "reserve", softres = "reserve",
    cancel = "cancel", cancelreserve = "cancel", cancelres = "cancel", unreserve = "cancel", unres = "cancel",
    rescancel = "cancel", reservecancel = "cancel", remove = "cancel",
    myreserves = "mine", myreserve = "mine", myreserved = "mine", myres = "mine", mysr = "mine",
    reserves = "list", reserved = "list", reserver = "list", reservers = "list",
    optin = "in", optout = "out",
}
-- These also start ordinary whispers ("res me", "reserved for you"), so without a ! they need an item link.
local NEEDS_BANG = { res = true, reserved = true, reserver = true, reservers = true, softres = true }
local MAX_COUNT, MAX_LINES, MAX_LISTED = 12, 3, 5
local LINK = "|c[^|]*|Hitem:(%d+)[^|]*|h.-|h|r"

--- { do_, items = { { id, count } }, name, count, bang } for a chat line, or nil when it isn't a command.
function Chat.Parse(text, whisper)
    local mark, body = text:match("^%s*([!\194\161]*)%s*(.-)%s*$")
    local bang = mark:find("!", 1, true) ~= nil or mark:find("\194\161", 1, true) ~= nil
    if not bang and not whisper or body == "" then return end
    local word, rest = body:match("^(%a+)%f[%A]%s*(.*)$")
    word = word and word:lower()
    if word == "opt" then
        local way = rest:lower():match("^(%a+)$")
        word, rest = way and "opt" .. way, ""
    end
    local command = { bang = bang, do_ = word and WORDS[word] }
    if not command.do_ then
        -- "!Dreampiercer", or a whisper that is nothing but item links.
        command.do_, command.guess, rest = "reserve", true, body
        if not bang and (body:gsub(LINK, ""):gsub("[%s%d,;xX%*%+&]", "")) ~= "" then return end
    end
    -- Links in any form the client or a web page gives, each replaced by a marker so names inside can't confuse counts.
    rest = rest:gsub(LINK, "\1%1\2"):gsub("|Hitem:(%d+)[^|]*|h.-|h", "\1%1\2"):gsub("https?://%S-item[=:/](%d+)%S*", "\1%1\2")
        :gsub("item:(%d+)[%d:%-]*", "\1%1\2")
    local items, from = {}, 1
    while true do
        local s, e, id = rest:find("\1(%d+)\2", from)
        if not s then break end
        local before, after = rest:sub(from, s - 1), rest:sub(e + 1):match("^[^\1]*")
        local last = not rest:find("\1", e + 1, true)
        local n = before:match("(%d+)%s*[xX%*]%s*$") or after:match("^%s*[xX%*]%s*(%d+)")
            or #items == 0 and before:match("(%d+)%s*$") or last and after:match("^%s*(%d+)%s*$")
        items[#items + 1] = { id = tonumber(id), count = math.max(1, math.min(MAX_COUNT, tonumber(n) or 1)) }
        from = e + 1
    end
    if #items > 0 then command.items = items; return command end
    if not bang and (command.guess or NEEDS_BANG[word]) then return end
    if rest:find("[|%c]") or #rest > 100 then command.unreadable = true; return command end
    if rest:match("^%d%d%d%d+$") then
        command.items = { { id = tonumber(rest), count = 1 } }
        return command
    end
    local n = rest:match("^[xX%*]?%s*(%d+)%s*[xX%*]?$")
    if n then command.count = math.min(MAX_COUNT, tonumber(n)); return command end
    local first, name = rest:match("^(%d+)%s*[xX%*]%s*(%D.*)$")
    if not first then first, name = rest:match("^(%d+)%s+(%D.*)$") end
    if not first then name, first = rest:match("^(.-)%s+[xX%*]?%s*(%d+)$") end
    name = (name or rest):gsub("^%[(.*)%]$", "%1")
    if name ~= "" then command.name, command.count = name, math.max(1, math.min(MAX_COUNT, tonumber(first) or 1)) end
    return command
end

local function me() return SQ.NormalizeUnit("player") end

local function label(id)
    local name, link = SQ.GetItemInfo(id)
    return link or (name or SQ.ItemName(id)):gsub("[|%c]", "")
end

-- `parts` joined with commas in as few whispers as fit. A link is never cut in half.
local function say(character, prefix, parts, suffix)
    local lines, line = {}, prefix
    for i, part in ipairs(parts or {}) do
        local joined = line .. (i > 1 and line ~= "" and ", " or "") .. part
        if #joined > 250 then
            lines[#lines + 1], line = line, part
        else
            line = joined
        end
    end
    if suffix and #line + #suffix > 250 then lines[#lines + 1], line = line, "" end
    lines[#lines + 1] = line .. (suffix or "")
    for i = 1, math.min(MAX_LINES, #lines) do
        local text = SQ.Utf8Cut(lines[i]:match("^%s*(.-)%s*$"), 255)
        if character == me() then SQ.Print(text) else SQ.SendWhisper(character, text) end
    end
end

local function counted(order, counts)
    local parts = {}
    for i, id in ipairs(order) do parts[i] = label(id) .. (counts[id] > 1 and " x" .. counts[id] or "") end
    return parts
end

local function tally(ids)
    local order, counts = {}, {}
    for _, id in ipairs(ids) do
        if not counts[id] then order[#order + 1] = id end
        counts[id] = (counts[id] or 0) + 1
    end
    return order, counts
end

-- "1 of 3 left."
local function remaining(sheet, character)
    local entry = sr.EntryFor(sheet, character)
    local limit = sr.PickLimit(sheet, entry, character)
    return math.max(0, limit - (entry and #entry.items or 0)) .. " of " .. limit .. " left."
end

-- IDs whose name fits, an exact name alone. Second result: some names haven't arrived from the server yet.
local function matching(sheet, ids, wanted)
    local found, waiting = {}, false
    wanted = wanted:lower()
    for _, id in ipairs(ids) do
        local name = sheet.items[id] and sheet.items[id].name or SQ.GetItemInfo(id)
        if not name then
            waiting = true
            if C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end
        elseif name:lower() == wanted then
            return { id }
        elseif name:lower():find(wanted, 1, true) then
            found[#found + 1] = id
        end
    end
    return found, waiting
end

-- How contested the item just reserved is.
local function others(sheet, character, id)
    if sheet.blind then return "" end
    local entry, names = sr.EntryFor(sheet, character), {}
    for _, r in ipairs(sr.Reservers(sheet, id)) do
        if not entry or r.character ~= entry.character then
            names[#names + 1] = r.character:gsub("-", " ", 1) .. (r.count > 1 and " x" .. r.count or "")
        end
    end
    if #names == 0 then return " You're the only one so far." end
    return #names > 3 and " " .. #names .. " others have it too." or " Also reserved by " .. table.concat(names, ", ") .. "."
end

local function reserve(sheet, character, items)
    local got, refused = {}, {}
    for _, item in ipairs(items) do
        for _ = 1, item.count do
            local ok, reason = lr.Take(character, item.id)
            if not ok then
                refused[#refused + 1] = label(item.id) .. ": " .. reason
                break
            end
            got[#got + 1] = item.id
        end
    end
    if #got > 0 then
        local order, counts = tally(got)
        say(character, "Reserved ", counted(order, counts), ". " .. remaining(sheet, character)
            .. (#order == 1 and others(sheet, character, got[1]) or "") .. (character ~= me() and sr.IsKept(sheet, character) and " Picks are locked once made, so ask me to change one." or ""))
    end
    if #refused > 0 then
        local text = table.concat(refused, " ")
        if #text <= 250 then say(character, text) else for i = 1, math.min(MAX_LINES, #refused) do say(character, refused[i]) end end
    end
end

local function cancel(sheet, character, items)
    local gone, refused = {}, nil
    for _, item in ipairs(items) do
        for _ = 1, item.count do
            local ok, reason = lr.Drop(character, item.id)
            if not ok then
                -- "!cancel x2" on a single pick still did what it could.
                if gone[#gone] ~= item.id then refused = label(item.id) .. ": " .. reason end
                break
            end
            gone[#gone + 1] = item.id
        end
    end
    if #gone > 0 then say(character, "Removed ", counted(tally(gone)), ". " .. remaining(sheet, character)) end
    if refused then say(character, refused) end
end

local function mine(sheet, character)
    local entry = sr.EntryFor(sheet, character)
    if not entry then return say(character, "You have no reserves yet. " .. remaining(sheet, character)) end
    say(character, "Your reserves: ", counted(tally(entry.items)), ". " .. remaining(sheet, character))
end

local function who(sheet, character, ids)
    for i = 1, math.min(MAX_LISTED, #ids) do
        local names = {}
        for j, r in ipairs(sr.Reservers(sheet, ids[i])) do
            names[j] = r.character:gsub("-", " ", 1) .. (r.count > 1 and " x" .. r.count or "")
        end
        local item = label(ids[i])
        if #names > 0 then say(character, item .. ": ", names)
        else say(character, item .. ": " .. (sr.IsHard(sheet, ids[i]) and sr.HardLabel(sheet, ids[i]):lower()
            or sr.IsOpen(sheet, ids[i]) and sr.OPEN:lower() or "nobody") .. ".") end
    end
end

local function usage(character, text)
    say(character, text .. " Whisper !reserve with the item link or part of its name.")
end

local function run(character, command, tries)
    local sheet, accepting = lr.Hosting()
    if not sheet then return end
    local doing = command.do_
    if doing == "reserve" and not command.items and not command.name and not command.count and not command.unreadable then
        doing = "mine" -- "!sr" alone
    end
    if doing == "in" or doing == "out" then
        if not accepting then return say(character, "Picks are closed right now.") end
        lr.Opt(character, doing == "out")
        return say(character, doing == "out" and "Got it, no reserves for you. Whisper !opt in to change that."
            or "You're picking again. " .. remaining(sheet, character))
    elseif doing == "mine" then
        if SideQuestDB.softres.lookup ~= false then mine(sheet, character) end
        return
    end
    if doing ~= "list" and not accepting then
        if not command.guess then say(character, "Picks are closed right now.") end
        return
    end
    if command.unreadable then return usage(character, "I couldn't read that.") end
    local entry = sr.EntryFor(sheet, character)
    if doing == "cancel" and not command.items and not command.name then
        if not entry then return say(character, "You have no reserves to cancel.") end
        local items = {}
        for i = #entry.items, math.max(1, #entry.items - (command.count or 1) + 1), -1 do
            items[#items + 1] = { id = entry.items[i], count = 1 }
        end
        return cancel(sheet, character, items)
    end
    if doing == "list" and sheet.blind and character ~= me() then
        return say(character, "Picks are hidden from each other. Whisper !myreserves to see yours.")
    end
    if doing == "list" and not command.items and not command.name then
        local ids, had = {}, {}
        for _, e in ipairs(sheet.entries) do
            for _, id in ipairs(e.items) do if not had[id] then had[id] = true; ids[#ids + 1] = id end end
        end
        if #ids == 0 then return say(character, "Nobody has reserved anything yet.") end
        if #ids > MAX_LISTED then
            return say(character, #ids .. " items are reserved, too many to whisper. Ask about one: !reserves [item].")
        end
        return who(sheet, character, ids)
    end
    local items = command.items
    if not items then
        if not command.name or #command.name < 3 then
            if command.bang and not command.guess then usage(character, "Use at least 3 letters of the name.") end
            return
        end
        local own = doing == "cancel" and entry and tally(entry.items)
        local ids, waiting = matching(sheet, own or lr.Items(sheet), command.name)
        if waiting and #ids ~= 1 and (tries or 0) < 3 then
            C_Timer.After(1, function() run(character, command, (tries or 0) + 1) end)
            return
        end
        if #ids == 0 then
            if not command.guess and command.bang then
                usage(character, doing == "cancel" and "You don't have a reserve like that."
                    or "I found nothing called that in " .. (sheet.raid or "this raid") .. ".")
            end
            return
        elseif #ids > 1 then
            local shown = { label(ids[1]), label(ids[2]) }
            return say(character, #ids .. " items match: ", shown, (#ids > 2 and " and " .. #ids - 2 .. " more" or "")
                .. ". Use more of the name, or link it.")
        end
        items = { { id = ids[1], count = command.count or 1 } }
    end
    if doing == "list" then
        local ids = {}
        for i, item in ipairs(items) do ids[i] = item.id end
        return who(sheet, character, ids)
    end
    (doing == "cancel" and cancel or reserve)(sheet, character, items)
end

--------------------------------------------------------------------------
-- Passing a whisper on, and receiving it.
--------------------------------------------------------------------------

-- Nobody gets the leader to whisper without end.
local recent = {}
local function flooding(character)
    local times, now = recent[character] or {}, GetTime()
    recent[character] = times
    while times[1] and now - times[1] > 10 do table.remove(times, 1) end
    if #times >= 8 then return true end
    times[#times + 1] = now
end

local relayed, relayID = {}, 0

local function relay(character, text, command)
    local host = lr.Host()
    relayID = relayID + 1
    local id = relayID
    relayed[id] = host
    -- Straight out: the shared queue can be minutes deep while a roster goes around.
    for _, piece in ipairs(SQ.Comm.ChunkMessage("SR_ASK", SideQuestJSON.encode({ id = id, player = character, text = text }))) do
        SQ.Comm.SendRaw(piece, "WHISPER", lr.Address(host))
    end
    C_Timer.After(5, function()
        if not relayed[id] then return end
        relayed[id] = nil
        -- LootReserve on the other side only listens to the player themselves.
        if command.bang or command.items then
            say(character, "I'm not the one taking picks. Whisper that to " .. lr.Wire(host) .. " instead.")
        end
    end)
end

local function memberOf(name)
    return SQ.PugRoster.Resolve(SQ.PugRoster.Members(), name)
end

SQ.On("SQ_COMM_MESSAGE", function(kind, payload, sender)
    if kind ~= "SR_ASK" and kind ~= "SR_GOT" or not IsInGroup() then return end
    local from = memberOf(sender)
    if not from or from.character == me() then return end
    if kind == "SR_GOT" then
        local id = tonumber(payload)
        if id and relayed[id] == from.character then relayed[id] = nil end
        return
    end
    if not lr.Hosting() or not (UnitIsGroupLeader(from.unit) or SQ.PugRoster.IsMasterLooter(from.unit)) then return end
    local ok, ask = pcall(SideQuestJSON.decode, payload)
    if not ok or type(ask) ~= "table" or type(ask.text) ~= "string" or #ask.text > 255 or type(ask.player) ~= "string"
        or type(ask.id) ~= "number" then return end
    local member, command = memberOf(ask.player), Chat.Parse(ask.text, true)
    if not member or not command then return end
    SQ.Comm.SendRaw("SR_GOT|1|1|" .. string.format("%d", ask.id), "WHISPER", lr.Address(from.character))
    if not flooding(member.character) then run(member.character, command) end
end)

local function onChat(whisper, text, sender, flags)
    text, sender, flags = SQ.Unsecret(text), SQ.Unsecret(sender), SQ.Unsecret(flags)
    if not text or not sender or flags == "GM" or flags == "DEV" or not IsInGroup() then return end
    local hosted, accepting = lr.Hosting()
    -- LootReserve on this computer answers for itself when it has the picks.
    if lr.Theirs() or not hosted and not (whisper and lr.Host() and SQ.PugRoster.CanRunLoot()) then return end
    if hosted and not accepting and sr.Listening() then return end -- the approval inbox has it
    local command = Chat.Parse(text, whisper)
    local member = command and memberOf(sender)
    if not member then return end
    local own = member.character == me()
    if whisper and own and not command.bang or flooding(member.character) then return end
    if hosted then run(member.character, command)
    elseif not own then relay(member.character, text, command) end
end

for _, event in ipairs({ "CHAT_MSG_WHISPER", "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_RAID",
    "CHAT_MSG_RAID_LEADER", "CHAT_MSG_RAID_WARNING", "CHAT_MSG_INSTANCE_CHAT", "CHAT_MSG_INSTANCE_CHAT_LEADER" }) do
    local whisper = event == "CHAT_MSG_WHISPER"
    SQ.On(event, function(text, sender, _, _, _, flags) onChat(whisper, text, sender, flags) end)
    SQ.RegisterGameEvent(event)
end

function Chat.Reset() recent, relayed = {}, {} end -- for tests

return Chat
