-- tests/test_ui_loot_council.lua
-- Console > Loot: the council-award form (contract: addon council award)
-- alongside the existing ranked-bid Award flow.

return function(h)
    local function openLoot()
        h.resetAddon()
        SideQuest.UI.main = nil
        WowStub.isOfficer = true
        WowStub.inCombat = false
        WowStub.realm = "Whitemane"
        WowStub.SetUnit("player", { name = "Officer1", realm = "Whitemane", class = "PRIEST", guid = "Player-1-UILOOT1" })
        WowStub.items = {
            [2001] = { itemId = 2001, name = "Demo Trinket", quality = 4, equipLoc = "INVTYPE_TRINKET",
                icon = "Interface\\Icons\\INV_Misc_Gem_01" },
            [2002] = { itemId = 2002, name = "Demo Chest Token", quality = 4, equipLoc = nil,
                icon = "Interface\\Icons\\INV_Chest_Plate04" },
        }
        SideQuest.UI.Show()
        SideQuest.UI.ShowTab("Console")
        SideQuest.UI.ShowConsoleSub("Loot")
        return SideQuest.UI.panels.Console.lootChamber
    end

    h.test("Council award: Award stays disabled until item, winner, kind and reason are all set", function()
        local chamber = openLoot()
        h.assertTrue(chamber.councilAwardBtn.__enabled == false, "disabled with nothing filled in")

        chamber.councilItemBox:SetText("2001")
        chamber.councilWinnerBox:SetText("Winner")
        chamber.councilKindButtons.chase:GetScript("OnClick")()
        h.assertTrue(chamber.councilAwardBtn.__enabled == false, "still disabled without a reason")

        chamber.councilReasonBox:SetText("Best upgrade available")
        SideQuest.UI.RefreshBidRanking()
        h.assertTrue(chamber.councilAwardBtn.__enabled == true, "enabled once everything is filled in")
        h.assertEq(chamber.councilGpText:GetText(),
            "GP " .. SideQuest.Rules.ComputeGP("INVTYPE_TRINKET", "council", { isChase = true }),
            "GP preview matches Rules.ComputeGP for the chase kind")
    end)

    h.test("Council award: an empty winner name or no item keeps Award disabled", function()
        local chamber = openLoot()
        chamber.councilReasonBox:SetText("Reason")
        chamber.councilKindButtons.chase:GetScript("OnClick")()
        SideQuest.UI.RefreshBidRanking()
        h.assertTrue(chamber.councilAwardBtn.__enabled == false, "no item, no winner: still disabled")

        chamber.councilWinnerBox:SetText("Winner")
        SideQuest.UI.RefreshBidRanking()
        h.assertTrue(chamber.councilAwardBtn.__enabled == false, "winner set but no item: still disabled")
    end)

    h.test("Council award: picking Tier shows the slot buttons and requires one before Award enables", function()
        local chamber = openLoot()
        chamber.councilItemBox:SetText("2002")
        chamber.councilWinnerBox:SetText("Winner")
        chamber.councilReasonBox:SetText("Only token drop")
        chamber.councilKindButtons.tier:GetScript("OnClick")()

        h.assertTrue(chamber.councilSlotButtons.INVTYPE_CHEST:IsShown(), "slot buttons show for the tier kind")
        h.assertTrue(chamber.councilAwardBtn.__enabled == false, "disabled until a slot is picked")

        chamber.councilSlotButtons.INVTYPE_CHEST:GetScript("OnClick")()
        h.assertTrue(chamber.councilAwardBtn.__enabled == true, "enabled once a slot is picked")
        h.assertEq(chamber.councilGpText:GetText(), "GP " .. SideQuest.Rules.active.gp.INVTYPE_CHEST,
            "GP preview uses the picked slot even though the token's own inv_type is nil")

        chamber.councilKindButtons.chase:GetScript("OnClick")()
        h.assertTrue(not chamber.councilSlotButtons.INVTYPE_CHEST:IsShown(), "slot buttons hide outside the tier kind")
        h.assertTrue(not chamber.councilAwardBtn.__enabled, "a token without a price cannot be recorded as free chase gear")
    end)

    h.test("Council award: clicking Award records the loot row and clears the form", function()
        local chamber = openLoot()
        chamber.councilItemBox:SetText("2001")
        chamber.councilWinnerBox:SetText("Winner")
        chamber.councilKindButtons.legendary:GetScript("OnClick")()
        chamber.councilReasonBox:SetText("Unique legendary drop")
        SideQuest.UI.RefreshBidRanking()

        chamber.councilAwardBtn:GetScript("OnClick")()

        h.assertEq(#SideQuestDB.pending.loot, 1, "one loot row recorded")
        local row = SideQuestDB.pending.loot[1]
        h.assertEq(row.character, "Winner-Whitemane", "winner normalized with the player's realm")
        h.assertEq(row.response, "council", "response is council")
        h.assertEq(row.council_kind, "legendary", "kind stored")
        h.assertEq(row.council_reason, "Unique legendary drop", "reason stored")
        h.assertEq(row.gp, SideQuest.Rules.active.legendary_gp, "legendary GP")

        h.assertEq(chamber.councilItemBox:GetText(), "", "item box cleared")
        h.assertEq(chamber.councilWinnerBox:GetText(), "", "winner box cleared")
        h.assertEq(chamber.councilReasonBox:GetText(), "", "reason box cleared")
        h.assertTrue(chamber.councilAwardBtn.__enabled == false, "disabled again after awarding")
    end)

    h.test("Council award: clicking Award while invalid is a no-op (defense in depth under the disabled button)", function()
        local chamber = openLoot()
        chamber.councilAwardBtn:GetScript("OnClick")()
        h.assertEq(#SideQuestDB.pending.loot, 0, "nothing recorded with an empty form")
    end)

    h.test("Console Loot: queue, advisory vote, council decision and next drop stay separate", function()
        local chamber = openLoot()
        local loot = SideQuest.Loot
        SideQuest.Recorder.current = { id = "raid-1" }
        loot.OpenBid("item:2001")
        loot.OpenBid("item:2002")
        chamber.queueBtn:GetScript("OnClick")()
        h.assertTrue(chamber.queuePage.rows[1].name:GetText():find("Demo Chest Token"), "waiting item is visible")
        chamber.queueBtn:GetScript("OnClick")()
        loot.RecordResponse("Bidder-Whitemane", "ms")
        local row = chamber.bidRows[1]
        row.voteBtn:GetScript("OnClick")()
        h.assertEq(row.votesText:GetText(), "1", "advisory tally")
        h.assertEq(#SideQuestDB.pending.loot, 0, "a vote spends no GP")
        chamber.council:GetScript("OnClick")()
        h.assertEq(chamber.councilWinnerBox:GetText(), "Bidder", "prefilled from the comparison")
        h.assertEq(chamber.councilItemBox:GetText(), "2001", "prefilled with this drop")
        chamber.councilKindButtons.chase:GetScript("OnClick")()
        chamber.councilReasonBox:SetText("First set bonus")
        chamber.councilAwardBtn:GetScript("OnClick")()
        local award = SideQuestDB.pending.loot[1]
        h.assertEq(award.character, "Bidder-Whitemane")
        h.assertEq(award.session_id, "raid-1")
        h.assertEq(award.response, "council")
        h.assertEq(award.council_reason, "First set bonus")
        h.assertEq(loot.activeBid.itemLink, "item:2002")
        h.assertEq(next(loot.activeBid.votes), nil)
        h.assertEq(chamber.councilReasonBox:GetText(), "")
        row.awardBtn:GetScript("OnClick")()
        h.assertEq(#SideQuestDB.pending.loot, 1, "old row can't award the new drop")
    end)

    h.test("Console Loot: raid note and both trinkets reach the selected comparison, not the next drop", function()
        local chamber = openLoot()
        WowStub.units.player.gear = { [13] = 101, [14] = 102 }
        SideQuestDB.standings.rows = {
            { characters = { "officer1-whitemane" }, ep = 300, gp = 100, pr = 3 },
        }
        SideQuestDB.pending.awards = { { kind = "gp", character = "Officer1-Whitemane", amount = 50 } }
        WowStub.items[101] = { name = "Blue stone", ilvl = 50 }
        WowStub.items[102] = { name = "Green stone", ilvl = 67 }
        WowStub.items[2001].ilvl = 60
        SideQuest.Loot.OpenBid("item:2001")
        chamber.respond:GetScript("OnClick")()
        local popup = SideQuest.UI.bidPopup
        h.assertEq(popup.prText:GetText(), "Your PR: 2.000", "live award and imported key describe one character")
        h.assertTrue(popup.gearText:GetText():find("Blue stone (+10 ilvl)", 1, true))
        h.assertTrue(popup.gearText:GetText():find("Green stone (-7 ilvl)", 1, true))
        popup.note:SetText("For resistance fights")
        popup.choiceButtons[2]:GetScript("OnClick")()
        h.assertEq(chamber.comparison.note:GetText(), "Note: For resistance fights")
        h.assertEq(chamber.comparison.gear:GetText(), popup.gearText:GetText())
        h.assertEq(chamber.bidRows[1].gpText:GetText(), tostring(SideQuest.Rules.ComputeGP("INVTYPE_TRINKET", "os")))
        SideQuest.Loot.OpenBid("item:2002")
        chamber.close:GetScript("OnClick")()
        h.assertTrue(not popup:IsShown(), "old popup dismissed")
        chamber.respond:GetScript("OnClick")()
        h.assertEq(popup.note:GetText(), "", "no carryover")
        h.assertEq(#popup.equipped, 0)
        h.assertTrue(not chamber.comparison:IsShown())
    end)

    h.test("Console Loot: a pass clears the prefilled winner and missing slot data cannot grant free gear", function()
        local chamber = openLoot()
        local loot = SideQuest.Loot
        loot.OpenBid("item:2002")
        loot.RecordResponse("First-Whitemane", "ms")
        chamber.council:GetScript("OnClick")()
        loot.RecordResponse("First-Whitemane", "pass")
        h.assertEq(chamber.councilWinnerBox:GetText(), "")
        chamber.council:GetScript("OnClick")()
        loot.RecordResponse("Second-Whitemane", "ms")
        chamber.bidRows[1].awardBtn:GetScript("OnClick")()
        h.assertEq(#SideQuestDB.pending.loot, 0)
        h.assertTrue(loot.activeBid ~= nil)
    end)

    h.test("Console Loot: the opener can review and award after the deadline, but a replacement cannot award that bid", function()
        local chamber = openLoot()
        local loot = SideQuest.Loot
        local bid = loot.OpenBid("item:2001")
        loot.RecordResponse("Bidder-Whitemane", "ms")
        bid.startedAt = WowStub.time - 40
        SideQuest.UI.RefreshBidRanking()
        h.assertTrue(not chamber.respond.__enabled)
        chamber.bidRows[1].voteBtn:GetScript("OnClick")()
        h.assertEq(bid.votes[bid.owner], "Bidder-Whitemane")
        local opener = bid.owner
        bid.owner = "Gone-Whitemane"
        bid.startedAt = WowStub.time - 600
        SideQuest.UI.RefreshBidRanking()
        h.assertTrue(chamber.open.__enabled)
        chamber.bidRows[1].awardBtn:GetScript("OnClick")()
        h.assertEq(#SideQuestDB.pending.loot, 0)
        bid.owner = opener
        SideQuest.UI.RefreshBidRanking()
        chamber.bidRows[1].awardBtn:GetScript("OnClick")()
        h.assertEq(SideQuestDB.pending.loot[1].character, "Bidder-Whitemane")
    end)

    h.test("Console Loot: delayed popup cannot respond to a later bid after combat", function()
        openLoot()
        local loot, ui = SideQuest.Loot, SideQuest.UI
        loot.OpenBid("item:2001")
        ui.bidPopup = nil
        WowStub.inCombat = true
        ui.ShowBidPopup("item:2001", 30)
        loot.CloseBid()
        WowStub.inCombat = false
        WowStub.FireEvent("PLAYER_REGEN_ENABLED")
        h.assertEq(ui.bidPopup, nil, "closed popup wasn't resurrected")
    end)

    h.test("Console Loot: an ordinary ranked-bid award is unaffected by the council form", function()
        local chamber = openLoot()
        SideQuest.Loot.OpenBid("item:2001:Demo Trinket")
        SideQuest.Loot.RecordResponse("Bidder-Whitemane", "ms")
        SideQuest.UI.RefreshBidRanking()
        h.assertTrue(#chamber.bidRows >= 1 and chamber.bidRows[1]:IsShown(), "ranked bid row shown")

        chamber.bidRows[1].awardBtn:GetScript("OnClick")()

        h.assertEq(#SideQuestDB.pending.loot, 1, "ms award recorded as before")
        h.assertTrue(SideQuestDB.pending.loot[1].council_reason == nil, "ordinary award carries no council fields")
        h.assertEq(SideQuestDB.pending.loot[1].response, "ms", "response is still ms")
    end)
end
