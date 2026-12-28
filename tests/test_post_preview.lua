-- Hovering a button that posts shows exactly what the click then sends, and sends nothing itself.
return function(h)
    local SQ, P, S, UI = SideQuest, SideQuest.PugLoot, SideQuest.SoftRes, SideQuest.UI
    local legs = { name = "Legs", realm = "Behindhead", class = "PALADIN", guid = "Player-1-A", leader = true }
    local blue = { name = "Blue", realm = "Moon", class = "MAGE", guid = "Player-1-B" }
    local red = { name = "Red", realm = "Fox", class = "ROGUE", guid = "Player-1-C" }
    local tip, tooltip = {}, nil

    local function item(id, name)
        return { name = name, link = "|cffa335ee|Hitem:" .. id .. "|h[" .. name .. "]|h|r", quality = 4 }
    end
    local function setup(sheet)
        h.resetAddon()
        if UI.main then UI.main:Hide() end
        UI.main = nil
        WowStub.SetForever(true)
        WowStub.SetUnit("player", legs)
        WowStub.SetRaid({ legs, blue, red })
        WowStub.isGroupLeader = true
        WowStub.items = { [100] = item(100, "Token"), [101] = item(101, "Second") }
        if sheet then
            S.Import({ v = 1, code = "abcd1234", generated_at = "2026-12-24T00:00:00Z", title = "Raid", raid = "Hyjal Summit",
                reserves = 2, allow_double = true, downed_bosses = {}, hard_reserves = { 101 },
                entries = { { name = "Blue-Moon", items = { 100 } } }, url = "https://sidequest-guild.com/softres/sheet/?id=abcd1234" })
        end
        UI.Show()
    end
    local function sent()
        local out = {}
        for _, line in ipairs(WowStub.chatLog) do if line.channel then out[#out + 1] = line end end
        return out
    end
    -- Reads a button's hover text, with the game tooltip swapped for one that keeps what it's given.
    local function hover(btn)
        tip = { lines = {} }
        btn:GetScript("OnEnter")(btn)
        return tip
    end
    local HEADS = { RAID_WARNING = "Posts as a raid warning:", RAID = "Posts in raid chat:", PARTY = "Posts in party chat:",
        GUILD = "Posts in guild chat:" }
    -- Hovers, clicks, and checks chat got the previewed lines in order. `note` is the grey line under them.
    local function matches(btn, what, note)
        h.assertTrue(btn:IsShown(), what .. ": the button is up")
        WowStub.chatLog = {}
        local shown = hover(btn)
        h.assertEq(#sent(), 0, what .. ": hovering sends nothing")
        local lines = shown.lines
        if note then h.assertTrue((table.remove(lines) or ""):find(note, 1, true) ~= nil, what .. ": the note") end
        h.assertTrue(#lines > 0, what .. ": has a preview, got " .. tostring(shown.title))
        -- Later lines wait their turn. Picks closing or a roll ending is a different post.
        WowStub.pendingTimers = {}
        btn:GetScript("OnClick")(btn)
        local timers = WowStub.pendingTimers
        WowStub.pendingTimers = nil
        for _, timer in ipairs(timers) do if timer.delay < 10 then timer.callback() end end
        local out = sent()
        for i, line in ipairs(lines) do h.assertEq(out[i] and out[i].msg, line, what .. ": line " .. i) end
        h.assertEq(#out, #lines, what .. ": nothing else is sent")
        h.assertEq(shown.title, HEADS[out[1].channel] or shown.title, what .. ": the channel")
        return shown
    end
    local function test(name, run)
        h.test("Post preview: " .. name, function()
            local real = GameTooltip
            tooltip = setmetatable({
                SetText = function(_, text) tip.title = text end,
                AddLine = function(_, text) table.insert(tip.lines, text) end,
                SetOwner = function(self, owner) self.owner, tip.lines = owner, {} end,
                IsOwned = function(self, owner) return self.owner == owner end,
                Hide = function(self) self.owner = nil end,
            }, { __index = function() return function() end end })
            GameTooltip = tooltip
            local ok, err = pcall(run)
            GameTooltip = real
            if UI.main then UI.main:Hide() end
            if not ok then error(err, 0) end
        end)
    end
    local function board()
        UI.ShowTab("PUG Loot")
        UI.RefreshPugLoot()
        return UI.panels["PUG Loot"], UI.panels["PUG Loot"].board
    end
    local function roll(who, n, high)
        SQ.Fire("CHAT_MSG_SYSTEM", who .. " rolls " .. n .. " (1-" .. (high or 100) .. ")")
    end

    test("Post rules, for every way to share loot", function()
        for _, mode in ipairs(P.modes) do
            setup(mode[1] == "sr")
            if P.Start(mode[1]) then
                local panel = board()
                h.assertTrue(not S.Listening())
                matches(panel.post, mode[1], mode[1] == "sr" and "turns whispers on" or nil)
                h.assertEq(S.Listening(), mode[1] == "sr")
                if mode[1] == "sr" then matches(panel.post, "sr again") end
            end
        end
    end)

    test("a roll from start to award", function()
        setup()
        assert(P.Start("msos"))
        P.Run().quietCountdown = true
        local _, f = board()
        h.assertEq(hover(f.open).title, "Shift-click an item or enter its ID.")
        f.item:SetText("100")
        matches(f.open, "start")
        h.assertTrue(P.Run().round ~= nil)
        UI.RefreshPugLoot()
        matches(f.warn, "warn")
        roll("Blue Moon", 50)
        roll("Red Fox", 50)
        matches(f.close, "stop")
        UI.RefreshPugLoot()
        matches(f.runoff, "tie")
        roll("Red Fox", 55)
        roll("Blue Moon", 42)
        P.Close()
        UI.RefreshPugLoot()
        h.assertTrue(matches(f.record, "award").lines[1]:find("Red-Fox · 50 (runoff 55)", 1, true) ~= nil)
    end)

    test("the leader's own calls close the roll first", function()
        setup()
        assert(P.Start("msos"))
        P.Run().quietCountdown = true
        local _, f = board()
        assert(P.Open(100, nil, 2))
        f.pick = "Blue-Moon"
        f.pickRound = P.Run().round
        UI.RefreshPugLoot()
        h.assertEq(hover(f.cancel).title, nil, "Back posts nothing")
        h.assertEq(#matches(f.record, "choice").lines, 2)
        P.Cancel()
        assert(P.Open(100))
        UI.RefreshPugLoot()
        f.force:GetScript("OnClick")(f.force)
        matches(f.force, "disenchant")
        assert(P.Open(100))
        UI.RefreshPugLoot()
        matches(f.cancel, "cancel")
    end)

    test("the loot window: a roll, stopping it, marking for DE and calling a hard reserve", function()
        setup(true)
        S.ActiveSheet().entries = {}
        assert(P.Start("sr"))
        P.Run().quietCountdown = true
        WowStub.lootItems = { { link = WowStub.items[100].link }, { link = WowStub.items[101].link } }
        SQ.Fire("LOOT_OPENED")
        local f = UI.quickLoot
        h.assertEq(matches(f.post, "loot").lines[1], "Loot: " .. WowStub.items[100].link .. ", " .. WowStub.items[101].link)
        h.assertTrue(matches(f.rows[1].button, "roll").lines[1]:find("No SR: MS > OS", 1, true) ~= nil)
        h.assertEq(f.rows[1].action, "stop")
        h.assertEq(hover(f.rows[2].button).title, "Finish the current roll first.")
        matches(f.rows[1].button, "stop")
        h.assertEq(f.rows[1].action, "de")
        matches(f.rows[1].button, "mark DE")
        h.assertEq(f.rows[2].action, "hr")
        matches(f.rows[2].button, "hard reserve")
        h.assertEq(hover(f.cheap).lines[1], "Greens and blues go to [player].")
        SQ.Fire("LOOT_CLOSED")
        WowStub.lootItems = {}
    end)

    test("the disenchanter and greens and blues are set on the PUG Loot page, and the rules name them", function()
        setup()
        assert(P.Start("msos"))
        local panel, f = board()
        h.assertTrue(f.cheap:IsShown() and f.disenchanter:IsShown())
        local menu, real = nil, MenuUtil
        MenuUtil = { CreateContextMenu = function(owner, build)
            menu = {}
            build(owner, { CreateButton = function(_, text, click) menu[text] = click end })
        end }
        f.disenchanter:GetScript("OnClick")(f.disenchanter)
        menu[UI.DisplayName("Red-Fox")]()
        WowStub.chatLog = {}
        f.cheap:GetScript("OnClick")(f.cheap)
        menu[UI.DisplayName("Blue-Moon")]()
        h.assertEq(sent()[1].msg, "Greens and blues go to Blue-Moon.")
        h.assertTrue(f.disenchanter:GetText():find(UI.DisplayName("Red-Fox"), 1, true) ~= nil)
        h.assertEq(matches(panel.post, "rules").lines[2],
            "Greens and blues go to Blue-Moon. Drops nobody wants go to Red-Fox for disenchanting.")
        for _, choice in ipairs(P.MATS) do
            f.mats:GetScript("OnClick")(f.mats)
            menu[choice[2]]()
            h.assertTrue(f.mats:GetText():find("^DE mats: ") ~= nil)
            h.assertEq(matches(panel.post, choice[1]).lines[2], "Greens and blues go to Blue-Moon. "
                .. "Drops nobody wants go to Red-Fox for disenchanting. " .. choice[3])
        end
        f.mats:GetScript("OnClick")(f.mats)
        menu["Don't say"]()
        for _, b in ipairs({ f.cheap, f.disenchanter }) do
            b:GetScript("OnClick")(b)
            menu.Nobody()
        end
        MenuUtil = real
        h.assertEq(#hover(panel.post).lines, 1)
        assert(P.Open(100))
        UI.RefreshPugLoot()
        h.assertTrue(not f.cheap:IsShown() and not f.disenchanter:IsShown(), "out of the way during a roll")
        P.Cancel()
        P.SetMats("bank")
        assert(P.End())
        assert(P.Start("plus"))
        h.assertEq(hover(panel.post).lines[2], "DE mats go to the guild bank.", "kept for the next run, with or without a disenchanter")
        assert(P.End())
        assert(P.Start("open"))
        UI.RefreshPugLoot()
        h.assertTrue(f.cheap:IsShown() and not f.disenchanter:IsShown() and not f.mats:IsShown(), "an open roll always has a winner")
        h.assertEq(#hover(panel.post).lines, 1)
    end)

    test("one saved Discord invite posts from every way to share loot", function()
        local link = "https://discord.gg/ab-C1"
        for _, form in ipairs({ link, "discord.gg/ab-C1", " https://www.discord.gg/ab-C1/ ", "https://discord.com/invite/ab-C1",
            "HTTPS://discord.gg/ab-C1?event=12", "discordapp.com/invite/ab-C1" }) do
            setup()
            assert(S.SetDiscord(form))
            h.assertEq(S.Discord(), link, form)
        end
        for _, bad in ipairs({ "hello", "https://discord.gg/", "https://evil.com/discord.gg/abc", "discord.com/channels/1/2",
            "https://discord.gg/abc |cffff0000x" }) do
            h.assertTrue(not S.SetDiscord(bad), bad)
            h.assertEq(S.Discord(), link, "a bad paste keeps the old one")
        end
        for _, mode in ipairs(P.modes) do
            setup(mode[1] == "sr")
            if P.Start(mode[1]) then
                local panel = board()
                h.assertTrue(hover(panel.discord).title:find("Add a Discord invite", 1, true) ~= nil)
                panel.discord:GetScript("OnClick")(panel.discord)
                h.assertTrue(panel.rules:IsShown(), "with none saved it opens where to add one")
                panel.rules.discord:SetText("discord.gg/ab-C1")
                panel.rules.saveDiscord:GetScript("OnClick")()
                h.assertEq(matches(panel.discord, mode[1], "Change it under Rules").lines[1], "Discord: " .. link)
                local lines = matches(panel.post, mode[1] .. " rules", mode[1] == "sr" and "turns whispers on" or nil).lines
                h.assertEq(lines[#lines], "Discord: " .. link)
            end
        end
    end)

    test("a sheet's own Discord invite wins over the saved one, and the raid post carries it once", function()
        setup(true)
        local sheet = S.ActiveSheet()
        assert(S.SetDiscord("discord.gg/mine"))
        local function mentions(link)
            local n = 0
            for _, line in ipairs((S.LinkLines(sheet))) do if line:find(link, 1, true) then n = n + 1 end end
            return n
        end
        h.assertEq(mentions("discord.gg/mine"), 1)
        S.SetListening(true)
        h.assertEq(mentions("discord.gg/mine"), 1, "also when the first line has no room for it")
        sheet.discord = "https://discord.gg/raid"
        h.assertEq(mentions("discord.gg/raid"), 1)
        h.assertEq(mentions("discord.gg/mine"), 0)
        assert(P.Start("sr"))
        h.assertEq(P.Discord(P.Run()), "https://discord.gg/raid")
        assert(P.End())
        assert(P.Start("msos"))
        h.assertEq(P.Discord(P.Run()), "https://discord.gg/mine", "not this run's sheet")
        assert(S.SetDiscord(""))
        h.assertEq(P.Discord(P.Run()), nil)
    end)

    test("a list that fits has no scrollbar, whatever range the game reports", function()
        setup()
        assert(P.Start("msos"))
        local _, f = board()
        local bar = f.scroll.ScrollBar
        f.scroll:GetScript("OnScrollRangeChanged")(f.scroll, 0, 400)
        h.assertTrue(not bar:IsShown())
        UI.SetScrollContentHeight(f.scroll, 5000)
        h.assertTrue(bar:IsShown())
        UI.SetScrollContentHeight(f.scroll, 0)
        h.assertTrue(not bar:IsShown())
    end)

    test("a preview leaves the run alone, and a click brings it up to date", function()
        setup(true)
        assert(P.Start("sr"))
        local panel, f = board()
        f.item:SetText("100")
        h.assertTrue(hover(f.open).lines[1]:find("Reservers only: /roll once per reserve - Blue-Moon (30s)", 1, true) ~= nil)
        h.assertEq(P.Run().round, nil)
        h.assertEq(tip.title, "Posts as a raid warning:")
        P.Run().chatOnly = true
        h.assertEq(hover(f.open).title, "Posts in raid chat:")
        f.item:SetText("101")
        matches(f.open, "hard reserve")
        hover(panel.post)
        h.assertEq(#tip.lines, 3)
        S.SetListening(true)
        panel.post:GetScript("PostClick")(panel.post)
        h.assertEq(#tip.lines, 2, "whispers are on now, so the note is gone")
    end)

    test("Reserves: the next boss, its order, the link and the instructions", function()
        setup(true)
        local file = assert(io.open("tests/fixtures/softres_v1.txt", "r"))
        local text = file:read("*a"):gsub("%s+$", "")
        file:close()
        assert(S.ImportString(text))
        UI.ShowTab("Reserves")
        UI.RefreshReserves()
        local c = UI.panels.Reserves.chamber
        matches(c.postNext, "next boss")
        c.planBtn:GetScript("OnClick")(c.planBtn)
        matches(c.plan.post, "boss order")
        matches(c.postLinksBtn, "link")
    end)

    test("Reserves: opening and closing picks, whispers and the loot list", function()
        setup(true)
        local sheet = S.ActiveSheet()
        UI.ShowTab("Reserves")
        UI.RefreshReserves()
        local c = UI.panels.Reserves.chamber
        h.assertEq(hover(c.whisperAllBtn).title, "Whispers 2 players:")
        h.assertEq(tip.lines[1], S.WhisperText(sheet))
        h.assertEq(hover(c.noReserveRows[1].whisperBtn).lines[1], S.WhisperText(sheet))
        SQ.Fire("SQ_RESERVES_OPENED")
        local page = UI.panels.Reserves.picker
        page:Refresh()
        SideQuestDB.softres.hosting.timer = 300
        h.assertTrue(matches(page.open, "open picks").lines[1]:find("Closes in 5:00.", 1, true) ~= nil)
        matches(page.open, "close picks")
        matches(page.open, "open again")
        matches(page.open, "close again")
    end)

    test("Manage picks: the instructions, then approving and denying a whisper", function()
        setup(true)
        UI.ShowTab("Reserves")
        UI.panels.Reserves.chamber.manage:GetScript("OnClick")()
        local page = UI.panels.Reserves.manager
        matches(page.post, "instructions", "turns whispers on")
        matches(page.post, "instructions again")
        SQ.Fire("CHAT_MSG_WHISPER", "!sr |Hitem:100|h[Token]|h", "Red Fox")
        local approve = page.rows[1].first
        h.assertEq(approve.label:GetText(), "Approve")
        h.assertTrue(matches(approve, "approve").title:find("^Whispers Red") ~= nil)
        h.assertEq(hover(approve).title, nil, "the row has moved on to something that whispers nobody")
        SQ.Fire("CHAT_MSG_WHISPER", "!sr |Hitem:100|h[Token]|h", "Red Fox")
        page.rows[1].last:GetScript("OnClick")()
        page.reason:SetText("one is enough")
        matches(page.deny, "deny")
    end)

    test("the pull recap shows the ticked lines, and where they go with no group", function()
        setup()
        SideQuestCompanionPullRecap = { id = "p1", encounter = "Bandalar", fight_s = 100, lines = { { text = "Move out of fire" } } }
        UI.pullRecap = nil
        UI.ShowPullRecap()
        local popup = UI.pullRecap
        h.assertEq(hover(popup.postBtn).title, "Tick the lines to post.")
        popup.rows[1].cb:SetChecked(true)
        matches(popup.postBtn, "recap")
        WowStub.SetRaid({})
        WowStub.inRaid = false
        h.assertEq(hover(popup.postBtn).title, "Shows only to you:")
        popup:Hide()
        UI.pullRecap, SideQuestCompanionPullRecap = nil, nil
    end)

    test("Reserves: opening picks with no sheet yet shows the sheet it would start", function()
        setup()
        SQ.Fire("SQ_RESERVES_OPENED")
        local page = UI.panels.Reserves.picker
        page:Refresh()
        h.assertEq(S.ActiveSheet(), nil)
        matches(page.open, "first open")
        h.assertTrue(S.ActiveSheet() ~= nil)
        matches(page.open, "close")
    end)

    test("outside a group it says why nothing can be sent", function()
        setup(true)
        assert(P.Start("sr"))
        UI.ShowTab("Reserves")
        WowStub.SetRaid({})
        WowStub.inRaid, WowStub.isGroupLeader = false, false
        local c = UI.panels.Reserves.chamber
        h.assertEq(hover(c.postLinksBtn).title, "Join a party or raid first.")
        h.assertEq(#tip.lines, 0)
    end)
end
