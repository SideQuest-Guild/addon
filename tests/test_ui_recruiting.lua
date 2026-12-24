-- tests/test_ui_recruiting.lua
-- The Recruiting tab: everyone sees it, the empty state before any data arrives, all-time stat tiles, the drive
-- picker (defaulting to the live drive), and switching the selected drive.

return function(h)
    local function samplePayload(generatedAt)
        return {
            drives = {
                { event_id = "evt-live", title = "Summer drive", starts_at = generatedAt - 86400,
                    ends_at = generatedAt + 6 * 86400, settles_at = generatedAt + 13 * 86400,
                    prize_copper = 100000, state = "live",
                    totals = { invited = 5, joined = 3, counting = 1, qualified = 2, disqualified = 2, officer = 1 },
                    leaders = { { inviter = "Newbie-Whitemane", member_name = nil, invited = 5, joined = 3,
                        counting = 1, qualified = 2, disqualified = 2 } },
                    winners = { "Newbie-Whitemane" }, paid = {},
                    daily_invites = { 2, 3 }, daily_joins = { 1, 2 } },
                { event_id = "evt-settled", title = "Spring drive", starts_at = generatedAt - 20 * 86400,
                    ends_at = generatedAt - 13 * 86400, settles_at = generatedAt - 6 * 86400,
                    prize_copper = 100000, state = "settled",
                    totals = { invited = 2, joined = 2, counting = 0, qualified = 1, disqualified = 1, officer = 0 },
                    leaders = { { inviter = "Old-Whitemane", invited = 2, joined = 2, counting = 0,
                        qualified = 1, disqualified = 1 } },
                    winners = { "Old-Whitemane" }, paid = { "Old-Whitemane" },
                    daily_invites = { 1, 1 }, daily_joins = { 1, 1 } },
            },
            recruiters = {
                { name = "Newbie", characters = { "Newbie-Whitemane" }, drives = 1, invited = 5, joined = 3,
                    qualified = 2, wins = 0, won_copper = 0 },
                { name = "Old", characters = { "Old-Whitemane" }, drives = 1, invited = 2, joined = 2,
                    qualified = 1, wins = 1, won_copper = 10000 },
            },
            officer_recruits = 1,
        }
    end

    local function open()
        h.resetAddon()
        SideQuest.UI.main = nil
        WowStub.inCombat = false
        WowStub.SetUnit("player", { name = "Demo1", realm = "Whitemane", class = "PRIEST", guid = "Player-1-RECUI01" })
        SideQuest.UI.Show()
        SideQuest.UI.ShowTab("Recruiting")
        return SideQuest.UI.panels.Recruiting.chamber
    end

    h.test("recruiting tab: before any data arrives it says how the data gets here", function()
        local chamber = open()
        h.assertTrue(chamber.emptyText:IsShown(), "empty state shown")
        h.assertTrue(chamber.emptyText:GetText():find("officer", 1, true) ~= nil,
            "empty state names the officer's site sync: " .. chamber.emptyText:GetText())
        h.assertTrue(not chamber.tiles.drives:IsShown(), "stat tiles hidden with no data")
    end)

    h.test("recruiting tab: stat tiles sum the all-time recruiters, with percentages", function()
        local chamber = open()
        SideQuest.Recruiting.Load(samplePayload(WowStub.time), WowStub.time)
        SideQuest.UI.RefreshRecruiting()
        h.assertTrue(not chamber.emptyText:IsShown(), "empty state gone")
        h.assertEq(chamber.tiles.drives.big:GetText(), "2", "2 drives run")
        h.assertEq(chamber.tiles.invited.big:GetText(), "7", "7 invited (5+2)")
        h.assertTrue(chamber.tiles.joined.big:GetText():find("5", 1, true) ~= nil,
            "5 joined: " .. chamber.tiles.joined.big:GetText())
    end)

    h.test("recruiting tab: the drive picker defaults to the live drive", function()
        local chamber = open()
        SideQuest.Recruiting.Load(samplePayload(WowStub.time), WowStub.time)
        SideQuest.UI.RefreshRecruiting()
        h.assertEq(chamber.driveTitle:GetText(), "Summer drive", "live drive shown by default")
        h.assertTrue(chamber.driveRows[1]:IsShown(), "first drive row shown")
        h.assertTrue(chamber.driveRows[2]:IsShown(), "second drive row shown")
    end)

    h.test("recruiting tab: clicking a drive row switches the selected drive and its funnel", function()
        local chamber = open()
        SideQuest.Recruiting.Load(samplePayload(WowStub.time), WowStub.time)
        SideQuest.UI.RefreshRecruiting()

        -- the settled drive's row (second, since drives are newest-first and the live one sorts first here)
        chamber.driveRows[2]:GetScript("OnClick")()
        h.assertEq(chamber.driveTitle:GetText(), "Spring drive", "selection switched")
        h.assertEq(chamber.funnel.cols[1].number:GetText(), "2", "funnel invited count for the settled drive")
        h.assertEq(chamber.funnel.cols[4].number:GetText(), "1", "funnel qualified count for the settled drive")
    end)

    h.test("recruiting tab: tied leaders share first place, but zero qualifiers never trigger a lead", function()
        local chamber = open()
        local payload = samplePayload(WowStub.time)
        local drive = payload.drives[1]
        drive.leaders[2] = { inviter = "DemoB", invited = 2, qualified = 2 }
        drive.leaders[3] = { inviter = "DemoC", invited = 2, qualified = 1 }
        drive.winners[2] = "DemoB"
        SideQuest.Recruiting.Load(payload, WowStub.time)
        h.assertEq(chamber.leaderRows[2].rank:GetText(), "T1", "both leaders share first")
        h.assertEq(chamber.leaderRows[3].rank:GetText(), "3", "next rank accounts for both leaders")
        h.assertTrue(chamber.tieNote:IsShown(), "tie called out above the standings")
        drive.winners = {}
        for _, row in ipairs(drive.leaders) do row.qualified = 0 end
        SideQuest.Recruiting.Load(payload, WowStub.time + 1)
        h.assertTrue(not chamber.tieNote:IsShown(), "nobody is winning before a recruit qualifies")
        h.assertEq(chamber.leaderRows[2].status:GetText(), "", "old leader indicators cleared")
    end)

    h.test("recruiting tab: a settled drive's winner shows Paid, an unpaid one shows Owed", function()
        local chamber = open()
        local payload = samplePayload(WowStub.time)
        payload.drives[2].paid = {}
        SideQuest.Recruiting.Load(payload, WowStub.time)
        SideQuest.UI.RefreshRecruiting()
        chamber.driveRows[2]:GetScript("OnClick")()
        h.assertTrue(chamber.leaderRows[1].status:GetText():find("Owed", 1, true) ~= nil,
            "unpaid settled winner: " .. chamber.leaderRows[1].status:GetText())

        payload.drives[2].paid = { "Old-Whitemane" }
        SideQuest.Recruiting.Load(payload, WowStub.time + 1)
        SideQuest.UI.RefreshRecruiting()
        h.assertTrue(chamber.leaderRows[1].status:GetText():find("Paid", 1, true) ~= nil,
            "paid settled winner: " .. chamber.leaderRows[1].status:GetText())
    end)

    h.test("recruiting tab: the footnote names officer recruits and when the data is from", function()
        local chamber = open()
        SideQuest.Recruiting.Load(samplePayload(WowStub.time), WowStub.time)
        SideQuest.UI.RefreshRecruiting()
        local text = chamber.footnote:GetText()
        h.assertTrue(text:find("1 recruit", 1, true) ~= nil, "officer_recruits count: " .. text)
        h.assertTrue(text:lower():find("officers", 1, true) ~= nil, "mentions officers: " .. text)
    end)
end
