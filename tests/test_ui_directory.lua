-- tests/test_ui_directory.lua
-- Crafters (Search/Professions/Cooldowns), Market (Browse/Mine) and the
-- Guild tab's inline member detail, against the real SideQuest.Directory.

return function(h)
    local test, assertEq, assertTrue, resetAddon = h.test, h.assertEq, h.assertTrue, h.resetAddon

    local function setupPlayer()
        WowStub.inCombat = false
        WowStub.realm = "Whitemane"
        WowStub.SetUnit("player", { name = "Demo1", realm = "Whitemane", class = "PRIEST", guid = "Player-1-UIDIR001" })
    end

    test("crafters: sub-tabs show only the chosen sub-view", function()
        resetAddon()
        SideQuest.UI.main = nil
        setupPlayer()
        SideQuestDB.directory = SideQuestDB.directory or {}
        SideQuest.UI.Show()
        SideQuest.UI.ShowTab("Crafters")
        local panel = SideQuest.UI.panels.Crafters
        assertTrue(panel.subPanels.Professions:IsShown(), "opening Crafters lists professions without a search")
        assertTrue(not panel.subPanels.Search:IsShown(), "Search starts hidden")
        panel.subButtons.Cooldowns:GetScript("OnClick")()
        assertTrue(panel.subPanels.Cooldowns:IsShown(), "switching shows Cooldowns")
        assertTrue(not panel.subPanels.Professions:IsShown(), "switching hides the previous sub-view")
        panel.subButtons.Search:GetScript("OnClick")()
        assertTrue(panel.subPanels.Search:IsShown() and not panel.subPanels.Cooldowns:IsShown(), "Search is still reachable")
    end)

    test("crafters: Professions view lists directory members, best skill first among those online", function()
        resetAddon()
        SideQuest.UI.main = nil
        setupPlayer()
        SideQuestDB.roster = { taken_at = 1000, members = {
            { character = "Alt1-Whitemane", online = true },
            { character = "Alt2-Whitemane", online = false },
        } }
        SideQuestDB.directory = {
            ["Alt1-Whitemane"] = { seen_at = 1000, prof = { v = "x", at = 1000, d = {
                professions = { { name = "Tailoring", skill_line = 197, skill = 200, max_skill = 300, recipes = { 1, 2 } } },
            } } },
            ["Alt2-Whitemane"] = { seen_at = 900, prof = { v = "y", at = 900, d = {
                professions = { { name = "Tailoring", skill_line = 197, skill = 280, max_skill = 300 } },
            } } },
        }
        SideQuest.UI.Show()
        SideQuest.UI.ShowTab("Crafters")
        SideQuest.UI.ShowCraftersSub("Professions")
        local chamber = SideQuest.UI.panels.Crafters.professionsChamber
        chamber.profession = "Tailoring"
        SideQuest.UI.RefreshCraftersProfessions()
        -- Alt2 has the higher skill but Alt1 is online: online-first still wins the top row.
        assertTrue(chamber.rows[1].nameRow.nameFS:GetText():find("Alt1") ~= nil, "online member sorts first despite lower skill")
        assertTrue(chamber.rows[1].recipesText:GetText() == "2", "recipe count read from the member's own prof section")
        assertTrue(chamber.rows[2].nameRow.nameFS:GetText():find("Alt2") ~= nil, "offline member listed second")
    end)

    test("crafters: Professions view lists every profession until one is chosen", function()
        resetAddon()
        SideQuest.UI.main = nil
        setupPlayer()
        SideQuestDB.roster = { taken_at = 1000, members = {} }
        SideQuestDB.directory = {
            ["Alt1-Whitemane"] = { seen_at = 1000, prof = { v = "x", at = 1000, d = {
                professions = {
                    { name = "Tailoring", skill_line = 197, skill = 200, max_skill = 300 },
                    { name = "Skinning", skill_line = 393, skill = 22, max_skill = 75 },
                },
            } } },
            ["Alt2-Whitemane"] = { seen_at = 900, prof = { v = "y", at = 900, d = {
                professions = { { name = "Mining", skill_line = 186, skill = 150, max_skill = 225 } },
            } } },
        }
        SideQuest.UI.Show()
        SideQuest.UI.ShowTab("Crafters")
        SideQuest.UI.ShowCraftersSub("Professions")
        local chamber = SideQuest.UI.panels.Crafters.professionsChamber
        local function shown()
            local out = {}
            for _, row in ipairs(chamber.rows) do
                if row:IsShown() then
                    table.insert(out, row.professionText:GetText())
                end
            end
            return table.concat(out, ",")
        end
        assertEq(shown(), "Mining,Skinning,Tailoring", "every member's every profession, by profession")
        chamber.profession = "Mining"
        SideQuest.UI.RefreshCraftersProfessions()
        assertEq(shown(), "Mining", "choosing a profession narrows the list")
    end)

    test("crafters: Professions view shows the player's own scanned professions, not just peers'", function()
        resetAddon()
        SideQuest.UI.main = nil
        setupPlayer()
        SideQuestDB.roster = { taken_at = 1000, members = {} }
        SideQuestDB.directory = {}
        -- A stubbed Forever GetProfessions()/GetProfessionInfo() pass -- no profession window opened,
        -- the way skill levels are expected to show up automatically.
        WowStub.professions = {
            { name = "Tailoring", skillLine = 197, skill = 150, maxSkill = 300 },
        }
        SideQuest.Professions.ScanPassive()

        SideQuest.UI.Show()
        SideQuest.UI.ShowTab("Crafters")
        SideQuest.UI.ShowCraftersSub("Professions")
        local chamber = SideQuest.UI.panels.Crafters.professionsChamber
        assertTrue(chamber.noResultText == nil or chamber.noResultText:GetText() == "",
            "the empty state is cleared once the player's own scan lands")
        local shown = {}
        for _, row in ipairs(chamber.rows) do
            if row:IsShown() then
                table.insert(shown, { name = row.nameRow.nameFS:GetText(), profession = row.professionText:GetText() })
            end
        end
        assertEq(#shown, 1, "the player's own profession row is listed")
        assertTrue(shown[1].name:find("Demo1") ~= nil, "the row names the player, not a peer")
        assertEq(shown[1].profession, "Tailoring", "the scanned profession name is shown")
    end)

    test("crafters: Cooldowns view groups holders by cooldown, ready-first", function()
        resetAddon()
        SideQuest.UI.main = nil
        setupPlayer()
        SideQuestDB.directory = {
            ["Alt1-Whitemane"] = { seen_at = 1000, cd = { v = "x", at = 1000, d = {
                cooldowns = { { key = "transmute", ready_at = (GetServerTime and GetServerTime() or 0) + 999999999 } },
            } } },
            ["Alt2-Whitemane"] = { seen_at = 1000, cd = { v = "y", at = 1000, d = {
                cooldowns = { { key = "transmute", ready_at = 0 } },
            } } },
        }
        SideQuest.UI.Show()
        SideQuest.UI.ShowTab("Crafters")
        SideQuest.UI.ShowCraftersSub("Cooldowns")
        local chamber = SideQuest.UI.panels.Crafters.cooldownsChamber
        assertTrue(chamber.groupRows[1].rows[1].readyText:GetText() == "Ready now", "the ready member sorts first")
        assertTrue(chamber.groupRows[1].rows[2].readyText:GetText():find("Ready in") ~= nil, "the not-yet-ready member sorts second")
    end)

    test("market: Browse looks up sellers/buyers/holders for one item", function()
        resetAddon()
        SideQuest.UI.main = nil
        setupPlayer()
        SideQuestDB.directory = {
            ["Alt1-Whitemane"] = { seen_at = 1000, market = { v = "x", at = 1000, d = {
                sell = { { item_id = 14048, price = 12000, qty = 5 } },
            } } },
            ["Alt2-Whitemane"] = { seen_at = 1000, market = { v = "y", at = 1000, d = {
                buy = { { item_id = 14048, price = 9000 } },
            } } },
        }
        SideQuest.UI.Show()
        SideQuest.UI.ShowTab("Market")
        SideQuest.UI.ShowMarketSub("Browse")
        local chamber = SideQuest.UI.panels.Market.browseChamber
        chamber.lookupItemId = 14048
        SideQuest.UI.RefreshMarketBrowse()
        assertTrue(chamber.sellRows[1]:IsShown(), "a seller row is shown")
        assertTrue(chamber.buyRows[1]:IsShown(), "a buyer row is shown")
        chamber.clearBtn:GetScript("OnClick")()
        assertTrue(chamber.lookupItemId == nil, "Show all clears the active lookup")
    end)

    test("market: Browse's default view lists every current sell/buy listing in the guild, not just a hint", function()
        resetAddon()
        SideQuest.UI.main = nil
        setupPlayer()
        SideQuestDB.directory = {
            ["Alt1-Whitemane"] = { seen_at = 1000, market = { v = "x", at = 1000, d = {
                sell = { { item_id = 14048, price = 12000, qty = 5 } },
            } } },
            ["Alt2-Whitemane"] = { seen_at = 1000, market = { v = "y", at = 1000, d = {
                buy = { { item_id = 12360, price = 9000 } },
            } } },
        }
        SideQuest.UI.Show()
        SideQuest.UI.ShowTab("Market")
        SideQuest.UI.ShowMarketSub("Browse")
        local chamber = SideQuest.UI.panels.Market.browseChamber
        SideQuest.UI.RefreshMarketBrowse()
        assertTrue(chamber.sellRows[1]:IsShown(), "a guild-wide sell listing is shown with no query typed")
        assertTrue(chamber.buyRows[1]:IsShown(), "a guild-wide buy listing is shown with no query typed")
        chamber.lookupBox:SetText("14048")
        chamber.lookupBtn:GetScript("OnClick")()
        assertTrue(not chamber.buyRows[1]:IsShown(), "unrelated buy offers disappear from an item search")
        chamber.clearBtn:GetScript("OnClick")()
        assertTrue(chamber.buyRows[1]:IsShown(), "Show all restores unrelated offers")
    end)

    test("market: Browse says what to do when nothing is looked up or nothing matches", function()
        resetAddon()
        SideQuest.UI.main = nil
        setupPlayer()
        SideQuestDB.directory = {}
        SideQuest.UI.Show()
        SideQuest.UI.ShowTab("Market")
        SideQuest.UI.ShowMarketSub("Browse")
        local chamber = SideQuest.UI.panels.Market.browseChamber
        assertTrue(chamber.stateLines.item:GetText():find("Post & manage") ~= nil,
            "with nothing listed and no lookup, it points at where to post")
        chamber.lookupBox:SetText("14048")
        chamber.lookupBtn:GetScript("OnClick")()
        assertTrue(chamber.stateLines.item:GetText():find("Request item") ~= nil and chamber.requestBtn:IsShown(),
            "a lookup nobody can answer offers a request")
        chamber.requestBtn:GetScript("OnClick")()
        local editor = SideQuest.UI.panels.Market.mineChamber.requestEditor
        assertTrue(SideQuest.UI.panels.Market.subPanels.Mine:IsShown(), "the draft editor opens")
        assertEq(#SideQuestDB.market.requests, 0, "nothing published without confirmation")
        editor.fields.qty:SetText("4")
        editor.addBtn:GetScript("OnClick")()
        assertEq(SideQuestDB.market.requests[1].item_id, 14048, "request targets the selected item")
        assertEq(SideQuestDB.market.requests[1].qty, 4, "the player chooses the quantity")
    end)

    test("market: shared materials lead to holders, not sellers, and partial searches require a choice", function()
        resetAddon()
        SideQuest.UI.main = nil
        setupPlayer()
        local items = WowStub.items
        WowStub.items = { [12360] = { name = "Arcanite Bar" }, [12359] = { name = "Thorium Bar" } }
        SideQuestDB.directory = {
            ["Alt1-Whitemane"] = { stock = { d = { bags = { { 12360, 3 }, { 12359, 4 } }, bank = { { 12360, 5 } } } } },
            ["Alt2-Whitemane"] = { stock = { d = { bags = { { 12360, 2 } } } } },
        }
        SideQuestDB.prices[12360] = { p = 25000, q = 6, w = 3 }
        SideQuest.UI.Show()
        SideQuest.UI.ShowTab("Market")
        local panel = SideQuest.UI.panels.Market
        local browse = panel.browseChamber
        local first = browse.itemRows[1]
        assertEq(first.name:GetText(), "Arcanite Bar", "most stock across bags, bank and characters comes first")
        assertTrue(first.detail:GetText():find("10 held") ~= nil, "holding counts are not sale listings")
        first.view:GetScript("OnClick")()
        assertTrue(browse.holdRows[2]:IsShown() and not browse.sellRows[1], "two holders, no sellers")
        assertTrue(browse.lookupFeedback:GetText():find("3 wishlists") ~= nil, "demand appears without a listing")
        browse.lookupBox:SetText("bar")
        browse.lookupBtn:GetScript("OnClick")()
        assertTrue(not browse.requestBtn:IsShown() and not browse.holdRows[1]:IsShown(), "partial search clears the old result")
        assertTrue(browse.itemRows[2]:IsShown(), "choose between matching items")
        browse.itemRows[2].view:GetScript("OnClick")()
        assertEq(browse.lookupItemId, 12359, "chosen result, not the previous item")
        browse.lookupBox:SetText("Arcanite Bar")
        browse.lookupBtn:GetScript("OnClick")()
        assertEq(browse.lookupItemId, 12360, "typing an item name works without client reverse lookup")
        local editor = panel.mineChamber.requestEditor
        editor.itemBox:SetText("12359")
        browse.requestBtn:GetScript("OnClick")()
        assertEq(editor.itemBox:GetText(), "12359", "a different request draft survives")
        WowStub.items = items
    end)

    test("market: site demand and offline crafters are useful without any shared inventory", function()
        resetAddon()
        SideQuest.UI.main = nil
        setupPlayer()
        local items = WowStub.items
        WowStub.items = { [14048] = { name = "Bolt of Runecloth" } }
        SideQuestDB.directory = {}
        SideQuestDB.prices[14048] = { p = 10000, q = 4, w = 2, at = WowStub.time - 7200 }
        SideQuestDB.onDemand.recipe_names = { ["18401"] = "Bolt of Runecloth" }
        SideQuestDB.onDemand.crafters = { { character = "Tailor-Whitemane", recipes = { 18401 } } }
        SideQuest.UI.Show()
        SideQuest.UI.ShowTab("Market")
        local browse = SideQuest.UI.panels.Market.browseChamber
        assertTrue(browse.itemRows[1].detail:GetText():find("2 members") ~= nil, "wishlist demand isn't a buy order")
        browse.itemRows[1].view:GetScript("OnClick")()
        assertEq(browse.craftRows[1].character, "Tailor-Whitemane", "site crafter can be contacted")
        assertTrue(browse.lookupFeedback:GetText():find("2h ago") ~= nil, "auction price has an age")
        WowStub.items = items
    end)

    test("market: an invalid Browse lookup gives feedback instead of doing nothing silently", function()
        resetAddon()
        SideQuest.UI.main = nil
        setupPlayer()
        SideQuestDB.directory = {}
        SideQuest.UI.Show()
        SideQuest.UI.ShowTab("Market")
        SideQuest.UI.ShowMarketSub("Browse")
        local chamber = SideQuest.UI.panels.Market.browseChamber
        chamber.lookupBox:SetText("not a real item at all")
        chamber.lookupBtn:GetScript("OnClick")()
        assertTrue(chamber.lookupItemId == nil, "an unparseable lookup doesn't set an item")
        assertTrue(chamber.lookupFeedback:GetText() ~= "", "an unparseable lookup says so instead of doing nothing")
    end)

    test("market: Mine lists the player's own sell/buy/request entries and removes them", function()
        resetAddon()
        SideQuest.UI.main = nil
        setupPlayer()
        SideQuest.Market.SetSell(14048, 12000, 5, false)
        SideQuest.UI.Show()
        SideQuest.UI.ShowTab("Market")
        SideQuest.UI.ShowMarketSub("Mine")
        local chamber = SideQuest.UI.panels.Market.mineChamber
        assertTrue(chamber.sellListRows[1]:IsShown(), "the player's own sell listing is shown")
        chamber.sellListRows[1].removeBtn:GetScript("OnClick")()
        assertEq(#SideQuestDB.market.sell, 0, "removed sale")
    end)

    test("market: private requests can still be removed independently for the same item", function()
        resetAddon()
        SideQuest.UI.main = nil
        setupPlayer()
        SideQuestDB.settings.share.market = false
        local first = SideQuest.Market.AddRequest(14048, 1)
        SideQuest.Market.AddRequest(14048, 2)
        SideQuest.UI.Show()
        SideQuest.UI.ShowTab("Market")
        SideQuest.UI.panels.Market.subButtons.Mine:GetScript("OnClick")()
        local chamber = SideQuest.UI.panels.Market.mineChamber
        assertTrue(chamber.introText:GetText():find("Only you", 1, true) ~= nil, "private listing visibility explained")
        chamber.requestListRows[2].removeBtn:GetScript("OnClick")()
        assertEq(#SideQuestDB.market.requests, 1, "only one request removed")
        assertEq(SideQuestDB.market.requests[1].id, first, "the other request for the same item stays")
    end)

    test("market: Mine's Sell editor rejects an invalid price/quantity instead of silently doing nothing", function()
        resetAddon()
        SideQuest.UI.main = nil
        setupPlayer()
        SideQuestDB.directory = {}
        SideQuest.UI.Show()
        SideQuest.UI.ShowTab("Market")
        SideQuest.UI.ShowMarketSub("Mine")
        local chamber = SideQuest.UI.panels.Market.mineChamber
        local editor = chamber.sellEditor

        editor.itemBox:SetText("14048")
        editor.fields.price:SetText("not a price")
        editor.addBtn:GetScript("OnClick")()
        assertTrue(editor.feedback:GetText() ~= "" and editor.feedback:GetText():find("price") ~= nil,
            "an unparseable price says so instead of silently posting as 'whisper me'")
        local mine = SideQuestDB.market
        assertTrue(#(mine and mine.sell or {}) == 0, "the bad submission was not saved")

        editor.fields.price:SetText("1g20s")
        editor.fields.qty:SetText("-3")
        editor.addBtn:GetScript("OnClick")()
        assertTrue(editor.feedback:GetText():find("whole number") ~= nil, "an invalid quantity says so")
        assertTrue(#(SideQuestDB.market.sell or {}) == 0, "the bad quantity was not saved either")

        editor.fields.qty:SetText("5")
        editor.addBtn:GetScript("OnClick")()
        assertTrue(editor.feedback:GetText():find("Listed") ~= nil, "a valid submission confirms")
        assertEq(#SideQuestDB.market.sell, 1, "the valid submission was saved")
    end)

    test("market: Mine's Buy editor requires a price and says so", function()
        resetAddon()
        SideQuest.UI.main = nil
        setupPlayer()
        SideQuestDB.directory = {}
        SideQuest.UI.Show()
        SideQuest.UI.ShowTab("Market")
        SideQuest.UI.ShowMarketSub("Mine")
        local chamber = SideQuest.UI.panels.Market.mineChamber
        local editor = chamber.buyEditor

        editor.itemBox:SetText("14048")
        editor.addBtn:GetScript("OnClick")()
        assertTrue(editor.feedback:GetText():find("Enter a price") ~= nil, "a blank price on Buy is rejected with feedback")
        assertEq(#(SideQuestDB.market.buy or {}), 0, "nothing was saved without a price")

        editor.fields.price:SetText("2g")
        editor.addBtn:GetScript("OnClick")()
        assertTrue(editor.feedback:GetText():find("posted") ~= nil, "a valid offer confirms")
        assertEq(#SideQuestDB.market.buy, 1, "the valid offer was saved")
    end)

    test("market: Mine's item fields are offset clear of the scroll content's left clip edge", function()
        resetAddon()
        SideQuest.UI.main = nil
        setupPlayer()
        SideQuestDB.directory = {}
        -- Record every SetPoint call (same technique as
        -- tests/preview/record.lua) so we can read back the x offset the
        -- addon actually anchors the item edit boxes with.
        local origIndex = WowStub.FrameMeta.__index
        WowStub.FrameMeta.__index = function(t, k)
            local fn = origIndex(t, k)
            if not fn then return nil end
            return function(self, ...)
                self.__geo = self.__geo or {}
                self.__geo[#self.__geo + 1] = { method = k, args = { ... } }
                return fn(self, ...)
            end
        end
        SideQuest.UI.Show()
        WowStub.FrameMeta.__index = origIndex
        local function leftOffset(editBox)
            local x
            for _, call in ipairs(editBox.__geo or {}) do
                if call.method == "SetPoint" and call.args[1] == "LEFT" and type(call.args[2]) == "number" then
                    x = call.args[2]
                end
            end
            return x
        end
        local mineChamber = SideQuest.UI.panels.Market.mineChamber
        for _, editor in ipairs({ mineChamber.sellEditor, mineChamber.buyEditor, mineChamber.requestEditor }) do
            local x = leftOffset(editor.itemBox)
            -- InputBoxTemplate's native Left texture (InputBoxVisualTemplate
            -- in Blizzard_SharedXML/Shared/InputBox/InputBoxTemplates.xml) is
            -- anchored 5px outside the edit box's own frame. The item box
            -- sits flush against the Mine scroll content's left edge (x=0 in
            -- content space), which is also the ScrollFrame's clip boundary,
            -- so an x offset of 0 there lets the ScrollFrame clip the
            -- border/text off in-game (this stub doesn't model the native
            -- template's textures, so it alone can't catch that).
            assertTrue(x ~= nil and x >= 5,
                "item field must be anchored at least 5px clear of the scroll content's left clip edge, got x=" ..
                    tostring(x))
        end
    end)

    test("guild: clicking a member shows their directory detail inline", function()
        resetAddon()
        SideQuest.UI.main = nil
        setupPlayer()
        SideQuestDB.roster = { taken_at = 1000, members = {
            { character = "Alt1-Whitemane", rank = "Member", online = true, class = "MAGE", level = 30 },
        } }
        SideQuestDB.directory = {
            ["Alt1-Whitemane"] = { seen_at = 1000, char = { v = "x", at = 1000, d = {
                level = 30, class = "MAGE", spec = "Frost", item_level = 44.5,
            } } },
        }
        SideQuest.UI.Show()
        SideQuest.UI.ShowTab("Guild")
        local chamber = SideQuest.UI.panels.Guild.chamber
        assertTrue(not chamber.detailBlock:IsShown(), "no detail shown before any row is clicked")
        chamber.selectedCharacter = "Alt1-Whitemane"
        SideQuest.UI.RefreshGuild()
        assertTrue(chamber.detailBlock:IsShown(), "detail block shown once a member is selected")
        assertTrue(chamber.detailBlock.metaText:GetText():find("Frost") ~= nil, "shows the member's spec")
        assertEq(chamber.detailBlock.metaText:GetText():find("44.5") ~= nil, true, "shows the member's item level")
        chamber.selectedCharacter = nil
        SideQuest.UI.RefreshGuild()
        assertTrue(not chamber.detailBlock:IsShown(), "clearing the selection hides the detail block again")
        chamber.selectedCharacter = "Alt1-Whitemane"
        SideQuest.UI.RefreshGuild()
        chamber.searchBox:SetText("nobody")
        SideQuest.UI.RefreshGuild()
        assertTrue(not chamber.detailBlock:IsShown(), "filtering the selected member out hides their detail too")
    end)
end
