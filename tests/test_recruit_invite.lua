-- tests/test_recruit_invite.lua
-- Recruiting must not touch Blizzard's chat input, even to prefill a command the player would send later.

return function(h)
    local MY_GUID = "Player-1-RINV0001"

    local function setup()
        h.resetAddon()
        WowStub.inCombat = false
        WowStub.SetForever(true)
        WowStub.SetUnit("player", { name = "Legs", realm = "Behindhead", class = "PALADIN", guid = MY_GUID })
        WowStub.guildRoster = {
            { name = "Legs Behindhead", rank = "Member", rankIndex = 3, level = 60, class = "PALADIN",
                classFile = "PALADIN", zone = "", online = true },
            { name = "Guildie Mcguild", rank = "Member", rankIndex = 3, level = 60, class = "MAGE",
                classFile = "MAGE", zone = "", online = true },
        }
        if SideQuest.UI.recruitPopup then
            SideQuest.UI.recruitPopup:Hide()
        end
    end

    local function post(text, sender, guid)
        WowStub.FireEvent("CHAT_MSG_CHANNEL", text, sender or "Legs-Behindhead", "", "2. Trade - City", "", "", 2, 2,
            "Trade - City", 0, 1, guid or MY_GUID)
    end

    local function whisper(text, sender, flags)
        WowStub.FireEvent("CHAT_MSG_WHISPER", text, sender, "", "", "", flags or "", 0, 0, "", 0, 2, "Player-1-OTHER")
    end

    local function popupShown()
        return SideQuest.UI.recruitPopup ~= nil and SideQuest.UI.recruitPopup:IsShown()
    end

    h.test("recruit invite: selecting a command leaves chat and the queue untouched until Done", function()
        setup()
        WowStub.chatBox = "unfinished draft"
        post("<SideQuest> is recruiting all levels, /w me for an invite!")
        whisper("inv pls", "Poobuus-Poobuus")
        h.assertTrue(popupShown(), "popup shown for the whisper")
        local row = SideQuest.UI.recruitPopup.rows[1]
        local box = row.command
        h.assertEq(box:GetText(), "/ginvite Poobuus-Poobuus", "keep both parts of a Forever name")
        h.assertEq(row.msgText:GetText(), "inv pls")
        local selected
        box.HighlightText = function(self) selected = self:GetText() end
        box:GetScript("OnMouseDown")(box)
        box:GetScript("OnMouseUp")(box)
        box.HighlightText = nil
        h.assertEq(selected, "/ginvite Poobuus-Poobuus")
        box:GetScript("OnEnterPressed")(box)
        box:GetScript("OnEscapePressed")(box)
        h.assertEq(WowStub.chatBox, "unfinished draft", "never prefill Blizzard chat")
        h.assertEq(#WowStub.guildInvites, 0, "no protected call")
        h.assertTrue(popupShown(), "can retry a cancelled invite")
        whisper("still here", "Poobuus-Poobuus")
        h.assertEq(row.msgText:GetText(), "still here")
        row.doneBtn:GetScript("OnClick")(row.doneBtn)
        h.assertTrue(not popupShown(), "explicit Done closes the last row")
        whisper("thanks!", "Poobuus-Poobuus")
        h.assertTrue(not popupShown(), "Done lasts for the session")
        SideQuest.RecruitInvite.ResetState()
        post("SideQuest recruiting")
        whisper("hey", "Poobuus-Poobuus")
        h.assertTrue(popupShown(), "Done isn't permanent")
    end)

    h.test("recruit invite: overflow reuses rows without carrying the wrong command or focus", function()
        setup()
        post("SideQuest recruiting")
        for i = 1, 6 do
            whisper("hello\n|Ticon:999|t", "Newbie-" .. i)
        end
        local popup = SideQuest.UI.recruitPopup
        h.assertTrue(popup.moreText:GetText():find("+1 waiting", 1, true) ~= nil)
        local first = popup.rows[1]
        h.assertEq(first.msgText:GetText(), "hello ||Ticon:999||t")
        local cleared = false
        first.command.ClearFocus = function() cleared = true end
        first.doneBtn:GetScript("OnClick")(first.doneBtn)
        first.command.ClearFocus = nil
        h.assertTrue(cleared, "do not keep a selection on a different player")
        h.assertEq(first.command:GetText(), "/ginvite Newbie-2")
        h.assertEq(popup.rows[5].command:GetText(), "/ginvite Newbie-6")
        h.assertEq(WowStub.chatBox, nil)
    end)

    h.test("recruit invite: whispers without your recruiting post, or after the window, are ignored", function()
        setup()
        whisper("hi", "Stranger-One")
        h.assertTrue(not popupShown(), "no post yet: no popup")

        post("<SideQuest> recruiting", "Someone-Else", "Player-1-SOMEONE")
        whisper("hi", "Stranger-One")
        h.assertTrue(not popupShown(), "someone else's post doesn't open the window")

        post("anyone selling copper ore?")
        whisper("hi", "Stranger-One")
        h.assertTrue(not popupShown(), "a post that isn't recruiting doesn't open the window")

        post("Recruiting for <SideQuest>!")
        WowStub.Advance(SideQuest.RecruitInvite.WINDOW + 1)
        whisper("hi", "Stranger-One")
        h.assertTrue(not popupShown(), "window closed after its time")

        post("Recruiting for <SideQuest>!")
        whisper("hi", "Stranger-One")
        h.assertTrue(popupShown(), "posting again reopens it")
    end)

    h.test("recruit invite: guildmates, Blizzard staff and characters who can't invite get no popup", function()
        setup()
        post("SideQuest recruiting")
        whisper("hey legs", "Guildie-Mcguild")
        h.assertTrue(not popupShown(), "a guildmate's whisper is skipped")
        whisper("hello", "Blizz-Staff", "GM")
        h.assertTrue(not popupShown(), "a GM whisper is skipped")

        setup()
        WowStub.canGuildInvite = false
        post("SideQuest recruiting")
        whisper("inv", "Newbie-Fresh")
        h.assertTrue(not popupShown(), "no invite rights: no popup")
    end)

    h.test("recruit invite: Skip and Close drop rows without inviting; one row per whisperer", function()
        setup()
        post("SideQuest recruiting")
        whisper("inv", "Newbie-One")
        whisper("inv me too", "Newbie-Two")
        whisper("hello?", "Newbie-One")
        h.assertEq(#SideQuest.RecruitInvite.Queue(), 2, "a second whisper updates the row, not a new one")
        h.assertEq(SideQuest.RecruitInvite.Queue()[1].text, "hello?", "row shows their latest whisper")

        local first = SideQuest.UI.recruitPopup.rows[1]
        first.skipBtn:GetScript("OnClick")(first.skipBtn)
        h.assertEq(#SideQuest.RecruitInvite.Queue(), 1, "skip drops the row")
        h.assertTrue(popupShown(), "popup stays while someone is left")

        SideQuest.UI.recruitPopup.closeBtn:GetScript("OnClick")(SideQuest.UI.recruitPopup.closeBtn)
        h.assertEq(#SideQuest.RecruitInvite.Queue(), 0, "close drops everyone left")
        h.assertEq(#WowStub.guildInvites, 0, "nobody invited")

        -- A relog and a new recruiting post later: the skipped whisperer stays gone, the closed one comes back.
        SideQuest.RecruitInvite.ResetState()
        post("SideQuest recruiting again")
        whisper("inv??", "Newbie-One")
        h.assertTrue(not popupShown(), "someone you skipped never pops up again")
        h.assertEq(#SideQuest.RecruitInvite.Queue(), 0)
        whisper("still want in", "Newbie-Two")
        h.assertEq(#SideQuest.RecruitInvite.Queue(), 1, "closing the popup isn't a skip: they can whisper again")
        h.assertEq(SideQuest.RecruitInvite.Queue()[1].name, "Newbie-Two")
    end)

    h.test("recruit invite: a whisper in combat waits for combat to end", function()
        setup()
        post("SideQuest recruiting")
        WowStub.inCombat = true
        whisper("inv", "Newbie-Fresh")
        h.assertTrue(not popupShown(), "no popup mid-fight")
        WowStub.inCombat = false
        WowStub.FireEvent("PLAYER_REGEN_ENABLED")
        h.assertTrue(popupShown(), "popup once combat ends")
    end)
end
