-- Group identity and eligibility are independent of membership in SideQuest.
local SQ, R = SideQuest, {}
SQ.PugRoster = R
local specs, expires = {}, {}

function R.Members()
    local raid, members, now = IsInRaid(), {}, GetTime()
    for i = 1, GetNumGroupMembers() do
        local unit = raid and "raid" .. i or (i == 1 and "player" or "party" .. (i - 1))
        local character = UnitExists(unit) and SQ.NormalizeUnit(unit)
        if character then
            members[#members + 1] = {
                character = character, unit = unit, class = SQ.Unsecret(select(2, UnitClass(unit))),
                -- The last known spec stands until the next scan replaces it.
                spec = specs[character], stale = (expires[character] or 0) <= now,
                online = SQ.Unsecret(UnitIsConnected(unit)) ~= false,
            }
        end
    end
    return members
end

function R.Spec(character)
    return specs[character]
end

local TANK = { Protection = true }
local HEALER = { Holy = true, Discipline = true, Restoration = true }

--- "tank", "healer" or "dps": the role they set in the group, or else what their spec is for. Nil when neither is known.
function R.Role(member)
    local set = UnitGroupRolesAssigned and SQ.Unsecret(UnitGroupRolesAssigned(member.unit))
    if set == "TANK" then return "tank" elseif set == "HEALER" then return "healer" elseif set == "DAMAGER" then return "dps" end
    return TANK[member.spec] and "tank" or HEALER[member.spec] and "healer" or member.spec and "dps" or nil
end

-- Never retry an unmatched full name as a first name: two people can share it.
function R.Resolve(members, name)
    if not name then return end
    local key = name:match("^%s*(.-)%s*$"):gsub("%s+", "-")
    if key == "" then return end
    if SQ.IsForever() then key = SQ.CanonicalName(key) or key end
    key = key:lower()
    local short = not key:find("-", 1, true)
    local found
    for _, member in ipairs(members) do
        local candidate = member.character:lower()
        if candidate == key or (short and candidate:match("^[^-]+") == key) then
            if found then return end
            found = member
        end
    end
    return found
end

-- Forever's trait groups, not retail specialization IDs. A tied split is unknown.
local trees = {
    DRUID = { 11328, 11347, 11340 }, HUNTER = { 11372, 11371, 11370 }, MAGE = { 11582, 11594, 11601 },
    PALADIN = { 11486, 11541, 11559 }, PRIEST = { 11608, 11615, 11622 }, ROGUE = { 11580, 11573, 11572 },
    SHAMAN = { 11326, 11363, 11362 }, WARLOCK = { 11629, 11636, 11637 }, WARRIOR = { 11650, 11657, 11670 },
}
local names = {
    [11328] = "Balance", [11347] = "Feral", [11340] = "Restoration",
    [11372] = "Beast Mastery", [11371] = "Marksmanship", [11370] = "Survival",
    [11582] = "Arcane", [11594] = "Fire", [11601] = "Frost",
    [11486] = "Holy", [11541] = "Protection", [11559] = "Retribution",
    [11608] = "Discipline", [11615] = "Holy", [11622] = "Shadow",
    [11580] = "Assassination", [11573] = "Combat", [11572] = "Subtlety",
    [11326] = "Elemental", [11363] = "Enhancement", [11362] = "Restoration",
    [11629] = "Affliction", [11636] = "Demonology", [11637] = "Destruction",
    [11650] = "Arms", [11657] = "Fury", [11670] = "Protection",
}

local function detect(unit, config)
    local character = SQ.NormalizeUnit(unit)
    local groups = trees[SQ.Unsecret(select(2, UnitClass(unit)))]
    if not character or not config or not groups then return end
    local ok, rows = pcall(C_Traits.GetGroupCurrencyInfo, config, groups)
    if not ok or not rows then return end
    local spec, best = nil, 0
    for _, row in ipairs(rows) do
        local currency = row.currencyInfos[1]
        local spent = currency and SQ.Unsecret(currency.spent) or 0
        if spent > best then spec, best = names[row.traitNodeGroupID], spent
        elseif spent == best then spec = nil end
    end
    specs[character], expires[character] = spec, GetTime() + 120
    SQ.Fire("SQ_PUG_SPEC", character, spec)
