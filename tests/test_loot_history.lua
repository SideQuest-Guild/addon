-- tests/test_loot_history.lua
-- The officer loot history window (UI/LootHistory.lua): merges locally
-- pending awards with officer-synced per-member sheets, dedupes/excludes
-- voided rows, resolves boss/session where available, search + response
-- filter, the "By Raider" grouped view, the officer gate, and the CSV
-- copy export.

return function(h)
    local function setup()
        h.resetAddon()
        SideQuest.UI.lootHistory = nil
        WowStub.isOfficer = true
        WowStub.realm = "Whitemane"
        WowStub.SetForever(true) -- "First Surname" display names, like the live Forever realm
        WowStub.SetUnit("player", { name = "Officer1", realm = "Whitemane", class = "PRIEST", guid = "Player-1-LH0001" })
    end

    local function addPending(overrides)
        local row = {
            id = overrides.id or "p1",
            session_id = overrides.session_id,
            encounter_row_id = overrides.encounter_row_id,
            item_id = overrides.item_id or 30896,
            item_name = overrides.item_name or "Demo Trinket",
            quality = overrides.quality or 4,
            inv_type = overrides.inv_type or "INVTYPE_TRINKET",
            character = overrides.character or "Legs-Behindhead",
            response = overrides.response or "ms",
            gp = overrides.gp or 100,
            at = overrides.at or WowStub.time,
            officer = "Officer1-Whitemane",
            voided = overrides.voided or false,
            council_reason = overrides.council_reason,
            council_kind = overrides.council_kind,
        }
        table.insert(SideQuestDB.pending.loot, row)
        return row
    end

    local function setMergedRoster(members)
        -- SideQuest.Roster.MergedRows reads SideQuestDB.guild.members (nested
        -- member/characters import shape), no live roster API needed.
        SideQuestDB.guild.members = members
    end

    h.test("CollectRows: pending awards, newest first, voided rows excluded", function()
        setup()
        addPending({ id = "p1", at = WowStub.time - 100, item_name = "Older Item" })
        addPending({ id = "p2", at = WowStub.time, item_name = "Newer Item" })
        addPending({ id = "p3", at = WowStub.time - 50, item_name = "Voided Item", voided = true })

        local rows = SideQuest.LootHistory.CollectRows()
        h.assertEq(#rows, 2, "voided row dropped")
        h.assertEq(rows[1].item_name, "Newer Item", "newest first")
        h.assertEq(rows[2].item_name, "Older Item", "older second")
        h.assertTrue(rows[1].synced == false, "pending row marked not synced")
    end)

    h.test("CollectRows: officer-synced sheet rows are included and labelled synced", function()
        setup()
        SideQuestDB.onDemand.sheets["7"] = {
            loot = {
                { id = "s1", character = "Nox-Zul", item_name = "Synced Chest", quality = 4, gp = 150,
                  response = "ms", at = WowStub.time - 200, voided = false },
            },
        }

        local rows = SideQuest.LootHistory.CollectRows()
        h.assertEq(#rows, 1, "one synced row")
        h.assertEq(rows[1].character, "Nox-Zul", "character carried on the synced row")
        h.assertTrue(rows[1].synced == true, "marked synced")
    end)

    h.test("CollectRows: a synced row with no character falls back to its member's main", function()
        setup()
        setMergedRoster({
            { member_id = 7, name = "Noxzul", characters = {
                { name = "Nox-Zul", class = "WARRIOR", is_main = true },
            } },
        })
        SideQuestDB.onDemand.sheets["7"] = {
            loot = { { id = "s1", item_name = "Unlabelled Item", quality = 3, gp = 80, response = "os",
                at = WowStub.time, voided = false } },
        }

        local rows = SideQuest.LootHistory.CollectRows()
        h.assertEq(rows[1].character, "Nox-Zul", "resolved via member_id -> main character")
    end)

    h.test("CollectRows: a local row with the same id as a synced one wins (fresher copy, no duplicate)", function()
        setup()
        SideQuestDB.onDemand.sheets["7"] = {
            loot = { { id = "dup1", character = "Nox-Zul", item_name = "Stale Name", quality = 1, gp = 0,
                response = "ms", at = WowStub.time - 500, voided = false } },
        }
        addPending({ id = "dup1", character = "Nox-Zul", item_name = "Fresh Name", at = WowStub.time })

        local rows = SideQuest.LootHistory.CollectRows()
        h.assertEq(#rows, 1, "deduped by id, not doubled")
        h.assertEq(rows[1].item_name, "Fresh Name", "the local pending copy wins")
        h.assertTrue(rows[1].synced == false, "wins as the not-yet-synced copy")
    end)

    h.test("CollectRows: a locally voided id suppresses a stale synced duplicate instead of leaving it shown", function()
        setup()
        SideQuestDB.onDemand.sheets["7"] = {
            loot = { { id = "undone1", character = "Nox-Zul", item_name = "Undone Item", quality = 1, gp = 0,
                response = "ms", at = WowStub.time - 500, voided = false } },
        }
        -- the officer undid this award locally (Loot.Undo voids the pending row); the site hasn't
        -- caught up yet, so its synced sheet still shows the stale, non-voided copy
        addPending({ id = "undone1", character = "Nox-Zul", item_name = "Undone Item", voided = true })

        local rows = SideQuest.LootHistory.CollectRows()
        h.assertEq(#rows, 0, "the voided id suppresses the synced duplicate entirely, not just the local copy")
    end)

    h.test("CollectRows: a legacy synced row with no id (pre-id sheet cache) is kept, never deduped/suppressed", function()
        setup()
        SideQuestDB.onDemand.sheets["7"] = {
            loot = { { character = "Nox-Zul", item_name = "Legacy Item", quality = 2, gp = 60,
                response = "ms", at = WowStub.time, voided = false } }, -- no id field at all
        }
        addPending({ id = "p1", character = "Nox-Zul", item_name = "Unrelated Item", at = WowStub.time - 5 })

        local rows = SideQuest.LootHistory.CollectRows()
        h.assertEq(#rows, 2, "the legacy no-id row and the unrelated pending row both show")
        h.assertEq(rows[1].item_name, "Legacy Item", "legacy row kept, not dropped for lacking an id")
    end)

    h.test("CollectRows: a synced row's lowercase site character key matches/corrects to this client's casing", function()
        setup()
        addPending({ id = "p1", character = "Legs-Behindhead", item_name = "Already Known Casing" })
        -- the site's game-import character field is always the lowercase WowCharacter.key
        SideQuestDB.onDemand.sheets["9"] = {
            loot = { { id = "s1", character = "legs-behindhead", item_name = "Synced Lowercase", quality = 3,
                gp = 70, response = "os", at = WowStub.time - 10, voided = false } },
        }

        local rows = SideQuest.LootHistory.CollectRows()
        local synced = nil
        for _, row in ipairs(rows) do
            if row.item_name == "Synced Lowercase" then synced = row end
        end
        h.assertTrue(synced ~= nil, "the lowercase-keyed synced row is still present")
        h.assertEq(synced.character, "Legs-Behindhead", "corrected to this client's own mixed-case casing")
    end)

    h.test("CollectRows: boss/session resolve from this client's own pending session/encounter rows", function()
        setup()
        table.insert(SideQuestDB.pending.sessions, { id = "sess1", instance_name = "Blackwing Lair" })
        table.insert(SideQuestDB.pending.encounters, { id = "enc1", name = "Nefarian" })
        addPending({ id = "p1", session_id = "sess1", encounter_row_id = "enc1" })

        local rows = SideQuest.LootHistory.CollectRows()
        h.assertEq(rows[1].session, "Blackwing Lair", "session resolved")
        h.assertEq(rows[1].boss, "Nefarian", "boss resolved")
    end)

    h.test("CollectRows: no boss/session on record leaves both nil (never fabricated)", function()
        setup()
        addPending({ id = "p1" })
        local rows = SideQuest.LootHistory.CollectRows()
        h.assertTrue(rows[1].boss == nil, "no boss guessed")
        h.assertTrue(rows[1].session == nil, "no session guessed")
    end)

    h.test("LootHistoryFor: only that character's rows, recent first", function()
        setup()
        addPending({ id = "p1", character = "Legs-Behindhead", at = WowStub.time - 10, item_name = "A" })
        addPending({ id = "p2", character = "Legs-Behindhead", at = WowStub.time, item_name = "B" })
        addPending({ id = "p3", character = "Nox-Zul", at = WowStub.time, item_name = "C" })

        local rows = SideQuest.LootHistory.LootHistoryFor("Legs-Behindhead")
        h.assertEq(#rows, 2, "only Legs-Behindhead's rows")
        h.assertEq(rows[1].item_name, "B", "newest first")
        h.assertEq(rows[2].item_name, "A", "older second")
    end)

    h.test("LootHistoryFor: matches regardless of case (the site's own character key is always lowercase)", function()
        setup()
        addPending({ id = "p1", character = "Legs-Behindhead", item_name = "A" })
        h.assertEq(#SideQuest.LootHistory.LootHistoryFor("legs-behindhead"), 1, "lowercase lookup still matches")
    end)

    h.test("LootHistoryFor: an unknown/absent character returns an empty list, not an error", function()
        setup()
        addPending({ id = "p1", character = "Legs-Behindhead" })
        h.assertEq(#SideQuest.LootHistory.LootHistoryFor("Nobody-Whitemane"), 0, "nothing for a stranger")
        h.assertEq(#SideQuest.LootHistory.LootHistoryFor(nil), 0, "nil character is safe, not an error")
    end)

    h.test("GroupRows: main + alts grouped together under the member's display name", function()
        setup()
        setMergedRoster({
            { member_id = 7, name = "Legs", characters = {
                { name = "Legs-Behindhead", class = "PALADIN", is_main = true },
                { name = "LegsAlt-Behindhead", class = "MAGE", is_main = false },
            } },
        })
        addPending({ id = "p1", character = "Legs-Behindhead" })
        addPending({ id = "p2", character = "LegsAlt-Behindhead" })

        local groups = SideQuest.LootHistory.GroupRows(SideQuest.LootHistory.CollectRows())
        h.assertEq(#groups, 1, "main and alt collapse into one raid-team group")
        h.assertEq(#groups[1].rows, 2, "both awards under the one group")
        h.assertEq(groups[1].label, "Legs", "grouped under the member's display name")
    end)

    h.test("GroupRows: live names and imported keys remain one raider across characters", function()
        setup()
        setMergedRoster({
            { member_id = 7, name = "Legs", characters = {
                { name = "legs-behindhead", is_main = true }, { name = "alt-behindhead" },
            } },
        })
        SideQuestDB.roster = { members = {
            { character = "Legs-Behindhead", online = true }, { character = "Alt-Behindhead", online = true },
        } }
        addPending({ character = "Alt-Behindhead" })
        SideQuestDB.onDemand.sheets["7"] = {
            loot = { { id = "site", character = "legs-behindhead", item_name = "Chest", gp = 75 } },
        }
        local groups = SideQuest.LootHistory.GroupRows(SideQuest.LootHistory.CollectRows())
        h.assertEq(#groups, 1)
        h.assertEq(groups[1].label, "Legs")
        h.assertEq(groups[1].totalGp, 175)
        h.assertEq(groups[1].rows[2].character, "Legs-Behindhead")
    end)

    h.test("GroupRows: tracks each group's award count and total GP", function()
        setup()
        setMergedRoster({
            { member_id = 7, name = "Legs", characters = { { name = "Legs-Behindhead", class = "PALADIN", is_main = true } } },
        })
        addPending({ id = "p1", character = "Legs-Behindhead", gp = 100 })
        addPending({ id = "p2", character = "Legs-Behindhead", gp = 50 })

        local groups = SideQuest.LootHistory.GroupRows(SideQuest.LootHistory.CollectRows())
        h.assertEq(groups[1].count, 2, "two awards counted")
        h.assertEq(groups[1].totalGp, 150, "GP summed across the group")
    end)

    h.test("GroupRows: an unlinked character still gets its own group instead of being dropped", function()
        setup()
        addPending({ id = "p1", character = "Stranger-Whitemane" })
        local groups = SideQuest.LootHistory.GroupRows(SideQuest.LootHistory.CollectRows())
        h.assertEq(#groups, 1, "one group for the unlinked character")
        h.assertEq(#groups[1].rows, 1, "its one row")
    end)

    h.test("ShowLootHistory: refuses for a non-officer", function()
        setup()
        WowStub.isOfficer = false
        SideQuest.UI.ShowLootHistory()
        h.assertTrue(SideQuest.UI.lootHistory == nil, "window never built for a non-officer")
    end)

    h.test("ShowLootHistory: builds and shows for an officer, pre-filling the search for a given character", function()
        setup()
        addPending({ id = "p1", character = "Legs-Behindhead", item_name = "Targeted Item" })
        SideQuest.UI.ShowLootHistory("Legs-Behindhead")
        local popup = SideQuest.UI.lootHistory
        h.assertTrue(popup ~= nil, "window built")
        h.assertTrue(popup:IsShown(), "window shown")
        h.assertEq(popup.searchBox:GetText(), "Legs Behindhead", "search box pre-filled with the display name")
    end)

    h.test("ShowLootHistory(nil) resets every filter left over from a previous open", function()
        setup()
        addPending({ id = "p1", character = "Legs-Behindhead", response = "ms" })
        addPending({ id = "p2", character = "Nox-Zul", response = "council", council_kind = "chase",
            council_reason = "Best upgrade" })
        SideQuest.UI.ShowLootHistory("Legs-Behindhead")
        local popup = SideQuest.UI.lootHistory
        popup.searchBox:SetText("stale search")
        for _, btn in ipairs(popup.filterButtons) do
            if btn:GetText() == "Council" then btn:GetScript("OnClick")() end
        end
        popup.byRaiderBtn:GetScript("OnClick")()
        h.assertEq(popup.responseFilter, "council", "filter applied before reopening")

        SideQuest.UI.ShowLootHistory(nil)
        h.assertEq(popup.searchBox:GetText(), "", "search box cleared")
        h.assertTrue(popup.responseFilter == nil, "response filter reset to All")
        h.assertEq(popup.viewMode, "recent", "view mode reset to Recent")
        h.assertTrue(popup.filterButtons[1].__selected == true, "the All button is selected again")
    end)

    h.test("Search box filters rows by item name, raider or council reason", function()
        setup()
        addPending({ id = "p1", character = "Legs-Behindhead", item_name = "Thunderfury" })
        addPending({ id = "p2", character = "Nox-Zul", item_name = "Demo Chest",
            response = "council", council_kind = "legendary", council_reason = "Unique legendary drop" })
        SideQuest.UI.ShowLootHistory()
        local popup = SideQuest.UI.lootHistory

        popup.searchBox:SetText("thunderfury")
        SideQuest.UI.RefreshLootHistory()
        h.assertEq(#popup.rows, 2, "row pool keeps both built rows")
        h.assertTrue(popup.rows[1]:IsShown(), "matching row shown")
        h.assertTrue(not popup.rows[2]:IsShown(), "non-matching row hidden")

        popup.searchBox:SetText("legendary drop")
        SideQuest.UI.RefreshLootHistory()
        h.assertTrue(popup.rows[1]:IsShown(), "reason-text match shown")
    end)

    h.test("Response filter narrows to one response", function()
        setup()
        addPending({ id = "p1", character = "Legs-Behindhead", response = "ms" })
        addPending({ id = "p2", character = "Nox-Zul", response = "council", council_kind = "chase",
            council_reason = "Best upgrade" })
        SideQuest.UI.ShowLootHistory()
        local popup = SideQuest.UI.lootHistory

        for _, btn in ipairs(popup.filterButtons) do
            if btn:GetText() == "Council" then
                btn:GetScript("OnClick")()
            end
        end
        local shownCount = 0
        for _, r in ipairs(popup.rows) do
            if r:IsShown() then shownCount = shownCount + 1 end
        end
        h.assertEq(shownCount, 1, "only the council row shown")
    end)

    h.test("By Raider view groups rows (with count/GP totals in the heading) and the Recent view lists them flat", function()
        setup()
        setMergedRoster({
            { member_id = 1, name = "Legs", characters = { { name = "Legs-Behindhead", class = "PALADIN", is_main = true } } },
        })
        addPending({ id = "p1", character = "Legs-Behindhead", gp = 100 })
        addPending({ id = "p2", character = "Legs-Behindhead", gp = 25 })
        SideQuest.UI.ShowLootHistory()
        local popup = SideQuest.UI.lootHistory

        popup.byRaiderBtn:GetScript("OnClick")()
        h.assertTrue(popup.groupHeadings[1]:IsShown(), "a group heading shows in By Raider view")
        local headingText = popup.groupHeadings[1].label:GetText()
        h.assertTrue(headingText:find("2", 1, true) ~= nil, "heading names the award count")
        h.assertTrue(headingText:find("125", 1, true) ~= nil, "heading names the total GP")

        popup.recentBtn:GetScript("OnClick")()
        h.assertTrue(not popup.groupHeadings[1]:IsShown(), "no group heading in the flat Recent view")
    end)

    h.test("Copy CSV box stays hidden until clicked, then matches exactly what's shown, and hides again on a filter change", function()
        setup()
        addPending({ id = "p1", character = "Legs-Behindhead", item_name = "Kept Item", gp = 42 })
        addPending({ id = "p2", character = "Nox-Zul", item_name = "Filtered Out", response = "os" })
        SideQuest.UI.ShowLootHistory()
        local popup = SideQuest.UI.lootHistory
        h.assertTrue(not popup.copyBox:IsShown(), "CSV box starts hidden, not dense with raw CSV up front")

        popup.searchBox:SetText("kept item")
        SideQuest.UI.RefreshLootHistory()
        popup.copyBtn:GetScript("OnClick")()
        h.assertTrue(popup.copyBox:IsShown(), "shown once Copy CSV is clicked")
        local csv = popup.copyBox:GetText()
        h.assertTrue(csv:find("Kept Item", 1, true) ~= nil, "shown row is in the CSV")
        h.assertTrue(csv:find("Filtered Out", 1, true) == nil, "filtered-out row is not in the CSV")
        h.assertTrue(csv:find("^Date,Character,Item,") ~= nil, "CSV header present")

        popup.searchBox:SetText("")
        SideQuest.UI.RefreshLootHistory()
        h.assertTrue(not popup.copyBox:IsShown(), "hides again once the filter changes, so it can't show a stale export")
    end)

    h.test("CSV export escapes a comma in a council reason, and neutralizes a leading formula character", function()
        setup()
        addPending({ id = "p1", character = "Legs-Behindhead", response = "council", council_kind = "tier",
            council_reason = "Only drop, needed for set bonus" })
        addPending({ id = "p2", character = "Nox-Zul", item_name = "=cmd|'/c calc'!A1", response = "ms" })
        local csv = SideQuest.LootHistory.BuildCSV(SideQuest.LootHistory.CollectRows())
        h.assertTrue(csv:find('"Only drop, needed for set bonus"', 1, true) ~= nil, "comma-containing field quoted")
        h.assertTrue(csv:find("'=cmd", 1, true) ~= nil, "a leading = is neutralized with a literal apostrophe")
    end)

    h.test("Long Forever-style two-word character names are shown in full, not truncated", function()
        setup()
        addPending({ id = "p1", character = "Legs-Behindhead", item_name = "Longname Test" })
        SideQuest.UI.ShowLootHistory()
        local popup = SideQuest.UI.lootHistory
        h.assertTrue(popup.rows[1].mainText:GetText():find("Legs Behindhead", 1, true) ~= nil,
            "full two-word display name present in the row text")
    end)
end
