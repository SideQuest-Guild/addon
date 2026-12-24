-- tests/test_ui_events.lua
-- The Events tab for imported events: role counts only for raid/dungeon/world_boss, a going/maybe/can't
-- summary and no officer invite/place-groups buttons for the other five kinds.

return function(h)
    local function open()
        h.resetAddon()
        SideQuest.UI.main = nil
        WowStub.inCombat = false
        WowStub.SetUnit("player", { name = "Demo1", realm = "Whitemane", class = "PRIEST", guid = "Player-1-EVT0001" })
        SideQuest.UI.Show()
        SideQuest.UI.ShowTab("Events")
        return SideQuest.UI.panels.Events.chamber
    end

    h.test("events tab: a role-kind event shows Signed: Tank/Healer/DPS counts", function()
        local chamber = open()
        SideQuestDB.standings.generated_at = 1793500000
        SideQuestDB.events = {
            { id = "evt-raid", title = "Molten Core", kind = "raid", starts_at = WowStub.time + 3600, signups = {
                { character = "Demo2", class = "WARRIOR", role = "tank", status = "signed" },
                { character = "Demo3", class = "PRIEST", role = "healer", status = "signed" },
            } },
        }
        SideQuest.UI.RefreshEvents()
        local row = chamber.rows[1]
        h.assertTrue(row.roleCounts:GetText():find("Signed: Tank 1", 1, true) ~= nil, "role counts shown")
    end)

    h.test("events tab: a non-role event shows Going/Maybe/Can't counts, not role counts", function()
        local chamber = open()
        SideQuestDB.standings.generated_at = 1793500000
        SideQuestDB.events = {
            { id = "evt-other", title = "The Adventure Begins - Discord hang out", kind = "other",
                starts_at = WowStub.time + 3600, signups = {
                    { character = "Demo2", status = "signed" },
                    { character = "Demo3", status = "tentative" },
                    { character = "Demo4", status = "absent" },
                } },
        }
        SideQuest.UI.RefreshEvents()
        local row = chamber.rows[1]
        h.assertEq(row.roleCounts:GetText(), "Going 1  --  Maybe 1  --  Can't 1", "going/maybe/can't counts shown")
        h.assertTrue(row.roleCounts:GetText():find("Signed:", 1, true) == nil, "no role-count line")
    end)

    h.test("events tab: Going/Maybe/Can't answers work without a role, and officer actions stay raid-only", function()
        local chamber = open()
        WowStub.isOfficer = true
        SideQuestDB.standings.generated_at = 1793500000
        SideQuestDB.events = {
            { id = "evt-other", title = "Game Night", kind = "social", starts_at = WowStub.time + 3600, signups = {} },
        }
        SideQuest.UI.RefreshEvents()
        local row = chamber.rows[1]
        h.assertTrue(not row.inviteBtn:IsShown(), "invite button hidden for a non-role event")
        h.assertTrue(not row.placeBtn:IsShown(), "place-groups button hidden for a non-role event")

        row.answers.going:GetScript("OnClick")()
        local _, status = SideQuest.Signups.MyState("evt-other")
        h.assertEq(status, "signed", "Going answer sent without a role")
    end)

    h.test("events tab: a raid event still shows invite/place-groups buttons for officers", function()
        local chamber = open()
        WowStub.isOfficer = true
        SideQuestDB.standings.generated_at = 1793500000
        SideQuestDB.events = {
            { id = "evt-raid", title = "Molten Core", kind = "raid", starts_at = WowStub.time + 3600, signups = {} },
        }
        SideQuest.UI.RefreshEvents()
        local row = chamber.rows[1]
        h.assertTrue(row.inviteBtn:IsShown(), "invite button shown for a raid event")
        h.assertTrue(row.placeBtn:IsShown(), "place-groups button shown for a raid event")
    end)

    h.test("events tab: a recruitment drive shows its dates and the rules line, no sign-up controls", function()
        local chamber = open()
        SideQuestDB.standings.generated_at = 1793500000
        SideQuestDB.events = {
            { id = "drive-1", title = "Spring Recruitment", kind = "recruitment",
                starts_at = WowStub.time + 3600, ends_at = WowStub.time + 15 * 86400, signups = {} },
        }
        SideQuest.UI.RefreshEvents()
        local row = chamber.rows[1]
        h.assertTrue(row.meta:GetText():find("Recruitment Drive", 1, true) ~= nil, "shows the drive label")
        local rules = row.roleCounts:GetText() or ""
        h.assertTrue(rules ~= "" and rules:lower():find("going", 1, true) == nil,
            "shows the drive's rules, not sign-up counts: " .. rules)
        for _, btn in pairs(row.answers) do
            h.assertTrue(not btn:IsShown(), "no going/maybe/can't button for a drive")
        end
        h.assertTrue(not row.inviteBtn:IsShown(), "no invite button for a drive")
        h.assertTrue(not row.placeBtn:IsShown(), "no place-groups button for a drive")
    end)

    h.test("events tab: a running drive stays listed until it ends, with its leaderboard and potential recruits", function()
        local chamber = open()
        SideQuestDB.standings.generated_at = 1793500000
        SideQuestDB.eventsAt = WowStub.time - 3600
        SideQuestDB.events = {
            { id = "drive-1", title = "Spring Recruitment", kind = "recruitment",
                starts_at = WowStub.time - 2 * 86400, ends_at = WowStub.time + 12 * 86400, signups = {},
                recruitment = {
                    leaders = {
                        { inviter = "Thrall-Doomhammer", invited = 3, counting = 1, qualified = 2 },
                        { inviter = "Jaina-Proudmoore", invited = 4, counting = 3, qualified = 0 },
                    },
                    recruits = {
                        { recruit = "Newbie-Fresh", inviter = "Jaina-Proudmoore", status = "counting",
                            qualifies_at = WowStub.time + 3 * 86400 - 60 },
                        { recruit = "Leaver-Gone", inviter = "Thrall-Doomhammer", status = "disqualified",
                            reason = "left" },
                    },
                } },
        }
        SideQuestDB.pastEvents = { { id = SideQuestDB.events[1].id, title = "Spring Recruitment" } }
        h.assertEq(#SideQuest.Events.Upcoming(), 1, "a drive past its 6h start grace is still upcoming")
        h.assertEq(#SideQuest.Events.Past(), 0, "the past feed cannot duplicate the running drive")
        SideQuest.UI.RefreshEvents()
        local text = chamber.rows[1].drive:GetText()
        h.assertTrue(chamber.rows[1].drive:IsShown(), "drive lines shown")
        h.assertTrue(text:find("1. Thrall-Doomhammer: 2 qualified, 1 potential, 3 invited  (leading)", 1, true) ~= nil,
            "leader with the most qualified is marked: " .. text)
        h.assertTrue(text:find("2. Jaina-Proudmoore: 0 qualified, 3 potential, 4 invited\n", 1, true) ~= nil,
            "others are not marked: " .. text)
        h.assertTrue(text:find("Newbie-Fresh (invited by Jaina-Proudmoore): potential, 3 days left", 1, true) ~= nil,
            "potential recruit with days left: " .. text)
        h.assertTrue(text:find("Leaver-Gone (invited by Thrall-Doomhammer): doesn't count: left during the week", 1,
            true) ~= nil, "disqualified recruit with reason: " .. text)
    end)

    h.test("events tab: an ended drive moves to past events without sign-up counts", function()
        local chamber = open()
        SideQuestDB.standings.generated_at = 1793500000
        SideQuestDB.events = {
            { id = "drive-1", title = "Spring Recruitment", kind = "recruitment",
                starts_at = WowStub.time - 15 * 86400, ends_at = WowStub.time - 86400, signups = {} },
        }
        h.assertEq(#SideQuest.Events.Upcoming(), 0, "an ended drive is not upcoming")
        SideQuest.UI.RefreshEvents()
        local meta = chamber.pastRows[1].meta:GetText()
        h.assertTrue(meta:find("Going", 1, true) == nil and meta:find("Recruitment Drive", 1, true) ~= nil,
            "past drive shows its dates only: " .. meta)
    end)
end
