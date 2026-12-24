-- SideQuest/UI/LootHistory.lua
-- Officer-only view of pending awards and the last imported member sheets.
-- Read-only: awards and reversals belong to Loot.lua.

SideQuest = SideQuest or {}
SideQuest.LootHistory = SideQuest.LootHistory or {}
local History = SideQuest.LootHistory

--------------------------------------------------------------------------
-- Display words
--------------------------------------------------------------------------

local RESPONSE_WORD = {
    ms = "Main Spec", os = "Off Spec", alt = "Alt", de = "Disenchant",
    council = "Council", bank = "Bank",
}
local COUNCIL_KIND_WORD = { chase = "Chase", legendary = "Legendary", tier = "Tier" }

--- "Main Spec", "Council", or the raw response capitalized when a future
-- response code isn't in the table yet (never blank -- PRODUCT.md
-- principle 3: say what you know rather than nothing).
function History.ResponseWord(response)
    if not response then
        return ""
    end
    return RESPONSE_WORD[response] or (response:gsub("^%l", string.upper))
end

function History.CouncilKindWord(kind)
    if not kind then
        return nil
    end
    return COUNCIL_KIND_WORD[kind] or kind
end

--------------------------------------------------------------------------
-- Row normalization
--------------------------------------------------------------------------

--- Boss/session name for a locally-recorded row, from this client's own
-- pending Recorder session/encounter rows (Recorder.lua). Only meaningful
-- for rows still held locally; a synced sheet row never carries these ids
-- (they're this client's own in-memory record ids), so synced rows rely
-- entirely on whatever denormalized boss/session/raid field the row
-- itself already carries.
local function pendingSessionName(sessionId)
    if not sessionId then
        return nil
    end
    for _, row in ipairs((SideQuestDB.pending and SideQuestDB.pending.sessions) or {}) do
        if row.id == sessionId then
            return row.instance_name
        end
    end
    return nil
end

local function pendingEncounterName(encounterRowId)
    if not encounterRowId then
        return nil
    end
    for _, row in ipairs((SideQuestDB.pending and SideQuestDB.pending.encounters) or {}) do
        if row.id == encounterRowId then
            return row.name
        end
    end
    return nil
end

--- Normalizes one loot/award row (pending or officer-synced) into the
-- shape every caller here uses. `synced` marks a row that came from an
-- officer-held sheet rather than this client's own still-pending award.
-- Returns nil for a voided or empty row -- never surfaced as history.
-- `id` may be nil: a sheet cached from before the site sent it (backward
-- compat) -- such a row is still shown, just excluded from id-based
-- dedupe/void-suppression (see CollectRows), since it can't be matched.
local function normalizeRow(row, synced)
    if not row or row.voided then
        return nil
    end
    return {
        id = row.id,
        character = row.character,
        member_id = row.member_id,
        item_id = row.item_id,
        item_name = row.item_name or "Item",
        quality = row.quality or 1,
        gp = row.gp or 0,
        response = row.response,
        council_kind = row.council_kind,
        council_reason = row.council_reason,
        at = row.at or 0,
        -- "where available": a synced row's own boss/session/raid field
        -- wins when present (the site may denormalize it); a still-pending
        -- row falls back to this client's own session/encounter records.
        -- Neither present means neither is shown -- never guessed.
        boss = row.boss or row.encounter_name or (not synced and pendingEncounterName(row.encounter_row_id)) or nil,
        session = row.session or row.raid or row.instance_name or (not synced and pendingSessionName(row.session_id))
            or nil,
        synced = synced,
    }
end

