-- Late joiners, hard reserves by type, and handing greens and blues to one person.
return function(h)
    local SQ, P, S, UI = SideQuest, SideQuest.PugLoot, SideQuest.SoftRes, SideQuest.UI
    local legs = { name = "Legs", realm = "Behindhead", class = "PALADIN", guid = "Player-1-A", leader = true }
    local blue = { name = "Blue", realm = "Moon", class = "MAGE", guid = "Player-1-B" }
    local red = { name = "Red", realm = "Fox", class = "ROGUE", guid = "Player-1-C" }
    local function item(id, name, quality, class, sub, bind)
        return { name = name, link = "|cffa335ee|Hitem:" .. id .. "|h[" .. name .. "]|h|r", quality = quality,
            classID = class, subclassID = sub, bindType = bind }
    end
    local function setup(rules, reserves)
        h.resetAddon()
        WowStub.SetForever(true)
        WowStub.SetUnit("player", legs)
        WowStub.SetRaid({ legs, blue, red })
        WowStub.isGroupLeader = true
        WowStub.items = { [100] = item(100, "Token", 4, 15, 0, 1), [200] = item(200, "Pattern: Robe", 3, 9, 1, 0),
            [201] = item(201, "Crystal", 4, 7, 12, 0), [202] = item(202, "Reins", 4, 15, 5, 1),
            [203] = item(203, "World Sword", 4, 2, 7, 2), [300] = item(300, "Green Belt", 2, 4, 1, 2),
            [301] = item(301, "Blue Ring", 3, 4, 0, 1), [302] = item(302, "Junk", 0, 15, 0, 0) }
        S.Import({ v = 1, code = "abcd1234", generated_at = "2026-12-24T00:00:00Z", title = "Raid", raid = "Hyjal Summit",
            reserves = reserves or 3, allow_double = true, rules = rules, downed_bosses = {},
            entries = { { name = "Blue-Moon", items = { 100, 200 } } }, hard_reserves = {} })
        return S.ActiveSheet()
    end

    h.test("Raid rules: each type matches its own items, and a pick already made still rolls", function()
        local sheet = setup({ late = "full", hr_kinds = { "patterns", "crystals", "mounts", "boe" } })
        h.assertEq(S.HardKind(sheet, 100), nil)
        h.assertEq(S.HardKind(sheet, 201), "crystals & mats")
        h.assertEq(S.HardKind(sheet, 202), "mounts & pets")
        h.assertEq(S.HardKind(sheet, 203), "BoE epics")
        h.assertTrue(not S.IsHard(sheet, 200), "Blue Moon reserved this pattern first")
        h.assertTrue(S.IsHard(sheet, 201))
        assert(P.Start("sr"))
        local ok, reason = P.Open(201)
        h.assertTrue(not ok and reason:find("Hard reserved", 1, true) ~= nil)
        assert(P.CallHardReserve(201))
        assert(P.Open(200))
        P.Cancel()
        ok, reason = S.ChangePick(sheet, { id = 202, name = "Reins" }, "Red-Fox")
        h.assertTrue(not ok and reason:find("mounts & pets", 1, true) ~= nil)
    end)

    h.test("Raid rules: late players are capped only after the first kill, and nobody loses a pick", function()
        for rule, cap in pairs({ full = 3, half = 2, one = 1, none = 0 }) do
            local sheet = setup({ late = rule, hr_kinds = {} })
            h.assertEq(S.PickLimit(sheet), 3, rule .. " before a kill")
            sheet.route.down["Kathris the Haunted"] = true
            h.assertEq(S.PickLimit(sheet), cap, rule)
            h.assertEq(S.PickLimit(sheet, sheet.entries[1]), math.max(2, cap), rule)
            for i = 1, 3 do
                local ok = S.ChangePick(sheet, { id = 100, name = "Token" }, "Red-Fox")
                h.assertEq(ok, i <= cap, rule .. " pick " .. i)
            end
        end
    end)

    h.test("Raid rules: undoing the only kill lifts the cap", function()
        local sheet = setup({ late = "none", hr_kinds = {} })
        S.SetBossDown(sheet, "Kathris the Haunted", true)
        h.assertEq(S.PickLimit(sheet), 0)
        h.assertTrue(S.WhisperText(sheet):find("no soft reserves", 1, true) ~= nil)
        S.SetBossDown(sheet, "Kathris the Haunted", false)
        h.assertEq(S.PickLimit(sheet), 3)
    end)

    h.test("Raid rules: a sheet from before the rules sends none, and an edit sends all of them", function()
        local sheet = setup()
        local function sent()
            return SideQuestJSON.decode(SideQuestBase64.decode(S.WebsiteExport(sheet):sub(6)))
        end
        h.assertEq(sent().rules, nil)
        S.NextLateRule(sheet)
        S.ToggleKind(sheet, "patterns")
        local payload = sent()
        h.assertEq(payload.rules.late, "half")
        h.assertEq(payload.rules.hr_kinds[1], "patterns")
        h.assertTrue(payload.boss_plan ~= nil)
        h.assertTrue(S.PicksKey(payload) ~= S.PicksKey({ entries = payload.entries, boss_plan = payload.boss_plan }))
        h.assertEq(S.RulesText(sheet), "Late joiners: 2 SR.")
        h.assertEq(S.HardLines(sheet)[1], "HARD RESERVED: all patterns & recipes")
        S.ToggleKind(sheet, "patterns")
        for _ = 1, 3 do S.NextLateRule(sheet) end
        h.assertEq(S.RulesText(sheet), "")
        h.assertEq(S.PicksKey({ rules = { late = "full", hr_kinds = {} } }), S.PicksKey({}))
    end)

    h.test("Greens and blues: one click sends the unclaimed ones, highest slot first", function()
        setup({ late = "full", hr_kinds = { "patterns" } })
        S.ActiveSheet().entries[1].items = { 100 }
        WowStub.lootMethod, WowStub.masterRaidIndex = 2, 1
        WowStub.masterLootCandidates = { "Legs Behindhead", "Red Fox" }
        WowStub.lootItems = {}
        for i, id in ipairs({ 100, 200, 300, 301, 302 }) do
            WowStub.lootItems[i] = { link = WowStub.items[id].link, sourceGuid = "BossA" }
        end
        assert(P.Start("sr"))
        SQ.Fire("LOOT_OPENED")
        local f = UI.quickLoot
        h.assertTrue(f.giveCheap:IsShown() and not f.giveCheap.__enabled)
        h.assertTrue(not P.GiveCheap())
        h.assertTrue(not P.SetCheapTo("Not-Here"))
        assert(P.SetCheapTo("Red-Fox"))
        local said = #WowStub.chatLog
        h.assertEq(WowStub.chatLog[said].msg, "Greens and blues go to Red-Fox.")
        assert(P.SetCheapTo("Red-Fox"))
        h.assertEq(#WowStub.chatLog, said)
        h.assertEq(f.giveCheap:GetText(), "Give all 2")
        local gave, original = {}, SQ.Loot.GiveMasterLoot
        SQ.Loot.GiveMasterLoot = function(slot, index) gave[#gave + 1] = slot .. ":" .. index; return true end
        f.giveCheap:GetScript("OnClick")(f.giveCheap)
        h.assertEq(#gave, 0)
        h.assertEq(f.giveCheap:GetText(), "Confirm 2")
        h.assertEq(f.hint:GetText(), "Click again to send 2 items to Red Fox.")
        WowStub.Advance(1)
        f.giveCheap:GetScript("OnClick")(f.giveCheap)
        h.assertEq(table.concat(gave, " "), "4:2 3:2")
        -- Kept for the group on purpose: still the ones to hand over, and the reason goes along.
        S.CycleKind(S.ActiveSheet(), "cheap")
        S.SetWhy(S.ActiveSheet(), "hr", "repair bot")
        h.assertEq(#P.CheapSlots(), 2)
        P.Run().cheapTo = nil
        assert(P.SetCheapTo("Red-Fox"))
        h.assertEq(WowStub.chatLog[#WowStub.chatLog].msg, "Greens and blues go to Red-Fox (repair bot).")
        S.CycleKind(S.ActiveSheet(), "cheap")
        h.assertEq(#P.CheapSlots(), 2, "for disenchant too")
        assert(P.SetCheapTo("Blue-Moon"))
        local ok, reason = P.GiveCheap()
        h.assertTrue(not ok and reason:find("can't be given", 1, true) ~= nil)
        SQ.Loot.GiveMasterLoot = original
        WowStub.lootMethod, WowStub.masterRaidIndex, WowStub.masterLootCandidates = nil, nil, nil
        h.assertTrue(not P.GiveCheap(), "group loot can't be handed out")
        SQ.Fire("LOOT_CLOSED")
        WowStub.lootItems = {}
    end)

    -- What went to the game's chat, without the addon's own prints.
    local function sent()
        local out = {}
        for _, line in ipairs(WowStub.chatLog) do if line.channel then out[#out + 1] = line end end
        return out
    end

    h.test("Rules post: names both ways to reserve, turns whispers on, and fits in one message", function()
        local sheet = setup({ late = "one", hr_kinds = { "patterns" } })
        sheet.url = "https://sidequest-guild.com/softres/sheet/?id=abcd1234"
        assert(P.Start("sr"))
        WowStub.chatLog = {}
        h.assertTrue(not S.Listening())
        assert(P.PostRules())
        h.assertTrue(S.Listening())
        local first = sent()[1].msg
        h.assertTrue(first:find(sheet.url .. " or whisper me !sr [item link]", 1, true) ~= nil, first)
        h.assertTrue(#first <= 255)
        h.assertTrue(sent()[2].msg:find("HARD RESERVED: all patterns", 1, true) ~= nil)

        -- A long link moves the invite to its own line instead of losing it.
        sheet.url = sheet.url .. ("x"):rep(50)
        WowStub.chatLog = {}
        assert(P.PostRules())
        h.assertTrue(sent()[1].msg:find(sheet.url, 1, true) ~= nil)
        h.assertEq(sent()[2].msg, "To reserve, you can also whisper me !sr [item link].")
        for _, line in ipairs(sent()) do h.assertTrue(#line.msg <= 255) end

        -- A locked sheet takes no more reserves, so the post doesn't invite any.
        S.SetListening(false)
        sheet.locked = true
        WowStub.chatLog = {}
        assert(P.PostRules())
        h.assertTrue(not S.Listening())
        for _, line in ipairs(sent()) do h.assertTrue(not line.msg:find("!sr", 1, true)) end
    end)

    h.test("Whispered reserves: the player hears back at once, and a flood isn't answered line by line", function()
        setup()
        assert(S.SetListening(true))
        WowStub.chatLog = {}
        local function whisper(text) SQ.Fire("CHAT_MSG_WHISPER", text, "Red Fox") end
        local function reply() return sent()[#sent()] end
        whisper("!sr " .. WowStub.items[100].link .. WowStub.items[201].link)
        h.assertEq(#sent(), 1)
        h.assertEq(reply().target, "Red-Fox")
        h.assertEq(reply().msg, "Thanks, I got your request for Token, Crystal. I'll review it and whisper you back.")
        h.assertEq(#S.requests, 2)
        whisper("!sr big sword")
        h.assertTrue(reply().msg:find("request for big sword.", 1, true) ~= nil)
        whisper("!sr 202")
        local n = #sent()
        for _ = 1, 5 do whisper("!sr 203") end
        h.assertEq(#sent(), n + 1)
        h.assertEq(reply().msg, "You already have requests waiting. I'll get to them.")
        h.assertEq(#S.requests, 4)
        S.SetListening(false)
        whisper("!sr 100")
        h.assertEq(#sent(), n + 1)
    end)
end
