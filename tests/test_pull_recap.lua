-- tests/test_pull_recap.lua
-- The pull recap window (UI/PullRecap.lua): posting picks RAID/PARTY/local, only ticked lines go out, the
-- prefix and 255-char cap, and the once-per-recap-id login notice.

return function(h)
    local function demoRecap(overrides)
        local recap = {
            id = "PULL1",
            url = "https://sidequest-guild.com/pulls/pull/?id=PULL1",
            encounter = "Onyxia",
            attempt = 5,
            success = false,
            boss_hp_pct = 36.6,
            fight_s = 713,
            started_at = 1765769937,
            headline = "Close -- healing fell behind during Wing Buffet phase.",
            lines = {
                { kind = "death", name = "Naughty", text = "Naughty died to Flame Breath at 4:26" },
                { kind = "avoidable", name = "Miradon", text = "Miradon stood in Tail Sweep: 2 hits, 1,414 damage" },
            },
        }
        for k, v in pairs(overrides or {}) do
            recap[k] = v
        end
        return recap
    end

    local function setup()
        h.resetAddon()
        SideQuestCompanionPullRecap = nil
        WowStub.chatLog = {}
        WowStub.SetRaid({})
        WowStub.inRaid = false
        if SideQuest.UI.pullRecap then
            SideQuest.UI.pullRecap:Hide()
            SideQuest.UI.pullRecap = nil
        end
    end

    local function printedLines()
        local printed = {}
        for _, e in ipairs(WowStub.chatLog) do
            if type(e) == "string" then
                table.insert(printed, e)
            end
        end
        return printed
    end

    local function sentMessages()
        local sent = {}
        for _, e in ipairs(WowStub.chatLog) do
            if type(e) == "table" then
                table.insert(sent, e)
            end
        end
        return sent
    end

    h.test("Pull recap: FightLabel/HeaderLabel/Prefix wording for a wipe and a kill", function()
        setup()
        local wipe = demoRecap()
        h.assertEq(SideQuest.PullRecap.FightLabel(wipe), "wipe 5 (37%)", "wipe fight label rounds the percent")
        h.assertEq(SideQuest.PullRecap.HeaderLabel(wipe), "Wipe 5 at 37%", "wipe header label")
        h.assertEq(SideQuest.PullRecap.Prefix(wipe), "SideQuest recap -- Onyxia wipe 5 (37%):", "wipe chat prefix")

        local kill = demoRecap({ success = true, boss_hp_pct = nil })
        h.assertEq(SideQuest.PullRecap.FightLabel(kill), "kill", "kill fight label")
        h.assertEq(SideQuest.PullRecap.HeaderLabel(kill), "Kill", "kill header label")
        h.assertEq(SideQuest.PullRecap.Prefix(kill), "SideQuest recap -- Onyxia kill:", "kill chat prefix")
    end)

    h.test("Post to raid: RAID in a raid, PARTY in a party, printed locally solo", function()
        setup()
        local lines = { "Line one", "Line two" }
        local prefix = "SideQuest recap -- Onyxia wipe 5 (37%):"

        h.assertEq(SideQuest.PullRecap.Post(prefix, lines), nil, "no group: nothing goes to a channel")
        local printed = printedLines()
        h.assertEq(#printed, 2, "prints every line locally")
        h.assertTrue(printed[1]:find(prefix, 1, true) ~= nil, "the prefix is on the first printed line")

        WowStub.chatLog = {}
        WowStub.SetRaid({ { name = "Leader", realm = "Of", class = "PALADIN", guid = "Player-1-0001" } })
        h.assertEq(SideQuest.PullRecap.Post(prefix, lines), "RAID", "posts to RAID in a raid")
        local sent = sentMessages()
        h.assertEq(#sent, 2, "one chat message per line")
        h.assertEq(sent[1].channel, "RAID", "first message to RAID")
        h.assertEq(sent[1].msg, prefix .. " Line one", "prefix glued onto the first line only")
        h.assertEq(sent[2].msg, "Line two", "later lines carry no prefix")

        WowStub.chatLog = {}
        WowStub.SetRaid({})
        WowStub.raidCount = 1 -- IsInGroup() true, IsInRaid() false: a party with no raid
        h.assertEq(SideQuest.PullRecap.Post(prefix, lines), "PARTY", "posts to PARTY in a party with no raid")
        h.assertEq(sentMessages()[1].channel, "PARTY", "sent to PARTY")
    end)

    h.test("Posted messages cap at 255 characters each", function()
        setup()
        WowStub.SetRaid({ { name = "Leader", realm = "Of", class = "PALADIN", guid = "Player-1-0001" } })
        local longLine = string.rep("x", 300)
        local messages = SideQuest.PullRecap.BuildMessages("Prefix:", { longLine, longLine })
        h.assertEq(#messages[1], 255, "first message capped at 255 characters")
        h.assertEq(#messages[2], 255, "later messages capped too")
    end)

    h.test("Post to raid sends only the ticked lines", function()
        setup()
        SideQuestCompanionPullRecap = demoRecap()
        WowStub.SetRaid({ { name = "Leader", realm = "Of", class = "PALADIN", guid = "Player-1-0001" } })

        SideQuest.UI.ShowPullRecap()
        local popup = SideQuest.UI.pullRecap
        h.assertTrue(popup ~= nil, "window built")
        h.assertEq(#popup.rows, 3, "one row per callout line, plus the full-review row")
        for _, row in ipairs(popup.rows) do
            h.assertEq(row.cb:GetChecked(), false, "unticked by default")
        end
        popup.rows[2].cb:SetChecked(true) -- tick only the second line

        popup.postBtn:GetScript("OnClick")()

        local sent = sentMessages()
        h.assertEq(#sent, 1, "only the ticked line is posted")
        h.assertTrue(sent[1].msg:find("Miradon stood in Tail Sweep", 1, true) ~= nil, "the ticked line's text")
        h.assertTrue(sent[1].msg:find("SideQuest recap -- Onyxia wipe 5 (37%):", 1, true) ~= nil,
            "prefixed since it's the only message sent")
    end)

    h.test("Post to raid includes the optional full-review line only when its box is ticked", function()
        setup()
        SideQuestCompanionPullRecap = demoRecap()
        WowStub.SetRaid({ { name = "Leader", realm = "Of", class = "PALADIN", guid = "Player-1-0001" } })
        SideQuest.UI.ShowPullRecap()
        local popup = SideQuest.UI.pullRecap
        h.assertEq(#popup.rows, 3, "the two callouts plus the full-review row")
        h.assertTrue(popup.rows[3].lineText:find("Full review: https://sidequest-guild.com", 1, true) ~= nil,
            "the last row is the full-review link")

        popup.rows[3].cb:SetChecked(true)
        popup.postBtn:GetScript("OnClick")()
        h.assertEq(#sentMessages(), 1, "only the ticked full-review row went out")
    end)

    h.test("Pulls posts selected lines inline and reopens on that tab without a popup", function()
        setup()
        local ui = SideQuest.UI
        ui.Show()
        ui.main.pageButtons.Pulls:GetScript("OnClick")()
        h.assertTrue(ui.panels.Pulls.emptyText:IsShown())
        ui.main:Hide()
        SideQuestCompanionPullRecap = demoRecap()
        WowStub.SetRaid({ { name = "Leader", realm = "Of", class = "PALADIN", guid = "Player-1-0001" } })
        ui.Show()
        local panel = ui.panels.Pulls
        h.assertTrue(panel:IsShown() and not panel.emptyText:IsShown() and not ui.pullRecap)
        panel.rows[2].cb:SetChecked(true)
        panel.postBtn:GetScript("OnClick")()
        local sent = sentMessages()
        h.assertEq(#sent, 1)
        h.assertTrue(sent[1].msg:find("Miradon stood in Tail Sweep", 1, true) ~= nil)
        ui.main:Hide()
    end)

    h.test("No recap: the window says so instead of listing anything", function()
        setup()
        SideQuest.UI.ShowPullRecap()
        local popup = SideQuest.UI.pullRecap
        h.assertTrue(popup.emptyText:IsShown(), "shows the no-recap message")
        h.assertTrue(popup.emptyText:GetText():find("/reload", 1, true) ~= nil, "mentions needing a /reload")
        h.assertEq(#popup.rows, 0, "no rows built with nothing to show")
    end)

    h.test("Login notice fires once per new recap id", function()
        setup()
        SideQuestCompanionPullRecap = demoRecap()

        SideQuest.Fire("PLAYER_LOGIN")
        local printed = printedLines()
        h.assertEq(#printed, 1, "one notice for the new recap")
        h.assertTrue(printed[1]:find("Onyxia wipe 5 (37%) is ready -- /sq recap", 1, true) ~= nil,
            "names the boss, the wipe and the command")
        h.assertEq(SideQuestDB.pullRecap.lastShownId, "PULL1", "remembers the shown id")

        WowStub.chatLog = {}
        SideQuest.Fire("PLAYER_LOGIN") -- same recap still installed; no reminder this time
        h.assertEq(#printedLines(), 0, "no repeat notice for the same recap")

        SideQuestCompanionPullRecap = demoRecap({ id = "PULL2", attempt = 6 })
        SideQuest.Fire("PLAYER_LOGIN")
        h.assertEq(#printedLines(), 1, "a genuinely new recap id notices again")
    end)
end
