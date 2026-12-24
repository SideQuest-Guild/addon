-- tests/test_pug_priority.lua
-- PUG roll mode priority import (PugPriority.lua): format auto-detection
-- (That's My BIS JSON, DFT, CSV fallback), priority-before-wishlist/rank
-- ordering, and malformed/empty/oversized input rejection.

return function(h)
    local PugPriority = SideQuest.PugPriority

    h.test("nil/empty/whitespace-only input is rejected with a reason, not an error", function()
        local result, reason = PugPriority.Import(nil)
        h.assertEq(result, nil, "nil input yields nil")
        h.assertTrue(type(reason) == "string" and reason ~= "", "a reason is given")

        result, reason = PugPriority.Import("   \n\t  ")
        h.assertEq(result, nil, "whitespace-only input yields nil")
        h.assertTrue(type(reason) == "string" and reason ~= "", "a reason is given")
    end)

    h.test("oversized input is rejected without attempting to parse it", function()
        local huge = string.rep("x", PugPriority.MAX_INPUT_LEN + 1)
        local result, reason = PugPriority.Import(huge)
        h.assertEq(result, nil, "too-large input rejected")
        h.assertTrue(reason:find("large") ~= nil, "reason mentions size")
    end)

    h.test("That's My BIS JSON export: type 1 is priority, missing/other type is wishlist", function()
        local payload = SideQuestJSON.encode({
            wishlists = {
                ["49623"] = {
                    "Jaina-Area52|1|1|0", -- explicit priority
                    "Thrall-Area52|2|1|0", -- explicit priority, worse rank
                    "Arthas-Area52|1", -- no type field -> wishlist
                },
            },
        })
        local result = PugPriority.Import(payload)
        h.assertTrue(result ~= nil, "parses cleanly")
        local entries = result[49623]
        h.assertEq(#entries, 3, "three entries")
        h.assertEq(entries[1].character, "Jaina-Area52", "best priority first")
        h.assertEq(entries[1].kind, "priority", "priority kind")
        h.assertEq(entries[1].rank, 1, "rank decoded")
        h.assertEq(entries[2].character, "Thrall-Area52", "worse-ranked priority second")
        h.assertEq(entries[3].character, "Arthas-Area52", "wishlist entry last despite rank 1")
        h.assertEq(entries[3].kind, "wishlist", "wishlist kind")
    end)

    h.test("That's My BIS JSON export: malformed/non-wishlist JSON is rejected with a reason", function()
        local result, reason = PugPriority.Import(SideQuestJSON.encode({ foo = "bar" }))
        h.assertEq(result, nil, "no wishlists field rejected")
        h.assertTrue(reason:find("That's My BIS") ~= nil, "reason names the expected format")

        result, reason = PugPriority.Import("{not valid json")
        h.assertEq(result, nil, "invalid json rejected")
        h.assertTrue(type(reason) == "string" and reason ~= "", "a reason is given")
    end)

    h.test("DFT export: multiple quoted items, Free Roll rows skipped, all rows are priority kind", function()
        local text = table.concat({
            "\"49623^Dreambinder, Loom of the Great Cosmic Weaver^Epic",
            "|cFF1EFF00Jaina-Area52|r: 3",
            "|cFFFFFFFFBystander-Area52|r: :Free Roll",
            "||cFF1EFF00Thrall-Area52||r: :|1",
            "\";\"50000^Some Other Item^Rare",
            "|cFF1EFF00Arthas-Area52|r: 2",
            "\"",
        }, "\n")

        local result = PugPriority.Import(text)
        h.assertTrue(result ~= nil, "parses cleanly")
        local item1 = result[49623]
        h.assertEq(#item1, 2, "Free Roll row skipped, two real entries")
        h.assertEq(item1[1].character, "Thrall-Area52", "lower rank (1) wins the item")
        h.assertEq(item1[1].kind, "priority", "DFT rows are priority kind")
        h.assertEq(item1[2].character, "Jaina-Area52", "worse rank second")
        h.assertEq(result[50000][1].character, "Arthas-Area52", "second item parsed")
    end)

    h.test("DFT export: a sheet with only Free Roll rows is rejected with a reason", function()
        local text = "\"49623^Some Item^Epic\n|cFF1EFF00Someone-Area52|r: :Free Roll\n\""
        local result, reason = PugPriority.Import(text)
        h.assertEq(result, nil, "nothing to import")
        h.assertTrue(type(reason) == "string" and reason ~= "", "a reason is given")
    end)

    h.test("CSV fallback: header row skipped, kind column optional (defaults priority), comments/blank lines ignored", function()
        local text = table.concat({
            "itemid,character,rank,kind",
            "",
            "# a comment line",
            "49623,Thrall-Area52,1,priority",
            "49623,Jaina-Area52,2",
            "50000,Arthas-Area52,1,wishlist",
        }, "\n")

        local result = PugPriority.Import(text)
        h.assertTrue(result ~= nil, "parses cleanly")
        local item1 = result[49623]
        h.assertEq(#item1, 2, "two rows for item 49623")
        h.assertEq(item1[1].character, "Thrall-Area52", "rank 1 first")
        h.assertEq(item1[2].kind, "priority", "kind defaults to priority when column omitted")
        h.assertEq(result[50000][1].kind, "wishlist", "kind column honored")
    end)

    h.test("CSV fallback: rows missing a required field are skipped individually, not fatal", function()
        local text = table.concat({
            "49623,Thrall-Area52,1",
            "49623,NoRankHere",
            "notanumber,Someone,1",
            "50000,,1",
        }, "\n")
        local result = PugPriority.Import(text)
        h.assertTrue(result ~= nil, "the one valid row still imports")
        h.assertEq(#result[49623], 1, "only the valid row for item 49623")
        h.assertEq(result[50000], nil, "a row with no character name never creates the item")
    end)

    h.test("CSV fallback: entirely invalid data is rejected with a reason", function()
        local result, reason = PugPriority.Import("just some pasted garbage\nnot a csv at all")
        h.assertEq(result, nil, "nothing valid found")
        h.assertTrue(type(reason) == "string" and reason ~= "", "a reason is given")
    end)

    h.test("priority-before-wishlist ordering holds across mixed kinds and ranks for the same item", function()
        local text = table.concat({
            "77777,Z-Area52,5,wishlist",
            "77777,A-Area52,1,wishlist",
            "77777,M-Area52,2,priority",
            "77777,B-Area52,1,priority",
        }, "\n")
        local result = PugPriority.Import(text)
        local entries = result[77777]
        h.assertEq(entries[1].character, "B-Area52", "priority rank 1 first")
        h.assertEq(entries[2].character, "M-Area52", "priority rank 2 second")
        h.assertEq(entries[3].character, "A-Area52", "wishlist rank 1 third (after all priorities)")
        h.assertEq(entries[4].character, "Z-Area52", "wishlist rank 5 last")
    end)
end
