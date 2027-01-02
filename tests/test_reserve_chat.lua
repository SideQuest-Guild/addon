-- tests/test_reserve_chat.lua
-- Reserving in chat while picks are open (SideQuest/ReserveChat.lua): LootReserve's commands, sent to the leader or
-- the master looter.

return function(h)
    local LEAD, LEGS, ZED = "Warren-Buffetts", "Legs-Behindhead", "Zed-Zeta"
    local RAID = { { name = "Warren", realm = "Buffetts", class = "WARRIOR", guid = "Player-1-RC1" },
        { name = "Legs", realm = "Behindhead", class = "PALADIN", guid = "Player-1-RC2" },
        { name = "Zed", realm = "Zeta", class = "MAGE", guid = "Player-1-RC3" } }
    local realItems, realLeader, realExists = WowStub.items, UnitIsGroupLeader, C_Item.DoesItemExistByID
    local function link(id, name) return "|cnIQ4:|Hitem:" .. id .. "::::::::60:1486:::::::::|h[" .. name .. "]|h|r" end
    local NAMES = { [278202] = "Dream Blade", [278217] = "Dream Shield", [278271] = "Moon Ring", [278208] = "Hard Hat" }
    local L = {}
    for id, name in pairs(NAMES) do L[id] = link(id, name) end

    local function be(who)
        WowStub.SetUnit("player", RAID[who])
        WowStub.isGroupLeader = who == 1
    end
    local function start(who, extra)
        h.resetAddon()
        WowStub.SetForever(true)
        SideQuest.LootReserve.Reset()
        SideQuest.ReserveChat.Reset()
        WowStub.SetRaid(RAID)
        be(who)
        UnitIsGroupLeader = function(unit) return (UnitName(unit)) == "Warren" end
        C_Item.DoesItemExistByID = function() return true end
        WowStub.items = setmetatable({}, { __index = realItems })
        for _, bosses in pairs(SideQuest.Data.RAID_DROPS) do
            for _, boss in ipairs(bosses) do
                for _, id in ipairs(boss.items) do
                    WowStub.items[id] = { name = NAMES[id] or "Drop " .. id, link = L[id] or link(id, "Drop " .. id), quality = 4 }
                end
            end
        end
        WowStub.FireEvent("GROUP_ROSTER_UPDATE")
        local sr, lr = SideQuest.SoftRes, SideQuest.LootReserve
        if who == 1 then
            local payload = { v = 1, code = "abcdefgh", title = "Hyjal", raid = "Hyjal Summit", size = 20, reserves = 2,
                allow_double = true, items = {}, hard_reserves = { 278208 }, entries = {}, generated_at = "2026-12-27T00:00:00Z" }
            for k, v in pairs(extra or {}) do payload[k] = v end
            assert(sr.Import(payload))
        end
        WowStub.chatLog, WowStub.addonMessages = {}, {}
        return sr, lr, sr.ActiveSheet()
    end
    local function test(name, fn)
        h.test(name, function()
            local ok, err = pcall(fn)
            SideQuest.LootReserve.Reset()
            SideQuest.ReserveChat.Reset()
            UnitIsGroupLeader, C_Item.DoesItemExistByID = realLeader, realExists
            WowStub.SetForever(false)
            WowStub.isGroupLeader, WowStub.pendingTimers = false, nil
            WowStub.lootMethod, WowStub.masterRaidIndex = nil, nil
            WowStub.SetRaid({})
            WowStub.items, WowStub.addonMessages, WowStub.chatLog = realItems, {}, {}
            if not ok then error(err, 0) end
        end)
    end
    local clock = 0
    --- Sends a line and returns every reply, one per row.
    local function chat(event, text, sender)
        clock = clock + 1
        if clock % 6 == 0 then SideQuest.ReserveChat.Reset() end -- not what's tested here
        WowStub.chatLog = {}
        WowStub.FireEvent("CHAT_MSG_" .. event, text, sender or "Legs Behindhead", "", "", "", "")
        local out = {}
        for _, m in ipairs(WowStub.chatLog) do
            if type(m) == "table" and m.channel then
                h.assertEq(m.channel, "WHISPER")
                h.assertTrue(#m.msg <= 255, "the game refuses longer lines")
                out[#out + 1] = m.msg
            end
        end
        return table.concat(out, "\n"), WowStub.chatLog
    end
    local function tell(text, sender) return chat("WHISPER", text, sender) end
    local function picks(sr, sheet, who)
        local entry = sr.EntryFor(sheet, who or LEGS)
        return entry and table.concat(entry.items, ",") or ""
    end

    test("chat commands: every form LootReserve reads", function()
        local parse = SideQuest.ReserveChat.Parse
        local function is(text, whisper, want)
            local c = parse(text, whisper)
            local got = "nil"
            if c then
                local items = {}
                for i, item in ipairs(c.items or {}) do items[i] = item.id .. "x" .. item.count end
                got = c.do_ .. " " .. table.concat(items, ",") .. (c.name and "<" .. c.name .. ">" .. c.count or c.count or "")
                    .. (c.unreadable and "?" or "")
            end
            h.assertEq(got, want, text)
        end
        is("!reserve " .. L[278202], false, "reserve 278202x1")
        is("reserve " .. L[278202], true, "reserve 278202x1")
        is("reserve " .. L[278202], false, "nil")
        is("!RES" .. L[278202] .. " x2 " .. L[278217], false, "reserve 278202x2,278217x1")
        is("!sr 2x " .. L[278202] .. " 3x" .. L[278217], false, "reserve 278202x2,278217x3")
        is("!reserve " .. L[278202] .. " 2", false, "reserve 278202x2")
        is("!reserve " .. L[278202] .. " x999", false, "reserve 278202x12")
        is("!reserve |cffa335ee|Hitem:278202::::|h[Old, x5 Link]|h|r", false, "reserve 278202x1")
        is("!reserve https://www.wowhead.com/forever/item=278202/dream-blade", false, "reserve 278202x1")
        is("!reserve 278202", false, "reserve 278202x1")
        is("!reserve Dream Blade", false, "reserve <Dream Blade>1")
        is("!reserve [Dream Blade] x2", false, "reserve <Dream Blade>2")
        is("!reserve 2 dream blade", false, "reserve <dream blade>2")
        is("! reserve   dream", false, "reserve <dream>1")
        is("\194\161reserve dream", false, "reserve <dream>1")
        is("!Dream Blade", false, "reserve <Dream Blade>1")
        is(L[278202] .. L[278217], true, "reserve 278202x1,278217x1")
        is(L[278202], false, "nil")
        is("can I have " .. L[278202], true, "nil")
        is("res me", true, "nil")
        is("reserved for you", true, "nil")
        is("res " .. L[278202], true, "reserve 278202x1")
        is("!reserve |Tevil|t", false, "reserve ?")
        is("!cancel", false, "cancel ")
        is("!cancel 2", false, "cancel 2")
        is("!unres " .. L[278202], false, "cancel 278202x1")
        is("!remove dream", false, "cancel <dream>1")
        is("!myres", false, "mine ")
        is("!myreserves", false, "mine ")
        is("!reserves", false, "list ")
        is("!reserves dream blade", false, "list <dream blade>1")
        is("!reserved " .. L[278202], false, "list 278202x1")
        is("!opt in", false, "in ")
        is("!OPT OUT", false, "out ")
        is("!opt", false, "reserve <opt>1")
        is("!!!", false, "nil")
        is("", true, "nil")
        is("hello there", true, "nil")
    end)

    test("chat commands: picks go onto the sheet with a click's checks, and the player hears what happened", function()
        local sr, lr, sheet = start(1)
        h.assertEq(tell("!reserve dream blade"), "", "nothing before picks are open")
        assert(lr.SetOpen(true))
        h.assertTrue(#sr.WhisperText(sheet) <= 255 and sr.WhisperText(sheet):find("!reserve", 1, true) ~= nil)

        local said, log = tell("!reserve dream blade")
        h.assertEq(said, "Reserved " .. L[278202] .. ". 1 of 2 left. You're the only one so far.")
        h.assertEq(log[1].target, LEGS)
        h.assertEq(picks(sr, sheet), "278202")
        h.assertEq(#sr.requests, 0, "no approval")
        h.assertEq(chat("RAID", "!res " .. L[278202] .. " x2"),
            "Reserved " .. L[278202] .. ". 0 of 2 left. You're the only one so far.\n" .. L[278202] .. ": You've used all your reserves.")
        h.assertEq(tell("!myreserves"), "Your reserves: " .. L[278202] .. " x2. 0 of 2 left.")
        h.assertEq(tell("!sr"), "Your reserves: " .. L[278202] .. " x2. 0 of 2 left.")
        h.assertEq(tell("!reserve " .. L[278217], "Zed Zeta"), "Reserved " .. L[278217] .. ". 1 of 2 left. You're the only one so far.")
        h.assertEq(tell("!reserve " .. L[278202], "Zed Zeta"),
            "Reserved " .. L[278202] .. ". 0 of 2 left. Also reserved by Legs Behindhead x2.")
        h.assertEq(tell("!cancel", "Zed Zeta"), "Removed " .. L[278202] .. ". 1 of 2 left.")
        h.assertEq(chat("PARTY", "!reserves dream blade", "Zed Zeta"), L[278202] .. ": Legs Behindhead x2")
        h.assertEq(tell("!reserves", "Zed Zeta"), L[278202] .. ": Legs Behindhead x2\n" .. L[278217] .. ": Zed Zeta")
        h.assertEq(tell("!reserves " .. L[278271]), L[278271] .. ": nobody.")

        h.assertEq(tell("!cancel"), "Removed " .. L[278202] .. ". 1 of 2 left.")
        h.assertEq(tell("!cancel moon"), "You don't have a reserve like that. Whisper !reserve with the item link or part of its name.")
        h.assertEq(tell("!cancel " .. L[278271]), L[278271] .. ": You don't have that one.")
        h.assertEq(tell("!cancel " .. L[278202] .. " x2"), "Removed " .. L[278202] .. ". 2 of 2 left.")
        h.assertEq(tell("!cancel"), "You have no reserves to cancel.")

        h.assertEq(tell("!reserve " .. L[278208]), L[278208] .. ": That item can't be reserved.")
        h.assertEq(tell("!reserve dream"), "2 items match: " .. L[278202] .. ", " .. L[278217] .. ". Use more of the name, or link it.")
        h.assertTrue(tell("!reserve zzzz"):find("I found nothing called that in Hyjal Summit", 1, true) ~= nil)
        h.assertTrue(tell("!reserve |Tevil|t"):find("I couldn't read that", 1, true) ~= nil)
        h.assertEq(tell("!pull 10"), "", "someone else's command")
        h.assertEq(tell("reserve me a spot"), "", "just talking")
        h.assertEq(tell("remove me pls"), "")
        h.assertEq(chat("RAID", "reserve " .. L[278202]), "", "group chat needs the !")
        h.assertEq(tell("!reserve " .. L[278202], "Stranger Danger"), "", "not in the group")
        h.assertEq(picks(sr, sheet), "")

        h.assertTrue(tell("!opt out"):find("no reserves for you", 1, true) ~= nil)
        h.assertTrue(tell("!opt in"):find("picking again", 1, true) ~= nil)

        assert(lr.SetOpen(false))
        h.assertEq(tell("!reserve " .. L[278202]), "Picks are closed right now.")
        h.assertEq(tell("!cancel"), "Picks are closed right now.")
        h.assertEq(tell("!reserves"), L[278217] .. ": Zed Zeta", "still answers questions")
        assert(sr.SetListening(true))
        h.assertTrue(tell("!reserve " .. L[278202]):find("I got your request for Dream Blade", 1, true) ~= nil, "back to asking")
        h.assertEq(#sr.requests, 1)
    end)

    test("chat commands: a sheet without doubles, names that load late, and a flood", function()
        local sr, lr, sheet = start(1, { allow_double = false })
        assert(lr.SetOpen(true))
        h.assertEq(tell("!reserve " .. L[278202] .. " x2"),
            "Reserved " .. L[278202] .. ". 1 of 2 left. You're the only one so far.\n" .. L[278202] .. ": You already have that one.")
        local late = WowStub.items[278271]
        WowStub.items[278271] = nil
        WowStub.pendingTimers = {}
        h.assertEq(tell("!reserve moon ring"), "", "waits for the name")
        WowStub.items[278271] = late
        for _, timer in ipairs(WowStub.pendingTimers) do timer.callback() end
        WowStub.pendingTimers = nil
        h.assertEq(picks(sr, sheet), "278202,278271")

        SideQuest.ReserveChat.Reset()
        WowStub.chatLog = {}
        for _ = 1, 30 do WowStub.FireEvent("CHAT_MSG_WHISPER", "!myreserves", "Zed Zeta", "", "", "", "") end
        h.assertEq(#WowStub.chatLog, 8)
    end)

    test("extra reserves: one player gets more, in chat and in either addon", function()
        local sr, lr, sheet = start(1)
        assert(lr.SetOpen(true))
        WowStub.addonMessages = {}
        assert(sr.AddExtra(sheet, LEGS, 1))
        h.assertEq(#WowStub.addonMessages, 1, "only that player's window changes")
        h.assertEq(WowStub.addonMessages[1].target, "Legs Behindhead")
        local _, p = SideQuest.LootReserve.Decode(WowStub.addonMessages[1].message)
        h.assertEq(p[4], "Legs Behindhead=3,3")
        tell("!reserve " .. L[278202] .. " x4")
        h.assertEq(picks(sr, sheet), "278202,278202,278202")
        tell("!reserve " .. L[278202] .. " x4", "Zed Zeta")
        h.assertEq(picks(sr, sheet, ZED), "278202,278202", "nobody else")
        assert(sr.AddExtra(sheet, LEGS, -1))
        h.assertEq(#sr.EntryFor(sheet, LEGS).items, 3, "their picks stay")
        h.assertEq(tell("!myreserves"), "Your reserves: " .. L[278202] .. " x3. 0 of 2 left.")
        assert(sr.AddExtra(sheet, ZED, 1))
        assert(sr.Import({ v = 1, code = "abcdefgh", title = "Hyjal", raid = "Hyjal Summit", size = 20, reserves = 2,
            allow_double = true, entries = { { name = ZED, items = { 278217 } } } }, sheet))
        h.assertEq(sr.PickLimit(sr.ActiveSheet(), nil, ZED), 3, "the website's copy doesn't drop it")
        h.assertEq(sr.PickLimit(sr.ActiveSheet()), 2)
    end)

    test("locked picks: players can add up to their limit but not take back, unless the leader unlocks them", function()
        local sr, lr, sheet = start(1)
        assert(lr.SetOpen(true))
        sr.ToggleKeep(sheet)
        h.assertEq(tell("!reserve " .. L[278202]),
            "Reserved " .. L[278202] .. ". 1 of 2 left. You're the only one so far. Picks are locked once made, so ask me to change one.")
        h.assertEq(tell("!cancel"), L[278202] .. ": Your picks are locked in.")
        local function ask(op, id)
            WowStub.addonMessages = {}
            WowStub.FireEvent("CHAT_MSG_ADDON", "LootReserve1", lr.Encode(op, id), "WHISPER", "Legs Behindhead")
            local _, p = lr.Decode(WowStub.addonMessages[1].message)
            return p[2] .. " " .. p[3]
        end
        h.assertEq(ask(10, 278202), "8 1", "LootReserve's code for locked in")
        local _, again = lr.Decode(WowStub.addonMessages[2].message)
        h.assertEq(again[4], "Legs Behindhead=1,2", "the other pick stays open there")
        h.assertEq(ask(7, 278217), "0 #", "the last pick locks its window")
        h.assertEq(ask(7, 278271), "9 #")
        h.assertEq(picks(sr, sheet), "278202,278217")

        WowStub.addonMessages = {}
        assert(sr.ToggleFreed(sheet, LEGS))
        local _, p = lr.Decode(WowStub.addonMessages[1].message)
        h.assertEq(p[4], "Legs Behindhead=0,2", "its window opens up again")
        h.assertEq(tell("!cancel"), "Removed " .. L[278217] .. ". 1 of 2 left.")
        assert(sr.ToggleFreed(sheet, LEGS))
        h.assertEq(tell("!cancel"), L[278202] .. ": Your picks are locked in.")
        assert(sr.ChangePick(sheet, { id = 278202 }, LEGS, true))
        h.assertEq(picks(sr, sheet), "", "the leader still can")
        sr.ToggleKeep(sheet)
        tell("!reserve " .. L[278202])
        h.assertEq(tell("!cancel"), "Removed " .. L[278202] .. ". 2 of 2 left.")
    end)

    -- Legs is the master looter, Warren leads and has the sheet.
    local function asLooter()
        local sr, lr = start(2)
        WowStub.lootMethod, WowStub.masterRaidIndex = 2, 2
        WowStub.FireEvent("CHAT_MSG_ADDON", "LootReserve1", lr.Encode(4, true, 50, true, "Legs Behindhead=2,2;Zed Zeta=2,2",
            "60020", "0.00", 0, "", "", true, false, 1, "", 3, 3), "WHISPER", "Warren Buffetts")
        h.assertEq(lr.View().host, LEAD)
        WowStub.addonMessages, WowStub.pendingTimers = {}, {}
        return sr, lr
    end

    test("whispering the master looter reaches the leader's sheet, and the leader answers", function()
        asLooter()
        h.assertEq(tell("!reserve " .. L[278202], "Zed Zeta"), "")
        local passed = WowStub.addonMessages
        h.assertTrue(#passed > 0)
        for _, m in ipairs(passed) do h.assertEq(m.target .. m.prefix, "Warren BuffettsSideQuest1") end
        local group = #passed
        h.assertEq(chat("RAID", "!reserve " .. L[278202], "Zed Zeta"), "", "the leader reads group chat itself")
        h.assertEq(#passed, group)
        tell("have you got a summon?", "Zed Zeta")
        h.assertEq(#passed, group, "only commands are passed on")

        WowStub.lootMethod, WowStub.masterRaidIndex = nil, nil
        local sr, lr, sheet = start(1)
        assert(lr.SetOpen(true))
        local function deliver(sender)
            WowStub.chatLog, WowStub.addonMessages = {}, {}
            for _, m in ipairs(passed) do WowStub.FireEvent("CHAT_MSG_ADDON", m.prefix, m.message, "WHISPER", sender) end
        end
        deliver("Legs Behindhead")
        h.assertEq(picks(sr, sheet, ZED), "", "only the leader or master looter may pass picks on")
        WowStub.lootMethod, WowStub.masterRaidIndex = 2, 2
        deliver("Legs Behindhead")
        h.assertEq(picks(sr, sheet, ZED), "278202")
        h.assertEq(WowStub.chatLog[1].target, ZED)
        local got
        for _, m in ipairs(WowStub.addonMessages) do if m.message:find("^SR_GOT") then got = m end end
        h.assertEq(got.target, "Legs Behindhead")
        for _, bad in ipairs({ "", "{", "[]", "{\"id\":1}", "{\"id\":1,\"player\":\"Nobody-Here\",\"text\":\"!cancel\"}",
            "{\"id\":\"x\",\"player\":\"Zed-Zeta\",\"text\":\"!cancel\"}" }) do
            WowStub.FireEvent("CHAT_MSG_ADDON", "SideQuest1", "SR_ASK|1|1|" .. bad, "WHISPER", "Legs Behindhead")
        end
        h.assertEq(picks(sr, sheet, ZED), "278202")
    end)

    test("a leader on LootReserve can't take it second-hand, so the player is told whom to whisper", function()
        asLooter()
        tell("!reserve " .. L[278202], "Zed Zeta")
        local timer = WowStub.pendingTimers[#WowStub.pendingTimers]
        timer.callback()
        h.assertEq(WowStub.chatLog[1].msg, "I'm not the one taking picks. Whisper that to Warren Buffetts instead.")
        h.assertEq(WowStub.chatLog[1].target, ZED)

        WowStub.pendingTimers = {}
        tell("!reserve " .. L[278202], "Zed Zeta")
        local id = WowStub.addonMessages[#WowStub.addonMessages].message:match('"id":(%d+)')
        WowStub.FireEvent("CHAT_MSG_ADDON", "SideQuest1", "SR_GOT|1|1|" .. id, "WHISPER", "Zed Zeta")
        WowStub.FireEvent("CHAT_MSG_ADDON", "SideQuest1", "SR_GOT|1|1|" .. id, "WHISPER", "Warren Buffetts")
        WowStub.pendingTimers[#WowStub.pendingTimers].callback()
        h.assertEq(#WowStub.chatLog, 0, "the leader has it")
    end)

    test("hard reserves are spelled out in the instructions, the rules and each boss post", function()
        local sr, _, sheet = start(1)
        local kind = sr.KINDS[4] -- BoE epics
        WowStub.items[278217].quality, WowStub.items[278217].bindType = 4, 2
        local real = kind.test
        kind.test = function(id) return id == 278217 end
        local ok, err = pcall(function()
            sr.ToggleKind(sheet, "boe")
            local boss, other
            for _, b in ipairs(SideQuest.Data.RAID_DROPS["Hyjal Summit"]) do
                for _, id in ipairs(b.items) do
                    if id == 278208 then boss = b.name elseif id == 278217 then other = b.name end
                end
            end
            local function posted(fn)
                WowStub.chatLog = {}
                assert(fn())
                local out = {}
                for i, m in ipairs(WowStub.chatLog) do out[i] = m.msg; h.assertTrue(#m.msg <= 255) end
                return "\n" .. table.concat(out, "\n") .. "\n"
            end
            local all = posted(function() return sr.PostLinks(sheet) end)
            h.assertTrue(all:find("\nHARD RESERVED: all BoE epics, " .. L[278208] .. "\n", 1, true) ~= nil, all)
            local pull = posted(function() return sr.PostBoss(boss) end)
            h.assertTrue(pull:find("\n" .. boss .. " - HARD RESERVED: ", 1, true) == 1 and pull:find(L[278208], 1, true) ~= nil, pull)
            h.assertTrue(not pull:find("No reserves", 1, true))
            pull = posted(function() return sr.PostBoss(other) end)
            h.assertTrue(pull:find(L[278217], 1, true) ~= nil, "taken by a type rule, not on the item list")
            sr.SetBossDown(sheet, boss, true)
            h.assertTrue(not table.concat(sr.HardLines(sheet)):find(L[278208], 1, true), "that boss is dead")
            for _, b in ipairs(SideQuest.Data.RAID_DROPS["Hyjal Summit"]) do
                for _, id in ipairs(b.items) do if not sheet.hard_reserves[id] then assert(sr.ChangePick(sheet, { id = id })) end end
            end
            h.assertEq(#sr.HardLines(sheet), 4)
            h.assertTrue(sr.HardLines(sheet)[4]:find("There's more than fits here", 1, true) ~= nil)
        end)
        kind.test = real
        if not ok then error(err, 0) end
    end)

    test("a hard reserved type has its own reason, and the general one only covers the rest", function()
        local sr, _, sheet = start(1)
        local cheap = 99100
        WowStub.items[cheap] = { name = "Green Belt", quality = 2, link = "|cff1eff00|Hitem:99100|h[Green Belt]|h|r" }
        sr.SetWhy(sheet, "hr", "Tank progression")
        sr.CycleKind(sheet, "crystals")
        sr.CycleKind(sheet, "cheap")
        h.assertEq(sr.HardLabel(sheet, cheap), "Hard reserved (Tank progression)")
        sr.SetWhy(sheet, "cheap", "repair gold")
        h.assertEq(sr.HardLabel(sheet, cheap), "Hard reserved (repair gold)")
        h.assertEq(sr.HardLines(sheet)[1],
            "HARD RESERVED (Tank progression): all crystals & mats, all greens & blues (repair gold), " .. L[278208])
        sr.SetWhy(sheet, "crystals", "repair bots")
        assert(sr.SetItemRule(sheet, 278208, "note", "for our healer"))
        h.assertEq(sr.HardLines(sheet)[1],
            "HARD RESERVED: all crystals & mats (repair bots), all greens & blues (repair gold), " .. L[278208] .. " (for our healer)")
        h.assertEq(sr.HardLabel(sheet, 278208), "Hard reserved (for our healer)")
        sr.SetWhy(sheet, "cheap", " ")
        h.assertEq(sr.HardLabel(sheet, cheap), "Hard reserved (Tank progression)", "an empty one goes back to the general reason")
    end)

    test("disenchant is its own mark, with a reason, in every post", function()
        local sr, _, sheet = start(1)
        sr.SetWhy(sheet, "hr", "  repair bots |cff(and) flasks ")
        h.assertEq(sheet.why.hr, "repair bots cffand flasks")
        sr.SetWhy(sheet, "hr", "repair bots and flasks")
        sr.SetWhy(sheet, "de", "shards for the group")
        assert(sr.CycleItem(sheet, { id = 278271 }))
        assert(sr.CycleItem(sheet, { id = 278271 }))
        sr.CycleKind(sheet, "cheap")
        sr.CycleKind(sheet, "cheap")
        sr.CycleKind(sheet, "patterns")
        local lines = sr.HardLines(sheet)
        h.assertEq(lines[1], "HARD RESERVED (repair bots and flasks): all patterns & recipes, " .. L[278208])
        h.assertEq(lines[2], "FOR DISENCHANT (shards for the group): all greens & blues, " .. L[278271])
        h.assertEq(sr.HardLabel(sheet, 278271), "For disenchant (shards for the group)")
        for _, b in ipairs(SideQuest.Data.RAID_DROPS["Hyjal Summit"]) do
            for _, id in ipairs(b.items) do
                if id == 278271 then
                    WowStub.chatLog = {}
                    assert(sr.PostBoss(b.name))
                    h.assertTrue(WowStub.chatLog[1].msg:find(b.name .. " - FOR DISENCHANT (shards for the group): " .. L[278271], 1, true) == 1)
                end
            end
        end
        local update = SideQuest.Codec.DecodeSR and SideQuestJSON.encode(sheet.rules)
        h.assertTrue(not update:find("cheap", 1, true), "the website doesn't know that type")
        h.assertTrue(sheet.hard_reserves[278271], "nobody can reserve it there either")

        -- The website's copy replaces the picks, not the marks it can't hold.
        assert(sr.Import({ v = 1, code = "abcdefgh", raid = "Hyjal Summit", reserves = 2, allow_double = true,
            hard_reserves = { 278271 }, entries = {} }, sheet))
        local new = sr.ActiveSheet()
        h.assertEq(sr.Fate(new, 278271), "de")
        h.assertEq(sr.Fate(new, 278208), nil)
        WowStub.items[1234] = { name = "Green Belt", quality = 2 }
        h.assertEq(sr.Fate(new, 1234), "de")
        h.assertTrue(sr.IsHard(new, 1234))
        assert(sr.CycleItem(new, { id = 278271 }))
        h.assertTrue(not new.hard_reserves[278271] and not new.de[278271])
        sr.CycleKind(new, "cheap")
        h.assertEq(sr.Fate(new, 1234), nil)
    end)

    test("an item can take no reserves at all, so everyone rolls", function()
        local sr, lr, sheet = start(1)
        local item, boss = { id = 278271 }, nil
        for _, b in ipairs(SideQuest.Data.RAID_DROPS["Hyjal Summit"]) do
            for _, id in ipairs(b.items) do if id == item.id then boss = boss or b.name end end
        end
        assert(sr.SetItemRule(sheet, item.id, "note", "one mount each"))
        for _ = 1, 3 do assert(sr.CycleItem(sheet, item)) end
        h.assertTrue(sr.IsOpen(sheet, item.id) and not sr.IsHard(sheet, item.id) and not sheet.de[item.id])
        local ok, reason = sr.ChangePick(sheet, item, LEGS)
        h.assertTrue(not ok and reason:find("No reserves", 1, true) == 1, reason)
        assert(lr.SetOpen(true))
        ok, reason = lr.Take(LEGS, item.id)
        h.assertTrue(not ok and reason:find("Everyone rolls", 1, true) ~= nil, reason)

        local line = "NO RESERVES, EVERYONE ROLLS: " .. L[278271] .. " (one mount each)"
        local lines = sr.HardLines(sheet)
        h.assertEq(lines[#lines], line)
        WowStub.chatLog = {}
        assert(sr.PostBoss(boss))
        local posted = false
        for _, m in ipairs(WowStub.chatLog) do posted = posted or m.msg == boss .. " - " .. line end
        h.assertTrue(posted, "called out before the pull")

        -- To the website and back.
        local payload = { v = 1, code = "abcdefgh", raid = "Hyjal Summit", reserves = 2, hard_reserves = {}, entries = {},
            limits = { v = 1, items = { { id = item.id, open = true } } } }
        assert(sr.Import(payload, sheet))
        local new = sr.ActiveSheet()
        h.assertTrue(sr.IsOpen(new, item.id))
        local with = sr.PicksKey(payload)
        payload.limits.items[1].open = nil
        h.assertTrue(with ~= sr.PicksKey(payload), "a change the sync has to notice")

        -- One more click takes it back. Hard reserving it by hand comes first and clears the mark.
        assert(sr.CycleItem(new, item))
        h.assertTrue(not sr.IsOpen(new, item.id) and new.itemRules[item.id] == nil)
        assert(sr.ChangePick(new, item, LEGS))
        assert(sr.ChangePick(new, item, LEGS, true))
        assert(sr.SetItemRule(new, item.id, "open", true))
        assert(sr.ChangePick(new, item))
        h.assertTrue(sr.IsHard(new, item.id) and not sr.IsOpen(new, item.id))
        assert(sr.ChangePick(new, item, nil, true))
        h.assertTrue(not sr.IsOpen(new, item.id), "the old mark is gone")
    end)

    test("Players: extra SR and unlock for the named player", function()
        local sr, _, sheet = start(1)
        SideQuest.UI.main = nil
        WowStub.inCombat = false
        assert(sr.ChangePick(sheet, { id = 278202 }, LEGS))
        SideQuest.UI.Show()
        SideQuest.UI.ShowTab("Reserves")
        WowStub.ReservesTab("players")
        local page = SideQuest.UI.panels.Reserves.manager
        local function click(b) b:GetScript("OnClick")(b) end
        local function rowWith(text)
            for _, r in ipairs(page.rows) do
                if r:IsShown() and (r.text:GetText() or ""):find(text, 1, true) then return r end
            end
        end
        click(rowWith("Dream Blade").choose)
        h.assertEq(page.player:GetText(), LEGS)
        page.player:GetScript("OnTextChanged")(page.player)
        click(rowWith("2 SR").first)
        h.assertEq(sr.PickLimit(sheet, nil, LEGS), 3)
        h.assertEq(rowWith("Dream Blade").slot:GetText(), "1/3")
        h.assertTrue(rowWith("lock once made") == nil)
        sr.ToggleKeep(sheet)
        page:Refresh()
        click(rowWith("lock once made").first)
        h.assertTrue(not sr.IsKept(sheet, LEGS))
        click(rowWith("3 SR, 1 of them extra").last)
        h.assertEq(sr.PickLimit(sheet, nil, LEGS), 2)
    end)
end
