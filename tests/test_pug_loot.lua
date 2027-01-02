return function(h)
    local SQ, P = SideQuest, SideQuest.PugLoot
    local leader = { name = "Legs", realm = "Behindhead", class = "PALADIN", guid = "Player-1-A", leader = true }
    local mage = { name = "Blue", realm = "Moon", class = "MAGE", guid = "Player-1-B" }
    local rogue = { name = "Red", realm = "Fox", class = "ROGUE", guid = "Player-1-C" }
    local hideLink = "|cff1eff00|Hitem:249428::::::::60:::::|h[Pristine Hide]|h|r"
    local function linkedItem(id, name)
        return { name = name, link = "|cffa335ee|Hitem:" .. id .. "|h[" .. name .. "]|h|r", quality = 4 }
    end
    local function setup(mode)
        h.resetAddon()
        WowStub.SetForever(true)
        WowStub.SetUnit("player", leader)
        WowStub.SetRaid({ leader, mage, rogue })
        WowStub.isGroupLeader = true
        WowStub.items = { [100] = linkedItem(100, "Token"), [101] = linkedItem(101, "Second") }
        if mode then assert(P.Start(mode)) end
    end
    local function roll(who, n, high)
        SQ.Fire("CHAT_MSG_SYSTEM", who .. " rolls " .. n .. " (1-" .. (high or 100) .. ")")
    end
    local function winner()
        local _, top = P.Results()
        return top and top.character
    end
    local function sheet(code)
        SQ.SoftRes.Import({ v = 1, code = code, title = "Test raid", locked = true, allow_double = true,
            entries = { { name = "Alias", items = { 100, 100 } }, { name = "Legs-Behindhead", items = { 100 } },
                { name = "Missing", items = { 102 } } }, hard_reserves = { 103 } })
        SideQuestDB.softres.aliases[code] = { alias = "Blue-Moon" }
    end

    h.test("PUG: the server roll, not a chat claim, counts once before the deadline", function()
        setup("open")
        assert(P.Open(100))
        SQ.Fire("CHAT_MSG_RAID", "Blue Moon rolls 100 (1-100)", "Blue Moon")
        roll("Stranger", 100)
        roll("Red Fox", 90, 99)
        roll("Red Fox", 110)
        roll("Blue Moon", 14)
        roll("Blue Moon", 100)
        roll("Red-Fox", 50)
        WowStub.Advance(30)
        roll("Legs Behindhead", 90)
        h.assertEq(winner(), "Red-Fox")
        P.Close()
        h.assertTrue(not P.Award("Blue-Moon"))
        assert(P.Award("Red-Fox"))
        h.assertTrue(not P.Award("Red-Fox"))
        h.assertEq(#SideQuestDB.pending.loot, 0)
        h.assertEq(#SideQuestDB.pending.awards, 0)
        h.assertEq(P.Run().history[1].class, "ROGUE")
        h.assertEq(P.Run().history[1].score, 50)
    end)

    local function uploaded()
        local update = SQ.SoftRes.PendingUpload()
        return update and SideQuestJSON.decode(SideQuestBase64.decode(update:sub(6)))
    end

    h.test("PUG: a run with no sheet for its raid still sends its loot to the website", function()
        setup()
        local saved = WowStub.instance
        WowStub.instance = { inInstance = true, instanceType = "raid", name = "Barrow Deeps" }
        -- The last raid's local sheet is still open, as it is after a LootReserve session.
        assert(SQ.SoftRes.Import({ v = 1, code = "local-1", title = "Hyjal", raid = "Hyjal Summit", entries = {} }))
        assert(P.Start("msos"))
        local function link(id) return "|cnIQ4:|Hitem:" .. id .. "|h[Drop " .. id .. "]|h|r" end
        WowStub.items = { [278960] = { name = "Crown of the Blackmaw", link = link(278960), quality = 4 },
            [14047] = { name = "Runecloth", link = "|cnIQ1:|Hitem:14047|h[Runecloth]|h|r", quality = 1 } }
        WowStub.lootItems = { { link = WowStub.items[14047].link, sourceGuid = "Trash" } }
        SQ.Fire("LOOT_OPENED")
        h.assertEq(#SQ.SoftRes.Sheets(), 1, "trash starts no sheet")

        WowStub.lootItems = { { link = link(278960), sourceGuid = "Boss" }, { link = link(278920), sourceGuid = "Boss" } }
        SQ.Fire("LOOT_OPENED")
        h.assertEq(#SQ.SoftRes.Sheets(), 2)
        h.assertEq(SQ.SoftRes.ActiveSheet().code, "local-1", "the open sheet stays open")
        assert(P.Open(278960))
        roll("Red Fox", 66)
        P.Close()
        assert(P.Award("Red-Fox"))

        local first = uploaded()
        h.assertEq(first.raid, "Barrow Deeps")
        h.assertTrue(first.create ~= nil and first.code:match("^%w%w%w%w%w%w%w%w$") ~= nil)
        h.assertEq(#first.loot, 2, "the award replaces its drop, and the other drop still shows")
        local crown
        for _, row in ipairs(first.loot) do if row.id == 278960 then crown = row end end
        h.assertEq(crown.kind .. " " .. crown.to .. " " .. crown.how, "award Red-Fox MS roll 66")
        SQ.Fire("SQ_READY")
        h.assertEq(#uploaded().loot, 2, "filing the run again adds nothing")

        -- The website took it. Later drops follow as loot alone, on the same sheet.
        local own = SQ.SoftRes.Sheets()[1]
        SQ.SoftRes.ReceiveSheets({ { v = 1, code = own.code, title = own.title, raid = own.raid, reserves = 1, size = 3,
            entries = {}, hard_reserves = {}, downed_bosses = {}, generated_at = "2026-12-30T00:00:00Z",
            addon = { generated_at = own.generated_at, seq = own.revision or 1, changed = false } } })
        SQ.Fire("CHAT_MSG_LOOT", "Blue Moon receives loot: " .. link(278931) .. ".")
        local later = uploaded()
        h.assertTrue(later.loot_only)
        h.assertEq(later.code, first.code)
        h.assertEq(#later.loot, 3)
        WowStub.instance, WowStub.lootItems = saved, nil
    end)

    h.test("PUG: a sheet made without the website goes to its Ledger after the raid", function()
        setup()
        local sr, saved, code = SQ.SoftRes, WowStub.instance, "local-lr-1798413753"
        local function mirror()
            sr.Mirror({ start = 1798413753, host = "Legs-Behindhead", raid = "Hyjal Summit", reserves = 2, allow_double = true,
                hard = {}, entries = { { character = "Red-Fox", items = { 278202 } } } })
        end
        local function others(host)
            for _, s in ipairs(sr.Sheets()) do if s.code == code then s.host = host end end
        end
        WowStub.instance = { inInstance = true, instanceType = "raid", name = "Hyjal Summit" }
        mirror()
        assert(P.Start("sr"))
        SQ.Fire("CHAT_MSG_LOOT", "Red Fox receives loot: |cnIQ4:|Hitem:278202|h[Dreampiercer]|h|r.")
        h.assertEq(uploaded(), nil, "nothing moves while the raid is on")
        h.assertEq(sr.ActiveSheet().code, code)

        WowStub.instance = saved
        WowStub.SetRaid({})
        others("Warren-Buffetts")
        h.assertEq(uploaded(), nil, "someone else's picks are theirs to send")
        others("Legs-Behindhead")
        local update = uploaded()
        local own = sr.ActiveSheet()
        h.assertEq(update.code, own.code)
        h.assertTrue(own.code:match("^%w%w%w%w%w%w%w%w$") ~= nil)
        h.assertEq(update.raid, "Hyjal Summit")
        h.assertEq(update.create.reserves, 2)
        h.assertEq(update.entries[1].name, "Red-Fox")
        h.assertEq(update.loot[1].to, "Red-Fox")
        h.assertEq(P.Saved().sheet, own.code, "the run follows its sheet")
        mirror()
        h.assertEq(#sr.Sheets(), 1, "a session LootReserve kept makes no second sheet")
        h.assertEq(uploaded().code, own.code, "and the code stays the same")

        -- A sheet that never saw a raid drop stays here.
        SideQuestDB.softres.loot = {}
        assert(sr.Import({ v = 1, code = "local-2", title = "In-game reserves", raid = "Hyjal Summit", entries = {} }))
        uploaded()
        h.assertEq(sr.ActiveSheet().code, "local-2")
    end)

    h.test("PUG: loot handed out before a run had a sheet is filed under its raid", function()
        setup()
        local at = WowStub.time - 3600
        local function saved(started)
            SideQuestDB.softres.sheets, SideQuestDB.softres.loot = {}, {}
            SideQuestDB.pugRuns = { ["Legs-Behindhead"] = { mode = "msos", started = started, history = {
                { id = 5760, character = "Blue-Moon", given = true, score = 0, at = at },
                { id = 278966, character = "Red-Fox", off = true, score = 80, at = at + 60 },
                { id = 278931, character = "Blue-Moon", off = false, score = 90, at = at + 120 },
            } } }
        end
        saved(WowStub.time - 8 * 86400)
        h.assertEq(uploaded(), nil, "last week's run is left alone")
        saved(at)
        local update = uploaded()
        h.assertEq(update.raid, "Barrow Deeps")
        h.assertEq(#update.loot, 3)
        h.assertEq(update.loot[1].how, "MS roll 90")
        h.assertEq(update.loot[2].how, "OS roll 80")
        h.assertEq(update.loot[3].how, "Given by the leader")
        h.assertEq(update.loot[3].at, at)
        -- A dungeon's handouts belong to no raid.
        SideQuestDB.softres.sheets, SideQuestDB.softres.loot = {}, {}
        SideQuestDB.pugRuns["Legs-Behindhead"] = { mode = "msos", started = at,
            history = { { id = 5760, character = "Blue-Moon", given = true, score = 0, at = at } } }
        h.assertEq(uploaded(), nil)
    end)

    h.test("PUG: the website's actual SQS1 export gates the winner and blocks a hard reserve", function()
        setup()
        local file = assert(io.open("tests/fixtures/softres_v1.txt", "r"))
        local text = file:read("*a"):gsub("%s+$", "")
        file:close()
        assert(SQ.SoftRes.ImportString(text))
        WowStub.items[278208] = linkedItem(278208, "Reserved")
        WowStub.items[278202] = linkedItem(278202, "Dreampiercer")
        assert(P.Start("sr"))
        h.assertTrue(not P.Open(278208))
        assert(P.Open(278202))
        roll("Legs Behindhead", 10)
        roll("Blue Moon", 100)
        h.assertEq(winner(), "Legs-Behindhead")
    end)

    h.test("PUG: the selected SQS1 sheet, alias, double reserve, hard reserve and absent reserver", function()
        setup()
        h.assertTrue(not P.Start("sr"))
        sheet("one")
        WowStub.items[102] = linkedItem(102, "Absent")
        WowStub.items[103] = linkedItem(103, "Reserved")
        assert(P.Start("sr"))
        h.assertTrue(not P.Open(103))
        h.assertTrue(not P.Open(102))
        assert(P.Open(100))
        roll("Red Fox", 100)
        roll("Legs Behindhead", 65)
        roll("Blue Moon", 2)
        roll("Blue Moon", 88)
        roll("Blue Moon", 99)
        local rows, best = P.Results()
        h.assertEq(best.character, "Blue-Moon")
        h.assertEq(best.value, 88)
        h.assertEq(rows[3].reason, "Not reserved")
        P.Cancel()
        -- The run rolls by whichever sheet is open in Reserves, except during a roll.
        sheet("two")
        h.assertEq(P.Run().sheet, "two")
        assert(P.Open(100))
        h.assertTrue(not SQ.SoftRes.SetActive("one"))
        P.Cancel()
        assert(SQ.SoftRes.SetActive("one"))
        h.assertEq(P.Run().sheet, "one")
        assert(P.Open(101))
        roll("Red Fox", 10)
        h.assertEq(winner(), "Red-Fox")
    end)

    h.test("PUG: approved party SRs gate the next roll and a local hard reserve blocks it", function()
        setup()
        WowStub.inRaid = false
        WowStub.SetUnit("party1", mage)
        WowStub.SetUnit("party2", rogue)
        local sr = SQ.SoftRes
        assert(sr.NewSheet(1))
        local active = sr.ActiveSheet()
        assert(sr.SetListening(true))
        SQ.Fire("CHAT_MSG_WHISPER", "!sr Token", "Blue Moon")
        h.assertEq(sr.requests[1].query, "Token")
        assert(sr.ChangePick(active, sr.FindItems("100")[1], sr.requests[1].player))
        assert(sr.ChangePick(active, sr.FindItems("101")[1]))
        assert(P.Start("sr"))
        h.assertTrue(not P.Open(101))
        assert(P.Open(100))
        h.assertTrue(not sr.ChangePick(active, active.items[100], "Blue-Moon", true))
        roll("Red Fox", 100)
        roll("Blue Moon", 2)
        P.Close()
        h.assertEq(winner(), "Blue-Moon")
        P.Cancel()
        assert(P.End())
        SQ.Fire("GROUP_LEFT")
        WowStub.SetUnit("party1", nil)
        WowStub.SetUnit("party2", nil)
    end)

    h.test("PUG: only unreserved drops fall back to MS then OS, DE requires zero rolls", function()
        setup()
        sheet("abc")
        assert(P.Start("sr"))
        assert(P.Open(100))
        roll("Blue Moon", 99, 99)
        P.Close()
        h.assertEq(winner(), nil)
        h.assertTrue(not P.MarkDE())
        P.Cancel()
        assert(P.Open(101))
        roll("Red Fox", 99, 99)
        h.assertEq(winner(), "Red-Fox")
        roll("Blue Moon", 1)
        P.Close()
        h.assertEq(winner(), "Blue-Moon")
        h.assertTrue(not P.MarkDE())
        assert(P.Award("Blue-Moon"))
        assert(P.Open(101))
        h.assertTrue(not P.MarkDE())
        P.Close()
        assert(P.MarkDE())
        h.assertTrue(P.Run().history[2].de)
        h.assertEq(P.Run().history[2].id, 101)
        h.assertEq(P.Run().round, nil)
    end)

    h.test("PUG: the leader can give an item to anyone or disenchant it, whatever the rolls say", function()
        setup()
        sheet("choice")
        WowStub.lootMethod, WowStub.masterRaidIndex = 2, 1
        WowStub.masterLootCandidates = { "Legs Behindhead", "Red Fox" }
        WowStub.lootItems = { { link = WowStub.items[100].link, sourceGuid = "BossA" } }
        assert(P.Start("sr"))
        assert(P.Open(100, 1))
        roll("Blue Moon", 90)
        h.assertTrue(not P.Award("Red-Fox"), "a plain award still needs the winner")
        h.assertTrue(not P.Award("Gone-Home", false, true))
        assert(P.Award("Red-Fox", true, true))
        h.assertEq(WowStub.lastGive.candidate, 2)
        h.assertEq(P.Run().round, nil)
        h.assertTrue(P.Run().history[1].given)
        h.assertTrue(WowStub.chatLog[#WowStub.chatLog].msg:find("goes to Red-Fox · leader's choice", 1, true) ~= nil)
        h.assertEq(SQ.SoftRes.LootLog()[1].detail, "Given by the leader")
        WowStub.lootMethod, WowStub.masterRaidIndex, WowStub.masterLootCandidates = nil, nil, nil
        WowStub.lootItems = {}

        assert(P.Open(100))
        roll("Blue Moon", 90)
        h.assertTrue(not P.MarkDE())
        assert(P.MarkDE(true))
        h.assertEq(SQ.SoftRes.LootLog()[1].kind, "de")
        h.assertTrue(not P.MarkDE(true), "nothing left to set aside")

        -- Neither choice may charge anyone or break the pot split.
        local before = GetCurrentRegion
        GetCurrentRegion = function() return 4 end
        setup("gold")
        assert(P.Open(100))
        SQ.Fire("CHAT_MSG_RAID", "!bid 50", "Blue Moon")
        assert(P.Award("Red-Fox", false, true))
        assert(P.Open(101))
        assert(P.MarkDE(true))
        h.assertEq(P.Run().pot, 0)
        for _, row in ipairs((P.Settlement(P.Run()))) do h.assertEq(row.spent, 0) end
        GetCurrentRegion = before
        setup("plus")
        assert(P.Open(100))
        assert(P.Award("Red-Fox", false, true))
        h.assertEq(P.Run().wins["Red-Fox"], nil)
    end)

    h.test("PUG: a reserve roll closes itself once every reserver has rolled or passed", function()
        setup()
        sheet("auto")
        assert(P.Start("sr"))
        assert(P.Open(100)) -- Blue Moon x2, Legs x1
        roll("Legs Behindhead", 65)
        roll("Red Fox", 100)
        roll("Blue Moon", 2)
        h.assertTrue(not P.Run().round.closed, "one of two rolls is still to come")
        roll("Blue Moon", 88)
        h.assertTrue(P.Run().round.closed)
        P.Cancel()
        assert(P.Open(100))
        roll("Legs Behindhead", 65)
        SQ.Fire("SQ_LR_PASS", "Blue-Moon", 999)
        h.assertTrue(not P.Run().round.closed, "that pass was for something else")
        SQ.Fire("SQ_LR_PASS", "Blue-Moon", 100)
        h.assertTrue(P.Run().round.closed)
        h.assertEq(winner(), "Legs-Behindhead")
        P.Cancel()
        assert(P.Open(100))
        SQ.Fire("SQ_LR_PASS", "Blue-Moon", 100)
        SQ.Fire("SQ_LR_PASS", "Legs-Behindhead", 100)
        h.assertTrue(P.Run().round.closed, "everyone passed")
        P.Cancel()
        WowStub.items[104] = linkedItem(104, "Open item")
        assert(P.Open(104))
        roll("Legs Behindhead", 65); roll("Red Fox", 100); roll("Blue Moon", 2)
        h.assertTrue(not P.Run().round.closed, "an open roll runs its time")
        P.Cancel()
    end)

    h.test("PUG: a win that wasn't master looted stays to hand over until it's traded", function()
        setup()
        sheet("trade")
        assert(P.Start("sr"))
        assert(P.Open(100))
        assert(P.Award("Red-Fox", false, true))
        assert(P.Open(100))
        assert(P.Award("Legs-Behindhead", false, true))
        local owed = SQ.SoftRes.Owed()
        h.assertEq(#owed, 1, "your own needs no trade")
        h.assertEq(owed[1].character, "Red-Fox")
        local real, given = SQ.NormalizeUnit, GetTradePlayerItemLink
        local with = "Blue-Moon"
        SQ.NormalizeUnit = function(unit) return unit == "NPC" and with or real(unit) end
        GetTradePlayerItemLink = function(slot) return slot == 1 and "|Hitem:100|h[Token]|h" or nil end
        GetTradeTargetItemLink = GetTradeTargetItemLink or function() end
        LE_GAME_ERR_TRADE_COMPLETE = 77
        local function trade() SQ.Fire("TRADE_ACCEPT_UPDATE", 1, 1); SQ.Fire("UI_INFO_MESSAGE", 77) end
        trade()
        h.assertEq(#SQ.SoftRes.Owed(), 1, "someone else got it")
        with = "Red-Fox"
        SQ.Fire("TRADE_SHOW")
        trade()
        h.assertEq(#SQ.SoftRes.Owed(), 0)
        SQ.NormalizeUnit, GetTradePlayerItemLink = real, given
    end)

    h.test("PUG: to the disenchanter, for marked items and unclaimed rolls, after a confirm", function()
        setup()
        sheet("shards")
        WowStub.items[103] = linkedItem(103, "Reserved")
        WowStub.items[104] = linkedItem(104, "Open item")
        WowStub.lootMethod, WowStub.masterRaidIndex = 2, 1
        WowStub.masterLootCandidates = { "Legs Behindhead", "Red Fox" }
        WowStub.lootItems = { { link = WowStub.items[103].link, sourceGuid = "BossA" }, { link = WowStub.items[104].link, sourceGuid = "BossA" } }
        assert(P.Start("sr"))
        assert(P.SetDisenchanter("Red Fox"))
        SQ.Fire("LOOT_OPENED")
        local rows = SQ.UI.quickLoot.rows
        local function click(row) row.button:GetScript("OnClick")(row.button) end
        h.assertEq(rows[1].button:GetText(), "Call HR", "hard reserved isn't for disenchant")
        local s = SQ.SoftRes.ActiveSheet()
        s.de = { [103] = true }
        SQ.Fire("SQ_PUG_CHANGED")
        h.assertEq(rows[1].button:GetText(), "Give to DE")
        WowStub.lastGive = nil
        click(rows[1])
        h.assertTrue(WowStub.lastGive == nil and rows[1].button:GetText() == "Confirm")
        WowStub.Advance(1)
        click(rows[1])
        h.assertEq(WowStub.lastGive.candidate, 2)
        h.assertEq(rows[1].button:GetText(), "Sent to DE")
        h.assertTrue(WowStub.chatLog[#WowStub.chatLog].msg:find("goes to Red-Fox · for disenchanting", 1, true) ~= nil)
        h.assertTrue(not P.SendDE("Red-Fox", 104, 2), "nobody has had the chance to roll on it")
        assert(P.Open(104, 2))
        P.Close()
        h.assertEq(rows[2].button:GetText(), "Give to DE")
        click(rows[2])
        WowStub.Advance(1)
        click(rows[2])
        h.assertEq(WowStub.lastGive.slot, 2)
        h.assertEq(P.Run().round, nil)
        h.assertEq(#SQ.SoftRes.Owed(), 0)
        SQ.Fire("LOOT_CLOSED")
        WowStub.lootMethod, WowStub.masterRaidIndex, WowStub.masterLootCandidates = nil, nil, nil
        WowStub.lootItems = {}
    end)

    h.test("PUG UI: click a player to give them the item, back out, or confirm a disenchant", function()
        setup()
        sheet("click")
        WowStub.items[103] = linkedItem(103, "Reserved")
        assert(P.Start("sr"))
        SQ.UI.Show()
        SQ.UI.ShowTab("PUG Loot")
        local board = SQ.UI.panels["PUG Loot"].board
        local function click(b) b:GetScript("OnClick")(b) end
        local function player(name)
            for _, row in ipairs(board.rows) do if row.hit:IsShown() and row.hit.character == name then return row.hit end end
        end
        assert(P.Open(100))
        roll("Blue Moon", 90)
        h.assertTrue(not board.record:IsShown())
        click(player("Red-Fox"))
        h.assertEq(board.record:GetText(), "Award")
        h.assertTrue(board.status:GetText():find("Red Fox", 1, true) ~= nil)
        click(board.cancel)
        h.assertTrue(P.Run().round ~= nil and not board.record:IsShown(), "Back keeps the roll")
        click(player("Red-Fox"))
        click(board.record)
        h.assertEq(P.Run().history[1].character, "Red-Fox")
        h.assertEq(board.rows[1][4]:GetText(), "2h 0m left", "it wasn't master looted, so it still has to be traded")
        click(board.rows[1].hit)
        h.assertEq(#SQ.SoftRes.Owed(), 1, "one click never ticks it off")
        WowStub.Advance(1)
        click(board.rows[1].hit)
        h.assertEq(#SQ.SoftRes.Owed(), 0)
        h.assertEq(board.rows[1][4]:GetText(), "Given")
        h.assertTrue(not board.rows[1].hit:IsShown(), "other history rows are not buttons")

        assert(P.Open(100))
        click(board.force)
        h.assertTrue(P.Run().round ~= nil, "one click never disenchants")
        click(board.force)
        h.assertTrue(P.Run().history[2].de)

        board.item:SetText("103")
        SQ.Fire("SQ_PUG_CHANGED")
        h.assertEq(board.open:GetText(), "Call HR")
        click(board.open)
        h.assertTrue(WowStub.chatLog[#WowStub.chatLog].msg:find("[Reserved]|h|r is hard reserved", 1, true) ~= nil)
        h.assertEq(P.Run().round, nil)
        h.assertTrue(not P.CallHardReserve(100))
        SQ.UI.main:Hide()
    end)

    h.test("PUG: a spec stays known after its two-minute refresh is due", function()
        setup("open")
        WowStub.hasInspectData = true
        WowStub.talents[-1] = { points = { 51, 0, 0 } }
        SQ.PugRoster.Scan()
        SQ.Fire("INSPECT_READY", mage.guid)
        WowStub.hasInspectData, WowStub.talents[-1] = false, nil
        h.assertEq(SQ.PugRoster.Spec("Blue-Moon"), "Arcane")
        WowStub.Advance(600)
        for _, member in ipairs(SQ.PugRoster.Members()) do
            if member.character == "Blue-Moon" then
                h.assertEq(member.spec, "Arcane")
                h.assertTrue(member.stale)
            end
        end
    end)

    h.test("PUG: a win uses up one of that player's reserves, and the last one standing is named as such", function()
        setup()
        sheet("usedup")
        local sr = SQ.SoftRes
        assert(P.Start("sr"))
        local function award(who, value)
            assert(P.Open(100))
            for _, name in ipairs({ "Blue Moon", "Legs Behindhead" }) do roll(name, name:gsub(" ", "-") == who and value or 1) end
            WowStub.Advance(60)
            P.Close()
            WowStub.chatLog = {}
            assert(P.Award(who))
            return WowStub.chatLog[1].msg
        end
        local function left()
            local out = {}
            for i, c in ipairs(sr.Claims(sr.ActiveSheet(), 100)) do out[i] = c.character .. c.count end
            return table.concat(out, ",")
        end
        h.assertEq(left(), "Alias2,Legs-Behindhead1")
        h.assertTrue(award("Blue-Moon", 90):find("won by Blue-Moon · 90", 1, true) ~= nil)
        h.assertEq(left(), "Alias1,Legs-Behindhead1", "the alias's double had two chances, one is gone")
        h.assertTrue(award("Legs-Behindhead", 80):find("won by Legs-Behindhead · 80", 1, true) ~= nil)
        h.assertEq(left(), "Alias1")
        h.assertTrue(award("Blue-Moon", 5):find("won by Blue-Moon · only reserver", 1, true) ~= nil)
        h.assertEq(left(), "")
        h.assertEq(#sr.Reservers(sr.ActiveSheet(), 100), 2, "the sheet's own record is untouched")
        assert(P.Open(100))
        h.assertTrue(P.Run().round.msos, "nobody has a claim left: open to all")
        h.assertEq(sr.Reservers(sr.ActiveSheet(), 102)[1].count, 1)
    end)

    h.test("PUG: filtered SRs still restrict rolls, lookup whispers only return the sender's picks", function()
        setup()
        sheet("lookup")
        local sr = SQ.SoftRes
        SideQuestDB.softres.groupOnly = true
        assert(sr.SetListening(true))
        SQ.Fire("CHAT_MSG_WHISPER", "!sr", "Blue Moon")
        local last = WowStub.chatLog[#WowStub.chatLog]
        h.assertEq(last.target, "Blue-Moon")
        h.assertEq(last.msg, "Your SRs: Token, Token")
        local n = #WowStub.chatLog
        SQ.Fire("CHAT_MSG_WHISPER", "!sr", "Stranger")
        SideQuestDB.softres.lookup = false
        SQ.Fire("CHAT_MSG_WHISPER", "!softres", "Blue Moon")
        h.assertEq(#WowStub.chatLog, n)
        h.assertEq(#sr.VisibleReservers(sr.ActiveSheet(), 102), 0)
        WowStub.items[102] = linkedItem(102, "Absent")
        assert(P.Start("sr"))
        h.assertTrue(not P.Open(102))
        SQ.Fire("GROUP_LEFT")
    end)

    h.test("PUG: three reserves grant three rolls, not two or four", function()
        setup()
        SQ.SoftRes.Import({ v = 1, code = "triple", title = "Raid", locked = true, allow_double = true,
            entries = { { name = "Blue-Moon", items = { 100, 100, 100 } } }, hard_reserves = {} })
        assert(P.Start("sr"))
        assert(P.Open(100))
        for _, value in ipairs({ 10, 20, 30, 40 }) do roll("Blue Moon", value) end
        local _, best = P.Results()
        h.assertEq(best.value, 30)
    end)

    h.test("PUG: the assigned master looter can lead without the crown, until reassigned", function()
        setup()
        WowStub.isGroupLeader = false
        WowStub.lootMethod, WowStub.masterRaidIndex = 2, 1
        assert(P.Start("open"))
        SQ.Fire("GROUP_ROSTER_UPDATE")
        assert(P.PostRules())
        assert(P.Open(100))
        h.assertEq(WowStub.chatLog[#WowStub.chatLog].channel, "RAID")
        WowStub.masterRaidIndex = 2
        SQ.Fire("PARTY_LOOT_METHOD_CHANGED")
        h.assertEq(P.Run(), nil)
        h.assertTrue(not P.Start("open", true))
        WowStub.masterRaidIndex, WowStub.inRaid = nil, false
        WowStub.lootMethod, WowStub.masterLootIndex = "master", 0
        assert(P.Start("open", true))
        assert(P.End())
        WowStub.lootMethod, WowStub.masterLootIndex = nil, nil
        WowStub.isGroupLeader = true
    end)

    h.test("PUG: revalidate the slot, source and candidate at the master-loot click", function()
        setup("open")
        WowStub.lootMethod, WowStub.masterRaidIndex = 2, 1
        WowStub.masterLootCandidates = { "Legs Behindhead", "Red Fox" }
        WowStub.lootItems = { {}, { link = WowStub.items[100].link, sourceGuid = "BossA" } }
        WowStub.lastGive = nil
        assert(P.Open(100, 2))
        roll("Blue Moon", 100)
        roll("Red Fox", 22)
        P.Close()
        h.assertEq(winner(), "Red-Fox")
        WowStub.lootItems[2].sourceGuid = "BossB"
        h.assertTrue(not P.Award("Red-Fox", true))
        h.assertEq(WowStub.lastGive, nil)
        WowStub.lootItems[2].sourceGuid = "BossA"
        WowStub.masterLootCandidates = { "Red Fox", "Legs Behindhead" }
        assert(P.Award("Red-Fox", true))
        h.assertEq(WowStub.lastGive.slot, 2)
        h.assertEq(WowStub.lastGive.candidate, 1)
        WowStub.lootMethod, WowStub.masterRaidIndex, WowStub.masterLootCandidates = nil, nil, nil
        WowStub.lootItems = {}
    end)

    h.test("PUG: epic loot offers setup and resumes a paused run without opening a roll", function()
        setup()
        WowStub.lootItems = { { link = hideLink } }
        local timers = {}
        WowStub.pendingTimers = timers
        SQ.Fire("LOOT_OPENED")
        WowStub.pendingTimers = nil
        h.assertTrue(not SQ.UI.quickLoot or not SQ.UI.quickLoot:IsShown())
        WowStub.lootItems = { { link = WowStub.items[100].link } }
        for _, timer in ipairs(timers) do timer.callback() end
        local f = SQ.UI.quickLoot
        h.assertTrue(f:IsShown())
        h.assertEq(f.rows[1].action, "setup")
        h.assertEq(P.Run(), nil)
        assert(P.Start("msos"))
        local saved = P.Run()
        SQ.Fire("GROUP_LEFT")
        h.assertEq(f.rows[1].action, "resume")
        f.rows[1].button:GetScript("OnClick")()
        h.assertEq(P.Run(), saved)
        h.assertEq(saved.round, nil)
        h.assertEq(f.rows[1].action, "roll")
        saved.hideDrops = true
        SQ.Fire("GROUP_LEFT")
        h.assertTrue(not f:IsShown())
        SQ.Fire("LOOT_CLOSED")
        WowStub.lootItems = {}
    end)

    h.test("PUG drop list: names the active sheet and moves a paused MS > OS run onto it", function()
        setup()
        sheet("active")
        WowStub.lootItems = { { link = WowStub.items[100].link }, { link = WowStub.items[101].link } }
        SQ.Fire("LOOT_OPENED")
        local f = SQ.UI.quickLoot
        h.assertEq(f.sheet:GetText(), "Sheet: Test raid")
        h.assertEq(f.rows[1].action, "sheet")
        h.assertTrue(f.rows[1].detail:GetText():find("Alias x2", 1, true) ~= nil)
        h.assertTrue(not f.useSheet:IsShown())
        f.rows[1].button:GetScript("OnClick")()
        h.assertEq(P.Run().mode, "sr")
        h.assertEq(P.Run().sheet, "active")
        h.assertEq(P.Run().round, nil)
        P.End()

        assert(P.Start("msos"))
        local run = P.Run()
        h.assertTrue(f.useSheet:IsShown())
        h.assertTrue(f.sheet:GetText():find("not using Test raid", 1, true) ~= nil)
        h.assertTrue(f.rows[1].detail:GetText():find("Not used", 1, true) ~= nil)
        assert(P.Open(101))
        h.assertTrue(not f.useSheet:IsShown())
        h.assertTrue(not P.UseSheet())
        roll("Red Fox", 50)
        P.Close()
        assert(P.Award("Red-Fox"))
        SQ.Fire("GROUP_LEFT")
        h.assertEq(f.rows[1].action, "resume")
        f.useSheet:GetScript("OnClick")()
        h.assertEq(P.Run(), run)
        h.assertEq(run.mode, "sr")
        h.assertEq(#run.history, 1)
        h.assertTrue(not f.useSheet:IsShown())
        assert(P.Open(100))
        roll("Red Fox", 100)
        roll("Blue Moon", 10)
        h.assertEq(winner(), "Blue-Moon")
        P.Cancel()
        P.End()

        assert(P.Start("dkp"))
        h.assertTrue(not f.useSheet:IsShown())
        h.assertTrue(not P.UseSheet())
        SQ.Fire("LOOT_CLOSED")
        WowStub.lootItems = {}
    end)

    h.test("PUG drop list: reopening the corpse picks its roll back up, and a blocked drop says what it waits for", function()
        setup("msos")
        WowStub.lootMethod, WowStub.masterRaidIndex = 2, 1
        WowStub.masterLootCandidates = { "Legs Behindhead", "Red Fox" }
        WowStub.lastGive = nil
        local token, second = WowStub.items[100].link, WowStub.items[101].link
        local boss = { { link = token, sourceGuid = "BossA" }, { link = second, sourceGuid = "BossA" } }
        local function open(items) WowStub.lootItems = items; SQ.Fire("LOOT_OPENED") end
        local function close() SQ.Fire("LOOT_CLOSED"); WowStub.lootItems = {} end
        open(boss)
        local rows = SQ.UI.quickLoot.rows
        local function click(row) row.button:GetScript("OnClick")() end
        click(rows[1])
        h.assertEq(rows[2].detail:GetText(), "After Token")
        h.assertTrue(not rows[2].button:IsShown())
        roll("Red Fox", 86)
        close()
        h.assertEq(P.Run().round.slot, nil)

        -- The same item from another corpse is a different drop.
        open({ { link = token, sourceGuid = "BossB" } })
        h.assertEq(P.Run().round.slot, nil)
        h.assertEq(rows[1].button:GetText(), "See roll")
        h.assertTrue(rows[1].detail:GetText():find("^Leading: Red Fox") ~= nil)
        close()
        open({ { link = second, sourceGuid = "BossB" } })
        h.assertEq(rows[1].button:GetText() .. ": " .. rows[1].detail:GetText(), "See roll: Rolling Token")
        click(rows[1])
        h.assertTrue(SQ.UI.panels["PUG Loot"].board:IsVisible(), "it opens the roll that's in the way")
        close()

        -- The slots can move, and the links can arrive after the window does.
        WowStub.pendingTimers = {}
        open({ { sourceGuid = "BossA" }, { sourceGuid = "BossA" } })
        local timers = WowStub.pendingTimers
        WowStub.pendingTimers = nil
        h.assertEq(P.Run().round.slot, nil)
        WowStub.lootItems = { boss[2], boss[1] }
        for _, timer in ipairs(timers) do timer.callback() end
        h.assertEq(P.Run().round.slot, 2)
        h.assertEq(rows[2].button:GetText(), "Stop roll")
        click(rows[2])
        h.assertEq(rows[1].detail:GetText(), "After Token")
        h.assertEq(rows[2].button:GetText(), "Give")
        click(rows[2])
        WowStub.Advance(1)
        click(rows[2])
        h.assertEq(WowStub.lastGive.slot, 2)
        h.assertEq(P.Run().round, nil)
        h.assertEq(rows[1].button:GetText(), "Start roll")
        close()
        SQ.UI.main:Hide()
        WowStub.lootMethod, WowStub.masterRaidIndex, WowStub.masterLootCandidates = nil, nil, nil
    end)

    h.test("PUG drop list: give a drop to anyone, or to a player from its rolls, only after confirming", function()
        setup("msos")
        WowStub.lootMethod, WowStub.masterRaidIndex = 2, 1
        WowStub.masterLootCandidates = { "Legs Behindhead", "Red Fox" }
        WowStub.lootItems = { { link = WowStub.items[100].link, sourceGuid = "BossA" }, { link = WowStub.items[101].link, sourceGuid = "BossA" } }
        WowStub.lastGive = nil
        SQ.Fire("LOOT_OPENED")
        local rows = SQ.UI.quickLoot.rows
        local function click(b) b:GetScript("OnClick")(b) end
        local function state(row) return row.button:GetText() .. "|" .. row.assign:GetText() .. "|" .. row.detail:GetText() end
        click(rows[1].assign)
        h.assertTrue(not WowStub.PickMenu("Blue Moon"), "the game won't give it to them")
        assert(WowStub.PickMenu("Red Fox"))
        h.assertEq(state(rows[1]), "Confirm|Cancel|Give to Red Fox?")
        click(rows[1].assign)
        h.assertEq(rows[1].button:GetText(), "Start roll")
        click(rows[1].assign)
        assert(WowStub.PickMenu("Red Fox"))
        click(rows[1].button)
        h.assertEq(WowStub.lastGive, nil, "the same click can't pick and confirm")
        WowStub.Advance(1)
        click(rows[1].button)
        h.assertEq(WowStub.lastGive.slot .. ":" .. WowStub.lastGive.candidate, "1:2")
        h.assertTrue(WowStub.chatLog[#WowStub.chatLog].msg:find("goes to Red-Fox · leader's choice", 1, true) ~= nil)
        h.assertEq(P.Run().history[1].character, "Red-Fox")
        h.assertEq(#SQ.SoftRes.Owed(), 0, "it's already in their bags")
        h.assertEq(rows[1].button:GetText(), "Awarded")

        click(rows[2].button)
        for i, who in ipairs({ "Legs Behindhead", "Blue Moon", "Red Fox" }) do roll(who, 90 - i * 10) end
        h.assertEq(rows[2].rolls[1].name:GetText() .. rows[2].rolls[1].score:GetText(), "Legs Behindhead80")
        h.assertEq(rows[2].rolls[3].name:GetText(), "Blue Moon")
        click(rows[2].rolls[3])
        h.assertEq(rows[2].button:GetText(), "Stop roll", "the game won't give it to them")
        click(rows[2].rolls[2])
        h.assertEq(state(rows[2]), "Confirm|Cancel|Give to Red Fox?")
        WowStub.Advance(1)
        click(rows[2].button)
        h.assertEq(WowStub.lastGive.slot .. ":" .. WowStub.lastGive.candidate, "2:2")
        h.assertEq(P.Run().round, nil)

        -- Without master loot there's nothing to hand out from here.
        WowStub.lootMethod = 3
        SQ.Fire("LOOT_CLOSED")
        SQ.Fire("LOOT_OPENED")
        h.assertTrue(not rows[1].assign:IsShown())
        SQ.Fire("LOOT_CLOSED")
        WowStub.lootItems = {}
        WowStub.lootMethod, WowStub.masterRaidIndex, WowStub.masterLootCandidates = nil, nil, nil
    end)

    h.test("PUG drop list: pick a specific copy, reject stale transfers and only give the winner", function()
        setup("msos")
        WowStub.lootMethod, WowStub.masterRaidIndex = 2, 1
        WowStub.masterLootCandidates = { "Legs Behindhead", "Red Fox" }
        WowStub.lootItems = { {}, { link = WowStub.items[100].link, sourceGuid = "BossA" },
            { link = WowStub.items[100].link, sourceGuid = "BossB" } }
        WowStub.lastGive = nil
        local oldAlt, oldShift = _G.IsAltKeyDown, _G.IsShiftKeyDown
        local shift = false
        _G.IsAltKeyDown = function() return true end
        _G.IsShiftKeyDown = function() return shift end
        SQ.Fire("LOOT_OPENED")
        local f = SQ.UI.quickLoot
        local a, b = f.rows[1], f.rows[2]
        b:GetScript("OnClick")(b, "LeftButton")
        h.assertEq(P.Run().round.slot, 3)
        roll("Red Fox", 86)
        shift = true
        b:GetScript("OnClick")(b, "LeftButton")
        h.assertEq(WowStub.lastGive, nil)
        b.button:GetScript("OnClick")()
        a:GetScript("OnClick")(a, "LeftButton")
        h.assertEq(WowStub.lastGive, nil)
        WowStub.lootItems[3].sourceGuid = "Another"
        b:GetScript("OnClick")(b, "LeftButton")
        h.assertEq(WowStub.lastGive, nil)
        WowStub.lootItems[3].sourceGuid = "BossB"
        b:GetScript("OnClick")(b, "LeftButton")
        b:GetScript("OnClick")(b, "LeftButton")
        h.assertEq(WowStub.lastGive, nil, "a double click is still one click")
        h.assertEq(b.button:GetText() .. ": " .. b.detail:GetText(), "Confirm: Give to Red Fox?")
        WowStub.Advance(1)
        b:GetScript("OnClick")(b, "LeftButton")
        _G.IsAltKeyDown, _G.IsShiftKeyDown = oldAlt, oldShift
        h.assertEq(WowStub.lastGive.slot, 3)
        h.assertEq(WowStub.lastGive.candidate, 2)
        h.assertEq(P.Run().history[1].character, "Red-Fox")
        h.assertEq(b.action, nil)
        SQ.Fire("LOOT_CLOSED")
        h.assertTrue(not f:IsShown())
        WowStub.lootMethod, WowStub.masterRaidIndex, WowStub.masterLootCandidates = nil, nil, nil
        WowStub.lootItems = {}
    end)

    h.test("PUG drop list: a drop with one reserver can be given without a roll, after a confirm", function()
        setup()
        SQ.SoftRes.Import({ v = 1, code = "single", title = "Test raid", allow_double = true, hard_reserves = {},
            entries = { { name = "Blue-Moon", items = { 100 } }, { name = "Red-Fox", items = { 101 } },
                { name = "Legs-Behindhead", items = { 101 } } } })
        WowStub.lootMethod, WowStub.masterRaidIndex = 2, 1
        WowStub.masterLootCandidates = { "Legs Behindhead", "Blue Moon", "Red Fox" }
        WowStub.lootItems = { { link = WowStub.items[100].link, sourceGuid = "BossA" }, { link = WowStub.items[101].link, sourceGuid = "BossA" },
            { link = WowStub.items[100].link, sourceGuid = "BossA" } }
        WowStub.lastGive = nil
        assert(P.Start("sr"))
        SQ.Fire("LOOT_OPENED")
        local rows = SQ.UI.quickLoot.rows
        local function click(row) row.button:GetScript("OnClick")(row.button) end
        h.assertEq(rows[1].button:GetText() .. ": " .. rows[1].detail:GetText(), "Give: Only reserver: Blue Moon")
        h.assertEq(rows[2].action, "roll", "two reservers still roll")
        click(rows[1])
        click(rows[1])
        h.assertEq(WowStub.lastGive, nil)
        h.assertEq(rows[1].button:GetText() .. ": " .. rows[1].detail:GetText(), "Confirm: Give to Blue Moon?")
        h.assertEq(rows[3].button:GetText(), "Give", "only the drop you clicked")
        WowStub.Advance(1)
        click(rows[3])
        h.assertEq(WowStub.lastGive, nil, "another drop starts its own question")
        h.assertEq(rows[1].button:GetText(), "Give")
        click(rows[1])
        WowStub.Advance(1)
        WowStub.chatLog = {}
        click(rows[1])
        h.assertEq(WowStub.lastGive.slot .. ":" .. WowStub.lastGive.candidate, "1:2")
        h.assertEq(#WowStub.chatLog, 1, "no roll was called")
        h.assertTrue(WowStub.chatLog[1].msg:find("won by Blue-Moon · only reserver", 1, true) ~= nil)
        h.assertEq(P.Run().history[1].character, "Blue-Moon")
        h.assertEq(SQ.SoftRes.LootLog()[1].character, "Blue-Moon")
        h.assertEq(rows[1].button:GetText(), "Awarded")
        h.assertEq(rows[3].action, "roll", "their reserve is used, so the second copy is open to all")

        WowStub.lastGive = nil
        h.assertTrue(not P.GiveReserver("Blue-Moon", 100, 3))
        h.assertTrue(not P.GiveReserver("Red-Fox", 101, 2))
        h.assertEq(WowStub.lastGive, nil)
        -- Out of range, or not on master loot: nothing to give with, so it rolls like before.
        SQ.SoftRes.Import({ v = 1, code = "single", title = "Test raid", allow_double = true, hard_reserves = {},
            entries = { { name = "Red-Fox", items = { 101 } } } }, SQ.SoftRes.ActiveSheet())
        h.assertEq(rows[2].action, "give")
        WowStub.masterLootCandidates = { "Legs Behindhead", "Blue Moon" }
        SQ.Fire("SQ_PUG_CHANGED")
        h.assertEq(rows[2].action, "roll")
        WowStub.masterLootCandidates = { "Legs Behindhead", "Blue Moon", "Red Fox" }
        SQ.Fire("SQ_PUG_CHANGED")
        local alt = _G.IsAltKeyDown
        _G.IsAltKeyDown = function() return true end
        rows[2]:GetScript("OnClick")(rows[2], "LeftButton")
        _G.IsAltKeyDown = alt
        h.assertEq(P.Run().round.id, 101, "Alt-click rolls it anyway")
        P.Cancel()
        SQ.Fire("LOOT_CLOSED")
        WowStub.lootMethod, WowStub.masterRaidIndex, WowStub.masterLootCandidates = nil, nil, nil
        WowStub.lootItems = {}
    end)

    h.test("PUG UI: Give & record asks first, and choosing someone else asks again", function()
        setup()
        WowStub.lootMethod, WowStub.masterRaidIndex = 2, 1
        WowStub.masterLootCandidates = { "Legs Behindhead", "Blue Moon", "Red Fox" }
        WowStub.lootItems = { { link = WowStub.items[100].link, sourceGuid = "BossA" } }
        WowStub.inCombat, WowStub.lastGive = false, nil
        SQ.UI.main = nil
        SQ.UI.Show()
        SQ.UI.main.pageButtons["PUG Loot"]:GetScript("OnClick")()
        local board = SQ.UI.panels["PUG Loot"].board
        local function click(btn) btn:GetScript("OnClick")(btn) end
        assert(P.Start("msos"))
        assert(P.Open(100, 1))
        roll("Blue Moon", 83)
        P.Close()
        click(board.give)
        h.assertEq(board.give:GetText(), "Confirm give")
        h.assertTrue(board.reason:GetText():find("Blue Moon", 1, true) ~= nil)
        for _, row in ipairs(board.rows) do if row.hit.character == "Red-Fox" then click(row.hit) end end
        h.assertEq(board.give:GetText(), "Give & record")
        WowStub.Advance(1)
        click(board.give)
        h.assertEq(WowStub.lastGive, nil)
        WowStub.Advance(1)
        click(board.give)
        h.assertEq(WowStub.lastGive.candidate, 3)
        h.assertEq(P.Run().history[1].character, "Red-Fox")
        SQ.UI.main:Hide()
        WowStub.lootMethod, WowStub.masterRaidIndex, WowStub.masterLootCandidates = nil, nil, nil
        WowStub.lootItems = {}
        h.resetAddon()
    end)

    h.test("PUG drop list: no rolls for HR, show doubled SR, mark only an unclaimed item for DE", function()
        setup()
        sheet("popup")
        WowStub.lootItems = { { link = linkedItem(103, "Held").link }, { link = WowStub.items[100].link },
            { link = WowStub.items[101].link } }
        assert(P.Start("sr"))
        SQ.Fire("LOOT_OPENED")
        local f = SQ.UI.quickLoot
        h.assertEq(f.rows[1].name:GetText(), "Held")
        h.assertTrue(f.rows[2].detail:GetText():find("Alias x2", 1, true) ~= nil)
        f.rows[1].button:GetScript("OnClick")()
        h.assertEq(P.Run().round, nil)
        local row = f.rows[3]
        local alt, shift, ctrl = _G.IsAltKeyDown, _G.IsShiftKeyDown, _G.IsControlKeyDown
        _G.IsAltKeyDown = function() return false end
        _G.IsShiftKeyDown = function() return true end
        _G.IsControlKeyDown = function() return true end
        row:GetScript("OnClick")(row, "LeftButton")
        h.assertEq(#P.Run().history, 0)
        row.button:GetScript("OnClick")()
        P.Close()
        row:GetScript("OnClick")(row, "LeftButton")
        _G.IsAltKeyDown, _G.IsShiftKeyDown, _G.IsControlKeyDown = alt, shift, ctrl
        h.assertTrue(P.Run().history[1].de)
        h.assertEq(P.Run().history[1].id, 101)
        h.assertEq(row.action, nil)
        row:GetScript("OnClick")(row, "RightButton")
        SQ.Fire("SQ_PUG_CHANGED")
        h.assertTrue(not f:IsShown())
        SQ.Fire("LOOT_CLOSED")
        WowStub.lootItems = {}
        SQ.Fire("LOOT_OPENED")
        h.assertTrue(not f:IsShown())
        SQ.Fire("LOOT_CLOSED")
    end)

    h.test("PUG: MS > OS ignores previous wins and breaks off-spec ties with a fresh /roll", function()
        setup("msos")
        assert(P.Open(100))
        roll("Blue Moon", 1)
        roll("Red Fox", 99, 99)
        P.Close()
        assert(P.Award("Blue-Moon"))
        assert(P.Open(101))
        roll("Blue Moon", 93)
        roll("Red Fox", 92)
        P.Close()
        assert(P.Award("Blue-Moon"))
        h.assertEq(P.Run().wins["Blue-Moon"], nil)
        assert(P.Open(100))
        roll("Blue Moon", 90, 99)
        roll("Red Fox", 90, 99)
        P.Close()
        assert(P.Runoff())
        roll("Red Fox", 55)
        roll("Blue Moon", 42)
        P.Close()
        assert(P.Award("Red-Fox"))
        h.assertTrue(P.Run().history[3].off)
    end)

    h.test("PUG: each method posts its own rules only on request and respects party and leadership changes", function()
        local before = GetCurrentRegion
        GetCurrentRegion = function() return 4 end
        for _, method in ipairs(P.modes) do
            setup()
            if method[1] == "sr" then
                sheet("RULES1")
                SQ.SoftRes.ActiveSheet().url = "https://sidequest-guild.com/softres/sheet/?id=RULES1ab"
            end
            WowStub.chatLog = {}
            assert(P.Start(method[1]))
            h.assertEq(#WowStub.chatLog, 0)
            assert(P.PostRules())
            local sent = WowStub.chatLog[1]
            h.assertEq(sent.channel, "RAID")
            h.assertTrue(sent.msg:find(method[2], 1, true) and #sent.msg <= 255)
            if method[1] == "msos" then h.assertTrue(sent.msg:find("/roll 99", 1, true)) end
            if method[1] == "sr" then h.assertEq(sent.msg:match("Reserves: (%S+)$"), "https://sidequest-guild.com/softres/sheet/?id=RULES1ab") end
            if method[1] == "sales" then h.assertTrue(not sent.msg:find("!bid", 1, true)) end
            assert(P.End())
        end
        GetCurrentRegion = before
        setup("open")
        WowStub.inRaid = false
        assert(P.PostRules())
        h.assertEq(WowStub.chatLog[#WowStub.chatLog].channel, "PARTY")
        WowStub.isGroupLeader = false
        local n = #WowStub.chatLog
        h.assertTrue(not P.PostRules())
        h.assertEq(#WowStub.chatLog, n)
    end)

    h.test("PUG: AH Split excludes pending receipts and honors the starting roster after disband", function()
        setup("sales")
        h.assertTrue(not P.Open(100))
        WowStub.items[101].bindType = 1
        h.assertTrue(not P.SaveSale(101, "ah", "10g"))
        h.assertTrue(not P.SaveSale(100, "ah", "-10g"))
        h.assertTrue(not P.SaveSale(100, "ah", "1g2g"))
        assert(P.SaveSale(100, "ah", "12g2c"))
        assert(P.SaveSale(101, "de", ""))
        local run = P.Run()
        local pending = run.sales[2]
        local total, count = P.SaleTotal(run)
        h.assertEq(total, 120002)
        h.assertEq(count, 1)
        WowStub.SetRaid({ leader })
        assert(P.End())
        WowStub.SetRaid({})
        assert(P.SaveSale(101, "de", "1.25", pending))
        h.assertTrue(not P.SaveSale(101, "de", "17g", pending))
        local rows, share, extra = P.Settlement(run)
        h.assertEq(#rows, 3)
        h.assertEq(share, 44167)
        h.assertEq(extra, 1)
        h.assertEq(rows[2].spent, 0)
        P.RemoveSale(run.sales[1])
        h.assertEq(P.SaleTotal(run), 12500)
    end)

    h.test("PUG UI: post rules, add pending DE, settle it from Last run, and show only payout controls", function()
        setup()
        WowStub.inCombat = false
        SQ.UI.main = nil
        SQ.UI.Show()
        SQ.UI.ShowTab("PUG Loot")
        local panel = SQ.UI.panels["PUG Loot"]
        local f = panel.sales
        local function click(b) b:GetScript("OnClick")(b) end
        click(panel.setup.choices.sales)
        click(panel.post)
        h.assertTrue(WowStub.chatLog[#WowStub.chatLog].msg:find("AH Split", 1, true))
        WowStub.modifier = "CHATLINK"
        ChatFrameUtil.InsertLink("item:100")
        WowStub.modifier = nil
        f.de:SetChecked(true)
        click(f.save)
        h.assertEq(f.rows[1].net:GetText(), "Pending")
        click(panel.finish); click(panel.finish)
        WowStub.SetRaid({})
        WowStub.PugTab("roll")
        click(f.rows[1].edit)
        f.net:SetText("30g")
        click(f.save)
        h.assertEq(P.Saved().sales[1].kind, "de")
        WowStub.PugTab("pot")
        h.assertTrue(panel.board:IsShown() and not panel.board.open:IsShown() and not panel.post:IsShown())
        h.assertTrue(panel.board.status:GetText():find("10g 0s 0c each", 1, true) ~= nil)
        WowStub.PugTab("roll")
        click(f.rows[1].remove); click(f.rows[1].remove)
        h.assertEq(P.SaleTotal(P.Saved()), 0)
        SQ.UI.main:Hide()
    end)

    h.test("PUG: main wins take +1, off spec never beats main or accrues +1", function()
        setup("plus")
        assert(P.Open(100))
        roll("Blue Moon", 45)
        roll("Red Fox", 98, 99)
        P.Close()
        assert(P.Award("Blue-Moon"))
        assert(P.Open(100))
        roll("Blue Moon", 100)
        roll("Red Fox", 1)
        h.assertEq(winner(), "Red-Fox")
        P.Cancel()
        assert(P.Open(101))
        roll("Red Fox", 90, 99)
        P.Close()
        assert(P.Award("Red-Fox"))
        h.assertEq(P.Run().wins["Red-Fox"], nil)
        assert(P.End())
        assert(P.Start("plus"))
        h.assertEq(P.Run().wins["Blue-Moon"], nil)
    end)

    h.test("PUG: boosts break base-roll order; only tied players roll again, no second bonus", function()
        setup("boost")
        assert(P.SetPoints("Red Fox", 20))
        assert(P.Open(100))
        h.assertTrue(not P.SetPoints("Blue Moon", 10))
        roll("Red Fox", 70)
        roll("Blue Moon", 90)
        P.Close()
        h.assertEq(winner(), nil)
        h.assertTrue(not P.Award("Red-Fox"))
        assert(P.Runoff())
        roll("Legs Behindhead", 100)
        roll("Red Fox", 74)
        roll("Blue Moon", 72)
        P.Close()
        assert(P.Award("Red-Fox"))
        h.assertEq(P.Run().points["Red-Fox"], 10)
        h.assertEq(P.Run().history[1].score, 90)
        h.assertEq(P.Run().history[1].runoff, 74)
    end)

    h.test("PUG: priority beats wish rank; unmatched listed items never silently open", function()
        setup("prio")
        h.assertTrue(not P.Open(100))
        assert(P.Import('{"wishlists":{"100":["Blue Moon|1|2|0","Red Fox|2|1|0"],"101":["Missing|1|1|0"]}}'))
        h.assertTrue(not P.Open(101))
        assert(P.Open(100))
        roll("Legs Behindhead", 100)
        roll("Blue Moon", 95)
        roll("Red Fox", 20)
        h.assertEq(winner(), "Red-Fox")
    end)

    h.test("PUG: bound point bids to sender and balance; debit tied bid, not runoff score", function()
        setup("dkp")
        assert(P.Open(100))
        SQ.Fire("CHAT_MSG_RAID", "!bid 120", "Legs Behindhead")
        SQ.Fire("CHAT_MSG_RAID", "!bid 92", "Stranger")
        SQ.Fire("CHAT_MSG_RAID", "!bid 80", "Blue Moon")
        SQ.Fire("CHAT_MSG_RAID", "!bid 78", "Blue Moon")
        SQ.Fire("CHAT_MSG_RAID", "!bid 80", "Red Fox")
        P.Close()
        assert(P.Runoff())
        roll("Blue Moon", 12)
        P.Close()
        assert(P.Award("Blue-Moon"))
        h.assertEq(P.Run().points["Blue-Moon"], 20)
        assert(P.Open(100))
        SQ.Fire("CHAT_MSG_RAID", "!bid 21", "Blue Moon")
        h.assertEq(winner(), nil)
    end)

    h.test("PUG: gold bidding fails closed in NA, EU and unknown regions; pot survives end", function()
        setup()
        local before = GetCurrentRegion
        for _, region in ipairs({ 1, 3, 0 }) do
            GetCurrentRegion = function() return region end
            h.assertTrue(not P.Start("gold"))
        end
        GetCurrentRegion = function() return 4 end
        assert(P.Start("gold"))
        assert(P.Open(100))
        SQ.Fire("CHAT_MSG_RAID_LEADER", "!bid 150", "Legs Behindhead")
        P.Close()
        assert(P.Award("Legs-Behindhead"))
        assert(P.Open(101))
        SQ.Fire("CHAT_MSG_RAID", "!bid 1", "Red Fox")
        P.Close()
        assert(P.Award("Red-Fox"))
        WowStub.SetRaid({ leader, mage, { name = "New", realm = "Guy", guid = "Player-1-D", class = "MAGE" } })
        assert(P.End())
        GetCurrentRegion = before
        WowStub.SetRaid({})
        h.assertEq(P.Saved().pot, 151)
        local rows, share, remainder = P.Settlement(P.Saved())
        h.assertEq(share, 503333)
        h.assertEq(remainder, 1)
        h.assertEq(rows[4].character, "Red-Fox")
        h.assertEq(rows[4].cut, 0)
        h.assertEq(rows[4].spent, 1)
    end)

    h.test("PUG: leadership changes, disappearing winner, paused rules and SQL conflicts", function()
        setup()
        WowStub.isGroupLeader = false
        h.assertTrue(not P.Start("open"))
        WowStub.isGroupLeader = true
        SQ.Loot.activeBid = { id = "sql" }
        h.assertTrue(not P.Start("open"))
        SQ.Loot.activeBid = nil
        assert(P.Start("open"))
        assert(P.Open(100))
        roll("Red Fox", 67)
        P.Close()
        WowStub.isGroupLeader = false
        h.assertTrue(not P.Award("Red-Fox"))
        WowStub.isGroupLeader = true
        WowStub.SetRaid({ leader, mage })
        h.assertTrue(not P.Award("Red-Fox"))
        SQ.Fire("GROUP_LEFT")
        h.assertEq(P.Run(), nil)
        assert(P.Start(nil, true))
        h.assertEq(P.Run().round, nil)
        SQ.Loot.activeBid = { id = "sql" }
        SQ.Fire("SQ_BID_CHANGED")
        h.assertEq(P.Run(), nil)
        SQ.Loot.activeBid = nil
    end)

    local function rollBoard()
        setup("msos")
        WowStub.inCombat = false
        SQ.UI.main = nil
        SQ.UI.Show()
        SQ.UI.ShowTab("PUG Loot")
        local panel = SQ.UI.panels["PUG Loot"]
        return panel.board, panel
    end

    local function endBoard()
        P.Cancel()
        assert(P.End())
        SQ.UI.main:Hide()
        h.resetAddon()
    end

    h.test("PUG UI: early and late rolls stay separate until added, with MS ahead of OS", function()
        local board = rollBoard()
        SQ.Fire("CHAT_MSG_RAID", "Legs Behindhead rolls 100 (1-100)", "Legs Behindhead")
        roll("Stranger", 100)
        roll("Legs Behindhead", 100)
        WowStub.Advance(1)
        roll("Blue Moon", 98, 99)
        WowStub.Advance(10)
        assert(P.Open(100))
        h.assertEq(winner(), nil)
        local first = board.pending[1]
        h.assertEq(first.timing:GetText(), "10s early")
        h.assertEq(first.value:GetText(), "98/99")
        h.assertEq(first.name:GetText(), "Blue Moon")
        h.assertEq(#P.Run().round.outside, 1)
        local prior = first.roll
        first.add:GetScript("OnClick")()
        h.assertEq(winner(), "Blue-Moon")
        h.assertTrue(not P.AddRoll(prior))
        h.assertTrue(not first:IsShown())
        P.Close()
        WowStub.Advance(10)
        roll("Red Fox", 2)
        h.assertEq(winner(), "Blue-Moon")
        h.assertEq(first.timing:GetText(), "10s late")
        h.assertEq(first.name:GetText(), "Red Fox")
        WowStub.Advance(1)
        roll("Legs Behindhead", 100)
        h.assertEq(#P.Run().round.outside, 1)
        first.add:GetScript("OnClick")()
        h.assertEq(winner(), "Red-Fox")
        h.assertTrue(not P.Award("Blue-Moon"))
        assert(P.Award("Red-Fox"))
        endBoard()
    end)

    h.test("PUG: timeout, SR caps and stale review clicks cannot grant extra rolls", function()
        setup()
        sheet("grace")
        assert(P.Start("sr"))
        roll("Red Fox", 100)
        roll("Blue Moon", 24, 99)
        roll("Blue Moon", 32)
        roll("Blue Moon", 100)
        assert(P.Open(100))
        local round = P.Run().round
        h.assertEq(#round.outside, 2)
        local excess = round.outside[2]
        roll("Blue Moon", 12)
        h.assertTrue(not P.AddRoll(excess))
        assert(P.AddRoll(round.outside[1]))
        h.assertEq(round.rolls["Blue-Moon"].value, 32)
        WowStub.Advance(30)
        roll("Blue Moon", 99)
        roll("Red Fox", 100)
        roll("Legs Behindhead", 48)
        h.assertEq(#round.outside, 1)
        local late = round.outside[1]
        h.assertEq(late.timing, "0s late")
        h.assertEq(winner(), "Blue-Moon")
        P.Cancel()
        assert(P.Open(101))
        h.assertTrue(not P.AddRoll(late))
        h.assertEq(winner(), nil)
    end)

    h.test("PUG: review rechecks the roster and cannot carry scores into a runoff", function()
        setup("open")
        assert(P.Open(100))
        roll("Blue Moon", 72)
        roll("Red Fox", 72)
        P.Close()
        roll("Legs Behindhead", 99)
        local old = P.Run().round.outside[1]
        WowStub.SetRaid({ mage, rogue })
        h.assertTrue(not P.AddRoll(old))
        WowStub.SetRaid({ leader, mage, rogue })
        assert(P.Runoff())
        h.assertTrue(not P.AddRoll(old))
        P.Close()
        roll("Legs Behindhead", 100)
        roll("Blue Moon", 22)
        h.assertEq(#P.Run().round.outside, 1)
        assert(P.AddRoll(P.Run().round.outside[1]))
        h.assertEq(winner(), "Blue-Moon")
    end)

    h.test("PUG UI: start warns the raid, repeat preserves deadline and Stop keeps the winner", function()
        local board = rollBoard()
        local function click(b) b:GetScript("OnClick")(b) end
        click(SQ.UI.panels["PUG Loot"].rules.timer)
        board.item:SetText("100")
        click(board.open)
        local first = WowStub.chatLog[#WowStub.chatLog]
        h.assertEq(first.channel, "RAID_WARNING")
        h.assertTrue(first.msg:find("/roll 99", 1, true) and first.msg:find("(45s)", 1, true))
        roll("Blue Moon", 71)
        WowStub.Advance(11)
        click(board.warn)
        h.assertTrue(WowStub.chatLog[#WowStub.chatLog].msg:find("(34s)", 1, true))
        click(board.close)
        h.assertEq(winner(), "Blue-Moon")
        h.assertEq(WowStub.chatLog[#WowStub.chatLog].channel, "RAID")
        h.assertTrue(not P.Warn())
        click(board.record)
        click(SQ.UI.panels["PUG Loot"].options.channel)
        assert(P.Open(101))
        h.assertEq(WowStub.chatLog[#WowStub.chatLog].channel, "RAID")
        endBoard()
    end)

    h.test("PUG: only the current roll counts down, even with the window closed", function()
        setup("open")
        WowStub.inRaid = false
        local function start(id)
            WowStub.pendingTimers = {}
            assert(P.Open(id))
            local calls = {}
            for _, timer in ipairs(WowStub.pendingTimers) do calls[timer.delay] = timer.callback end
            WowStub.pendingTimers = nil
            return calls
        end
        local ok, err = pcall(function()
            local stale = start(100)[25]
            P.Cancel()
            local calls = start(101)
            h.assertEq(WowStub.chatLog[#WowStub.chatLog].channel, "PARTY")
            local n = #WowStub.chatLog
            WowStub.Advance(25)
            stale()
            h.assertEq(#WowStub.chatLog, n)
            for remaining = 5, 1, -1 do
                calls[30 - remaining]()
                h.assertEq(WowStub.chatLog[#WowStub.chatLog].msg, remaining .. "s to roll")
                WowStub.Advance(1)
            end
            calls[30]()
            h.assertTrue(P.Run().round.closed)
            h.assertEq(#WowStub.chatLog, n + 6)
            P.Cancel()
            P.Run().quietCountdown = true
            calls = start(100)
            h.assertEq(calls[25], nil)
            WowStub.Advance(30)
            calls[30]()
            h.assertTrue(P.Run().round.closed)
        end)
        WowStub.pendingTimers = nil
        assert(ok, err)
    end)

    h.test("PUG: every second is called when timers run late and the roll starts at the end of a server second", function()
        setup("open")
        WowStub.inRaid = false
        local clock, server = WowStub.time + 0.97, GetServerTime
        GetServerTime = function() return math.floor(WowStub.time) end
        WowStub.time, WowStub.pendingTimers = clock, {}
        local ok, err = pcall(function()
            assert(P.Open(100))
            local timers = WowStub.pendingTimers
            WowStub.pendingTimers = nil
            table.sort(timers, function(a, b) return a.delay < b.delay end)
            WowStub.chatLog = {}
            for _, timer in ipairs(timers) do
                WowStub.time = clock + timer.delay + 0.06
                timer.callback()
            end
            local said = {}
            for i = 1, 5 do said[i] = WowStub.chatLog[i].msg end
            h.assertEq(table.concat(said, ","), "5s to roll,4s to roll,3s to roll,2s to roll,1s to roll")
            h.assertTrue(P.Run().round.closed, "and it closes by itself")
        end)
        GetServerTime, WowStub.pendingTimers, WowStub.time = server, nil, math.floor(clock)
        assert(ok, err)
    end)

    h.test("PUG: Shift-clicking a drop never opens the game's chat box", function()
        setup("open")
        WowStub.lootItems = { { link = WowStub.items[100].link, sourceGuid = "BossA" } }
        SQ.Fire("LOOT_OPENED")
        local row = SQ.UI.quickLoot.rows[1]
        WowStub.chatBox, WowStub.modifier = nil, "CHATLINK"
        row:GetScript("OnClick")(row, "LeftButton")
        h.assertEq(WowStub.chatBox, nil, "opening it from an addon breaks it")
        WowStub.activeChat = CreateFrame("EditBox")
        row:GetScript("OnClick")(row, "LeftButton")
        h.assertEq(WowStub.activeChat:GetText(), WowStub.items[100].link)
        WowStub.activeChat, WowStub.modifier, WowStub.lootItems = nil, nil, {}
        SQ.Fire("LOOT_CLOSED")
    end)

    h.test("PUG UI: an icon ID or plain item string never goes to chat; corrected ID links the item", function()
        local board, panel = rollBoard()
        local before = #WowStub.chatLog
        board.item:SetText("3586020")
        board.open:GetScript("OnClick")()
        h.assertTrue(panel.error:GetText():find("IconID", 1, true))
        h.assertEq(board.item:GetText(), "3586020")
        WowStub.items[249428] = { name = "Pristine Hide", link = "item:249428" }
        board.item:SetText("249428")
        board.open:GetScript("OnClick")()
        h.assertEq(P.Run().round, nil)
        h.assertEq(#WowStub.chatLog, before)
        WowStub.items[249428].link = hideLink
        board.open:GetScript("OnClick")()
        h.assertEq(board.title:GetText(), "Pristine Hide")
        h.assertEq(P.Run().round.link, hideLink)
        h.assertTrue(WowStub.chatLog[before + 1].msg:find(hideLink, 1, true))
        endBoard()
    end)

    h.test("PUG UI: a cold item starts one full roll only after its own link arrives", function()
        local board = rollBoard()
        local before = #WowStub.chatLog
        WowStub.items[249428] = { uncached = true }
        board.item:SetText("249428")
        board.open:GetScript("OnClick")()
        h.assertTrue(WowStub.items[249428].requested)
        WowStub.FireEvent("ITEM_DATA_LOAD_RESULT", 100, true)
        WowStub.Advance(4)
        h.assertEq(P.Run().round, nil)
        h.assertEq(#WowStub.chatLog, before)
        WowStub.items[249428] = { name = "Pristine Hide", link = hideLink }
        WowStub.FireEvent("ITEM_DATA_LOAD_RESULT", 249428, true)
        WowStub.FireEvent("ITEM_DATA_LOAD_RESULT", 249428, true)
        h.assertEq(P.Run().round.deadline, WowStub.time + 30)
        h.assertEq(#WowStub.chatLog, before + 1)
        h.assertTrue(WowStub.chatLog[before + 1].msg:find(hideLink, 1, true))
        endBoard()
    end)

    h.test("PUG UI: failed, expired or superseded item requests cannot announce a roll", function()
        local board, panel = rollBoard()
        local before = #WowStub.chatLog
        WowStub.items[100].uncached = true
        board.item:SetText("100")
        local click = board.open:GetScript("OnClick")
        click()
        WowStub.FireEvent("ITEM_DATA_LOAD_RESULT", 100, false)
        h.assertTrue(panel.error:GetText():find("100", 1, true))
        click()
        board.open:GetScript("OnUpdate")(board.open, 11)
        h.assertTrue(panel.error:GetText():find("100", 1, true))
        WowStub.items[100].uncached = false
        WowStub.FireEvent("ITEM_DATA_LOAD_RESULT", 100, true)
        WowStub.items[100].uncached = true
        click()
        board.item:SetText("101")
        board.item:GetScript("OnTextChanged")(board.item, true)
        WowStub.items[100].uncached = false
        WowStub.FireEvent("ITEM_DATA_LOAD_RESULT", 100, true)
        h.assertEq(P.Run().round, nil)
        h.assertEq(#WowStub.chatLog, before)
        click()
        h.assertEq(P.Run().round.id, 101)
        endBoard()
    end)

    h.test("PUG UI: shift-clicking a bag item fills an unfocused roll box and never inherits a loot slot", function()
        local board, panel = rollBoard()
        local link = hideLink
        WowStub.items[249428] = { name = "Pristine Hide", link = link }
        WowStub.modifier = "CHATLINK"
        board.open:GetScript("OnClick")()
        h.assertTrue(panel.error:GetText() ~= "")
        ChatFrameUtil.InsertLink(link)
        h.assertEq(board.item:GetText(), link)
        h.assertEq(panel.error:GetText(), "")
        board.open:GetScript("OnClick")()
        h.assertEq(P.Run().round.id, 249428)
        ChatFrameUtil.InsertLink("item:100")
        h.assertEq(board.item:GetText(), "", "hidden during a roll")
        P.Cancel()
        WowStub.lootItems = { { link = link } }
        board.next:GetScript("OnClick")()
        h.assertEq(panel.drop.slot, 1)
        board.item:SetFocus()
        ChatFrameUtil.InsertLink(link)
        board.open:GetScript("OnClick")()
        h.assertEq(P.Run().round.slot, nil)
        WowStub.lootItems = {}
        endBoard()
    end)

    h.test("PUG UI: only the visible item field takes shift-clicks; chat and other editors take precedence", function()
        setup("open")
        WowStub.inCombat = false
        SQ.UI.main = nil
        SQ.UI.Show()
        SQ.UI.ShowTab("PUG Loot")
        local panel = SQ.UI.panels["PUG Loot"]
        local item = panel.board.item
        ChatFrameUtil.InsertLink("item:100")
        WowStub.modifier = "CHATLINK"
        ChatFrameUtil.InsertLink("|Hspell:100|h[Spell]|h")
        ChatFrameUtil.InsertLink(WowStub.SECRET)
        WowStub.activeChat = CreateFrame("EditBox")
        h.assertTrue(ChatFrameUtil.InsertLink("item:100"))
        h.assertEq(WowStub.activeChat:GetText(), "item:100")
        WowStub.activeChat = nil
        local other = CreateFrame("EditBox")
        other:SetFocus()
        ChatFrameUtil.InsertLink("item:101")
        other:ClearFocus()
        h.assertEq(item:GetText(), "")
        WowStub.PugTab("options")
        ChatFrameUtil.InsertLink("item:101")
        h.assertEq(panel.options.item:GetText(), "item:101")
        h.assertEq(item:GetText(), "")
        WowStub.PugTab("roll")
        SQ.UI.ShowTab("Market")
        local lookup = SQ.UI.panels.Market.browseChamber.lookupBox
        ChatFrameUtil.InsertLink("item:100")
        h.assertEq(lookup:GetText(), "")
        lookup:SetFocus()
        ChatFrameUtil.InsertLink("item:101")
        h.assertEq(lookup:GetText(), "item:101")
        lookup:ClearFocus()
        h.assertEq(item:GetText(), "")
        SQ.UI.ShowTab("PUG Loot")
        SQ.UI.main:Hide()
        ChatFrameUtil.InsertLink("item:100")
        h.assertEq(item:GetText(), "")
        h.resetAddon()
    end)

    h.test("PUG UI: the sheet button starts, switches and resumes a SoftRes run, and a refusal is shown", function()
        setup()
        sheet("active")
        WowStub.inCombat = false
        SQ.UI.main = nil
        SQ.UI.Show()
        SQ.UI.ShowTab("PUG Loot")
        local f = SQ.UI.panels["PUG Loot"].setup
        local function click(btn) btn:GetScript("OnClick")(btn) end
        h.assertEq(f.start:GetText(), "Start SoftRes: Test raid")
        click(f.start)
        h.assertEq(P.Run().sheet, "active")
        P.End()

        -- A paused MS > OS run moves to the sheet on one click, awards kept.
        assert(P.Start("msos"))
        local run = P.Run()
        run.history[1] = { id = 101, character = "Red-Fox", score = 5 }
        SQ.Fire("GROUP_LEFT")
        click(f.choices.sr)
        h.assertEq(P.Run(), run)
        h.assertEq(run.mode, "sr")
        h.assertEq(#run.history, 1)
        SQ.Fire("GROUP_LEFT")
        h.assertEq(f.start:GetText(), "Resume SoftRes: Test raid")
        click(f.start)
        h.assertEq(P.Run(), run)

        -- Any other method would discard those awards, so it still asks.
        SQ.Fire("GROUP_LEFT")
        click(f.choices.open)
        h.assertEq(P.Run(), nil)
        h.assertEq(f.choices.open:GetText(), "Confirm")
        h.assertTrue(f.descriptions.open:GetText():find("deletes your last run", 1, true) ~= nil)
        h.assertTrue(f.title:IsShown())
        -- Clicking a different method asks again instead of starting it.
        click(f.choices.msos)
        h.assertEq(P.Run(), nil)
        h.assertEq(f.choices.open:GetText(), "Open roll")
        h.assertEq(f.choices.msos:GetText(), "Confirm")

        -- Losing the lead disables the methods and says why; getting it back clears that.
        WowStub.isGroupLeader = false
        SQ.Fire("GROUP_ROSTER_UPDATE")
        h.assertTrue(f.title:IsShown())
        h.assertTrue(f.title:GetText():find("leader or master looter", 1, true) ~= nil)
        h.assertTrue(not f.choices.sr.__enabled)
        h.assertTrue(not f.start.__enabled)
        WowStub.isGroupLeader = true
        SQ.Fire("GROUP_ROSTER_UPDATE")
        h.assertTrue(f.start.__enabled)
        click(f.start)
        h.assertEq(P.Run(), run)
        P.End()
        h.resetAddon()
    end)

    h.test("PUG UI: Alt-click lines a bag item up for a roll, before or during a run, and never starts it", function()
        setup()
        WowStub.inCombat = false
        local link = WowStub.items[100].link
        local alt = _G.IsAltKeyDown
        _G.IsAltKeyDown = function() return true end
        HandleModifiedItemClick(link)
        local panel = SQ.UI.panels["PUG Loot"]
        h.assertTrue(SQ.UI.main:IsShown() and panel:IsShown() and panel.setup:IsShown())
        assert(P.Start("msos"))
        h.assertEq(panel.board.item:GetText(), link, "the item waits for the run")
        h.assertEq(P.Run().round, nil)
        HandleModifiedItemClick(WowStub.items[101].link)
        h.assertEq(panel.board.item:GetText(), WowStub.items[101].link)
        h.assertEq(P.Run().round, nil)
        assert(P.Open(100))
        HandleModifiedItemClick(link)
        h.assertTrue(panel.error:GetText():find("Finish the current roll", 1, true) ~= nil)
        P.Cancel()
        P.End()
        -- Nobody who couldn't run a roll gets a window in their face.
        SQ.UI.main:Hide()
        WowStub.isGroupLeader = false
        HandleModifiedItemClick(link)
        h.assertTrue(not SQ.UI.main:IsShown())
        WowStub.isGroupLeader = true
        _G.IsAltKeyDown = function() return false end
        HandleModifiedItemClick(link)
        h.assertTrue(not SQ.UI.main:IsShown())
        _G.IsAltKeyDown = alt
        h.resetAddon()
    end)

    h.test("PUG UI: every method has the same tabs in the same place, and one that can't open yet says why", function()
        setup()
        WowStub.inCombat = false
        SQ.UI.main = nil
        SQ.UI.Show()
        SQ.UI.ShowTab("PUG Loot")
        local panel = SQ.UI.panels["PUG Loot"]
        local tabs = panel.strip.tabs
        local pages = { method = panel.setup, roll = panel.board, rules = panel.rules, history = panel.board, options = panel.options }
        local function place(key) return select(4, tabs[key]:GetPoint(1)) end
        local function only(frame)
            for _, f in ipairs({ panel.setup, panel.board, panel.rules, panel.options, panel.sales }) do
                h.assertEq(f:IsShown(), f == frame)
            end
        end
        only(panel.setup)
        h.assertTrue(not panel.post:IsShown() and not panel.finish:IsShown())
        for _, key in ipairs({ "roll", "rules", "history", "options" }) do
            h.assertTrue(tabs[key]:IsShown())
            h.assertEq(tabs[key].reason, "Choose a loot method first.")
            tabs[key]:GetScript("OnClick")(tabs[key])
            only(panel.setup)
        end
        local rules = place("rules")
        for _, mode in ipairs({ "open", "msos", "plus", "boost", "prio", "dkp" }) do
            assert(P.Start(mode))
            only(panel.board)
            for _, key in ipairs({ "method", "roll", "rules", "history", "options" }) do
                WowStub.PugTab(key)
                only(pages[key])
                h.assertTrue(tabs[key].on:IsShown() and panel.post:IsShown())
                h.assertEq(panel.finish:GetText(), "End run")
            end
            h.assertEq(place("rules"), rules)
            h.assertTrue(not tabs.pot:IsShown())
            -- Looking back doesn't need the run, but running it does.
            SQ.Fire("GROUP_LEFT")
            h.assertEq(panel.finish:GetText(), "Resume run")
            h.assertEq(tabs.roll.reason, "Start or resume the run first.")
            WowStub.PugTab("history")
            only(panel.board)
            panel.finish:GetScript("OnClick")(panel.finish)
            assert(P.Run())
            WowStub.PugTab("method")
            h.assertTrue(not panel.setup.choices.dkp.__enabled, "a second click can't replace the run")
            assert(P.End())
        end
        assert(P.Start("sales"))
        only(panel.sales)
        h.assertEq(tabs.roll.label:GetText(), "Sales")
        h.assertTrue(tabs.pot:IsShown() and tabs.history.reason ~= nil)
        WowStub.PugTab("rules")
        h.assertTrue(not panel.rules.timer:IsShown())
        assert(P.End())
        h.resetAddon()
    end)

    h.test("PUG UI: settings wait for the open item, and the sheet can be picked up mid-run", function()
        setup()
        sheet("active")
        WowStub.inCombat = false
        SQ.UI.main = nil
        SQ.UI.Show()
        SQ.UI.ShowTab("PUG Loot")
        local panel = SQ.UI.panels["PUG Loot"]
        assert(P.Start("msos"))
        h.assertTrue(panel.board.useSheet:IsShown())
        WowStub.PugTab("method")
        h.assertEq(panel.setup.start:GetText(), "Switch this run to SoftRes: Test raid")
        assert(P.Open(100))
        h.assertTrue(not panel.setup.start:IsShown() and not panel.finish.__enabled)
        WowStub.PugTab("rules")
        for _, b in ipairs({ "timer", "cheap", "disenchanter", "mats" }) do
            h.assertTrue(panel.rules[b]:IsShown() and not panel.rules[b].__enabled, b)
        end
        WowStub.PugTab("options")
        h.assertTrue(not panel.options.channel.__enabled and not panel.options.countdown.__enabled)
        h.assertTrue(panel.options.drops.__enabled)
        P.Cancel()
        WowStub.PugTab("method")
        panel.setup.start:GetScript("OnClick")(panel.setup.start)
        h.assertEq(P.Run().sheet, "active")
        assert(P.End())
        h.resetAddon()
    end)

    h.test("PUG UI: non-officer leader can select a drop, see winner and rules, and record by hand", function()
        setup()
        WowStub.lootItems = { { link = WowStub.items[100].link } }
        WowStub.inCombat = false
        SQ.UI.main = nil
        SQ.UI.Show()
        SQ.UI.main.pageButtons["PUG Loot"]:GetScript("OnClick")()
        local panel = SQ.UI.panels["PUG Loot"]
        local function click(btn) btn:GetScript("OnClick")(btn) end
        click(panel.setup.choices.open)
        WowStub.PugTab("options")
        panel.options.item:SetText("101")
        click(panel.options.actions[3])
        h.assertEq(P.Run().rolls[101], "greed")
        click(panel.options.actions[1])
        h.assertEq(P.Run().rolls[101], nil)
        WowStub.PugTab("roll")
        click(panel.board.next)
        click(panel.board.open)
        WowStub.hasInspectData = true
        WowStub.talents[-1] = { points = { 14, 0, 37 } }
        SQ.Fire("INSPECT_READY", mage.guid)
        WowStub.hasInspectData, WowStub.talents[-1] = false, nil
        roll("Blue Moon", 83)
        click(panel.board.close)
        h.assertTrue(panel.board.status:GetText():find("Winner: Blue Moon", 1, true))
        h.assertEq(panel.board.rows[1][2]:GetText(), "Mage")
        h.assertEq(panel.board.rows[1][3]:GetText(), "Frost")
        click(panel.board.record)
        h.assertEq(P.Run().history[1].character, "Blue-Moon")
        h.assertEq(P.Run().history[1].spec, "Frost")
        click(panel.finish); click(panel.finish)
        h.assertTrue(panel.setup:IsShown())
        SQ.UI.main:Hide()
        WowStub.lootItems = {}
        h.resetAddon()
    end)
end
