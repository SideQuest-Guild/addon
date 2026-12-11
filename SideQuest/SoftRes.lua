-- SideQuest/SoftRes.lua
-- Soft reserves (SR): imports the site's "SQS1:" string (see softres-contract.md), keeps the last 5
-- pasted sheets, checks a sheet's reservers against the live raid roster (missing people, mistyped
-- names), and announces reservers to raid chat when loot drops.

SideQuest = SideQuest or {}
SideQuest.SoftRes = {}
local SoftRes = SideQuest.SoftRes

local function now()
    return GetServerTime and GetServerTime() or 0
end

local MAX_SHEETS = 5

--------------------------------------------------------------------------
-- Import
--------------------------------------------------------------------------

--- "First-Surname" -> "First" (also the whole string, for a single-token
-- typed name with no surname).
local function firstName(character)
    if not character then
        return character
    end
    return character:match("^([^-]+)") or character
end

local function buildSheet(payload)
    local items, itemOrder = {}, {}
    for _, it in ipairs(payload.items or {}) do
        items[it.id] = { id = it.id, name = it.name, quality = it.quality, boss = it.boss }
        table.insert(itemOrder, it.id)
    end
    local hardReserves = {}
    for _, id in ipairs(payload.hard_reserves or {}) do
        hardReserves[id] = true
    end
    local entries = {}
    for _, e in ipairs(payload.entries or {}) do
        local itemIds = {}
        for _, id in ipairs(e.items or {}) do
            table.insert(itemIds, id)
        end
        table.insert(entries, {
            character = e.name,
            class = e.class,
            items = itemIds,
            verified = e.verified and true or false,
        })
    end
    return {
        code = payload.code,
        url = payload.url,
        discord = type(payload.discord) == "string" and payload.discord ~= "" and payload.discord or nil,
        title = payload.title,
        raid = payload.raid,
        size = payload.size,
        reserves = payload.reserves,
        allow_double = payload.allow_double and true or false,
        locked = payload.locked and true or false,
        generated_at = payload.generated_at,
        items = items,
        itemOrder = itemOrder,
        hard_reserves = hardReserves,
        entries = entries,
        imported_at = now(),
    }
end

--- Apply a decoded SQS1 payload: rejects any version but 1 (the contract's
-- only shape so far), keeps the newest MAX_SHEETS sheets (by code), and
-- makes the just-imported sheet the active one.
function SoftRes.Import(payload)
    if type(payload) ~= "table" then
        return false
    end
    if payload.v ~= 1 then
        SideQuest.Print("This soft reserve sheet needs a newer SideQuest -- update the addon.")
        return false
    end
    local sheet = buildSheet(payload)
    local db = SideQuestDB.softres
    for i = #db.sheets, 1, -1 do
        if db.sheets[i].code == sheet.code then
            table.remove(db.sheets, i)
        end
    end
    table.insert(db.sheets, 1, sheet)
    for i = #db.sheets, MAX_SHEETS + 1, -1 do
        table.remove(db.sheets, i)
    end
    db.active = sheet.code
    SideQuest.Fire("SQ_SOFTRES_IMPORTED", sheet)
    return true
end

--- Decode + apply a pasted "SQS1:" string. Prints why on failure, like
-- Sync.ImportString does for "SQI1:".
function SoftRes.ImportString(str)
    local ok, payload = pcall(SideQuest.Codec.DecodeSR, str)
    if not ok then
        SideQuest.Print("That isn't a SideQuest soft reserve string.")
        return false
    end
    return SoftRes.Import(payload)
end

function SoftRes.Sheets()
    return SideQuestDB.softres.sheets
end

function SoftRes.ActiveSheet()
    local db = SideQuestDB.softres
    if not db or not db.active then
        return nil
    end
    for _, s in ipairs(db.sheets) do
        if s.code == db.active then
            return s
        end
    end
    return nil
end

--- Switch which kept sheet is active (e.g. the leader re-opens an older one).
function SoftRes.SetActive(code)
    for _, s in ipairs(SideQuestDB.softres.sheets) do
        if s.code == code then
            SideQuestDB.softres.active = code
            SideQuest.Fire("SQ_SOFTRES_ACTIVE_CHANGED", code)
            return true
        end
    end
    return false
end

--------------------------------------------------------------------------
-- Reservers
--------------------------------------------------------------------------

