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

-- The leader's rules beyond the item list. The site stores them with the boss plan. nil means this sheet came from
-- before they existed, so nothing is sent back.
local function rulesFrom(payload)
    if type(payload.rules) ~= "table" then return end
    local rules = { late = payload.rules.late, hr = {} }
    for _, kind in ipairs(payload.rules.hr_kinds or {}) do rules.hr[kind] = true end
    return rules
end

local MAX_WHY = 40 -- it goes in front of an item link in a 255-letter line
local function whyText(text)
    text = SideQuest.Utf8Cut((type(text) == "string" and text or ""):gsub("[|%c()]", ""):match("^%s*(.-)%s*$"), MAX_WHY)
    return text ~= "" and text or nil
end

-- The website's `limits` onto our fields. limitsFor writes them back.
local function readLimits(sheet, limits)
    local function number(value, most)
        return type(value) == "number" and value >= 1 and value <= most and math.floor(value) or nil
    end
    local function rows(value) return type(value) == "table" and value or {} end
    sheet.cap, sheet.copies, sheet.usable = number(limits.cap, 40), number(limits.copies, 12), limits.usable == true or nil
    local why = rows(limits.why)
    local kinds = {}
    for key, text in pairs(rows(why.kinds)) do if type(key) == "string" then kinds[key] = whyText(text) end end
    sheet.why = { hr = whyText(why.hr), de = whyText(why.de), kinds = next(kinds) and kinds or nil }
    if limits.cheap == "hr" or limits.cheap == "de" then sheet.own = { cheap = true } end
    sheet.deKinds = { cheap = limits.cheap == "de" or nil }
    for _, key in ipairs(rows(limits.de_kinds)) do if type(key) == "string" then sheet.deKinds[key] = true end end
    sheet.de, sheet.itemRules, sheet.bonus, sheet.extra = {}, {}, {}, {}
    for _, row in ipairs(rows(limits.items)) do
        if type(row) == "table" and type(row.id) == "number" then
            local classes = {}
            for _, class in ipairs(rows(row.classes)) do if type(class) == "string" then classes[#classes + 1] = class end end
            local rule = { cap = number(row.cap, 40), note = whyText(row.note), classes = #classes > 0 and classes or nil,
                open = row.open == true or nil }
            sheet.de[row.id] = row.de == true or nil
            sheet.itemRules[row.id] = next(rule) and rule or nil
        end
    end
    for _, row in ipairs(rows(limits.bonus)) do
        local n = type(row) == "table" and type(row.name) == "string" and number(row.n, 8)
        if n and row.who == "player" then sheet.extra[SideQuest.CanonicalName(row.name) or row.name] = n
        elseif n and (row.who == "class" or row.who == "role") then sheet.bonus[row.who .. ":" .. row.name] = n end
    end
end

-- The same rows in the same order as the website writes them, so equal limits compare equal.
local function limitsFor(sheet)
    local limits = { v = 1, cap = sheet.cap, copies = sheet.copies, usable = sheet.usable }
    if sheet.own and sheet.own.cheap then limits.cheap = sheet.deKinds and sheet.deKinds.cheap and "de" or "hr" end
    local kinds, ids, bonus = {}, {}, {}
    for key in pairs(sheet.deKinds or {}) do
        if key ~= "cheap" and sheet.rules and sheet.rules.hr[key] then kinds[#kinds + 1] = key end
    end
    table.sort(kinds)
    if #kinds > 0 then limits.de_kinds = kinds end
    if sheet.why and next(sheet.why) then limits.why = { hr = sheet.why.hr, de = sheet.why.de, kinds = sheet.why.kinds } end
    for id, rule in pairs(sheet.itemRules or {}) do
        if rule.cap or rule.note or rule.open or rule.classes and #rule.classes > 0 then ids[id] = true end
    end
    for id in pairs(sheet.de or {}) do if sheet.hard_reserves[id] then ids[id] = true end end
    local items = {}
    for id in pairs(ids) do
        local rule = sheet.itemRules and sheet.itemRules[id] or {}
        items[#items + 1] = { id = id, cap = rule.cap, note = rule.note,
            classes = rule.classes and #rule.classes > 0 and rule.classes or nil,
            de = sheet.de and sheet.de[id] and sheet.hard_reserves[id] or nil,
            open = rule.open and not sheet.hard_reserves[id] or nil }
    end
    table.sort(items, function(a, b) return a.id < b.id end)
    if #items > 0 then limits.items = items end
    for name, n in pairs(sheet.extra or {}) do bonus[#bonus + 1] = { who = "player", name = name, n = n } end
    for key, n in pairs(sheet.bonus or {}) do
        local who, name = key:match("^(%a+):(.+)$")
        bonus[#bonus + 1] = { who = who, name = name, n = n }
    end
    table.sort(bonus, function(a, b) return a.who .. a.name < b.who .. b.name end)
    if #bonus > 0 then limits.bonus = bonus end
    return limits
end

-- Every limit in one string, or "" when there are none. Read in and written out first, so either side's order and
-- leftovers don't count as a difference.
local function limitsKey(payload)
    if type(payload.limits) ~= "table" then return "" end
    local sheet = { hard_reserves = {}, rules = rulesFrom(payload) }
    for _, id in ipairs(payload.hard_reserves or {}) do sheet.hard_reserves[id] = true end
    readLimits(sheet, payload.limits)
    local limits = limitsFor(sheet)
    local parts, why = {}, limits.why or {}
    for _, key in ipairs({ "cap", "copies", "usable", "cheap" }) do
        if limits[key] then parts[#parts + 1] = key .. "=" .. tostring(limits[key]) end
    end
    for _, key in ipairs({ "hr", "de" }) do if why[key] then parts[#parts + 1] = key .. "=" .. why[key] end end
    local reasons = {}
    for key, text in pairs(why.kinds or {}) do reasons[#reasons + 1] = "why_" .. key .. "=" .. text end
    table.sort(reasons)
    for _, text in ipairs(reasons) do parts[#parts + 1] = text end
    if limits.de_kinds and #limits.de_kinds > 0 then parts[#parts + 1] = "de_kinds=" .. table.concat(limits.de_kinds, ",") end
    for _, row in ipairs(limits.items or {}) do
        parts[#parts + 1] = table.concat({ row.id, row.cap or "", row.note or "", table.concat(row.classes or {}, ","),
            row.de and "de" or row.open and "open" or "" }, ":")
    end
    for _, row in ipairs(limits.bonus or {}) do parts[#parts + 1] = row.who .. ":" .. row.name:lower() .. ":" .. row.n end
    return table.concat(parts, ";")
end

local function buildSheet(payload)
    local items, itemOrder = {}, {}
    for _, it in ipairs(payload.items or {}) do
        items[it.id] = { id = it.id, name = it.name, quality = it.quality, boss = it.boss }
        table.insert(itemOrder, it.id)
    end
    local function include(id)
        if not items[id] then
            items[id] = { id = id }
            itemOrder[#itemOrder + 1] = id
        end
    end
    local hardReserves = {}
    for _, id in ipairs(payload.hard_reserves or {}) do
        hardReserves[id] = true
        include(id)
    end
    local entries = {}
    for _, e in ipairs(payload.entries or {}) do
        local itemIds = {}
        for _, id in ipairs(e.items or {}) do
            include(id)
            table.insert(itemIds, id)
        end
        table.insert(entries, {
            character = e.name,
            class = e.class,
            items = itemIds,
            role = e.role,
            verified = e.verified and true or false,
        })
    end
    local sheet = {
        code = payload.code,
        url = payload.url,
        discord = type(payload.discord) == "string" and payload.discord ~= "" and payload.discord or nil,
        title = payload.title,
        raid = payload.raid,
        size = payload.size,
        reserves = payload.reserves or 2,
        allow_double = payload.allow_double and true or false,
        rules = rulesFrom(payload),
        locked = payload.locked and true or false,
        generated_at = payload.generated_at,
        items = items,
        itemOrder = itemOrder,
        hard_reserves = hardReserves,
        entries = entries,
        imported_at = now(),
    }
    if type(payload.limits) == "table" then readLimits(sheet, payload.limits) end
    return sheet
end

--- True when two SQS1 `boss_plan` values ({order, skipped} or nil) describe
-- the same plan: same order, same skipped set regardless of its order.
local function sameBossPlan(a, b)
    if a == b then
        return true
    end
    if type(a) ~= "table" or type(b) ~= "table" then
        return false
    end
    local aOrder, bOrder = a.order or {}, b.order or {}
    if #aOrder ~= #bOrder then
        return false
    end
    for i, name in ipairs(aOrder) do
        if bOrder[i] ~= name then
            return false
        end
    end
    local aSkip, bSkip = {}, {}
    for _, name in ipairs(a.skipped or {}) do aSkip[name] = true end
    for _, name in ipairs(b.skipped or {}) do bSkip[name] = true end
    for name in pairs(aSkip) do
        if not bSkip[name] then
            return false
        end
    end
    for name in pairs(bSkip) do
        if not aSkip[name] then
            return false
        end
    end
    return true
end

--- Apply the site's `boss_plan` ({order, skipped} or nil) onto a sheet's
-- route: rewrites `order` (rank map) and `hidden` (skipped set), leaving
-- local `down`/`folded` state untouched either way. Re-importing the same
-- plan (by value, not table identity) leaves any local reorder/hide made
-- since then alone; a legacy SQS1 payload with no `boss_plan` never
-- touches the route at all.
local function applyBossPlan(sheet, bossPlan)
    sheet.route = sheet.route or { hidden = {}, down = {}, folded = {} }
    local route = sheet.route
    if bossPlan == nil or sameBossPlan(route.webPlan, bossPlan) then
        return
    end
    local order, hidden = {}, {}
    for i, name in ipairs(bossPlan.order or {}) do
        order[name] = i
    end
    for _, name in ipairs(bossPlan.skipped or {}) do
        hidden[name] = true
    end
    route.order, route.hidden, route.planned, route.webPlan = order, hidden, true, bossPlan
end

--------------------------------------------------------------------------
-- History. Every change keeps its text and a copy of the sheet from just
-- before it, so a wrong import, edit or sheet switch can be reversed.
--------------------------------------------------------------------------

local MAX_HISTORY, MAX_COPIES, MAX_SHEET_COPIES = 300, 60, 20
local REORDERED = "Boss order changed"

-- Callers change a sheet in place, so compare against the copy from its last recorded state.
local lastState = setmetatable({}, { __mode = "k" })

local function copy(value)
    if type(value) ~= "table" then return value end
    local out = {}
    for k, v in pairs(value) do out[k] = copy(v) end
    return out
end

local function routeFor(sheet)
    if not sheet.route then sheet.route = { hidden = {}, down = {}, folded = {} } end
    return sheet.route
end

local function sortedKeys(a, b)
    local keys, seen = {}, {}
    for _, source in ipairs({ a, b }) do
        for key in pairs(source) do
            if not seen[key] then seen[key], keys[#keys + 1] = true, key end
        end
    end
    table.sort(keys)
    return keys
end

local function picksByPlayer(sheet)
    local out = {}
    for _, entry in ipairs(sheet.entries) do
        local counts = out[entry.character] or {}
        out[entry.character] = counts
        for _, id in ipairs(entry.items) do counts[id] = (counts[id] or 0) + 1 end
    end
    return out
end

local function describe(before, after)
    local lines = {}
    local function add(...) lines[#lines + 1] = string.format(...) end
    local function itemName(id)
        local item = after.items[id] or before.items[id]
        return item and item.name or SideQuest.ItemName(id)
    end
    local old, new = picksByPlayer(before), picksByPlayer(after)
    for _, player in ipairs(sortedKeys(old, new)) do
        local was, is, gained, lost = old[player] or {}, new[player] or {}, {}, {}
        for _, id in ipairs(sortedKeys(was, is)) do
            local delta = (is[id] or 0) - (was[id] or 0)
            for _ = 1, delta do gained[#gained + 1] = itemName(id) end
            for _ = 1, -delta do lost[#lost + 1] = itemName(id) end
        end
        local name = player:gsub("-", " ", 1)
        if #gained == 1 and #lost == 1 then
            add("%s: swapped %s for %s", name, lost[1], gained[1])
        else
            if #lost > 0 then add("%s: removed %s", name, table.concat(lost, ", ")) end
            if #gained > 0 then add("%s: added %s", name, table.concat(gained, ", ")) end
        end
    end
    for _, id in ipairs(sortedKeys(before.hard_reserves, after.hard_reserves)) do
        if before.hard_reserves[id] ~= after.hard_reserves[id] then
            add("HR %s: %s", after.hard_reserves[id] and "added" or "removed", itemName(id))
        end
    end
    local from, to = before.route or {}, after.route or {}
    for _, change in ipairs({ { "down", "%s down", "%s kill undone" }, { "hidden", "%s skipped", "%s included" } }) do
        local a, b = from[change[1]] or {}, to[change[1]] or {}
        for _, boss in ipairs(sortedKeys(a, b)) do
            if (a[boss] or false) ~= (b[boss] or false) then add(b[boss] and change[2] or change[3], boss) end
        end
    end
    for _, boss in ipairs(sortedKeys(from.order or {}, to.order or {})) do
        if (from.order or {})[boss] ~= (to.order or {})[boss] then add(REORDERED); break end
    end
    local was, is = before.rules or {}, after.rules or {}
    for _, kind in ipairs(SoftRes.KINDS) do
        local a, b = was.hr and was.hr[kind.key] or false, is.hr and is.hr[kind.key] or false
        if a ~= b then add("HR %s: all %s", b and "added" or "removed", kind.label) end
    end
    if (was.late or "full") ~= (is.late or "full") then add("Late players: %s", SoftRes.LATE[is.late or "full"]) end
    if before.allow_double ~= after.allow_double then
        add(after.allow_double and "Doubles allowed" or "One reserve per item")
    end
    for _, id in ipairs(sortedKeys(before.de or {}, after.de or {})) do
        local a, b = (before.de or {})[id], (after.de or {})[id]
        if a ~= b and after.hard_reserves[id] then add("%s: %s", itemName(id), b and "for disenchant" or "hard reserved") end
    end
    for _, kind in ipairs(SoftRes.KINDS) do
        local a, b = (before.own or {})[kind.key], (after.own or {})[kind.key]
        if a ~= b then add("HR %s: all %s", b and "added" or "removed", kind.label) end
        a, b = (before.deKinds or {})[kind.key], (after.deKinds or {})[kind.key]
        if b and not a then add("All %s: for disenchant", kind.label) end
        a, b = (before.why and before.why.kinds or {})[kind.key], (after.why and after.why.kinds or {})[kind.key]
        if a ~= b then add("All %s for: %s", kind.label, b or "no reason of their own") end
    end
    for _, mark in ipairs({ { "hr", "Hard reserved" }, { "de", "Disenchant" } }) do
        local a, b = (before.why or {})[mark[1]], (after.why or {})[mark[1]]
        if a ~= b then add("%s for: %s", mark[2], b or "no reason given") end
    end
    if before.cap ~= after.cap then add(after.cap and "Up to %d players per item" or "Any number of players per item", after.cap) end
    if before.copies ~= after.copies then add(after.copies and "Up to %d reserves on one item" or "Any number of reserves on one item", after.copies) end
    local hadBonus, hasBonus = before.bonus or {}, after.bonus or {}
    for _, key in ipairs(sortedKeys(hadBonus, hasBonus)) do
        if hadBonus[key] ~= hasBonus[key] then add("%s: %d extra SR", key:match(":(.+)$"):lower(), hasBonus[key] or 0) end
    end
    local hadRules, hasRules = before.itemRules or {}, after.itemRules or {}
    for _, id in ipairs(sortedKeys(hadRules, hasRules)) do
        local a, b = hadRules[id] or {}, hasRules[id] or {}
        if a.cap ~= b.cap then add(b.cap and "%s: up to %d players" or "%s: no player limit of its own", itemName(id), b.cap) end
        if a.note ~= b.note then add("%s: %s", itemName(id), b.note and "note \"" .. b.note .. "\"" or "note removed") end
        if a.open ~= b.open then add(b.open and "%s: no reserves, everyone rolls" or "%s: can be reserved again", itemName(id)) end
        if table.concat(a.classes or {}, ",") ~= table.concat(b.classes or {}, ",") then
            add("%s: %s", itemName(id), b.classes and #b.classes > 0 and "only " .. table.concat(b.classes, ", "):lower() or "any class")
        end
    end
    if (before.usable or false) ~= (after.usable or false) then add(after.usable and "Usable items only" or "Any item") end
    if (before.blind or false) ~= (after.blind or false) then add(after.blind and "Names hidden" or "Names shown") end
    if before.reserves ~= after.reserves then add("SR limit %d, was %d", after.reserves, before.reserves) end
    if before.locked ~= after.locked then add(after.locked and "Sheet locked" or "Sheet unlocked") end
    local had, has = before.extra or {}, after.extra or {}
    for _, player in ipairs(sortedKeys(had, has)) do
        if had[player] ~= has[player] then add("%s: %d extra SR", player:gsub("-", " ", 1), has[player] or 0) end
    end
    if (before.keep or false) ~= (after.keep or false) then add(after.keep and "Picks lock once made" or "Picks can be changed") end
    had, has = before.freed or {}, after.freed or {}
    for _, player in ipairs(before.keep and after.keep and sortedKeys(had, has) or {}) do
        if had[player] ~= has[player] then
            add(has[player] and "%s may change their picks" or "%s: picks locked again", (player:gsub("-", " ", 1)))
        end
    end
    return table.concat(lines, "; ")
end

local function push(entry)
    local db = SideQuestDB.softres
    db.history = db.history or {}
    local history = db.history
    entry.at, entry.who = now(), SideQuest.NormalizeUnit("player") or "Unknown"
    table.insert(history, 1, entry)
    local total, perSheet = 0, {}
    for i, old in ipairs(history) do
        if old.sheet then
            total, perSheet[old.code] = total + 1, (perSheet[old.code] or 0) + 1
            if total > MAX_COPIES or perSheet[old.code] > MAX_SHEET_COPIES then old.sheet = nil end
        end
        if i > MAX_HISTORY then history[i] = nil end
    end
end

local function record(sheet, label, before, auto)
    before = before or lastState[sheet]
    lastState[sheet] = copy(sheet)
    local text = before and describe(before, sheet) or ""
    if text == "" and not label then return end
    local last = SideQuestDB.softres.history and SideQuestDB.softres.history[1]
    -- Up and Down move one place per click. Keep the copy from before the first click.
    if text == REORDERED and not label and last and last.text == text and last.code == sheet.code
        and now() - last.at < 60 then
        last.at = now()
        return
    end
    push({ code = sheet.code, title = sheet.title or sheet.raid, auto = auto,
        text = label and (text ~= "" and label .. ". " .. text or label) or text,
        sheet = text ~= "" and before or nil })
end

local function trimSheets()
    local sheets = SideQuestDB.softres.sheets
    for i = #sheets, MAX_SHEETS + 1, -1 do
        local old = table.remove(sheets, i)
        push({ code = old.code, title = old.title or old.raid, text = "Moved here to make room for a newer sheet", sheet = copy(old) })
    end
end

SideQuest.On("SQ_READY", function()
    for _, sheet in ipairs(SideQuestDB.softres.sheets) do lastState[sheet] = copy(sheet) end
end)

function SoftRes.History()
    return SideQuestDB.softres.history or {}
end

--- Record something that affects a sheet's results without editing the sheet.
function SoftRes.Note(sheet, text)
    push({ code = sheet.code, title = sheet.title or sheet.raid, text = text })
    SideQuest.Fire("SQ_SOFTRES_CHANGED")
end

-- `mine` marks a sheet this player runs. Raiders who only hold a copy of the leader's sheet send nothing.
local function claim(sheet)
    if SideQuest.PugRoster.CanRunLoot() or not IsInGroup() then sheet.mine = true end
end

--- Sheets you run sync with the website unless you pause them.
function SoftRes.Syncing(sheet)
    return SoftRes.CanExport(sheet) and sheet.mine and not sheet.paused or false
end

function SoftRes.SetSync(sheet, on)
    if SoftRes.Syncing(sheet) == on then return end
    sheet.paused = not on or nil
    if on then sheet.mine = true end
    SoftRes.Note(sheet, on and "Website sync on" or "Website sync paused")
end

--- Bring back the sheet as it was just before `entry`. The current version goes into
-- history first, so this can be reversed too.
function SoftRes.Restore(entry)
    local run = SideQuest.PugLoot.Run()
    if run and run.round then return false, "Finish the current roll first." end
    if not entry.sheet then return false, "This older entry no longer has a saved copy." end
    local db = SideQuestDB.softres
    local sheet, before = copy(entry.sheet), nil
    local revision = sheet.revision or 1
    for i = #db.sheets, 1, -1 do
        local current = db.sheets[i]
        if current.code == sheet.code then
            before = copy(current)
            -- The website keeps a kill unless it is explicitly undone.
            local down = routeFor(sheet).down
            for boss, dead in pairs(current.route and current.route.down or {}) do
                if dead and not down[boss] then down[boss] = false end
            end
            -- Keep the newest website base so an export is compared with the right version.
            sheet.generated_at = current.generated_at
            revision = math.max(revision, current.revision or 1)
            table.remove(db.sheets, i)
        end
    end
    for _, old in ipairs(SoftRes.History()) do
        if old.sheet and old.sheet.code == sheet.code then revision = math.max(revision, old.sheet.revision or 1) end
    end
    sheet.revision = revision + 1
    if before then sheet.edited, sheet.routeEdited = true, true end
    table.insert(db.sheets, 1, sheet)
    db.active = sheet.code
    record(sheet, "Restored the copy from " .. date("%b %d, %I:%M %p", entry.at), before)
    trimSheets()
    SideQuest.Fire("SQ_SOFTRES_IMPORTED", sheet)
    return true, SoftRes.Syncing(sheet) and "Restored. The website gets this copy on your next /reload." or "Restored."
end

-- What the leader sets in game that the website doesn't know, and its `limits`, which a website from before them leaves out.
local OWN_FIELDS = { "keep", "freed", "blind", "ledger" }
local LIMIT_FIELDS = { "extra", "usable", "de", "own", "deKinds", "why", "cap", "copies", "itemRules", "bonus" }

--- Apply a decoded SQS1 payload: rejects any version but 1 (the contract's
-- only shape so far), keeps the newest MAX_SHEETS sheets (by code), and
-- makes the just-imported sheet the active one.
-- `keepActive` adds or updates the sheet without switching to it.
function SoftRes.Import(payload, replace, keepActive)
    if type(payload) ~= "table" then
        return false
    end
    if payload.v ~= 1 then
        SideQuest.Print("This soft reserve sheet needs a newer SideQuest -- update the addon.")
        return false
    end
    local db = SideQuestDB.softres
    for _, existing in ipairs(db.sheets) do
        local replacesRoute = existing.routeEdited and payload.downed_bosses ~= nil
        if existing.code == payload.code and (existing.edited or replacesRoute) and existing ~= replace then
            SideQuest.Print("This sheet has local changes. Use Raids > Reserves to confirm replacement.")
            return false, existing
        end
    end
    local sheet, before = buildSheet(payload), nil
    for i = #db.sheets, 1, -1 do
        if db.sheets[i].code == sheet.code then
            before = copy(db.sheets[i])
            if db.sheets[i].raid == sheet.raid then sheet.route = db.sheets[i].route end
            table.remove(db.sheets, i)
        end
    end
    -- New site exports include kills (even an empty list). A confirmed replacement
    -- takes the site's state; older exports still preserve a locally planned run.
    if payload.downed_bosses then
        sheet.route = nil
        if #payload.downed_bosses > 0 then
            sheet.route = { hidden = {}, down = {}, folded = {} }
            for _, name in ipairs(payload.downed_bosses) do
                sheet.route.down[name], sheet.route.folded[name] = true, true
            end
        end
    end
    applyBossPlan(sheet, payload.boss_plan)
    if before then
        sheet.ended_at, sheet.paused, sheet.mine = before.ended_at, before.paused, before.mine
        for _, key in ipairs(OWN_FIELDS) do sheet[key] = before[key] end
        if not payload.limits then for _, key in ipairs(LIMIT_FIELDS) do sheet[key] = before[key] end end
    end
    claim(sheet)
    sheet.siteState = SoftRes.PicksKey(payload)
    table.insert(db.sheets, 1, sheet)
    record(sheet, before and "Updated from the website"
        or (sheet.code:sub(1, 6) == "local-" and "Started a local sheet" or "Imported"), before)
    trimSheets()
    if keepActive then
        SideQuest.Fire("SQ_SOFTRES_CHANGED")
    else
        db.active = sheet.code
        SideQuest.Fire("SQ_SOFTRES_IMPORTED", sheet)
    end
    return true
end

--- Decode + apply a pasted "SQS1:" string. Prints why on failure, like
-- Sync.ImportString does for "SQI1:".
function SoftRes.ImportString(str, replace)
    local ok, payload = pcall(SideQuest.Codec.DecodeSR, str)
    if not ok then
        SideQuest.Print("That isn't a SideQuest soft reserve string.")
        return false
    end
    return SoftRes.Import(payload, replace)
end

function SoftRes.Sheets()
    return SideQuestDB.softres.sheets
end

local MIRROR = "local-lr-"
--- Keeps someone else's open picks (LootReserve.lua) as a local sheet, so tooltips, drop calls and PUG Loot use them.
-- There is only ever one: a new session replaces the last. It opens by itself unless you're on a sheet from today.
function SoftRes.Mirror(m)
    local db, code, classes = SideQuestDB.softres, MIRROR .. m.start, {}
    for _, member in ipairs(SideQuest.PugRoster.Members()) do classes[member.character] = member.class end
    -- LootReserve can hold on to a session after its raid. Its sheet has already gone to the website.
    for _, sheet in ipairs(db.sheets) do if sheet.ledger == code then return end end
    local entries, hard = {}, {}
    for i, e in ipairs(m.entries) do entries[i] = { name = e.character, class = classes[e.character], items = e.items } end
    for id in pairs(m.hard) do hard[#hard + 1] = id end
    table.sort(hard)
    local sheet = buildSheet({ v = 1, code = code, raid = m.raid, title = (m.raid or "Raid") .. " reserves",
        size = GetNumGroupMembers(), reserves = m.reserves, allow_double = m.allow_double, hard_reserves = hard,
        entries = entries })
    sheet.live, sheet.host = true, m.host
    local new = true
    for i = #db.sheets, 1, -1 do
        if db.sheets[i].code:sub(1, #MIRROR) == MIRROR and not db.sheets[i].taken then
            local old = table.remove(db.sheets, i)
            if old.code == code then
                new, sheet.route, sheet.revision, sheet.imported_at = false, old.route, (old.revision or 1) + 1, old.imported_at
            end
        end
    end
    table.insert(db.sheets, 1, sheet)
    lastState[sheet] = copy(sheet)
    trimSheets()
    local active = SoftRes.ActiveSheet()
    if new and (not active or active.ended_at or now() - (active.imported_at or 0) > 12 * 3600) then
        db.active = code
        SideQuest.Fire("SQ_SOFTRES_IMPORTED", sheet)
    else
        if new then SideQuest.Print("The raid's picks are saved as a sheet. Open it under Reserves > History > Sheets.") end
        SideQuest.Fire("SQ_SOFTRES_CHANGED")
    end
end

--- The session is over: its sheet stays, and can be edited and used for loot like any local one.
function SoftRes.EndMirror()
    for _, sheet in ipairs(SideQuestDB.softres.sheets) do
        if sheet.live then
            sheet.live = nil
            SideQuest.Fire("SQ_SOFTRES_CHANGED")
        end
    end
end
SideQuest.On("SQ_READY", function() SoftRes.EndMirror() end)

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
    local run = SideQuest.PugLoot.Run()
    if run and run.round then return false, "Finish the current roll first." end
    for _, s in ipairs(SideQuestDB.softres.sheets) do
        if s.code == code then
            if SideQuestDB.softres.active ~= code then
                record(s, "Opened this sheet")
            end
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

--- The reserves on an item that still count: each time someone wins it, one of theirs is used up. The sheet keeps
-- every pick, so its record and the website's stay complete.
function SoftRes.Claims(sheet, id)
    local picks = SoftRes.Reservers(sheet, id)
    if #picks == 0 then return picks end
    local aliases = SideQuestDB.softres.aliases[sheet.code] or {}
    for _, row in ipairs(SideQuestDB.softres.loot or {}) do
        if row.id == id and row.code == sheet.code and row.kind == "award" and row.character then
            for i, pick in ipairs(picks) do
                local name = SideQuest.CanonicalName(aliases[pick.character:lower()] or pick.character)
                if name and name:lower() == row.character:lower() then
                    pick.count = pick.count - 1
                    if pick.count == 0 then table.remove(picks, i) end
                    break
                end
            end
        end
    end
    return picks
end

-- A display filter must never lift an absent player's roll restriction.
function SoftRes.VisibleReservers(sheet, id)
    local picks = SoftRes.Claims(sheet, id)
    if #picks == 0 or not SideQuestDB.softres.groupOnly then return picks end
    local members = SideQuest.PugRoster.Members()
    local aliases = SideQuestDB.softres.aliases[sheet.code] or {}
    for i = #picks, 1, -1 do
        local name = picks[i].character
        local member = SideQuest.PugRoster.Resolve(members, aliases[name:lower()] or name)
        if member then picks[i].character = member.character else table.remove(picks, i) end
    end
    return picks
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
        if #reservers > 0 or sheet.hard_reserves[id] then
            table.insert(out, { item = sheet.items[id], reservers = reservers, hard = sheet.hard_reserves[id] })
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
    local members = SideQuest.PugRoster.Members()
    for _, member in ipairs(members) do member.first = firstName(member.character) end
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

--- The raid leader or master looter confirms a match: remembered as an alias for
-- this sheet, so the same typed name matches that raid member from then on.
function SoftRes.ConfirmAlias(sheetCode, typedName, raidMemberCharacter)
    if not SideQuest.PugRoster.CanRunLoot() then
        return false
    end
    if not sheetCode or not typedName or not raidMemberCharacter then
        return false
    end
    local aliases = SideQuestDB.softres.aliases
    aliases[sheetCode] = aliases[sheetCode] or {}
    aliases[sheetCode][typedName:lower()] = raidMemberCharacter
    for _, sheet in ipairs(SideQuestDB.softres.sheets) do
        if sheet.code == sheetCode then
            SoftRes.Note(sheet, "Matched sheet name " .. typedName .. " to " .. raidMemberCharacter:gsub("-", " ", 1))
        end
    end
    SideQuest.Fire("SQ_SOFTRES_ALIAS_CONFIRMED", sheetCode, typedName, raidMemberCharacter)
    return true
end

--------------------------------------------------------------------------
-- In-game sheets and local corrections. PUG rolls snapshot their rules on open.
--------------------------------------------------------------------------

local listening, parseItemId
SoftRes.requests = {}

local function changed()
    SideQuest.Fire("SQ_SOFTRES_CHANGED")
end

-- Saves a change the website should get too.
local function edited(sheet)
    if not sheet.live then
        sheet.edited = true
        claim(sheet)
        sheet.revision = (sheet.revision or 1) + 1
    end
    record(sheet)
    changed()
end

-- The website exports only picked items. Index the complete raid so a local
-- pick or a drop nobody reserved can still identify its encounter.
local drops, raidByBoss, raidByItem, rank = {}, {}, {}, {}
for raid, bosses in pairs(SideQuest.Data.RAID_DROPS) do
    for i, boss in ipairs(bosses) do
        if boss.name ~= "Trash" and boss.name ~= "Unassigned" then
            raidByBoss[boss.name], rank[boss.name] = raid, i
        end
        for _, id in ipairs(boss.items) do
            if drops[id] == nil then drops[id] = boss.name else drops[id] = false end
            raidByItem[id] = (raidByItem[id] == nil or raidByItem[id] == raid) and raid
        end
    end
end

local function bossName(item)
    local name = item.boss
    if type(name) == "string" and name:find("%S") then return name end
    return drops[item.id] or "Unassigned"
end

-- Local sheets can start in town. Use the first known raid pick until the
-- player enters the instance, without attaching the sheet to an unrelated raid.
local function raidFor(sheet)
    if SideQuest.Data.RAID_DROPS[sheet.raid] then return sheet.raid end
    if sheet.code:sub(1, 6) == "local-" then
        for _, id in ipairs(sheet.itemOrder) do
            local raid = raidByBoss[bossName(sheet.items[id])]
            if raid then return raid end
        end
    end
    return sheet.raid
end

function SoftRes.BossGroups(sheet, planning)
    local route, groups, byName = routeFor(sheet), {}, {}
    local function group(name)
        if not byName[name] then
            local boss = name ~= "Trash" and name ~= "Unassigned"
            local g = { name = name, boss = boss, hits = {}, hidden = route.hidden[name],
                down = route.down[name], folded = route.folded[name] }
            byName[name], groups[#groups + 1] = g, g
        end
        return byName[name]
    end
    for _, boss in ipairs(SideQuest.Data.RAID_DROPS[raidFor(sheet)] or {}) do
        if raidByBoss[boss.name] then group(boss.name) end
    end
    for _, hit in ipairs(SoftRes.ItemsWithReservers(sheet)) do
        local g = group(bossName(hit.item))
        g.hits[#g.hits + 1] = hit
    end
    local order = route.order or rank
    table.sort(groups, function(a, b)
        if a.boss ~= b.boss then return a.boss end
        local x, y = order[a.name] or 999, order[b.name] or 999
        if x ~= y then return x < y end
        return a.name < b.name
    end)
    if planning then return groups end
    local visible, upcoming = {}, nil
    for _, g in ipairs(groups) do
        if not g.hidden then
            -- Empty bosses still take their turn even when the picks list omits them.
            if not upcoming and g.boss and not g.down then upcoming = g end
            if #g.hits > 0 or route.planned or g.down then visible[#visible + 1] = g end
        end
    end
    return visible, upcoming
end

-- Only a website export has the base timestamp needed to detect newer changes.
function SoftRes.CanExport(sheet)
    return sheet and type(sheet.generated_at) == "string" and sheet.generated_at ~= ""
        and type(sheet.code) == "string" and sheet.code:match("^%w%w%w%w%w%w%w%w$") ~= nil
end

local MAX_EXPORT_LOOT = 200

local function asList(values)
    return #values > 0 and values or SideQuestJSON.EMPTY_ARRAY
end

local function lootRows(sheet)
    local loot = {}
    for _, row in ipairs(SoftRes.LootLog()) do
        if row.code == sheet.code and #loot < MAX_EXPORT_LOOT then
            loot[#loot + 1] = { id = row.id, name = row.name or SideQuest.GetItemInfo(row.id), kind = row.kind, to = row.character, from = row.from,
                how = row.detail, at = row.at }
        end
    end
    return loot
end

local function encodeUpdate(payload)
    return "SQR1:" .. SideQuestBase64.encode(SideQuestJSON.encode(payload))
end

--- Identifies a sheet's picks, hard reserves, limits, kills and boss plan, from either side's payload.
function SoftRes.PicksKey(payload)
    local parts = {}
    for i, entry in ipairs(payload.entries or {}) do
        local items = {}
        for j, id in ipairs(entry.items or {}) do items[j] = id end
        table.sort(items)
        parts[i] = tostring(entry.name):lower() .. "=" .. table.concat(items, ",")
    end
    table.sort(parts)
    local function sorted(values)
        local out = {}
        for i, value in ipairs(values or {}) do out[i] = tostring(value) end
        table.sort(out)
        return table.concat(out, ",")
    end
    local plan, rules = payload.boss_plan, payload.rules or {}
    local kinds = sorted(rules.hr_kinds)
    local extra = (rules.late or "full") ~= "full" and rules.late or ""
    local limits = limitsKey(payload)
    return table.concat({ table.concat(parts, ";"), sorted(payload.hard_reserves), sorted(payload.downed_bosses),
        plan and table.concat(plan.order or {}, ",") .. "/" .. sorted(plan.skipped) or "" }, "|")
        .. ((extra ~= "" or kinds ~= "") and ("|" .. extra .. "/" .. kinds) or "")
        .. (limits ~= "" and "|" .. limits or "")
end

local function updatePayload(sheet)
    local entries, hard, down, revived, order, skipped = {}, {}, {}, {}, {}, {}
    for i, entry in ipairs(sheet.entries) do
        entries[i] = { name = entry.character, class = entry.class, items = asList(entry.items) }
    end
    for id in pairs(sheet.hard_reserves) do hard[#hard + 1] = id end
    table.sort(hard)
    for _, group in ipairs(SoftRes.BossGroups(sheet, true)) do
        if group.boss then
            local name = group.name
            order[#order + 1] = name
            if group.hidden then skipped[#skipped + 1] = name end
            if group.down then down[#down + 1] = name
            elseif group.down == false then revived[#revived + 1] = name end
        end
    end
    local payload = {
        v = 1, code = sheet.code, generated_at = sheet.generated_at, raid = sheet.raid,
        seq = sheet.revision or 1, entries = asList(entries), hard_reserves = asList(hard),
        downed_bosses = asList(down), revived_bosses = asList(revived), limits = limitsFor(sheet),
    }
    if sheet.rules then
        local kinds = {}
        for _, kind in ipairs(SoftRes.KINDS) do if sheet.rules.hr[kind.key] then kinds[#kinds + 1] = kind.key end end
        payload.rules = { late = sheet.rules.late or "full", hr_kinds = asList(kinds) }
    end
    if sheet.route.planned then payload.boss_plan = { order = asList(order), skipped = asList(skipped) } end
    return payload
end

function SoftRes.WebsiteExport(sheet)
    if not SoftRes.CanExport(sheet) then return end
    local payload = updatePayload(sheet)
    -- Left out when empty: another computer with no log must not clear the site's.
    local loot = lootRows(sheet)
    if #loot > 0 then payload.loot = loot end
    payload.ended_at = sheet.ended_at
    payload.create = sheet.create
    -- The site only knows its raids' drops. Name anything else, so its reserves are valid there too.
    local items = {}
    for _, id in ipairs(sheet.itemOrder) do
        if not (drops[id] and raidByBoss[drops[id]] == sheet.raid) then
            local item = sheet.items[id]
            items[#items + 1] = { id = id, name = (item.name or SideQuest.ItemName(id)):sub(1, 100),
                quality = item.quality or select(3, SideQuest.GetItemInfo(id)) or 1 }
        end
        if #items == 40 then break end
    end
    if #items > 0 then payload.items = items end
    return encodeUpdate(payload)
end

--- The loot of a sheet with no edits to send. The site keeps it for the sheet's creator and touches nothing else.
-- One sheet goes per /reload: the one with the newest loot.
local function lootExport()
    local sheets = {}
    for _, sheet in ipairs(SoftRes.Sheets()) do
        if SoftRes.CanExport(sheet) and not sheet.paused then sheets[sheet.code] = sheet end
    end
    for _, row in ipairs(SoftRes.LootLog()) do
        local sheet = sheets[row.code]
        if sheet then
            return encodeUpdate({ v = 1, code = sheet.code, generated_at = sheet.generated_at, raid = sheet.raid, seq = 1,
                entries = SideQuestJSON.EMPTY_ARRAY, hard_reserves = SideQuestJSON.EMPTY_ARRAY, loot_only = true,
                loot = lootRows(sheet) })
        end
    end
end

--- Ends or reopens the raid. The website follows on the next reload.
function SoftRes.EndRaid(sheet, on)
    local run = SideQuest.PugLoot.Run()
    if on and run and run.sheet == sheet.code then
        local ok, reason = SideQuest.PugLoot.End()
        if not ok then return false, reason end
    end
    sheet.ended_at = on and now() or nil
    local linked = SoftRes.CanExport(sheet)
    if on and linked then SoftRes.SetSync(sheet, true) end
    SoftRes.Note(sheet, on and "Raid ended" or "Raid reopened")
    if not linked then
        return true, not on and "Raid reopened." or SideQuest.Data.RAID_DROPS[raidFor(sheet)]
            and "Raid ended. Leave the group, then type /reload to send its loot to the website."
            or "Raid ended. This sheet has no website copy."
    end
    return true, on and "Raid ended. Type /reload and Companion sends the loot to the website."
        or "Raid reopened. Type /reload to update the website."
end

local function unsent(sheet)
    return sheet and SoftRes.Syncing(sheet) and not sheet.site
        and (sheet.create or sheet.edited or sheet.routeEdited or sheet.ended_at) and true or false
end

--- What the next /reload or logout sends to the website: a sheet's edits, or just loot when there are none.
function SoftRes.PendingUpload()
    SoftRes.FileRun(SideQuest.PugLoot.Saved())
    SoftRes.PublishLocal()
    local active, logs = SoftRes.ActiveSheet(), {}
    for _, sheet in ipairs(SoftRes.Sheets()) do
        -- The website doesn't answer about a sheet that has ended, so that one goes once.
        if sheet ~= active and sheet.ledger and unsent(sheet) and not (sheet.ended_at and sheet.sent) then
            logs[#logs + 1] = sheet
        end
    end
    -- One of these goes once before the open sheet, then waits its turn, so neither can hold the other up.
    local pick = unsent(active) and active or logs[1]
    for _, sheet in ipairs(logs) do if not sheet.sent then pick = sheet; break end end
    if not pick then return lootExport() end
    pick.sent = true
    return SoftRes.WebsiteExport(pick)
end

--- Takes the leader's own sheets from the site. Whichever side changed last wins on its own; if picks changed on
--- both, the leader chooses with `UseSite` or `KeepMine`.
function SoftRes.ReceiveSheets(payloads)
    local run = SideQuest.PugLoot.Run()
    if run and run.round then return end
    for i = #payloads, 1, -1 do
        local payload, existing = payloads[i], nil
        for _, sheet in ipairs(SoftRes.Sheets()) do if sheet.code == payload.code then existing = sheet end end
        local active = SoftRes.ActiveSheet()
        local keepActive = active and active ~= existing and not active.ended_at or false
        if not existing then
            if SoftRes.Import(payload, nil, keepActive) then
                existing = SoftRes.Sheets()[1]
                SideQuest.Print("Your website sheet \"" .. (payload.title or payload.code) .. "\" is ready in Raids > Reserves.")
            end
        else
            local took = payload.addon
            local ours = took and took.generated_at == existing.generated_at
            if ours and took.seq == (existing.revision or 1) then
                existing.create, existing.edited, existing.routeEdited = nil, nil, nil
            end
            local site = SoftRes.PicksKey(payload)
            existing.locked, existing.discord = payload.locked and true or false, payload.discord
            if site == SoftRes.PicksKey(updatePayload(existing)) or site == existing.siteState or (ours and not took.changed) then
                existing.siteState = site
            elseif existing.edited then
                existing.site = payload
                SideQuest.Print("Picks changed on the website and here. Open Raids > Reserves > Sheet to choose which to keep.")
            else
                -- Kills and boss order made in game stay; only the picks were the site's to change.
                local route = existing.routeEdited and existing.route
                local revision = existing.revision
                if SoftRes.Import(payload, existing, keepActive) then
                    existing = SoftRes.Sheets()[1]
                    if route then
                        for boss, down in pairs(existing.route.down) do
                            if down and route.down[boss] == nil then route.down[boss] = true end
                        end
                        existing.route, existing.routeEdited, existing.revision = route, true, (revision or 1) + 1
                    end
                end
            end
        end
        if existing then existing.mine = true end
    end
    changed()
end

--- Settles a sheet whose picks changed in both places.
function SoftRes.UseSite(sheet)
    if not sheet.site then return false, "Nothing to choose." end
    local site = sheet.site
    if not SoftRes.Import(site, sheet) then return false, "Could not read the website copy." end
    changed()
    return true, "Using the website's picks. Your copy is in History."
end

function SoftRes.KeepMine(sheet)
    if not sheet.site then return false, "Nothing to choose." end
    -- Its export time tells the site this leader has seen every change up to then.
    sheet.generated_at, sheet.siteState, sheet.site = sheet.site.generated_at, SoftRes.PicksKey(sheet.site), nil
    sheet.revision = (sheet.revision or 1) + 1
    record(sheet, "Kept these picks over the website's")
    changed()
    return true, "Keeping your picks. Type /reload to send them to the website."
end

function SoftRes.RouteChanged(sheet, auto)
    sheet.revision = (sheet.revision or 1) + 1
    if SoftRes.CanExport(sheet) then sheet.routeEdited = true end
    claim(sheet)
    record(sheet, nil, nil, auto)
    changed()
end

-- Hard reserves by type. The raid tables don't list these drops, so match the item itself.
local function itemKind(id)
    local _, _, _, _, _, class, sub = C_Item.GetItemInfoInstant(id)
    return class, sub
end
SoftRes.KINDS = {
    { key = "patterns", label = "patterns & recipes", test = function(id) return itemKind(id) == 9 end },
    { key = "crystals", label = "crystals & mats", test = function(id) return itemKind(id) == 7 end },
    { key = "mounts", label = "mounts & pets", test = function(id)
        local class, sub = itemKind(id)
        return class == 15 and (sub == 2 or sub == 5)
    end },
    { key = "boe", label = "BoE epics", test = function(id)
        local quality, bind = select(3, SideQuest.GetItemInfo(id)), select(14, SideQuest.GetItemInfo(id))
        return quality == 4 and bind == 2
    end },
    -- Not one of the website's rules, so it stays in the addon (`sheet.own`).
    { key = "cheap", label = "greens & blues", own = true, test = function(id)
        local quality = select(3, SideQuest.GetItemInfo(id))
        return quality == 2 or quality == 3
    end },
}

--- Whether a whole type is hard reserved, and whether that's for disenchant.
function SoftRes.KindOn(sheet, key)
    local on = sheet.rules and sheet.rules.hr[key] or sheet.own and sheet.own[key] or false
    return on, on and sheet.deKinds ~= nil and sheet.deKinds[key] == true
end
SoftRes.LATE = { full = "full SRs", half = "half the SRs", one = "1 SR", none = "no SR" }
local LATE_ORDER = { "full", "half", "one", "none" }

--- The type rule that hard-reserves this item (its label and key), or nil.
function SoftRes.HardKind(sheet, id)
    for _, kind in ipairs(SoftRes.KINDS) do
        if SoftRes.KindOn(sheet, kind.key) and kind.test(id) then return kind.label, kind.key end
    end
end

--- What happens to a hard-reserved item: "hr" or "de" (disenchant), and the type rule's key when it comes from one.
function SoftRes.Fate(sheet, id)
    if sheet.hard_reserves[id] then return sheet.de and sheet.de[id] and "de" or "hr" end
    local _, key = SoftRes.HardKind(sheet, id)
    if key then return select(2, SoftRes.KindOn(sheet, key)) and "de" or "hr", key end
end

--- " (repair bots and flasks)": the leader's reason for a whole type when it has its own, or else for the fate, or nothing.
function SoftRes.Why(sheet, fate, kind)
    local why = sheet.why or {}
    local text = kind and why.kinds and why.kinds[kind] or why[fate]
    return text and " (" .. text .. ")" or ""
end

--- " (for Legs)": the item's own note, or else the reason for its type or fate.
function SoftRes.WhyItem(sheet, id)
    local rule = sheet.itemRules and sheet.itemRules[id]
    if rule and rule.note then return " (" .. rule.note .. ")" end
    local fate, kind = SoftRes.Fate(sheet, id)
    return SoftRes.Why(sheet, fate or "hr", kind)
end

--- "Hard reserved" or "For disenchant", with the reason.
function SoftRes.HardLabel(sheet, id)
    return (SoftRes.Fate(sheet, id) == "de" and "For disenchant" or "Hard reserved") .. SoftRes.WhyItem(sheet, id)
end

--- Hard reserved on its own, or by type. A pick already on the sheet beats a type rule, so it still goes to a roll.
function SoftRes.IsHard(sheet, id)
    if sheet.hard_reserves[id] then return true end
    return SoftRes.HardKind(sheet, id) ~= nil and #SoftRes.Reservers(sheet, id) == 0
end

--- Nobody can reserve it and everyone rolls when it drops. Hard reserving it, or its whole type, comes first.
function SoftRes.IsOpen(sheet, id)
    local rule = sheet.itemRules and sheet.itemRules[id]
    return rule ~= nil and rule.open == true and not SoftRes.IsHard(sheet, id)
end
SoftRes.OPEN = "No reserves, everyone rolls"

local function editRules(sheet, change)
    sheet.rules = sheet.rules or { late = "full", hr = {} }
    change(sheet.rules)
    -- The site keeps the rules with the boss plan, so send that too.
    routeFor(sheet).planned = true
    SoftRes.RouteChanged(sheet)
end

function SoftRes.ToggleKind(sheet, key)
    if sheet.deKinds then sheet.deKinds[key] = nil end
    for _, kind in ipairs(SoftRes.KINDS) do
        if kind.key == key and kind.own then
            sheet.own = sheet.own or {}
            sheet.own[key] = not sheet.own[key] or nil
            edited(sheet)
            return
        end
    end
    editRules(sheet, function(rules) rules.hr[key] = not rules.hr[key] or nil end)
end

--- Reservable -> hard reserved -> for disenchant -> reservable, for a whole type.
function SoftRes.CycleKind(sheet, key)
    local on, de = SoftRes.KindOn(sheet, key)
    if not on or de then return SoftRes.ToggleKind(sheet, key) end
    sheet.deKinds = sheet.deKinds or {}
    sheet.deKinds[key] = true
    edited(sheet)
end


--- Why things are hard reserved ("hr") or disenchanted ("de"), or why one whole type is (its key), posted with them.
--- Empty clears it, and a type goes back to the general reason.
function SoftRes.SetWhy(sheet, key, text)
    text = whyText(text)
    sheet.why = sheet.why or {}
    local why = sheet.why
    if key == "hr" or key == "de" then
        if why[key] == text then return end
        why[key] = text
    else
        local kinds = why.kinds or {}
        if kinds[key] == text then return end
        kinds[key] = text
        why.kinds = next(kinds) and kinds or nil
    end
    edited(sheet)
end
SoftRes.MAX_WHY = MAX_WHY

function SoftRes.NextLateRule(sheet)
    editRules(sheet, function(rules)
        for i, rule in ipairs(LATE_ORDER) do
            if rule == (rules.late or "full") then rules.late = LATE_ORDER[i % #LATE_ORDER + 1]; return end
        end
    end)
end

--- Reserves for someone who joins after the first kill.
function SoftRes.LateLimit(sheet)
    local rule, full = sheet.rules and sheet.rules.late or "full", sheet.reserves or 2
    return rule == "half" and math.ceil(full / 2) or rule == "one" and 1 or rule == "none" and 0 or full
end

-- A sheet LootReserve collects on this computer becomes ours with the first change.
local function own(sheet)
    if not sheet.live then return true end
    return SideQuest.LootReserve.TakeOver()
end

local MAX_PICKS = 12 -- per player, on the website too

--- Extra reserves for this player: their own, their class's and their role's, added up.
function SoftRes.Bonus(sheet, entry, character, member)
    local extra, bonus = sheet.extra and sheet.extra[character] or 0, sheet.bonus
    if not character or not bonus or not next(bonus) then return extra end
    member = member or SideQuest.PugRoster.Resolve(SideQuest.PugRoster.Members(), character)
    local class = member and member.class or entry and entry.class
    local role = entry and entry.role or member and SideQuest.PugRoster.Role(member)
    return extra + (class and bonus["class:" .. class] or 0) + (role and bonus["role:" .. role] or 0)
end

--- A player's reserves on one item can't pass this.
function SoftRes.CopyLimit(sheet)
    return not sheet.allow_double and 1 or sheet.copies or MAX_PICKS
end

--- How many players may reserve this item, or nil for any number.
function SoftRes.Cap(sheet, id)
    local rule = sheet.itemRules and sheet.itemRules[id]
    return rule and rule.cap or sheet.cap
end

--- The only classes that may reserve it, or nil for all: the leader's choice, or what the item itself says.
function SoftRes.Classes(sheet, id)
    local rule = sheet.itemRules and sheet.itemRules[id]
    return rule and rule.classes or SideQuest.PugRoster.ItemClasses(id)
end

--- Why this group member can't reserve one more of `id`: "class", "usable", "copies" or "full". The leader can still
-- add it for them.
function SoftRes.Blocked(sheet, member, entry, id)
    local classes, has = SoftRes.Classes(sheet, id), 0
    if classes and member.class then
        local fits = false
        for _, class in ipairs(classes) do fits = fits or class == member.class end
        if not fits then return "class" end
    end
    if SoftRes.Unusable(sheet, member, id) then return "usable" end
    for _, pick in ipairs(entry and entry.items or {}) do if pick == id then has = has + 1 end end
    if has >= SoftRes.CopyLimit(sheet) then return "copies" end
    local cap = SoftRes.Cap(sheet, id)
    if cap and has == 0 and #SoftRes.Reservers(sheet, id) >= cap then return "full" end
end

-- Gives a class ("class:PALADIN") or role ("role:healer") more reserves: none, 1, 2, 3 and back.
function SoftRes.CycleBonus(sheet, key)
    local ok, reason = own(sheet)
    if not ok then return false, reason end
    sheet.bonus = sheet.bonus or {}
    local n = ((sheet.bonus[key] or 0) + 1) % 4
    sheet.bonus[key] = n > 0 and n or nil
    edited(sheet)
    return true
end

--- Sets how many reserves one player may put on an item: 1 is no doubles, the sheet's whole limit is no limit.
function SoftRes.SetCopies(sheet, n)
    local limit = sheet.reserves or 2
    n = math.max(1, math.min(limit, n))
    local double = n > 1
    if double ~= sheet.allow_double then
        local ok, reason = SoftRes.SetLimits(sheet, limit, double)
        if not ok then return false, reason end
    else
        local ok, reason = own(sheet)
        if not ok then return false, reason end
    end
    sheet.copies = double and n < limit and n or nil
    edited(sheet)
    return true
end

--- Sets how many players may reserve one item. 0 is any number.
function SoftRes.SetCap(sheet, n)
    local ok, reason = own(sheet)
    if not ok then return false, reason end
    sheet.cap = n > 0 and math.min(40, n) or nil
    edited(sheet)
    return true
end

--- Changes one item's own rules: `cap` (0 is the sheet's), `class` (toggled), `note` or `open` (nobody can reserve it).
function SoftRes.SetItemRule(sheet, id, key, value)
    local ok, reason = own(sheet)
    if not ok then return false, reason end
    sheet.itemRules = sheet.itemRules or {}
    local rule = sheet.itemRules[id] or {}
    if key == "cap" then rule.cap = value > 0 and math.min(40, value) or nil
    elseif key == "open" then rule.open = value or nil
    elseif key == "note" then
        value = whyText(value)
        if rule.note == value then return true end
        rule.note = value
    else
        local classes, had = {}, false
        for _, class in ipairs(rule.classes or {}) do
            if class == value then had = true else classes[#classes + 1] = class end
        end
        if not had then classes[#classes + 1] = value end
        table.sort(classes)
        rule.classes = #classes > 0 and classes or nil
    end
    sheet.itemRules[id] = next(rule) and rule or nil
    if not sheet.items[id] then
        sheet.items[id] = { id = id, name = SideQuest.ItemName(id) }
        sheet.itemOrder[#sheet.itemOrder + 1] = id
    end
    edited(sheet)
    return true
end

--- How many picks a player may have now, with the extra ones the leader gave them. After the first kill they keep
-- what they had, or get the late allowance. `character` is the group member; without one it's the sheet's own limit.
function SoftRes.PickLimit(sheet, entry, character, member)
    local started, extra = false, SoftRes.Bonus(sheet, entry, character, member)
    for _, down in pairs(sheet.route and sheet.route.down or {}) do started = started or down end
    if not started then return math.min(MAX_PICKS, (sheet.reserves or 2) + extra) end
    return math.max(math.min(MAX_PICKS, SoftRes.LateLimit(sheet) + extra), entry and #entry.items or 0)
end

local MAX_EXTRA = 8 -- the website takes 12 picks per player, and a sheet's limit goes up to 4

--- Gives one group member more reserves than the rest, or takes them back. Picks they already made stay.
function SoftRes.AddExtra(sheet, character, delta)
    if not SideQuest.PugRoster.CanRunLoot() then return false, "Only the leader or master looter can do that." end
    local ok, reason = own(sheet)
    if not ok then return false, reason end
    local extra = math.max(0, math.min(MAX_EXTRA, (sheet.extra and sheet.extra[character] or 0) + delta))
    sheet.extra = sheet.extra or {}
    sheet.extra[character] = extra > 0 and extra or nil
    edited(sheet)
    return true, character:gsub("-", " ", 1) .. " can reserve " .. SoftRes.PickLimit(sheet, nil, character) .. "."
end

--- With this on, players can't take back a pick they made. The leader still can.
function SoftRes.ToggleKeep(sheet)
    if not own(sheet) then return end
    sheet.keep, sheet.freed = not sheet.keep or nil, nil
    record(sheet)
    changed()
end

--- With this on, players only see their own picks in game. The leader sees them all.
function SoftRes.ToggleBlind(sheet)
    if not own(sheet) then return end
    sheet.blind = not sheet.blind or nil
    record(sheet)
    changed()
end

--- With this on, a player can't reserve armor or weapons their class can't use.
function SoftRes.ToggleUsable(sheet)
    if not own(sheet) then return end
    sheet.usable = not sheet.usable or nil
    edited(sheet)
end

--- Whether the sheet's usable-items rule keeps this group member from reserving `id`.
function SoftRes.Unusable(sheet, member, id)
    if not sheet.usable then return false end
    return SideQuest.PugRoster.Check({ online = true, class = member.class }, SideQuest.PugRoster.Eligibility(id)) ~= nil
end

--- A sheet the website already has takes its limit from there.
function SoftRes.CanSetLimits(sheet)
    return not SoftRes.CanExport(sheet) or sheet.create ~= nil and not sheet.sent
end

function SoftRes.SetLimits(sheet, reserves, double)
    if not SoftRes.CanSetLimits(sheet) then return false, "Change the SR limit on the website." end
    if not SideQuest.PugRoster.CanRunLoot() then return false, "Only the leader or master looter can do that." end
    local ok, reason = own(sheet)
    if not ok then return false, reason end
    sheet.reserves, sheet.allow_double = math.max(1, math.min(4, reserves)), double
    if not double or sheet.copies and sheet.copies >= sheet.reserves then sheet.copies = nil end
    if sheet.create then sheet.create.reserves, sheet.create.allow_double = sheet.reserves, double end
    record(sheet)
    changed()
    return true
end

--- Whether `character` has to keep the picks they made.
function SoftRes.IsKept(sheet, character)
    return sheet.keep == true and not (sheet.freed and sheet.freed[character])
end

--- Lets one player change their picks on a sheet that locks them, or locks them again.
function SoftRes.ToggleFreed(sheet, character)
    if not SideQuest.PugRoster.CanRunLoot() then return false, "Only the leader or master looter can do that." end
    sheet.freed = sheet.freed or {}
    sheet.freed[character] = not sheet.freed[character] or nil
    record(sheet)
    changed()
    return true, character:gsub("-", " ", 1) .. (sheet.freed[character] and " can change their picks."
        or "'s picks are locked again.")
end

--- The rules beyond who has what, for group chat. Empty when there are none. HardLines has the hard reserves.
function SoftRes.RulesText(sheet)
    local parts = {}
    if (sheet.rules and sheet.rules.late or "full") ~= "full" then
        local late = SoftRes.LateLimit(sheet)
        parts[#parts + 1] = late == 0 and "Late joiners: no SR, MS > OS on unreserved items."
            or "Late joiners: " .. late .. " SR."
    end
    if sheet.keep then parts[#parts + 1] = "Picks lock once made." end
    if sheet.cap then parts[#parts + 1] = "Up to " .. sheet.cap .. (sheet.cap == 1 and " player" or " players") .. " per item." end
    if sheet.usable then parts[#parts + 1] = "Only items your class can use." end
    local bonus = {}
    for key, n in pairs(sheet.bonus or {}) do bonus[#bonus + 1] = key:match(":(.+)$"):lower() .. "s +" .. n end
    table.sort(bonus)
    if #bonus > 0 then parts[#parts + 1] = "Extra SR: " .. table.concat(bonus, ", ") .. "." end
    return table.concat(parts, " ")
end

function SoftRes.MoveBoss(sheet, index, delta)
    local groups = SoftRes.BossGroups(sheet, true)
    local nextIndex = index + delta
    if not groups[nextIndex] or not groups[nextIndex].boss then return end
    groups[index], groups[nextIndex] = groups[nextIndex], groups[index]
    local route = routeFor(sheet)
    route.order, route.planned = {}, true
    for i, g in ipairs(groups) do route.order[g.name] = i end
    SoftRes.RouteChanged(sheet)
end

function SoftRes.SetBossDown(sheet, name, down, auto)
    local route = routeFor(sheet)
    route.down[name], route.folded[name] = down, down
    SoftRes.RouteChanged(sheet, auto)
end

local function activeRaid(sheet)
    local zone, kind = GetInstanceInfo()
    return SideQuest.Unsecret(kind) == "raid" and SideQuest.Unsecret(zone) == raidFor(sheet)
end

local CODE_CHARS = "ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789"

local function newCode()
    local code = ""
    for _ = 1, 8 do
        local n = math.random(#CODE_CHARS)
        code = code .. CODE_CHARS:sub(n, n)
    end
    return code
end

local function siteUrl(code) return SideQuest.Herald.SITE_URL .. "/softres/sheet/?id=" .. code end

-- A minute back, so a slightly fast realm clock is never in the site's future.
local function siteTime() return date("!%Y-%m-%dT%H:%M:%SZ", now() - 60) end

-- A sheet with its website code and link. The website adds it on the next /reload.
local function siteSheet(raid, at, limit, double, code, keepActive)
    code = code or newCode()
    local title = raid .. " " .. date("%b %d", at)
    SoftRes.Import({ v = 1, code = code, title = title, raid = raid, size = GetNumGroupMembers(), reserves = limit,
        allow_double = double, url = siteUrl(code), generated_at = siteTime() }, nil, keepActive)
    local sheet = SoftRes.Sheets()[1]
    sheet.create = { title = title, reserves = limit, allow_double = double }
    return sheet
end

local function sheetByCode(code)
    for _, sheet in ipairs(SoftRes.Sheets()) do if sheet.code == code then return sheet end end
end

-- Keeps the loot of a run that has no sheet for `raid`, so the website's Ledger still gets it. The open sheet stays open.
local function runSheet(run, raid)
    run.logs = run.logs or {}
    local code = run.logs[raid]
    local sheet = code and sheetByCode(code)
    if not sheet then
        sheet = siteSheet(raid, run.started, 1, false, code, true)
        sheet.mine, sheet.ledger = true, true
        run.logs[raid] = sheet.code
        if not code then
            SideQuest.Print("This run's " .. raid .. " loot goes in the website's Ledger. Type /reload after the raid to send it.")
        end
    end
    return sheet
end

local function openSheet()
    local sheet = SoftRes.ActiveSheet()
    return sheet and activeRaid(sheet) and sheet or nil
end

-- Where a drop in this raid is logged: the open sheet, or else the run's own.
local function lootSheet()
    local sheet, run = openSheet(), SideQuest.PugLoot.Run()
    if sheet or not run then return sheet end
    local zone, kind = GetInstanceInfo()
    zone = SideQuest.Unsecret(zone)
    if SideQuest.Unsecret(kind) == "raid" and zone and SideQuest.Data.RAID_DROPS[zone] then return runSheet(run, zone) end
end

SideQuest.On("ENCOUNTER_END", function(id, name, _, _, success)
    success = SideQuest.Unsecret(success)
    name = SideQuest.Data.RAID_ENCOUNTERS[SideQuest.Unsecret(id)] or SideQuest.Unsecret(name)
    if not name or not (success == true or success == 1) then return end
    local sheet, run = openSheet(), SideQuest.PugLoot.Run()
    if sheet and run and run.sheet ~= sheet.code then return end
    sheet = sheet or lootSheet()
    if not sheet then return end
    for _, g in ipairs(SoftRes.BossGroups(sheet, true)) do
        if g.boss and g.name == name and not g.down then
            SoftRes.SetBossDown(sheet, name, true, true)
            return
        end
    end
end)

--------------------------------------------------------------------------
-- Loot log: one row per item. An item can be looted to the master looter's
-- bags, awarded, then traded, in any order.
--------------------------------------------------------------------------

local MAX_LOOT = 400
local LOOT_WINDOW = 2 * 3600 -- the trade window for a soulbound raid drop

local function lootLog()
    local db = SideQuestDB.softres
    db.loot = db.loot or {}
    return db.loot
end

local function addLoot(entry)
    local log, at = lootLog(), 1
    while log[at] and log[at].at > entry.at do at = at + 1 end
    table.insert(log, at, entry)
    for i = #log, MAX_LOOT + 1, -1 do log[i] = nil end
end

--- An award from a SideQuest roll or Gargul. `code` nil means the sheet for the raid you're in.
function SoftRes.LogAward(code, award)
    if not code then
        local sheet = lootSheet()
        if not sheet then return end
        code = sheet.code
    end
    award.code, award.kind = code, award.de and "de" or "award"
    -- It is no longer just "looted" by whoever carried it.
    local log, me, carried, dropped = lootLog(), SideQuest.NormalizeUnit("player"), nil, nil
    for i, row in ipairs(log) do
        if row.id == award.id and row.code == code and math.abs(award.at - row.at) < LOOT_WINDOW then
            if row.kind == "dropped" then dropped = dropped or i
            elseif row.kind == "looted" then
                if row.character == award.character then carried = i; break end
                if row.character == me then carried = carried or i end
            end
        end
    end
    local old = (carried or dropped) and table.remove(log, carried or dropped)
    if old then
        award.src = old.src
        award.received = award.received or carried ~= nil
    end
    -- Not handed out by the game: whoever has it still has to trade it over.
    if award.handOver and (award.de or award.character == me or old and old.kind == "looted" and old.character == award.character) then
        award.handOver = nil
    end
    addLoot(award)
end

local FILE_WITHIN = 7 * 86400 -- a raid week

--- Gives the sheets you ran without the website a code there once their raid dropped something, so the Ledger gets them.
-- Only after you leave the group: until then LootReserve and open picks still know a sheet by its old code.
function SoftRes.PublishLocal()
    if IsInGroup() then return end
    local db, me = SideQuestDB.softres, SideQuest.NormalizeUnit("player")
    for _, sheet in ipairs(db.sheets) do
        local old, raid, first, last = sheet.code, raidFor(sheet), nil, nil
        if old:sub(1, 6) == "local-" and (sheet.host == nil or sheet.host == me) and SideQuest.Data.RAID_DROPS[raid] then
            for _, row in ipairs(lootLog()) do -- newest first
                if row.code == old then last, first = last or row.at, row.at end
            end
        end
        if last and now() - last <= FILE_WITHIN then
            local code = newCode()
            for _, row in ipairs(lootLog()) do if row.code == old then row.code = code end end
            for _, entry in ipairs(db.history or {}) do
                if entry.code == old then
                    entry.code = code
                    if entry.sheet then entry.sheet.code = code end
                end
            end
            for _, run in pairs(SideQuestDB.pugRuns or {}) do if run.sheet == old then run.sheet = code end end
            db.aliases[code], db.aliases[old] = db.aliases[old], nil
            if db.active == old then db.active = code end
            sheet.code, sheet.url, sheet.generated_at, sheet.raid = code, siteUrl(code), siteTime(), raid
            sheet.title = raid .. " " .. date("%b %d", first)
            sheet.live, sheet.host, sheet.mine, sheet.ledger = nil, nil, true, old
            sheet.create = { title = sheet.title, reserves = math.max(1, math.min(4, sheet.reserves)), allow_double = sheet.allow_double }
            record(sheet, "Added to the website's Ledger")
        end
    end
end

--- Logs what a run handed out in a raid while no sheet was open for it.
function SoftRes.FileRun(run)
    if not run or now() - run.started > FILE_WITHIN then return end
    local missing, raid = {}, nil
    for _, won in ipairs(run.history or {}) do
        local logged = false
        for _, row in ipairs(lootLog()) do
            if row.id == won.id and math.abs(row.at - won.at) <= 5 then logged = true; break end
        end
        if not logged then
            missing[#missing + 1] = won
            raid = raid or raidByItem[won.id]
        end
    end
    if not raid then return end
    for _, won in ipairs(missing) do
        -- An item no raid claims dropped in the same raid as the one before it.
        raid = raidByItem[won.id] or raid
        local bid = run.mode == "gold" or run.mode == "dkp"
        SoftRes.LogAward(runSheet(run, raid).code, { id = won.id, name = SideQuest.GetItemInfo(won.id), character = won.character,
            de = won.de, at = won.at, detail = not won.de and (won.given and "Given by the leader"
                or not bid and (won.off and "OS roll " or run.mode == "msos" and "MS roll " or "Roll ") .. won.score) or nil })
    end
end

--- Items won but not traded to their winner yet, oldest first, while they can still be traded.
function SoftRes.Owed()
    local rows = {}
    for _, row in ipairs(lootLog()) do
        if row.handOver and now() - row.at < LOOT_WINDOW then table.insert(rows, 1, row) end
    end
    return rows
end

--- Seconds left to trade it.
function SoftRes.TradeLeft(row) return math.max(0, row.at + LOOT_WINDOW - now()) end

--- Ticks one off by hand.
function SoftRes.HandedOver(row)
    row.handOver = nil
    changed()
end

local function logReceived(sheet, character, id, name)
    local me, awarded, dropped = SideQuest.NormalizeUnit("player"), nil, nil
    for _, row in ipairs(lootLog()) do
        if row.id == id and row.code == sheet.code and now() - row.at < LOOT_WINDOW then
            if row.kind == "dropped" then dropped = row
            elseif row.kind ~= "looted" and not row.received then
                if row.character == character then awarded = row; break end
                if character == me then awarded = awarded or row end
            end
        end
    end
    if awarded then
        if awarded.character == character then awarded.handOver = nil end
        awarded.received = true
        return
    end
    if dropped then dropped.kind, dropped.character = "looted", character; return end
    addLoot({ code = sheet.code, kind = "looted", id = id, name = name, character = character, at = now() })
end

local function lootPattern(format)
    return "^" .. format:gsub("%%%d?%$?s.*$", "%%s"):gsub("([%.%-%+%?%(%)%[%]%$%^%*])", "%%%1"):gsub("%%s", "(.+)")
end
local selfLoot = lootPattern(_G.LOOT_ITEM_SELF or "You receive loot: %s.")
local otherLoot = "^" .. (_G.LOOT_ITEM or "%s receives loot: %s."):gsub("([%.%-%+%?%(%)%[%]%^%*])", "%%%1")
    :gsub("%%%d?%$?s", "(.+)")

-- Raid drops and epic gear only. Badges and materials go to everyone.
local function worthLogging(sheet, id, link)
    if drops[id] ~= nil or #SoftRes.Reservers(sheet, id) > 0 then return true end
    local quality = tonumber(link:match("|cnIQ(%d)")) or select(3, SideQuest.GetItemInfo(id)) or 0
    local class = select(6, C_Item.GetItemInfoInstant(id))
    return quality >= 4 and (class == 2 or class == 4)
end

SideQuest.On("CHAT_MSG_LOOT", function(text)
    text = SideQuest.Unsecret(text)
    local id = text and tonumber(text:match("|Hitem:(%d+)"))
    if not id then return end
    if not worthLogging(openSheet(), id, text) then return end
    local sheet = lootSheet()
    if not sheet then return end
    local character
    if text:match(selfLoot) then character = SideQuest.NormalizeUnit("player")
    else character = SideQuest.CanonicalName((text:match(otherLoot))) end
    if not character then return end
    logReceived(sheet, character, id, text:match("|h%[(.-)%]|h"))
    changed()
end)

-- Everything on a corpse gets a row when it is opened, so a drop nobody awards still shows.
-- `src` keeps a reopened corpse from adding it twice.
local function logDrops()
    local open, onCorpse, added = openSheet(), {}, false
    for slot = 1, GetNumLootItems and GetNumLootItems() or 0 do
        local link = SideQuest.Unsecret(GetLootSlotLink(slot))
        local id, src = parseItemId(link), GetLootSourceInfo and SideQuest.Unsecret(GetLootSourceInfo(slot))
        if id and src and worthLogging(open, id, link) then
            local key = src .. "|" .. id
            onCorpse[key] = onCorpse[key] or { id = id, src = src, name = link:match("|h%[(.-)%]|h"), count = 0 }
            onCorpse[key].count = onCorpse[key].count + 1
        end
    end
    local sheet = next(onCorpse) and lootSheet()
    if not sheet then return end
    for _, drop in pairs(onCorpse) do
        for _, row in ipairs(lootLog()) do
            if row.id == drop.id and row.src == drop.src then drop.count = drop.count - 1 end
        end
        for _ = 1, drop.count do
            addLoot({ code = sheet.code, kind = "dropped", id = drop.id, src = drop.src, name = drop.name, at = now() })
            added = true
        end
    end
    if added then changed() end
end

--- Marks a drop as disenchanted by hand, or takes that back.
function SoftRes.MarkDisenchanted(row, on)
    if on then row.was, row.kind = row.kind, "de" elseif row.was then row.kind, row.was = row.was, nil end
    changed()
end

-- Berkshire watches the actual cast. Its log says which raid drops were really destroyed, on any character.
local function readDisenchants()
    local db, log = _G.BerkshireDB, lootLog()
    local events = type(db) == "table" and type(db.ledger) == "table" and db.ledger.events
    local oldest = log[#log] and log[#log].at
    if type(events) ~= "table" or not oldest then return end
    for i = #events, 1, -1 do
        local event = events[i]
        local at = type(event) == "table" and tonumber(event.t)
        if at and at < oldest then return end
        if at and event.type == "disenchant" then
            local key, match = "de:" .. tostring(event.id or at), nil
            for _, row in ipairs(log) do
                if row.destroyed == key then match = nil; break end
                if row.id == event.itemID and not row.destroyed and row.at <= at and row.kind ~= "award" then
                    match = match or row
                end
            end
            if match then
                match.kind, match.destroyed = "de", key
                match.detail = "Disenchanted by " .. tostring(event.char or "you")
            end
        end
    end
end

-- A hand trade moves an item nobody rolled for.
local trade
local function movedInTrade(id, from, to)
    for _, row in ipairs(SoftRes.Owed()) do
        if row.id == id and row.character == to then row.handOver = nil; return true end
    end
    for _, row in ipairs(lootLog()) do
        if row.id == id and row.character == from and now() - row.at < LOOT_WINDOW
            and (row.kind == "looted" or row.kind == "traded") then
            row.character, row.from, row.kind = to, from, "traded"
            return true
        end
    end
end
SideQuest.On("TRADE_ACCEPT_UPDATE", function(mine, theirs)
    trade = nil
    if mine ~= 1 and theirs ~= 1 then return end
    trade = { with = SideQuest.NormalizeUnit("NPC"), given = {}, taken = {} }
    for slot = 1, 6 do
        trade.given[slot] = parseItemId(SideQuest.Unsecret(GetTradePlayerItemLink(slot))) or false
        trade.taken[slot] = parseItemId(SideQuest.Unsecret(GetTradeTargetItemLink(slot))) or false
    end
end)
SideQuest.On("UI_INFO_MESSAGE", function(kind)
    if not trade or not trade.with or kind ~= _G.LE_GAME_ERR_TRADE_COMPLETE then return end
    local done, me, moved = trade, SideQuest.NormalizeUnit("player"), false
    trade = nil
    for slot = 1, 6 do
        moved = done.given[slot] and movedInTrade(done.given[slot], me, done.with) or moved
        moved = done.taken[slot] and movedInTrade(done.taken[slot], done.with, me) or moved
    end
    if moved then changed() end
end)
SideQuest.On("TRADE_SHOW", function()
    local with, items = SideQuest.NormalizeUnit("NPC"), {}
    for _, row in ipairs(SoftRes.Owed()) do
        if row.character == with then
            local name, link = SideQuest.GetItemInfo(row.id)
            items[#items + 1] = link or name or row.name
        end
    end
    if #items > 0 then SideQuest.Print("Still to hand over to " .. with:gsub("-", " ", 1) .. ": " .. table.concat(items, ", ") .. ".") end
end)
SideQuest.RegisterGameEvent("TRADE_SHOW")
SideQuest.RegisterGameEvent("TRADE_ACCEPT_UPDATE")
SideQuest.RegisterGameEvent("UI_INFO_MESSAGE")

local function gargulResult(award)
    if award.LC then return "Loot council" end
    if (tonumber(award.GDKPCost) or 0) > 0 then return award.GDKPCost .. "g" end
    local best
    for _, roll in ipairs(award.Rolls or {}) do
        if roll.player == award.awardedTo and roll.classification == award.winningRollType
            and (not best or roll.amount > best) then best = roll.amount end
    end
    local kind = award.SR and "SR" or award.OS and "OS" or award.winningRollType
    return kind and best and (kind .. " roll " .. best) or kind or "Awarded"
end

-- Gargul tags each award with the softres.it raid, which an imported sheet keeps in its title.
local function gargulAward(award, live)
    if type(award) ~= "table" or not award.checksum or not award.itemID or not award.awardedTo then return end
    local de = award.awardedTo == "||de||"
    local character = not de and SideQuest.CanonicalName(award.awardedTo) or nil
    for _, row in ipairs(lootLog()) do
        if row.key == award.checksum then
            if row.character ~= character then
                row.character, row.kind, row.detail = character, de and "de" or "award", not de and "Winner changed" or nil
            end
            return
        end
    end
    local code
    if type(award.softresID) == "string" and #award.softresID >= 6 then
        for _, sheet in ipairs(SoftRes.Sheets()) do
            if (sheet.title or ""):find(award.softresID, 1, true) then code = sheet.code; break end
        end
    end
    if not code and not live then return end
    SoftRes.LogAward(code, { key = award.checksum, id = award.itemID, de = de or nil, character = character,
        name = (award.itemLink or ""):match("|h%[(.-)%]|h"), at = tonumber(award.timestamp) or now(),
        received = not live and award.received or nil,
        detail = not de and gargulResult(award) or nil })
end

local hooked
local function hookGargul()
    local gargul = _G.Gargul
    if hooked or type(gargul) ~= "table" or not gargul.Events or not gargul.Events.register then return end
    hooked = true
    for _, event in ipairs({ "GL.ITEM_AWARDED", "GL.ITEM_AWARD_EDITED" }) do
        gargul.Events:register("SideQuest" .. event, event, function(_, award)
            gargulAward(award, true)
            changed()
        end)
    end
    gargul.Events:register("SideQuestGL.ITEM_UNAWARDED", "GL.ITEM_UNAWARDED", function(_, award)
        for i, row in ipairs(lootLog()) do
            if row.key and row.key == award.checksum then table.remove(lootLog(), i); break end
        end
        changed()
    end)
end
SideQuest.On("PLAYER_ENTERING_WORLD", hookGargul)
-- At login too, so the game has loaded the items' names by the next /reload.
SideQuest.On("SQ_READY", function() SoftRes.FileRun(SideQuest.PugLoot.Saved()) end)

--- Every logged drop, newest first. Picks up Gargul awards made before SideQuest was watching.
function SoftRes.LootLog()
    hookGargul()
    local db = type(_G.Gargul) == "table" and _G.Gargul.DB
    for _, award in pairs(db and db.AwardHistory or {}) do gargulAward(award) end
    readDisenchants()
    return lootLog()
end

function SoftRes.DropSource(id)
    return drops[id] or nil
end

--- Raids whose sheets the website can host.
function SoftRes.SiteRaids()
    local names = {}
    for name in pairs(SideQuest.Data.RAID_DROPS) do names[#names + 1] = name end
    table.sort(names)
    return names
end

--- Starts a sheet. One for a raid the site knows gets its website code and link now, and goes up on the next
--- /reload. Any other group's sheet stays in the addon, unless it's used in one of those raids.
function SoftRes.NewSheet(limit, raid, single)
    if not SideQuest.PugRoster.CanRunLoot() then return false, "Only the leader or master looter can start a sheet." end
    if not limit or limit < 1 or limit > 4 or limit ~= math.floor(limit) then return false, "Use 1 to 4 SRs." end
    local run = SideQuest.PugLoot.Run()
    if run and run.round then return false, "Finish the current roll first." end
    if raid then
        siteSheet(raid, now(), limit, not single)
        changed()
        return true, "Sheet started. Type /reload to put it on the website, then post its link."
    end
    local code = "local-" .. now()
    for _, sheet in ipairs(SoftRes.Sheets()) do
        if sheet.code == code then return false, "You just started a sheet." end
    end
    local zone = GetInstanceInfo and GetInstanceInfo()
    SoftRes.Import({ v = 1, code = code, title = "In-game reserves", raid = zone or "Group",
        size = GetNumGroupMembers(), reserves = limit, allow_double = not single })
    return true, "Local sheet started. Turn on whispers to collect requests."
end

function SoftRes.Listening()
    return listening ~= nil and listening == SoftRes.ActiveSheet()
end

function SoftRes.SetListening(on)
    if on then
        if not SoftRes.ActiveSheet() then return false, "Start or import a sheet first." end
        if not IsInGroup() or not SideQuest.PugRoster.CanRunLoot() then return false, "Lead a group or be its master looter." end
        local ok, reason = own(SoftRes.ActiveSheet())
        if not ok then return false, reason end
        if SideQuest.LootReserve.IsOpen() then return true, "Picks are open, so whispers are answered right away." end
    end
    listening = on and SoftRes.ActiveSheet() or nil
    changed()
    if not on then return true, "Whispers off." end
    -- Gargul answers the same command from its own copy of the reserves.
    local settings = type(_G.Gargul) == "table" and _G.Gargul.Settings
    if type(settings) == "table" and type(settings.get) == "function" then
        local ok, answers = pcall(settings.get, settings, "SoftRes.enableWhisperCommand", true)
        if ok and answers then
            return true, "Whispers on. Gargul is loaded and also answers !sr. Turn that off in Gargul's settings."
        end
    end
    return true, "Whispers on. Approve or deny each request here."
end

local lookupTimes = {}
local function resetInbox()
    lookupTimes = {}
    listening, SoftRes.requests = nil, {}
    changed()
end
SideQuest.On("SQ_SOFTRES_IMPORTED", resetInbox)
SideQuest.On("SQ_SOFTRES_ACTIVE_CHANGED", resetInbox)
SideQuest.On("GROUP_LEFT", resetInbox)
local function checkInbox()
    if (listening or next(SoftRes.requests)) and (not IsInGroup() or not SideQuest.PugRoster.CanRunLoot()) then resetInbox() end
end
SideQuest.On("GROUP_ROSTER_UPDATE", checkInbox)
SideQuest.On("PARTY_LOOT_METHOD_CHANGED", checkInbox)

function SoftRes.Dismiss(request)
    for i, current in ipairs(SoftRes.requests) do
        if request == current then
            table.remove(SoftRes.requests, i)
            changed()
            return
        end
    end
end

local function requestName(sheet, id)
    local item = sheet and sheet.items[id]
    return (item and item.name or SideQuest.ItemName(id)):gsub("[|%c]", "")
end

--- What an approved player hears.
function SoftRes.ApproveText(request)
    return "Your soft reserve is in: " .. requestName(SoftRes.ActiveSheet(), tonumber(request.query)) .. "."
end

--- Adds a whispered request to the sheet and tells the player. A request that can't be added stays in the list.
function SoftRes.Approve(request)
    local sheet, id = SoftRes.ActiveSheet(), tonumber(request.query)
    if not sheet or not id then return false, "Choose the item for this request first." end
    local ok, message = SoftRes.ChangePick(sheet, { id = id, name = requestName(sheet, id) }, request.player, false, "Approved whisper")
    if not ok then return false, message end
    SoftRes.Dismiss(request)
    SideQuest.SendWhisper(request.player, SoftRes.ApproveText(request))
    return true, message
end

--- What a denied player hears, and the item's name.
function SoftRes.DenyText(request, reason)
    local id = tonumber(request.query)
    local name = id and requestName(SoftRes.ActiveSheet(), id) or request.query
    reason = (reason or ""):gsub("[|%c]", ""):match("^%s*(.-)%s*$")
    return ("Your soft reserve for " .. name .. " was not added" .. (reason ~= "" and ": " .. reason or ".")):sub(1, 255), name
end

--- Drops a whispered request and tells the player, with the leader's reason when there is one.
function SoftRes.Deny(request, reason)
    local text, name = SoftRes.DenyText(request, reason)
    SoftRes.Dismiss(request)
    SideQuest.SendWhisper(request.player, text)
    return true, "Denied " .. name .. " for " .. request.player .. " and let them know."
end

local INBOX_WORDS = { reserve = true, res = true, myres = true, myreserves = true }

-- Do not run a catalog search or execute chat markup from a whisper. Keep
-- only item IDs or a plain search term until the leader reviews it.
SideQuest.On("CHAT_MSG_WHISPER", function(text, sender, _, _, _, flags)
    if not listening or not IsInGroup() or not SideQuest.PugRoster.CanRunLoot() then return end
    if SideQuest.LootReserve.Taking() then return end -- picks are open, so ReserveChat.lua answers
    text, sender, flags = SideQuest.Unsecret(text), SideQuest.Unsecret(sender), SideQuest.Unsecret(flags)
    if not text or not sender or flags == "GM" or flags == "DEV" then return end
    local word = text:lower():match("^%s*!(%a+)")
    if word and INBOX_WORDS[word] then text = text:gsub("^%s*!%a+", "!sr ") end
    local query = text:match("^%s*!?[sS][rR]%s+(%S.*)")
    local lookup = text:lower():match("^%s*!(%a+)%s*$")
    local check = (lookup == "sr" or lookup == "softres") and SideQuestDB.softres.lookup ~= false
    if not check and not query and not text:match("^%s*|c[^|]*|Hitem:") and not text:match("^%s*|Hitem:") then return end
    local members = SideQuest.PugRoster.Members()
    local member = SideQuest.PugRoster.Resolve(members, sender)
    if not member then return end
    if check then
        local last = lookupTimes[member.character]
        if last and now() - last < 5 then return end
        lookupTimes[member.character] = now()
        local sheet = SoftRes.ActiveSheet()
        local aliases = SideQuestDB.softres.aliases[sheet.code] or {}
        local names = {}
        for _, e in ipairs(sheet.entries) do
            if SideQuest.PugRoster.Resolve(members, aliases[e.character:lower()] or e.character) == member then
                for _, id in ipairs(e.items) do
                    local name = sheet.items[id] and sheet.items[id].name or SideQuest.ItemName(id)
                    names[#names + 1] = #name <= 55 and name:gsub("[|%c]", "") or ("item " .. id)
                end
            end
        end
        SideQuest.SendWhisper(member.character, #names > 0 and ("Your SRs: " .. table.concat(names, ", "))
            or "You have no confirmed reserves.")
        return
    end
    local requests, sheet, got = SoftRes.requests, SoftRes.ActiveSheet(), {}
    local function enqueue(term)
        if #requests >= 160 then return end
        local count = 0
        for _, req in ipairs(requests) do
            if req.player == member.character then count = count + 1 end
        end
        if count >= 4 then return end
        requests[#requests + 1] = { player = member.character, query = term }
        got[#got + 1] = tonumber(term) and requestName(sheet, tonumber(term)) or term
    end
    local before = #requests
    if text:find("|Hitem:", 1, true) then
        for id in text:gmatch("|Hitem:(%d+)") do enqueue(id) end
    elseif query and not query:find("[|%c]") and #query <= 100 then
        enqueue(query)
    end
    if #requests ~= before then
        SideQuest.Print("SR request from " .. member.character .. ". Approve or deny it in /sq sr > Players.")
        SideQuest.SendWhisper(member.character, ("Thanks, I got your request for " .. table.concat(got, ", ")):sub(1, 180)
            .. ". I'll review it and whisper you back.")
        changed()
    elseif now() - (lookupTimes[member.character] or 0) >= 5 then
        -- Four waiting is the most one player can queue. Say so, but don't answer every line of a flood.
        lookupTimes[member.character] = now()
        SideQuest.SendWhisper(member.character, query and not text:find("|Hitem:", 1, true) and (query:find("[|%c]") or #query > 100)
            and "I couldn't read that. Whisper !sr and shift-click the item."
            or "You already have requests waiting. I'll get to them.")
    end
end)
SideQuest.RegisterGameEvent("CHAT_MSG_WHISPER")

function SoftRes.FindItems(text)
    local sheet = SoftRes.ActiveSheet()
    local needle = text:match("^%s*(.-)%s*$"):lower()
    if needle == "" then return {} end
    local id = SideQuest.Market.ParseItemArg(text, true)
    if not id and (needle:match("^%d+$") or needle:find("|", 1, true)) then return {} end
    if id then
        if sheet and sheet.items[id] then return { sheet.items[id] } end
        if C_Item.DoesItemExistByID and not C_Item.DoesItemExistByID(id) then return {} end
        return { { id = id, name = SideQuest.Market.ItemLabel(id) } }
    end
    local results, seen = {}, {}
    if sheet then
        for _, itemID in ipairs(sheet.itemOrder) do
            local item = sheet.items[itemID]
            if item.name and item.name:lower():find(needle, 1, true) then
                results[#results + 1], seen[itemID] = item, true
            end
        end
    end
    for _, item in ipairs(SideQuest.Market.SearchItems(needle, 12)) do
        if not seen[item.id] then results[#results + 1] = item end
    end
    return results
end

local function canEditPick(sheet, item)
    if not sheet or sheet ~= SoftRes.ActiveSheet() then return false, "Select the current sheet first." end
    if not SideQuest.PugRoster.CanRunLoot() then return false, "Only the leader or master looter can edit picks." end
    if sheet.live then
        local ok, reason = SideQuest.LootReserve.TakeOver()
        if not ok then return false, reason end
    end
    local run = SideQuest.PugLoot.Run()
    if run and run.sheet and run.sheet ~= sheet.code then return false, "Select the run's sheet first." end
    if run and run.round then return false, "Finish the current roll first." end
    if item and not sheet.items[item.id] and C_Item.DoesItemExistByID and not C_Item.DoesItemExistByID(item.id) then
        return false, "Unknown item. Try a link."
    end
    return true
end

local function commitPick(sheet, item, label)
    if item and not sheet.items[item.id] then
        sheet.items[item.id] = { id = item.id, name = item.name }
        sheet.itemOrder[#sheet.itemOrder + 1] = item.id
    end
    sheet.edited = true
    claim(sheet)
    sheet.revision = (sheet.revision or 1) + 1
    record(sheet, label)
    changed()
end

local function canReserve(sheet, entry, id, slot)
    if sheet.hard_reserves[id] then return false, "Hard reserved. Remove the HR first." end
    local kind = SoftRes.HardKind(sheet, id)
    if kind then return false, "All " .. kind .. " are hard reserved. Change this under Rules." end
    if SoftRes.IsOpen(sheet, id) then return false, "No reserves on this item. Change this under Pick items." end
    if entry and not sheet.allow_double then
        for i, pick in ipairs(entry.items) do
            if i ~= slot and pick == id then return false, "Double reserves are off." end
        end
    end
    return true
end

-- Keep the exact entry and slot, even for doubled picks, aliases and absent raiders.
function SoftRes.EditSlot(sheet, entry, slot, previous, item)
    local ok, message = canEditPick(sheet, item)
    if not ok then return false, message end
    for i, current in ipairs(sheet.entries) do
        if current == entry and current.items[slot] == previous then
            if item then
                if item.id == previous then return false, "Choose a different item." end
                ok, message = canReserve(sheet, entry, item.id, slot)
                if not ok then return false, message end
                current.items[slot] = item.id
            else
                table.remove(current.items, slot)
                if #current.items == 0 then table.remove(sheet.entries, i) end
            end
            commitPick(sheet, item)
            return true, (item and "Replaced" or "Removed") .. " pick " .. slot .. " for " .. current.character
                .. (item and (": " .. (item.name or SideQuest.ItemName(item.id))) or "")
        end
    end
    return false, "This pick changed. Select it again."
end

--- `character`'s entry on the sheet, through confirmed names, and whether more than one matches.
function SoftRes.EntryFor(sheet, character)
    local members = SideQuest.PugRoster.Members()
    local member = SideQuest.PugRoster.Resolve(members, character)
    if not member then return end
    local aliases, found = SideQuestDB.softres.aliases[sheet.code] or {}, nil
    for _, entry in ipairs(sheet.entries) do
        if SideQuest.PugRoster.Resolve(members, aliases[entry.character:lower()] or entry.character) == member then
            if found then return found, true end
            found = entry
        end
    end
    return found
end

--- { [character] = entry } for the group members on the sheet.
function SoftRes.EntriesByMember(sheet)
    local members, aliases, out = SideQuest.PugRoster.Members(), SideQuestDB.softres.aliases[sheet.code] or {}, {}
    for _, entry in ipairs(sheet.entries) do
        local member = SideQuest.PugRoster.Resolve(members, aliases[entry.character:lower()] or entry.character)
        if member and not out[member.character] then out[member.character] = entry end
    end
    return out
end

-- A nil player denotes an HR. Removing one SR never removes another copy. `label` heads the history line.
function SoftRes.ChangePick(sheet, item, player, remove, label)
    local ok, message = canEditPick(sheet, not remove and item or nil)
    if not ok then return false, message end
    local id = item.id
    if not player then
        if remove and not sheet.hard_reserves[id] then return false, "No HR for this item." end
        if not remove and sheet.hard_reserves[id] then return false, "Already hard reserved." end
        if not remove and #SoftRes.Reservers(sheet, id) > 0 then return false, "Remove the soft reserves first." end
        sheet.hard_reserves[id] = not remove or nil
        if sheet.de then sheet.de[id] = nil end
        local rule = sheet.itemRules and sheet.itemRules[id]
        if rule then
            rule.open = nil
            if not next(rule) then sheet.itemRules[id] = nil end
        end
    elseif remove then
        for _, entry in ipairs(sheet.entries) do
            if entry.character == player then
                for j, pick in ipairs(entry.items) do
                    if pick == id then return SoftRes.EditSlot(sheet, entry, j, id) end
                end
            end
        end
        return false, "No matching reserve."
    else
        local members = SideQuest.PugRoster.Members()
        local member = SideQuest.PugRoster.Resolve(members, player)
        if not member then return false, "Enter a unique name from your group." end
        local existing, twice = SoftRes.EntryFor(sheet, player)
        if twice then return false, "Multiple entries match this player. Resolve the duplicate first." end
        ok, message = canReserve(sheet, existing, id)
        if not ok then return false, message end
        local limit = SoftRes.PickLimit(sheet, existing, member.character, member)
        if (existing and #existing.items or 0) >= limit then
            if limit >= sheet.reserves then return false, "At the SR limit. Click Swap beside the pick to replace." end
            return false, "The raid has started. Late players get " .. (limit == 0 and "no SR" or limit .. " SR")
                .. ". Change this under Rules."
        end
        if not existing then
            existing = { character = member.character, class = member.class, items = {} }
            sheet.entries[#sheet.entries + 1] = existing
        end
        existing.items[#existing.items + 1] = id
    end
    commitPick(sheet, item, label)
    return true, (remove and "Removed " or "Added ") .. (player and "SR for " .. player or "HR") .. ": " .. (item.name or SideQuest.ItemName(id))
end

--- Reservable -> hard reserved -> for disenchant -> no reserves -> reservable, for one item.
function SoftRes.CycleItem(sheet, item)
    local id = item.id
    local open = SoftRes.IsOpen(sheet, id)
    if not open and not sheet.hard_reserves[id] then return SoftRes.ChangePick(sheet, item) end
    local ok, message = canEditPick(sheet, item)
    if not ok then return false, message end
    if open or sheet.de and sheet.de[id] then
        sheet.hard_reserves[id] = nil
        if sheet.de then sheet.de[id] = nil end
        ok, message = SoftRes.SetItemRule(sheet, id, "open", not open)
        if not ok then return false, message end
        return true, (open and "Reservable: " or SoftRes.OPEN .. ": ") .. (item.name or SideQuest.ItemName(id))
    end
    sheet.de = sheet.de or {}
    sheet.de[id] = true
    edited(sheet)
    return true, "For disenchant: " .. (item.name or SideQuest.ItemName(id))
end

--- The Discord invite to post: the sheet's own, else the one saved under PUG Loot > Rules.
function SoftRes.Discord(sheet)
    return sheet and sheet.discord or SideQuestDB.softres.discord
end

--- Saves an invite for every run, in any form Discord hands out. Empty clears it.
function SoftRes.SetDiscord(text)
    local path = (text or ""):match("^%s*(.-)%s*$"):gsub("^[Hh][Tt][Tt][Pp][Ss]?://", ""):gsub("^www%.", "")
    if path == "" then
        SideQuestDB.softres.discord = nil
        return true
    end
    local host, rest = path:match("^([^/]+)/(.+)$")
    host = host and host:lower()
    local code = host == "discord.gg" and rest:match("^([%w_-]+)/?$") or host == "discord.gg" and rest:match("^([%w_-]+)/?%?")
        or (host == "discord.com" or host == "discordapp.com") and (rest:match("^invite/([%w_-]+)/?$") or rest:match("^invite/([%w_-]+)/?%?"))
    if not code or #code > 64 then return false, "Paste a Discord invite, like https://discord.gg/abc123." end
    SideQuestDB.softres.discord = "https://discord.gg/" .. code
    return true
end

--------------------------------------------------------------------------
-- Whisper text
--------------------------------------------------------------------------

--- The message a "Whisper" button sends: the sheet's URL plus the raid
-- and how many items can be reserved, so a missing/mistyped player can
-- fix their own entry without the leader typing anything. `asIfOn` writes it as if whispers were already on.
function SoftRes.WhisperText(sheet, asIfOn)
    local n = SoftRes.PickLimit(sheet)
    if n == 0 then return "The raid has started, so late joiners have no soft reserves. Roll MS > OS on unreserved items." end
    local whispers = asIfOn or SoftRes.Listening() and sheet == SoftRes.ActiveSheet()
    -- A sheet started in game has no page until the /reload that sends it.
    local url = not (sheet.create and not sheet.sent) and sheet.url or nil
    if SideQuest.LootReserve.IsOpen() and sheet == SoftRes.ActiveSheet() then
        return string.format("Soft reserves, up to %d each: pick in the SideQuest or LootReserve addon%s, or whisper me "
            .. "!reserve [item]. Also: !myreserves, !cancel [item], !reserves [item].", n, url and ", or at " .. url or "")
    end
    if url and whispers then
        return string.format("Soft reserves, up to %d each: pick yours at %s or whisper me !sr [item link], one link per pick.",
            n, url)
    end
    if not url then
        return string.format("Soft reserves: whisper me !sr [item link] for review, one link per pick. Up to %d per player.", n)
    end
    local text = string.format("Soft reserves for %s -- reserve up to %d item%s: %s",
        sheet.raid or sheet.title or "the raid", n, n == 1 and "" or "s", sheet.url or "")
    local discord = SoftRes.Discord(sheet)
    if discord then
        text = text .. " -- Discord: " .. discord
    end
    return text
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

function parseItemId(link)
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

local function warnChannel()
    local channel = raidChannel()
    return channel == "RAID" and (SideQuest.IsGroupLeader() or UnitIsGroupAssistant("player")) and "RAID_WARNING" or channel
end

--- Where a post goes, for its preview: a channel, or nil and why it can't be sent.
function SoftRes.PostChannel(warn)
    local channel = warn and warnChannel() or raidChannel()
    if not channel then return nil, "Join a party or raid first." end
    return channel
end

-- Only client-provided links may carry chat markup. Never split a link, name
-- or UTF-8 character across the game's 255-byte message boundary.
local function chatText(text)
    return (text:gsub("[|%c]", ""))
end

-- Joins parts into as few lines as fit, never splitting a part.
local function packLines(prefix, parts, separator)
    local lines, line = {}, nil
    for _, part in ipairs(parts) do
        if line and #line + #separator + #part <= 255 then line = line .. separator .. part
        else
            if line then lines[#lines + 1] = line end
            line = (#lines == 0 and prefix or "") .. part
        end
    end
    lines[#lines + 1] = line
    return lines
end

-- A burst of messages is dropped or disconnects the player, so later lines wait their turn. `warn` puts the first one
-- in a raid warning when we may send those.
local function postLines(lines, warn)
    local channel = raidChannel()
    if not channel then return false, "Join a party or raid first." end
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    for i, line in ipairs(lines) do
        if i == 1 then
            local ok, sent = pcall(send, line, warn and warnChannel() or channel)
            if not ok or sent == false then return false, "Could not post. Check group chat." end
        else
            C_Timer.After((i - 1) * 0.6, function() if raidChannel() == channel then pcall(send, line, channel) end end)
        end
    end
    return true
end

-- An item for group chat: its link, or its plain name while the client doesn't have one that fits.
local function chatItem(id, name)
    local known, link = SideQuest.GetItemInfo(id)
    if link and link:find("|Hitem:", 1, true) and #link <= 150 then return link end
    return "[" .. SideQuest.Utf8Cut(chatText(known or name or SideQuest.ItemName(id)), 100) .. "]"
end

local MAX_HARD_LINES = 4

-- A hard-reserved item's own reason: its note, or its type's when a type rule took it. Nil when only the general one applies.
local function ownWhy(sheet, id)
    local rule = sheet.itemRules and sheet.itemRules[id]
    if rule and rule.note then return rule.note end
    local _, kind = SoftRes.Fate(sheet, id)
    return kind and sheet.why and sheet.why.kinds and sheet.why.kinds[kind] or nil
end

local function hardItem(sheet, id, name)
    local why = ownWhy(sheet, id)
    return chatItem(id, name) .. (why and " (" .. why .. ")" or "")
end

local FATES = { "hr", "de", "open" } -- in the order they're posted
local FATE_NAMES = { hr = "HARD RESERVED", de = "FOR DISENCHANT", open = "NO RESERVES, EVERYONE ROLLS" }

-- The general reason goes in front only when something behind it has none of its own.
local function hardPrefix(sheet, fate, general)
    return FATE_NAMES[fate] .. (general and SoftRes.Why(sheet, fate) or "") .. ": "
end

-- The raid's drops from one boss.
local function dropsOf(sheet, name)
    for _, boss in ipairs(SideQuest.Data.RAID_DROPS[raidFor(sheet)] or {}) do
        if boss.name == name then return boss.items end
    end
    return {}
end

-- What everyone rolls for on the bosses still to come, in their order, then what no boss is known to drop.
local function openItems(sheet, groups)
    local out, known, added, rest = {}, {}, {}, {}
    for _, group in ipairs(groups) do
        for _, id in ipairs(dropsOf(sheet, group.name)) do
            known[id] = true
            if not group.hidden and not group.down and not added[id] and SoftRes.IsOpen(sheet, id) then
                added[id], out[#out + 1] = true, id
            end
        end
    end
    for id in pairs(sheet.itemRules or {}) do
        if not known[id] and SoftRes.IsOpen(sheet, id) then rest[#rest + 1] = id end
    end
    table.sort(rest)
    for _, id in ipairs(rest) do out[#out + 1] = id end
    return out
end

--- What nobody can reserve for the rest of the run, as group chat lines. None when everything can be.
function SoftRes.HardLines(sheet)
    local parts, lines, general = { hr = {}, de = {}, open = {} }, {}, {}
    local reasons = sheet.why and sheet.why.kinds or {}
    for _, kind in ipairs(SoftRes.KINDS) do
        local on, de = SoftRes.KindOn(sheet, kind.key)
        local fate, why = de and "de" or "hr", reasons[kind.key]
        if on then
            table.insert(parts[fate], "all " .. kind.label .. (why and " (" .. why .. ")" or ""))
            general[fate] = general[fate] or not why
        end
    end
    local groups = SoftRes.BossGroups(sheet, true)
    for _, group in ipairs(groups) do
        for _, hit in ipairs(group.hits) do
            if hit.hard and not group.hidden and not group.down then
                local fate = SoftRes.Fate(sheet, hit.item.id) or "hr"
                table.insert(parts[fate], hardItem(sheet, hit.item.id, hit.item.name))
                general[fate] = general[fate] or not ownWhy(sheet, hit.item.id)
            end
        end
    end
    for _, id in ipairs(openItems(sheet, groups)) do table.insert(parts.open, hardItem(sheet, id)) end
    for _, fate in ipairs(FATES) do
        for _, line in ipairs(#parts[fate] > 0 and packLines(hardPrefix(sheet, fate, general[fate]), parts[fate], ", ") or {}) do
            lines[#lines + 1] = line
        end
    end
    if #lines > MAX_HARD_LINES then
        for i = #lines, MAX_HARD_LINES, -1 do lines[i] = nil end
        lines[#lines + 1] = "There's more than fits here. Ask, or check the sheet" .. (sheet.url and ": " .. sheet.url or ".")
    end
    return lines
end

SoftRes.Post = postLines

--- What the group hears when picks open: the limits, how to reserve and how to look. `left` is the seconds until they close.
function SoftRes.OpenLines(sheet, again, left)
    local n = SoftRes.PickLimit(sheet)
    left = left or SideQuest.LootReserve.Remaining() -- 0: no timer
    local url = not (sheet.create and not sheet.sent) and sheet.url or nil
    return {
        "Soft reserves are open" .. (again and " again" or "") .. (sheet.raid and " for " .. chatText(sheet.raid) or "") .. ": " .. n .. " each"
            .. (sheet.allow_double and n > 1 and ", up to " .. math.min(n, SoftRes.CopyLimit(sheet)) .. " on the same item" or n > 1 and ", one per item" or "") .. "."
            .. (left and left > 0 and " Closes in " .. SoftRes.Clock(left) .. "." or ""),
        "To reserve: use the SideQuest or LootReserve addon, or whisper me !reserve [item]." .. (url and " Or " .. url or ""),
        sheet.blind and "Picks are hidden from each other. To see yours: !myreserves"
            or "To see reserves: !myreserves or !reserves [item]." .. (sheet.keep and "" or " To undo one: !cancel [item]."),
    }
end

--- 272 -> "4:32"
function SoftRes.Clock(seconds)
    return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
end

--- The lines PostLinks sends. A preview says how things will be by then: `opening` for picks about to open, closing after
--- `seconds`, or `asIfOn` for whispers about to be turned on.
function SoftRes.LinkLines(sheet, again, opening, seconds, asIfOn)
    local open = opening or SideQuest.LootReserve.IsOpen() and sheet == SoftRes.ActiveSheet()
    local lines = open and SoftRes.OpenLines(sheet, again, opening and (seconds or 0)) or { SoftRes.WhisperText(sheet, asIfOn) }
    for _, line in ipairs(SoftRes.HardLines(sheet)) do lines[#lines + 1] = line end
    local rules = SoftRes.RulesText(sheet)
    if rules ~= "" then lines[#lines + 1] = rules end
    -- The sheet link's own line already carries it when it fits.
    local discord = SoftRes.Discord(sheet)
    if discord and not lines[1]:find(discord, 1, true) then lines[#lines + 1] = "Discord: " .. discord end
    return lines, open
end

--- Post the sheet link (and the Discord invite) to raid or party chat, for
-- the Reserves tab's "Post to raid" button. Returns false outside a group.
-- The hard reserves and the leader's other rules follow on their own lines.
function SoftRes.PostLinks(sheet, again)
    if not sheet then return false end
    return (postLines(SoftRes.LinkLines(sheet, again)))
end

--- Loot rows as group chat lines, oldest first.
function SoftRes.LootLines(rows)
    local parts = {}
    for i = #rows, 1, -1 do
        local row = rows[i]
        local link = chatItem(row.id, row.name)
        local who = row.character and chatText(row.character):gsub("-", " ", 1) or "unknown"
        parts[#parts + 1] = link .. (row.kind == "de" and (row.destroyed and " disenchanted" or " for disenchant")
            or row.kind == "dropped" and " not handed out" or " " .. who)
            .. (row.kind == "award" and row.detail and " (" .. chatText(row.detail) .. ")" or "")
    end
    return packLines("Loot: ", parts, ", ")
end

--- What's in the open loot window as group chat lines, best quality first. `loot` is { link, quality }.
function SoftRes.DropLines(loot)
    local order, seen = {}, {}
    for i, drop in ipairs(loot) do
        local row = seen[drop.link]
        if row then row.count = row.count + 1
        else
            row = { link = drop.link, quality = drop.quality or 0, count = 1, at = i }
            seen[drop.link], order[#order + 1] = row, row
        end
    end
    table.sort(order, function(a, b)
        if a.quality ~= b.quality then return a.quality > b.quality end
        return a.at < b.at
    end)
    for i, row in ipairs(order) do order[i] = row.link .. (row.count > 1 and " x" .. row.count or "") end
    return packLines("Loot: ", order, ", ")
end

function SoftRes.PostLoot(rows)
    if #rows == 0 then return false, "Nothing to post." end
    local ok, message = postLines(SoftRes.LootLines(rows))
    return ok, ok and ("Posted " .. #rows .. (#rows == 1 and " drop" or " drops") .. " to group chat.") or message
end

--- The bosses still planned, in order, and the ones being skipped, as group chat lines. Or nil and why not.
function SoftRes.PlanLines(sheet)
    local parts, skipped = {}, {}
    for _, group in ipairs(SoftRes.BossGroups(sheet, true)) do
        if group.boss then
            local name = chatText(group.name)
            if group.hidden then skipped[#skipped + 1] = name
            elseif not group.down then parts[#parts + 1] = (#parts + 1) .. ". " .. name end
        end
    end
    if #parts == 0 then return nil, "No planned bosses left to post." end
    local lines = packLines("Boss order: ", parts, "  ")
    if #skipped > 0 then
        for _, line in ipairs(packLines("Not planned: ", skipped, ", ")) do lines[#lines + 1] = line end
    end
    return lines
end

function SoftRes.PostPlan(sheet)
    local lines, reason = SoftRes.PlanLines(sheet)
    if not lines then return false, reason end
    local ok, message = postLines(lines)
    return ok, ok and "Posted the boss order." or message
end

local function pullLines(sheet, group)
    local prefix = chatText(group.name) .. " - "
    local lines, line, hard, soft, had = {}, prefix, { hr = {}, de = {}, open = {} }, {}, {}
    local general = {}
    local function add(fate, id, name)
        table.insert(hard[fate], hardItem(sheet, id, name))
        general[fate] = general[fate] or not ownWhy(sheet, id)
    end
    for _, hit in ipairs(group.hits) do
        had[hit.item.id] = true
        if hit.hard then add(SoftRes.Fate(sheet, hit.item.id) or "hr", hit.item.id, hit.item.name)
        else soft[#soft + 1] = hit end
    end
    -- What a type rule ("all BoE epics") takes from this boss, and what everyone rolls for.
    for _, id in ipairs(dropsOf(sheet, group.name)) do
        local fate = not had[id] and (SoftRes.IsHard(sheet, id) and SoftRes.Fate(sheet, id) or SoftRes.IsOpen(sheet, id) and "open")
        if fate then add(fate, id) end
    end
    for _, fate in ipairs(FATES) do
        for _, text in ipairs(#hard[fate] > 0 and packLines(prefix .. hardPrefix(sheet, fate, general[fate]), hard[fate], ", ") or {}) do
            lines[#lines + 1] = text
        end
    end
    for _, hit in ipairs(soft) do
        local id = hit.item.id
        local name, link = SideQuest.GetItemInfo(id)
        if not link or not link:find("|Hitem:", 1, true) or #prefix + #link > 165 then
            link = "[" .. chatText(name or hit.item.name or SideQuest.ItemName(id)) .. "]"
            if #prefix + #link > 165 then link = "[item " .. id .. "]" end
        end
        local item = "SR " .. link
        local picks = SoftRes.VisibleReservers(sheet, id)
        local first = true
        local function append(label)
            local part = first and (item .. label) or (", " .. label)
            if first and line ~= prefix then part = "; " .. part end
            if #line + #part > 255 then
                if line ~= prefix then lines[#lines + 1] = line end
                line = prefix
                part = item .. (first and "" or ": ") .. label
            end
            line = line .. part
            first = false
        end
        if #picks == 0 then
            append(": reserved outside group")
        else
            for _, pick in ipairs(picks) do
                append((first and ": " or "") .. chatText(pick.character) .. (pick.count > 1 and (" x" .. pick.count) or ""))
            end
        end
    end
    if line ~= prefix then lines[#lines + 1] = line
    elseif #lines == 0 then lines[1] = prefix .. "No reserves." end
    return lines
end

--- One boss's reserves as group chat lines, the next boss without a name. Or nil and why they can't be posted.
function SoftRes.BossLines(name)
    local sheet, channel = SoftRes.ActiveSheet(), raidChannel()
    if not sheet then return nil, "Choose a reserve sheet first." end
    if not channel then return nil, "Join a party or raid first." end
    if not SideQuest.PugRoster.CanRunLoot() then return nil, "Only the leader or master looter can post reserves." end
    local run = SideQuest.PugLoot.Run()
    if run and run.sheet and run.sheet ~= sheet.code then return nil, "Select the run's sheet on Reserves." end
    local group
    for _, g in ipairs(SoftRes.BossGroups(sheet, true)) do
        if g.boss and not g.hidden and not g.down and (not name or g.name:lower() == name:lower()) then
            group = g
            break
        end
    end
    if not group then return nil, "No matching boss left. Check Change order under Reserves." end
    local lines = pullLines(sheet, group)
    for _, line in ipairs(lines) do
        if #line > 255 then return nil, "A reserve is too long to post. Check the sheet." end
    end
    return lines
end

function SoftRes.PostBoss(name)
    local lines, reason = SoftRes.BossLines(name)
    if not lines then return false, reason end
    local send, channel = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage, raidChannel()
    for _, line in ipairs(lines) do
        local ok, sent = pcall(send, line, channel)
        if not ok or sent == false then return false, "Could not post reserves. Check group chat." end
    end
    return true
end

local function announceItem(sheet, itemId, itemLink, quality)
    local reservers = SoftRes.VisibleReservers(sheet, itemId)
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    local channel = raidChannel()
    if SoftRes.IsHard(sheet, itemId) then
        if send and channel then
            local fate = SoftRes.Fate(sheet, itemId)
            send((fate == "de" and "DE " or "HR ") .. itemLink .. (fate == "de" and ": for disenchant" or ": hard reserved by the raid leader")
                .. SoftRes.WhyItem(sheet, itemId), channel)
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
        if SideQuestDB.softres.groupOnly and #SoftRes.Claims(sheet, itemId) > 0 then
            SideQuest.Print(itemLink .. ": reserved outside the group. Check the sheet.")
        else
            SideQuest.Print(itemLink .. ": no SR -- MS > OS")
        end
    end
end

-- Drops are only called out in the sheet's raid while it's running. Hard reserves by type match any ore or green,
-- so a finished sheet would otherwise call out the loot of the leader's next dungeon.
local function callsDrops(sheet)
    local saved = SideQuest.PugLoot.Saved()
    if sheet.ended_at or saved and saved.ended and saved.sheet == sheet.code then return false end
    local zone, kind = GetInstanceInfo()
    zone = SideQuest.Unsecret(zone)
    local raid, known = raidFor(sheet), SideQuest.Data.RAID_DROPS
    return SideQuest.Unsecret(kind) == "raid" and (zone == raid or not (known[zone] and known[raid]))
end

SideQuest.On("LOOT_OPENED", function()
    logDrops()
    local sheet = SoftRes.ActiveSheet()
    local run = SideQuest.PugLoot and SideQuest.PugLoot.Run()
    if not sheet or (run and run.sheet ~= sheet.code) then
        return
    end
    -- Track progress independently of who sends announcements.
    local isMaster, usingMaster = SideQuest.PugRoster.MasterLoot()
    local announce = SideQuestDB.softres.announceLoot and raidChannel() and callsDrops(sheet)
        and (isMaster or (not usingMaster and SideQuest.IsGroupLeader()))
    local tracking = activeRaid(sheet)
    if not tracking and not announce then return end
    local count = GetNumLootItems and GetNumLootItems() or 0
    for slot = 1, count do
        local link = GetLootSlotLink and SideQuest.Unsecret(GetLootSlotLink(slot))
        local itemId = parseItemId(link)
        local boss = tracking and drops[itemId]
        -- false is an explicit undo: reopening a corpse must not mark it again.
        if boss and raidByBoss[boss] == raidFor(sheet) and routeFor(sheet).down[boss] == nil then
            SoftRes.SetBossDown(sheet, boss, true, true)
        end
        if announce and itemId then
            local source = GetLootSourceInfo and SideQuest.Unsecret(GetLootSourceInfo(slot))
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

-- WoW cannot fetch a raid. Only pass its public ID to the website, never
-- query parameters, fragments or a manager link.
function SoftRes.RaidLinkID(text)
    if text:sub(1, 5) == "SQS1:" then return nil end
    local path = text:match("^[^?#]*")
    local host, id = path:gsub("^https://", ""):match("^([^/]+)/raid/(%w+)/?$")
    if not id or #id ~= 8 then return nil end
    host = host:lower()
    if host == "softres.it" or host == "www.softres.it" then return id end
end

SideQuest.RegisterSlash("sr", function(rest)
    rest = (rest or ""):match("^%s*(.-)%s*$")
    local boss = rest:match("^boss%s+(.+)$")
    if rest == "pick" then
        SideQuest.Fire("SQ_RESERVES_OPENED")
        return
    end
    if rest == "next" or boss then
        local ok, reason = SoftRes.PostBoss(boss)
        if not ok then SideQuest.Print(reason) end
        return
    end
    local raidID = SoftRes.RaidLinkID(rest)
    if rest == "" or raidID then
        SideQuest.Fire("SQ_OPEN_SOFTRES", raidID)
        return
    end
    if SoftRes.ImportString(rest) then
        SideQuest.Print("Soft reserves imported.")
        SideQuest.Fire("SQ_OPEN_SOFTRES")
    end
end, "sr - open Reserves, or paste a Softres.it raid link or SQS1: sheet; sr pick - pick your items or look through a raid's loot")

return SoftRes
