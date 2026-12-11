-- tests/test_combat_logging.lua
-- Auto combat logging for pull reviews (CombatLogging.lua): starting in a
-- raid, the retry/confirm state machine, the settings gates, never
-- stopping a session we didn't start, and /sq log.

return function(h)
    local CL = SideQuest.CombatLogging

    local function lastChatLine()
        return WowStub.chatLog[#WowStub.chatLog]
    end

    h.test("Start turns on Advanced Combat Logging and LoggingCombat, and says so in chat", function()
        h.resetAddon()
        h.assertEq(WowStub.combatLog.cvar.advancedCombatLogging, "0", "ACL off to start")

        CL.Start()

        h.assertEq(WowStub.combatLog.cvar.advancedCombatLogging, "1", "ACL turned on")
        h.assertTrue(WowStub.combatLog.on, "LoggingCombat turned on")
        h.assertTrue(CL.startedByUs, "marked as started by us")
        h.assertEq(lastChatLine(), "|cff33ccffSideQuest|r: Combat logging on for pull reviews.", "chat note printed")
    end)

    h.test("Start does nothing when logging (or ACL) is already on", function()
        h.resetAddon()
        WowStub.combatLog.on = true
        WowStub.combatLog.cvar.advancedCombatLogging = "1"
        local callsBefore = WowStub.combatLog.setCalls

        CL.Start()

        h.assertEq(WowStub.combatLog.setCalls, callsBefore, "no LoggingCombat call made")
        h.assertEq(CL.startedByUs, false, "not claimed as ours: it was already on")
    end)

    h.test("a start the client silently ignores is retried until it confirms", function()
        h.resetAddon()
        -- The simulated client ignores the first 3 LoggingCombat(true) calls (the initial
        -- call plus the first two retries), then accepts the third retry.
        WowStub.combatLog.refuseStartCalls = 3

        CL.Start()

        h.assertTrue(WowStub.combatLog.on, "eventually confirmed on")
        h.assertTrue(CL.startedByUs, "marked as started by us")
        h.assertEq(WowStub.combatLog.setCalls, 4, "one initial call plus three retries")
        h.assertEq(lastChatLine(), "|cff33ccffSideQuest|r: Combat logging on for pull reviews.",
            "chat note printed once, right after the first successful call")
    end)

    h.test("a start that never confirms warns instead of claiming ownership silently", function()
        h.resetAddon()
        -- Refuse every attempt: the initial call plus all six retries.
        WowStub.combatLog.refuseStartCalls = 999

        CL.Start()

        h.assertEq(WowStub.combatLog.on, false, "never actually turned on")
        h.assertTrue(CL.startedByUs, "still marked as started by us: the call itself was accepted")
        local sawWarning = false
        for _, line in ipairs(WowStub.chatLog) do
            if line:find("may not have started", 1, true) then
                sawWarning = true
            end
        end
        h.assertTrue(sawWarning, "warned that logging may not have started")
    end)

    h.test("Stop only stops a session this addon started", function()
        h.resetAddon()
        CL.Start()
        h.assertTrue(WowStub.combatLog.on, "logging on")

        CL.Stop()
        h.assertEq(WowStub.combatLog.on, false, "logging stopped")
        h.assertEq(CL.startedByUs, false, "ownership cleared")

        -- Someone else's logging session (started by the player, or another addon): never touched.
        WowStub.combatLog.on = true
        CL.startedByUs = false
        CL.Stop()
        h.assertTrue(WowStub.combatLog.on, "untouched: we never started it")
    end)

    h.test("Check starts logging on entering a raid, and stops only our own session on leaving", function()
        h.resetAddon()
        WowStub.instance = { inInstance = false, instanceType = "none", instanceID = 0, difficultyID = 1 }
        CL.Check()
        h.assertEq(WowStub.combatLog.on, false, "not in an instance: nothing started")

        WowStub.instance = { inInstance = true, instanceType = "raid", instanceID = 409, difficultyID = 3 }
        WowStub.FireEvent("PLAYER_ENTERING_WORLD")
        h.assertTrue(WowStub.combatLog.on, "entering a raid starts logging")
        h.assertTrue(CL.startedByUs, "started by us")

        WowStub.instance = { inInstance = false, instanceType = "none", instanceID = 0, difficultyID = 1 }
        WowStub.FireEvent("PLAYER_ENTERING_WORLD")
        h.assertEq(WowStub.combatLog.on, false, "leaving the raid stops the session we started")
    end)

    h.test("Check never stops logging the player (or another addon) started themselves", function()
        h.resetAddon()
        WowStub.combatLog.on = true -- already logging before we ever act
        WowStub.instance = { inInstance = true, instanceType = "raid", instanceID = 409, difficultyID = 3 }
        WowStub.FireEvent("PLAYER_ENTERING_WORLD")
        h.assertEq(CL.startedByUs, false, "claims nothing: it was already running")

        WowStub.instance = { inInstance = false, instanceType = "none", instanceID = 0, difficultyID = 1 }
        WowStub.FireEvent("PLAYER_ENTERING_WORLD")
        h.assertTrue(WowStub.combatLog.on, "left the raid, but the session wasn't ours to stop")
    end)

    h.test("settings.autoCombatLog off skips raids; dungeons need their own setting, default off", function()
        h.resetAddon()
        SideQuestDB.settings.autoCombatLog = false
        WowStub.instance = { inInstance = true, instanceType = "raid", instanceID = 409, difficultyID = 3 }
        WowStub.FireEvent("PLAYER_ENTERING_WORLD")
        h.assertEq(WowStub.combatLog.on, false, "raid logging off: nothing started")

        h.resetAddon()
        h.assertEq(SideQuestDB.settings.autoCombatLogDungeons, false, "dungeons default off")
        WowStub.instance = { inInstance = true, instanceType = "party", instanceID = 5, difficultyID = 1 }
        WowStub.FireEvent("PLAYER_ENTERING_WORLD")
        h.assertEq(WowStub.combatLog.on, false, "dungeon logging off by default: nothing started")

        SideQuestDB.settings.autoCombatLogDungeons = true
        CL.lastKind = nil -- force a re-check: InstanceKind hasn't changed since the no-op above
        WowStub.FireEvent("PLAYER_ENTERING_WORLD")
        h.assertTrue(WowStub.combatLog.on, "dungeon logging on once enabled")
    end)

    h.test("/sq log reports status", function()
        h.resetAddon()
        WowStub.chatLog = {}
        SideQuest.DispatchSlash("log")
        h.assertEq(lastChatLine(), "|cff33ccffSideQuest|r: Combat logging: off. Advanced Combat Logging: off. "
            .. "Started by: nobody.", "off status")

        CL.Start()
        WowStub.chatLog = {}
        SideQuest.DispatchSlash("log")
        h.assertEq(lastChatLine(), "|cff33ccffSideQuest|r: Combat logging: on. Advanced Combat Logging: on. "
            .. "Started by: SideQuest.", "on status, started by us")

        CL.startedByUs = false -- simulate a session that was already running when we found it
        WowStub.chatLog = {}
        SideQuest.DispatchSlash("log")
        h.assertEq(lastChatLine(), "|cff33ccffSideQuest|r: Combat logging: on. Advanced Combat Logging: on. "
            .. "Started by: something else (you, or another addon).", "on status, not started by us")
    end)
end
