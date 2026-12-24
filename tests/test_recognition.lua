return function(h)
    local function setup(rank, level, badge)
        h.resetAddon()
        WowStub.SetForever(true)
        WowStub.isOfficer = true
        WowStub.guildName = "SideQuest"
        WowStub.SetUnit("player", { name = "Zed", realm = "Officer", class = "PRIEST" })
        local row = { name = "River Song", rank = rank, level = level, online = true }
        WowStub.guildRoster = { row }
        local main = "river-song"
        local member = { main = main, characters = { { name = main, is_main = true } }, badges = {} }
        if badge then member.badges[1] = { id = badge } end
        SideQuestDB.guild.members = { member }
        return row, member
    end

    local function sweep()
        SideQuest.Roster.Sweep(true)
        h.assertEq(#SideQuestDB.debug.log, 0, "no event handler errors")
    end

    local function message()
        h.assertEq(#WowStub.chatLog, 1)
        h.assertEq(WowStub.chatLog[1].channel, "OFFICER")
        h.assertEq(#SideQuestDB.pending.announcements, 0)
        return WowStub.chatLog[1].msg
    end

    h.test("recognition: a veteran isn't a new 60; a real ding gets one officer message, not a promotion", function()
        setup("Adventurer", 60)
        sweep()
        h.assertEq(#WowStub.chatLog, 0)
        local row, member = setup("Adventurer", 59)
        sweep()
        row.level = 60
        sweep()
        local msg = message()
        h.assertTrue(msg:find("River-Song: hit 60!", 1, true) and not msg:find("->", 1, true))
        member.badges = { { id = "raid_regular" } }
        SideQuest.Fire("SQ_IMPORT_APPLIED", {})
        h.assertEq(#WowStub.chatLog, 1, "quiet period")
        WowStub.Advance(600)
        sweep()
        h.assertEq(#WowStub.chatLog, 2)
        h.assertTrue(WowStub.chatLog[2].msg:find("Adventurer -> Seasoned Adventurer", 1, true) ~= nil)
        SideQuest.InitDB()
        WowStub.Advance(601)
        sweep()
        h.assertEq(#WowStub.chatLog, 2, "saved reminder survives reinitialization")
    end)

    h.test("recognition: combine ding and highest eligible promotion; no level 59 Seasoned", function()
        local row = setup("New Arrival", 59, "raid_regular")
        sweep()
        h.assertEq(#WowStub.chatLog, 0)
        row.level = 60
        sweep()
        local msg = message()
        h.assertTrue(msg:find("hit 60!", 1, true) and msg:find("New Arrival -> Seasoned Adventurer", 1, true) ~= nil)
    end)

    h.test("recognition: 14 days alone isn't enough; sync with First Steps unlocks Adventurer", function()
        local _, member = setup("New Arrival", 23)
        sweep()
        WowStub.Advance(14 * 86400)
        sweep()
        h.assertEq(#WowStub.chatLog, 0)
        member.badges = { { id = "first_steps" } }
        SideQuest.Fire("SQ_IMPORT_APPLIED", {})
        h.assertTrue(message():find("New Arrival -> Adventurer", 1, true) ~= nil)
    end)

    h.test("recognition: use the latest guild join, not a previous stint or the invite", function()
        setup("New Arrival", 20, "first_steps")
        WowStub.guildEvents = {
            { kind = "join", player1 = "River Song", days = 25 },
            { kind = "quit", player1 = "River Song", days = 18 },
            { kind = "invite", player1 = "Zed Officer", player2 = "River Song", days = 17 },
            { kind = "join", player1 = "River Song", days = 13, hours = 23 },
        }
        SideQuest.GuildLog.Capture()
        sweep()
        h.assertEq(#WowStub.chatLog, 0)
        WowStub.Advance(3600)
        sweep()
        h.assertTrue(message():find("14 days + First Steps", 1, true) ~= nil)
    end)

    h.test("recognition: ignore alts, higher ranks, non-officers, opt-out and other guilds", function()
        local row, member = setup("Seasoned Advent", 60, "raid_regular")
        sweep()
        row.rank = "Alternate Path"
        sweep()
        row.rank = "Adventurer"
        member.main = "other-main"
        sweep()
        member.main = "river-song"
        WowStub.isOfficer = false
        sweep()
        WowStub.isOfficer = true
        WowStub.guildName = "Another Guild"
        sweep()
        WowStub.guildName = "SideQuest"
        h.assertEq(#WowStub.chatLog, 0)
        SideQuest.slashHandlers.recognition.handler("off")
        sweep()
        h.assertEq(#WowStub.chatLog, 1)
        h.assertTrue(WowStub.chatLog[1]:find("reminders: off", 1, true))
        SideQuest.slashHandlers.recognition.handler("on")
        h.assertTrue(WowStub.chatLog[2]:find("reminders: on", 1, true))
        WowStub.chatLog = {}
        sweep()
        h.assertTrue(message():find("Raid Regular", 1, true) ~= nil)
    end)

    h.test("recognition: combat delay rechecks the live rank and permission before posting", function()
        local row = setup("Adventurer", 60, "raid_regular")
        WowStub.inCombat = true
        sweep()
        row.rank = "Seasoned Advent"
        WowStub.inCombat = false
        WowStub.FireEvent("PLAYER_REGEN_ENABLED")
        h.assertEq(#WowStub.chatLog, 0)
        row.rank = "Adventurer"
        WowStub.inCombat = true
        sweep()
        WowStub.isOfficer, WowStub.inCombat = false, false
        WowStub.FireEvent("PLAYER_REGEN_ENABLED")
        h.assertEq(#WowStub.chatLog, 0)
    end)

    h.test("recognition: simultaneous officers yield once and remember the winner's officer chat", function()
        setup("Adventurer", 60, "raid_regular")
        WowStub.inCombat = true
        sweep()
        local function claim(channel)
            WowStub.FireEvent("CHAT_MSG_ADDON", SideQuest.Comm.PREFIX, "RANK_CHECK|River-Song|seasoned", channel, "Ada Officer")
        end
        claim("OFFICER")
        WowStub.inCombat = false
        WowStub.FireEvent("PLAYER_REGEN_ENABLED")
        h.assertEq(#WowStub.chatLog, 0)
        WowStub.FireEvent("CHAT_MSG_OFFICER", "[SideQuest] River-Song: Review promotion: Adventurer -> Seasoned Adventurer (level 60 + Raid Regular).")
        WowStub.Advance(601)
        sweep()
        h.assertEq(#WowStub.chatLog, 0)
        claim("OFFICER")
        local last = WowStub.addonMessages[#WowStub.addonMessages]
        h.assertEq(last.channel, "OFFICER")
        h.assertEq(last.message, "RANK_SEEN|River-Song|seasoned")
    end)
end
