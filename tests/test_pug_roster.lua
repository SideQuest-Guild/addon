return function(h)
    local R = SideQuest.PugRoster
    local function check(member, id, slot)
        return R.Check(member, R.Eligibility(id, slot, { member }))
    end

    -- Every test here assumes a Forever client (no realms, "First Surname" /
    -- "First-Surname" identity -- the whole point of R.Resolve) with nobody
    -- grouped yet, so a leftover raidCount/forever flag from another test
    -- file never leaks in.
    local function reset()
        h.resetAddon()
        WowStub.SetForever(true)
        WowStub.raidCount = 0
        WowStub.inRaid = false
        WowStub.inspectRequests = {}
        WowStub.talents = {}
        WowStub.selfConfigId = nil
        WowStub.hasInspectData = false
        WowStub.lootMethod = nil
        WowStub.masterLootIndex = nil
        WowStub.masterRaidIndex = nil
        SideQuest.Fire("SQ_PUG_CHANGED")
        WowStub.masterLootCandidates = nil
        WowStub.lootItems = {}
    end

    local function setPlayer()
        WowStub.SetUnit("player", { name = "Legs", realm = "Behindhead", class = "PALADIN", guid = "Player-1-PUG0001" })
    end

    -- others: array of { name, realm, class, guid, connected } for party2..partyN;
    -- the player (already set via setPlayer) fills the party's own "player" slot.
    local function setParty(others)
        WowStub.raidCount = 1 + #others
        for i, data in ipairs(others) do
            WowStub.SetUnit("party" .. i, data)
        end
    end

    --------------------------------------------------------------------------
    -- Members
    --------------------------------------------------------------------------

    h.test("pug roster: solo (no group) has nobody to PUG-loot", function()
        reset()
        setPlayer()
        h.assertEq(#R.Members(), 0, "empty while solo")
    end)

    h.test("pug roster: a party lists class, unit and online for each real member", function()
        reset()
        setPlayer()
        setParty({ { name = "Conjured", realm = "Divorce", class = "MAGE", guid = "Player-1-PUG0002", connected = false } })
        local members = R.Members()
        h.assertEq(#members, 2, "both party members listed")
        h.assertEq(members[1].character, "Legs-Behindhead", "player's own canonical name")
        h.assertEq(members[1].unit, "player", "player's own unit token")
        h.assertEq(members[1].class, "PALADIN", "player's class")
        h.assertEq(members[1].online, true, "player is online")
        h.assertEq(members[2].character, "Conjured-Divorce", "partner's canonical name")
        h.assertEq(members[2].unit, "party1", "partner's unit token")
        h.assertEq(members[2].class, "MAGE", "partner's class")
        h.assertEq(members[2].online, false, "disconnected partner reads offline")
    end)

    h.test("pug roster: a secret member name is skipped instead of landing in the list unresolved", function()
        reset()
        setPlayer()
        setParty({ { name = WowStub.SECRET, realm = "X", class = "ROGUE", guid = "Player-1-PUG0003" } })
        local members = R.Members()
        h.assertEq(#members, 1, "the secret-named member is skipped")
        h.assertEq(members[1].character, "Legs-Behindhead", "the readable member still comes through")
    end)

    --------------------------------------------------------------------------
    -- Resolve: Forever full-name forms plus unique first name
    --------------------------------------------------------------------------

    local function resolveRoster()
        return {
            { character = "Legs-Behindhead" },
            { character = "Conjured-Divorce" },
            { character = "Legs-Shorter" }, -- a second "Legs" to test ambiguity
        }
    end

    h.test("resolve: hyphenated full name matches exactly", function()
        h.assertEq(R.Resolve(resolveRoster(), "Conjured-Divorce").character, "Conjured-Divorce", "hyphen form")
    end)

    h.test("resolve: space-separated full name matches the same way (Forever's native form)", function()
        h.assertEq(R.Resolve(resolveRoster(), "Conjured Divorce").character, "Conjured-Divorce", "space form")
    end)

    h.test("resolve: case-insensitive and trims surrounding whitespace", function()
        h.assertEq(R.Resolve(resolveRoster(), "  conjured divorce  ").character, "Conjured-Divorce", "trimmed + case-insensitive")
    end)

    h.test("resolve: a unique first name resolves to its one member", function()
        h.assertEq(R.Resolve(resolveRoster(), "Conjured").character, "Conjured-Divorce", "only one Conjured")
    end)

    h.test("resolve: an ambiguous first name never guesses", function()
        h.assertEq(R.Resolve(resolveRoster(), "Legs"), nil, "two Legses -- unresolved")
    end)

    h.test("resolve: a full name nobody has is unmatched, not a first-name fallback", function()
        h.assertEq(R.Resolve(resolveRoster(), "Legs-Nobody"), nil, "no such full name")
    end)

    h.test("resolve: empty input is unmatched", function()
        h.assertEq(R.Resolve(resolveRoster(), "   "), nil, "blank name")
    end)

    --------------------------------------------------------------------------
    -- Check: online, armor/weapon proficiency, master-loot candidacy
    --------------------------------------------------------------------------

    local CLOTH_ROBE = 101
    local SHIELD = 102
    local AXE_2H = 103
    local RING = 104

    local function setupItems()
        WowStub.items = {
            [CLOTH_ROBE] = { classID = 4, subclassID = 1, name = "Robe" },
            [SHIELD] = { classID = 4, subclassID = 6, name = "Shield" },
            [AXE_2H] = { classID = 2, subclassID = 1, name = "2H Axe" },
            [RING] = { classID = 4, subclassID = 0, name = "Ring" },
        }
    end

    h.test("check: offline member is ineligible regardless of gear", function()
        reset()
        setupItems()
        local member = { character = "Off-Line", unit = "party1", class = "WARRIOR", online = false }
        h.assertEq(check(member, CLOTH_ROBE), "offline", "offline reason")
    end)

    h.test("check: lower armor proficiency is allowed; higher armor is not", function()
        reset()
        setupItems()
        local warrior = { character = "War-Rior", unit = "party1", class = "WARRIOR", online = true }
        h.assertEq(check(warrior, CLOTH_ROBE), nil, "warrior can wear cloth")
        local mage = { character = "Mag-E", unit = "party2", class = "MAGE", online = true }
        h.assertEq(check(mage, CLOTH_ROBE), nil, "mage is eligible for cloth")
        WowStub.items[105] = { classID = 4, subclassID = 4 }
        h.assertEq(check(mage, 105), "wrong armor type")
    end)

    h.test("check: shield proficiency rejects a non-shield class", function()
        reset()
        setupItems()
        local mage = { character = "Mag-E", unit = "party2", class = "MAGE", online = true }
        h.assertEq(check(mage, SHIELD), "no shield proficiency", "mage can't equip a shield")
        local paladin = { character = "Pal-Adin", unit = "party3", class = "PALADIN", online = true }
        h.assertEq(check(paladin, SHIELD), nil, "paladin is eligible for a shield")
    end)

    h.test("check: weapon-type proficiency rejects an unusable weapon", function()
        reset()
        setupItems()
        local priest = { character = "Pri-Est", unit = "party1", class = "PRIEST", online = true }
        h.assertEq(check(priest, AXE_2H), "wrong weapon type", "priest can't use a 2H axe")
        local warrior = { character = "War-Rior", unit = "party2", class = "WARRIOR", online = true }
        h.assertEq(check(warrior, AXE_2H), nil, "warrior is eligible for a 2H axe")
    end)

    h.test("check: a miscellaneous slot (ring) carries no armor-type restriction", function()
        reset()
        setupItems()
        local mage = { character = "Mag-E", unit = "party2", class = "MAGE", online = true }
        h.assertEq(check(mage, RING), nil, "no restriction on a ring")
    end)

    h.test("check: outside master loot, eligibility never needs/returns a candidate index", function()
        reset()
        setupItems()
        WowStub.lootMethod = "group"
        local warrior = { character = "War-Rior", unit = "party1", class = "WARRIOR", online = true }
        local reason, candidateIndex = check(warrior, AXE_2H)
        h.assertEq(reason, nil, "eligible")
        h.assertEq(candidateIndex, nil, "no candidate index outside master loot")
    end)

    h.test("check: master-looting, an eligible member in the real candidate list gets its index", function()
        reset()
        setupItems()
        WowStub.lootMethod = "master"
        WowStub.masterLootIndex = 0
        WowStub.masterLootCandidates = { "Legs Behindhead", "War Rior" }
        local warrior = { character = "War-Rior", unit = "party1", class = "WARRIOR", online = true }
        WowStub.lootItems = { {}, { link = "item:" .. AXE_2H } }
        local reason, candidateIndex = check(warrior, AXE_2H, 2)
        h.assertEq(reason, nil, "eligible")
        h.assertEq(candidateIndex, 2, "candidate index matches GetMasterLootCandidate's own order")
    end)

    h.test("check: master-looting, a member missing from the real candidate list is rejected", function()
        reset()
        setupItems()
        WowStub.lootMethod = "master"
        WowStub.masterLootIndex = 0
        WowStub.masterLootCandidates = { "Legs Behindhead" }
        local warrior = { character = "War-Rior", unit = "party1", class = "WARRIOR", online = true }
        WowStub.lootItems = { { link = "item:" .. AXE_2H } }
        h.assertEq(check(warrior, AXE_2H, 1), "not a loot candidate", "not in the server's own candidate list")
    end)

    h.test("check: master-looting, a stale slot holding a different item is rejected", function()
        reset()
        setupItems()
        WowStub.lootMethod = "master"
        WowStub.masterLootIndex = 0
        WowStub.masterLootCandidates = { "War Rior" }
        WowStub.lootItems = { { link = "item:" .. RING } }
        local warrior = { character = "War-Rior", unit = "party1", class = "WARRIOR", online = true }
        h.assertEq(check(warrior, AXE_2H, 1), "loot slot mismatch", "slot 1 actually holds the ring, not the axe")
    end)

    --------------------------------------------------------------------------
    -- Scan: self spec resolves directly; a party member's spec only ever
    -- comes from a real, matching INSPECT_READY answer.
    --------------------------------------------------------------------------

    h.test("scan: the local player's own spec resolves immediately from its own active trait config", function()
        reset()
        setPlayer()
        WowStub.selfConfigId = 1
        WowStub.talents[1] = { points = { 0, 3, 0 } } -- paladin: holy, protection, retribution -- protection wins
        local fired
        SideQuest.On("SQ_PUG_SPEC", function(character, spec) fired = { character, spec } end)
        R.Scan()
        h.assertEq(fired[1], "Legs-Behindhead", "fired for the player's own character")
        h.assertEq(fired[2], "Protection", "highest-spent tree (3) is Protection")
    end)

    h.test("scan: a party member's spec resolves only once a real inspect answers for them", function()
        reset()
        setPlayer()
        setParty({ { name = "Conjured", realm = "Divorce", class = "MAGE", guid = "Player-1-PUG0002" } })

        R.Scan()
        h.assertEq(#WowStub.inspectRequests, 1, "asks to inspect the one other member")
        h.assertEq(WowStub.inspectRequests[1], "party1", "asks about the mage, not the player")

        R.Scan()
        h.assertEq(#WowStub.inspectRequests, 1, "a second scan doesn't re-ask while the first is still pending")

        local fired
        SideQuest.On("SQ_PUG_SPEC", function(character, spec) fired = { character, spec } end)

        -- An unrelated INSPECT_READY (someone else's GUID) must not be mistaken for our answer.
        WowStub.hasInspectData = true
        WowStub.FireEvent("INSPECT_READY", "Someone-Elses-Guid")
        h.assertEq(fired, nil, "a foreign GUID's answer is never stolen")

        -- Our own answer: config -1 (Constants.TraitConsts.INSPECT_TRAIT_CONFIG_ID) now holds the mage's talents.
        WowStub.talents[-1] = { points = { 0, 8, 2 } } -- mage: arcane, fire, frost -- fire wins
        WowStub.FireEvent("INSPECT_READY", "Player-1-PUG0002")
        h.assertEq(fired[1], "Conjured-Divorce", "resolved the mage's character")
        h.assertEq(fired[2], "Fire", "highest-spent tree (8) is Fire")
    end)
end