--- Reservers of `itemId` on `sheet`: { character, class, count }, count > 1
-- for a double SR (the same item id repeated in that entry's items list).
-- Sorted by character for stable display.
function SoftRes.Reservers(sheet, itemId)
    local out = {}
    if not sheet then
        return out
    end
    for _, e in ipairs(sheet.entries) do
        local count = 0
        for _, id in ipairs(e.items) do
            if id == itemId then
                count = count + 1
            end
        end
        if count > 0 then
            table.insert(out, { character = e.character, class = e.class, count = count })
        end
    end
    table.sort(out, function(a, b) return a.character < b.character end)
    return out
end

--- Every reserved item on `sheet`, in the sheet's item order, with its
-- reservers -- the full reserves list the Reserves view draws.
function SoftRes.ItemsWithReservers(sheet)
    local out = {}
    if not sheet then
        return out
    end
    for _, id in ipairs(sheet.itemOrder) do
        local reservers = SoftRes.Reservers(sheet, id)
        if #reservers > 0 then
            table.insert(out, { item = sheet.items[id], reservers = reservers })
        end
    end
    return out
end

--------------------------------------------------------------------------
-- Roster check
--------------------------------------------------------------------------

--- Case-insensitive Levenshtein distance between two strings.
local function levenshtein(a, b)
    a, b = tostring(a or ""):lower(), tostring(b or ""):lower()
    local la, lb = #a, #b
    if la == 0 then
        return lb
    end
    if lb == 0 then
        return la
    end
    local row = {}
    for j = 0, lb do
        row[j] = j
    end
    for i = 1, la do
        local prevDiag = row[0]
        row[0] = i
        local ca = a:byte(i)
        for j = 1, lb do
            local temp = row[j]
            local cost = (ca == b:byte(j)) and 0 or 1
            row[j] = math.min(row[j] + 1, row[j - 1] + 1, prevDiag + cost)
            prevDiag = temp
        end
    end
    return row[lb]
end
SoftRes.Levenshtein = levenshtein -- exposed for tests

--- Live raid members, in the same shape Recorder.UpdateRoster reads them.
local function liveRaidMembers()
    local members = {}
    local count = GetNumGroupMembers and GetNumGroupMembers() or 0
    for i = 1, count do
        local unit = "raid" .. i
        local charName = SideQuest.NormalizeUnit(unit)
        if charName then
            local class = UnitClass and select(2, UnitClass(unit)) or nil
            table.insert(members, { character = charName, class = class, first = firstName(charName) })
        end
    end
    return members
end

--- Check `sheet`'s entries against the live raid roster.
-- Returns three lists:
--   matched: { entry, member, flagged } -- flagged = true when the match
--     came from a unique first-name-only entry, not an exact name.
--   noReserve: raid members (same shape as liveRaidMembers) with no entry
--     and not suggested for a mistyped one.
--   notInRaid: { entry, suggestion = member|nil } -- entries that aren't a
--     raid member at all, with the closest raid member no other entry
--     matched (edit distance <=2 on the full name or first name).
function SoftRes.RosterCheck(sheet)
    local matched, noReserve, notInRaid = {}, {}, {}
    if not sheet then
        return matched, noReserve, notInRaid
    end

    local raidMembers = liveRaidMembers()
    local raidByLower, firstNameCount, firstNameMember = {}, {}, {}
    for _, m in ipairs(raidMembers) do
        raidByLower[m.character:lower()] = m
        local fl = m.first:lower()
        firstNameCount[fl] = (firstNameCount[fl] or 0) + 1
        firstNameMember[fl] = m
    end

    local aliases = (SideQuestDB.softres.aliases and SideQuestDB.softres.aliases[sheet.code]) or {}
    local matchedChars = {}

    for _, e in ipairs(sheet.entries) do
        local typedLower = e.character:lower()
        local member = raidByLower[typedLower]
        local flagged = false

        if not member then
            local aliasTarget = aliases[typedLower]
            if aliasTarget then
                member = raidByLower[aliasTarget:lower()]
            end
        end

        if not member and not e.character:find("-", 1, true) and firstNameCount[typedLower] == 1 then
            -- a first-name-only entry that matches exactly one raid member's first name
            member = firstNameMember[typedLower]
            flagged = true
        end

        if member then
            matchedChars[member.character:lower()] = true
            table.insert(matched, { entry = e, member = member, flagged = flagged })
        else
            table.insert(notInRaid, { entry = e })
        end
    end

    -- Suggestions run after every match, so they only point at raid members no
    -- entry already claims; a suggested member is listed beside the typo'd
    -- entry instead of under No reserve (Whisper all missing skips them).
    local suggestedChars = {}
    for _, row in ipairs(notInRaid) do
        local typedLower = row.entry.character:lower()
        local best, bestDist
        for _, m in ipairs(raidMembers) do
            if not matchedChars[m.character:lower()] then
                local d = math.min(levenshtein(typedLower, m.character:lower()), levenshtein(typedLower, m.first:lower()))
                if d <= 2 and (not bestDist or d < bestDist) then
                    bestDist, best = d, m
                end
            end
        end
        row.suggestion = best
        if best then
            suggestedChars[best.character:lower()] = true
        end
    end

    for _, m in ipairs(raidMembers) do
        local key = m.character:lower()
        if not matchedChars[key] and not suggestedChars[key] then
            table.insert(noReserve, m)
        end
    end

    return matched, noReserve, notInRaid
end

--- The raid leader confirms a suggested match: remembered as an alias for
-- this sheet, so the same typed name matches that raid member from then on.
function SoftRes.ConfirmAlias(sheetCode, typedName, raidMemberCharacter)
    if not SideQuest.IsGroupLeader() then
        return false
    end
    if not sheetCode or not typedName or not raidMemberCharacter then
        return false
    end
    local aliases = SideQuestDB.softres.aliases
    aliases[sheetCode] = aliases[sheetCode] or {}
    aliases[sheetCode][typedName:lower()] = raidMemberCharacter
    SideQuest.Fire("SQ_SOFTRES_ALIAS_CONFIRMED", sheetCode, typedName, raidMemberCharacter)
    return true
end

--------------------------------------------------------------------------
-- Whisper text
--------------------------------------------------------------------------

--- The message a "Whisper" button sends: the sheet's URL plus the raid
-- and how many items can be reserved, so a missing/mistyped player can
-- fix their own entry without the leader typing anything.
function SoftRes.WhisperText(sheet)
    local n = sheet.reserves or 2
    local text = string.format("Soft reserves for %s -- reserve up to %d item%s: %s",
        sheet.raid or sheet.title or "the raid", n, n == 1 and "" or "s", sheet.url or "")
    if sheet.discord then
        text = text .. " -- Discord: " .. sheet.discord
    end
    return text
end

--- Post the sheet link (and the Discord invite) to raid or party chat, for
-- the Reserves tab's "Post to raid" button. Returns false outside a group.
function SoftRes.PostLinks(sheet)
    local channel = (IsInRaid and IsInRaid() and "RAID") or (IsInGroup and IsInGroup() and "PARTY") or nil
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    if not sheet or not channel or not send then
        return false
    end
    send(SoftRes.WhisperText(sheet), channel)
    return true
end

--------------------------------------------------------------------------
-- Loot announce: posts reservers to raid chat once per item per loot
-- source (so closing and re-opening the same corpse never repeats), and
-- calls out an epic item nobody reserved.
--------------------------------------------------------------------------

-- "<sourceGuid>|<itemId>" -> true. Kept across LOOT_CLOSED (a leader opens
-- and closes the same corpse many times while handing loot out); emptied
-- when it grows past MAX_ANNOUNCED or a sheet is imported.
local announcedKeys, announcedCount = {}, 0
local MAX_ANNOUNCED = 500

local function resetAnnounced()
    announcedKeys, announcedCount = {}, 0
end
SoftRes.ResetAnnounced = resetAnnounced -- for tests
SideQuest.On("SQ_SOFTRES_IMPORTED", resetAnnounced)

local function parseItemId(link)
    if not link then
        return nil
    end
    return tonumber(link:match("item:(%d+)"))
end

local function raidChannel()
    if IsInRaid and IsInRaid() then
        return "RAID"
    end
    if IsInGroup and IsInGroup() then
        return "PARTY"
    end
    return nil
end

local function announceItem(sheet, itemId, itemLink, quality)
    local reservers = SoftRes.Reservers(sheet, itemId)
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    local channel = raidChannel()
    if sheet.hard_reserves and sheet.hard_reserves[itemId] then
        if send and channel then
            send("HR " .. itemLink .. ": hard reserved by the raid leader", channel)
        end
    elseif #reservers > 0 then
        local parts = {}
        for _, r in ipairs(reservers) do
            table.insert(parts, r.character .. (r.count > 1 and (" (x" .. r.count .. ")") or ""))
        end
        if send and channel then
            send("SR " .. itemLink .. ": " .. table.concat(parts, ", "), channel)
        end
    elseif quality == 4 then
        SideQuest.Print(itemLink .. ": no SR -- open roll")
    end
end

SideQuest.On("LOOT_OPENED", function()
    if not SideQuestDB.softres.announceLoot then
        return
    end
    if not SideQuest.IsGroupLeader() or not raidChannel() then
        return
    end
    local sheet = SoftRes.ActiveSheet()
    if not sheet then
        return
    end
    local count = GetNumLootItems and GetNumLootItems() or 0
    for slot = 1, count do
        local link = GetLootSlotLink and GetLootSlotLink(slot)
        local itemId = parseItemId(link)
        if itemId then
            local source = GetLootSourceInfo and GetLootSourceInfo(slot)
            local key = source and (tostring(source) .. "|" .. itemId)
            if not key or not announcedKeys[key] then
                if key then
                    if announcedCount >= MAX_ANNOUNCED then
                        resetAnnounced()
                    end
                    announcedKeys[key] = true
                    announcedCount = announcedCount + 1
                end
                local _, _, quality = SideQuest.GetItemInfo(itemId)
                if quality == nil and sheet.items[itemId] then
                    quality = sheet.items[itemId].quality
                end
                announceItem(sheet, itemId, link, quality)
            end
        end
    end
end)
SideQuest.RegisterGameEvent("LOOT_OPENED")

--------------------------------------------------------------------------
-- Slash command: /sq sr opens the view, /sq sr <string> imports it.
--------------------------------------------------------------------------

SideQuest.RegisterSlash("sr", function(rest)
    rest = (rest or ""):match("^%s*(.-)%s*$")
    if rest == "" then
        SideQuest.Fire("SQ_OPEN_SOFTRES")
        return
    end
    if SoftRes.ImportString(rest) then
        SideQuest.Print("Soft reserves imported.")
        SideQuest.Fire("SQ_OPEN_SOFTRES")
    end
end, "sr <SQS1: string> - open Reserves, or import a pasted soft reserve sheet")

return SoftRes
