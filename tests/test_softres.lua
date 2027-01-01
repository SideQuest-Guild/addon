-- tests/test_softres.lua
-- Soft reserves: decoding the site's "SQS1:" string, keeping the last 5
-- sheets, reservers (with double-SR counts), the roster check against the
-- live raid, and the loot announce dedupe.

return function(h)
    local function readFixture()
        local f = assert(io.open("tests/fixtures/softres_v1.txt", "r"))
        local str = f:read("*a"):gsub("%s+$", "")
        f:close()
        return str
    end

    h.test("decodes the SQS1: fixture, including the non-ASCII name via its JSON \\u escape", function()
        h.resetAddon()
        local str = readFixture()
        local SoftRes = SideQuest.SoftRes
        h.assertTrue(SoftRes.ImportString(str), "fixture imports cleanly")
        local sheet = SoftRes.ActiveSheet()
        h.assertEq(sheet.code, "k3Jd9QaZ", "code decoded")
        h.assertEq(sheet.title, "Hyjal Summit PUG", "title decoded")
        h.assertEq(sheet.raid, "Hyjal Summit", "raid decoded")
        h.assertEq(sheet.size, 20, "size decoded")
        h.assertEq(sheet.reserves, 2, "reserves decoded")
        h.assertTrue(sheet.allow_double, "allow_double decoded")
        h.assertTrue(sheet.locked, "locked decoded")
        h.assertEq(#sheet.entries, 3, "three entries")
        h.assertEq(sheet.entries[2].character, "Zo\195\171-Dawnfeather", "non-ASCII name decoded as UTF-8 (Zoe with umlaut e)")
        h.assertTrue(sheet.hard_reserves[278208], "hard reserve id present")
        h.assertEq(sheet.items[278202].name, "Dreampiercer", "item lookup by id")
    end)

    h.test("rejects a v2 (or any non-1) payload with a message to update, and leaves any existing sheet alone", function()
        h.resetAddon()
        local SoftRes = SideQuest.SoftRes
        h.assertTrue(SoftRes.ImportString(readFixture()), "seed with a real v1 sheet first")
        local before = SoftRes.ActiveSheet().code

        local payload = { v = 2, code = "zzzzzzzz", title = "x", raid = "x", size = 10, reserves = 2,
            items = {}, hard_reserves = {}, entries = {} }
        h.assertEq(SoftRes.Import(payload), false, "v2 payload rejected")
        h.assertEq(SoftRes.ActiveSheet().code, before, "the real sheet is still active")
    end)

    h.test("keeps only the last 5 imported sheets, newest first, re-importing the same code replaces it in place", function()
        h.resetAddon()
        local SoftRes = SideQuest.SoftRes
        local function sheetPayload(code)
            return { v = 1, code = code, url = "https://x/" .. code, title = code, raid = "Hyjal Summit",
                size = 20, reserves = 2, allow_double = false, locked = false, generated_at = "2026-01-01T00:00:00Z",
                items = {}, hard_reserves = {}, entries = {} }
        end
        for i = 1, 6 do
            SoftRes.Import(sheetPayload("sheet" .. i))
        end
        h.assertEq(#SoftRes.Sheets(), 5, "capped at 5")
        h.assertEq(SoftRes.Sheets()[1].code, "sheet6", "newest first")
        h.assertEq(SoftRes.Sheets()[5].code, "sheet2", "oldest (sheet1) dropped")
        h.assertEq(SoftRes.ActiveSheet().code, "sheet6", "the last import is active")

        SoftRes.Import(sheetPayload("sheet3"))
        h.assertEq(#SoftRes.Sheets(), 5, "re-importing an existing code doesn't grow the list")
        h.assertEq(SoftRes.Sheets()[1].code, "sheet3", "the re-imported sheet moves to the front")
    end)

    local function planPayload(code, bossPlan)
        return { v = 1, code = code, url = "https://x/" .. code, title = code, raid = "Hyjal Summit",
            size = 20, reserves = 2, allow_double = false, locked = false, generated_at = "2026-01-01T00:00:00Z",
            items = {}, hard_reserves = {}, entries = {}, boss_plan = bossPlan }
    end

    h.test("boss_plan: import maps a web plan's order and skipped bosses onto the route", function()
        h.resetAddon()
        local SoftRes = SideQuest.SoftRes
        SoftRes.Import(planPayload("PLAN0001", {
            order = { "Ancient of Decay", "Bandalar", "Time-Lost Battalion", "Sylvestris Dusksong" },
            skipped = { "Bandalar" },
        }))
        local route = SoftRes.ActiveSheet().route
        h.assertEq(route.order["Ancient of Decay"], 1, "first ranked boss")
        h.assertEq(route.order["Bandalar"], 2, "second ranked boss")
        h.assertEq(route.order["Sylvestris Dusksong"], 4, "fourth ranked boss")
        h.assertTrue(route.hidden.Bandalar, "skipped boss is hidden")
        h.assertEq(route.hidden["Ancient of Decay"], nil, "a boss missing from skipped stays visible")
        h.assertTrue(route.planned, "importing a plan marks the route planned")
    end)

    h.test("boss_plan: re-importing the identical web plan keeps a local reorder/skip made since", function()
        h.resetAddon()
        local SoftRes = SideQuest.SoftRes
        local plan = { order = { "Bandalar", "Ancient of Decay" }, skipped = {} }
        SoftRes.Import(planPayload("PLAN0002", plan))
        local sheet = SoftRes.ActiveSheet()
        -- The leader reorders and skips a boss locally after the plan landed.
        sheet.route.order = { ["Ancient of Decay"] = 1, Bandalar = 2 }
        sheet.route.hidden["Ancient of Decay"] = true

        SoftRes.Import(planPayload("PLAN0002", { order = { "Bandalar", "Ancient of Decay" }, skipped = {} }))
        local route = SoftRes.ActiveSheet().route
        h.assertEq(route.order["Ancient of Decay"], 1, "local reorder survives an unchanged plan re-import")
        h.assertEq(route.order.Bandalar, 2, "local reorder survives an unchanged plan re-import")
        h.assertTrue(route.hidden["Ancient of Decay"], "local skip survives an unchanged plan re-import")
    end)

    h.test("boss_plan: a changed web plan overwrites order/skipped but keeps local down/folded state", function()
        h.resetAddon()
        local SoftRes = SideQuest.SoftRes
        SoftRes.Import(planPayload("PLAN0003", { order = { "Bandalar", "Ancient of Decay" }, skipped = {} }))
        SoftRes.SetBossDown(SoftRes.ActiveSheet(), "Bandalar", true)

        SoftRes.Import(planPayload("PLAN0003", {
            order = { "Ancient of Decay", "Bandalar" },
            skipped = { "Ancient of Decay" },
        }))
        local route = SoftRes.ActiveSheet().route
        h.assertEq(route.order["Ancient of Decay"], 1, "changed plan's order replaces the old one")
        h.assertEq(route.order.Bandalar, 2, "changed plan's order replaces the old one")
        h.assertTrue(route.hidden["Ancient of Decay"], "changed plan's skipped set replaces the old one")
        h.assertTrue(route.down.Bandalar, "local down/folded state from before the re-import is kept")
        h.assertTrue(route.folded.Bandalar, "local down/folded state from before the re-import is kept")
    end)

    h.test("boss_plan: a legacy SQS1 payload with no boss_plan never touches the route", function()
        h.resetAddon()
        local SoftRes = SideQuest.SoftRes
        SoftRes.Import(planPayload("PLAN0004", { order = { "Bandalar", "Ancient of Decay" }, skipped = { "Bandalar" } }))

        SoftRes.Import(planPayload("PLAN0004", nil))
        local route = SoftRes.ActiveSheet().route
        h.assertEq(route.order.Bandalar, 1, "legacy re-import leaves the prior plan's order alone")
        h.assertTrue(route.hidden.Bandalar, "legacy re-import leaves the prior plan's skipped set alone")
    end)

    local function seedSheet()
        local SoftRes = SideQuest.SoftRes
        local payload = {
            v = 1, code = "ABC12345", url = "https://sidequest-guild.com/softres/sheet/?id=ABC12345",
            title = "Test PUG", raid = "Hyjal Summit", size = 20, reserves = 2, allow_double = true,
            locked = false, generated_at = "2026-01-01T00:00:00Z",
            items = {
                { id = 100, name = "Sword of Testing", quality = 4, boss = "Boss1" },
                { id = 200, name = "Shield of Testing", quality = 3, boss = "Boss1" },
            },
            hard_reserves = {},
            entries = {
                { name = "Legs-Behindhead", class = "PALADIN", items = { 100 }, verified = true },
                { name = "Nox-Zul", class = "WARRIOR", items = { 200, 200 }, verified = true }, -- double SR
                { name = "Typo-Named", items = { 100 }, verified = false }, -- mistyped, close to a raid member
                { name = "Solo", items = { 100 }, verified = false }, -- first-name-only, unique match
            },
        }
        SoftRes.Import(payload)
        return SoftRes.ActiveSheet()
    end

    h.test("Reservers: aggregates a double SR into one entry with count 2", function()
        h.resetAddon()
        local sheet = seedSheet()
        local SoftRes = SideQuest.SoftRes
        local r100 = SoftRes.Reservers(sheet, 100)
        h.assertEq(#r100, 3, "Legs-Behindhead, Typo-Named and Solo all reserved item 100")
        local r200 = SoftRes.Reservers(sheet, 200)
        h.assertEq(#r200, 1, "one reserver on item 200")
        h.assertEq(r200[1].character, "Nox-Zul", "Nox-Zul reserved item 200")
        h.assertEq(r200[1].count, 2, "double SR counted as 2")
    end)

    h.test("ItemsWithReservers lists every reserved item with its reservers, in sheet item order", function()
        h.resetAddon()
        local sheet = seedSheet()
        local hits = SideQuest.SoftRes.ItemsWithReservers(sheet)
        h.assertEq(#hits, 2, "both items have reservers")
        h.assertEq(hits[1].item.id, 100, "item 100 first (sheet order)")
        h.assertEq(#hits[1].reservers, 3, "three entries reserved item 100")
        h.assertEq(hits[2].item.id, 200, "item 200 second")
        h.assertEq(hits[2].reservers[1].count, 2, "item 200's lone reserver shows the double count")
    end)

    h.test("RosterCheck: exact match, case-insensitive match, and a first-name-only unique match (flagged)", function()
        h.resetAddon()
        local sheet = seedSheet()
        WowStub.SetRaid({
            { name = "Legs", realm = "Behindhead", class = "PALADIN", guid = "Player-1-0001" },
            { name = "nox", realm = "zul", class = "WARRIOR", guid = "Player-1-0002" }, -- lower-case on the roster
            { name = "Solo", realm = "Rodriguez", class = "HUNTER", guid = "Player-1-0003" },
        })
        local matched, noReserve, notInRaid = SideQuest.SoftRes.RosterCheck(sheet)
        local byTyped = {}
        for _, m in ipairs(matched) do byTyped[m.entry.character] = m end

        h.assertTrue(byTyped["Legs-Behindhead"] ~= nil, "exact canonical match")
        h.assertEq(byTyped["Legs-Behindhead"].flagged, false, "exact match isn't flagged")

        h.assertTrue(byTyped["Nox-Zul"] ~= nil, "case-insensitive match (typed Nox-Zul vs roster nox-zul)")
        h.assertEq(byTyped["Nox-Zul"].member.character, "nox-zul", "matched member keeps the roster's own on-record casing")

        h.assertTrue(byTyped["Solo"] ~= nil, "first-name-only entry matches the one raid member named Solo")
        h.assertTrue(byTyped["Solo"].flagged, "a first-name-only match is flagged")

        h.assertEq(#noReserve, 0, "every raid member has a reserve (Legs, Nox, Solo all matched)")
        h.assertEq(#notInRaid, 1, "only the mistyped entry is left over")
        h.assertEq(notInRaid[1].entry.character, "Typo-Named", "the mistyped entry")
    end)

    h.test("RosterCheck: an ambiguous first name (two raid members share it) is not auto-matched", function()
        h.resetAddon()
        local sheet = seedSheet()
        WowStub.SetRaid({
            { name = "Solo", realm = "Rodriguez", class = "HUNTER", guid = "Player-1-0001" },
            { name = "Solo", realm = "Jones", class = "MAGE", guid = "Player-1-0002" },
        })
        local matched, _, notInRaid = SideQuest.SoftRes.RosterCheck(sheet)
        local soloMatched = false
        for _, m in ipairs(matched) do
            if m.entry.character == "Solo" then soloMatched = true end
        end
        h.assertEq(soloMatched, false, "ambiguous first name is never auto-matched")
        local soloUnresolved = false
        for _, hit in ipairs(notInRaid) do
            if hit.entry.character == "Solo" then soloUnresolved = true end
        end
        h.assertTrue(soloUnresolved, "the Solo entry falls through to not-in-raid")
    end)

    h.test("RosterCheck: a close typo suggests the nearest raid member by edit distance", function()
        h.resetAddon()
        local sheet = seedSheet()
        WowStub.SetRaid({
            { name = "Legs", realm = "Behindhead", class = "PALADIN", guid = "Player-1-0001" },
            { name = "Nox", realm = "Zul", class = "WARRIOR", guid = "Player-1-0002" },
            { name = "Solo", realm = "Rodriguez", class = "HUNTER", guid = "Player-1-0003" },
            -- "Typo-Named" is within edit distance 2 of "Typo-Namer"
            { name = "Typo", realm = "Namer", class = "ROGUE", guid = "Player-1-0004" },
        })
        local _, noReserve, notInRaid = SideQuest.SoftRes.RosterCheck(sheet)
        h.assertEq(#notInRaid, 1, "Typo-Named is the only leftover entry")
        h.assertTrue(notInRaid[1].suggestion ~= nil, "a close suggestion was found")
        h.assertEq(notInRaid[1].suggestion.character, "Typo-Namer", "suggests the nearest raid member")
        h.assertEq(#noReserve, 0, "the suggested raider isn't also listed (and whispered) as having no reserve")
    end)

    h.test("RosterCheck: a typo never suggests a raider another entry already matched", function()
        h.resetAddon()
        local sheet = seedSheet()
        WowStub.SetRaid({
            { name = "Legs", realm = "Behindhead", class = "PALADIN", guid = "Player-1-0001" },
            { name = "Nox", realm = "Zul", class = "WARRIOR", guid = "Player-1-0002" },
            { name = "Solo", realm = "Rodriguez", class = "HUNTER", guid = "Player-1-0003" },
        })
        local _, _, notInRaid = SideQuest.SoftRes.RosterCheck(sheet)
        for _, row in ipairs(notInRaid) do
            h.assertEq(row.suggestion, nil, row.entry.character .. " has no unclaimed raider to point at")
        end
    end)

    h.test("RosterCheck: no close match leaves the suggestion nil", function()
        h.resetAddon()
        local sheet = seedSheet()
        WowStub.SetRaid({
            { name = "Completely", realm = "Different", class = "DRUID", guid = "Player-1-0001" },
        })
        local _, _, notInRaid = SideQuest.SoftRes.RosterCheck(sheet)
        local typoHit
        for _, hit in ipairs(notInRaid) do
            if hit.entry.character == "Typo-Named" then typoHit = hit end
        end
        h.assertTrue(typoHit ~= nil, "Typo-Named is unresolved")
        h.assertEq(typoHit.suggestion, nil, "nothing close enough to suggest")
    end)

    h.test("ConfirmAlias: the raid leader's confirmed alias matches that typed name from then on; a non-leader can't set one", function()
        h.resetAddon()
        local sheet = seedSheet()
        WowStub.SetRaid({
            { name = "Typo", realm = "Namer", class = "ROGUE", guid = "Player-1-0001" },
        })
        WowStub.isGroupLeader = false
        h.assertEq(SideQuest.SoftRes.ConfirmAlias(sheet.code, "Typo-Named", "Typo-Namer"), false,
            "a non-leader can't confirm an alias")

        WowStub.isGroupLeader = true
        h.assertTrue(SideQuest.SoftRes.ConfirmAlias(sheet.code, "Typo-Named", "Typo-Namer"),
            "the raid leader confirms the alias")

        local matched = SideQuest.SoftRes.RosterCheck(sheet)
        local aliasMatched = false
        for _, m in ipairs(matched) do
            if m.entry.character == "Typo-Named" then aliasMatched = true end
        end
        h.assertTrue(aliasMatched, "the aliased name now matches its confirmed raid member")
    end)

    h.test("RosterCheck: raid members with no entry at all show up as noReserve", function()
        h.resetAddon()
        local sheet = seedSheet()
        WowStub.SetRaid({
            { name = "Legs", realm = "Behindhead", class = "PALADIN", guid = "Player-1-0001" },
            { name = "Bystander", realm = "Standing", class = "MAGE", guid = "Player-1-0002" },
        })
        local _, noReserve = SideQuest.SoftRes.RosterCheck(sheet)
        h.assertEq(#noReserve, 1, "one raid member has no reserve")
        h.assertEq(noReserve[1].character, "Bystander-Standing", "Bystander has no entry on the sheet")
    end)

    h.test("Levenshtein: sanity distances", function()
        local d = SideQuest.SoftRes.Levenshtein
        h.assertEq(d("Nox", "Nox"), 0, "identical")
        h.assertEq(d("Nox", "Noxx"), 1, "one insertion")
        h.assertEq(d("Nox", "NOX"), 0, "case-insensitive")
        h.assertEq(d("Legs", "Logs"), 1, "one substitution")
    end)

    h.test("WhisperText carries the sheet's URL, raid, and reserve count", function()
        h.resetAddon()
        local sheet = seedSheet()
        local text = SideQuest.SoftRes.WhisperText(sheet)
        h.assertTrue(text:find(sheet.url, 1, true) ~= nil, "contains the sheet url")
        h.assertTrue(text:find("Hyjal Summit", 1, true) ~= nil, "contains the raid name")
        h.assertTrue(text:find("2", 1, true) ~= nil, "contains the reserve count")
    end)

    h.test("A sheet's Discord invite rides along in whispers and the raid post; no invite, no Discord part", function()
        h.resetAddon()
        local payload = {
            v = 1, code = "DISC0001", url = "https://x/DISC0001", title = "Disc", raid = "Onyxia's Lair", size = 40,
            reserves = 1, items = {}, hard_reserves = {}, entries = {}, discord = "https://discord.gg/abc123",
        }
        SideQuest.SoftRes.Import(payload)
        local sheet = SideQuest.SoftRes.ActiveSheet()
        local text = SideQuest.SoftRes.WhisperText(sheet)
        h.assertTrue(text:find("https://x/DISC0001", 1, true) ~= nil, "still carries the sheet link")
        h.assertTrue(text:find("Discord: https://discord.gg/abc123", 1, true) ~= nil, "and the invite")

        WowStub.chatLog = {}
        WowStub.SetRaid({})
        WowStub.inRaid = false
        h.assertEq(SideQuest.SoftRes.PostLinks(sheet), false, "nothing to post to outside a group")
        WowStub.SetRaid({ { name = "Leader", realm = "Of", class = "PALADIN", guid = "Player-1-0001" } })
        h.assertEq(SideQuest.SoftRes.PostLinks(sheet), true, "posts in a raid")
        local posted = WowStub.chatLog[#WowStub.chatLog]
        h.assertEq(posted.channel, "RAID", "to raid chat")
        h.assertEq(posted.msg, text, "the same text the whispers use")

        payload.discord = nil
        SideQuest.SoftRes.Import(payload)
        local plain = SideQuest.SoftRes.WhisperText(SideQuest.SoftRes.ActiveSheet())
        h.assertEq(plain:find("Discord", 1, true), nil, "no Discord part without an invite")
    end)

    h.test("Loot announce: posts reservers to raid chat once per item per loot source, hard reserves as HR, and no-SR epics print locally", function()
        h.resetAddon()
        local payload = {
            v = 1, code = "LOOT0001", url = "https://x/LOOT0001", title = "Loot Test", raid = "Hyjal Summit",
            size = 20, reserves = 2, allow_double = false, locked = false, generated_at = "2026-01-01T00:00:00Z",
            items = {
                { id = 100, name = "Sword of Testing", quality = 4, boss = "Boss1" },
                { id = 200, name = "Leader's Trinket", quality = 4, boss = "Boss1" },
            },
            hard_reserves = { 200 },
            entries = { { name = "Legs-Behindhead", class = "PALADIN", items = { 100 }, verified = true } },
        }
        SideQuest.SoftRes.Import(payload)

        WowStub.isGroupLeader = true
        WowStub.instance = { name = "Hyjal Summit", instanceType = "raid" }
        WowStub.SetUnit("player", { name = "Leader", realm = "Of", class = "PALADIN", guid = "Player-1-0001" })
        WowStub.SetRaid({ { name = "Leader", realm = "Of", class = "PALADIN", guid = "Player-1-0001" } })
        WowStub.items = {
            [100] = { name = "Sword of Testing", link = "item:100", quality = 4 },
            [999] = { name = "Epic Orphan", link = "item:999", quality = 4 }, -- nobody reserved it, not on the sheet
        }
        WowStub.lootItems = {
            { link = "item:100", sourceGuid = "Creature-0001" },
            { link = "item:999", sourceGuid = "Creature-0001" },
        }
        WowStub.chatLog = {}

        local function sentMessages()
            local sent, printed = {}, {}
            for _, entry in ipairs(WowStub.chatLog) do
                if type(entry) == "table" then
                    table.insert(sent, entry)
                else
                    table.insert(printed, entry)
                end
            end
            return sent, printed
        end

        SideQuest.Fire("LOOT_OPENED")
        local sent, printed = sentMessages()
        h.assertEq(#sent, 1, "one raid chat message (item 100 has a reserver)")
        h.assertTrue(sent[1].msg:find("SR ", 1, true) ~= nil, "message starts with SR")
        h.assertTrue(sent[1].msg:find("Legs%-Behindhead") ~= nil, "names the reserver")
        h.assertEq(sent[1].channel, "RAID", "sent to raid chat")
        h.assertEq(#printed, 1, "item 999 (epic, no reserver) prints locally instead")
        h.assertTrue(printed[1]:find("no SR", 1, true) ~= nil, "says no SR")

        -- re-opening the same still-open loot window (same sources) never repeats either announcement
        SideQuest.Fire("LOOT_OPENED")
        sent, printed = sentMessages()
        h.assertEq(#sent, 1, "no duplicate raid chat message")
        h.assertEq(#printed, 1, "no duplicate local print")

        -- a different loot source (another corpse) with the same item announces again
        WowStub.lootItems = { { link = "item:100", sourceGuid = "Creature-0002" } }
        SideQuest.Fire("LOOT_OPENED")
        sent = sentMessages()
        h.assertEq(#sent, 2, "a different loot source re-announces the same item")

        -- closing and re-opening the same corpse while handing loot out stays quiet
        SideQuest.Fire("LOOT_CLOSED")
        WowStub.lootItems = { { link = "item:100", sourceGuid = "Creature-0001" } }
        SideQuest.Fire("LOOT_OPENED")
        sent = sentMessages()
        h.assertEq(#sent, 2, "re-opening a corpse after closing it never repeats")

        -- a hard reserve is called out as HR, not as an SR or an open roll
        WowStub.lootItems = { { link = "item:200", sourceGuid = "Creature-0003" } }
        SideQuest.Fire("LOOT_OPENED")
        sent = sentMessages()
        h.assertEq(#sent, 3, "the hard reserve is announced")
        h.assertTrue(sent[3].msg:find("^HR ") ~= nil, "as HR")

        -- importing a sheet again starts a fresh dedupe set
        SideQuest.SoftRes.Import(payload)
        WowStub.lootItems = { { link = "item:100", sourceGuid = "Creature-0001" } }
        SideQuest.Fire("LOOT_OPENED")
        sent = sentMessages()
        h.assertEq(#sent, 4, "a re-import announces again")

        -- solo (IsGroupLeader is true outside a group) there's no raid chat to post to
        SideQuest.SoftRes.ResetAnnounced()
        WowStub.SetRaid({})
        WowStub.inRaid = false
        SideQuest.Fire("LOOT_OPENED")
        sent = sentMessages()
        h.assertEq(#sent, 4, "nothing is sent outside a group")
    end)

    h.test("Loot announce: only in the sheet's raid, and not once the raid or its loot run has ended", function()
        h.resetAddon()
        local sr, loot = SideQuest.SoftRes, SideQuest.PugLoot
        sr.Import({
            v = 1, code = "LOOT0002", url = "https://x/LOOT0002", title = "Loot Test", raid = "Hyjal Summit",
            size = 20, reserves = 2, allow_double = false, locked = false, generated_at = "2026-01-01T00:00:00Z",
            items = {}, hard_reserves = { 200 }, entries = {},
        })
        local sheet = sr.ActiveSheet()
        WowStub.isGroupLeader = true
        WowStub.SetUnit("player", { name = "Leader", realm = "Of", class = "PALADIN", guid = "Player-1-0001" })
        WowStub.SetRaid({ { name = "Leader", realm = "Of", class = "PALADIN", guid = "Player-1-0001" } })
        WowStub.items = { [200] = { name = "Thorium Ore", link = "item:200", quality = 1 } }
        WowStub.lootItems = { { link = "item:200", sourceGuid = "Creature-0001" } }

        local function calls(name, kind)
            WowStub.instance = { name = name, instanceType = kind }
            WowStub.chatLog = {}
            sr.ResetAnnounced()
            SideQuest.Fire("LOOT_OPENED")
            for _, entry in ipairs(WowStub.chatLog) do
                if type(entry) == "table" and entry.msg:find("^HR ") then return true end
            end
            return false
        end

        h.assertTrue(calls("Hyjal Summit", "raid"), "in the sheet's raid")
        h.assertTrue(not calls("Blackrock Depths", "party"), "a dungeon afterwards")
        h.assertTrue(not calls("Azeroth", "none"), "mining outdoors")
        h.assertTrue(not calls("Barrow Deeps", "raid"), "another raid")

        assert(sr.EndRaid(sheet, true))
        h.assertTrue(not calls("Hyjal Summit", "raid"), "after End raid")
        assert(sr.EndRaid(sheet, false))
        h.assertTrue(calls("Hyjal Summit", "raid"), "after Reopen raid")

        assert(loot.Start("sr"))
        h.assertTrue(calls("Hyjal Summit", "raid"), "during the loot run")
        assert(loot.End())
        h.assertTrue(not calls("Hyjal Summit", "raid"), "after the loot run ended")
        assert(loot.Start("sr"))
        h.assertTrue(calls("Hyjal Summit", "raid"), "a new loot run")
    end)

    h.test("Loot announce: does nothing for a non-leader, or with no active sheet, or with the option off", function()
        h.resetAddon()
        local sheet = seedSheet()
        WowStub.instance = { name = "Hyjal Summit", instanceType = "raid" }
        WowStub.SetUnit("player", { name = "Leader", realm = "Of", class = "PALADIN", guid = "Player-1-0001" })
        WowStub.items = { [100] = { name = "Sword of Testing", link = "item:100", quality = 4 } }
        WowStub.lootItems = { { link = "item:100", sourceGuid = "Creature-0001" } }
        WowStub.chatLog = {}

        local function sentCount()
            local n = 0
            for _, entry in ipairs(WowStub.chatLog) do
                if type(entry) == "table" then n = n + 1 end
            end
            return n
        end

        -- not in a raid at all (SideQuest.IsGroupLeader() reports true for a solo player), so put the
        -- player in a raid they don't lead to exercise the non-leader path.
        WowStub.SetRaid({
            { name = "Leader", realm = "Of", class = "PALADIN", guid = "Player-1-0001" },
            { name = "Someone", realm = "Else", class = "MAGE", guid = "Player-1-0002" },
        })
        WowStub.isGroupLeader = false
        SideQuest.Fire("LOOT_OPENED")
        h.assertEq(sentCount(), 0, "a non-leader never announces")

        WowStub.lootMethod, WowStub.masterRaidIndex = 2, 1
        h.assertTrue(SideQuest.SoftRes.ConfirmAlias(sheet.code, "Sword", "Leader-Of"))
        SideQuest.Fire("LOOT_OPENED")
        h.assertEq(sentCount(), 1, "the assigned master looter announces without the crown")
        WowStub.isGroupLeader, WowStub.masterRaidIndex = true, 2
        WowStub.lootItems[1].sourceGuid = "Creature-0002"
        SideQuest.Fire("LOOT_OPENED")
        h.assertEq(sentCount(), 1, "the raid leader does not duplicate the master looter's announcement")
        WowStub.lootMethod, WowStub.masterRaidIndex, WowStub.chatLog = nil, nil, {}

        WowStub.isGroupLeader = true
        SideQuestDB.softres.active = nil
        SideQuest.Fire("LOOT_OPENED")
        h.assertEq(sentCount(), 0, "no active sheet, no announcement")

        SideQuestDB.softres.active = sheet.code
        SideQuestDB.softres.announceLoot = false
        SideQuest.Fire("LOOT_OPENED")
        h.assertEq(sentCount(), 0, "the option is off")
    end)
end
