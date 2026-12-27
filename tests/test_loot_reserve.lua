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
        h.assertEq(rowFor(278208).who:GetText(), "Hard reserved")
        h.assertTrue(not rowFor(278208).pick:IsShown())
        click(rowFor(278202).pick)
        h.assertEq(sr.EntryFor(s, LEAD).items[1], 278202)
        h.assertEq(rowFor(278202).last.label:GetText(), "Remove")
        h.assertEq(page.rows[1].heading:GetText(), "Your picks")
        click(rowFor(278217).last)
        h.assertTrue(s.hard_reserves[278217])
        click(rowFor(278202).last)
        h.assertEq(sr.EntryFor(s, LEAD), nil)
        h.assertEq(page.open.label:GetText(), "Open picks to raid")
        click(page.open)
        h.assertTrue(lr.IsOpen())
        h.assertEq(page.open.label:GetText(), "Close picks")
        page.search:SetText("278271")
        page.search:GetScript("OnTextChanged")(page.search)
        h.assertTrue(rowFor(278271) ~= nil and rowFor(278217) == nil)
    end)
end
