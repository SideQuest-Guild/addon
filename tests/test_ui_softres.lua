-- tests/test_ui_softres.lua
-- The Reserves tab: paste + import, the "not in raid / mistyped" and "no
-- reserve" lists with their actions, and the full reserves list.

return function(h)
    local function open()
        h.resetAddon()
        SideQuest.UI.main = nil
        WowStub.inCombat = false
        WowStub.SetUnit("player", { name = "Leader", realm = "Of", class = "PALADIN", guid = "Player-1-UISR001" })
        SideQuest.UI.Show()
        SideQuest.UI.ShowTab("Reserves")
        return SideQuest.UI.panels.Reserves.chamber
    end

    local SR_STRING = (function()
        local f = assert(io.open("tests/fixtures/softres_v1.txt", "r"))
        local str = f:read("*a"):gsub("%s+$", "")
        f:close()
        return str
    end)()

    h.test("Reserves tab: with nothing imported, it says so and names the paste box", function()
        local chamber = open()
        SideQuest.UI.RefreshReserves()
        h.assertTrue(chamber.emptyText:GetText():find("No soft reserve sheet yet", 1, true) ~= nil,
            "names the missing sheet")
        h.assertTrue(chamber.tools:IsShown(), "import is visible without a sheet")
    end)

    h.test("Reserves tab: pasting a SQS1: string and clicking Import loads the sheet header", function()
        local chamber = open()
        chamber.editBox:SetText(SR_STRING)
        chamber.importBtn:GetScript("OnClick")()
        h.assertEq(chamber.editBox:GetText(), "", "the box clears once imported")
        h.assertTrue(chamber.headerText:GetText():find("Hyjal Summit PUG", 1, true) ~= nil, "header names the sheet")
        h.assertTrue(chamber.meta:GetText():find("Locked", 1, true) ~= nil, "header shows locked")
        h.assertTrue(chamber.scroll:IsShown() and chamber.rail:IsShown() and not chamber.tools:IsShown())
        WowStub.ReservesTab("sheets")
        h.assertTrue(chamber.tools:IsShown() and not chamber.scroll:IsShown() and not chamber.rail:IsShown())
        WowStub.ReservesTab("raid")
        h.assertTrue(chamber.rail:IsShown() and chamber.scroll:IsShown())
    end)

    h.test("Reserves: send existing edits and subsequent raid changes through either Companion scope", function()
        local c = open()
        local sr = SideQuest.SoftRes
        local function click(button) button:GetScript("OnClick")(button) end
        local function decode(str)
            h.assertEq(str:sub(1, 5), "SQR1:")
            return SideQuestJSON.decode(SideQuestBase64.decode(str:sub(6)))
        end
        WowStub.SetRaid({ { name = "Leader", realm = "Of", class = "PALADIN", guid = "Player-1-UISR001" } })
        WowStub.isGroupLeader = true
        local base = { v = 1, code = "testwing", title = "Wing", raid = "Hyjal Summit", size = 20,
            generated_at = "2026-12-22T11:09:17.134Z", entries = { { name = "Leader-Of", items = { 278208 } } },
            hard_reserves = { 278202 }, allow_double = true }
        assert(sr.Import(base))
        local sheet = sr.ActiveSheet()
        assert(sr.ChangePick(sheet, { id = 278208 }, "Leader-Of"))
        click(c.orderBtn)
        click(c.plan.rows[2].up)
        click(c.plan.rows[2].include)
        click(c.orderBtn)
        sr.SetBossDown(sheet, "Ancient of Decay", true)
        h.assertTrue(sr.PendingUpload() ~= nil, "a sheet you run syncs without being asked")
        WowStub.ReservesTab("sheets")
        h.assertTrue(c.outgoing:IsShown())
        local manual = decode(c.outgoing.box:GetText())
        h.assertEq(manual.generated_at, base.generated_at)
        h.assertEq(manual.entries[1].items[2], 278208)
        h.assertEq(manual.entries[1].name, "Leader-Of")
        h.assertEq(manual.hard_reserves[1], 278202)
        h.assertEq(manual.downed_bosses[1], "Ancient of Decay")
        h.assertEq(manual.boss_plan.order[1], "Ancient of Decay")
        h.assertEq(manual.boss_plan.skipped[1], "Bandalar")
        WowStub.isOfficer = false
        WowStub.FireEvent("PLAYER_LOGOUT")
        local first = decode(SideQuest.Codec.DecodeExport(SideQuestDB.lastExport).softres_update)
        h.assertEq(first.seq, manual.seq)
        h.assertEq(first.code, "testwing")
        sr.SetBossDown(sheet, "Ancient of Decay", false)
        assert(sr.ChangePick(sheet, { id = 278202 }, nil, true))
        WowStub.isOfficer = true
        WowStub.FireEvent("PLAYER_LOGOUT")
        local second = decode(SideQuest.Codec.DecodeExport(SideQuestDB.lastExport).softres_update)
        h.assertTrue(second.seq > first.seq)
        h.assertEq(second.revived_bosses[1], "Ancient of Decay")
        h.assertEq(#second.downed_bosses, 0)
        h.assertEq(#second.hard_reserves, 0)
        click(c.outgoing.toggle)
        h.assertEq(sr.PendingUpload(), nil)
        click(c.outgoing.toggle)
        base.downed_bosses = { "Bandalar" }
        h.assertTrue(not sr.Import(base))
        assert(sr.Import(base, sheet))
        h.assertEq(sr.PendingUpload(), nil)
        h.assertTrue(sr.ActiveSheet().route.down.Bandalar)
        h.assertTrue(sr.ActiveSheet().route.folded.Bandalar)
        h.assertEq(sr.ActiveSheet().route.down["Ancient of Decay"], nil)
        assert(sr.NewSheet(2))
        h.assertTrue(not c.outgoing:IsShown())
        h.assertEq(sr.PendingUpload(), nil)
    end)

    h.test("Reserves tabs: same names and places on every page, one page open at a time", function()
        local chamber = open()
        chamber.editBox:SetText(SR_STRING)
        chamber.importBtn:GetScript("OnClick")()
        local panel = SideQuest.UI.panels.Reserves
        local function row()
            local out = {}
            for _, key in ipairs({ "raid", "picks", "players", "rules", "history", "sheets", "options" }) do
                local tab = panel.strip.tabs[key]
                out[#out + 1] = tab.label:GetText() .. (tab:IsShown() and "" or "-")
            end
            return table.concat(out, ",")
        end
        local names = "Raid,Pick items,Players,Rules,History,Sheets,Options"
        local open_ = {
            raid = function() return chamber.scroll end, picks = function() return panel.picker.scroll end,
            players = function() return panel.manager end, rules = function() return panel.picker.rules.scroll end,
            history = function() return panel.history end, sheets = function() return chamber.tools end,
            options = function() return chamber.options end,
        }
        for key in pairs(open_) do
            WowStub.ReservesTab(key)
            h.assertEq(row(), names)
            for other, frame in pairs(open_) do
                h.assertEq(frame():IsVisible(), other == key, other .. " while " .. key .. " is open")
                h.assertEq(panel.strip.tabs[other].on:IsShown(), other == key)
            end
        end
    end)

    h.test("Reserves tab: a second paste updates the active sheet instead of adding a duplicate", function()
        local chamber = open()
        local original = SideQuest.Codec.DecodeSR(SR_STRING)
        original.entries = {}
        assert(SideQuest.SoftRes.Import(original))
        h.assertEq(chamber.importBtn.label:GetText(), "Import / Update")
        chamber.editBox:SetText(SR_STRING)
        chamber.importBtn:GetScript("OnClick")()
        h.assertTrue(chamber.importResult:GetText():find("Updated:", 1, true) ~= nil)
        h.assertEq(#SideQuest.SoftRes.Sheets(), 1)
        h.assertEq(#SideQuest.SoftRes.ActiveSheet().entries, #SideQuest.Codec.DecodeSR(SR_STRING).entries)
    end)

    h.test("Reserves: review a raider's whisper, approve it, then set and remove a local HR without the website", function()
        local chamber = open()
        WowStub.SetForever(true)
        WowStub.isGroupLeader = true
        WowStub.SetRaid({
            { name = "Leader", realm = "Of", class = "PALADIN", guid = "Player-1-UISR001" },
            { name = "Blue", realm = "Moon", class = "MAGE", guid = "Player-1-UISR002" },
        })
        local sr = SideQuest.SoftRes
        WowStub.items = { [100] = { name = "Test Blade" }, [101] = { name = "Test Mask" } }
        chamber.newSheet.choice = false
        chamber.newSheet.start:GetScript("OnClick")()
        WowStub.ReservesTab("players")
        local page = SideQuest.UI.panels.Reserves.manager
        local sheet = sr.ActiveSheet()
        h.assertEq(sheet.reserves, 2)
        h.assertTrue(not sr.CanExport(sheet), "another group's sheet stays in the addon")
        page.post:GetScript("OnClick")()
        h.assertTrue(WowStub.chatLog[#WowStub.chatLog].msg:find("!sr", 1, true) ~= nil)
        SideQuest.Fire("CHAT_MSG_WHISPER", "!sr 100", "Not Here")
        SideQuest.Fire("CHAT_MSG_WHISPER", "!hr 101", "Blue Moon")
        SideQuest.Fire("CHAT_MSG_WHISPER", "hey there", "Blue Moon")
        SideQuest.Fire("CHAT_MSG_WHISPER", "!sr |cffa335ee|Hitem:100::::::::|h[Test Blade]|h|r", "Blue Moon")
        h.assertEq(#sr.requests, 1)
        h.assertEq(#sheet.entries, 0)
        local function lastWhisper() return WowStub.chatLog[#WowStub.chatLog] end
        h.assertEq(page.rows[1].first.label:GetText(), "Approve")
        page.rows[1].first:GetScript("OnClick")()
        h.assertEq(sr.Reservers(sheet, 100)[1].character, "Blue-Moon")
        h.assertEq(#sr.requests, 0)
        h.assertEq(lastWhisper().target, "Blue-Moon")
        h.assertEq(lastWhisper().msg, "Your soft reserve is in: Test Blade.")

        -- Deny asks for an optional reason first; Cancel keeps the request.
        SideQuest.Fire("CHAT_MSG_WHISPER", "!sr |Hitem:101|h[Test Mask]|h", "Blue Moon")
        page.rows[1].last:GetScript("OnClick")()
        h.assertTrue(page.reason:IsShown() and not page.item:IsShown())
        page.cancel:GetScript("OnClick")()
        h.assertEq(#sr.requests, 1)
        h.assertTrue(page.item:IsShown() and not page.reason:IsShown())
        page.rows[1].last:GetScript("OnClick")()
        page.reason:SetText("main spec |cffff0000only|r")
        page.deny:GetScript("OnClick")()
        h.assertEq(#sr.requests, 0)
        h.assertEq(#sr.Reservers(sheet, 101), 0)
        h.assertEq(lastWhisper().msg, "Your soft reserve for Test Mask was not added: main spec cffff0000onlyr")
        SideQuest.Fire("CHAT_MSG_WHISPER", "!sr 101", "Blue Moon")
        assert(sr.Deny(sr.requests[1]))
        h.assertEq(lastWhisper().msg, "Your soft reserve for Test Mask was not added.")
        page.item:SetText("101")
        page.find:GetScript("OnClick")()
        page.rows[1].last:GetScript("OnClick")()
        h.assertTrue(sheet.hard_reserves[101])
        h.assertTrue(not sr.ChangePick(sheet, sheet.items[101], "Blue Moon"))
        for _, row in ipairs(page.rows) do
            if row:IsShown() and row.item.itemID == 101 and row.last.label:GetText() == "Remove" then
                row.last:GetScript("OnClick")()
                break
            end
        end
        h.assertEq(sheet.hard_reserves[101], nil)
        h.assertEq(sr.FindItems("blade")[1].id, 100)
        h.assertEq(sr.FindItems("|Hitem:101|h[Mask]|h")[1].id, 101)
        h.assertTrue(not sr.ChangePick(sheet, sheet.items[100]))
        h.assertTrue(sr.ChangePick(sheet, sheet.items[100], "Blue"))
        h.assertTrue(not sr.ChangePick(sheet, sheet.items[101], "Blue"))
        h.assertTrue(sr.ChangePick(sheet, sheet.items[100], "Blue-Moon", true))
        h.assertEq(sr.Reservers(sheet, 100)[1].count, 1)
        SideQuest.Fire("GROUP_LEFT")
        h.assertTrue(not sr.Listening())
    end)

    local function decodeUpdate(str)
        return SideQuestJSON.decode(SideQuestBase64.decode(str:sub(6)))
    end

    -- What the site sends back: its copy of a sheet, and the last update it took from this addon.
    local function fromSite(sheet, fields)
        local payload = { v = 1, code = sheet.code, title = "Hyjal", raid = "Hyjal Summit", size = 20, reserves = 2,
            allow_double = true, url = "https://sidequest-guild.com/softres/sheet/?id=" .. sheet.code, items = {},
            generated_at = "2026-12-24T13:00:00.123456Z", entries = {}, hard_reserves = {}, downed_bosses = {} }
        for k, v in pairs(fields) do payload[k] = v end
        return payload
    end

    h.test("Reserves: a sheet started in game has its website link at once and publishes on reload", function()
        local c = open()
        WowStub.isGroupLeader = true
        WowStub.SetRaid({ { name = "Leader", realm = "Of", class = "PALADIN", guid = "Player-1-UISR001" } })
        local sr = SideQuest.SoftRes
        local function click(button) button:GetScript("OnClick")(button) end
        SideQuest.UI.ShowTab("PUG Loot")
        click(SideQuest.UI.panels["PUG Loot"].setup.choices.sr)
        h.assertTrue(c:IsVisible(), "SoftRes with no sheet opens Reserves")
        h.assertTrue(c.newSheet:IsShown())
        c.newSheet.choice = "Hyjal Summit"
        c.newSheet.limit:SetText("9")
        click(c.newSheet.start)
        h.assertEq(sr.ActiveSheet(), nil, "nine reserves is refused")
        c.newSheet.limit:SetText("3")
        click(c.newSheet.start)
        local sheet = sr.ActiveSheet()
        h.assertTrue(sr.CanExport(sheet))
        h.assertEq(sheet.url, "https://sidequest-guild.com/softres/sheet/?id=" .. sheet.code)
        h.assertTrue(not sr.WhisperText(sheet):find("https", 1, true), "no link while the page doesn't exist")
        h.assertTrue(c.meta:GetText():find("Type /reload to publish", 1, true) ~= nil)
        WowStub.items = { [18335] = { name = "Pristine Black Diamond", quality = 3 }, [278202] = { name = "Dreampiercer" } }
        assert(sr.ChangePick(sheet, { id = 278202, name = "Dreampiercer" }, "Leader-Of"))
        assert(sr.ChangePick(sheet, { id = 18335, name = "Pristine Black Diamond" }, "Leader-Of"))

        local sent = decodeUpdate(sr.PendingUpload())
        h.assertEq(sent.code, sheet.code)
        h.assertEq(sent.create.reserves, 3)
        h.assertTrue(sent.create.title:find("Hyjal Summit", 1, true) ~= nil)
        h.assertTrue(sent.generated_at:match("^%d+%-%d%d%-%d%dT%d%d:%d%d:%d%dZ$") ~= nil)
        h.assertEq(#sent.items, 1, "only items the site can't know")
        h.assertEq(sent.items[1].name, "Pristine Black Diamond")
        h.assertTrue(sr.WhisperText(sheet):find(sheet.url, 1, true) ~= nil, "after the reload the link works")

        -- The site confirms it took this update, then a player picks on the website.
        local mine = { { name = "Leader-Of", items = { 278202, 18335 } } }
        sr.ReceiveSheets({ fromSite(sheet, { entries = mine,
            addon = { generated_at = sheet.generated_at, seq = sheet.revision, changed = false } }) })
        h.assertEq(sr.ActiveSheet(), sheet)
        h.assertTrue(not sheet.edited and not sheet.create)
        h.assertEq(sr.PendingUpload(), nil, "nothing left to send")
        mine[2] = { name = "Blue-Moon", class = "MAGE", items = { 278271 } }
        sr.ReceiveSheets({ fromSite(sheet, { entries = mine,
            addon = { generated_at = sheet.generated_at, seq = sheet.revision, changed = true } }) })
        h.assertEq(#sr.ActiveSheet().entries, 2, "website picks arrive without pasting")
        h.assertEq(#sr.Sheets(), 1)

        click(c.lootBtn)
        h.assertEq(SideQuest.PugLoot.Run().sheet, sheet.code)
        local pug = SideQuest.UI.panels["PUG Loot"]
        h.assertTrue(pug:IsVisible() and pug.board:IsShown())
        SideQuest.UI.ShowTab("Reserves")
        h.assertTrue(c:IsVisible())
        h.assertEq(c.lootBtn.label:GetText(), "Loot rolls")
        assert(SideQuest.PugLoot.End())
    end)

    h.test("Reserves: the website and the game each keep the other's changes, and picks changed on both ask", function()
        open()
        WowStub.isGroupLeader = true
        WowStub.SetRaid({ { name = "Leader", realm = "Of", class = "PALADIN", guid = "Player-1-UISR001" } })
        local sr = SideQuest.SoftRes
        WowStub.items = { [278208] = { name = "Seed" }, [278271] = { name = "Unreason" } }
        local stub = { code = "SiteMade" }
        local function pick(id) return { { name = "Leader-Of", items = { id } } } end
        sr.ReceiveSheets({ fromSite(stub, { entries = pick(278202) }) })
        local sheet = sr.ActiveSheet()
        h.assertEq(sheet.code, "SiteMade", "a sheet made on the website is ready in game")
        h.assertTrue(sr.Syncing(sheet))

        -- A kill in game and a new pick on the site: keep both.
        sr.SetBossDown(sheet, "Bandalar", true)
        sr.ReceiveSheets({ fromSite(stub, { entries = pick(278271), generated_at = "2026-12-24T14:00:00Z" }) })
        sheet = sr.ActiveSheet()
        h.assertEq(sheet.entries[1].items[1], 278271)
        h.assertTrue(sheet.route.down.Bandalar)
        local update = decodeUpdate(sr.PendingUpload())
        h.assertEq(update.downed_bosses[1], "Bandalar")
        h.assertEq(update.generated_at, "2026-12-24T14:00:00Z", "based on the copy that has the new pick")

        -- An older inbox read twice changes nothing and never undoes a local edit.
        assert(sr.EditSlot(sheet, sheet.entries[1], 1, 278271, { id = 278208, name = "Seed" }))
        sr.ReceiveSheets({ fromSite(stub, { entries = pick(278271), generated_at = "2026-12-24T14:00:00Z" }) })
        h.assertEq(sr.ActiveSheet().entries[1].items[1], 278208)
        h.assertEq(sheet.site, nil)

        -- Picks changed in both places: nothing is sent until the leader chooses.
        local both = fromSite(stub, { entries = pick(278202), generated_at = "2026-12-24T15:00:00Z" })
        sr.ReceiveSheets({ both })
        h.assertTrue(sheet.site ~= nil)
        h.assertEq(sr.PendingUpload(), nil)
        local revision = sheet.revision
        assert(sr.KeepMine(sheet))
        update = decodeUpdate(sr.PendingUpload())
        h.assertEq(update.entries[1].items[1], 278208)
        h.assertEq(update.generated_at, "2026-12-24T15:00:00Z")
        h.assertTrue(update.seq > revision)
        sheet.site = both
        assert(sr.UseSite(sheet))
        h.assertEq(sr.ActiveSheet().entries[1].items[1], 278202)
        h.assertEq(sr.ActiveSheet().site, nil)

        -- Pausing sync is remembered, and a second sheet never replaces the open one.
        sr.SetSync(sr.ActiveSheet(), false)
        sr.ReceiveSheets({ fromSite({ code = "Another1" }, {}), fromSite(stub, { entries = pick(278202) }) })
        h.assertTrue(not sr.Syncing(sr.ActiveSheet()))
        h.assertEq(SideQuestDB.softres.active, "SiteMade")
        h.assertEq(#sr.Sheets(), 2)
    end)

    h.test("Reserves: a raider holding a copy of the leader's sheet never sends it", function()
        open()
        local me = { name = "Leader", realm = "Of", class = "PALADIN", guid = "Player-1-UISR001" }
        WowStub.SetRaid({ me, { name = "Red", realm = "Fox", class = "ROGUE", guid = "Player-1-UISR002", leader = true } })
        WowStub.isGroupLeader = false
        local sr = SideQuest.SoftRes
        assert(sr.Import({ v = 1, code = "leadcopy", raid = "Hyjal Summit", generated_at = "2026-12-24T10:00:00Z",
            entries = {}, hard_reserves = {}, items = {} }))
        sr.SetBossDown(sr.ActiveSheet(), "Bandalar", true, true) -- their own addon saw the kill
        h.assertTrue(not sr.Syncing(sr.ActiveSheet()))
        h.assertEq(sr.PendingUpload(), nil)
        WowStub.isGroupLeader = true
        sr.SetBossDown(sr.ActiveSheet(), "Ancient of Decay", true)
        h.assertTrue(sr.Syncing(sr.ActiveSheet()), "whoever takes over the raid syncs it")
    end)

    h.test("Reserves: loot goes to the website without End raid, and takes nothing else along", function()
        open()
        local sr = SideQuest.SoftRes
        assert(sr.Import({ v = 1, code = "lootonly", raid = "Hyjal Summit", generated_at = "2026-12-24T10:00:00Z",
            entries = { { name = "Leader-Of", items = { 278202 } } }, hard_reserves = { 278208 }, items = {} }))
        h.assertEq(sr.PendingUpload(), nil)
        sr.LogAward("lootonly", { id = 278202, name = "Dreampiercer", character = "Leader-Of", at = GetServerTime(), detail = "SR roll 9" })
        local sent = decodeUpdate(sr.PendingUpload())
        h.assertTrue(sent.loot_only)
        h.assertEq(sent.loot[1].how, "SR roll 9")
        sr.SetSync(sr.ActiveSheet(), false)
        h.assertEq(sr.PendingUpload(), nil, "Pause stops loot as well")
        sr.SetSync(sr.ActiveSheet(), true)
        h.assertEq(#sent.entries + #sent.hard_reserves, 0)
        h.assertEq(sent.ended_at, nil)
        WowStub.isGroupLeader = true
        assert(sr.NewSheet(2))
        h.assertEq(decodeUpdate(sr.PendingUpload()).code, "lootonly", "a newer sheet doesn't strand the last raid's loot")
    end)

    h.test("Reserves: post the instructions with the sheet link, the boss order and the loot history", function()
        local c = open()
        WowStub.SetForever(true)
        WowStub.isGroupLeader = true
        WowStub.SetRaid({ { name = "Leader", realm = "Of", class = "PALADIN", guid = "Player-1-UISR001" } })
        local sr = SideQuest.SoftRes
        local function click(button) button:GetScript("OnClick")(button) end
        local function posted(from)
            local out = {}
            for i = from + 1, #WowStub.chatLog do
                h.assertEq(WowStub.chatLog[i].channel, "RAID")
                h.assertTrue(#WowStub.chatLog[i].msg <= 255, "fits one chat line")
                out[#out + 1] = WowStub.chatLog[i].msg
            end
            return table.concat(out, "\n")
        end
        assert(sr.Import({ v = 1, code = "postwing", title = "Wing", raid = "Hyjal Summit", size = 20, reserves = 2,
            url = "https://sidequest-guild.com/softres/sheet/?id=postwing", entries = {}, hard_reserves = {}, items = {} }))
        assert(sr.SetListening(true))
        local text = sr.WhisperText(sr.ActiveSheet())
        h.assertTrue(text:find("id=postwing", 1, true) and text:find("!sr [item link]", 1, true) and #text <= 255)

        click(c.orderBtn)
        click(c.plan.rows[1].include)
        sr.SetBossDown(sr.ActiveSheet(), "Ancient of Decay", true)
        local from = #WowStub.chatLog
        click(c.plan.post)
        local order = posted(from)
        h.assertTrue(order:find("^Boss order: 1%. ") ~= nil)
        h.assertTrue(not order:find("Ancient of Decay", 1, true), "defeated bosses are left out")
        h.assertTrue(order:find("Not planned: Bandalar", 1, true) ~= nil)

        for i = 1, 12 do
            sr.LogAward("postwing", { id = 5000 + i, name = "Very Long Pauldrons of the Hollow God " .. i, at = GetServerTime() - 100 + i,
                character = i ~= 3 and "Somebody-Longsurname" or nil, de = i == 3 or nil, detail = i ~= 3 and "MS roll " .. i or nil })
        end
        WowStub.ReservesTab("history")
        local page = SideQuest.UI.panels.Reserves.history
        h.assertEq(page.post.label:GetText(), "Post all")
        from = #WowStub.chatLog
        click(page.post)
        local all = posted(from)
        for i = 1, 12 do h.assertTrue(all:find("Hollow God " .. i .. "]", 1, true) ~= nil) end
        h.assertTrue(all:find("God 1]", 1, true) < all:find("God 12]", 1, true), "oldest first")
        h.assertTrue(all:find("Hollow God 3] for disenchant", 1, true) ~= nil)
        h.assertTrue(all:find("Hollow God 2] Somebody Longsurname (MS roll 2)", 1, true) ~= nil)

        page.rows[2].check:SetChecked(true)
        click(page.rows[2].check)
        h.assertEq(page.post.label:GetText(), "Post 1")
        from = #WowStub.chatLog
        click(page.post)
        h.assertEq(posted(from), "Loot: [Very Long Pauldrons of the Hollow God 11] Somebody Longsurname (MS roll 11)")
        h.assertEq(page.onlyDE.label:GetText(), "Disenchants (1)")
        click(page.onlyDE)
        h.assertEq(#page.listed, 1)
        h.assertTrue(page.rows[1].text:GetText():find("for disenchant", 1, true) ~= nil)

        -- Later lines wait their turn instead of going out in one burst.
        WowStub.pendingTimers = {}
        from = #WowStub.chatLog
        page.filterDE = false
        page:Refresh()
        click(page.post)
        h.assertEq(#WowStub.chatLog, from + 1)
        h.assertTrue(#WowStub.pendingTimers >= 3 and WowStub.pendingTimers[2].delay > WowStub.pendingTimers[1].delay)
        WowStub.pendingTimers = nil
    end)

    h.test("Reserves: turning whispers on warns when Gargul would answer them too", function()
        open()
        WowStub.isGroupLeader = true
        WowStub.SetRaid({ { name = "Leader", realm = "Of", class = "PALADIN", guid = "Player-1-UISR001" } })
        local sr = SideQuest.SoftRes
        assert(sr.Import({ v = 1, code = "gargulon", raid = "Hyjal Summit", entries = {}, hard_reserves = {}, items = {} }))
        local answers = true
        _G.Gargul = { Settings = { get = function() return answers end } }
        local _, message = sr.SetListening(true)
        h.assertTrue(message:find("Gargul", 1, true) ~= nil)
        answers = false
        _, message = sr.SetListening(true)
        h.assertTrue(not message:find("Gargul", 1, true))
        _G.Gargul = nil
    end)

    h.test("Players: group the full sheet by player and replace only the selected double SR", function()
        open()
        WowStub.isGroupLeader = true
        local sr = SideQuest.SoftRes
        assert(sr.Import({ v = 1, code = "swap", raid = "Hyjal Summit", reserves = 2, allow_double = true,
            items = { { id = 278202, name = "Dreampiercer" }, { id = 278271, name = "Seed" },
                { id = 278208, name = "Held" } },
            entries = { { name = "Zed-Moon", items = { 278271 } }, { name = "Blue-Star", items = { 278202, 278202 } } },
            hard_reserves = { 278208 } }))
        local sheet = sr.ActiveSheet()
        sr.SetBossDown(sheet, "Bandalar", true)
        WowStub.ReservesTab("players")
        local page = SideQuest.UI.panels.Reserves.manager
        h.assertTrue(page.rows[1].player:GetText():find("Blue", 1, true) ~= nil)
        h.assertEq(page.rows[2].slot:GetText(), "2/2")
        h.assertTrue(page.rows[3].player:GetText():find("Zed", 1, true) ~= nil)
        page.filter:SetText("blue st")
        page:Refresh()
        h.assertTrue(not page.rows[3]:IsShown())
        local function choose(id)
            page.item:SetText(tostring(id))
            page.find:GetScript("OnClick")()
            h.assertEq(page.rows[1].first.label:GetText(), "Replace")
            page.rows[1].first:GetScript("OnClick")()
        end
        page.rows[2].first:GetScript("OnClick")()
        choose(278208)
        h.assertEq(sheet.entries[2].items[2], 278202)
        page.cancel:GetScript("OnClick")()
        h.assertEq(#sr.Reservers(sheet, 278271), 1)
        page.rows[2].first:GetScript("OnClick")()
        choose(278271)
        h.assertEq(sheet.entries[2].items[1], 278202)
        h.assertEq(sheet.entries[2].items[2], 278271)
        h.assertEq(sheet.entries[1].items[1], 278271)
        h.assertEq(page.rows[2].text:GetText(), "Seed")
        sheet.allow_double = false
        page.rows[1].first:GetScript("OnClick")()
        choose(278271)
        h.assertEq(sheet.entries[2].items[1], 278202)
        h.assertTrue(not sr.EditSlot(sheet, sheet.entries[2], 2, 278202, nil))
        h.assertEq(#sheet.entries[2].items, 2)
    end)

    h.test("Reserves history: reopen a closed sheet, undo a change exactly and reverse the restore", function()
        local c = open()
        local sr = SideQuest.SoftRes
        local function click(button) button:GetScript("OnClick")(button) end
        WowStub.SetRaid({ { name = "Leader", realm = "Of", class = "PALADIN", guid = "Player-1-UISR001" } })
        WowStub.isGroupLeader = true
        local function base(picks)
            return { v = 1, code = "testwing", title = "Wing", raid = "Hyjal Summit", size = 20,
                generated_at = "2026-12-22T11:09:17.134Z", allow_double = true, hard_reserves = {},
                items = { { id = 278202, name = "Dreampiercer" }, { id = 278208, name = "Ring" } },
                entries = { { name = "Leader-Of", items = picks } } }
        end
        assert(sr.Import(base({ 278202 })))
        local first = sr.ActiveSheet()
        assert(sr.EditSlot(first, first.entries[1], 1, 278202, { id = 278208 }))
        h.assertEq(sr.History()[1].text, "Leader Of: swapped Dreampiercer for Ring")
        h.assertEq(sr.History()[1].who, "Leader-Of")
        sr.SetBossDown(first, "Bandalar", true)
        h.assertEq(sr.History()[1].text, "Bandalar down")

        -- Starting another sheet used to leave no visible way back.
        assert(sr.NewSheet(2))
        local localCode = sr.ActiveSheet().code
        WowStub.ReservesTab("history")
        local page = SideQuest.UI.panels.Reserves.history
        h.assertTrue(page:IsShown() and not c:IsShown())
        h.assertEq(page.view, "loot")
        WowStub.ReservesTab("sheets")
        h.assertEq(c.savedRows[1].text:GetText(), "Wing")
        click(c.savedRows[1].button)
        h.assertEq(sr.ActiveSheet(), first)
        h.assertTrue(c.scroll:IsVisible(), "and shows it")

        local swap
        for _, entry in ipairs(sr.History()) do
            if entry.text:find("swapped", 1, true) then swap = entry end
        end
        local revision = first.revision
        assert(sr.Restore(swap))
        local restored = sr.ActiveSheet()
        h.assertEq(restored.entries[1].items[1], 278202)
        h.assertEq(restored.route.down.Bandalar, false, "the website must be told the kill was undone")
        h.assertTrue(restored.revision > revision)
        h.assertTrue(sr.Syncing(restored))
        h.assertEq(#sr.Sheets(), 2)
        restored.entries[1].items[1] = 1
        h.assertEq(swap.sheet.entries[1].items[1], 278202, "editing never alters a saved copy")
        assert(sr.Restore(sr.History()[1]))
        h.assertEq(sr.ActiveSheet().entries[1].items[1], 278208)
        h.assertTrue(sr.ActiveSheet().route.down.Bandalar)

        -- A confirmed website import and the five-sheet limit are reversible too.
        assert(sr.Import(base({}), sr.ActiveSheet()))
        h.assertTrue(sr.History()[1].text:find("Updated from the website. Leader Of: removed Ring", 1, true) ~= nil)
        assert(sr.Restore(sr.History()[1]))
        h.assertEq(sr.ActiveSheet().entries[1].items[1], 278208)
        for i = 1, 5 do
            local other = base({})
            other.code = "other00" .. i
            assert(sr.Import(other))
        end
        h.assertEq(#sr.Sheets(), 5)
        h.assertTrue(not sr.SetActive("testwing") and not sr.SetActive(localCode))
        for _, entry in ipairs(sr.History()) do
            if entry.code == "testwing" and entry.sheet then assert(sr.Restore(entry)); break end
        end
        h.assertEq(sr.ActiveSheet().entries[1].items[1], 278208)
        h.assertEq(#sr.Sheets(), 5)

        assert(SideQuest.PugLoot.Start("sr"))
        h.assertEq(sr.History()[1].text, "Loot run started")
        SideQuest.PugLoot.Run().round = {}
        h.assertTrue(not sr.Restore(sr.History()[1]), "a live roll keeps its sheet")
        SideQuest.PugLoot.Run().round = nil
        local run = SideQuest.PugLoot.Run()
        assert(SideQuest.PugLoot.End())
        assert(SideQuest.PugLoot.Start(nil, true))
        h.assertEq(SideQuest.PugLoot.Run(), run)
        h.assertEq(run.ended, nil)
        h.assertEq(sr.History()[1].text, "Loot run reopened")
        assert(SideQuest.PugLoot.End())
        h.assertEq(sr.History()[1].text, "Loot run ended")

        local sheet = sr.ActiveSheet()
        assert(sr.ChangePick(sheet, { id = 278202, name = "Dreampiercer" }, "Leader-Of", false, "Approved whisper"))
        h.assertEq(sr.History()[1].text, "Approved whisper. Leader Of: added Dreampiercer")
        sr.ConfirmAlias("testwing", "Leeder", "Leader-Of")
        h.assertEq(sr.History()[1].text, "Matched sheet name Leeder to Leader Of")
        WowStub.ReservesTab("sheets")
        h.assertEq(sr.History()[1].text, "Matched sheet name Leeder to Leader Of", "looking changes nothing")
        click(c.outgoing.toggle)
        h.assertEq(sr.History()[1].text, "Website sync paused")
        click(c.outgoing.toggle)
        h.assertEq(sr.History()[1].text, "Website sync on")
        h.assertEq(sr.History()[2].text, "Website sync paused", "sync is logged once")
    end)

    h.test("Reserves history: every raid drop is one row, from looting through award and trade", function()
        open()
        local sr = SideQuest.SoftRes
        local me = { name = "Leader", realm = "Of", class = "PALADIN", guid = "Player-1-UISR001" }
        WowStub.SetForever(true)
        WowStub.SetUnit("player", me)
        WowStub.SetRaid({ me, { name = "Red", realm = "Fox", class = "ROGUE", guid = "Player-1-UISR002" } })
        WowStub.isGroupLeader = true
        assert(sr.Import({ v = 1, code = "lootwing", title = "Hyjal Summit · Softres.it abc123XY", raid = "Hyjal Summit",
            size = 20, entries = {}, hard_reserves = {}, items = {} }))
        local savedInstance = WowStub.instance
        WowStub.instance = { inInstance = true, instanceType = "raid", name = "Hyjal Summit" }
        local function link(id, name) return "|cnIQ4:|Hitem:" .. id .. "::::|h[" .. name .. "]|h|r" end
        local function looted(who, id, name)
            SideQuest.Fire("CHAT_MSG_LOOT", (who and who .. " receives loot: " or "You receive loot: ") .. link(id, name) .. ".")
        end
        local function log() return sr.LootLog() end

        looted("Red Fox", 278202, "Dreampiercer")
        h.assertEq(log()[1].character, "Red-Fox")
        looted(nil, 14047, "Runecloth")
        h.assertEq(#log(), 1, "materials are not raid loot")

        -- Bagged by the master looter, then awarded: still one row.
        looted(nil, 278203, "Helm")
        h.assertEq(#log(), 2)
        sr.LogAward("lootwing", { id = 278203, name = "Helm", character = "Red-Fox", at = GetServerTime(), detail = "SR roll 87" })
        h.assertEq(#log(), 2)
        -- Awarded from the corpse, then received: still one row.
        sr.LogAward("lootwing", { id = 278204, name = "Ring", character = "Red-Fox", at = GetServerTime(), detail = "MS roll 5" })
        looted("Red Fox", 278204, "Ring")
        h.assertEq(#log(), 3)
        -- A second copy is a second row.
        looted("Red Fox", 278204, "Ring")
        h.assertEq(#log(), 4)

        -- Handed over with no roll.
        looted(nil, 278205, "Cloak")
        _G.LE_GAME_ERR_TRADE_COMPLETE = 77
        _G.GetTradePlayerItemLink = function(slot) return slot == 1 and link(278205, "Cloak") or nil end
        _G.GetTradeTargetItemLink = function() end
        WowStub.SetUnit("NPC", { name = "Red", realm = "Fox", class = "ROGUE", guid = "Player-1-UISR002" })
        SideQuest.Fire("TRADE_ACCEPT_UPDATE", 1, 0)
        SideQuest.Fire("TRADE_ACCEPT_UPDATE", 0, 0)
        SideQuest.Fire("UI_INFO_MESSAGE", 77)
        local cloak
        for _, row in ipairs(log()) do if row.id == 278205 then cloak = row end end
        h.assertEq(cloak.kind, "looted", "a withdrawn trade moves nothing")
        SideQuest.Fire("TRADE_ACCEPT_UPDATE", 1, 1)
        SideQuest.Fire("UI_INFO_MESSAGE", 77)
        h.assertEq(cloak.character, "Red-Fox")
        h.assertEq(cloak.from, "Leader-Of")

        -- Opening a corpse lists what is on it, once.
        WowStub.lootItems = { { link = link(278209, "Ring A"), sourceGuid = "Boss" }, { link = link(278209, "Ring A"), sourceGuid = "Boss" },
            { link = link(278210, "Legs"), sourceGuid = "Boss" } }
        SideQuest.Fire("LOOT_OPENED")
        SideQuest.Fire("LOOT_OPENED")
        h.assertEq(#log(), 8)
        looted(nil, 278209, "Ring A")
        sr.LogAward("lootwing", { id = 278209, name = "Ring A", character = "Red-Fox", at = GetServerTime(), detail = "MS roll 9" })
        SideQuest.Fire("LOOT_OPENED")
        h.assertEq(#log(), 8, "handing a drop out moves its row")
        local kinds = {}
        for _, row in ipairs(log()) do if row.src then kinds[#kinds + 1] = row.kind end end
        table.sort(kinds)
        h.assertEq(table.concat(kinds, ","), "award,dropped,dropped")

        -- Berkshire saw the cast, so the drop is marked without a click. An awarded copy never is.
        _G.BerkshireDB = { ledger = { events = { { id = "x:1", type = "disenchant", itemID = 278210, t = GetServerTime(), char = "Warren Buffetts" },
            { id = "x:2", type = "sale", itemID = 278209, t = GetServerTime() } } } }
        local legs
        for _, row in ipairs(log()) do if row.id == 278210 then legs = row end end
        h.assertEq(legs.kind, "de")
        h.assertEq(legs.detail, "Disenchanted by Warren Buffetts")
        _G.BerkshireDB = nil
        for i = #SideQuestDB.softres.loot, 1, -1 do
            if SideQuestDB.softres.loot[i].src then table.remove(SideQuestDB.softres.loot, i) end
        end
        WowStub.lootItems = {}
        h.assertEq(#log(), 5)

        -- Gargul: past awards for this raid, then live award, edit and undo.
        local listeners, awards = {}, {
            a = { checksum = "a", itemID = 278206, itemLink = link(278206, "Boots"), awardedTo = "Red Fox", SR = true,
                timestamp = GetServerTime() - 9000, softresID = "abc123XY", winningRollType = "MS", received = true,
                Rolls = { { player = "Red Fox", amount = 44, classification = "MS" } } },
            b = { checksum = "b", itemID = 278207, awardedTo = "||de||", timestamp = GetServerTime() - 9001, softresID = "abc123XY" },
            c = { checksum = "c", itemID = 278207, awardedTo = "Old Raider", timestamp = 1, softresID = "elsewhere" },
        }
        _G.Gargul = { DB = { AwardHistory = awards },
            Events = { register = function(_, _, event, fn) listeners[event] = fn end } }
        h.assertEq(#log(), 7)
        h.assertEq(#log(), 7, "read once")
        h.assertEq(log()[6].detail, "SR roll 44")
        h.assertEq(log()[7].kind, "de")
        local live = { checksum = "d", itemID = 278208, awardedTo = "Red Fox", timestamp = GetServerTime(), Rolls = {} }
        awards.d = live
        listeners["GL.ITEM_AWARDED"]("GL.ITEM_AWARDED", live)
        h.assertEq(#log(), 8)
        live.awardedTo = "Leader Of"
        listeners["GL.ITEM_AWARD_EDITED"]("GL.ITEM_AWARD_EDITED", live)
        local ring
        for _, row in ipairs(log()) do if row.key == "d" then ring = row end end
        h.assertEq(ring.character, "Leader-Of")
        awards.d = nil
        listeners["GL.ITEM_UNAWARDED"]("GL.ITEM_UNAWARDED", live)
        h.assertEq(#log(), 7)
        _G.Gargul = nil

        WowStub.ReservesTab("history")
        local page = SideQuest.UI.panels.Reserves.history
        h.assertEq(page.tabs.loot.label:GetText(), "Loot (7)")
        h.assertTrue(page.rows[6].text:GetText():find("Boots.*Red Fox") ~= nil)
        h.assertTrue(page.rows[6].meta:GetText():find("SR roll 44   /   Bandalar", 1, true) ~= nil)
        -- A drop nobody rolled for can be marked by hand, and unmarked.
        local target
        for i, row in ipairs(log()) do if row.kind == "traded" then target = i end end
        h.assertEq(page.rows[target].button.label:GetText(), "Mark DE")
        page.rows[target].button:GetScript("OnClick")()
        h.assertEq(log()[target].kind, "de")
        page:Refresh()
        h.assertEq(page.rows[target].button.label:GetText(), "Undo DE")
        page.rows[target].button:GetScript("OnClick")()
        h.assertEq(log()[target].kind, "traded")
        page:Hide()

        -- The website gets the log and the end of the raid with the next sync.
        local sheet = sr.ActiveSheet()
        h.assertEq(sr.WebsiteExport(sheet), nil)
        sheet.code, sheet.generated_at = "lootwin8", "2026-12-24T06:26:54Z"
        SideQuestDB.softres.active = sheet.code
        for _, row in ipairs(SideQuestDB.softres.loot) do row.code = sheet.code end
        WowStub.ReservesTab("history")
        local strip = SideQuest.UI.panels.Reserves.strip
        h.assertEq(strip.finish.label:GetText(), "End raid")
        strip.finish:GetScript("OnClick")()
        h.assertEq(strip.finish.label:GetText(), "Reopen raid")
        h.assertTrue(strip.meta:GetText():find("/reload", 1, true) ~= nil)
        h.assertTrue(not strip.loot:IsShown(), "a finished raid has no loot to start")
        h.assertEq(sr.History()[1].text, "Raid ended")
        local function sent() return SideQuestJSON.decode(SideQuestBase64.decode(sr.PendingUpload():sub(6))) end
        local payload = sent()
        h.assertEq(payload.ended_at, sheet.ended_at)
        h.assertEq(#payload.loot, 7)
        h.assertEq(payload.loot[6].to, "Red-Fox")
        h.assertEq(payload.loot[6].how, "SR roll 44")
        h.assertEq(payload.loot[7].kind, "de")
        h.assertEq(payload.loot[7].to, nil)
        strip.finish:GetScript("OnClick")()
        h.assertEq(sent().ended_at, nil)
        page:Hide()

        -- The game names the fight, the sheet names the boss.
        SideQuest.Fire("ENCOUNTER_END", 3341, "Priestess of the Eclipse", 242, 20, 1)
        h.assertTrue(sr.ActiveSheet().route.down["Anara Chillwind"])
        h.assertTrue(sr.History()[1].auto)
        for _, name in pairs(SideQuest.Data.RAID_ENCOUNTERS) do
            local found
            for _, bosses in pairs(SideQuest.Data.RAID_DROPS) do
                for _, boss in ipairs(bosses) do found = found or boss.name == name end
            end
            h.assertTrue(found, name)
        end
        WowStub.instance = savedInstance
        _G.GetTradePlayerItemLink, _G.GetTradeTargetItemLink, _G.LE_GAME_ERR_TRADE_COMPLETE = nil, nil, nil
        WowStub.SetUnit("NPC", nil)
        WowStub.SetForever(false)
    end)

    h.test("Reserves history: old copies expire before the change text does", function()
        open()
        local sr = SideQuest.SoftRes
        assert(sr.Import({ v = 1, code = "manyedit", raid = "Hyjal Summit" }))
        local sheet = sr.ActiveSheet()
        for i = 1, 350 do sr.SetBossDown(sheet, "Bandalar", i % 2 == 1) end
        local copies = 0
        for _, entry in ipairs(sr.History()) do if entry.sheet then copies = copies + 1 end end
        h.assertEq(#sr.History(), 300)
        h.assertEq(copies, 20)
        h.assertTrue(not sr.Restore(sr.History()[300]))
        -- Saves from before this feature have no history. The first edit must still be reversible.
        SideQuestDB.softres.history = nil
        SideQuest.Fire("SQ_READY")
        sr.SetBossDown(sheet, "Bandalar", true)
        h.assertTrue(sr.History()[1].sheet ~= nil)
    end)

    h.test("Reserves: local changes require a second identical website import to discard", function()
        local chamber = open()
        WowStub.isGroupLeader = true
        local sr = SideQuest.SoftRes
        assert(sr.ImportString(SR_STRING))
        local sheet = sr.ActiveSheet()
        assert(sr.ChangePick(sheet, sheet.items[278208] or { id = 278208 }, nil, true))
        chamber.editBox:SetText(SR_STRING)
        chamber.importBtn:GetScript("OnClick")()
        h.assertEq(sr.ActiveSheet(), sheet)
        h.assertEq(sheet.hard_reserves[278208], nil)
        chamber.importBtn:GetScript("OnClick")()
        h.assertTrue(sr.ActiveSheet().hard_reserves[278208])
    end)

    h.test("Reserves tab: a public Softres.it link prepares a browser URL without replacing the active sheet", function()
        local chamber = open()
        assert(SideQuest.SoftRes.ImportString(SR_STRING))
        local active = SideQuest.SoftRes.ActiveSheet()
        chamber.editBox:SetText("https://softres.it/raid/Pdy8KL6b/?token=private#extra")
        chamber.importBtn:GetScript("OnClick")()
        h.assertEq(chamber.editBox:GetText(), "https://sidequest-guild.com/softres/?softres=Pdy8KL6b")
        h.assertEq(SideQuest.SoftRes.ActiveSheet(), active)
        SideQuest.slashHandlers.sr.handler("softres.it/raid/Yer0W36b")
        h.assertEq(chamber.editBox:GetText(), "https://sidequest-guild.com/softres/?softres=Yer0W36b")
        h.assertEq(SideQuest.SoftRes.RaidLinkID("https://fake.softres.it/raid/Pdy8KL6b"), nil)
        h.assertEq(SideQuest.SoftRes.RaidLinkID("https://softres.it/raid/Pdy8KL6b/manage"), nil)
    end)

    h.test("Reserves tab: the link box holds the Discord invite and sheet link, and typing can't change it", function()
        local chamber = open()
        h.assertEq(chamber.linkBox:IsShown(), false, "hidden without a sheet")
        SideQuest.SoftRes.Import({
            v = 1, code = "DISC0002", url = "https://x/DISC0002", title = "Disc", raid = "Onyxia's Lair", size = 40,
            reserves = 2, items = {}, hard_reserves = {}, entries = {}, discord = "https://discord.gg/xyz",
        })
        SideQuest.UI.RefreshReserves()
        local text = chamber.linkBox:GetText()
        h.assertTrue(chamber.linkBox:IsShown(), "shown with a sheet")
        h.assertTrue(text:find("https://discord.gg/xyz", 1, true) == 1, "invite first")
        h.assertTrue(text:find("https://x/DISC0002", 1, true) ~= nil, "then the sheet link")
        chamber.linkBox:SetText("oops")
        chamber.linkBox:GetScript("OnTextChanged")(chamber.linkBox, true)
        h.assertEq(chamber.linkBox:GetText(), text, "typing puts the links back")
    end)

    h.test("Reserves tab: an empty paste just focuses the box instead of clearing an import error onto it", function()
        local chamber = open()
        chamber.editBox:SetText("")
        chamber.importBtn:GetScript("OnClick")()
        h.assertEq(chamber.importResult:GetText(), "", "no error shown for an empty paste")
    end)

    h.test("Reserves tab: a bad paste says so in the result line", function()
        local chamber = open()
        chamber.editBox:SetText("not a soft reserve string")
        chamber.importBtn:GetScript("OnClick")()
        h.assertTrue(chamber.importResult:GetText():find("isn't a soft reserve", 1, true) ~= nil,
            "names the problem")
    end)

    local function importFixtureWithRaid(raidList)
        local chamber = open()
        SideQuest.SoftRes.ImportString(SR_STRING)
        WowStub.SetRaid(raidList)
        SideQuest.UI.RefreshReserves()
        return chamber
    end

    h.test("Reserves tab: mistyped/missing entries show in 'Not in raid', matched raid members don't", function()
        local chamber = importFixtureWithRaid({
            { name = "Legs", realm = "Behindhead", class = "PALADIN", guid = "Player-1-A" },
            { name = "Zo\195\171", realm = "Dawnfeather", class = "PRIEST", guid = "Player-1-B" },
            -- no raid member named/aliased "Nox": that entry is mistyped/missing
        })
        h.assertTrue(chamber.mismatchRows[1]:IsShown(), "one mismatch row shown")
        h.assertEq(chamber.mismatchRows[1].nameText:GetText(), "Nox", "names the unmatched entry")
        h.assertTrue(chamber.mismatchRows[2] == nil or not chamber.mismatchRows[2]:IsShown(), "only one mismatch shown")
    end)

    h.test("Reserves tab: 'Use' confirms a suggested alias and moves the entry out of the mismatch list", function()
        local chamber = importFixtureWithRaid({
            { name = "Legs", realm = "Behindhead", class = "PALADIN", guid = "Player-1-A" },
            { name = "Zo\195\171", realm = "Dawnfeather", class = "PRIEST", guid = "Player-1-B" },
            { name = "Knox", realm = "Zul", class = "WARRIOR", guid = "Player-1-C" }, -- close to "Nox"
        })
        WowStub.isGroupLeader = true
        h.assertTrue(chamber.mismatchRows[1]:IsShown(), "Nox is still mismatched before confirming")
        h.assertTrue(chamber.mismatchRows[1].useBtn.__enabled ~= false, "Use is enabled for the raid leader")
        chamber.mismatchRows[1].useBtn:GetScript("OnClick")()
        h.assertEq(chamber.mismatchRows[1]:IsShown(), false, "no more mismatches once the alias is confirmed")
    end)

    h.test("Reserves tab: raid members with no entry show in 'No reserve', with a working Whisper button", function()
        local chamber = importFixtureWithRaid({
            { name = "Legs", realm = "Behindhead", class = "PALADIN", guid = "Player-1-A" },
            { name = "Bystander", realm = "Standing", class = "MAGE", guid = "Player-1-B" },
        })
        h.assertTrue(chamber.noReserveRows[1]:IsShown(), "one no-reserve row shown")
        WowStub.chatLog = {}
        chamber.noReserveRows[1].whisperBtn:GetScript("OnClick")()
        local whisper
        for _, entry in ipairs(WowStub.chatLog) do
            if type(entry) == "table" and entry.channel == "WHISPER" then whisper = entry end
        end
        h.assertTrue(whisper ~= nil, "a whisper was sent")
        h.assertEq(whisper.target, "Bystander-Standing", "whispered the raider with no reserve")
        h.assertTrue(whisper.msg:find("sheet/?id=k3Jd9QaZ", 1, true) ~= nil, "message carries the sheet url")
    end)

    h.test("Reserves tab: 'Whisper all missing' whispers every raider with no reserve", function()
        local chamber = importFixtureWithRaid({
            { name = "Legs", realm = "Behindhead", class = "PALADIN", guid = "Player-1-A" },
            { name = "Bystander1", realm = "Standing", class = "MAGE", guid = "Player-1-B" },
            { name = "Bystander2", realm = "Standing", class = "ROGUE", guid = "Player-1-C" },
        })
        WowStub.chatLog = {}
        chamber.whisperAllBtn:GetScript("OnClick")()
        local targets = {}
        for _, entry in ipairs(WowStub.chatLog) do
            if type(entry) == "table" and entry.channel == "WHISPER" then
                targets[entry.target] = true
            end
        end
        h.assertTrue(targets["Bystander1-Standing"], "whispered Bystander1")
        h.assertTrue(targets["Bystander2-Standing"], "whispered Bystander2")
    end)

    h.test("Reserves: plan a wing, move bosses, undo a loot mark and retain picks across imports", function()
        local c = open()
        local sr, previous = SideQuest.SoftRes, WowStub.instance
        local function click(b) b:GetScript("OnClick")(b) end
        local payload = { v = 1, code = "testwing", title = "First wing", raid = "Hyjal Summit", size = 20,
            items = { { id = 278271, name = "Seed" }, { id = 278202, name = "Dreampiercer" } },
            hard_reserves = { 278202 }, entries = { { name = "Leader-Of", items = { 278271 } } } }
        assert(sr.Import(payload))
        SideQuest.UI.RefreshReserves()
        local sheet = sr.ActiveSheet()
        h.assertEq(c.reserveRows[1].itemID, 278202)
        h.assertTrue(c.reserveRows[1].text:GetText():find("Hard reserved", 1, true))
        click(c.orderBtn)
        click(c.plan.rows[2].up)
        click(c.plan.hideAll)
        click(c.plan.rows[1].include)
        h.assertEq(#sr.BossGroups(sheet), 1)
        click(c.orderBtn)
        h.assertEq(c.reserveRows[1].itemID, 278271)
        h.assertTrue(not c.reserveRows[2]:IsShown())
        h.assertTrue(sheet.hard_reserves[278202])
        click(c.orderBtn)
        click(c.plan.rows[2].include)
        click(c.orderBtn)
        h.assertEq(c.reserveRows[2].itemID, 278202)
        SideQuestDB.softres.announceLoot = false
        WowStub.instance = { name = "Barrow Deeps", instanceType = "raid" }
        WowStub.lootItems = { { link = "item:278251" } }
        SideQuest.Fire("LOOT_OPENED")
        h.assertEq(sheet.route.down["Ancient of Decay"], nil)
        WowStub.instance = { name = "Hyjal Summit", instanceType = "raid" }
        WowStub.lootItems = { { link = "item:279514" }, { link = "item:123" } }
        SideQuest.Fire("LOOT_OPENED")
        SideQuest.Fire("ENCOUNTER_END", 1, "Bandalar", 1, 20, 0)
        h.assertEq(next(sheet.route.down), nil)
        WowStub.lootItems = { { link = "item:278251" } }
        SideQuest.Fire("LOOT_OPENED")
        h.assertTrue(sheet.route.down["Ancient of Decay"])
        h.assertEq(c.reserveRows[1].itemID, 278202)
        click(c.bossRows[1].expand)
        h.assertEq(c.reserveRows[1].itemID, 278271)
        click(c.bossRows[1].state)
        SideQuest.Fire("LOOT_OPENED")
        h.assertEq(sheet.route.down["Ancient of Decay"], false)
        click(c.bossRows[1].state)
        h.assertEq(c.reserveRows[1].itemID, 278202)
        SideQuest.Fire("ENCOUNTER_END", 1, "Bandalar", 1, 20, 1)
        assert(sr.Import(payload))
        local groups = sr.BossGroups(sr.ActiveSheet())
        h.assertEq(groups[1].name, "Ancient of Decay")
        h.assertTrue(groups[1].folded and groups[2].down)
        WowStub.instance, WowStub.lootItems = previous, {}
    end)

    h.test("Reserves: post the next pull or a specific boss without changing the route", function()
        local c = open()
        local sr = SideQuest.SoftRes
        WowStub.SetRaid({ { name = "Leader", realm = "Of", class = "PALADIN", guid = "Player-1-UISR001" } })
        WowStub.isGroupLeader = true
        assert(sr.Import({ v = 1, code = "prepull", raid = "Hyjal Summit", allow_double = true,
            items = { { id = 278202, name = "Dreampiercer" }, { id = 278271, name = "Seed" } },
            hard_reserves = { 278202 }, entries = { { name = "Leader-Of", items = { 278271, 278271 } } } }))
        local sheet = sr.ActiveSheet()
        WowStub.chatLog = {}
        h.assertTrue(c.upcoming:GetText():find("Bandalar", 1, true))
        c.bossRows[2].post:GetScript("OnClick")()
        h.assertEq(WowStub.chatLog[1].channel, "RAID")
        h.assertTrue(WowStub.chatLog[1].msg:find("Ancient of Decay - SR", 1, true))
        h.assertTrue(WowStub.chatLog[1].msg:find("Leader-Of x2", 1, true))
        c.postNext:GetScript("OnClick")()
        h.assertTrue(WowStub.chatLog[2].msg:find("Bandalar - HARD RESERVED: ", 1, true))
        sr.MoveBoss(sheet, 2, -1)
        SideQuest.slashHandlers.sr.handler("next")
        h.assertEq(WowStub.chatLog[3].msg, WowStub.chatLog[1].msg)
        sheet.route.hidden.Bandalar = true
        sr.SetBossDown(sheet, "Ancient of Decay", true)
        h.assertTrue(c.upcoming:GetText():find("No reserves", 1, true))
        SideQuest.slashHandlers.sr.handler("next")
        h.assertTrue(WowStub.chatLog[4].msg:find("Time-Lost Battalion - No reserves.", 1, true))
        h.assertTrue(not sr.PostBoss("Ancient of Decay"))
        h.assertTrue(not sr.PostBoss("Bandalar"))
        WowStub.isGroupLeader = false
        h.assertTrue(not sr.PostBoss())
        h.assertEq(#WowStub.chatLog, 4)
        WowStub.isGroupLeader = true
    end)

    h.test("Reserves: a contested item repeats its link without splitting names or exceeding chat limits", function()
        open()
        WowStub.SetRaid({ { name = "Leader", realm = "Of", class = "PALADIN", guid = "Player-1-UISR001" } })
        WowStub.isGroupLeader = true
        local entries, sr = {}, SideQuest.SoftRes
        for i = 1, 40 do entries[i] = { name = "Raider-Number" .. i, items = { 100 } } end
        local old = WowStub.items[100]
        local link = "|cffa335ee|Hitem:100|h[Token]|h|r"
        WowStub.items[100] = { name = "Token", link = link }
        assert(sr.Import({ v = 1, code = "packed", items = { { id = 100, boss = "First" } }, entries = entries }))
        WowStub.chatLog = {}
        SideQuest.slashHandlers.sr.handler("boss First")
        local count = 0
        for _, output in ipairs(WowStub.chatLog) do
            h.assertTrue(#output.msg <= 255 and output.msg:find("First - SR " .. link, 1, true))
            for _ in output.msg:gmatch("Raider%-Number%d+") do count = count + 1 end
        end
        h.assertEq(count, 40)
        WowStub.items[100] = old
    end)

    h.test("Reserves: hover, click and Shift-click target the current pick on a recycled row", function()
        local c = open()
        local sr = SideQuest.SoftRes
        assert(sr.Import({ v = 1, code = "itemtest", title = "Links", raid = "Hyjal Summit", size = 20,
            items = { { id = 278271, name = "Seed" }, { id = 278202, name = "Dreampiercer" } },
            hard_reserves = { 278271, 278202 } }))
        SideQuest.UI.RefreshReserves()
        local oldTip, oldRef, opened, hover = _G.GameTooltip, _G.SetItemRef
        local oldBox, oldModifier, oldActive = WowStub.chatBox, WowStub.modifier, WowStub.activeChat
        _G.GameTooltip = CreateFrame("GameTooltip")
        _G.GameTooltip.SetHyperlink = function(_, ref) hover = ref end
        _G.GameTooltip.IsOwned = function() return false end
        _G.SetItemRef = function(ref) opened = ref end
        local row = c.reserveRows[1]
        row:GetScript("OnEnter")(row)
        WowStub.modifier = nil
        row:GetScript("OnClick")(row, "LeftButton")
        sr.SetBossDown(sr.ActiveSheet(), "Bandalar", true)
        WowStub.chatBox, WowStub.activeChat, WowStub.modifier = nil, nil, "CHATLINK"
        row:GetScript("OnClick")(row, "LeftButton")
        local forced = WowStub.chatBox
        WowStub.activeChat = CreateFrame("EditBox")
        row:GetScript("OnClick")(row, "LeftButton")
        local link = WowStub.activeChat:GetText()
        WowStub.ReservesTab("players")
        local m = SideQuest.UI.panels.Reserves.manager
        local saved = m.rows[1].item
        WowStub.activeChat = CreateFrame("EditBox")
        saved:GetScript("OnClick")(saved, "LeftButton")
        local inserted = WowStub.activeChat:GetText()
        WowStub.chatBox, WowStub.modifier, WowStub.activeChat = oldBox, oldModifier, oldActive
        _G.GameTooltip, _G.SetItemRef = oldTip, oldRef
        h.assertEq(hover, "item:278202")
        h.assertEq(opened, "item:278202")
        h.assertEq(forced, nil, "an addon opening the chat box breaks it")
        h.assertTrue(link:find("|Hitem:278271", 1, true))
        h.assertEq(inserted, link)
    end)

    h.test("Reserves tab: the full reserves list shows class-colored names and a x2 for a double SR", function()
        local chamber = importFixtureWithRaid({
            { name = "Legs", realm = "Behindhead", class = "PALADIN", guid = "Player-1-A" },
        })
        -- the fixture's Dreampiercer (278202) is reserved by Legs-Behindhead and Nox
        local foundDouble, foundSingle = false, false
        for _, row in ipairs(chamber.reserveRows) do
            if row:IsShown() then
                local text = row.itemLabel:GetText()
                if text:find("Seed of Unreason", 1, true) then
                    foundDouble = row.text:GetText():find(" x2", 1, true) ~= nil
                end
                if text:find("Dreampiercer", 1, true) then
                    foundSingle = true
                end
            end
        end
        h.assertTrue(foundSingle, "Dreampiercer's reserve row is shown")
        h.assertTrue(foundDouble, "Seed of Unreason shows Zo\195\171-Dawnfeather's double SR as x2")
    end)
end
