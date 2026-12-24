-- Officer reminders are local to the game. Never send these through guild news or announcements.
local SQ = SideQuest
local FORTNIGHT, QUIET = 14 * 86400, 600
local freshRoster, pending

local function officer()
    return SQ.IsGuildMember() == true and SQ.IsOfficer()
end

local function eligibleRank(rank)
    return rank == "New Arrival" or rank == "Adventurer"
end

-- Guild log times are rounded to hours. A later join supersedes any previous stint;
-- without a join, the first observation is a lower bound, not a guessed join date.
local function membershipChanges()
    local changes = {}
    for _, event in ipairs(SideQuestDB.guildLogHistory) do
        if event.kind ~= "invite" then
            local name = event.actor
            if event.kind == "remove" then name = event.target end
            if name and (not changes[name] or changes[name].at < event.at) then changes[name] = event end
        end
    end
    return changes
end

local function observe(snapshot)
    local records = SideQuestDB.recognition.members
    local changes = membershipChanges()
    local now = snapshot.taken_at
    for _, row in ipairs(snapshot.members) do
        local name, rank, level = row.character, SQ.Unsecret(row.rank), SQ.Unsecret(row.level)
        if name and eligibleRank(rank) then
            local r = records[name] or {}
            local change = changes[name]
            if change and change.at > (r.change or 0) then
                if r.since and change.at > r.since then r = {} end
                r.change = change.at
                if change.kind == "join" then r.since = change.at end
            end
            r.since = r.since or now
            if level and level > 0 then
                if r.level and r.level < 60 and level >= 60 then r.hit = now end
                r.level = level
            end
            r.observed = now
            records[name] = r
        elseif name and rank and rank ~= "" then
            records[name] = nil
        end
    end
    -- A filtered roster can omit offline members. Only prune from a complete sweep.
    if #snapshot.members >= GetNumGuildMembers() then
        for name, r in pairs(records) do
            if r.observed ~= now then records[name] = nil end
        end
    end
end

local function memberIndex()
    local byName = {}
    for _, member in ipairs(SideQuestDB.guild.members) do
        for _, char in ipairs(member.characters or {}) do
            if char.name then byName[char.name:lower()] = member end
        end
    end
    return byName
end

local function recommendation(name, rank, level, member)
    local r = SideQuestDB.recognition.members[name]
    if not r or not r.since or not eligibleRank(rank) or not level or level <= 0 then return end
    if member and member.main and member.main:lower() ~= name:lower() then return end
    local steps, regular
    for _, badge in ipairs(member and member.badges or {}) do
        if badge.id == "first_steps" then steps = true end
        if badge.id == "raid_regular" then regular = true end
    end
    local hit = level >= 60 and r.hit and not r.sixty and GetServerTime() - r.hit < 86400
    if level >= 60 and regular and not r.seasoned then
        return "seasoned", "Seasoned Adventurer (level 60 + Raid Regular)", hit
    end
    if rank == "New Arrival" and steps and GetServerTime() - r.since >= FORTNIGHT and not r.adventurer and not r.seasoned then
        return "adventurer", "Adventurer (14 days + First Steps)", hit
    end
    if hit then return "sixty", nil, true end
end

local function remember(name, kind, hit)
    local db = SideQuestDB.recognition
    local r = db.members[name] or {}
    db.members[name] = r
    r[kind] = true
    if hit or kind == "seasoned" then r.sixty = true end
end

-- One short officer-channel claim before speaking. Concurrent clients yield to the
-- alphabetically first sender; an officer who already saw the reminder vetoes repeats.
SQ.On("SQ_COMM_MESSAGE", function(kind, payload, sender, channel)
    if channel ~= "OFFICER" or (kind ~= "RANK_CHECK" and kind ~= "RANK_SEEN") or not officer() then return end
    local name, action = payload:match("^([^|]+)|(%a+)$")
    if not name or (action ~= "adventurer" and action ~= "seasoned" and action ~= "sixty") then return end
    local r = SideQuestDB.recognition.members[name]
    if kind == "RANK_SEEN" then
        if r then remember(name, action) end
    elseif r and r[action] then
        SQ.Comm.SendRaw("RANK_SEEN|" .. payload, "OFFICER")
    elseif pending and sender and sender < pending.sender then
        pending = nil
    end
end)

