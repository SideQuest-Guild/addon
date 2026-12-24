-- tests/test_ui_console.lua
-- The officers' Console tab.

return function(h)
    h.test("navigation: raid tools stay together and a saved council page respects a demotion", function()
        h.resetAddon()
        local ui = SideQuest.UI
        ui.main = nil
        WowStub.isOfficer = true
        WowStub.inCombat = false
        SideQuestDB.ui.tab = "News"
        ui.Show()
        local bars, pages = ui.main.sections, ui.main.pageButtons
        h.assertTrue(bars.Guild:IsShown() and ui.panels.News:IsShown(), "old News bookmark opens within Guild")
        pages.Events:GetScript("OnClick")()
        h.assertTrue(bars.Guild:IsShown() and ui.panels.Events:IsShown(), "Events opens within Guild")
        ui.main:Hide()
        SideQuestDB.ui.tab = "Raids"
        ui.Show()
        h.assertTrue(bars.Guild:IsShown() and ui.panels.Events:IsShown(), "old Events bookmark follows the move")
        ui.tabButtons.Raids:GetScript("OnClick")()
        h.assertTrue(bars.Raids:IsShown() and not bars.Guild:IsShown() and ui.panels.Reserves:IsShown(), "Raids opens reserves")
        for _, page in ipairs({ "Reserves", "PUG Loot", "Ledger", "Pulls", "Raid Night", "Loot" }) do
            pages[page]:GetScript("OnClick")()
            h.assertTrue(bars.Raids:IsShown() and not bars.Console:IsShown(), "stay in Raids: " .. page)
            h.assertTrue((ui.panels[page] or ui.panels.Console.subPanels[page]):IsShown(), "opens " .. page)
        end
        ui.main:Hide()
        ui.Show()
        h.assertTrue(ui.panels.Console.subPanels.Loot:IsShown() and bars.Raids:IsShown(), "reopen council in Raids")
        ui.tabButtons.Console:GetScript("OnClick")()
        h.assertTrue(bars.Console:IsShown() and ui.panels.Console.subPanels.Roster:IsShown(), "Officers opens roster tools")
        ui.ShowConsoleSub("Loot")
        ui.main:Hide()
        WowStub.isOfficer = false
        ui.Show()
        h.assertTrue(not ui.panels.Console:IsShown() and not ui.tabButtons.Console:IsShown(), "saved officer view blocked")
        ui.tabButtons.Raids:GetScript("OnClick")()
        h.assertTrue(not pages.Loot:IsShown() and not pages["Raid Night"]:IsShown(), "officer pages hidden")
        pages.Pulls:GetScript("OnClick")()
        h.assertTrue(pages.Pulls:IsShown() and ui.panels.Pulls:IsShown(), "members can review pulls without officer tools")
        h.assertTrue(not ui.panels.Ledger.chamber.historyBtn:IsShown(), "private award history hidden")
        WowStub.isOfficer = true
        SideQuest.Fire("GUILD_ROSTER_UPDATE")
        h.assertTrue(pages.Loot:IsShown() and ui.tabButtons.Console:IsShown(), "late guild permissions take effect without reopening")
        pages.Loot:GetScript("OnClick")()
        WowStub.isOfficer = false
        SideQuest.Fire("PLAYER_GUILD_UPDATE")
        h.assertTrue(not ui.panels.Console:IsShown() and not pages.Loot:IsShown(), "losing rights exits the active council")
    end)

    h.test("console roster: an inactive member with no login on record says so instead of a 1969 date", function()
        h.resetAddon()
        SideQuest.UI.main = nil
        WowStub.inCombat = false
        WowStub.SetUnit("player", { name = "Officer1", realm = "Whitemane", class = "PRIEST", guid = "Player-1-CONSOLE1" })
        SideQuest.UI.Show()
        SideQuest.UI.ShowTab("Console")
        SideQuestDB.officerData.inactive = {
            { member_id = 1, name = "Never Seen" },
            { member_id = 2, name = "Seen Once", level = 58, last_seen_at = 1762300800, last_raid_at = 1762300800 },
            { member_id = 3, name = "No Raids", level = 42, last_seen_at = 1762300800 },
        }
        SideQuestDB.officerData.unseen = {
            { member_id = 4, name = "Fresh Recruit" },
        }
        SideQuest.UI.RefreshConsoleRoster()

        local chamber = SideQuest.UI.panels.Console.rosterChamber
        local rows = chamber.rows
        local never, seen, noRaids = rows[1].text:GetText(), rows[2].text:GetText(), rows[3].text:GetText()
        h.assertTrue(never:find("no login on record", 1, true) ~= nil, "missing last-seen reads as no login: " .. never)
        h.assertTrue(never:find("1969", 1, true) == nil and never:find("1970", 1, true) == nil, "no epoch date")
        h.assertTrue(seen:find("last seen " .. date("%Y-%m-%d", 1762300800), 1, true) ~= nil, "a real date still shows")
        h.assertTrue(seen:find("level 58", 1, true) ~= nil, "a known level shows: " .. seen)
        h.assertTrue(seen:find("last raid", 1, true) ~= nil, "a known raid date shows: " .. seen)
        h.assertTrue(noRaids:find("never raided", 1, true) == nil, "no fake 'never raided' when the raid date is unknown: " .. noRaids)
        h.assertTrue(chamber.unseenText:GetText():find("1 member has no login on record yet", 1, true) ~= nil,
            "unseen count line: " .. chamber.unseenText:GetText())

        SideQuestDB.officerData.inactive = {}
        SideQuestDB.officerData.unseen = {}
        SideQuest.UI.RefreshConsoleRoster()
        h.assertTrue(chamber.inactiveEmpty:GetText():find("No one has been away more than 14 days", 1, true) ~= nil,
            "plain empty state: " .. chamber.inactiveEmpty:GetText())
        h.assertEq(chamber.unseenText:GetText(), "", "no unseen line once everyone has a record")
    end)

    h.test("console roster: the sweep button reads clearly and explains itself", function()
        h.resetAddon()
        SideQuest.UI.main = nil
        WowStub.SetUnit("player", { name = "Officer1", realm = "Whitemane", class = "PRIEST", guid = "Player-1-CONSOLE4" })
        SideQuest.UI.Show()
        SideQuest.UI.ShowTab("Console")

        local chamber = SideQuest.UI.panels.Console.rosterChamber
        h.assertEq(chamber.sweepBtn:GetText(), "Read roster now", "button names the action, not 'sweep'")
        h.assertTrue(chamber.sweepHint:GetText():find("removes no one", 1, true) ~= nil
            or chamber.sweepHint:GetText():find("Removes no one", 1, true) ~= nil,
            "hint says it's non-destructive: " .. chamber.sweepHint:GetText())
    end)

    h.test("console sync: Import applies the pasted text instead of clearing it", function()
        h.resetAddon()
        SideQuest.UI.main = nil
        WowStub.isOfficer = true
        WowStub.SetUnit("player", { name = "Officer1", realm = "Whitemane", class = "PRIEST", guid = "Player-1-CONSOLE6" })
        SideQuest.UI.Show()
        SideQuest.UI.ShowTab("Console")
        SideQuest.UI.ShowConsoleSub("Sync")
        local chamber = SideQuest.UI.panels.Console.syncChamber

        local payload = { v = 1, generated_at = 1793500000, rules = nil, standings = {}, killed_encounters = {},
            events = {} }
        chamber.editBox:SetText(" " .. SideQuest.Codec.EncodeImport(payload) .. " ")
        chamber.importBtn:GetScript("OnClick")()
        h.assertEq(SideQuestDB.standings.generated_at, 1793500000, "the pasted import was applied")
        h.assertEq(chamber.importResult:GetText(), "Imported.", "says so next to the button")

        chamber.editBox:SetText("not an import")
        chamber.importBtn:GetScript("OnClick")()
        h.assertTrue(chamber.importResult:GetText():find("isn't a SideQuest import", 1, true) ~= nil,
            "a bad paste says so: " .. chamber.importResult:GetText())
    end)

    h.test("console sync calendar: no site events says whether the site has none or nothing was imported yet", function()
        h.resetAddon()
        SideQuest.UI.main = nil
        WowStub.isOfficer = true
        WowStub.SetUnit("player", { name = "Officer1", realm = "Whitemane", class = "PRIEST", guid = "Player-1-CONSOLE5" })
        SideQuest.UI.Show()
        SideQuest.UI.ShowTab("Console")
        SideQuest.UI.ShowConsoleSub("Sync")
        SideQuest.Calendar.loaded = true

        local chamber = SideQuest.UI.panels.Console.syncChamber
        SideQuest.UI.RefreshConsoleCalendar()
        h.assertTrue(chamber.calendarText:GetText():find("No site data yet", 1, true) ~= nil,
            "nothing imported: " .. chamber.calendarText:GetText())

        SideQuestDB.eventsAt = 1793500000
        SideQuest.UI.RefreshConsoleCalendar()
        h.assertTrue(chamber.calendarText:GetText():find("no events in the next 14 days", 1, true) ~= nil,
            "imported, the site has nothing upcoming: " .. chamber.calendarText:GetText())
    end)

    h.test("Raid Night recording control: disabled outside a raid, enabled and toggling inside one", function()
        h.resetAddon()
        SideQuest.UI.main = nil
        WowStub.isOfficer = true
        WowStub.SetUnit("player", { name = "Officer1", realm = "Whitemane", class = "PRIEST", guid = "Player-1-CONSOLE2" })
        WowStub.instance = { inInstance = false, instanceType = "none", instanceID = 0, difficultyID = 1 }
        SideQuest.UI.Show()
        SideQuest.UI.ShowTab("Console")
        SideQuest.UI.ShowConsoleSub("Raid Night")

        local chamber = SideQuest.UI.panels.Console.raidNightChamber
        h.assertTrue(not chamber.recordBtn.__enabled, "Start recording is disabled outside a raid instance")
        h.assertTrue(chamber.recordStatusText:GetText():find("Zone into the raid", 1, true) ~= nil,
            "status explains why: " .. chamber.recordStatusText:GetText())

        WowStub.instance = { inInstance = true, instanceType = "raid", instanceID = 409, difficultyID = 3, name = "Molten Core" }
        SideQuest.UI.RefreshConsoleRaidNight()
        h.assertTrue(chamber.recordBtn.__enabled, "Start recording enables once in a raid instance")
        h.assertEq(chamber.recordStatusText:GetText(), "Not recording.", "not recording yet")

        SideQuest.UI.OnClickRecordButton()
        h.assertTrue(SideQuest.Recorder.current ~= nil, "clicking Start recording starts a session")
        h.assertEq(chamber.recordBtn:GetText(), "Stop recording", "button now offers to stop")

        -- Start raid unlocks now that we're recording
        local startRow = chamber.stepRows[3]
        h.assertTrue(startRow.btn.__enabled, "Start raid step is enabled once recording")
        local loot = chamber.stepRows[5].btn
        loot:GetScript("OnClick")()
        h.assertEq(SideQuest.UI.panels.Console.activeSub, "Loot", "opens the council from the checklist")
        SideQuest.UI.ShowConsoleSub("Raid Night")
        h.assertTrue(loot.__enabled, "reviewing one drop cannot lock the council for the next one")

        SideQuest.UI.OnClickRecordButton()
        h.assertTrue(SideQuest.Recorder.current == nil, "clicking Stop recording ends the session")
        h.assertEq(chamber.recordBtn:GetText(), "Start recording", "button offers to start again")
    end)

    h.test("Raid Night: a conflicting recorder requires a second click to confirm", function()
        h.resetAddon()
        SideQuest.UI.main = nil
        WowStub.isOfficer = true
        WowStub.SetUnit("player", { name = "Officer1", realm = "Whitemane", class = "PRIEST", guid = "Player-1-CONSOLE3" })
        WowStub.instance = { inInstance = true, instanceType = "raid", instanceID = 409, difficultyID = 3, name = "Molten Core" }
        SideQuestDB.addonVersions["Officer2-Whitemane"] = {
            version = "0.5.0", seenAt = WowStub.time, officer = true,
            recording = { instance = "Molten Core", instance_id = 409, since = WowStub.time - 300 },
        }
        SideQuest.UI.Show()
        SideQuest.UI.ShowTab("Console")
        SideQuest.UI.ShowConsoleSub("Raid Night")

        local chamber = SideQuest.UI.panels.Console.raidNightChamber
        h.assertTrue(chamber.recordBtn:GetText():find("already recording", 1, true) ~= nil,
            "button names the other officer: " .. chamber.recordBtn:GetText())

        SideQuest.UI.OnClickRecordButton()
        h.assertEq(SideQuest.Recorder.current, nil, "first click only arms the confirm, doesn't start")

        SideQuest.UI.OnClickRecordButton()
        h.assertTrue(SideQuest.Recorder.current ~= nil, "second click starts recording anyway")
    end)

    h.test("console tabs: a crowded tab row narrows to fit, a roomy one keeps its padding", function()
        local function tab(textWidth, shown)
            local t = { width = 0, extraPadding = 12, label = { GetStringWidth = function() return textWidth end } }
            t.IsShown = function() return shown ~= false end
            t.Refit = function() t.width = textWidth + (t.sidePadding or 20) + t.extraPadding end
            t.Refit()
            return t
        end
        -- Roughly the Console's nine labels; Debug hidden for everyone but the Guild Master.
        local widths = { 114, 34, 66, 92, 70, 43, 92, 42, 52 }
        local function row(debugShown)
            local tabs = {}
            for i, w in ipairs(widths) do
                tabs[i] = tab(w, i < #widths or debugShown)
            end
            return tabs
        end
        local function used(tabs)
            local total, n = 0, 0
            for _, t in ipairs(tabs) do
                if t.IsShown() then
                    total, n = total + t.width, n + 1
                end
            end
            return total + (n - 1) * 3
        end

        local roomy = row(true)
        SideQuest.UI.FitTabRow(roomy, 2000, 3)
        h.assertEq(roomy[2].width, 34 + 20 + 12, "room to spare keeps the normal padding")

        local crowded = row(true)
        SideQuest.UI.FitTabRow(crowded, 778, 3)
        h.assertTrue(used(crowded) <= 778, "all nine fit: " .. used(crowded))
        h.assertTrue(crowded[2].width < 34 + 20 + 12, "padding shrank")

        local tiny = row(true)
        SideQuest.UI.FitTabRow(tiny, 100, 3)
        h.assertEq(tiny[2].width, 34 + 4 + 12, "padding never goes below the minimum")

        local noDebug = row(false)
        SideQuest.UI.FitTabRow(noDebug, 778, 3)
        h.assertTrue(noDebug[2].width > crowded[2].width, "a hidden tab leaves more room for the rest")
    end)
end