end

-- The client has one shared inspect config. Pace requests, give a lost reply
-- four seconds, and read the config only while the GUID and unit still agree.
local queue, pending, nextAsk = {}, nil, 0
local driver = CreateFrame("Frame")
driver:Hide()
local function advance()
    local t = GetTime()
    if pending and pending.deadline > t then return end
    pending = nil
    if #queue == 0 then driver:Hide(); return end
    if t < nextAsk or SQ.InCombat() or (InspectFrame and InspectFrame:IsShown()) then return end
    while #queue > 0 do
        local m = table.remove(queue)
        if SQ.NormalizeUnit(m.unit) == m.character and SQ.Unsecret(CanInspect(m.unit)) then
            local guid = SQ.SafeUnitGUID(m.unit)
            if guid then
                pending = { unit = m.unit, guid = guid, deadline = t + 4 }
                nextAsk = t + 1.6
                NotifyInspect(m.unit)
                return
            end
        end
    end
    driver:Hide()
end
driver:SetScript("OnUpdate", advance)

function R.Scan()
    if not C_Traits or not C_ClassTalents then return end
    detect("player", C_ClassTalents.GetActiveConfigID())
    local members, me = R.Members(), SQ.NormalizeUnit("player")
    queue = {}
    for i = #members, 1, -1 do
        local member = members[i]
        if member.online and member.character ~= me and (member.stale or not member.spec)
            and (not pending or pending.guid ~= SQ.SafeUnitGUID(member.unit)) then
            queue[#queue + 1] = member
        end
    end
    driver:Show()
    advance()
end

SQ.On("INSPECT_READY", function(guid)
    if not pending or pending.guid ~= SQ.Unsecret(guid) then return end
    local unit = pending.unit
    pending = nil
    if SQ.SafeUnitGUID(unit) == guid and C_Traits.HasValidInspectData() then
        detect(unit, Constants.TraitConsts.INSPECT_TRAIT_CONFIG_ID)
    end
end)
SQ.RegisterGameEvent("INSPECT_READY")
SQ.On("SQ_PUG_CHANGED", function()
    if not SQ.PugLoot.Run() then
        driver:Hide()
        queue, pending, nextAsk = {}, nil, 0
    end
end)

-- Proficiency is a ceiling, not a preferred armor class. For example,
-- a healing paladin may roll on cloth. Never infer main spec from stats.
local maxArmor = { MAGE = 1, PRIEST = 1, WARLOCK = 1, DRUID = 2, ROGUE = 2,
    SHAMAN = 3, HUNTER = 3, PALADIN = 4, WARRIOR = 4 }
local shields = { WARRIOR = true, PALADIN = true, SHAMAN = true }
local ranged = { WARRIOR = true, HUNTER = true, ROGUE = true }
local weapons = {
    [0] = { WARRIOR = true, PALADIN = true, HUNTER = true, SHAMAN = true, ROGUE = true }, -- axe
    [1] = { WARRIOR = true, PALADIN = true, HUNTER = true, SHAMAN = true },
    [2] = ranged, [3] = ranged, [16] = ranged, [18] = ranged,
    [4] = { WARRIOR = true, PALADIN = true, PRIEST = true, SHAMAN = true, DRUID = true, ROGUE = true }, -- mace
    [5] = { WARRIOR = true, PALADIN = true, SHAMAN = true, DRUID = true },
    [6] = { WARRIOR = true, PALADIN = true, HUNTER = true, DRUID = true }, -- polearm
    [7] = { WARRIOR = true, PALADIN = true, HUNTER = true, ROGUE = true, MAGE = true, WARLOCK = true }, -- sword
    [8] = { WARRIOR = true, PALADIN = true, HUNTER = true },
    [10] = { WARRIOR = true, HUNTER = true, PRIEST = true, MAGE = true, WARLOCK = true, DRUID = true, SHAMAN = true },
    [13] = { WARRIOR = true, HUNTER = true, ROGUE = true, SHAMAN = true, DRUID = true },
    [19] = { PRIEST = true, MAGE = true, WARLOCK = true }, -- wand
}

R.CLASSES = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }
local onlyFor = {}

function R.ClassName(class)
    return LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[class] or class:sub(1, 1) .. class:sub(2):lower()
