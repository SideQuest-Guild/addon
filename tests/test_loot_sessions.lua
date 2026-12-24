-- tests/test_loot_sessions.lua
-- Loot bidding sessions (Loot.lua/Comm.lua): authority (local officer-only
-- management; remote open/close verified via roster officer rank or real
-- raid leader/assistant units), channel-scoped transport, replay/bounds
-- rejection, abandoned-bid recovery that never disturbs a live review/vote
-- phase, response timeouts that never wipe the bid itself, note
-- sanitization, input-size limits, and failed-send handling.

return function(h)
    local Loot = SideQuest.Loot

    -- resetAddon (tests/run_tests.lua) predates the loot queue and doesn't
    -- know to clear it; clear it here so no test leaks queued bids into
    -- the next one.
    local function resetLootSession()
        h.resetAddon()
        Loot.queue = {}
        Loot.ResetReplayGuard()
        SideQuest.Fire("LOOT_CLOSED") -- also clears the private "already queued this window" latch
    end

    local function asOfficer(name)
        resetLootSession()
        WowStub.realm = "Whitemane"
        WowStub.isOfficer = true
        WowStub.SetUnit("player", { name = name or "Officer1", realm = "Whitemane", class = "PRIEST",
            guid = "Player-1-LOOTSESS1" })
    end

    local function asRaider(name, guidTail)
        resetLootSession()
        WowStub.realm = "Whitemane"
        WowStub.isOfficer = false
        WowStub.SetUnit("player", { name = name or "Raider1", realm = "Whitemane", class = "WARRIOR",
            guid = "Player-1-" .. (guidTail or "RAIDER01") })
    end

    local function bareBid(overrides)
        local bid = { id = "bid-1", itemLink = "item:1:Demo", owner = "Officer1-Whitemane",
            startedAt = WowStub.time, timeout = 30, responses = {}, details = {}, votes = {} }
        for k, v in pairs(overrides or {}) do
            bid[k] = v
        end
        return bid
    end

    -- plain substring search: bid.id ("...-<servertime>-<seq>") contains
    -- "-", a Lua pattern special character, so a literal/plain find is the
    -- only correct way to look for it inside a captured addon message.
    local function sawMessage(substring, channel)
        for _, m in ipairs(WowStub.addonMessages) do
            if (not channel or m.channel == channel) and m.message:find(substring, 1, true) then
                return true
            end
        end
        return false
    end

    --------------------------------------------------------------------
    -- Local authority: officer-only (the loot Console itself is officer-
    -- gated, so raid leadership alone never grants local management --
    -- only remote open/close verification falls back to it, see below).
    -- CanManage/CanVote are pure reads: calling them never mutates
    -- Loot.activeBid.
    --------------------------------------------------------------------

    h.test("CanManage: false for a non-officer, even as the actual raid leader", function()
        asRaider()
        WowStub.SetRaid({ { name = "Raider1", realm = "Whitemane", class = "WARRIOR", guid = "Player-1-RAIDER01",
            leader = true } })
        h.assertTrue(not Loot.CanManage(), "raid leadership alone is not management authority")
    end)

    h.test("CanManage: true for a configured officer with no active bid", function()
        asOfficer()
        h.assertTrue(Loot.CanManage(), "officer may open with nothing active")
    end)

    h.test("CanManage: false for an officer who does not own the active, still-live bid", function()
        asOfficer()
        Loot.OpenBid("item:1:Demo Item")
        Loot.activeBid.owner = "SomeoneElse-Whitemane" -- a different officer's still-live session
        h.assertTrue(not Loot.CanManage(), "can't manage another officer's in-progress bid")
    end)

    h.test("CanManage: true again once the bid they opened is the active one", function()
        asOfficer()
        local bid = Loot.OpenBid("item:1:Demo Item")
        h.assertEq(bid.owner, SideQuest.NormalizeUnit("player"), "owner stamped from the opener's own identity")
        h.assertTrue(Loot.CanManage(), "still owns their own active bid")
    end)

    h.test("CanManage/CanVote are pure reads: repeated calls never clear a merely past-window bid", function()
        asOfficer()
        local bid = Loot.OpenBid("item:1:Demo Item", 5)
        bid.responses["Tank-Whitemane"] = "ms"
        WowStub.Advance(10) -- well past the 5s response window, but nowhere near abandoned
        for _ = 1, 5 do
            Loot.CanManage()
            Loot.CanVote()
        end
        h.assertTrue(Loot.activeBid ~= nil, "the bid survives being read repeatedly")
        h.assertEq(Loot.activeBid.responses["Tank-Whitemane"], "ms", "its responses are untouched")
    end)

    h.test("CanManage: true for a foreign bid once its owner has left the raid -- departure recovery", function()
        asOfficer()
        WowStub.SetRaid({ { name = "Officer1", realm = "Whitemane", class = "PRIEST", guid = "Player-1-LOOTSESS1" } })
        Loot.OpenBid("item:1:Demo Item")
        Loot.activeBid.owner = "Departed-Whitemane" -- not in the (populated) raid roster at all
        h.assertTrue(Loot.CanManage(), "the owner is no longer grouped with us: treated as abandoned")
        h.assertTrue(Loot.activeBid ~= nil, "CanManage is a pure read -- it did not clear the bid itself")
    end)

    h.test("CanManage: true for a foreign bid once its grace period has elapsed, false well before it", function()
        asOfficer()
        local bid = Loot.OpenBid("item:1:Demo Item", 30)
        bid.owner = "SomeoneElse-Whitemane"
        WowStub.Advance(60) -- well past the 30s window, nowhere near the 5-minute abandonment grace
        h.assertTrue(not Loot.CanManage(), "merely past the response window is not abandoned")
        WowStub.Advance(300) -- now well past window + grace
        h.assertTrue(Loot.CanManage(), "abandoned after the grace period: may be taken over")
    end)

    h.test("CanVote: officer-only, and only while a bid is active -- regardless of its response window", function()
        asOfficer()
        h.assertTrue(not Loot.CanVote(), "no bid yet")
        Loot.OpenBid("item:1:Demo Item", 5)
        h.assertTrue(Loot.CanVote(), "officer with an active bid may vote")
        WowStub.Advance(10) -- the response window has closed; this is exactly the review/vote phase
        h.assertTrue(Loot.CanVote(), "voting is the post-response phase: never gated by the response window")

        asRaider()
        WowStub.SetRaid({ { name = "Raider1", realm = "Whitemane", class = "WARRIOR", guid = "Player-1-RAIDER01",
            leader = true } })
        Loot.activeBid = bareBid()
        h.assertTrue(not Loot.CanVote(), "raid leader without officer rank may not cast the advisory vote")
    end)

    --------------------------------------------------------------------
    -- Remote open/close authority: verified guild-officer rank per our
    -- roster sweep, OR the real raid leader/assistant -- never a claim
    -- embedded in the message.
    --------------------------------------------------------------------

    h.test("remote BID_OPEN accepted from a sender verified as a guild officer via roster ranks", function()
        asRaider()
        SideQuestDB.roster = {
            members = { { character = "RemoteOfficer-Whitemane", rank_index = 1 } },
            ranks = { { index = 0, name = "Guild Master", officer = true }, { index = 1, name = "Officer", officer = true } },
        }
        WowStub.DeliverAddonMessage("RemoteOfficer-Whitemane",
            "BID_OPEN|open-1|" .. WowStub.time .. "|30|item:1:Demo Trinket", "RAID")
        h.assertTrue(Loot.activeBid ~= nil, "accepted: sender is a verified officer per the roster")
        h.assertEq(Loot.activeBid.owner, "RemoteOfficer-Whitemane", "owner is the real sender")
    end)

    h.test("remote BID_OPEN accepted from the real raid leader even with no officer rank on record", function()
        asRaider()
        WowStub.SetRaid({ { name = "Leader", realm = "Whitemane", class = "WARRIOR", guid = "Player-1-LEADER01",
            leader = true } })
        WowStub.DeliverAddonMessage("Leader-Whitemane",
            "BID_OPEN|open-1|" .. WowStub.time .. "|30|item:1:Demo Trinket", "RAID")
        h.assertTrue(Loot.activeBid ~= nil, "accepted: sender is the real raid leader")
    end)

    h.test("remote BID_OPEN accepted from a raid assistant", function()
        asRaider()
        WowStub.SetRaid({ { name = "Assist", realm = "Whitemane", class = "PALADIN", guid = "Player-1-ASSIST01",
            assistant = true } })
        WowStub.DeliverAddonMessage("Assist-Whitemane",
            "BID_OPEN|open-1|" .. WowStub.time .. "|30|item:1:Demo Trinket", "RAID")
        h.assertTrue(Loot.activeBid ~= nil, "accepted: sender is a raid assistant")
    end)

    h.test("remote BID_OPEN rejected from a plain raider with no officer rank and no raid leadership", function()
        asRaider()
        WowStub.SetRaid({ { name = "Plain", realm = "Whitemane", class = "MAGE", guid = "Player-1-PLAIN01" } })
        WowStub.DeliverAddonMessage("Plain-Whitemane",
            "BID_OPEN|open-1|" .. WowStub.time .. "|30|item:1:Demo Trinket", "RAID")
        h.assertTrue(Loot.activeBid == nil, "no authority: ignored")
    end)

    h.test("remote BID_OPEN rejected on the wrong channel", function()
        asRaider()
        SideQuestDB.roster = {
            members = { { character = "RemoteOfficer-Whitemane", rank_index = 0 } },
            ranks = { { index = 0, name = "Guild Master", officer = true } },
        }
        WowStub.DeliverAddonMessage("RemoteOfficer-Whitemane",
            "BID_OPEN|open-1|" .. WowStub.time .. "|30|item:1:Demo Trinket", "GUILD")
        h.assertTrue(Loot.activeBid == nil, "BID_OPEN only counts on RAID")
    end)

    h.test("remote BID_OPEN rejected for an invalid/negative/huge/future duration or start time", function()
        asRaider()
        SideQuestDB.roster = {
            members = { { character = "RemoteOfficer-Whitemane", rank_index = 0 } },
            ranks = { { index = 0, name = "Guild Master", officer = true } },
        }
        local function tryOpen(id, startedAt, timeout)
            WowStub.DeliverAddonMessage("RemoteOfficer-Whitemane",
                "BID_OPEN|" .. id .. "|" .. startedAt .. "|" .. timeout .. "|item:1:Demo Trinket", "RAID")
        end
        tryOpen("bad-1", WowStub.time, 0)
        h.assertTrue(Loot.activeBid == nil, "zero duration rejected")
        tryOpen("bad-2", WowStub.time, -5)
        h.assertTrue(Loot.activeBid == nil, "negative duration rejected")
        tryOpen("bad-3", WowStub.time, 100000)
        h.assertTrue(Loot.activeBid == nil, "absurdly huge duration rejected")
        tryOpen("bad-4", WowStub.time + 3600, 30)
        h.assertTrue(Loot.activeBid == nil, "a start time an hour in the future rejected")
        tryOpen("bad-5", -1, 30)
        h.assertTrue(Loot.activeBid == nil, "a negative start time rejected")
    end)

    h.test("remote BID_OPEN rejected when it was already stale/expired on arrival (replay)", function()
        asRaider()
        SideQuestDB.roster = {
            members = { { character = "RemoteOfficer-Whitemane", rank_index = 0 } },
            ranks = { { index = 0, name = "Guild Master", officer = true } },
        }
        WowStub.DeliverAddonMessage("RemoteOfficer-Whitemane", "BID_OPEN|open-1|0|30|item:1:Demo Trinket", "RAID")
        h.assertTrue(Loot.activeBid == nil, "a stale/replayed open is ignored")
    end)

    h.test("remote BID_OPEN: resending the currently active bid's own id is a no-op, never resets it", function()
        asRaider()
        SideQuestDB.roster = {
            members = { { character = "Officer1-Whitemane", rank_index = 0 } },
            ranks = { { index = 0, name = "Guild Master", officer = true } },
        }
        WowStub.DeliverAddonMessage("Officer1-Whitemane",
            "BID_OPEN|open-1|" .. WowStub.time .. "|30|item:1:First", "RAID")
        Loot.activeBid.responses["Someone-Whitemane"] = "ms"
        WowStub.DeliverAddonMessage("Officer1-Whitemane",
            "BID_OPEN|open-1|" .. WowStub.time .. "|30|item:1:First", "RAID")
        h.assertEq(Loot.activeBid.responses["Someone-Whitemane"], "ms", "resent same-id open never wiped responses")
    end)

    h.test("remote BID_OPEN: the same id is rejected as a replay once it is no longer the active bid", function()
        asRaider()
        SideQuestDB.roster = {
            members = {
                { character = "Officer1-Whitemane", rank_index = 0 },
                { character = "Officer2-Whitemane", rank_index = 0 },
            },
            ranks = { { index = 0, name = "Guild Master", officer = true } },
        }
        WowStub.DeliverAddonMessage("Officer1-Whitemane",
            "BID_OPEN|open-1|" .. WowStub.time .. "|30|item:1:First", "RAID")
        WowStub.DeliverAddonMessage("Officer1-Whitemane", "BID_CLOSE|open-1", "RAID")
        h.assertTrue(Loot.activeBid == nil, "closed")
        WowStub.DeliverAddonMessage("Officer2-Whitemane",
            "BID_OPEN|open-1|" .. WowStub.time .. "|30|item:2:Reused id", "RAID")
        h.assertTrue(Loot.activeBid == nil, "a captured/replayed id from an already-finished bid is rejected")
    end)

    h.test("remote BID_OPEN: a live bid from a different, still-valid owner is never clobbered", function()
        asRaider()
        SideQuestDB.roster = {
            members = {
                { character = "Officer1-Whitemane", rank_index = 0 },
                { character = "Officer2-Whitemane", rank_index = 0 },
            },
            ranks = { { index = 0, name = "Guild Master", officer = true } },
        }
        WowStub.DeliverAddonMessage("Officer1-Whitemane",
            "BID_OPEN|open-1|" .. WowStub.time .. "|30|item:1:First", "RAID")
        h.assertEq(Loot.activeBid.id, "open-1", "Officer1's bid is active")

        WowStub.DeliverAddonMessage("Officer2-Whitemane",
            "BID_OPEN|open-2|" .. WowStub.time .. "|30|item:2:Second", "RAID")
        h.assertEq(Loot.activeBid.id, "open-1", "Officer2's conflicting open is ignored: Officer1's is still live")
    end)

    h.test("remote BID_OPEN: an abandoned conflicting bid IS replaced by a new authorized opener", function()
        asRaider()
        SideQuestDB.roster = {
            members = {
                { character = "Officer1-Whitemane", rank_index = 0 },
                { character = "Officer2-Whitemane", rank_index = 0 },
            },
            ranks = { { index = 0, name = "Guild Master", officer = true } },
        }
        Loot.activeBid = bareBid({ id = "stale-open", owner = "Officer1-Whitemane", startedAt = WowStub.time - 1000 })
        WowStub.DeliverAddonMessage("Officer2-Whitemane",
            "BID_OPEN|open-2|" .. WowStub.time .. "|30|item:2:Second", "RAID")
        h.assertEq(Loot.activeBid.id, "open-2", "an abandoned bid is recovered and replaced")
    end)

    --------------------------------------------------------------------
    -- Owner-synchronized close
    --------------------------------------------------------------------

    h.test("CloseBid: broadcasts BID_CLOSE, which clears every other client's copy in sync", function()
        asOfficer()
        local bid = Loot.OpenBid("item:1:Demo")
        local closed = Loot.CloseBid()
        h.assertEq(closed.id, bid.id, "CloseBid returns the bid that was just closed")
        h.assertTrue(Loot.activeBid == nil, "closed locally")
        h.assertTrue(sawMessage("BID_CLOSE|" .. bid.id, "RAID"), "BID_CLOSE broadcast on RAID")
    end)

    h.test("remote BID_CLOSE clears a raider's local copy when it comes from the bid's own owner", function()
        asRaider()
        Loot.activeBid = bareBid({ id = "bid-close-1", owner = "Officer1-Whitemane" })
        WowStub.DeliverAddonMessage("Officer1-Whitemane", "BID_CLOSE|bid-close-1", "RAID")
        h.assertTrue(Loot.activeBid == nil, "cleared in sync with the owner's close")
    end)

    h.test("remote BID_CLOSE ignored from anyone but the owner, a wrong id, or the wrong channel", function()
        asRaider()
        Loot.activeBid = bareBid({ id = "bid-close-1", owner = "Officer1-Whitemane" })
        -- even a verified officer other than the owner may not force-close it
        SideQuestDB.roster = {
            members = { { character = "Officer2-Whitemane", rank_index = 0 } },
            ranks = { { index = 0, name = "Guild Master", officer = true } },
        }
        WowStub.DeliverAddonMessage("Officer2-Whitemane", "BID_CLOSE|bid-close-1", "RAID")
        h.assertTrue(Loot.activeBid ~= nil, "non-owner (even an officer) ignored")

        WowStub.DeliverAddonMessage("Officer1-Whitemane", "BID_CLOSE|wrong-id", "RAID")
        h.assertTrue(Loot.activeBid ~= nil, "mismatched bid id ignored")

        WowStub.DeliverAddonMessage("Officer1-Whitemane", "BID_CLOSE|bid-close-1", "OFFICER")
        h.assertTrue(Loot.activeBid ~= nil, "wrong channel ignored")
    end)

    --------------------------------------------------------------------
    -- Queue
    --------------------------------------------------------------------

    h.test("queue: a second OpenBid while one is active is queued, not started", function()
        asOfficer()
        local first = Loot.OpenBid("item:1:First")
        local second = Loot.OpenBid("item:2:Second", 45)
        h.assertTrue(second == nil, "queued bids return nil, not a started bid")
        h.assertEq(Loot.activeBid.id, first.id, "first bid still active")
        h.assertEq(#Loot.queue, 1, "one item queued")
        h.assertEq(Loot.queue[1].itemLink, "item:2:Second", "queued item link kept")
        h.assertEq(Loot.queue[1].timeout, 45, "queued timeout kept")
    end)

    h.test("queue: CloseBid advances to the next queued item automatically", function()
        asOfficer()
        local first = Loot.OpenBid("item:1:First")
        Loot.OpenBid("item:2:Second", 45)
        local closed = Loot.CloseBid()
        h.assertEq(closed.id, first.id, "CloseBid returns the bid that was just closed")
        h.assertTrue(Loot.activeBid ~= nil, "next queued bid opened automatically")
        h.assertEq(Loot.activeBid.itemLink, "item:2:Second", "second item is now active")
        h.assertEq(Loot.activeBid.timeout, 45, "its timeout carried over")
        h.assertEq(#Loot.queue, 0, "queue drained")
    end)

    h.test("queue: RemoveQueued drops one entry by index, ClearQueue drops all (officer-only)", function()
        asOfficer()
        Loot.OpenBid("item:1:First")
        Loot.OpenBid("item:2:Second")
        Loot.OpenBid("item:3:Third")
        h.assertEq(#Loot.queue, 2, "two queued")
        h.assertTrue(Loot.RemoveQueued(1), "removed the first queued entry")
        h.assertEq(Loot.queue[1].itemLink, "item:3:Third", "only the third item remains queued")
        h.assertTrue(not Loot.RemoveQueued(5), "an out-of-range index reports failure")
        h.assertTrue(Loot.ClearQueue(), "cleared the rest")
        h.assertEq(#Loot.queue, 0, "queue now empty")
        h.assertTrue(not Loot.ClearQueue(), "clearing an already-empty queue reports failure")

        asRaider()
        Loot.queue = { { itemLink = "item:9:X", timeout = 30 } }
        h.assertTrue(not Loot.RemoveQueued(1), "a non-officer can't touch the queue")
        h.assertTrue(not Loot.ClearQueue(), "a non-officer can't clear the queue")
    end)

    h.test("OpenBid: an abandoned foreign bid is replaced outright, not queued behind", function()
        asOfficer()
        Loot.activeBid = bareBid({ id = "abandoned-1", owner = "SomeoneElse-Whitemane",
            startedAt = WowStub.time - 1000 })
        local bid = Loot.OpenBid("item:1:New")
        h.assertTrue(bid ~= nil, "started immediately, not queued")
        h.assertEq(Loot.activeBid.itemLink, "item:1:New", "took over the abandoned session")
        h.assertEq(#Loot.queue, 0, "nothing queued behind the abandoned bid")
    end)

    h.test("OpenLootWindow: queues duplicate links from distinct slots, never re-queues the same open window", function()
        asOfficer()
        WowStub.lootItems = {
            { link = "item:1:Demo Ring" },
            { link = "item:1:Demo Ring" }, -- two identical rings dropped in different slots
        }
        local queued = Loot.OpenLootWindow()
        h.assertEq(queued, 2, "both slots queued even though the links are identical")
        h.assertEq(Loot.activeBid.itemLink, "item:1:Demo Ring", "first slot opened")
        h.assertEq(#Loot.queue, 1, "second identical slot queued behind it")

        local again = Loot.OpenLootWindow()
        h.assertEq(again, 0, "calling it again for the same still-open window queues nothing new")
        h.assertEq(#Loot.queue, 1, "queue unchanged")
        table.remove(WowStub.lootItems)
        h.assertEq(Loot.OpenLootWindow(), 0, "remaining drop not duplicated when a slot disappears")

        SideQuest.Fire("LOOT_CLOSED")
        WowStub.lootItems = { { link = "item:9:New Drop" } }
        Loot.ClearQueue()
        Loot.CloseBid()
        local reopened = Loot.OpenLootWindow()
        h.assertEq(reopened, 1, "a genuinely new loot window queues again after LOOT_CLOSED")
    end)

    --------------------------------------------------------------------
    -- Credit: sessionId/encounterRowId snapshotted at open-or-queue time
    --------------------------------------------------------------------

    h.test("credit: bid.sessionId is the raid night in progress when OpenBid is called, even while queued", function()
        asOfficer()
        WowStub.SetRaid({ { name = "Officer1", realm = "Whitemane", class = "PRIEST", guid = "Player-1-LOOTSESS1" } })
        local session = SideQuest.Recorder.StartRecording("Hyjal Summit", 534, 3, 20)

        local first = Loot.OpenBid("item:1:First")
        Loot.OpenBid("item:2:Second") -- queued while session is still active
        h.assertEq(first.sessionId, session.id, "first bid stamped with the session open at the time")
        h.assertEq(Loot.queue[1].sessionId, session.id, "queued entry snapshots the session too, not at dequeue time")

        SideQuest.Recorder.StopRecording() -- the raid night ends before the queued item ever opens
        Loot.CloseBid()
        h.assertEq(Loot.activeBid.sessionId, session.id,
            "the queued bid keeps the session id it snapshotted when queued, not nil from after StopRecording")
    end)

    h.test("credit: encounterRowId is set only while genuinely mid-encounter, never guessed afterward", function()
        asOfficer()
        WowStub.SetRaid({ { name = "Officer1", realm = "Whitemane", class = "PRIEST", guid = "Player-1-LOOTSESS1" } })
        SideQuest.Recorder.StartRecording("Hyjal Summit", 534, 3, 20)

        WowStub.FireEvent("ENCOUNTER_START", 652, "Rage Winterchill", 3, 20)
        local midPull = Loot.OpenBid("item:1:Mid-pull drop")
        h.assertTrue(midPull.encounterRowId ~= nil, "attributed while the encounter is still active")

        WowStub.FireEvent("ENCOUNTER_END", 652, "Rage Winterchill", 3, 20, true)
        Loot.CloseBid()
        local postKill = Loot.OpenBid("item:2:Boss drop")
        h.assertTrue(postKill.encounterRowId == nil,
            "no guess at which boss this belonged to once the encounter has ended")
    end)

    --------------------------------------------------------------------
    -- Input limits: item link size, note control/pipe markup + byte cap,
    -- equipped id bounds (incoming too)
    --------------------------------------------------------------------

    h.test("OpenBid: an empty or absurdly long item link is refused rather than truncated", function()
        asOfficer()
        h.assertTrue(Loot.OpenBid("") == nil, "empty link refused")
        h.assertTrue(Loot.OpenBid(string.rep("x", 500)) == nil, "oversized link refused outright, never truncated")
        h.assertTrue(Loot.activeBid == nil, "nothing was opened by either refusal")
    end)

    h.test("OpenBid: require a valid item and send oversized hyperlinks by ID", function()
        asOfficer()
        Loot.OpenBid("not an item")
        Loot.OpenBid("item:0")
        Loot.OpenBid("item:123", 0.5)
        h.assertEq(Loot.activeBid, nil)
        Loot.OpenBid("|Hitem:123:" .. string.rep(":", 240) .. "|h[Demo]|h")
        h.assertTrue(sawMessage("|item:123"))
        h.assertEq(#Loot.queue, 0)
    end)

    h.test("OpenBid: a real full colored item link is kept byte-for-byte, pipes and all", function()
        asOfficer()
        local coloredLink = "|cffa335ee|Hitem:30896::::::::60:::::|h[Glory of the Defender]|h|r"
        local bid = Loot.OpenBid(coloredLink)
        h.assertEq(bid.itemLink, coloredLink, "the full colored link survives unmodified")
        h.assertTrue(sawMessage(coloredLink), "the colored link went out on the wire intact")
    end)

    h.test("SubmitBid: a note's control characters and pipe markup are stripped, then cut to 60 bytes", function()
        asRaider()
        Loot.activeBid = bareBid()
        Loot.SubmitBid("ms", "need|cffff0000|Hitem:1:::::::|h[fake]|h|r" .. string.rep("z", 80))
        local me = SideQuest.NormalizeUnit("player")
        local note = Loot.activeBid.details[me].note
        h.assertTrue(not note:find("|", 1, true), "no pipe survives in a stored note")
        h.assertTrue(#note <= 60, "cut to the 60-byte limit")
    end)

    h.test("a BID_RESP note is sanitized on receipt too (not a trusted sender)", function()
        asOfficer()
        local bid = Loot.OpenBid("item:1:Demo")
        WowStub.DeliverAddonMessage("Raider1-Whitemane",
            "BID_RESP|" .. bid.id .. "|ms||123|bad\001note|cffffffff|h[x]|h|r", "RAID")
        local note = Loot.activeBid.details["Raider1-Whitemane"].note
        h.assertTrue(not note:find("|", 1, true), "pipe markup stripped even from a remote payload")
        h.assertTrue(not note:find("\001", 1, true), "control characters stripped")
    end)

    h.test("a BID_RESP's equipped ids are bounds-checked on receipt: zero/non-positive is dropped", function()
        asOfficer()
        local bid = Loot.OpenBid("item:1:Demo")
        WowStub.DeliverAddonMessage("Raider1-Whitemane", "BID_RESP|" .. bid.id .. "|ms|0|456|note", "RAID")
        local equipped = Loot.activeBid.details["Raider1-Whitemane"].equipped
        h.assertEq(#equipped, 1, "the zero id was dropped, only the valid one kept")
        h.assertEq(equipped[1], 456, "the valid positive id survives")
        WowStub.DeliverAddonMessage("Raider1-Whitemane", "BID_RESP|" .. bid.id .. "|ms|99999999999999999999|42|test", "RAID")
        h.assertEq(bid.details["Raider1-Whitemane"].equipped[1], 42)
    end)

    --------------------------------------------------------------------
    -- Synchronized responses: channel, real RAID sender, response-window
    -- timeout rejects only the late response (never the bid itself),
    -- replay/stale-session rejection, validated response kinds
    --------------------------------------------------------------------

    h.test("SubmitBid: applies locally at once and goes out on RAID", function()
        asRaider()
        Loot.activeBid = bareBid()
        local ok = Loot.SubmitBid("ms", "need for my set", { 12345, 99999 })
        h.assertTrue(ok, "submit reports success")
        local me = SideQuest.NormalizeUnit("player")
        h.assertEq(Loot.activeBid.responses[me], "ms", "own response recorded")
        h.assertEq(Loot.activeBid.details[me].note, "need for my set", "note recorded")
        h.assertEq(#Loot.activeBid.details[me].equipped, 2, "both equipped ids kept")
        h.assertTrue(sawMessage("BID_RESP|", "RAID"), "response actually went out on RAID")
    end)

    h.test("SubmitBid: rejects an unrecognised response and a missing active bid", function()
        asRaider()
        Loot.activeBid = bareBid()
        h.assertTrue(not Loot.SubmitBid("council"), "council/bank are officer-only awards, not self-reported")
        h.assertTrue(not Loot.SubmitBid("bogus"), "unknown response rejected")
        h.assertEq(next(Loot.activeBid.responses), nil, "nothing recorded from either rejected submission")
        Loot.activeBid = nil
        h.assertTrue(not Loot.SubmitBid("ms"), "no active bid to submit against")
    end)

    h.test("SubmitBid: rejected once the response window has elapsed, but the bid itself stays intact", function()
        asOfficer()
        local bid = Loot.OpenBid("item:1:Demo", 5)
        bid.responses["Tank-Whitemane"] = "ms"
        WowStub.Advance(10) -- past the window
        WowStub.isOfficer = false
        WowStub.SetUnit("player", { name = "Raider2", realm = "Whitemane", class = "WARRIOR", guid = "Player-1-RAIDER02" })
        h.assertTrue(not Loot.SubmitBid("ms"), "too late: the window already closed")
        h.assertTrue(Loot.activeBid ~= nil, "the bid is not cleared by a late submit attempt")
        h.assertEq(Loot.activeBid.responses["Tank-Whitemane"], "ms", "earlier responses stay intact")
    end)

    h.test("SubmitBid: equipped is capped at two positive integers, extras and bad values dropped", function()
        asRaider()
        Loot.activeBid = bareBid()
        Loot.SubmitBid("os", nil, { -5, 1.5, 111, 222, 333 })
        local me = SideQuest.NormalizeUnit("player")
        local equipped = Loot.activeBid.details[me].equipped
        h.assertEq(#equipped, 2, "capped at two")
        h.assertEq(equipped[1], 111, "first valid positive integer kept, negatives/floats skipped")
        h.assertEq(equipped[2], 222, "second valid positive integer kept")
    end)

    h.test("SubmitBid: a failed send is never recorded as a successful response", function()
        asRaider()
        Loot.activeBid = bareBid()
        WowStub.addonMessagesBlocked = true
        local ok = Loot.SubmitBid("ms", "hello")
        h.assertTrue(not ok, "reports failure")
        local me = SideQuest.NormalizeUnit("player")
        h.assertEq(Loot.activeBid.responses[me], nil, "nothing applied locally: nobody else heard it either")
    end)

    h.test("SubmitBid/RecordResponse/a remote BID_RESP changing a response to pass purges any vote for them", function()
        asOfficer()
        local bid = Loot.OpenBid("item:1:Demo")
        bid.responses["Tank-Whitemane"] = "ms"
        Loot.Vote("Tank-Whitemane")
        h.assertEq(bid.votes[SideQuest.NormalizeUnit("player")], "Tank-Whitemane", "vote cast")

        Loot.RecordResponse("Tank-Whitemane", "pass")
        h.assertEq(next(bid.votes), nil, "the vote for Tank is purged once they pass")
    end)

    h.test("replay/stale session: a BID_RESP for a bid id that is not the current one is ignored", function()
        asOfficer()
        local bid = Loot.OpenBid("item:1:Demo")
        WowStub.DeliverAddonMessage("Raider1-Whitemane", "BID_RESP|stale-id-999|ms||123|note", "RAID")
        h.assertEq(Loot.activeBid.responses["Raider1-Whitemane"], nil, "stale/foreign session id rejected")

        WowStub.DeliverAddonMessage("Raider1-Whitemane", "BID_RESP|" .. bid.id .. "|ms||123|note", "RAID")
        h.assertEq(Loot.activeBid.responses["Raider1-Whitemane"], "ms", "matching session id accepted")
    end)

    h.test("replay/stale session: a BID_RESP arriving after CloseBid (no active bid) is ignored", function()
        asOfficer()
        local bid = Loot.OpenBid("item:1:Demo")
        Loot.CloseBid()
        WowStub.DeliverAddonMessage("Raider1-Whitemane", "BID_RESP|" .. bid.id .. "|ms||123|note", "RAID")
        h.assertTrue(Loot.activeBid == nil, "nothing to apply the late response to")
    end)

    h.test("a BID_RESP is only accepted on RAID, never another channel", function()
        asOfficer()
        local bid = Loot.OpenBid("item:1:Demo")
        WowStub.DeliverAddonMessage("Raider1-Whitemane", "BID_RESP|" .. bid.id .. "|ms||123|note", "GUILD")
        h.assertEq(Loot.activeBid.responses["Raider1-Whitemane"], nil, "wrong channel ignored")
    end)

    h.test("authenticity: the response is credited to the real RAID sender, never a name embedded in the payload", function()
        asOfficer()
        local bid = Loot.OpenBid("item:1:Demo")
        -- even if a malicious payload tried to claim a different character, our wire format carries no
        -- character field at all: Comm.ReceiveChunk/the frame handler hand us the true sender directly.
        WowStub.DeliverAddonMessage("ActualSender-Whitemane", "BID_RESP|" .. bid.id .. "|alt|7001|7002|spoof-proof", "RAID")
        h.assertEq(Loot.activeBid.responses["ActualSender-Whitemane"], "alt", "credited to the real sender")
        h.assertTrue(Loot.activeBid.responses["SomeoneElse-Whitemane"] == nil, "no other character was credited")
        h.assertEq(Loot.activeBid.details["ActualSender-Whitemane"].equipped[1], 7001, "equipped id parsed")
        h.assertEq(Loot.activeBid.details["ActualSender-Whitemane"].note, "spoof-proof", "note parsed")
    end)

    h.test("BID_OPEN received: raiders populate Loot.activeBid too, owner is the authentic sender", function()
        asRaider()
        WowStub.SetRaid({ { name = "Officer1", realm = "Whitemane", class = "PRIEST", guid = "Player-1-OFCX0001",
            leader = true } })
        WowStub.DeliverAddonMessage("Officer1-Whitemane",
            "BID_OPEN|officer-bid-1|" .. WowStub.time .. "|30|item:1:Demo Trinket", "RAID")
        h.assertTrue(Loot.activeBid ~= nil, "raider gets its own activeBid copy")
        h.assertEq(Loot.activeBid.id, "officer-bid-1", "id carried over")
        h.assertEq(Loot.activeBid.owner, "Officer1-Whitemane", "owner is the real sender, not a payload claim")
        h.assertEq(Loot.activeBid.timeout, 30, "timeout parsed")
    end)

    h.test("an officer never automatically sees their own SQ_BID_POPUP (RAID messages don't echo)", function()
        asOfficer()
        local sawPopup = false
        SideQuest.On("SQ_BID_POPUP", function() sawPopup = true end)
        Loot.OpenBid("item:1:Demo")
        h.assertTrue(not sawPopup, "the opener never receives their own broadcast back")
    end)

    h.test("no self-echo resets: a BID_* message claiming to be from ourselves is never acted on", function()
        asOfficer()
        local bid = Loot.OpenBid("item:1:Demo")
        local me = SideQuest.NormalizeUnit("player")
        WowStub.DeliverAddonMessage(me, "BID_CLOSE|" .. bid.id, "RAID")
        h.assertTrue(Loot.activeBid ~= nil, "a message claiming to be our own sender never resets our session")
    end)

    --------------------------------------------------------------------
    -- Advisory votes: officer-only, one per officer, retract/change,
    -- candidate must have actually (non-pass) responded, OFFICER
    -- transport + current raid member only, wrong-session rejection,
    -- failed-send handling, never gated by the response window
    --------------------------------------------------------------------

    h.test("vote: toggles on, changes candidate, and retracts on a repeat vote for the same candidate", function()
        asOfficer()
        local bid = Loot.OpenBid("item:1:Demo")
        bid.responses["Tank-Whitemane"] = "ms"
        bid.responses["Healer-Whitemane"] = "ms"
        local me = SideQuest.NormalizeUnit("player")

        h.assertTrue(Loot.Vote("Tank-Whitemane"), "vote cast")
        h.assertEq(bid.votes[me], "Tank-Whitemane", "voted for Tank")

        h.assertTrue(Loot.Vote("Healer-Whitemane"), "vote changed")
        h.assertEq(bid.votes[me], "Healer-Whitemane", "now voted for Healer")

        h.assertTrue(Loot.Vote("Healer-Whitemane"), "voting the same candidate again toggles it off")
        h.assertEq(bid.votes[me], nil, "vote retracted")

        h.assertTrue(sawMessage("BID_VOTE|", "OFFICER"), "votes go out on OFFICER, not RAID")
    end)

    h.test("vote: rejected for a candidate who never responded, or who passed", function()
        asOfficer()
        local bid = Loot.OpenBid("item:1:Demo")
        h.assertTrue(not Loot.Vote("Ghost-Whitemane"), "can't vote for someone who didn't bid")
        bid.responses["Passer-Whitemane"] = "pass"
        h.assertTrue(not Loot.Vote("Passer-Whitemane"), "can't vote for someone who passed")
        h.assertEq(next(bid.votes), nil, "no vote recorded")
    end)

    h.test("vote: rejected without officer rank even with an active bid", function()
        asOfficer()
        local bid = Loot.OpenBid("item:1:Demo")
        bid.responses["Tank-Whitemane"] = "ms"
        WowStub.isOfficer = false
        h.assertTrue(not Loot.Vote("Tank-Whitemane"), "no officer rank, no vote")
    end)

    h.test("vote: a failed send is never recorded as a cast vote", function()
        asOfficer()
        local bid = Loot.OpenBid("item:1:Demo")
        bid.responses["Tank-Whitemane"] = "ms"
        WowStub.addonMessagesBlocked = true
        h.assertTrue(not Loot.Vote("Tank-Whitemane"), "reports failure")
        h.assertEq(next(bid.votes), nil, "nothing applied locally: nobody else heard it either")
    end)

    h.test("vote: a BID_VOTE for a stale/wrong bid id, wrong channel, or a non-raid-member sender is ignored", function()
        asOfficer()
        local bid = Loot.OpenBid("item:1:Demo")
        bid.responses["Tank-Whitemane"] = "ms"

        WowStub.DeliverAddonMessage("Officer2-Whitemane", "BID_VOTE|wrong-bid-id|Tank-Whitemane", "OFFICER")
        h.assertEq(bid.votes["Officer2-Whitemane"], nil, "wrong session id rejected")

        WowStub.DeliverAddonMessage("Officer2-Whitemane", "BID_VOTE|" .. bid.id .. "|Tank-Whitemane", "RAID")
        h.assertEq(bid.votes["Officer2-Whitemane"], nil, "votes only count on OFFICER, not RAID")

        WowStub.DeliverAddonMessage("Officer2-Whitemane", "BID_VOTE|" .. bid.id .. "|Tank-Whitemane", "OFFICER")
        h.assertEq(bid.votes["Officer2-Whitemane"], nil, "not a current raid/party member: ignored")

        WowStub.SetRaid({ { name = "Officer2", realm = "Whitemane", class = "PRIEST", guid = "Player-1-OFC20001" } })
        WowStub.DeliverAddonMessage("Officer2-Whitemane", "BID_VOTE|" .. bid.id .. "|Tank-Whitemane", "OFFICER")
        h.assertEq(bid.votes["Officer2-Whitemane"], "Tank-Whitemane", "matching session, channel and membership accepted")

        WowStub.DeliverAddonMessage("Officer2-Whitemane", "BID_VOTE|" .. bid.id .. "|", "OFFICER")
        h.assertEq(bid.votes["Officer2-Whitemane"], nil, "an empty candidate over the wire retracts the vote")
    end)

    h.test("vote: casting a vote after the response window has closed still works (the review/award phase)", function()
        asOfficer()
        local bid = Loot.OpenBid("item:1:Demo", 5)
        bid.responses["Tank-Whitemane"] = "ms"
        WowStub.Advance(10) -- past the response window
        h.assertTrue(Loot.Vote("Tank-Whitemane"), "voting after responses close still works")
        h.assertEq(bid.votes[SideQuest.NormalizeUnit("player")], "Tank-Whitemane", "vote recorded")
    end)

    --------------------------------------------------------------------
    -- SQ_BID_CHANGED: fires for refresh on response/vote/queue/close changes
    --------------------------------------------------------------------

    h.test("SQ_BID_CHANGED fires on response, vote, queue and close changes", function()
        asOfficer()
        local fired = 0
        SideQuest.On("SQ_BID_CHANGED", function() fired = fired + 1 end)

        local bid = Loot.OpenBid("item:1:Demo") -- open
        local afterOpen = fired
        h.assertTrue(afterOpen > 0, "fires on open")

        Loot.OpenBid("item:2:Second") -- queued
        h.assertTrue(fired > afterOpen, "fires on queueing")
        local afterQueue = fired

        bid.responses["Tank-Whitemane"] = "ms"
        Loot.Vote("Tank-Whitemane")
        h.assertTrue(fired > afterQueue, "fires on vote")
        local afterVote = fired

        Loot.CloseBid()
        h.assertTrue(fired > afterVote, "fires on close/advance")
    end)

    --------------------------------------------------------------------
    -- Ranking: RankedResponses drops pass, carries PR/EP/trial from
    -- standings, matching case-insensitively (the site stores standings
    -- characters lowercase; RAID identity is mixed-case)
    --------------------------------------------------------------------

    h.test("RankedResponses: ranks nonpass responses by PR using live standings, drops pass entries", function()
        asOfficer()
        SideQuestDB.standings.rows = {
            { characters = { "tank-whitemane" }, pr = 2.0, ep = 20, trial = false },
            { characters = { "dps1-whitemane" }, pr = 5.0, ep = 50, trial = false },
            { characters = { "trial1-whitemane" }, pr = 9.0, ep = 90, trial = true },
        }
        local bid = Loot.OpenBid("item:1:Demo")
        bid.responses["Tank-Whitemane"] = "ms"
        bid.responses["Dps1-Whitemane"] = "ms"
        bid.responses["Trial1-Whitemane"] = "ms"
        bid.responses["Passer-Whitemane"] = "pass"

        local ranked = Loot.RankedResponses(bid)
        h.assertEq(#ranked, 3, "pass dropped from the ranked list")
        h.assertEq(ranked[1].character, "Dps1-Whitemane", "higher-PR raider ranks first among raiders")
        h.assertEq(ranked[1].pr, 5.0, "matched case-insensitively against the lowercase standings row")
        h.assertEq(ranked[2].character, "Tank-Whitemane", "lower-PR raider still ranks ahead of any trial")
        h.assertEq(ranked[3].character, "Trial1-Whitemane", "trial last despite the highest PR of the three")
    end)

    h.test("RankedResponses: still available and unaffected once the response window has closed", function()
        asOfficer()
        local bid = Loot.OpenBid("item:1:Demo", 5)
        bid.responses["Tank-Whitemane"] = "ms"
        WowStub.Advance(10)
        local ranked = Loot.RankedResponses(bid)
        h.assertEq(#ranked, 1, "ranking still works during the post-response award phase")
    end)
end
