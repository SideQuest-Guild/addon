-- tests/test_recruiting.lua
-- Recruiting.lua: the site's recruitment drives and all-time recruiter stats (contract GameImportRecruiting) reach
-- every member the same way events do -- officers get them from the import and share them in the standings
-- broadcast, newer generated_at wins, and an older payload without `recruiting` keeps what's stored. Plus the
-- Recruiting tab's pure view-model helpers: default drive selection, funnel numbers, percentages at zero.

return function(h)
    local function samplePayload(generatedAt)
        return {
            v = 1, generated_at = generatedAt, rules = nil, standings = {}, killed_encounters = {},
            recruiting = {
                drives = {
                    { event_id = "evt-1", title = "Spring drive", starts_at = generatedAt - 86400,
                        ends_at = generatedAt + 86400, settles_at = generatedAt + 7 * 86400,
                        prize_copper = 100000, state = "live",
                        totals = { invited = 4, joined = 3, counting = 1, qualified = 2, disqualified = 1,
                            officer = 0 },
                        leaders = { { inviter = "Newbie-Whitemane", invited = 4, joined = 3, counting = 1,
                            qualified = 2, disqualified = 1 } },
                        winners = { "Newbie-Whitemane" }, paid = {},
                        daily_invites = { 2, 2 }, daily_joins = { 1, 2 } },
                },
                recruiters = {
                    { name = "Newbie", characters = { "Newbie-Whitemane" }, drives = 1, invited = 4, joined = 3,
                        qualified = 2, wins = 1, won_copper = 10000 },
                },
                officer_recruits = 1,
            },
        }
    end

    h.test("recruiting: an import stores recruiting and stamps recruitingAt from generated_at", function()
        h.resetAddon()
        SideQuest.Sync.ApplyImport(samplePayload(WowStub.time))
        h.assertEq(#SideQuest.Recruiting.Drives(), 1, "drive stored")
        h.assertEq(SideQuest.Recruiting.Drives()[1].title, "Spring drive", "drive title")
        h.assertEq(SideQuestDB.recruitingAt, WowStub.time, "recruitingAt stamped from generated_at")
        h.assertTrue(SideQuest.Recruiting.EverReceived(), "recruiting counts as received")
    end)

    h.test("recruiting: a member gets an officer's recruiting data with the standings broadcast", function()
        h.resetAddon()
        WowStub.isOfficer = true
        WowStub.SetUnit("player", { name = "Officername", realm = "Whitemane", class = "PRIEST",
            guid = "Player-1-REC0001" })
        SideQuest.Sync.ApplyImport(samplePayload(WowStub.time))
        local officerMessages = WowStub.addonMessages

        h.resetAddon()
        WowStub.isOfficer = false
        WowStub.SetUnit("player", { name = "Membername", realm = "Whitemane", class = "HUNTER",
            guid = "Player-1-REC0002" })
        WowStub.addonMessages = officerMessages
        for _, m in ipairs(WowStub.addonMessages) do
            WowStub.DeliverAddonMessage("Officername-Whitemane", m.message)
        end

        h.assertEq(#SideQuest.Recruiting.Drives(), 1, "member has the officer's drive")
        h.assertEq(SideQuest.Recruiting.Drives()[1].event_id, "evt-1", "with its event id")
        h.assertTrue(SideQuest.Recruiting.EverReceived(), "recruiting counts as received")
    end)

    h.test("recruiting: a newer broadcast's recruiting replaces the older one", function()
        h.resetAddon()
        local at = WowStub.time
        SideQuest.Sync.ApplyImport(samplePayload(at))
        local newer = samplePayload(at + 100)
        newer.recruiting.drives[1].title = "Summer drive"
        local chunks = SideQuest.Comm.ChunkMessage("STANDINGS", SideQuestJSON.encode({
            generated_at = at + 100, rows = {}, recruiting = newer.recruiting,
        }))
        for _, chunk in ipairs(chunks) do
            WowStub.DeliverAddonMessage("Officer2-Whitemane", chunk)
        end
        h.assertEq(SideQuest.Recruiting.Drives()[1].title, "Summer drive", "newer recruiting replaces the older")
        h.assertEq(SideQuestDB.recruitingAt, at + 100, "recruitingAt follows the newer broadcast")
    end)

    h.test("recruiting: an older/predates-recruiting broadcast leaves stored recruiting untouched", function()
        h.resetAddon()
        local at = WowStub.time
        SideQuest.Sync.ApplyImport(samplePayload(at))

        -- an officer on an addon that predates recruiting sharing: no `recruiting` field at all
        local chunks = SideQuest.Comm.ChunkMessage("STANDINGS", SideQuestJSON.encode({
            generated_at = at + 50, rows = {},
        }))
        for _, chunk in ipairs(chunks) do
            WowStub.DeliverAddonMessage("OldOfficer-Whitemane", chunk)
        end
        h.assertEq(SideQuest.Recruiting.Drives()[1].title, "Spring drive", "recruiting kept from the missing field")
        h.assertEq(SideQuestDB.recruitingAt, at, "recruitingAt unchanged")

        -- a stale broadcast that does carry recruiting, but with an older generated_at
        local staleChunks = SideQuest.Comm.ChunkMessage("STANDINGS", SideQuestJSON.encode({
            generated_at = at - 10, rows = {}, recruiting = { drives = {}, recruiters = {}, officer_recruits = 0 },
        }))
        for _, chunk in ipairs(staleChunks) do
            WowStub.DeliverAddonMessage("StaleOfficer-Whitemane", chunk)
        end
        h.assertEq(SideQuest.Recruiting.Drives()[1].title, "Spring drive", "a stale broadcast never clobbers newer data")
    end)

    h.test("recruiting view-model: DefaultDrive prefers the live drive, else the newest", function()
        h.resetAddon()
        SideQuestDB.recruiting = {
            drives = {
                { event_id = "evt-newest", state = "settled" },
                { event_id = "evt-live", state = "live" },
                { event_id = "evt-oldest", state = "settled" },
            },
        }
        h.assertEq(SideQuest.Recruiting.DefaultDrive().event_id, "evt-live", "the live drive wins even if not first")

        SideQuestDB.recruiting.drives = {
            { event_id = "evt-newest", state = "settling" },
            { event_id = "evt-oldest", state = "settled" },
        }
        h.assertEq(SideQuest.Recruiting.DefaultDrive().event_id, "evt-newest", "else the newest (first, newest-first)")

        SideQuestDB.recruiting.drives = {}
        h.assertEq(SideQuest.Recruiting.DefaultDrive(), nil, "nil with no drives")
    end)

    h.test("recruiting view-model: DriveFunnel reads totals, defaulting every field to 0", function()
        h.resetAddon()
        local funnel = SideQuest.Recruiting.DriveFunnel({ totals = { invited = 10, joined = 6, qualified = 2 } })
        h.assertEq(funnel.invited, 10, "invited")
        h.assertEq(funnel.joined, 6, "joined")
        h.assertEq(funnel.counting, 0, "counting defaults to 0")
        h.assertEq(funnel.qualified, 2, "qualified")
        h.assertEq(funnel.disqualified, 0, "disqualified defaults to 0")
        h.assertEq(SideQuest.Recruiting.DriveFunnel(nil).invited, 0, "a nil drive funnels to all zeroes")
    end)

    h.test("recruiting view-model: Pct never divides by zero", function()
        h.assertEq(SideQuest.Recruiting.Pct(3, 0), 0, "zero denominator is 0%, not an error")
        h.assertEq(SideQuest.Recruiting.Pct(0, 0), 0, "zero over zero is 0%")
        h.assertEq(SideQuest.Recruiting.Pct(1, 3), 33, "rounds to the nearest integer")
        h.assertEq(SideQuest.Recruiting.Pct(2, 3), 67, "rounds up at .5 and above")
    end)

    h.test("recruiting view-model: AllTimeStats sums recruiters and computes join/qualify rates", function()
        h.resetAddon()
        SideQuestDB.recruiting = {
            drives = { {}, {} },
            recruiters = {
                { invited = 10, joined = 5, qualified = 2, won_copper = 10000 },
                { invited = 6, joined = 3, qualified = 3, won_copper = 20000 },
            },
        }
        local stats = SideQuest.Recruiting.AllTimeStats()
        h.assertEq(stats.drives, 2, "drive count")
        h.assertEq(stats.invited, 16, "invited summed")
        h.assertEq(stats.joined, 8, "joined summed")
        h.assertEq(stats.joinedPct, 50, "8/16 joined")
        h.assertEq(stats.qualified, 5, "qualified summed")
        h.assertEq(stats.qualifiedPct, 63, "5/8 qualified, rounded")
        h.assertEq(stats.wonCopper, 30000, "gold won summed")

        SideQuestDB.recruiting = { drives = {}, recruiters = {} }
        local empty = SideQuest.Recruiting.AllTimeStats()
        h.assertEq(empty.invited, 0, "no recruiters: zero invited")
        h.assertEq(empty.joinedPct, 0, "no recruiters: 0% joined, not a division error")
    end)

    h.test("recruiting view-model: DriveTodayIndex only applies to a live drive, within its daily arrays", function()
        h.resetAddon()
        local t = WowStub.time
        local live = { state = "live", starts_at = t - 2 * 86400, daily_invites = { 1, 2, 3 } }
        h.assertEq(SideQuest.Recruiting.DriveTodayIndex(live, t), 3, "today is day 3 of the drive")
        h.assertEq(SideQuest.Recruiting.DriveTodayIndex({ state = "settled", starts_at = t }, t), nil,
            "a settled drive has no 'today' marker")
        h.assertEq(SideQuest.Recruiting.DriveTodayIndex({ state = "live", starts_at = t + 86400 }, t), nil,
            "before the drive starts: out of range")
    end)
end