end

--- The classes on an item's own "Classes:" line, or nil when it has none or the client hasn't loaded it yet.
function R.ItemClasses(id)
    if onlyFor[id] ~= nil then return onlyFor[id] or nil end
    if not (C_TooltipInfo and C_TooltipInfo.GetItemByID and ITEM_CLASSES_ALLOWED and SQ.GetItemInfo(id)) then return end
    local data = C_TooltipInfo.GetItemByID(id)
    if not data or not data.lines or #data.lines < 2 then return end
    local prefix, found = ITEM_CLASSES_ALLOWED:match("^(.-)%%s"), nil
    for _, line in ipairs(data.lines) do
        local text = SQ.Unsecret(line.leftText)
        if text and prefix and prefix ~= "" and text:sub(1, #prefix) == prefix then
            found = {}
            for _, class in ipairs(R.CLASSES) do
                if text:find(R.ClassName(class), #prefix + 1, true) then found[#found + 1] = class end
            end
        end
    end
    onlyFor[id] = found and #found > 0 and found or false
    return onlyFor[id] or nil
end

-- The second return distinguishes another master looter from group loot.
function R.MasterLoot()
    local getMethod = C_PartyInfo.GetLootMethod or GetLootMethod
    if not getMethod then return false, false end
    local method, partyIndex, raidIndex = getMethod()
    method = SQ.Unsecret(method)
    if method ~= "master" and method ~= 2 then return false, false end
    raidIndex = SQ.Unsecret(raidIndex)
    if IsInRaid() and raidIndex and raidIndex > 0 then
        local me = SQ.SafeUnitGUID("player")
        return me ~= nil and SQ.SafeUnitGUID("raid" .. raidIndex) == me, true
    end
    return SQ.Unsecret(partyIndex) == 0, true
end

--- Whether a group member's unit is the master looter.
function R.IsMasterLooter(unit)
    local getMethod = C_PartyInfo.GetLootMethod or GetLootMethod
    if not getMethod then return false end
    local method, partyIndex, raidIndex = getMethod()
    method, partyIndex, raidIndex = SQ.Unsecret(method), SQ.Unsecret(partyIndex), SQ.Unsecret(raidIndex)
    if method ~= "master" and method ~= 2 then return false end
    local looter = IsInRaid() and raidIndex and raidIndex > 0 and "raid" .. raidIndex
        or partyIndex and (partyIndex == 0 and "player" or "party" .. partyIndex)
    local guid = looter and SQ.SafeUnitGUID(looter)
    return guid ~= nil and guid == SQ.SafeUnitGUID(unit)
end

function R.CanRunLoot()
    return SQ.IsGroupLeader() or (R.MasterLoot())
end

-- Build the game's slot-specific candidate list once per result refresh and
-- again on the award click. Bag items have no live loot slot to validate.
function R.Eligibility(itemID, slot, members)
    local _, _, _, _, _, class, sub = C_Item.GetItemInfoInstant(itemID)
    local check = { class = class, sub = sub }
    if not slot then return check end
    local link = SQ.Unsecret(GetLootSlotLink(slot))
    if not link or tonumber(link:match("item:(%d+)")) ~= itemID then
        check.reason = "loot slot mismatch"
        return check
    end
    if not GetMasterLootCandidate or not R.MasterLoot() then return check end
    check.candidates = {}
    for i = 1, 40 do
        local name = SQ.Unsecret(GetMasterLootCandidate(slot, i))
        if name then
            local member = R.Resolve(members, name)
            if member then check.candidates[member.character] = i end
        end
    end
    return check
end

function R.Check(member, check)
    if not member.online then return "offline" end
    if check.reason then return check.reason end
    local class, sub = member.class, check.sub
    if check.class == 4 and maxArmor[class] then
        if sub == 6 and not shields[class] then return "no shield proficiency" end
        if sub and sub <= 4 and sub > maxArmor[class] then return "wrong armor type" end
    elseif check.class == 2 and weapons[sub] and class and not weapons[sub][class] then
        return "wrong weapon type"
    end
    if check.candidates then
        local index = check.candidates[member.character]
        if not index then return "not a loot candidate" end
        return nil, index
    end
end
