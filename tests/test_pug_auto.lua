return function(h)
    local PugAuto = SideQuest.PugAuto
    local function start(options)
        assert(SideQuest.PugLoot.Start("open"))
        local run = SideQuest.PugLoot.Run()
        run.autoLoot, run.rolls = options.autoLoot, options.rolls
    end

    local function reset()
        h.resetAddon()
        WowStub.isGroupLeader = true
        WowStub.SetRaid({}) -- deterministic "not grouped" baseline
        WowStub.realm = "Whitemane"
        WowStub.SetUnit("player", { name = "Raider1", realm = "Whitemane", class = "WARRIOR",
            guid = "Player-1-PUGAUTO1" })
        WowStub.lootItems = {}
        WowStub.lootedSlots = {}
        WowStub.lootRolls = {}
        WowStub.rollsSubmitted = {}
        WowStub.lootMethod = nil
        WowStub.items = {}
    end

    local function grouped()
        WowStub.SetRaid({
            { name = "Raider1", realm = "Whitemane", class = "WARRIOR", guid = "Player-1-PUGAUTO1" },
            { name = "Raider2", realm = "Whitemane", class = "PRIEST", guid = "Player-1-PUGAUTO2" },
        })
    end

    local function setItem(id, overrides)
        overrides = overrides or {}
        WowStub.items[id] = { itemId = id, name = overrides.name or ("Item " .. id), link = "item:" .. id,
            quality = overrides.quality, equipLoc = overrides.equipLoc, bindType = overrides.bindType or 0 }
    end

    local function lastChatLine()
        return WowStub.chatLog[#WowStub.chatLog]
    end

    --------------------------------------------------------------------
    -- Automatic safe looting
    --------------------------------------------------------------------

    h.test("ProcessLoot: no active run (nothing started) never loots anything", function()
        reset()
        grouped()
        WowStub.lootItems = { { link = "item:1", slotType = "money" } }
        h.assertEq(PugAuto.ProcessLoot(), 0, "no run means no action")
        h.assertEq(#WowStub.lootedSlots, 0, "nothing looted")
    end)

    h.test("ProcessLoot: not grouped never loots, even with a run and autoLoot on", function()
        reset()
        grouped()
        start({ autoLoot = true, rolls = {} })
        WowStub.SetRaid({})
        WowStub.lootItems = { { link = "item:1", slotType = "money" } }
        h.assertEq(PugAuto.ProcessLoot(), 0, "scoped to actually being in a group")
    end)

    h.test("ProcessLoot: run.autoLoot false never loots", function()
        reset()
        grouped()
        start({ autoLoot = false, rolls = {} })
        WowStub.lootItems = { { link = "item:1", slotType = "money" } }
        h.assertEq(PugAuto.ProcessLoot(), 0, "opt-in: off means manual")
    end)

    h.test("ProcessLoot: never touches any slot under Master Loot", function()
        reset()
        grouped()
        WowStub.lootMethod = "master"
        start({ autoLoot = true, rolls = {} })
        setItem(1, { quality = 0, equipLoc = "" })
        WowStub.lootItems = { { link = "item:1", slotType = "money" }, { link = "item:2", slotType = "item" } }
        h.assertEq(PugAuto.ProcessLoot(), 0, "master loot awards are never ours to take")
        h.assertEq(#WowStub.lootedSlots, 0, "nothing looted")
    end)

    h.test("Forever's numeric master loot and binding restrictions override auto loot", function()
        reset()
        grouped()
        start({ autoLoot = true, rolls = {} })
        setItem(101, { quality = 1, equipLoc = "", bindType = 1 })
        setItem(102, { quality = 4, equipLoc = "", bindType = 0 })
        WowStub.lootItems = { { link = "item:101" }, { link = "item:102" }, { slotType = "money" } }
        WowStub.lootMethod = 2
        SideQuest.Fire("LOOT_OPENED")
        h.assertEq(#WowStub.lootedSlots, 0)
        WowStub.lootMethod = 3
        SideQuest.Fire("LOOT_OPENED")
        h.assertEq(#WowStub.lootedSlots, 1)
        h.assertEq(WowStub.lootedSlots[1], 3)
    end)

    h.test("ProcessLoot: money and currency slots are always auto-looted", function()
        reset()
        grouped()
        start({ autoLoot = true, rolls = {} })
        WowStub.lootItems = { { link = "item:1", slotType = "money" }, { link = "item:2", slotType = "currency" } }
        h.assertEq(PugAuto.ProcessLoot(), 2, "both slots are safe")
        h.assertEq(#WowStub.lootedSlots, 2, "both slots looted")
    end)

    h.test("ProcessLoot: a poor/common non-equip item is looted; a same-quality gear item is not", function()
        reset()
        grouped()
        setItem(100, { quality = 1, equipLoc = "" }) -- common trade-good style mat
        setItem(200, { quality = 1, equipLoc = "INVTYPE_CHEST" }) -- common-quality gear
        WowStub.lootItems = { { link = "item:100", slotType = "item" }, { link = "item:200", slotType = "item" } }
        start({ autoLoot = true, rolls = {} })
        h.assertEq(PugAuto.ProcessLoot(), 1, "only the non-equip mat qualifies")
        h.assertEq(#WowStub.lootedSlots, 1, "only one slot looted")
        h.assertEq(WowStub.lootedSlots[1], 1, "the mat's own slot (1), not the gear's (2)")
    end)

    h.test("ProcessLoot: an uncommon-or-better item is never auto-looted, even unequippable", function()
        reset()
        grouped()
        setItem(300, { quality = 2, equipLoc = "" })
        WowStub.lootItems = { { link = "item:300", slotType = "item" } }
        start({ autoLoot = true, rolls = {} })
        h.assertEq(PugAuto.ProcessLoot(), 0, "never above poor/common")
    end)

    h.test("ProcessLoot: an item the client hasn't cached yet is left for a manual pass", function()
        reset()
        grouped()
        WowStub.lootItems = { { link = "item:999", slotType = "item" } } -- no WowStub.items[999] set
        start({ autoLoot = true, rolls = {} })
        h.assertEq(PugAuto.ProcessLoot(), 0, "unknown quality/bind status is never assumed safe")
    end)

    h.test("ProcessLoot: no re-entrancy -- a nested call mid-loop does nothing", function()
        reset()
        grouped()
        setItem(400, { quality = 0, equipLoc = "" })
        WowStub.lootItems = { { link = "item:400", slotType = "item" } }
        start({ autoLoot = true, rolls = {} })

        local nestedResult = "not called"
        local realLootSlot = LootSlot
        LootSlot = function(slot)
            nestedResult = PugAuto.ProcessLoot()
            realLootSlot(slot)
        end
        local outerResult = PugAuto.ProcessLoot()
        LootSlot = realLootSlot

        h.assertEq(nestedResult, 0, "a call while one is already running is a no-op")
        h.assertEq(outerResult, 1, "the outer call still loots the one safe slot")
    end)

    --------------------------------------------------------------------
    -- Group loot roll choices
    --------------------------------------------------------------------

    h.test("HandleLootRoll: no active run never rolls", function()
        reset() -- not grouped, no run
        WowStub.lootRolls[1] = { link = "item:500", name = "Demo Item", quality = 1, bindOnPickUp = false,
            canNeed = true, canGreed = true }
        PugAuto.HandleLootRoll(1)
        h.assertEq(#WowStub.rollsSubmitted, 0, "nothing rolled without an active run")
    end)

    h.test("HandleLootRoll: nil (ask) choice leaves the roll for a manual response", function()
        reset()
        grouped()
        setItem(500)
        WowStub.lootRolls[1] = { link = "item:500", name = "Demo Item", quality = 1, bindOnPickUp = false,
            canNeed = true, canGreed = true }
        start({ autoLoot = false, rolls = {} }) -- no entry for 500: ask
        PugAuto.HandleLootRoll(1)
        h.assertEq(#WowStub.rollsSubmitted, 0, "ask means hands off")
    end)

    h.test("HandleLootRoll: pass is always rolled", function()
        reset()
        grouped()
        WowStub.lootRolls[1] = { link = "item:501", name = "Junk", quality = 4, bindOnPickUp = true,
            canNeed = false, canGreed = false }
        start({ rolls = { [501] = "pass" } })
        PugAuto.HandleLootRoll(1)
        h.assertEq(#WowStub.rollsSubmitted, 1, "pass rolled")
        h.assertEq(WowStub.rollsSubmitted[1].rollType, 0, "pass is roll type 0")
    end)

    h.test("HandleLootRoll: need is rolled when available and not bind-on-pickup", function()
        reset()
        grouped()
        WowStub.lootRolls[1] = { link = "item:502", name = "Trinket", quality = 3, bindOnPickUp = false,
            canNeed = true, canGreed = true }
        start({ rolls = { [502] = "need" } })
        PugAuto.HandleLootRoll(1)
        h.assertEq(#WowStub.rollsSubmitted, 1, "need rolled")
        h.assertEq(WowStub.rollsSubmitted[1].rollType, 1, "need is roll type 1")
    end)

    h.test("HandleLootRoll: greed is rolled when available and not bind-on-pickup", function()
        reset()
        grouped()
        WowStub.lootRolls[1] = { link = "item:503", name = "Offspec Mail", quality = 3, bindOnPickUp = false,
            canNeed = false, canGreed = true }
        start({ rolls = { [503] = "greed" } })
        PugAuto.HandleLootRoll(1)
        h.assertEq(#WowStub.rollsSubmitted, 1, "greed rolled")
        h.assertEq(WowStub.rollsSubmitted[1].rollType, 2, "greed is roll type 2")
    end)

    h.test("HandleLootRoll: need is never rolled when unavailable -- blocked with a manual fallback message", function()
        reset()
        grouped()
        WowStub.lootRolls[1] = { link = "item:504", name = "Caster Ring", quality = 3, bindOnPickUp = false,
            canNeed = false, canGreed = true }
        start({ rolls = { [504] = "need" } })
        PugAuto.HandleLootRoll(1)
        h.assertEq(#WowStub.rollsSubmitted, 0, "never rolls what isn't eligible")
        h.assertTrue(lastChatLine():find("Caster Ring") ~= nil and lastChatLine():find("manually") ~= nil,
            "manual fallback message printed")
    end)

    h.test("HandleLootRoll: greed is never rolled when unavailable -- blocked with a manual fallback message", function()
        reset()
        grouped()
        WowStub.lootRolls[1] = { link = "item:505", name = "Plate Boots", quality = 3, bindOnPickUp = false,
            canNeed = true, canGreed = false }
        start({ rolls = { [505] = "greed" } })
        PugAuto.HandleLootRoll(1)
        h.assertEq(#WowStub.rollsSubmitted, 0, "never rolls what isn't eligible")
        h.assertTrue(lastChatLine():find("Plate Boots") ~= nil, "manual fallback message names the item")
    end)

    h.test("HandleLootRoll: a bind-on-pickup item is never rolled Need/Greed, even if eligible -- never auto-confirmed",
        function()
        reset()
        grouped()
        WowStub.lootRolls[1] = { link = "item:506", name = "Epic Sword", quality = 4, bindOnPickUp = true,
            canNeed = true, canGreed = true }
        start({ rolls = { [506] = "need" } })
        PugAuto.HandleLootRoll(1)
        h.assertEq(#WowStub.rollsSubmitted, 0, "never rolls a BoP item for the player")
        h.assertTrue(lastChatLine():find("never auto%-confirmed") ~= nil, "message makes clear it's never auto-confirmed")
    end)

    h.test("HandleLootRoll: no duplicate/re-entrant action -- the same rollID is never acted on twice", function()
        reset()
        grouped()
        WowStub.lootRolls[1] = { link = "item:507", name = "Cloth Robe", quality = 2, bindOnPickUp = false,
            canNeed = true, canGreed = true }
        start({ rolls = { [507] = "need" } })
        PugAuto.HandleLootRoll(1)
        PugAuto.HandleLootRoll(1) -- a repeated START_LOOT_ROLL for the same roll
        h.assertEq(#WowStub.rollsSubmitted, 1, "acted on exactly once")
    end)

    h.test("HandleLootRoll: an item not yet resolved is retried, not skipped forever", function()
        reset()
        grouped()
        WowStub.lootRolls[1] = { link = "item:508", name = nil, quality = nil, bindOnPickUp = nil }
        start({ rolls = { [508] = "pass" } })
        local resolvedNow = PugAuto.HandleLootRoll(1)
        h.assertTrue(not resolvedNow, "not resolved yet: reports it should be retried")
        h.assertEq(#WowStub.rollsSubmitted, 0, "nothing rolled while unresolved")

        WowStub.lootRolls[1].name = "Cloth Robe"
        local resolvedLater = PugAuto.HandleLootRoll(1)
        h.assertTrue(resolvedLater, "resolved now")
        h.assertEq(#WowStub.rollsSubmitted, 1, "rolled once the item resolved")
    end)

    h.test("HandleLootRoll: an unrecognized saved roll value is left for a manual response", function()
        reset()
        grouped()
        WowStub.lootRolls[1] = { link = "item:509", name = "Mystery Item", quality = 2, bindOnPickUp = false,
            canNeed = true, canGreed = true }
        start({ rolls = { [509] = "disenchant" } }) -- not one of ask/pass/greed/need
        PugAuto.HandleLootRoll(1)
        h.assertEq(#WowStub.rollsSubmitted, 0, "never guesses an unrecognized choice")
    end)
end
