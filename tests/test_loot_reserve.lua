-- tests/test_loot_reserve.lua
-- Picking reserves in game over LootReserve's own messages (SideQuest/LootReserve.lua). The strings in
-- fixtures/loot_reserve.txt were sent by LootReserve 2026-12-27 itself.

return function(h)
    local LEAD, LEGS, ZED = "Warren-Buffetts", "Legs-Behindhead", "Zed-Zeta"
    local RAID = { { name = "Warren", realm = "Buffetts", class = "WARRIOR", guid = "Player-1-LR1" },
        { name = "Legs", realm = "Behindhead", class = "PALADIN", guid = "Player-1-LR2" },
        { name = "Zed", realm = "Zeta", class = "MAGE", guid = "Player-1-LR3" } }
    local realItems = WowStub.items
    local realLeader, realExists = UnitIsGroupLeader, C_Item.DoesItemExistByID

    local function start(who)
        h.resetAddon()
        WowStub.SetForever(true)
        SideQuest.LootReserve.Reset()
        WowStub.SetRaid(RAID)
        WowStub.SetUnit("player", RAID[who])
        WowStub.isGroupLeader = who == 1
        UnitIsGroupLeader = function(unit) return (UnitName(unit)) == "Warren" end
        C_Item.DoesItemExistByID = function() return true end
        WowStub.items = setmetatable({}, { __index = realItems })
        WowStub.FireEvent("GROUP_ROSTER_UPDATE")
        WowStub.addonMessages = {}
        return SideQuest.SoftRes, SideQuest.LootReserve
    end
    local function finish()
        SideQuest.LootReserve.Reset()
        UnitIsGroupLeader, C_Item.DoesItemExistByID = realLeader, realExists
        WowStub.SetForever(false)
        WowStub.isGroupLeader = false
        WowStub.addonMessages = {}
        WowStub.SetRaid({})
        WowStub.items = realItems
    end
    local function test(name, fn)
        h.test(name, function()
            local ok, err = pcall(fn)
            finish()
            if not ok then error(err, 0) end
        end)
    end
    local function hear(sender, op, ...)
        WowStub.FireEvent("CHAT_MSG_ADDON", "LootReserve1", SideQuest.LootReserve.Encode(op, ...), "WHISPER", sender)
    end
    --- What went out since the last call: { { op, params, target, channel } }, multi-part messages joined.
    local function sent()
        local out, parts = {}, nil
        for _, m in ipairs(WowStub.addonMessages) do
            if m.prefix:sub(1, 11) == "LootReserve" then
                h.assertTrue(#m.message <= 255, "the game cuts longer messages")
                local mark = m.message:byte(1)
                local text = mark <= 3 and m.message:sub(2) or m.message
                if mark == 1 then parts = { text }
                elseif mark == 2 then parts[#parts + 1] = text
                else
                    if mark == 3 then parts[#parts + 1] = text; text = table.concat(parts) end
                    local op, params = SideQuest.LootReserve.Decode(text)
                    out[#out + 1] = { op = op, p = params, target = m.target, channel = m.channel }
                end
            end
        end
        WowStub.addonMessages = {}
        return out
    end
    local function find(messages, op, target)
        for _, m in ipairs(messages) do if m.op == op and (not target or m.target == target) then return m end end
    end
    local function sheet(sr, extra)
        local payload = { v = 1, code = "abcdefgh", title = "Hyjal", raid = "Hyjal Summit", size = 20, reserves = 2,
            allow_double = false, items = {}, hard_reserves = { 278208 }, entries = {}, generated_at = "2026-12-27T00:00:00Z" }
        for k, v in pairs(extra or {}) do payload[k] = v end
        assert(sr.Import(payload))
        return sr.ActiveSheet()
    end

    test("open picks: a raider's click lands on the leader's sheet, inside the limit and hard reserves", function()
        local sr, lr = start(1)
        local s = sheet(sr)
        assert(lr.SetOpen(true))
        h.assertTrue(sr.WhisperText(s):find("pick in the SideQuest or LootReserve addon", 1, true) ~= nil)
        local info = find(sent(), 4)
        h.assertEq(info.channel, "RAID")
        h.assertEq(info.p[4], "Warren Buffetts=2,2;Legs Behindhead=2,2;Zed Zeta=2,2")
        h.assertEq(info.p[5], "60020", "LootReserve's number for Hyjal Summit")
        h.assertTrue((";" .. info.p[9] .. ";"):find(";278208=-;", 1, true) ~= nil, "the hard reserve is hidden from its list")

        hear("Legs Behindhead", 7, 278202)
        h.assertEq(sr.EntryFor(s, LEGS).items[1], 278202)
        h.assertEq(sr.EntryFor(s, LEGS).class, "PALADIN")
        local out = sent()
        local answer = find(out, 8, "Legs Behindhead")
        h.assertEq(table.concat(answer.p, " ", 1, 4), "278202 0 1 0", "reserved, 1 left, by their own click")
        h.assertEq(find(out, 9).p[2], "Legs Behindhead", "the raid sees who has it")
        h.assertEq(find(out, 9).channel, "RAID")

        local function refused(id, code)
            hear("Legs Behindhead", 7, id)
            local reply = sent()
            h.assertEq(#reply, 1, "nothing changed, so only they hear")
            h.assertEq(reply[1].p[2], tostring(code))
        end
        refused(278208, 5) -- hard reserved
        refused(278202, 6) -- no doubles on this sheet
        hear("Legs Behindhead", 7, 278217)
        sent()
        refused(278271, 7) -- both used

        hear("Legs Behindhead", 10, 278202)
        h.assertEq(table.concat(sr.EntryFor(s, LEGS).items, ","), "278217")
        h.assertEq(table.concat(find(sent(), 11).p, " ", 1, 4), "278202 0 1 1")
        hear("Legs Behindhead", 10, 278202)
        h.assertEq(find(sent(), 11).p[2], "6", "they don't have it")

        hear("Stranger Danger", 7, 278271)
        h.assertEq(#sent(), 0, "only the group can pick")
        assert(lr.SetOpen(false))
        h.assertTrue(find(sent(), 5) ~= nil)
        hear("Legs Behindhead", 7, 278271)
        h.assertEq(sent()[1].p[2], "3", "closed")
        h.assertEq(#sr.EntryFor(s, LEGS).items, 1)
    end)

    test("open picks: the leader's own edits reach the player, and a new hard reserve reaches everyone", function()
        local sr, lr = start(1)
        local s = sheet(sr)
        assert(lr.SetOpen(true))
        sent()
        assert(sr.ChangePick(s, { id = 278202 }, LEGS))
        h.assertEq(find(sent(), 8, "Legs Behindhead").p[4], "1", "reserved for them, not by them")
        assert(sr.ChangePick(s, { id = 278202 }, LEGS, true))
        h.assertEq(find(sent(), 11, "Legs Behindhead").p[2], "7", "removed by the leader")
        assert(sr.ChangePick(s, { id = 278217 }))
        h.assertTrue((";" .. find(sent(), 4).p[9] .. ";"):find(";278217=-;", 1, true) ~= nil)
        assert(lr.Pick(278202))
        h.assertEq(sr.EntryFor(s, LEAD).items[1], 278202, "the leader picks in the same window")
        h.assertEq(lr.View().left, 1)
        hear("Zed Zeta", 15)
        h.assertEq(find(sent(), 20).p[2], "2", "Zed isn't waited for any more")
    end)

    test("open picks: they survive a /reload, and end with the sheet or the group", function()
        local sr, lr = start(1)
        sheet(sr)
        assert(lr.SetOpen(true))
        local first = find(sent(), 4).p[2]
        lr.Reset() -- /reload keeps only the saved data
        h.assertTrue(not lr.IsOpen())
        WowStub.FireEvent("PLAYER_ENTERING_WORLD")
        h.assertTrue(lr.IsOpen())
        h.assertEq(find(sent(), 4).p[2], first, "the same session")
        sheet(sr, { code = "zyxwvuts" })
        h.assertTrue(not lr.IsOpen())
        h.assertTrue(find(sent(), 6) ~= nil, "the raid's windows are cleared")
        h.assertEq(SideQuestDB.softres.open, nil)
    end)

    test("opening picks tells the raid, and a timer closes them, also after a /reload", function()
        local sr, lr = start(1)
        local s = sheet(sr)
        WowStub.pendingTimers, WowStub.chatLog = {}, {}
        local function run()
            for _ = 1, 5 do
                local due = WowStub.pendingTimers
                WowStub.pendingTimers = {}
                for _, t in ipairs(due) do if t.delay < 60 then t.callback() else table.insert(WowStub.pendingTimers, t) end end
            end
        end
        local function long()
            for _, t in ipairs(WowStub.pendingTimers) do if t.delay >= 60 then return t end end
        end
        assert(lr.SetOpen(true, 300))
        run()
        h.assertEq(WowStub.chatLog[1].channel, "RAID_WARNING")
        h.assertEq(WowStub.chatLog[1].msg, "Soft reserves are open for Hyjal Summit: 2 each, one per item. Closes in 5:00.")
        h.assertEq(WowStub.chatLog[2].channel, "RAID")
        h.assertTrue(WowStub.chatLog[2].msg:find("whisper me !reserve [item]", 1, true) ~= nil)
        h.assertTrue(WowStub.chatLog[4].msg:find("HARD RESERVED: ", 1, true) == 1)
        for _, m in ipairs(WowStub.chatLog) do h.assertTrue(#m.msg <= 255) end
        local info = find(sent(), 4)
        h.assertEq(info.p[6] .. "/" .. info.p[7], "300.00/300", "LootReserve shows the same clock")
        local stale = long()
        h.assertEq(stale.delay, 300)
        lr.Reset() -- /reload
        WowStub.pendingTimers = {}
        WowStub.Advance(100)
        WowStub.FireEvent("PLAYER_ENTERING_WORLD")
        run()
        h.assertEq(lr.Remaining(), 200)
        h.assertEq(find(sent(), 4).p[6], "200.00")
        local again = long()
        h.assertEq(again.delay, 200)
        stale.callback()
        h.assertTrue(lr.IsOpen(), "the timer from before the reload is dead")
        WowStub.chatLog = {}
        again.callback()
        run()
        h.assertTrue(not lr.IsOpen())
        h.assertEq(WowStub.chatLog[1].msg, "Soft reserves are closed for Hyjal Summit. No more picks or changes. 3 players have reserves left over.")
        h.assertEq(WowStub.chatLog[1].channel, "RAID_WARNING")
        WowStub.chatLog = {}
        h.assertTrue(find(sent(), 5) ~= nil)
        assert(lr.SetOpen(true))
        h.assertTrue(WowStub.chatLog[1].msg:find("Soft reserves are open again for Hyjal Summit: ", 1, true) == 1)
        h.assertEq(lr.Remaining(), nil)
        h.assertEq(find(sent(), 4).p[7], "0")
        h.assertEq(s.code, sr.ActiveSheet().code)
        WowStub.pendingTimers = nil
    end)

    test("hidden names: each player only ever gets their own picks", function()
        local sr, lr = start(1)
        local s = sheet(sr)
        assert(sr.ChangePick(s, { id = 278217 }, ZED))
        sr.ToggleBlind(s)
        assert(lr.SetOpen(true))
        local function told(messages)
            for _, m in ipairs(messages) do
                h.assertTrue(m.op == 20 or m.channel == "WHISPER", "opcode " .. m.op .. " went to everyone")
                local all = table.concat(m.p, "|")
                if m.target == "Legs Behindhead" then h.assertTrue(not all:find("278217=", 1, true) and not all:find("Zed", 1, true)) end
                if m.target == "Zed Zeta" then h.assertTrue(not all:find("Legs", 1, true)) end
            end
            return messages
        end
        local opened = told(sent())
        h.assertEq(find(opened, 4, "Legs Behindhead").p[11], "1")
        h.assertEq(find(opened, 4, "Legs Behindhead").p[8], "")
        h.assertEq(find(opened, 4, "Zed Zeta").p[8], "278217=1")
        hear("Legs Behindhead", 7, 278202)
        local out = told(sent())
        h.assertEq(find(out, 9, "Legs Behindhead").p[2], "Legs Behindhead")
        h.assertEq(find(out, 9, "Zed Zeta"), nil)
        hear("Legs Behindhead", 10, 278202)
        h.assertEq(find(told(sent()), 9, "Legs Behindhead").p[2], "")
        h.assertEq(#lr.View().names(278217), 1, "the leader sees them all")
        sr.ToggleBlind(s)
        h.assertEq(find(sent(), 4).channel, "RAID", "shown again to everyone")
    end)

    test("a late group member gets the whole session", function()
        local sr, lr = start(1)
        sheet(sr)
        WowStub.SetRaid({ RAID[1], RAID[2] })
        assert(lr.SetOpen(true))
        sent()
        WowStub.SetRaid(RAID)
        WowStub.FireEvent("GROUP_ROSTER_UPDATE")
        local info = find(sent(), 4, "Zed Zeta")
        h.assertEq(info.p[4], "Zed Zeta=2,2")
    end)

    test("a LootReserve leader's picks: read, used as a sheet, and picked from here", function()
        local sr, lr = start(2)
        local lines = {}
        for line in io.lines("tests/fixtures/loot_reserve.txt") do
            local prefix, channel, hex = line:match("^(%S+) (%S+) (%x+)$")
            lines[#lines + 1] = { prefix, (hex:gsub("%x%x", function(b) return string.char(tonumber(b, 16)) end)), channel }
        end
        for _, m in ipairs(lines) do WowStub.FireEvent("CHAT_MSG_ADDON", m[1], m[2], m[3], "Warren Buffetts") end
        local view = lr.View()
        h.assertEq(view.host, LEAD)
        h.assertTrue(view.accepting and not view.mine)
        h.assertEq(view.raids[1], "Hyjal Summit")
        h.assertEq(view.left .. "/" .. view.max, "2/2")
        h.assertTrue(view.hard(278208) and not view.hard(278202))
        h.assertEq(table.concat(view.names(278202), ","), ZED)
        local s = sr.ActiveSheet()
        h.assertEq(sr.Reservers(s, 278202)[1].character, ZED, "tooltips and drop calls read it like any sheet")
        h.assertEq(sr.Reservers(s, 278202)[1].class, "MAGE")
        h.assertTrue(s.hard_reserves[278208])
        h.assertTrue(not sr.CanExport(s), "nothing to send to the website")

        sent()
        assert(lr.Pick(278217))
        local ask = find(sent(), 7)
        h.assertEq(ask.target, "Warren Buffetts")
        h.assertEq(ask.p[1], "278217")
        hear("Warren Buffetts", 8, 278217, 0, 1, false)
        hear("Warren Buffetts", 9, 278217, "Legs Behindhead", 3, 2)
        h.assertEq(lr.Mine(lr.View(), 278217), 1)
        h.assertEq(lr.View().left, 1)
        h.assertEq(sr.EntryFor(sr.ActiveSheet(), LEGS).items[1], 278217)
        hear("Warren Buffetts", 8, 278208, 5, 1, false)
        h.assertTrue(lr.noteBad and lr.note:find("can't be reserved", 1, true) ~= nil)
        hear("Zed Zeta", 6)
        h.assertTrue(lr.View() ~= nil, "only the host can end it")

        hear("Warren Buffetts", 6)
        h.assertEq(lr.View(), nil)
        h.assertEq(#sr.ActiveSheet().entries, 2, "the picks stay for loot")
        h.assertEq(sr.ActiveSheet().live, nil)
    end)

    test("only the leader or master looter can open picks for you, and today's sheet stays in front", function()
        local sr, lr = start(2)
        local mine = sheet(sr)
        hear("Zed Zeta", 4, true, 50, true, "Legs Behindhead=2,2", "60020", "0.00", 0, "", "", true, false, 1, "", 3, 3)
        h.assertEq(lr.View(), nil)
        hear("Warren Buffetts", 4, true, 50, true, "Legs Behindhead=2,2", "60020", "0.00", 0, "", "", true, false, 1, "", 3, 3)
        h.assertEq(lr.View().host, LEAD)
        h.assertEq(sr.ActiveSheet(), mine, "saved beside it, not over it")
        h.assertEq(#sr.Sheets(), 2)
        hear("Warren Buffetts", 4, true, 60, true, "Legs Behindhead=2,2", "60020", "0.00", 0, "", "", true, false, 1, "", 3, 3)
        h.assertEq(#sr.Sheets(), 2, "a new session replaces the last one's sheet")
    end)

    test("damaged messages are dropped", function()
        local sr, lr = start(1)
        sheet(sr)
        assert(lr.SetOpen(true))
        sent()
        for _, text in ipairs({ "", "7", "7|", "7|6", "7|60|broken", "7|-9|278202|", "x|1|2", "4|abc|def" }) do
            WowStub.FireEvent("CHAT_MSG_ADDON", "LootReserve3", text, "WHISPER", "Legs Behindhead")
        end
        WowStub.FireEvent("CHAT_MSG_ADDON", "LootReserve3", "\003tail without a head", "WHISPER", "Legs Behindhead")
        h.assertEq(#sr.ActiveSheet().entries, 0)
        h.assertEq(#sent(), 0)
    end)

    test("Raid loot: any raid's items by boss, with nobody picking and no sheet", function()
        local _, lr = start(2)
        SideQuest.UI.main = nil
        WowStub.inCombat = false
        h.assertEq(lr.View(), nil)
        local first = SideQuest.Data.RAID_DROPS["Onyxia's Lair"][1].items[1]
        WowStub.items[first] = { name = "Dragon Tooth", quality = 4 }
        SideQuest.Fire("SQ_RESERVES_OPENED")
        local page = SideQuest.UI.panels.Reserves.picker
        local function listed(id)
            for _, r in ipairs(page.rows) do if r:IsShown() and r.item:IsShown() and r.item.itemID == id then return r end end
        end
        page:Open("Onyxia's Lair")
        h.assertEq(page.choose.label:GetText(), "Onyxia's Lair")
        h.assertEq(page.rows[1].heading:GetText(), "Onyxia")
        h.assertTrue(listed(first) and not listed(first).pick:IsShown() and not listed(first).last:IsShown(), "nothing to click")
        h.assertTrue(not page.open:IsShown() and not page.pass:IsShown())
        page.choose:GetScript("OnClick")(page.choose)
        h.assertEq(page.choose.label:GetText(), "Barrow Deeps")
        h.assertTrue(not listed(first) and listed(SideQuest.Data.RAID_DROPS["Barrow Deeps"][1].items[1]))
    end)

    test("an Onyxia sheet reaches LootReserve players with its raid", function()
        local sr, lr = start(1)
        sheet(sr, { raid = "Onyxia's Lair", hard_reserves = {} })
        assert(lr.SetOpen(true))
        h.assertEq(find(sent(), 4).p[5], "60030")
    end)

    -- LootReserve loaded here, with a session of ours in it, the way its Server.lua keeps one.
    local function theirs(sr, lr)
        local server = { said = {} }
        server.CurrentSession = { StartTime = 50, AcceptingReserves = true, Duration = 120.4,
            Settings = { LootCategories = { 60020 }, MaxReservesPerPlayer = 2, Multireserve = 2, Lock = true, Equip = false, Blind = false },
            Members = { ["Legs Behindhead"] = { ReservedItems = { 278202 }, ReservesDelta = 1 },
                ["Zed Zeta"] = { ReservedItems = {}, ReservesDelta = 0 } },
            ItemConditions = { [278208] = { Hidden = true } } }
        local listener
        function server:ResetSession()
            if self.CurrentSession.AcceptingReserves then return end -- "You need to stop loot reserves first"
            self.CurrentSession = nil
            listener()
            return true
        end
        _G.LootReserve = { Server = server, RegisterListener = function(_, _, _, fn) listener = fn end }
        WowStub.FireEvent("PLAYER_ENTERING_WORLD")
        listener()
        WowStub.chatLog = {}
        sent()
        h.assertTrue(sr.ActiveSheet().live and lr.Theirs() ~= nil)
        return server
    end
    local function without(fn)
        return function()
            local ok, err = pcall(fn)
            _G.LootReserve = nil
            if not ok then error(err, 0) end
        end
    end

    test("LootReserve has the picks: the first change here takes them over, with everything it knew", without(function()
        local sr, lr = start(1)
        local server = theirs(sr, lr)
        local s = sr.ActiveSheet()
        server.RequestedRoll = {}
        h.assertTrue(not sr.ChangePick(s, { id = 278202 }, LEGS, true), "not in the middle of its roll")
        h.assertTrue(server.CurrentSession ~= nil and server.CurrentSession.AcceptingReserves)
        server.RequestedRoll = nil
        WowStub.pendingTimers = {}
        assert(sr.ChangePick(s, { id = 278217 }, LEGS))
        h.assertEq(server.CurrentSession, nil)
        h.assertEq(sr.ActiveSheet(), s)
        h.assertEq(table.concat(sr.EntryFor(s, LEGS).items, ","), "278202,278217")
        h.assertTrue(not s.live and s.keep and s.hard_reserves[278208] and lr.IsOpen())
        h.assertEq(sr.PickLimit(s, nil, LEGS), 3, "the extra reserve came along")
        h.assertEq(lr.Remaining(), 121)
        h.assertEq(#WowStub.chatLog, 0, "the raid hears nothing new")
        h.assertEq(find(sent(), 4).p[4], "Warren Buffetts=2,2;Legs Behindhead=2,3;Zed Zeta=2,2", "its players carry on with us")
        hear("Zed Zeta", 7, 278202)
        h.assertEq(sr.EntryFor(s, ZED).items[1], 278202)
        WowStub.pendingTimers = nil
        lr.SetOpen(false)
        hear("Warren Buffetts", 6)
        h.assertEq(#sr.ActiveSheet().entries, 2, "no later session throws this sheet away")
    end))

    test("LootReserve has the picks: Whispers, Post instructions and Open picks all work", without(function()
        local sr, lr = start(1)
        SideQuest.UI.main = nil
        WowStub.inCombat = false
        local server = theirs(sr, lr)
        SideQuest.UI.Show()
        SideQuest.UI.ShowTab("Reserves")
        local page = SideQuest.UI.panels.Reserves.manager
        page:Show()
        page:Refresh()
        WowStub.pendingTimers = {}
        page.post:GetScript("OnClick")(page.post)
        h.assertEq(server.CurrentSession, nil)
        h.assertTrue(WowStub.chatLog[1].msg:find("Soft reserves are open for Hyjal Summit: 2 each", 1, true) == 1, WowStub.chatLog[1].msg)
        h.assertEq(page.status:GetText(), "Posted instructions to your group.")
        page:Refresh()
        h.assertEq(page.listen.label:GetText(), "Whispers on")
        WowStub.pendingTimers = nil

        server = theirs(sr, lr)
        assert(lr.SetOpen(true))
        h.assertTrue(server.CurrentSession == nil and lr.IsOpen())
    end))

    test("someone else's picks can't be taken", function()
        local sr, lr = start(1)
        WowStub.lootMethod, WowStub.masterRaidIndex = 2, 2
        hear("Legs Behindhead", 4, true, 50, true, "Legs Behindhead=2,2", "60020", "0.00", 0, "", "", true, false, 1, "", 3, 3)
        h.assertEq(lr.View().host, LEGS)
        local ok, message = sr.ChangePick(sr.ActiveSheet(), { id = 278202 }, ZED)
        h.assertTrue(not ok)
        h.assertEq(message, "Legs Behindhead is taking these picks. Ask them to change one.")
        WowStub.lootMethod, WowStub.masterRaidIndex = nil, nil
    end)

    test("usable only: a mage can't reserve plate, a warrior can", function()
        local sr, lr = start(1)
        local s = sheet(sr)
        sr.ToggleUsable(s)
        WowStub.items[278202] = { name = "Plate Legs", quality = 4, classID = 4, subclassID = 4 }
        assert(lr.SetOpen(true))
        h.assertEq(find(sent(), 4).p[10], "1", "LootReserve filters its own list the same way")
        hear("Zed Zeta", 7, 278202)
        h.assertEq(sent()[1].p[2], "17")
        hear("Legs Behindhead", 7, 278202)
        h.assertEq(sr.EntryFor(s, LEGS).items[1], 278202)
        assert(sr.ChangePick(s, { id = 278202 }, ZED), nil, "the leader can still give it to them")
    end)

    test("hosting from the loot page: set it up, mark an item HR, open", function()
        local sr, lr = start(1)
        SideQuest.UI.main = nil
        WowStub.inCombat = false
        for _, boss in ipairs(SideQuest.Data.RAID_DROPS["Hyjal Summit"]) do
            for _, id in ipairs(boss.items) do WowStub.items[id] = { name = "Drop " .. id, quality = 4 } end
        end
        SideQuestDB.softres.hosting = nil
        SideQuest.Fire("SQ_RESERVES_OPENED")
        local page = SideQuest.UI.panels.Reserves.picker
        local function click(b) b:GetScript("OnClick")(b) end
        page:Open("Hyjal Summit")
        h.assertEq(sr.ActiveSheet(), nil)
        h.assertTrue(page.open:IsShown() and not page.host:IsShown())
        WowStub.ReservesTab("rules")
        h.assertTrue(page.host:IsShown())
        click(page.host.more)
        click(page.host.fewer)
        click(page.host.fewer)
        click(page.host.keep)
        click(page.host.timer)
        h.assertEq(page.host.count:GetText() .. page.host.copies:GetText() .. page.host.timer.label:GetText(),
            "31Timer: 3 min")
        page:Open("Hyjal Summit")
        local rail = {}
        for _, b in ipairs(page.bosses) do if b:IsShown() then rail[b.name:GetText()] = b end end
        local group = SideQuest.Data.RAID_DROPS["Hyjal Summit"][2]
        click(rail[group.name])
        h.assertEq(page.rows[1].heading:GetText(), group.name)
        h.assertTrue(not page.rows[#group.items + 2] or not page.rows[#group.items + 2]:IsShown(), "that boss only")
        click(page.rows[2].hr)
        local s = sr.ActiveSheet()
        click(page.rows[2].hr)
        h.assertEq(page.rows[2].hr.label:GetText(), "Disenchant")
        h.assertTrue(s.de[group.items[1]] and s.hard_reserves[group.items[1]])
        click(page.rows[2].hr)
        h.assertTrue(not s.de[group.items[1]] and not s.hard_reserves[group.items[1]])
        h.assertEq(page.rows[2].hr.label:GetText(), "No reserve")
        h.assertTrue(page.rows[2].who:GetText():find("No reserves, everyone rolls", 1, true) ~= nil)
        h.assertTrue(not page.rows[2].pick:IsShown() and page.rows[2].hr:IsEnabled())
        click(page.rows[2].hr)
        h.assertEq(page.rows[2].hr.label:GetText(), "Reservable")
        h.assertEq(s.itemRules[group.items[1]], nil)
        click(page.rows[2].hr)
        h.assertTrue(s.hard_reserves[group.items[1]], "the first mark starts the sheet")
        h.assertTrue(s.reserves == 3 and not s.allow_double and s.keep)
        h.assertTrue(not lr.IsOpen())
        WowStub.ReservesTab("rules")
        h.assertTrue(page.rules.scroll:IsShown() and not page.scroll:IsShown())
        -- Every single item has a reason of its own here, and so has every type.
        h.assertEq(page.rules.items[1].itemID, group.items[1])
        local why = page.rules.items[1].why
        why:SetText("main tank")
        why:GetScript("OnEditFocusLost")(why)
        h.assertEq(sr.HardLabel(s, group.items[1]), "Hard reserved (main tank)")
        h.assertTrue(not page.rules.kindWhy.crystals:IsShown(), "nothing to explain yet")
        click(page.rules.kinds[2])
        h.assertTrue(page.rules.kindWhy.crystals:IsShown())
        page.rules.kindWhy.crystals:SetText("repair bots")
        page.rules.kindWhy.crystals:GetScript("OnEditFocusLost")(page.rules.kindWhy.crystals)
        h.assertEq(s.why.kinds.crystals, "repair bots")
        for _, box in ipairs({ why, page.rules.kindWhy.crystals }) do box:SetText("") end
        WowStub.ReservesTab("raid")
        WowStub.ReservesTab("rules")
        h.assertEq(why:GetText() .. "/" .. page.rules.kindWhy.crystals:GetText(), "main tank/repair bots", "and they're there next time")
        click(page.rules.kinds[2])
        click(page.rules.kinds[2])
        click(page.rules.late)
        h.assertEq(s.rules.late .. page.rules.late.label:GetText(), "halfHalf the SRs")
        click(page.rules.late)
        click(page.rules.late)
        click(page.rules.late)
        local cheap = page.rules.kinds[5]
        click(cheap)
        click(cheap)
        h.assertEq(cheap.label:GetText(), "Disenchant")
        page.rules.why.de:SetText("shards for the repair bot")
        page.rules.why.de:GetScript("OnEditFocusLost")(page.rules.why.de)
        h.assertEq(s.why.de, "shards for the repair bot")
        click(page.host.less)
        h.assertEq(s.reserves .. s.create.reserves, "22")
        WowStub.pendingTimers = {}
        click(page.open)
        h.assertEq(lr.Remaining(), 180)
        h.assertEq(page.open.label:GetText(), "Close picks (3:00)")
        h.assertEq(#sr.Sheets(), 1)
        s.create = nil
        page:Refresh()
        click(page.host.more)
        h.assertEq(s.reserves, 2, "the website has this sheet: its limit stands")
        h.assertTrue(lr.noteBad)
        WowStub.pendingTimers = nil
        SideQuestDB.softres.hosting = nil
    end)

    test("limits: players per item, copies, classes and bonuses, and what LootReserve is told", function()
        local sr, lr = start(1)
        local s = sheet(sr, { allow_double = true, reserves = 3 })
        s.create = {}
        assert(sr.SetItemRule(s, 278202, "cap", 1))
        assert(sr.SetItemRule(s, 278203, "class", "PALADIN"))
        assert(sr.SetItemRule(s, 278203, "class", "DRUID"))
        assert(sr.SetItemRule(s, 278208, "note", "for (Legs)|cff "))
        assert(sr.SetCopies(s, 2))
        assert(sr.CycleBonus(s, "class:MAGE"))
        assert(lr.SetOpen(true))
        local info = find(sent(), 4)
        h.assertEq(info.p[12], "2", "two of the same at most")
        h.assertTrue(info.p[4]:find("Zed Zeta=4,4", 1, true) ~= nil, info.p[4])
        h.assertTrue(info.p[4]:find("Legs Behindhead=3,3", 1, true) ~= nil, info.p[4])
        local rules = ";" .. info.p[9] .. ";"
        h.assertTrue(rules:find(";278203=%+?C1026;") ~= nil, rules)
        h.assertTrue(not rules:find("L", 1, true), "with doubles its limit would count reserves, not players")
        local function ask(who, id) hear(who, 7, id); return tonumber(sent()[1].p[2]) end
        h.assertEq(ask("Zed Zeta", 278203), 13)
        h.assertEq(ask("Zed Zeta", 278202), 0)
        h.assertEq(ask("Legs Behindhead", 278202), 15)
        h.assertEq(ask("Zed Zeta", 278202), 0, "whoever has it may take a second one")
        h.assertEq(ask("Zed Zeta", 278202), 11)
        h.assertTrue(sr.ChangePick(s, { id = 278202 }, LEGS), "the leader can still add someone")
        h.assertEq(sr.HardLabel(s, 278208), "Hard reserved (for Legscff)")
        assert(sr.SetCopies(s, 1))
        info = find(sent(), 4)
        h.assertTrue((";" .. info.p[9] .. ";"):find(";278202=%+?L1;") ~= nil, info.p[9])
    end)

    test("an item everyone rolls for: LootReserve can't pick it, and SideQuest says why", function()
        local sr, lr = start(1)
        local s = sheet(sr)
        assert(sr.SetItemRule(s, 278271, "open", true))
        assert(lr.SetOpen(true))
        local told = find(sent(), 4).p[9]
        h.assertTrue((";" .. told .. ";"):find(";278271=-N;", 1, true) ~= nil, told)
        hear("Zed Zeta", 7, 278271)
        h.assertEq(tonumber(sent()[1].p[2]), 5)

        lr = select(2, start(2))
        hear("Warren Buffetts", 4, true, 50, true, "Legs Behindhead=2,2", "60020", "0.00", 0, "", told, true, false, 1, "", 3, 3)
        local view = lr.View()
        h.assertTrue(view.openRoll(278271) and not view.hard(278271))
        h.assertTrue(view.hard(278208) and not view.openRoll(278208))
    end)

    test("limits: a class the item itself names, and the role a spec gives", function()
        local sr = start(1)
        local s = sheet(sr)
        WowStub.items[278209] = { name = "Libram", quality = 4 }
        C_TooltipInfo = { GetItemByID = function(id)
            return { lines = { { leftText = "Item" }, { leftText = id == 278209 and "Classes: Paladin, Druid" or "Binds" } } }
        end }
        ITEM_CLASSES_ALLOWED = "Classes: %s"
        h.assertEq(table.concat(sr.Classes(s, 278209) or {}, ","), "PALADIN,DRUID")
        h.assertEq(sr.Blocked(s, { class = "MAGE" }, nil, 278209), "class")
        h.assertEq(sr.Blocked(s, { class = "DRUID" }, nil, 278209), nil)
        C_TooltipInfo, ITEM_CLASSES_ALLOWED = nil, nil
        s.bonus = { ["role:healer"] = 1, ["class:PALADIN"] = 1 }
        local member = { character = LEGS, class = "PALADIN", unit = "raid2", spec = "Holy" }
        h.assertEq(sr.PickLimit(s, nil, LEGS, member), 4)
        member.spec = "Protection"
        h.assertEq(sr.PickLimit(s, nil, LEGS, member), 3)
        s.extra = { [LEGS] = 8 }
        s.bonus["class:PALADIN"] = 8
        h.assertEq(sr.PickLimit(s, nil, LEGS, member), 12, "never more than the website takes")
    end)

    test("limits: there and back through a website update, and an older website leaves them alone", function()
        local sr = start(1)
        local limits = { v = 1, cap = 3, copies = 2, usable = true, cheap = "de", de_kinds = { "boe" },
            why = { hr = "bot", de = "shards", kinds = { boe = "guild bank", cheap = "repair gold" } }, items = { { id = 278202, cap = 1, classes = { "PALADIN" }, note = "tank" },
                { id = 278208, de = true } },
            bonus = { { who = "class", name = "PALADIN", n = 1 }, { who = "player", name = "Legs-Behindhead", n = 2 },
                { who = "role", name = "healer", n = 1 } } }
        local payload = { v = 1, code = "abcdefgh", title = "Hyjal", raid = "Hyjal Summit", size = 20, reserves = 3, allow_double = true,
            items = {}, hard_reserves = { 278208 }, entries = {}, generated_at = "2026-12-27T00:00:00Z", downed_bosses = {},
            rules = { late = "full", hr_kinds = { "boe" } }, limits = limits }
        assert(sr.Import(payload))
        local s = sr.ActiveSheet()
        h.assertEq(sr.Fate(s, 278208), "de")
        h.assertTrue(select(2, sr.KindOn(s, "cheap")) and select(2, sr.KindOn(s, "boe")))
        s.edited = true
        local back = SideQuestJSON.decode(SideQuestBase64.decode(sr.WebsiteExport(s):sub(6)))
        s.edited = nil
        h.assertEq(sr.PicksKey({ limits = back.limits, hard_reserves = back.hard_reserves, rules = back.rules }),
            sr.PicksKey({ limits = limits, hard_reserves = { 278208 }, rules = payload.rules }), "what we send back is the same")
        h.assertTrue(not s.edited)
        limits.bonus[2].name = "Legs Behindhead" -- how the website writes it
        h.assertEq(sr.PicksKey({ limits = back.limits, hard_reserves = back.hard_reserves, rules = back.rules }),
            sr.PicksKey({ limits = limits, hard_reserves = { 278208 }, rules = payload.rules }))
        assert(sr.Import(payload))
        s = sr.ActiveSheet()
        h.assertEq(s.extra[LEGS], 2)
        assert(sr.SetCap(s, 5))
        h.assertTrue(s.edited, "the website gets the change")
        s.edited = false
        payload.limits = nil
        assert(sr.Import(payload))
        s = sr.ActiveSheet()
        h.assertEq(s.cap, 5)
        h.assertEq(s.itemRules[278202].note, "tank")
        h.assertEq(s.why.kinds.boe .. "/" .. s.why.kinds.cheap, "guild bank/repair gold")
        payload.limits = { v = 1 }
        assert(sr.Import(payload))
        s = sr.ActiveSheet()
        h.assertTrue(not s.cap and not s.itemRules[278202] and not s.usable, "cleared on the website")
        payload.limits = { v = 1, cap = "x", copies = -1, why = 3, items = { 1, { id = "a" }, { id = 278202, cap = 99, classes = 4, note = {} } },
            bonus = { false, { who = "class", name = 3, n = 1 }, { who = "boss", name = "x", n = 1 } }, de_kinds = { {} } }
        assert(sr.Import(payload))
        s = sr.ActiveSheet()
        h.assertTrue(not s.cap and not s.copies and not next(s.itemRules) and not next(s.bonus), "damaged input is dropped")
    end)

    test("someone else reserved your item: only when turned on, only to players reserving in chat", function()
        local sr, lr = start(1)
        local s = sheet(sr)
        assert(lr.SetOpen(true))
        assert(lr.Take(ZED, 278202))
        WowStub.whispers = {}
        local said = {}
        local real = SideQuest.SendWhisper
        SideQuest.SendWhisper = function(who, text) said[#said + 1] = who .. ": " .. text end
        hear("Legs Behindhead", 7, 278202)
        h.assertEq(#said, 0)
        assert(lr.Drop(LEGS, 278202))
        SideQuestDB.softres.contested = true
        hear("Legs Behindhead", 7, 278202)
        h.assertEq(#said, 1)
        h.assertTrue(said[1]:find("^Zed%-Zeta: Legs Behindhead also reserved .*2 of you") ~= nil, said[1])
        assert(lr.Drop(LEGS, 278202))
        hear("Legs Behindhead", 7, 278202)
        h.assertEq(#said, 1, "changing your mind doesn't whisper everyone again")
        s.blind = true
        assert(lr.Take(ZED, 278203))
        hear("Legs Behindhead", 7, 278203)
        h.assertEq(#said, 1, "names stay hidden")
        SideQuest.SendWhisper, SideQuestDB.softres.contested = real, nil
    end)

    test("a LootReserve host's roll: the popup, a pass back, the winner", function()
        start(2)
        local W = SideQuest.RollWatch
        WowStub.items[278202] = { name = "Dreampiercer", quality = 4 }
        hear("Zed Zeta", 12, "278202,0", "Legs Behindhead,Legs Behindhead", false, "30.00", 30, "", false, false, false)
        h.assertTrue(not W.Current() or W.Current().id ~= 278202, "only from someone who runs loot")
        hear("Warren Buffetts", 12, "278202,0", "Legs Behindhead,Legs Behindhead", false, "30.00", 30, "", false, false, false)
        local roll = W.Current()
        h.assertEq(roll.id, 278202)
        h.assertTrue(roll.restricted and W.Allowed(LEGS) == 2)
        sent()
        W.Pass()
        local pass = find(sent(), 13)
        h.assertEq(pass.p[1], "278202,0")
        h.assertEq(pass.target, "Warren Buffetts")
        hear("Warren Buffetts", 19, "278202,0", "Zed Zeta", "Legs Behindhead", 88, false, "", false)
        h.assertTrue(roll.closed)
        h.assertEq(roll.results[1].character, "Zed-Zeta")
        hear("Warren Buffetts", 12, "278202,0", "Legs Behindhead", true, "0.00", 0, "Main Spec,Off Spec", false, true, false)
        roll = W.Current()
        h.assertTrue(roll.off and roll.untimed and not roll.restricted and not roll.closed)
        hear("Warren Buffetts", 12, "0,0", "", true, "0.00", 0, "", false, false, false)
        h.assertTrue(roll.closed)
        local pending = {}
        WowStub.pendingTimers = pending
        hear("Warren Buffetts", 12, "278299,0", "Legs Behindhead", true, "30.00", 30, "", false, false, false)
        hear("Warren Buffetts", 12, "0,0", "", true, "0.00", 0, "", false, false, false)
        WowStub.pendingTimers = nil
        WowStub.items[278299] = { name = "Slow", quality = 4 }
        for _, timer in ipairs(pending) do (type(timer) == "table" and (timer.fn or timer.callback or timer[2]) or timer)() end
        h.assertEq(W.Current(), roll, "closed while its item was still loading")
        hear("Warren Buffetts", 12, "278203,0", "Legs Behindhead", true, "30.00", 30, "", false, false, false, "SQ")
        h.assertEq(W.Current(), roll, "a SideQuest host's own chat call covers us")
    end)

    test("auto-roll: only on what you reserved, only when turned on", function()
        start(2)
        local rolled, real = 0, RandomRoll
        RandomRoll = function() rolled = rolled + 1 end
        local function call(custom, who) hear("Warren Buffetts", 12, "278202,0", who, custom, "30.00", 30, "", false, false, false) end
        WowStub.items[278202] = { name = "Dreampiercer", quality = 4 }
        call(false, "Legs Behindhead,Legs Behindhead")
        h.assertEq(rolled, 0)
        SideQuestDB.softres.autoRoll = true
        call(false, "Zed Zeta")
        call(true, "Legs Behindhead")
        h.assertEq(rolled, 0)
        call(false, "Legs Behindhead,Legs Behindhead")
        h.assertEq(rolled, 2)
        RandomRoll, SideQuestDB.softres.autoRoll = real, nil
    end)

    test("Pick items: reserve, hard reserve and remove from the window", function()
        local sr, lr = start(1)
        SideQuest.UI.main = nil
        WowStub.inCombat = false
        local s = sheet(sr)
        for _, bosses in pairs(SideQuest.Data.RAID_DROPS) do
            for _, boss in ipairs(bosses) do
                for _, id in ipairs(boss.items) do
                    WowStub.items[id] = WowStub.items[id] or { name = "Drop " .. id, quality = 4 }
                end
            end
        end
        SideQuest.Fire("SQ_RESERVES_OPENED")
        local page = SideQuest.UI.panels.Reserves.picker
        h.assertTrue(page:IsShown())
        local function rowFor(id)
            for _, r in ipairs(page.rows) do if r:IsShown() and r.item:IsShown() and r.item.itemID == id then return r end end
        end
        local function click(b) b:GetScript("OnClick")(b) end
        h.assertTrue(rowFor(278208).who:GetText():find("Hard reserved", 1, true) ~= nil)
        h.assertTrue(not rowFor(278208).pick:IsShown())
        click(rowFor(278202).pick)
        h.assertEq(sr.EntryFor(s, LEAD).items[1], 278202)
        h.assertEq(rowFor(278202).last.label:GetText(), "Remove")
        h.assertEq(page.rows[1].heading:GetText(), "Your picks")
        h.assertEq(rowFor(278217).hr.label:GetText(), "Reservable")
        click(rowFor(278217).hr)
        h.assertTrue(s.hard_reserves[278217])
        h.assertEq(rowFor(278217).hr.label:GetText(), "Hard reserved")
        click(rowFor(278202).last)
        h.assertEq(sr.EntryFor(s, LEAD), nil)
        h.assertEq(page.open.label:GetText(), "Open picks to raid")
        click(page.open)
        h.assertTrue(lr.IsOpen())
        h.assertEq(page.open.label:GetText(), "Close picks")
        page.search:SetText("278271")
        page.search:GetScript("OnTextChanged")(page.search)
        h.assertTrue(rowFor(278271) ~= nil and rowFor(278217) == nil)
        -- A drop the game hasn't loaded yet: the search asks for its name, then finds it.
        WowStub.items[280603] = { name = "Mossmane Groverunner", quality = 4, uncached = true }
        page.search:SetText("mossman")
        page.search:GetScript("OnTextChanged")(page.search)
        h.assertTrue(rowFor(280603) == nil and WowStub.items[280603].requested)
        WowStub.items[280603].uncached = nil
        page:Refresh()
        h.assertTrue(rowFor(280603) ~= nil)
    end)
end
