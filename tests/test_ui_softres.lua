-- tests/test_ui_softres.lua
-- The Reserves tab: paste + import, the "not in raid / mistyped" and "no
-- reserve" lists with their actions, and the full reserves list.

return function(h)
    local function open()
        h.resetAddon()
        SideQuest.UI.main = nil
        WowStub.inCombat = false
        WowStub.SetUnit("player", { name = "Leader", realm = "Of", class = "PALADIN", guid = "Player-1-UISR001" })
        SideQuest.UI.Show()
        SideQuest.UI.ShowTab("Reserves")
        return SideQuest.UI.panels.Reserves.chamber
    end

    local SR_STRING = (function()
        local f = assert(io.open("tests/fixtures/softres_v1.txt", "r"))
        local str = f:read("*a"):gsub("%s+$", "")
        f:close()
        return str
    end)()

    h.test("Reserves tab: with nothing imported, it says so and names the paste box", function()
        local chamber = open()
        SideQuest.UI.RefreshReserves()
        h.assertTrue(chamber.emptyText:GetText():find("No soft reserve sheet yet", 1, true) ~= nil,
            "names the missing sheet")
        h.assertEq(chamber.headerText:GetText(), "", "no header without a sheet")
    end)

    h.test("Reserves tab: pasting a SQS1: string and clicking Import loads the sheet header", function()
        local chamber = open()
        chamber.editBox:SetText(SR_STRING)
        chamber.importBtn:GetScript("OnClick")()
        h.assertEq(chamber.editBox:GetText(), "", "the box clears once imported")
        h.assertTrue(chamber.headerText:GetText():find("Hyjal Summit PUG", 1, true) ~= nil, "header names the sheet")
        h.assertTrue(chamber.headerText:GetText():find("Locked", 1, true) ~= nil, "header shows locked")
    end)

    h.test("Reserves tab: the link box holds the Discord invite and sheet link, and typing can't change it", function()
        local chamber = open()
        h.assertEq(chamber.linkBox:IsShown(), false, "hidden without a sheet")
        SideQuest.SoftRes.Import({
            v = 1, code = "DISC0002", url = "https://x/DISC0002", title = "Disc", raid = "Onyxia's Lair", size = 40,
            reserves = 2, items = {}, hard_reserves = {}, entries = {}, discord = "https://discord.gg/xyz",
        })
        SideQuest.UI.RefreshReserves()
        local text = chamber.linkBox:GetText()
        h.assertTrue(chamber.linkBox:IsShown(), "shown with a sheet")
        h.assertTrue(text:find("https://discord.gg/xyz", 1, true) == 1, "invite first")
        h.assertTrue(text:find("https://x/DISC0002", 1, true) ~= nil, "then the sheet link")
        chamber.linkBox:SetText("oops")
        chamber.linkBox:GetScript("OnTextChanged")(chamber.linkBox, true)
        h.assertEq(chamber.linkBox:GetText(), text, "typing puts the links back")
    end)

    h.test("Reserves tab: an empty paste just focuses the box instead of clearing an import error onto it", function()
        local chamber = open()
        chamber.editBox:SetText("")
        chamber.importBtn:GetScript("OnClick")()
        h.assertEq(chamber.importResult:GetText(), "", "no error shown for an empty paste")
    end)

    h.test("Reserves tab: a bad paste says so in the result line", function()
        local chamber = open()
        chamber.editBox:SetText("not a soft reserve string")
        chamber.importBtn:GetScript("OnClick")()
        h.assertTrue(chamber.importResult:GetText():find("isn't a soft reserve", 1, true) ~= nil,
            "names the problem")
    end)

    local function importFixtureWithRaid(raidList)
        local chamber = open()
        SideQuest.SoftRes.ImportString(SR_STRING)
        WowStub.SetRaid(raidList)
        SideQuest.UI.RefreshReserves()
        return chamber
    end

    h.test("Reserves tab: mistyped/missing entries show in 'Not in raid', matched raid members don't", function()
        local chamber = importFixtureWithRaid({
            { name = "Legs", realm = "Behindhead", class = "PALADIN", guid = "Player-1-A" },
            { name = "Zo\195\171", realm = "Dawnfeather", class = "PRIEST", guid = "Player-1-B" },
            -- no raid member named/aliased "Nox": that entry is mistyped/missing
        })
        h.assertTrue(chamber.mismatchRows[1]:IsShown(), "one mismatch row shown")
        h.assertEq(chamber.mismatchRows[1].nameText:GetText(), "Nox", "names the unmatched entry")
        h.assertTrue(chamber.mismatchRows[2] == nil or not chamber.mismatchRows[2]:IsShown(), "only one mismatch shown")
    end)

    h.test("Reserves tab: 'Use' confirms a suggested alias and moves the entry out of the mismatch list", function()
        local chamber = importFixtureWithRaid({
            { name = "Legs", realm = "Behindhead", class = "PALADIN", guid = "Player-1-A" },
            { name = "Zo\195\171", realm = "Dawnfeather", class = "PRIEST", guid = "Player-1-B" },
            { name = "Knox", realm = "Zul", class = "WARRIOR", guid = "Player-1-C" }, -- close to "Nox"
        })
        WowStub.isGroupLeader = true
        h.assertTrue(chamber.mismatchRows[1]:IsShown(), "Nox is still mismatched before confirming")
        h.assertTrue(chamber.mismatchRows[1].useBtn.__enabled ~= false, "Use is enabled for the raid leader")
        chamber.mismatchRows[1].useBtn:GetScript("OnClick")()
        h.assertEq(chamber.mismatchRows[1]:IsShown(), false, "no more mismatches once the alias is confirmed")
    end)

    h.test("Reserves tab: raid members with no entry show in 'No reserve', with a working Whisper button", function()
        local chamber = importFixtureWithRaid({
            { name = "Legs", realm = "Behindhead", class = "PALADIN", guid = "Player-1-A" },
            { name = "Bystander", realm = "Standing", class = "MAGE", guid = "Player-1-B" },
        })
        h.assertTrue(chamber.noReserveRows[1]:IsShown(), "one no-reserve row shown")
        WowStub.chatLog = {}
        chamber.noReserveRows[1].whisperBtn:GetScript("OnClick")()
        local whisper
        for _, entry in ipairs(WowStub.chatLog) do
            if type(entry) == "table" and entry.channel == "WHISPER" then whisper = entry end
        end
        h.assertTrue(whisper ~= nil, "a whisper was sent")
        h.assertEq(whisper.target, "Bystander-Standing", "whispered the raider with no reserve")
        h.assertTrue(whisper.msg:find("sheet/?id=k3Jd9QaZ", 1, true) ~= nil, "message carries the sheet url")
    end)

    h.test("Reserves tab: 'Whisper all missing' whispers every raider with no reserve", function()
        local chamber = importFixtureWithRaid({
            { name = "Legs", realm = "Behindhead", class = "PALADIN", guid = "Player-1-A" },
            { name = "Bystander1", realm = "Standing", class = "MAGE", guid = "Player-1-B" },
            { name = "Bystander2", realm = "Standing", class = "ROGUE", guid = "Player-1-C" },
        })
        WowStub.chatLog = {}
        chamber.whisperAllBtn:GetScript("OnClick")()
        local targets = {}
        for _, entry in ipairs(WowStub.chatLog) do
            if type(entry) == "table" and entry.channel == "WHISPER" then
                targets[entry.target] = true
            end
        end
        h.assertTrue(targets["Bystander1-Standing"], "whispered Bystander1")
        h.assertTrue(targets["Bystander2-Standing"], "whispered Bystander2")
    end)

    h.test("Reserves tab: the full reserves list shows class-colored names and a x2 for a double SR", function()
        local chamber = importFixtureWithRaid({
            { name = "Legs", realm = "Behindhead", class = "PALADIN", guid = "Player-1-A" },
        })
        -- the fixture's Dreampiercer (278202) is reserved by Legs-Behindhead and Nox
        local foundDouble, foundSingle = false, false
        for _, row in ipairs(chamber.reserveRows) do
            if row:IsShown() then
                local text = row.text:GetText()
                if text:find("Seed of Unreason", 1, true) then
                    foundDouble = text:find(" x2", 1, true) ~= nil
                end
                if text:find("Dreampiercer", 1, true) then
                    foundSingle = true
                end
            end
        end
        h.assertTrue(foundSingle, "Dreampiercer's reserve row is shown")
        h.assertTrue(foundDouble, "Seed of Unreason shows Zo\195\171-Dawnfeather's double SR as x2")
    end)
end
