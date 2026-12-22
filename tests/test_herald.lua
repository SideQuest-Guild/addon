-- tests/test_herald.lua
-- The SideQuest Herald: rides the existing SQI1 v2 import's optional "herald" field (an officer's
-- import and the guild's own ROSTERPUB broadcast both feed it through Herald.AcceptIssue, which
-- never rolls back to an absent or older week), tracks the last issue read, filters macros
-- to the player's own class, and the envelope badge/summary window built on top of it.

return function(h)
    local function sampleIssue(week, overrides)
        local issue = {
            week = week or "2026-01-05",
            number = 3,
            headline = "Raids clear the new wing",
            intro = "A quiet week with one big first kill.",
            sections = {
                { title = "Raids", lines = { { text = "First kill on the new boss", url = "" } } },
                { title = "Market", lines = { { text = "Flasks are cheap this week", url = "" } } },
            },
            lesson = { title = "Positioning", body = { "Stack on the tank." }, tip = "Watch your feet." },
            macros = {
                { wow_class = "General", title = "Ready check", code = "/rc", detail = "Starts a ready check." },
                { wow_class = "Paladin", title = "Hand of Protection", code = "/cast Hand of Protection",
                    detail = "Save a friend from physical damage." },
                { wow_class = "Mage", title = "Frost Nova combo", code = "/cast Frost Nova", detail = "Peel." },
            },
            quiz = { question = "Who tanked first?", choices = { "A", "B" } },
            hunt = nil,
            prize = "",
            cover = "",
            caption = "",
        }
        for k, v in pairs(overrides or {}) do
            issue[k] = v
        end
        return issue
    end

    -- Base v2 import fields every ApplyImport call needs, same minimal shape test_auctions.lua uses.
    local function v2Payload(herald)
        return {
            v = 2, generated_at = WowStub.time, rules = nil, standings = {}, killed_encounters = {}, events = {},
            members = {}, news = {}, herald = herald,
        }
    end

    h.test("herald: Latest is nil until an import carries one", function()
        h.resetAddon()
        h.assertEq(SideQuest.Herald.Latest(), nil, "nothing imported yet")
    end)

    h.test("herald: AcceptIssue ignores a non-table or week-less issue", function()
        h.resetAddon()
        SideQuest.Herald.AcceptIssue(nil)
        SideQuest.Herald.AcceptIssue("not a table")
        SideQuest.Herald.AcceptIssue({ headline = "no week field" })
        h.assertEq(SideQuest.Herald.Latest(), nil, "malformed issue never crashes or sticks")
    end)

    h.test("herald: an officer's v2 import stores the issue, but never rolls it back", function()
        h.resetAddon()
        local issueA = sampleIssue("2026-01-05")
        SideQuest.Sync.ApplyImport(v2Payload(issueA))
        h.assertEq(SideQuest.Herald.Latest().headline, issueA.headline, "import stores the issue")

        local older = sampleIssue("2025-12-29", { headline = "Stale cached issue" })
        SideQuest.Sync.ApplyImport(v2Payload(older))
        h.assertEq(SideQuest.Herald.Latest().headline, issueA.headline, "an older week never replaces a newer one")

        SideQuest.Sync.ApplyImport(v2Payload(nil))
        h.assertEq(SideQuest.Herald.Latest().headline, issueA.headline, "a payload from before this field existed keeps what's stored")

        local issueB = sampleIssue("2026-01-12", { headline = "Next week's issue" })
        SideQuest.Sync.ApplyImport(v2Payload(issueB))
        h.assertEq(SideQuest.Herald.Latest().headline, issueB.headline, "a genuinely newer week replaces it")
    end)

    h.test("herald: a correction updates a read issue and survives a stale broadcast", function()
        h.resetAddon()
        local original = sampleIssue()
        SideQuest.Herald.AcceptIssue(original)
        SideQuest.Herald.MarkSeen(original)
        SideQuest.Herald.AcceptIssue(sampleIssue(original.week, { revision = 2, headline = "Correction" }))
        SideQuest.Herald.AcceptIssue(original)
        h.assertEq(SideQuest.Herald.Latest().headline, "Correction")
        h.assertEq(SideQuest.Herald.IsUnread(SideQuest.Herald.Latest()), false)
    end)

    h.test("herald: ROSTERPUB carries the issue to every member without pasting anything", function()
        h.resetAddon()
        local issue = sampleIssue("2026-01-05")
        local pub = { members = {}, news = {}, herald = issue }
        SideQuest.Fire("SQ_COMM_MESSAGE", "ROSTERPUB", SideQuestJSON.encode(pub), "Stranger-Whitemane", "WHISPER")
        h.assertEq(SideQuest.Herald.Latest(), nil, "a whisper cannot supply an issue")
        SideQuest.Fire("SQ_COMM_MESSAGE", "ROSTERPUB", SideQuestJSON.encode(pub), "Officer-Whitemane", "GUILD")
        h.assertEq(SideQuest.Herald.Latest().headline, issue.headline, "ROSTERPUB stages it with no import pasted")

        local older = { members = {}, news = {}, herald = sampleIssue("2025-12-29", { headline = "Old" }) }
        SideQuest.Fire("SQ_COMM_MESSAGE", "ROSTERPUB", SideQuestJSON.encode(older), "Officer-Whitemane", "GUILD")
        h.assertEq(SideQuest.Herald.Latest().headline, issue.headline, "ROSTERPUB never rolls back to an older week either")
    end)

    h.test("herald: large roster broadcasts fit the addon channel and preserve text", function()
        local pub = SideQuestJSON.encode({ members = { string.rep("SideQuest", 4600) }, herald = sampleIssue() })
        local decoded
        for _, piece in ipairs(SideQuest.Comm.ChunkMessage("ROSTERPUB", pub)) do
            h.assertTrue(#piece + #SideQuest.Comm.PREFIX + 1 <= 255, "oversized addon message")
            local _, full = SideQuest.Comm.ReceiveChunk("Press-Whitemane", piece)
            if full then decoded = full end
        end
        h.assertEq(decoded, pub, "the client receives the complete issue")
    end)

    h.test("herald: never offer scripts pasted into a broadcast macro", function()
        local issue = sampleIssue(nil, { macros = {
            { wow_class = "General", code = "/focus\n/run print('unexpected')" },
            { wow_class = "General", code = "/stopcasting\n/cast Flash of Light" },
        } })
        local macros = SideQuest.Herald.MacrosForPlayer(issue)
        h.assertEq(#macros, 1)
        h.assertEq(macros[1].code, "/stopcasting\n/cast Flash of Light")
    end)

    h.test("herald: PermaLink points at the site's weekly page for that week", function()
        h.assertEq(SideQuest.Herald.PermaLink("2026-01-05"), "https://sidequest-guild.com/weekly/?week=2026-01-05")
    end)

    h.test("herald: unread until marked seen; a later week is unread again", function()
        h.resetAddon()
        local issue = sampleIssue("2026-01-05")
        h.assertTrue(SideQuest.Herald.IsUnread(issue), "a fresh issue starts unread")
        SideQuest.Herald.MarkSeen(issue)
        h.assertTrue(not SideQuest.Herald.IsUnread(issue), "marked seen, no longer unread")
        h.assertTrue(not SideQuest.Herald.IsUnread(issue), "re-checking doesn't flip it back")
        local nextIssue = sampleIssue("2026-01-12")
        h.assertTrue(SideQuest.Herald.IsUnread(nextIssue), "a later week is unread even after the last was seen")
        h.assertTrue(not SideQuest.Herald.IsUnread(nil), "no issue is never unread")
    end)

    h.test("herald: MacrosForPlayer keeps General plus the player's own class, in issue order", function()
        h.resetAddon()
        WowStub.SetUnit("player", { name = "Legs", realm = "Behindhead", class = "Paladin", guid = "Player-1-HRLD001" })
        local issue = sampleIssue()
        local macros = SideQuest.Herald.MacrosForPlayer(issue)
        h.assertEq(#macros, 2, "General + Paladin only, not Mage")
        h.assertEq(macros[1].title, "Ready check", "General macro first, as the issue lists it")
        h.assertEq(macros[2].title, "Hand of Protection", "then the player's own class macro")
    end)

    h.test("herald: MacrosForPlayer is empty for an issue with no macros field", function()
        h.resetAddon()
        WowStub.SetUnit("player", { name = "Legs", realm = "Behindhead", class = "Paladin", guid = "Player-1-HRLD002" })
        local issue = sampleIssue()
        issue.macros = nil -- a table field literally set to nil in the override table above is dropped by Lua,
        -- not stored, so this has to clear it after construction instead
        h.assertEq(#SideQuest.Herald.MacrosForPlayer(issue), 0, "missing macros field never errors")
    end)

    -----------------------------------------------------------------------
    -- Envelope badge (minimap button) + summary window
    -----------------------------------------------------------------------

    local function fireReady()
        SideQuest.Fire("SQ_READY")
    end

    h.test("herald: the envelope badge is hidden with no issue, shown once an unread one arrives", function()
        h.resetAddon()
        fireReady()
        local badge = SideQuest.UI.MinimapButton.badge
        h.assertTrue(badge ~= nil and not badge:IsShown(), "no issue yet: badge hidden")

        SideQuest.Herald.AcceptIssue(sampleIssue("2026-01-05"))
        h.assertTrue(SideQuest.UI.MinimapButton.badge:IsShown(), "unread issue: badge shown")
    end)

    h.test("herald: the badge delivers a sealed scroll; only revealing the issue clears the badge", function()
        h.resetAddon()
        WowStub.SetUnit("player", { name = "Legs", realm = "Behindhead", class = "Paladin", guid = "Player-1-HRLD003" })
        fireReady()
        SideQuest.Herald.AcceptIssue(sampleIssue("2026-01-05"))

        local badge = SideQuest.UI.MinimapButton.badge
        badge:GetScript("OnClick")(badge)

        local p = SideQuest.UI.heraldPopup
        h.assertTrue(p:IsShown() and p.wrapper:IsShown() and not p.clip:IsShown())
        h.assertTrue(badge:IsShown(), "a sealed issue is still unread")
        p.wrapper:GetScript("OnClick")(p.wrapper)
        p:GetScript("OnUpdate")(p, .24)
        h.assertTrue(p.clip:IsShown() and p.fraction > 0 and p.fraction < 1, "only part of the page revealed")
        h.assertTrue(badge:IsShown(), "the opening can still be interrupted")
        p:GetScript("OnUpdate")(p, .42)
        h.assertTrue(not p.wrapper:IsShown() and p.fraction == 1)
        h.assertTrue(not badge:IsShown(), "badge clears once seen")
        h.assertTrue(not p:GetScript("OnUpdate"), "no idle animation")
        p.close:GetScript("OnClick")(p.close)
        p:GetScript("OnUpdate")(p, .25)
        h.assertTrue(not p:IsShown())
    end)

    h.test("herald: dismissing mid-unroll preserves the badge; reduced motion opens the latest revision instantly", function()
        h.resetAddon()
        fireReady()
        SideQuest.Herald.AcceptIssue(sampleIssue())
        SideQuest.UI.ShowHerald()
        local p = SideQuest.UI.heraldPopup
        p.wrapper:GetScript("OnClick")(p.wrapper)
        p:GetScript("OnUpdate")(p, .2)
        p:Hide()
        h.assertTrue(not p:GetScript("OnUpdate") and SideQuest.UI.MinimapButton.badge:IsShown())
        SideQuest.UI.ShowHerald()
        h.assertTrue(p.wrapper:IsShown() and not p.clip:IsShown())
        SideQuest.Herald.AcceptIssue(sampleIssue(nil, { revision = 2, headline = "Corrected edition" }))
        SideQuestDB.settings.reduceMotion = true
        p.wrapper:GetScript("OnClick")(p.wrapper)
        h.assertEq(p.headline:GetText(), "Corrected edition")
        h.assertTrue(p.clip:IsShown() and not p:GetScript("OnUpdate") and not p.wrapper:IsShown())
        p.close:GetScript("OnClick")(p.close)
        h.assertTrue(not p:IsShown())
        SideQuestDB.settings.reduceMotion = false
    end)

    h.test("herald: a request in combat delivers a sealed issue only after combat ends", function()
        h.resetAddon()
        SideQuest.Herald.AcceptIssue(sampleIssue())
        local popup = SideQuest.UI.BuildHeraldPopup()
        popup:Hide()
        WowStub.inCombat = true
        SideQuest.DispatchSlash("herald")
        WowStub.inCombat = false
        h.assertTrue(not popup:IsShown())
        WowStub.FireEvent("PLAYER_REGEN_ENABLED")
        h.assertTrue(popup:IsShown() and popup.wrapper:IsShown() and not popup.clip:IsShown())
        popup:Hide()
    end)

    h.test("herald: /sq herald opens the window even with nothing unread", function()
        h.resetAddon()
        fireReady()
        SideQuest.Herald.AcceptIssue(sampleIssue("2026-01-05"))
        SideQuest.Herald.MarkSeen(SideQuest.Herald.Latest())
        SideQuest.DispatchSlash("herald")
        h.assertTrue(SideQuest.UI.heraldPopup:IsShown(), "/sq herald always opens it")
    end)

    h.test("herald window: no issue yet says so, and clears any previously shown content", function()
        h.resetAddon()
        SideQuest.Herald.AcceptIssue(sampleIssue("2026-01-05"))
        SideQuest.UI.ShowHerald()
        local popup = SideQuest.UI.heraldPopup
        h.assertEq(popup.headline:GetText(), "Raids clear the new wing", "shows the issue first")

        SideQuestDB.guild.herald = nil
        SideQuest.UI.RefreshHerald()
        h.assertTrue(popup.emptyText:IsShown(), "empty state shown")
        h.assertTrue(popup.emptyText:GetText():find("No Herald issue yet", 1, true) ~= nil, "says there's no issue yet")
        h.assertEq(popup.headline:GetText(), "", "stale headline cleared")
        h.assertEq(popup.linkBox:GetText(), "", "stale link cleared")
    end)

    h.test("herald window: shows the permalink, section text and the player's own macros", function()
        h.resetAddon()
        WowStub.SetUnit("player", { name = "Legs", realm = "Behindhead", class = "Paladin", guid = "Player-1-HRLD004" })
        SideQuest.Herald.AcceptIssue(sampleIssue("2026-01-05"))
        SideQuest.UI.ShowHerald()
        local popup = SideQuest.UI.heraldPopup

        h.assertEq(popup.linkBox:GetText(), "https://sidequest-guild.com/weekly/?week=2026-01-05", "permalink box")
        h.assertTrue(popup.weekText:GetText():find("January 5, 2026", 1, true) ~= nil, "week shown")
        h.assertTrue(popup.sectionRows[1]:IsShown(), "first section row shown")
        h.assertEq(popup.sectionRows[1].heading:GetText(), "Raids", "section heading")
        h.assertTrue(popup.sectionRows[1].body:GetText():find("First kill", 1, true) ~= nil, "section body text")
        h.assertTrue(popup.sectionRows[2]:IsShown(), "second section row shown")
        h.assertEq(popup.sectionRows[3].heading:GetText(), "Positioning")
        h.assertTrue(popup.sectionRows[3].body:GetText():find("Watch your feet.", 1, true) ~= nil)
        h.assertTrue(popup.sectionRows[4].body:GetText():find("Who tanked first?", 1, true) ~= nil)

        h.assertTrue(not popup.noMacrosText:IsShown(), "has macros for a Paladin")
        h.assertEq(popup.macroRows[1].title:GetText(), "Ready check", "General macro row")
        h.assertEq(popup.macroRows[1].code:GetText(), "/rc", "General macro code copyable")
        h.assertEq(popup.macroRows[2].title:GetText(), "Hand of Protection", "class macro row")
        h.assertTrue(not popup.macroRows[3] or not popup.macroRows[3]:IsShown(), "no third row shown (Mage macro excluded)")
    end)

    h.test("herald window: a class with no class macro this week still shows General", function()
        h.resetAddon()
        WowStub.SetUnit("player", { name = "Legs", realm = "Behindhead", class = "Rogue", guid = "Player-1-HRLD005" })
        SideQuest.Herald.AcceptIssue(sampleIssue())
        SideQuest.UI.ShowHerald()
        local popup = SideQuest.UI.heraldPopup
        h.assertTrue(not popup.noMacrosText:IsShown(), "General still applies to a Rogue")
        h.assertEq(popup.macroRows[1].title:GetText(), "Ready check", "only the General macro shown")
        h.assertTrue(not popup.macroRows[2] or not popup.macroRows[2]:IsShown(), "no Paladin/Mage rows for a Rogue")
    end)

    h.test("herald window: long class notes split into bullets, but a Tavern story keeps its byline", function()
        h.resetAddon()
        SideQuest.Herald.AcceptIssue(sampleIssue(nil, { sections = {
            { title = "Classes", lines = { { text = "Mage: Fireball up 12.5%. Scorch up 12% Arcane Blast up 14%." } } },
            { title = "Overheard at the Tavern", lines = { { text = "A tree fell. Shoes is fine. — Coffee" } } },
        } }))
        SideQuest.UI.ShowHerald()
        local rows = SideQuest.UI.heraldPopup.sectionRows
        h.assertEq(rows[1].body:GetText(), "Mage: Fireball up 12.5%.")
        h.assertEq(rows[1].entries[2]:GetText(), "Scorch up 12%")
        h.assertEq(rows[1].entries[3]:GetText(), "Arcane Blast up 14%.")
        h.assertEq(rows[2].body:GetText(), "A tree fell. Shoes is fine. — Coffee")
        SideQuest.Herald.AcceptIssue(sampleIssue("2026-01-12"))
        SideQuest.UI.RefreshHerald()
        h.assertTrue(not rows[1].entries[2]:IsShown() and not rows[1].entries[2].bullet:IsShown())
    end)

    h.test("herald window: an older cached issue missing newer fields never errors", function()
        h.resetAddon()
        local minimal = { week = "2025-12-01", number = 1, headline = "Old issue" }
        SideQuest.Herald.AcceptIssue(minimal)
        SideQuest.UI.ShowHerald()
        local popup = SideQuest.UI.heraldPopup
        h.assertEq(popup.headline:GetText(), "Old issue", "still shows what it has")
        h.assertTrue(not popup.sectionRows[1] or not popup.sectionRows[1]:IsShown(), "no sections: nothing shown")
        h.assertTrue(popup.noMacrosText:IsShown(), "no macros field: says so instead of erroring")
    end)

    h.test("herald: login offers a sealed copy once, including late delivery, but skips read editions", function()
        h.resetAddon()
        local p = SideQuest.UI.BuildHeraldPopup()
        p:Hide()
        local first = sampleIssue()
        SideQuestDB.guild.herald = first
        SideQuest.Fire("PLAYER_ENTERING_WORLD", false, true)
        h.assertTrue(not p:IsShown())
        SideQuest.Fire("PLAYER_ENTERING_WORLD", true, false)
        h.assertTrue(p:IsShown() and p.wrapper:IsShown() and not p.clip:IsShown())
        p.close:GetScript("OnClick")(p.close)
        SideQuest.Fire("PLAYER_ENTERING_WORLD", false, false)
        SideQuest.Herald.AcceptIssue(sampleIssue(nil, { revision = 2 }))
        h.assertTrue(not p:IsShown() and SideQuest.Herald.IsUnread(first))
        SideQuest.Herald.MarkSeen(first)
        SideQuest.Fire("PLAYER_ENTERING_WORLD", true, false)
        h.assertTrue(not p:IsShown())
        WowStub.inCombat = true
        SideQuest.Herald.AcceptIssue(sampleIssue("2026-01-12"))
        h.assertTrue(not p:IsShown())
        WowStub.inCombat = false
        WowStub.FireEvent("PLAYER_REGEN_ENABLED")
        h.assertTrue(p:IsShown() and p.wrapper:IsShown() and p.issue.week == "2026-01-12")
        p:Hide()
    end)
end
