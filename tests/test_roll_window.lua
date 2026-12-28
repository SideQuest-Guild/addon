-- Several copies in one roll, and the window every raider rolls from.
return function(h)
    local SQ, P, W, UI = SideQuest, SideQuest.PugLoot, SideQuest.RollWatch, SideQuest.UI
    local legs = { name = "Legs", realm = "Behindhead", class = "PALADIN", guid = "Player-1-A", leader = true }
    local blue = { name = "Blue", realm = "Moon", class = "MAGE", guid = "Player-1-B" }
    local red = { name = "Red", realm = "Fox", class = "ROGUE", guid = "Player-1-C" }
    local function item(id, name)
        return { name = name, link = "|cffa335ee|Hitem:" .. id .. "|h[" .. name .. "]|h|r", quality = 4 }
    end
    local link = item(100, "Token").link
    local function setup(me)
        h.resetAddon()
        WowStub.SetForever(true)
        WowStub.SetUnit("player", me or legs)
        WowStub.SetRaid({ legs, blue, red })
        WowStub.isGroupLeader = me == nil
        WowStub.items = { [100] = item(100, "Token"), [101] = item(101, "Second") }
        WowStub.rolled = {}
        _G.RandomRoll = function(low, high) table.insert(WowStub.rolled, low .. "-" .. high) end
        SQ.Fire("GROUP_LEFT")
    end
    local function roll(who, n, high)
        SQ.Fire("CHAT_MSG_SYSTEM", who .. " rolls " .. n .. " (1-" .. (high or 100) .. ")")
    end
    local function lastChat() return WowStub.chatLog[#WowStub.chatLog].msg end
    local function call(text, who) SQ.Fire("CHAT_MSG_RAID_WARNING", text, who or "Legs Behindhead") end
    local function loot(...)
        WowStub.lootMethod, WowStub.masterRaidIndex = 2, 1
        WowStub.masterLootCandidates = { "Legs Behindhead", "Blue Moon", "Red Fox" }
        WowStub.lootItems = { ... }
    end
    local function endLoot()
        WowStub.lootMethod, WowStub.masterRaidIndex, WowStub.masterLootCandidates = nil, nil, nil
        WowStub.lootItems = {}
    end

    h.test("Copies: the two best rolls each win one, from their own loot slots", function()
        setup()
        loot({ link = link, sourceGuid = "BossA" }, { link = item(101, "Second").link, sourceGuid = "BossA" },
            { link = link, sourceGuid = "BossB" })
        assert(P.Start("msos"))
        assert(P.Open(100, { 1, 3 }))
        h.assertTrue(WowStub.chatLog[1] ~= nil)
        roll("Blue Moon", 40)
        roll("Red Fox", 90)
        roll("Legs Behindhead", 95, 99)
        P.Close()
        local _, first, tied, winners = P.Results()
        h.assertEq(first.character, "Red-Fox")
        h.assertEq(tied, nil)
        h.assertEq(#winners, 2)
        h.assertEq(winners[2].character, "Blue-Moon")
        assert(P.Award("Red-Fox", true))
        h.assertEq(WowStub.lastGive.slot, 1)
        h.assertTrue(lastChat():find("won by Red-Fox · 90 (1 of 2)", 1, true) ~= nil, lastChat())
        local rows, second = P.Results()
        h.assertEq(second.character, "Blue-Moon")
        for _, row in ipairs(rows) do
            if row.character == "Red-Fox" then h.assertEq(row.reason, "Won a copy") end
        end
        h.assertTrue(not P.Award("Red-Fox", true), "nobody wins twice from one roll")
        assert(P.Award("Blue-Moon", true))
        h.assertEq(WowStub.lastGive.slot, 3)
        h.assertEq(P.Run().round, nil)
        h.assertEq(#P.Run().history, 2)
        endLoot()
    end)

    h.test("Copies: a tie matters only when it is for more places than copies left", function()
        setup()
        assert(P.Start("open"))
        assert(P.Open(100, nil, 2))
        roll("Blue Moon", 70); roll("Red Fox", 70); roll("Legs Behindhead", 5)
        P.Close()
        local _, first, tied = P.Results()
        h.assertEq(tied, nil)
        assert(P.Award(first.character))
        local _, second = P.Results()
        h.assertTrue(second.character ~= first.character and second.character ~= "Legs-Behindhead")
        P.Cancel()

        assert(P.Open(100, nil, 2))
        roll("Blue Moon", 70); roll("Red Fox", 90); roll("Legs Behindhead", 70)
        P.Close()
        assert(P.Award("Red-Fox"))
        _, first, tied = P.Results()
        h.assertEq(first, nil)
        h.assertEq(#tied, 2)
        assert(P.Runoff())
        roll("Red Fox", 100); roll("Blue Moon", 3); roll("Legs Behindhead", 4)
        P.Close()
        assert(P.Award("Legs-Behindhead"))
        h.assertEq(P.Run().round, nil)
    end)

    h.test("Copies: a doubled reserve still wins one copy, and a spare can be given or disenchanted", function()
        setup()
        SQ.SoftRes.Import({ v = 1, code = "copies", title = "Test raid", locked = true, allow_double = true,
            entries = { { name = "Blue-Moon", items = { 100, 100 } } }, hard_reserves = {} })
        assert(P.Start("sr"))
        assert(P.Open(100, nil, 3))
        roll("Blue Moon", 20); roll("Blue Moon", 80); roll("Red Fox", 99)
        P.Close()
        h.assertTrue(not P.CanMarkDE(P.Run().round))
        assert(P.Award("Blue-Moon"))
        local _, first = P.Results()
        h.assertEq(first, nil)
        assert(P.Award("Red-Fox", false, true))
        assert(P.MarkDE(true))
        h.assertEq(P.Run().round, nil)
        h.assertEq(#P.Run().history, 3)
        h.assertTrue(P.Run().history[3].de)
    end)

    h.test("Copies: a drop list row takes every identical drop", function()
        setup()
        loot({ link = link, sourceGuid = "BossA" }, { link = link, sourceGuid = "BossA" })
        assert(P.Start("msos"))
        SQ.Fire("LOOT_OPENED")
        local rows = UI.quickLoot.rows
        h.assertEq(rows[1].button:GetText(), "Start roll x2")
        rows[1].button:GetScript("OnClick")(rows[1].button)
        h.assertEq(P.Run().round.copies, 2)
        h.assertEq(rows[2].button:GetText(), "Same roll")
        roll("Blue Moon", 40); roll("Red Fox", 90)
        P.Close()
        rows[1].button:GetScript("OnClick")(rows[1].button)
        WowStub.Advance(1)
        rows[1].button:GetScript("OnClick")(rows[1].button)
        h.assertEq(rows[1].button:GetText(), "Awarded")
        h.assertEq(rows[2].button:GetText(), "Give")
        rows[2].button:GetScript("OnClick")(rows[2].button)
        WowStub.Advance(1)
        rows[2].button:GetScript("OnClick")(rows[2].button)
        h.assertEq(P.Run().round, nil)
        h.assertEq(WowStub.lastGive.slot, 2)
        SQ.Fire("LOOT_CLOSED")
        endLoot()
    end)

    h.test("Roll window: reads every call this addon sends", function()
        setup()
        for _, mode in ipairs({ "open", "msos", "plus", "boost" }) do
            assert(P.Start(mode))
            assert(P.Open(100, nil, 2))
            local said = lastChat()
            setup(blue)
            call(said)
            local watched = W.Current()
            h.assertTrue(watched ~= nil, said)
            h.assertEq(watched.id, 100)
            h.assertEq(watched.copies, 2)
            h.assertEq(watched.off, mode == "msos" or mode == "plus", said)
            h.assertEq(W.Allowed("Blue-Moon"), 1)
            setup()
        end
        -- Bids are typed, not rolled.
        assert(P.Start("dkp"))
        assert(P.Open(100))
        call(lastChat())
        h.assertEq(W.Current(), nil)
    end)

    h.test("Roll window: names on the call decide who gets the button", function()
        setup()
        SQ.SoftRes.Import({ v = 1, code = "names", title = "Test raid", locked = true, allow_double = true,
            entries = { { name = "Blue-Moon", items = { 100, 100 } } }, hard_reserves = {} })
        assert(P.Start("sr"))
        assert(P.Open(100))
        local said = lastChat()
        SideQuestDB.softres.rollNames = false
        assert(P.Warn())
        local unnamed = lastChat()
        SideQuestDB.softres.rollNames = nil
        setup(red)
        call(said)
        h.assertEq(W.Allowed("Blue-Moon"), 2, said)
        h.assertEq(W.Allowed("Red-Fox"), 0)
        h.assertTrue(not UI.RefreshRollPopup())
        h.assertTrue(not UI.rollPopup.need:IsShown())
        h.assertTrue(UI.rollPopup.said:GetText():find("didn't reserve", 1, true) ~= nil)
        setup(red)
        call((unnamed:gsub(" %- Blue.- %(", " (")))
        h.assertEq(W.Allowed("Red-Fox"), nil)
    end)

    h.test("Roll window: only the group's loot leads can open or end one", function()
        setup(blue)
        local said = link .. " · Open roll: /roll (30s)"
        call(said, "Red Fox")
        h.assertEq(W.Current(), nil)
        call(said, "Somebody Else")
        h.assertEq(W.Current(), nil)
        call("Buy " .. link .. " now, /w me")
        h.assertEq(W.Current(), nil)
        call(said)
        h.assertTrue(W.Current() ~= nil)
        call("Rolls closed.", "Red Fox")
        h.assertTrue(not W.Current().closed)
        call(link .. " won by Red-Fox · Roll 9", "Red Fox")
        h.assertEq(#W.Current().results, 0)
    end)

    h.test("Roll window: a click makes one real roll, and the result shows with everyone else's", function()
        setup(blue)
        call(link .. " · MS > OS: /roll main, /roll 99 off (30s)")
        local f = UI.rollPopup
        h.assertTrue(f:IsShown())
        f.need:GetScript("OnClick")(f.need)
        f.need:GetScript("OnClick")(f.need)
        h.assertEq(table.concat(WowStub.rolled, ","), "1-100")
        roll("Red Fox", 99, 99)
        roll("Blue Moon", 12)
        roll("Blue Moon", 100)
        roll("Legs Behindhead", 88, 50)
        local rows = W.Rolls()
        h.assertEq(#rows, 2)
        h.assertEq(rows[1].character, "Blue-Moon")
        h.assertEq(rows[1].value, 12)
        h.assertTrue(rows[2].off)
        h.assertTrue(not f.need:IsShown())
        h.assertTrue(f.said:GetText():find("You rolled 12", 1, true) ~= nil)
        call("Rolls closed.")
        roll("Legs Behindhead", 100)
        h.assertEq(#W.Rolls(), 2)
        call(link .. " won by Blue-Moon · MS roll 12")
        h.assertEq(W.Current().results[1].character, "Blue-Moon")
        h.assertTrue(f.foot:GetText():find("won", 1, true) ~= nil)
    end)

    h.test("Roll window: warning again keeps the rolls, a runoff starts over", function()
        setup(blue)
        call(link .. " · Open roll: /roll (30s)")
        roll("Blue Moon", 50)
        call(link .. " · Open roll: /roll (12s)")
        h.assertEq(#W.Rolls(), 1)
        call("Rolls closed.")
        call(link .. " · Tie: /roll again, Blue-Moon, Red-Fox (30s)")
        h.assertEq(#W.Rolls(), 0)
        h.assertEq(W.Allowed("Blue-Moon"), 1)
        h.assertEq(W.Allowed("Legs-Behindhead"), 0)
    end)

    h.test("Roll window: a pass reaches the loot lead, and a blocked pass costs nothing", function()
        setup(blue)
        call(link .. " · Open roll: /roll (30s)")
        WowStub.addonMessages = {}
        assert(W.Pass())
        h.assertEq(WowStub.addonMessages[1].message, "PUG_PASS|100")
        h.assertTrue(not UI.rollPopup.need:IsShown())
        setup(blue)
        call(link .. " · Open roll: /roll (30s)")
        WowStub.addonMessagesBlocked = true
        assert(W.Pass())
        WowStub.addonMessagesBlocked = false

        setup()
        assert(P.Start("open"))
        assert(P.Open(100))
        SQ.Fire("SQ_COMM_MESSAGE", "PUG_PASS", "100", "Blue-Moon", "RAID")
        SQ.Fire("SQ_COMM_MESSAGE", "PUG_PASS", "100", "Not-Here", "RAID")
        SQ.Fire("SQ_COMM_MESSAGE", "PUG_PASS", "101", "Red-Fox", "RAID")
        local passed = P.Run().round.passed
        h.assertTrue(passed["Blue-Moon"])
        h.assertTrue(not passed["Red-Fox"])
        roll("Blue Moon", 30)
        h.assertTrue(not passed["Blue-Moon"], "a real roll replaces the pass")
    end)

    h.test("Roll window: it can be turned off or closed for one item", function()
        setup(blue)
        SideQuestDB.softres.rollPopup = false
        call(link .. " · Open roll: /roll (30s)")
        h.assertTrue(not UI.rollPopup:IsShown())
        SideQuestDB.softres.rollPopup = nil
        UI.RefreshRollPopup()
        local f = UI.rollPopup
        h.assertTrue(f:IsShown())
        f.close:GetScript("OnClick")(f.close)
        roll("Red Fox", 5)
        h.assertTrue(not f:IsShown())
        call(item(101, "Second").link .. " · Open roll: /roll (30s)")
        h.assertTrue(f:IsShown())
        SQ.Fire("GROUP_LEFT")
        h.assertTrue(not f:IsShown())
    end)
end
