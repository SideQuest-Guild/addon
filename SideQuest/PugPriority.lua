-- Normalize That's My BIS, DFT and simple CSV exports into a per-item list.
SideQuest.PugPriority = {}
local PugPriority = SideQuest.PugPriority

local KIND_PRIORITY = "priority"
local KIND_WISHLIST = "wishlist"
PugPriority.KIND_PRIORITY = KIND_PRIORITY
PugPriority.KIND_WISHLIST = KIND_WISHLIST

-- A pasted sheet shouldn't be able to hang the client on a pathological
-- paste; real exports are well under this.
local MAX_INPUT_LEN = 200000
PugPriority.MAX_INPUT_LEN = MAX_INPUT_LEN

local function trim(s)
    return (tostring(s or "")):match("^%s*(.-)%s*$")
end

local function addEntry(result, itemId, character, rank, kind)
    character = trim(character)
    if character == "" or not rank or rank < 0 or rank > 999999 or rank ~= math.floor(rank)
        or itemId <= 0 or itemId > 2147483647 or itemId ~= math.floor(itemId) then
        return false
    end
    result[itemId] = result[itemId] or {}
    table.insert(result[itemId], { character = character, rank = rank, kind = kind })
    return true
end

--------------------------------------------------------------------------
-- 1. That's My BIS (TMB website export)
--------------------------------------------------------------------------

-- "Character|rank|type|groupId" (extra/missing fields are fine; only the
-- first two matter, and a few known entries carry a 4th "groupId" field we
-- don't need here).
local function parseTMBEntry(str)
    local parts = {}
    for part in str:gmatch("[^|]+") do
        table.insert(parts, part)
    end
    local character, rank = parts[1], tonumber(parts[2])
    local kind = KIND_WISHLIST
    if tonumber(parts[3]) == 1 then
        kind = KIND_PRIORITY
    end
    return character, rank, kind
end

local function parseTMB(text)
    local ok, data = pcall(SideQuestJSON.decode, text)
    if not ok or type(data) ~= "table" or type(data.wishlists) ~= "table" then
        return nil, "not a recognized That's My BIS export (expected JSON with a \"wishlists\" field)"
    end

    local result, rowCount = {}, 0
    for itemIdStr, entries in pairs(data.wishlists) do
        local itemId = tonumber(itemIdStr)
        if itemId and type(entries) == "table" then
            for _, entryStr in ipairs(entries) do
                if type(entryStr) == "string" then
                    local character, rank, kind = parseTMBEntry(entryStr)
                    if addEntry(result, itemId, character, rank, kind) then
                        rowCount = rowCount + 1
                    end
                end
            end
        end
    end

    if rowCount == 0 then
        return nil, "no priority/wishlist entries found in the That's My BIS export"
    end
    return result
end

--------------------------------------------------------------------------
-- 2. DFT export
--------------------------------------------------------------------------

-- A per-player row, e.g. "|cFF1EFF00Thrall-Area52|r: 3". A row with no
-- active priority ("Free Roll") has nothing to import.
local function parseDFTRow(line)
    line = trim(line)
    if line == "" or line:find("Free Roll", 1, true) then
        return nil
    end
    -- A pasted edit box can double the pipes in a color escape. DFT sheets
    -- use both 'Name|r: |3' and 'Name|r: 3' for the same priority.
    line = line:gsub("||", "|"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    local character, rank = line:match("^(.-)%s*[:|][:%s|]*(%d+)%s*$")
    if not character then
        return nil
    end
    return trim(character), tonumber(rank)
end

local function parseDFT(text)
    text = text:gsub("\"", "")

    local result, rowCount = {}, 0
    for block in text:gmatch("[^;]+") do
        if trim(block) ~= "" then
            local lines = {}
            for line in block:gmatch("[^\n]+") do
                table.insert(lines, line)
            end
            local itemId = tonumber((lines[1] or ""):match("^%s*(%d+)"))
            if itemId then
                for i = 2, #lines do
                    local character, rank = parseDFTRow(lines[i])
                    if addEntry(result, itemId, character, rank, KIND_PRIORITY) then
                        rowCount = rowCount + 1
                    end
                end
            end
        end
    end

    if rowCount == 0 then
        return nil, "no valid DFT priority rows found"
    end
    return result
end

--------------------------------------------------------------------------
-- 3. CSV fallback
--------------------------------------------------------------------------

local function splitCSVRow(line)
    local cols = {}
    for col in (line .. ","):gmatch("([^,]*),") do
        table.insert(cols, trim(col))
    end
    return cols
end

local function parseCSV(text)
    local result, rowCount = {}, 0
    for line in (text .. "\n"):gmatch("([^\n]*)\n") do
        line = trim(line)
        if line ~= "" and line:sub(1, 1) ~= "#" then
            local cols = splitCSVRow(line)
            local itemId = tonumber(cols[1])
            -- a non-numeric first column (e.g. a header row's "itemid") is
            -- silently skipped rather than treated as an error
            if itemId then
                local character, rank = cols[2], tonumber(cols[3])
                local kind = (cols[4] or ""):lower() == KIND_WISHLIST and KIND_WISHLIST or KIND_PRIORITY
                if addEntry(result, itemId, character, rank, kind) then
                    rowCount = rowCount + 1
                end
            end
        end
    end

    if rowCount == 0 then
        return nil, "no valid rows found (expected 'itemid,character,rank[,kind]' per line)"
    end
    return result
end

--------------------------------------------------------------------------
-- Import
--------------------------------------------------------------------------

local function entryWeight(kind)
    if kind == KIND_PRIORITY then
        return 0
    end
    return 1
end

-- Priority entries (ascending rank) before wishlist entries (ascending
-- rank): the best/first pick for the item ends up first in the list.
local function sortEntries(entries)
    table.sort(entries, function(a, b)
        local wa, wb = entryWeight(a.kind), entryWeight(b.kind)
        if wa ~= wb then
            return wa < wb
        end
        return a.rank < b.rank
    end)
end

--- Parse a pasted priority/wishlist export. See the file header for the
-- three supported input shapes. Returns table or nil, reason.
function PugPriority.Import(text)
    if type(text) ~= "string" then
        return nil, "no data provided"
    end

    text = trim(text):gsub("\r\n", "\n"):gsub("\r", "\n")
    if text == "" then
        return nil, "no data provided"
    end
    if #text > MAX_INPUT_LEN then
        return nil, "pasted data is too large"
    end

    local result, err
    local firstChar = text:sub(1, 1)
    if firstChar == "{" then
        result, err = parseTMB(text)
    elseif firstChar == "\"" then
        result, err = parseDFT(text)
    else
        result, err = parseCSV(text)
    end

    if not result then
        return nil, err or "could not parse the pasted data"
    end

    for _, entries in pairs(result) do
        sortEntries(entries)
    end

    return result
end

return PugPriority