-- The visible /o message also reaches officers when addon traffic is blocked in an instance.
SQ.RegisterGameEvent("CHAT_MSG_OFFICER")
SQ.On("CHAT_MSG_OFFICER", function(text)
    text = SQ.Unsecret(text)
    if not text or not officer() then return end
    local name, body = text:match("^%[SideQuest%] ([^:]+): (.+)$")
    if not name then return end
    local hit = body:find("hit 60!", 1, true)
    local action = body:find("-> Seasoned Adventurer", 1, true) and "seasoned"
        or body:find("-> Adventurer", 1, true) and "adventurer" or hit and "sixty"
    if not action then return end
    remember(name, action, hit)
    SideQuestDB.recognition.lastPost = GetServerTime()
    pending = nil
end)

local function canPost()
    return officer() and SideQuestDB.settings.recognition ~= false
        and GetServerTime() - SideQuestDB.recognition.lastPost >= QUIET
end

local function post(claim)
    if pending ~= claim then return end
    pending = nil
    if not canPost() then return end
    -- The member may have left or been promoted while the roster was open or we were in combat.
    local name, rank, level = claim.name
    for i = 1, GetNumGuildMembers() do
        local raw, current, _, lvl = GetGuildRosterInfo(i)
        if SQ.NormalizeName(raw) == name then
            rank, level = SQ.Unsecret(current), SQ.Unsecret(lvl)
            break
        end
    end
    if not eligibleRank(rank) then return end
    local action, target, hit = recommendation(name, rank, level, memberIndex()[name:lower()])
    if action ~= claim.action then return end
    local body = hit and "hit 60! " or ""
    body = body .. (target and ("Review promotion: " .. rank .. " -> " .. target .. ".")
        or ("Currently " .. rank .. ". Check Raid Regular for Seasoned Adventurer."))
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    if send and send("[SideQuest] " .. name .. ": " .. body, "OFFICER") ~= false then
        remember(name, action, hit)
        SideQuestDB.recognition.lastPost = GetServerTime()
    end
end

local function review()
    if not freshRoster or freshRoster ~= SideQuestDB.roster or not canPost() or pending then return end
    local members = memberIndex()
    local choice
    for _, row in ipairs(freshRoster.members) do
        local name = row.character
        local action, _, hit = recommendation(name, SQ.Unsecret(row.rank), SQ.Unsecret(row.level), members[name:lower()])
        if action and (not choice or hit) then
            choice = { name = name, action = action, sender = SQ.NormalizeUnit("player") }
            if hit then break end
        end
    end
    if not choice or not choice.sender then return end
    pending = choice
    SQ.WhenOutOfCombat(function()
        if pending ~= choice then return end
        if not canPost() then pending = nil; return end
        SQ.Comm.SendRaw("RANK_CHECK|" .. choice.name .. "|" .. choice.action, "OFFICER")
        C_Timer.After(3, function() SQ.WhenOutOfCombat(function() post(choice) end) end)
    end)
end

SQ.On("SQ_ROSTER_UPDATED", function(snapshot)
    if not snapshot.members or #snapshot.members == 0 or not officer() then return end
    freshRoster = snapshot
    observe(snapshot)
    review()
end)
SQ.On("SQ_GUILD_LOG_CAPTURED", function()
    if freshRoster and freshRoster == SideQuestDB.roster and officer() then
        observe(freshRoster)
        review()
    end
end)
SQ.On("SQ_IMPORT_APPLIED", review)
SQ.On("SQ_GUILD_UPDATED", review)
SQ.RegisterSlash("recognition", function(arg)
    if arg == "off" or arg == "on" then SideQuestDB.settings.recognition = arg == "on" end
    SQ.Print("Officer rank reminders: " .. (SideQuestDB.settings.recognition == false and "off" or "on"))
end, "on|off - post level 60 and rank reminders in officer chat")