--------------------------------------------------------------------------
-- Member resolution (for grouping + filling in a synced row's character)
--------------------------------------------------------------------------

--- The case-insensitive match key for a character string: the site's own
-- game-import character field is always its lowercase ``WowCharacter.key``
-- (every section -- standings, crafters, now loot -- already sends that
-- same lowercase form), while this client's own locally-recorded awards
-- keep the addon's mixed-case canonical "Name-Realm"/"First-Surname" key.
-- Every character comparison in this file goes through this so a synced
-- row and a local one for the same raider always match regardless of
-- which casing produced them.
local function charKey(character)
    if not character then
        return nil
    end
    return character:lower()
end
History.CharKey = charKey

--- member key ("member_id" when linked, else "char:<charKey>") -> { main
-- (character, in its roster-reported casing), member_name, class,
-- characters = {list} }, keyed by charKey so a case-mismatched lookup
-- still finds it; plus `charCasing`, charKey -> that same roster-reported
-- casing, for correcting a synced row's lowercase character back to the
-- mixed-case form this client displays everywhere else. Built fresh each
-- call from this client's merged roster (SideQuest.Roster.MergedRows --
-- import + local sweep, no live roster API required); cheap enough to
-- rebuild per refresh, never cached across a login.
local function memberIndex()
    local byKey, byChar, charCasing = {}, {}, {}
    local rows = (SideQuest.Roster and SideQuest.Roster.MergedRows and SideQuest.Roster.MergedRows()) or {}
    for _, r in ipairs(rows) do
        local ck = charKey(r.character)
        local key = (r.member_id and tostring(r.member_id)) or ("char:" .. tostring(ck))
        local g = byKey[key]
        if not g then
            g = { characters = {} }
            byKey[key] = g
        end
        if r.is_main or not g.main then
            g.main = r.character
            g.member_name = r.member_name
            g.class = r.class or g.class
        end
        table.insert(g.characters, r.character)
        byChar[ck] = g
        charCasing[ck] = r.character
    end
    return byKey, byChar, charCasing
end

--------------------------------------------------------------------------
-- Collecting + querying history
--------------------------------------------------------------------------

--- Every known award row, pending-local + officer-synced, newest first.
-- Processes this client's own pending.loot FIRST, since it's the freshest
-- source of truth: a non-voided pending row wins over a synced row with
-- the same id (not yet exported/imported back), and a *voided* pending id
-- (an award undone locally, maybe before the site has caught up) actively
-- suppresses a stale synced duplicate rather than leaving it showing. A
-- row with no id at all (a sheet cached from before the site sent one)
-- can't be matched either way, so it's always kept, never deduped or
-- suppressed. A synced row with no character of its own is labelled with
-- its member's main character; otherwise left nil -- never invented.
function History.CollectRows()
    local byKey, byChar, charCasing = memberIndex()

    local function classFor(character)
        local g = byChar[charKey(character)]
        return g and g.class or nil
    end

    local order = {}
    local localIndexById, voidedIds = {}, {}

    for _, raw in ipairs((SideQuestDB.pending and SideQuestDB.pending.loot) or {}) do
        if raw.id and raw.voided then
            voidedIds[raw.id] = true
        else
            local norm = normalizeRow(raw, false)
            if norm then
                if norm.character then
                    -- this client's own locally-recorded casing is the authority;
                    -- remember it so a same-raider synced row (lowercase) corrects to it below
                    local ck = charKey(norm.character)
                    if ck and not charCasing[ck] then
                        charCasing[ck] = norm.character
                    end
                end
                norm.class = classFor(norm.character)
                if norm.id then
                    localIndexById[norm.id] = true
                end
                order[#order + 1] = norm
            end
        end
    end

    for memberId, sheet in pairs((SideQuestDB.onDemand and SideQuestDB.onDemand.sheets) or {}) do
        for _, raw in ipairs((sheet and sheet.loot) or {}) do
            local accountedForLocally = raw.id and (voidedIds[raw.id] or localIndexById[raw.id])
            if not accountedForLocally then
                local norm = normalizeRow(raw, true)
                if norm then
                    if not norm.character then
                        local g = byKey[tostring(memberId)]
                        norm.character = g and g.main
                    else
                        -- the site's "character" is always lowercase (WowCharacter.key); show it
                        -- in the mixed-case form every other row for this raider already uses
                        local corrected = charCasing[charKey(norm.character)]
                        if corrected then
                            norm.character = corrected
                        end
                    end
                    norm.class = classFor(norm.character)
                    order[#order + 1] = norm
                end
            end
        end
    end

    table.sort(order, function(a, b)
        if a.at ~= b.at then
            return a.at > b.at
        end
        return tostring(a.id) > tostring(b.id)
    end)
    return order
end

--- Recent-first award rows for exactly one character (an exact match on
-- the normalized "Name-Realm" key, the same one every award is recorded
-- under), within whatever history this client currently holds. For
-- candidate comparison during council awards.
function History.LootHistoryFor(character)
    if not character then
        return {}
    end
    local key = charKey(character)
    local rows = {}
    for _, row in ipairs(History.CollectRows()) do
        if row.character and charKey(row.character) == key then
            rows[#rows + 1] = row
        end
    end
    return rows
end

--- Groups rows by raid-team member (main + alts together), each group's
-- rows kept in the overall recent-first order. Ungrouped/unknown
-- characters (not in this client's merged roster) get their own
-- single-character group rather than being dropped.
function History.GroupRows(rows)
    local _, byChar = memberIndex()
    local groups, order = {}, {}
    for _, row in ipairs(rows) do
        local g = byChar[charKey(row.character)]
        local key = g and ((g.main and ("m:" .. charKey(g.main))) or nil)
        if not key then
            key = "char:" .. tostring(charKey(row.character))
        end
        local group = groups[key]
        if not group then
            local label
            if g then
                label = g.member_name or SideQuest.UI.DisplayName(g.main)
            elseif row.character then
                label = SideQuest.UI.DisplayName(row.character)
            else
                label = "Unknown winner" -- the award's character link never resolved -- say so, don't blank it
            end
            group = {
                label = label,
                class = g and g.class or nil,
                rows = {},
                count = 0,
                totalGp = 0,
            }
            groups[key] = group
            table.insert(order, group)
        end
        table.insert(group.rows, row)
        group.count = group.count + 1
        group.totalGp = group.totalGp + (row.gp or 0)
    end
    return order
end

--------------------------------------------------------------------------
-- Window (DESIGN.md chamber vocabulary, a top-level frame like
-- PullRecap/BidPopup -- not a Main-window tab; officer-only, opened via
-- UI.ShowLootHistory from a button Console/Loot adds).
--------------------------------------------------------------------------

if not CreateFrame then
    return History -- headless (no Blizzard UI environment); nothing to build
end

local UI = SideQuest.UI
local C = UI.Colors
local setColor = UI.SetColor
local makeFontString = UI.MakeFontString
local trackedCaps = UI.TrackedCaps
local FONT_DISPLAY, FONT_BODY, FONT_BODY_ITALIC = UI.FontDisplay, UI.FontBody, UI.FontBodyItalic
local createButton = UI.CreateButton
local skinEditBox = UI.SkinEditBox
local createLinkBox = UI.CreateLinkBox
local createSubHeading = UI.CreateSubHeading
local buildScroll = UI.BuildScroll
local setScrollContentHeight = UI.SetScrollContentHeight
local QUALITY_COLOR = UI.QualityColor
local displayName = UI.DisplayName

local WIDTH, HEIGHT = 600, 520
local ROW_H = 40

local RESPONSE_FILTERS = {
    { key = nil, label = "All" },
    { key = "ms", label = "MS" },
    { key = "os", label = "OS" },
    { key = "alt", label = "Alt" },
    { key = "de", label = "DE" },
    { key = "council", label = "Council" },
    { key = "bank", label = "Bank" },
}

local function formatWhen(at)
    if date and at and at > 0 then
        return date("%Y-%m-%d %H:%M", at)
    end
    return "unknown time"
end

-- Keep the quality swatch separate so text remains legible on light Plane cards.
local function buildAwardLine(row)
    local winner = row.character and displayName(row.character) or "Unknown winner"
    local main = row.item_name .. "  /  " .. winner
        .. "   GP " .. tostring(row.gp)
    local responseText = History.ResponseWord(row.response)
    if row.council_kind then
        responseText = responseText .. " (" .. (History.CouncilKindWord(row.council_kind) or row.council_kind) .. ")"
    end
    main = main .. "   " .. responseText
    if not row.synced then
        main = main .. "  [pending]"
    end

    local subParts = { formatWhen(row.at) }
    if row.boss then
        table.insert(subParts, row.boss)
    end
    if row.session then
        table.insert(subParts, row.session)
    end
    local sub = table.concat(subParts, "  --  ")
    if row.council_reason and row.council_reason ~= "" then
        sub = sub .. "   " .. row.council_reason
    end
    return main, sub
end

local function buildAwardRow(parent)
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(WIDTH - 40, ROW_H)
    local swatch = row:CreateTexture(nil, "BACKGROUND")
    swatch:SetSize(16, 16)
    swatch:SetPoint("TOPLEFT", 0, -2)
    local icon = row:CreateTexture(nil, "ARTWORK")
    icon:SetSize(14, 14)
    icon:SetPoint("CENTER", swatch, "CENTER")
    local mainText = makeFontString(row, FONT_BODY, 12, C.ink, "LEFT")
    mainText:SetPoint("TOPLEFT", swatch, "TOPRIGHT", 8, 1)
    mainText:SetWidth(WIDTH - 80)
    mainText:SetWordWrap(true)
    local subText = makeFontString(row, FONT_BODY_ITALIC, 11, C.mist2, "LEFT")
    subText:SetPoint("TOPLEFT", mainText, "BOTTOMLEFT", 0, -4)
    subText:SetWidth(WIDTH - 80)
    subText:SetWordWrap(true)
    row.swatch, row.icon, row.mainText, row.subText = swatch, icon, mainText, subText
    return row
end

local function fillAwardRow(ui, row)
    local qColor = QUALITY_COLOR[row.quality or 1] or QUALITY_COLOR[1]
    setColor(ui.swatch, qColor)
    local texture
    if row.item_id and C_Item and C_Item.GetItemInfoInstant then
        texture = select(5, C_Item.GetItemInfoInstant(row.item_id))
    end
    ui.icon:SetTexture(texture)
    local main, sub = buildAwardLine(row)
    ui.mainText:SetText(main)
    ui.subText:SetText(sub)
end

--------------------------------------------------------------------------
-- CSV export (copy-only; never writes the ledger)
--------------------------------------------------------------------------

--- CSV/formula-injection safe cell: strips control characters (a raw tab
-- or CR can itself start a formula, or smuggle a bogus extra cell/row past
-- a naive reader), strips leading whitespace that would otherwise hide a
-- formula-leading character from the next check, then prefixes a bare
-- apostrophe when the (now-stripped) cell starts with `=`, `+`, `-` or
-- `@` -- the OWASP CSV-injection mitigation -- so pasting this export into
-- a spreadsheet never executes a formula from a council reason or an item
-- name. Only after that does it quote for an embedded comma/quote.
local function csvField(v)
    v = tostring(v or "")
    v = v:gsub("%c", "")
    v = v:gsub("^%s+", "")
    if v:find("^[=+%-@]") then
        v = "'" .. v
    end
    if v:find('[,"]') then
        v = '"' .. v:gsub('"', '""') .. '"'
    end
    return v
end

--- CSV text for exactly the rows currently shown (after search/filter),
-- in the order displayed. Copy-only -- SideQuest can't write files, so
-- this is meant to be selected (Ctrl+A/Ctrl+C) out of the read-only link
-- box, same as every other export box in this addon.
function History.BuildCSV(rows)
    local lines = { "Date,Character,Item,Response,Kind,GP,Reason,Boss,Session,Source" }
    for _, row in ipairs(rows) do
        lines[#lines + 1] = table.concat({
            csvField(formatWhen(row.at)),
            csvField(row.character and displayName(row.character) or "Unknown winner"),
            csvField(row.item_name),
            csvField(History.ResponseWord(row.response)),
            csvField(History.CouncilKindWord(row.council_kind)),
            csvField(row.gp),
            csvField(row.council_reason),
            csvField(row.boss),
            csvField(row.session),
            csvField(row.synced and "synced" or "pending"),
        }, ",")
    end
    return table.concat(lines, "\n")
end

--------------------------------------------------------------------------
-- Build/refresh
--------------------------------------------------------------------------

function UI.BuildLootHistory()
    if UI.lootHistory then
        return UI.lootHistory
    end
    local popup = UI.CreateChamber(UIParent, "SideQuestLootHistoryFrame")
    popup:SetSize(WIDTH, HEIGHT)
    popup:SetFrameStrata("DIALOG")
    popup:SetToplevel(true)
    popup:SetClampedToScreen(true)
    popup:SetPoint("CENTER")
    popup:EnableMouse(true)
    popup:SetMovable(true)
    popup:RegisterForDrag("LeftButton")
    popup:SetScript("OnDragStart", popup.StartMoving)
    popup:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        if popup.planeMover then popup.planeMover:Capture() end
    end)
    popup:Hide()
    if UISpecialFrames then
        table.insert(UISpecialFrames, "SideQuestLootHistoryFrame")
    end
    UI.CreateRibbon(popup, "Loot History")

    local inner = popup.inner

    local searchBox = CreateFrame("EditBox", nil, inner, "InputBoxTemplate")
    searchBox:SetSize(220, 20)
    searchBox:SetPoint("TOPLEFT", 8, -26)
    searchBox:SetAutoFocus(false)
    skinEditBox(searchBox, "Search item, raider or reason")
    searchBox:HookScript("OnTextChanged", function()
        UI.RefreshLootHistory()
    end)

    local closeBtn = createButton(inner, "quiet", "Close", 60, 20)
    closeBtn:SetPoint("TOPRIGHT", -8, -26)
    closeBtn:SetScript("OnClick", function()
        popup:Hide()
    end)
    local copyBtn = createButton(inner, "quiet", "Copy CSV", 90, 20)
    copyBtn:SetPoint("RIGHT", closeBtn, "LEFT", -8, 0)
    copyBtn:SetScript("OnClick", function()
        popup.copyBox:SetLinkText(History.BuildCSV(popup.lastShownRows or {}))
        popup.copyLabel:Show()
        popup.copyBox:Show()
        popup.copyBox:SetFocus()
        popup.copyBox:HighlightText()
    end)

    local recentBtn = createButton(inner, "quiet", "Recent", 70, 20)
    recentBtn:SetPoint("LEFT", searchBox, "RIGHT", 10, 0)
    local byRaiderBtn = createButton(inner, "quiet", "By Raider", 90, 20)
    byRaiderBtn:SetPoint("LEFT", recentBtn, "RIGHT", 4, 0)
    recentBtn:SetScript("OnClick", function()
        popup.viewMode = "recent"
        UI.RefreshLootHistory()
    end)
    byRaiderBtn:SetScript("OnClick", function()
        popup.viewMode = "byRaider"
        UI.RefreshLootHistory()
    end)

    local filterButtons = {}
    local prevFilterBtn
    for _, f in ipairs(RESPONSE_FILTERS) do
        local btn = createButton(inner, "quiet", f.label, 64, 18)
        if prevFilterBtn then
            btn:SetPoint("LEFT", prevFilterBtn, "RIGHT", 4, 0)
        else
            btn:SetPoint("TOPLEFT", 8, -52)
        end
        btn:SetScript("OnClick", function()
            popup.responseFilter = f.key
            for _, b in ipairs(filterButtons) do
                b:SetSelected(b == btn)
            end
            UI.RefreshLootHistory()
        end)
        filterButtons[#filterButtons + 1] = btn
        prevFilterBtn = btn
    end
    filterButtons[1]:SetSelected(true)

    local noteText = makeFontString(inner, FONT_BODY_ITALIC, 11, C.mist2, "LEFT")
    noteText:SetPoint("TOPLEFT", 8, -76)
    noteText:SetWidth(WIDTH - 32)
    if noteText.SetWordWrap then
        noteText:SetWordWrap(true)
    end
    noteText:SetText("Pending awards and the last 10 wins per member from your latest import.")

    -- Hidden until Copy CSV is clicked (it would otherwise sit there dense with raw CSV);
    -- any filter/search/view change hides it again so it can never show a stale export.
    local copyLabel = makeFontString(inner, FONT_DISPLAY, 10, C.gold, "LEFT")
    copyLabel:SetPoint("TOPLEFT", noteText, "BOTTOMLEFT", 0, -6)
    copyLabel:SetText(trackedCaps("Copy CSV"))
    copyLabel:Hide()
    local copyBox = createLinkBox(inner, "")
    copyBox:SetSize(WIDTH - 32, 20)
    copyBox:SetPoint("TOPLEFT", copyLabel, "BOTTOMLEFT", 0, -4)
    copyBox:Hide()

    local scroll, content = buildScroll(inner, -146)

    popup.searchBox, popup.closeBtn, popup.copyBtn = searchBox, closeBtn, copyBtn
    popup.recentBtn, popup.byRaiderBtn = recentBtn, byRaiderBtn
    popup.filterButtons = filterButtons
    popup.noteText, popup.copyLabel, popup.copyBox = noteText, copyLabel, copyBox
    popup.scroll, popup.content = scroll, content
    popup.rows, popup.groupHeadings = {}, {}
    popup.lastShownRows = {}
    popup.viewMode = "recent"
    popup.responseFilter = nil
    recentBtn:SetSelected(true)

    -- Opened on demand (/sq loothistory, officer console) and closed via Escape -- visibleOnly so
    -- Unlock Mode skips it the rest of the session.
    if _G.SideQuestPlane and type(_G.SideQuestPlane.RegisterMover) == "function" then
        popup.planeMover = _G.SideQuestPlane.RegisterMover("SideQuestLootHistory", "SideQuest loot history",
            popup, { visibleOnly = true, isHidden = function() return not UI.PlaneActive() end })
    end

    UI.lootHistory = popup
    return popup
end

local function matchesSearch(query, row)
    if query == "" then
        return true
    end
    local hay = table.concat({
        (displayName(row.character) or ""):lower(),
        (row.item_name or ""):lower(),
        (row.council_reason or ""):lower(),
        (row.boss or ""):lower(),
        (row.session or ""):lower(),
    }, " ")
    return hay:find(query, 1, true) ~= nil
end

--- Redraws from History.CollectRows(), applying the search text and
-- response filter, in either the flat "Recent" order or the "By Raider"
-- grouped order, and refreshes the CSV copy box to match exactly what's
-- shown.
function UI.RefreshLootHistory()
    local popup = UI.lootHistory
    if not popup then
        return
    end
    popup.recentBtn:SetSelected(popup.viewMode == "recent")
    popup.byRaiderBtn:SetSelected(popup.viewMode == "byRaider")
    -- any filter/search/view change invalidates whatever CSV was last shown
    popup.copyLabel:Hide()
    popup.copyBox:Hide()

    local query = popup.searchBox:GetText():lower()
    local shown = {}
    for _, row in ipairs(History.CollectRows()) do
        if (not popup.responseFilter or row.response == popup.responseFilter) and matchesSearch(query, row) then
            shown[#shown + 1] = row
        end
    end

    for _, r in ipairs(popup.rows) do
        r:Hide()
    end
    for _, h in ipairs(popup.groupHeadings) do
        h:Hide()
    end

    local y, rowIndex, headingIndex = 0, 0, 0
    local function placeRow(row)
        rowIndex = rowIndex + 1
        local ui = popup.rows[rowIndex]
        if not ui then
            ui = buildAwardRow(popup.content)
            popup.rows[rowIndex] = ui
        end
        ui:ClearAllPoints()
        ui:SetPoint("TOPLEFT", 0, -y)
        fillAwardRow(ui, row)
        ui:Show()
        local height = math.max(ROW_H, ui.mainText:GetStringHeight() + ui.subText:GetStringHeight() + 14)
        ui:SetHeight(height)
        y = y + height
    end

    if popup.viewMode == "byRaider" then
        for _, group in ipairs(History.GroupRows(shown)) do
            headingIndex = headingIndex + 1
            local heading = popup.groupHeadings[headingIndex]
            if not heading then
                heading = createSubHeading(popup.content, "")
                heading:SetWidth(WIDTH - 40)
                popup.groupHeadings[headingIndex] = heading
            end
            -- totals stay plain digits, appended after the tracked-caps name (trackedCaps'
            -- thin-spacing is for letterforms, not numerals)
            local totals = string.format("%d award%s, %d GP", group.count, group.count == 1 and "" or "s",
                group.totalGp)
            heading.label:SetText(trackedCaps(group.label or "Unknown") .. "   " .. totals)
            heading:ClearAllPoints()
            heading:SetPoint("TOPLEFT", 0, -y)
            heading:Show()
            y = y + 18
            for _, row in ipairs(group.rows) do
                placeRow(row)
            end
            y = y + 6
        end
    else
        for _, row in ipairs(shown) do
            placeRow(row)
        end
    end

    if #shown == 0 then
        if not popup.emptyText then
            popup.emptyText = makeFontString(popup.content, FONT_BODY, 12, C.mist2, "LEFT")
            popup.emptyText:SetPoint("TOPLEFT")
        end
        popup.emptyText:SetText("No awards match this search/filter yet.")
        popup.emptyText:Show()
        y = 18
    elseif popup.emptyText then
        popup.emptyText:Hide()
    end

    setScrollContentHeight(popup.scroll, y)
    popup.scroll:SetVerticalScroll(0)
    popup.lastShownRows = shown
end

--- Resets every filter to its default (All response, Recent view, search
-- box cleared or set to `characterOrNil`'s display name) -- called on
-- every UI.ShowLootHistory so a reopened window never keeps a stale
-- filter from a previous session.
local function resetFilters(popup, characterOrNil)
    popup.responseFilter = nil
    for _, btn in ipairs(popup.filterButtons) do
        btn:SetSelected(btn == popup.filterButtons[1])
    end
    popup.viewMode = "recent"
    popup.searchBox:SetText(characterOrNil and displayName(characterOrNil) or "")
end

--- Opens the officer-only loot history window, built on first use.
-- `characterOrNil` pre-fills the search box
-- with that character's display name (e.g. a council candidate), so the
-- list opens already narrowed to them; pass nil to open unfiltered (and
-- reset any filter left over from a previous open).
function UI.ShowLootHistory(characterOrNil)
    if not SideQuest.IsOfficer() then
        SideQuest.Print("Loot history is for officers only.")
        return
    end
    UI.BuildLootHistory()
    resetFilters(UI.lootHistory, characterOrNil)
    UI.RefreshLootHistory()
    UI.lootHistory:Show()
end

SideQuest.RegisterSlash("loothistory", function()
    UI.ShowLootHistory()
end, "loothistory - open the officer loot history window")

return History
