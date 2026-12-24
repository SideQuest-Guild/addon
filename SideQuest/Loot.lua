-- SideQuest/Loot.lua
-- Loot bidding over RAID addon messages, GP cost calculation, officer
-- ranking and award recording.

SideQuest = SideQuest or {}
SideQuest.Loot = {}
local Loot = SideQuest.Loot

local function pending()
    return SideQuestDB.pending
end

local function now()
    return GetServerTime and GetServerTime() or 0
end

--------------------------------------------------------------------------
-- Bid ordering (contract: main spec by PR [raiders, then trials], then off
-- spec by PR, then alt, then disenchant; ties by EP then roll). Council
-- items are decided by officers and are not auto-ranked.
--------------------------------------------------------------------------

local GROUP_ORDER = {
    ms_raider = 1,
    ms_trial = 2,
    os = 3,
    alt = 4,
    de = 5,
}

local TRIAL_WINDOW_DAYS = 14

function Loot.IsTrial(bid, atTime)
    if not bid.trial then
        return false
    end
    if not bid.trial_started_at then
        return true
    end
    atTime = atTime or now()
    local days = (atTime - bid.trial_started_at) / 86400
    return days < TRIAL_WINDOW_DAYS
end

function Loot.GroupFor(bid, atTime)
    if bid.response == "ms" then
        if Loot.IsTrial(bid, atTime) then
            return GROUP_ORDER.ms_trial
        end
        return GROUP_ORDER.ms_raider
    elseif bid.response == "os" then
        return GROUP_ORDER.os
    elseif bid.response == "alt" then
        return GROUP_ORDER.alt
    elseif bid.response == "de" then
        return GROUP_ORDER.de
    end
    return nil -- council/bank: not auto-ranked
end

--- Rank a list of bids: { character, response, pr, ep, roll, trial,
-- trial_started_at }. Returns a new sorted array (does not mutate input).
-- Entries whose response has no ranking group (council/bank) are dropped;
-- those are resolved manually by an officer.
function Loot.RankBids(bids, atTime)
    local ranked = {}
    for _, b in ipairs(bids) do
        local group = Loot.GroupFor(b, atTime)
        if group then
            ranked[#ranked + 1] = b
            b._group = group
        end
    end
    table.sort(ranked, function(a, b)
        if a._group ~= b._group then
            return a._group < b._group
        end
        local aPr, bPr = a.pr or 0, b.pr or 0
        if aPr ~= bPr then
            return aPr > bPr
        end
        local aEp, bEp = a.ep or 0, b.ep or 0
        if aEp ~= bEp then
            return aEp > bEp
        end
        return (a.roll or 0) > (b.roll or 0)
    end)
    for _, b in ipairs(ranked) do
        b._group = nil
    end
    return ranked
end

--------------------------------------------------------------------------
-- GP + award recording
--------------------------------------------------------------------------

--- Record a loot award: writes the loot row plus its GP ledger twin, per
-- the contract (amount may be 0 for alt/de/bank but the row is still written).
-- Council awards (response = "council") additionally require gpOpts.councilKind
-- (chase|legendary|tier) and a trimmed, 1-200 char gpOpts.councilReason; the
-- loot row then carries council_reason/council_kind (contract: addon.md).
-- @param item table { item_id, item_name, quality, inv_type }
-- @param character string normalized "Name-Realm"
-- @param response string ms|os|alt|council|de|bank
-- @param sessionId string|nil
-- @param encounterRowId string|nil
-- @param gpOpts table forwarded to Rules.ComputeGP, plus optional `gpOverride`,
--   and for council awards `councilKind`/`councilReason`
function Loot.AwardLoot(item, character, response, sessionId, encounterRowId, gpOpts)
    gpOpts = gpOpts or {}

    local councilReason
    if response == "council" then
        local kind = gpOpts.councilKind
        if kind ~= "chase" and kind ~= "legendary" and kind ~= "tier" then
            SideQuest.Print("A council award needs a kind: chase, legendary or tier.")
            return nil
        end
        councilReason = (gpOpts.councilReason or ""):gsub("^%s+", ""):gsub("%s+$", "")
        if councilReason == "" or #councilReason > 200 then
            SideQuest.Print("A council award needs a one-line reason (1-200 characters).")
            return nil
        end
    end

    local gp
    if gpOpts.gpOverride ~= nil then
        gp = gpOpts.gpOverride
    else
        gp = SideQuest.Rules.ComputeGP(item.inv_type, response, gpOpts)
    end

    local lootRow = {
        id = SideQuest.NextId(),
        session_id = sessionId,
        encounter_row_id = encounterRowId,
        item_id = item.item_id,
        item_name = item.item_name,
        quality = item.quality,
        inv_type = item.inv_type,
        character = character,
        response = response,
        gp = gp,
        at = now(),
        officer = SideQuest.NormalizeUnit("player"),
        voided = false,
    }
    if response == "council" then
        lootRow.council_reason = councilReason
        lootRow.council_kind = gpOpts.councilKind
    end
    table.insert(pending().loot, lootRow)

    local awardRow = {
        id = SideQuest.NextId(),
        session_id = sessionId,
        kind = "gp",
        character = character,
        amount = gp,
        reason = "loot",
        note = item.item_name,
        loot_id = lootRow.id,
        at = lootRow.at,
        officer = lootRow.officer,
        voided = false,
    }
    table.insert(pending().awards, awardRow)

    SideQuest.Print(character .. " won " .. tostring(item.item_name) .. " for " .. tostring(gp) .. " GP"
        .. "  [Undo: /sq undo " .. lootRow.id .. "]")

    return lootRow.id, awardRow.id
end

--- Undo a loot award: voids the loot row and its linked GP award row.
function Loot.Undo(lootId)
    local voidedAny = false
    for _, row in ipairs(pending().loot) do
        if row.id == lootId then
            row.voided = true
            voidedAny = true
        end
    end
    for _, row in ipairs(pending().awards) do
        if row.loot_id == lootId then
            row.voided = true
        end
    end
    if voidedAny then
        SideQuest.Print("Undid loot award " .. lootId)
    end
    return voidedAny
end

--------------------------------------------------------------------------
-- Master-loot window items
--------------------------------------------------------------------------

function Loot.GetLootWindowItems()
    local items = {}
    if not GetNumLootItems then
        return items
    end
    local n = GetNumLootItems()
    for slot = 1, n do
        local link = GetLootSlotLink and GetLootSlotLink(slot)
        if link then
            items[#items + 1] = { slot = slot, link = link }
        end
    end
    return items
end

function Loot.GiveMasterLoot(slot, candidateIndex)
    if GiveMasterLoot then
        local ok, result = pcall(GiveMasterLoot, slot, candidateIndex)
        return ok and result ~= false
    end
    return false
end

--------------------------------------------------------------------------
-- Bidding session (officer opens, raiders respond over RAID, officers
-- advisory-vote over OFFICER). A session (bid) is synchronized across
-- every client: Loot.activeBid holds the same shape on the opener, every
-- raider and every officer, built only from the authentic sender and
-- channel of each addon message -- never from a claim carried inside the
-- payload, which anyone could forge.
--------------------------------------------------------------------------

-- Loot.activeBid shape: { id, itemLink, owner, startedAt, timeout,
--   sessionId, encounterRowId, responses = { [char]=response },
--   details = { [char] = { note = string|nil, equipped = {itemId,...} } },
--   votes = { [officerChar]=candidateChar } }
Loot.activeBid = nil
Loot.queue = {} -- array of { itemLink, timeout, sessionId, encounterRowId } queued while a bid is active

local MAX_NOTE_BYTES = 60
local MAX_ITEM_LINK_BYTES = 200
local MAX_RAW_MESSAGE_BYTES = 250 -- stay comfortably under the real 255-byte addon message limit
local RESPONSE_KINDS = { ms = true, os = true, alt = true, de = true, pass = true }

local function myKey()
    return SideQuest.NormalizeUnit("player")
end

--- The real raid/party unit token for `character` ("player" for the local
-- player, "raidN"/"partyN" for anyone else currently grouped with us), or
-- nil when they aren't in our group at all. Used to verify a remote
-- claim of authority against the game's own roster, never a message field.
local function unitForCharacter(character)
    if character == myKey() then
        return "player"
    end
    local inRaid = IsInRaid and IsInRaid()
    if not (inRaid or (IsInGroup and IsInGroup())) then
        return nil
    end
    local prefix = inRaid and "raid" or "party"
    local n = GetNumGroupMembers and GetNumGroupMembers() or 0
    for i = 1, n do
        local unit = prefix .. i
        if UnitExists and UnitExists(unit) and SideQuest.NormalizeUnit(unit) == character then
            return unit
        end
    end
    return nil
end

--- True when `unit` (a real party/raid unit token) is its leader or an
-- assistant, per the game's own roster -- never a claim in a message.
local function unitIsLeaderOrAssistant(unit)
    if UnitIsGroupLeader and SideQuest.Unsecret(UnitIsGroupLeader(unit)) == true then
        return true
    end
    if type(UnitIsGroupAssistant) == "function" then
        local ok, result = pcall(UnitIsGroupAssistant, unit)
        if ok and SideQuest.Unsecret(result) == true then
            return true
        end
    end
    return false
end

--- `character`'s guild officer status per our last roster sweep
-- (SideQuestDB.roster, Roster.lua): true, false, or nil when the roster
-- (or its ranks) hasn't been swept yet, so callers can fall back to
-- another proof instead of treating "unknown" as "not an officer".
local function rosterIsOfficer(character)
    local roster = SideQuestDB and SideQuestDB.roster
    if not (roster and roster.members and roster.ranks) then
        return nil
    end
    local rankIndex
    for _, m in ipairs(roster.members) do
        if m.character == character then
            rankIndex = m.rank_index
            break
        end
    end
    if rankIndex == nil then
        return nil
    end
    for _, r in ipairs(roster.ranks) do
        if r.index == rankIndex then
            return r.officer == true
        end
    end
    return nil
end

--- Proof a *remote* sender (never the local player -- see SideQuest.IsOfficer
-- for that) may open/close a loot session: a verified guild-officer rank per
-- our roster sweep, or being the actual raid leader/assistant right now.
-- Either is accepted since the roster rank API is unverified on some
-- clients; the raid leader/assistant check is real-roster proof the
-- opener's own claim can't forge.
local function isAuthorizedRemoteOpener(sender)
    if rosterIsOfficer(sender) == true then
        return true
    end
    local unit = unitForCharacter(sender)
    return unit ~= nil and unitIsLeaderOrAssistant(unit)
end

--- Once this many seconds past a bid's own response deadline have passed
-- with nobody closing it, it's considered abandoned (its owner likely
-- disconnected) rather than merely "past the response window" -- the
-- latter is normal and expected right up until an officer reviews/awards
-- it, so it must never by itself make the bid eligible for replacement.
local GRACE_SECONDS = 300

-- A sane upper bound on how long a bid's response window may run, and how
-- much clock skew between the opener's and our own "now" we'll tolerate
-- for its startedAt, so a forged/corrupted BID_OPEN can't claim an
-- absurd (or future) duration.
local MAX_BID_TIMEOUT_SECONDS = 600
local OPEN_CLOCK_SKEW_SECONDS = 5

--- Pure read, true once `bid`'s own response window has elapsed. Used
-- only to reject a late SubmitBid/BID_RESP; it must never by itself
-- clear, replace or otherwise mutate the bid -- officers still need its
-- responses, votes and ranking intact for the review/award phase that
-- follows every response window.
local function responseWindowClosed(bid)
    return now() >= (bid.startedAt or 0) + (bid.timeout or 0)
end

--- Pure read, true once `bid` is actually abandoned: its owner has left
-- our group (they disconnected/left mid-session) while we're still
-- grouped, or its response window closed GRACE_SECONDS ago or more with
-- nobody having closed it. This is the only staleness test that may ever
-- let a *different* officer's OpenBid/an authorized remote BID_OPEN
-- replace someone else's bid -- it never fires on its own; see OpenBid
-- and the BID_OPEN handler below for where the actual replacement happens.
local function isBidAbandoned(bid)
    if not bid then
        return true
    end
    if bid.owner and ((IsInRaid and IsInRaid()) or (IsInGroup and IsInGroup())) then
        if not unitForCharacter(bid.owner) then
            return true
        end
    end
    return now() >= (bid.startedAt or 0) + (bid.timeout or 0) + GRACE_SECONDS
end

--- true for a configured officer when there is no active bid, when the
-- active bid is the one they themselves opened, or when it's abandoned
-- (so the Open-bidding button stays available to take it over). A pure
-- read: never clears or otherwise mutates Loot.activeBid itself -- the
-- UI refreshes by calling this (and CanVote) on every redraw, so any
-- mutation here would race real award/ranking reads. Raid leadership
-- alone is not management authority: the officer-only Console is the
-- only local entry point to these actions, so a non-officer raid leader
-- could only ever reach them through a forged/replayed message, which
-- the receive handlers below verify independently.
function Loot.CanManage()
    if not SideQuest.IsOfficer() then
        return false
    end
    local bid = Loot.activeBid
    if not bid then
        return true
    end
    return bid.owner == myKey() or isBidAbandoned(bid)
end

--- true for a configured officer while a bid is active, regardless of
-- whether its response window has closed: the advisory council vote is
-- the review/award phase that happens *after* responses close, so it must
-- never be gated by responseWindowClosed. A pure read, like CanManage.
function Loot.CanVote()
    return Loot.activeBid ~= nil and SideQuest.IsOfficer()
end

--- Context snapshotted at the moment a bid is opened or queued (not when
-- it eventually starts), so a loot session always attributes to the raid
-- night that was in progress when the officer actually acted. The
-- encounter row is only set while still mid-pull (Recorder.activeEncounterRow
-- is non-nil): post-kill loot leaves it unset rather than guessing which
-- boss it belonged to.
local function snapshotContext()
    local recorder = SideQuest.Recorder
    local sessionId = recorder and recorder.current and recorder.current.id or nil
    local encounterRowId = recorder and recorder.activeEncounterRow and recorder.activeEncounterRow.id or nil
    return sessionId, encounterRowId
end

-- Keep IDs safe for C_Item, including values supplied by other clients.
local function itemId(value)
    local id = tonumber(value)
    if id and id > 0 and id <= 2147483647 and id == math.floor(id) then return id end
end

local function validItemLink(link)
    link = tostring(link or "")
    local id = itemId(link:match("^item:(%d+)") or link:match("|Hitem:(%d+)") or link)
    if not id then return nil end
    -- Never split a hyperlink or send a partial addon message.
    if #link > MAX_ITEM_LINK_BYTES or tonumber(link) then return "item:" .. id end
    return link
end

--- Free text (a bid note) stripped of control characters and "|" -- WoW's
-- own markup escape, which an unsanitized note could otherwise abuse to
-- inject a forged color/hyperlink/texture into anything that displays it
-- -- then cut to MAX_NOTE_BYTES without splitting a UTF-8 character.
-- Applied on both the sending and the receiving side: the wire format is
-- not a trust boundary against a modified client.
local function sanitizeNote(note)
    note = tostring(note or ""):gsub("[%c|]", "")
    return SideQuest.Utf8Cut(note, MAX_NOTE_BYTES)
end

--- Join `parts` (msgType first) with "|" and send over `channel`, refusing
-- (printing, returning false) instead of silently overflowing/truncating
-- a message past WoW's real 255-byte addon message limit.
local function sendControl(parts, channel)
    local message = table.concat(parts, "|")
    if #message > MAX_RAW_MESSAGE_BYTES then
        SideQuest.Print("A loot message was too long to send.")
        return false
    end
    return select(1, SideQuest.Comm.SendRaw(message, channel))
end

--- Votes exist only to point at a live, non-pass candidate; once a
-- character's response is (re)recorded as pass, any votes pointing at them
-- are stale and are dropped along with it.
local function purgeVotesFor(bid, character)
    for voter, candidate in pairs(bid.votes) do
        if candidate == character then
            bid.votes[voter] = nil
        end
    end
end

-- Bounded replay guard: a bid id we've already opened or accepted (ours or
-- a verified remote opener's) is never processed as a new open again, so a
-- captured/resent BID_OPEN can't restart or re-popup a session that
-- already ran its course.
local MAX_SEEN_OPEN_IDS = 200
local seenOpenIds = {}
local seenOpenOrder = {}

local function markOpenIdSeen(id)
    if seenOpenIds[id] then
        return
    end
    seenOpenIds[id] = true
    table.insert(seenOpenOrder, id)
    if #seenOpenOrder > MAX_SEEN_OPEN_IDS then
        seenOpenIds[table.remove(seenOpenOrder, 1)] = nil
    end
end

--- Test/reset helper: clear the replay guard between scenarios.
function Loot.ResetReplayGuard()
    seenOpenIds = {}
    seenOpenOrder = {}
end

local function startBid(itemLink, timeoutSeconds, sessionId, encounterRowId)
    local bid = {
        id = SideQuest.NextId(),
        itemLink = itemLink,
        owner = myKey(),
        startedAt = now(),
        timeout = timeoutSeconds,
        sessionId = sessionId,
        encounterRowId = encounterRowId,
        responses = {},
        details = {},
        votes = {},
    }
    Loot.activeBid = bid
    markOpenIdSeen(bid.id)
    -- Broadcast failure never blocks the opener's own manual workflow (the
    -- officer window can still rank/award from responses gathered out of
    -- band, e.g. by whisper, per the existing offline fallback); it just
    -- means nobody else's client got the popup.
    local parts = { "BID_OPEN", bid.id, tostring(bid.startedAt), tostring(timeoutSeconds), itemLink }
    if #bid.id + #parts[3] + #parts[4] + #itemLink + 12 > MAX_RAW_MESSAGE_BYTES then
        parts[5] = "item:" .. itemLink:match("item:(%d+)")
    end
    local sent = sendControl(parts, "RAID")
    if not sent then
        SideQuest.Print("Could not broadcast the bid (addon messages likely blocked here, e.g. inside an instance)."
            .. " Use the officer window to award manually.")
    end
    SideQuest.Fire("SQ_BID_OPENED", bid)
    SideQuest.Fire("SQ_BID_CHANGED", bid)
    return bid
end

--- Open bidding on itemLink (officer only; see Loot.CanManage). Enqueues
-- behind the officer's own still-active bid (preserving sessionId/
-- encounterRowId captured right now; the queued entry opens automatically
-- once CloseBid advances past every bid ahead of it). A *different*
-- officer's bid that has since been abandoned (see isBidAbandoned) is
-- replaced outright instead of queued behind -- it's not ours to ever
-- resume. A different officer's still-live bid blocks this (CanManage
-- already said so, checked again here for clarity/defense in depth).
function Loot.OpenBid(itemLink, timeoutSeconds)
    if not Loot.CanManage() then
        return nil
    end
    local link = validItemLink(itemLink)
    if not link then
        return nil
    end
    timeoutSeconds = tonumber(timeoutSeconds) or 30
    if timeoutSeconds <= 0 or timeoutSeconds > MAX_BID_TIMEOUT_SECONDS or timeoutSeconds ~= math.floor(timeoutSeconds) then
        return nil
    end
    local sessionId, encounterRowId = snapshotContext()
    local existing = Loot.activeBid
    if existing then
        if existing.owner == myKey() then
            table.insert(Loot.queue, {
                itemLink = link, timeout = timeoutSeconds,
                sessionId = sessionId, encounterRowId = encounterRowId,
            })
            SideQuest.Fire("SQ_BID_CHANGED", existing)
            return nil
        end
        if not isBidAbandoned(existing) then
            return nil -- someone else's still-live bid: not ours to replace
        end
        Loot.activeBid = nil
        SideQuest.Fire("SQ_BID_CHANGED", nil)
    end
    return startBid(link, timeoutSeconds, sessionId, encounterRowId)
end

function Loot.RemoveQueued(index)
    if not Loot.CanManage() or not Loot.queue[index] then
        return false
    end
    table.remove(Loot.queue, index)
    SideQuest.Fire("SQ_BID_CHANGED", Loot.activeBid)
    return true
end

function Loot.ClearQueue()
    if not Loot.CanManage() or #Loot.queue == 0 then
        return false
    end
    Loot.queue = {}
    SideQuest.Fire("SQ_BID_CHANGED", Loot.activeBid)
    return true
end

-- Looted slots can disappear while the window stays open. Don't enqueue
-- the remaining slots again; identical drops in distinct slots still count.
local queuedSlots = {}
function Loot.OpenLootWindow()
    if not Loot.CanManage() then return 0 end
    local count = 0
    for _, item in ipairs(Loot.GetLootWindowItems()) do
        local link = validItemLink(item.link)
        if link and queuedSlots[item.slot] ~= link then
            queuedSlots[item.slot] = link
            Loot.OpenBid(link)
            count = count + 1
        end
    end
    return count
end

SideQuest.On("LOOT_CLOSED", function()
    queuedSlots = {}
end)
SideQuest.RegisterGameEvent("LOOT_CLOSED")

--- Rank the bid's own responses (never bank/council -- those aren't
-- raider self-reported) against live standings: PR/EP (+trial) per
-- character, in contract order. Pass responses are dropped by RankBids
-- (Loot.GroupFor has no group for them). Standings characters are stored
-- lowercase (the site's EP/GP service); bid responses carry the game's own
-- mixed-case "Name-Realm", so the lookup is done lowercase on both sides.
function Loot.RankedResponses(bid)
    bid = bid or Loot.activeBid
    if not bid then
        return {}
    end
    local prByChar, epByChar, trialByChar = {}, {}, {}
    for _, row in ipairs(SideQuest.Standings.GetDisplayRows()) do
        for _, char in ipairs(row.characters or {}) do
            local key = tostring(char):lower()
            prByChar[key] = row.pr or 0
            epByChar[key] = row.ep or 0
            trialByChar[key] = row.trial and true or false
        end
    end
    local entries = {}
    for character, response in pairs(bid.responses or {}) do
        local detail = (bid.details or {})[character] or {}
        local key = character:lower()
        table.insert(entries, {
            character = character,
            response = response,
            pr = prByChar[key] or 0,
            ep = epByChar[key] or 0,
            trial = trialByChar[key] or false,
            note = detail.note,
            equipped = detail.equipped,
        })
    end
    return Loot.RankBids(entries, now())
end

--- Submit (or change) the local player's own response on the active bid:
-- response is one of ms/os/alt/de/pass, note is an optional free-text
-- string (control characters and "|" stripped, cut to MAX_NOTE_BYTES) and
-- equipped is an optional array of up to two positive, whole item IDs
-- (extras and non-positive/non-integer values are dropped). Rejected
-- outright once the bid's own response window has elapsed. The broadcast
-- is sent before any local state changes: a response that fails to send
-- is not recorded locally either, so a raider is never shown as "answered"
-- when nobody else's client actually heard it. Returns a success boolean.
function Loot.SubmitBid(response, note, equipped)
    local bid = Loot.activeBid
    if not bid or not RESPONSE_KINDS[response] then
        return false
    end
    if responseWindowClosed(bid) then
        return false -- too late; the bid itself stays untouched for the award phase
    end
    local me = myKey()
    if not me then
        return false
    end
    local cleanEquipped = {}
    if type(equipped) == "table" then
        for _, v in ipairs(equipped) do
            local n = itemId(v)
            if n then table.insert(cleanEquipped, n) end
            if #cleanEquipped == 2 then break end
        end
    end
    local cleanNote = sanitizeNote(note)
    local eq1 = cleanEquipped[1] and tostring(cleanEquipped[1]) or ""
    local eq2 = cleanEquipped[2] and tostring(cleanEquipped[2]) or ""
    local sent = sendControl({ "BID_RESP", bid.id, response, eq1, eq2, cleanNote }, "RAID")
    if not sent then
        return false
    end
    bid.responses[me] = response
    bid.details[me] = { note = cleanNote ~= "" and cleanNote or nil, equipped = cleanEquipped }
    if response == "pass" then
        purgeVotesFor(bid, me)
    end
    SideQuest.Fire("SQ_BID_CHANGED", bid)
    return true
end

--- Directly record `character`'s response on the active bid without going
-- through Comm: a test/manual-override helper for code (and the officer
-- console) that already knows the response out of band. Real raider
-- responses arrive over RAID via Loot.SubmitBid/the BID_RESP handler.
function Loot.RecordResponse(character, response)
    local bid = Loot.activeBid
    if not bid then
        return
    end
    bid.responses[character] = response
    bid.details[character] = bid.details[character] or { equipped = {} }
    if response == "pass" then
        purgeVotesFor(bid, character)
    end
    SideQuest.Fire("SQ_BID_CHANGED", bid)
end

--- Toggle the local officer's advisory vote for `character` on the active
-- bid: votes for a different candidate than before change the vote,
-- voting for the same candidate again retracts it. `character` must have
-- actually responded to this bid with something other than pass -- there's
-- no candidate to vote for otherwise. The vote is sent before it's applied
-- locally (see Loot.SubmitBid): a vote nobody else heard is not cast.
-- Advisory only: it never touches GP, priority or the award itself.
function Loot.Vote(character)
    if not Loot.CanVote() then
        return false
    end
    local bid = Loot.activeBid
    if not bid then
        return false
    end
    if not character or not bid.responses[character] or bid.responses[character] == "pass" then
        return false
    end
    local voter = myKey()
    if not voter then
        return false
    end
    local newVote = character
    if bid.votes[voter] == character then
        newVote = nil -- voting the same candidate again retracts it
    end
    if not sendControl({ "BID_VOTE", bid.id, newVote or "" }, "OFFICER") then
        return false
    end
    bid.votes[voter] = newVote
    SideQuest.Fire("SQ_BID_CHANGED", bid)
    return true
end

--- Close the active bid (if any; officer only, see Loot.CanManage) and
-- advance the queue, starting the next queued bid (with its own
-- snapshotted sessionId/encounterRowId) if one is waiting. The close is
-- always applied locally even if the broadcast fails (same manual-
-- workflow fallback as OpenBid); other clients recover a dropped
-- BID_CLOSE on their own once the bid is abandoned (see isBidAbandoned).
-- Returns the bid that was just closed, or nil.
function Loot.CloseBid()
    local bid = Loot.activeBid
    if not bid or bid.owner ~= myKey() or not Loot.CanManage() then
        return nil
    end
    Loot.activeBid = nil
    sendControl({ "BID_CLOSE", bid.id }, "RAID")
    SideQuest.Fire("SQ_BID_CHANGED", nil)
    local nextItem = table.remove(Loot.queue, 1)
    if nextItem then
        startBid(nextItem.itemLink, nextItem.timeout, nextItem.sessionId, nextItem.encounterRowId)
    end
    return bid
end

-- sender arrives already normalized (Comm.lua) and from the real CHAT_MSG_ADDON
-- channel/sender fields -- never from anything embedded in payload.
SideQuest.On("SQ_COMM_MESSAGE", function(msgType, payload, sender, channel)
    if msgType ~= "BID_OPEN" and msgType ~= "BID_RESP" and msgType ~= "BID_VOTE" and msgType ~= "BID_CLOSE" then
        return
    end
    if not sender or sender == myKey() then
        return -- never trust/act on what would be our own echo
    end

    if msgType == "BID_OPEN" then
        if channel ~= "RAID" then
            return
        end
        local id, startedAtStr, timeoutStr, link = payload:match("^(.-)|(%-?%d+)|(%-?%d+)|(.*)$")
        if not id or id == "" or #id > 80 or #link > MAX_ITEM_LINK_BYTES or not validItemLink(link) then
            return
        end
        if seenOpenIds[id] then
            return -- a replay of an id already opened/accepted (ours or someone else's)
        end
        local startedAt, timeout = tonumber(startedAtStr), tonumber(timeoutStr)
        if not startedAt or not timeout then
            return
        end
        if timeout <= 0 or timeout > MAX_BID_TIMEOUT_SECONDS then
            return -- an invalid/negative/huge duration
        end
        if startedAt < 0 or startedAt > now() + OPEN_CLOCK_SKEW_SECONDS then
            return -- an invalid/future start time
        end
        if now() >= startedAt + timeout then
            return -- a stale/expired/replayed open, ignored
        end
        if not isAuthorizedRemoteOpener(sender) then
            return
        end
        local existing = Loot.activeBid
        if existing then
            if existing.id == id then
                return -- the currently active bid resent: a no-op, never reset its state
            end
            if existing.owner ~= sender and not isBidAbandoned(existing) then
                return -- a live bid from a different, still-valid owner: don't clobber it
            end
        end
        markOpenIdSeen(id)
        Loot.activeBid = {
            id = id,
            itemLink = link,
            owner = sender,
            startedAt = startedAt,
            timeout = timeout,
            sessionId = nil, -- raiders never award; only the opener's own copy tracks the raid night
            encounterRowId = nil,
            responses = {},
            details = {},
            votes = {},
        }
        SideQuest.Fire("SQ_BID_POPUP", link, timeout, sender)
        SideQuest.Fire("SQ_BID_CHANGED", Loot.activeBid)
    elseif msgType == "BID_RESP" then
        if channel ~= "RAID" then
            return
        end
        local bid = Loot.activeBid
        if not bid then
            return
        end
        if responseWindowClosed(bid) then
            return -- arrived after the response window closed; the bid itself stays untouched
        end
        local bidId, response, eq1, eq2, rawNote = payload:match("^(.-)|([%a]+)|(%d*)|(%d*)|(.*)$")
        if not bidId or bidId ~= bid.id or not RESPONSE_KINDS[response] then
            return -- stale/wrong-session or malformed response, ignored
        end
        local equipped = {}
        local n1, n2 = itemId(eq1), itemId(eq2)
        if n1 then
            table.insert(equipped, n1)
        end
        if n2 then
            table.insert(equipped, n2)
        end
        local note = sanitizeNote(rawNote)
        bid.responses[sender] = response
        bid.details[sender] = { note = (note ~= "" and note or nil), equipped = equipped }
        if response == "pass" then
            purgeVotesFor(bid, sender)
        end
        SideQuest.Fire("SQ_BID_CHANGED", bid)
    elseif msgType == "BID_VOTE" then
        if channel ~= "OFFICER" then
            return
        end
        if not unitForCharacter(sender) then
            return -- votes only count from a current raid/party member
        end
        local bid = Loot.activeBid
        if not bid then
            return
        end
        local bidId, candidate = payload:match("^(.-)|(.*)$")
        if not bidId or bidId ~= bid.id then
            return -- stale/wrong-session vote, ignored
        end
        if candidate == "" then
            bid.votes[sender] = nil
        elseif bid.responses[candidate] and bid.responses[candidate] ~= "pass" then
            bid.votes[sender] = candidate
        else
            return -- a vote for a non-candidate or a pass, ignored
        end
        SideQuest.Fire("SQ_BID_CHANGED", bid)
    elseif msgType == "BID_CLOSE" then
        if channel ~= "RAID" then
            return
        end
        local bid = Loot.activeBid
        if not bid or bid.id ~= payload then
            return
        end
        if sender ~= bid.owner then
            return -- only the bid's own owner may close it remotely
        end
        Loot.activeBid = nil
        SideQuest.Fire("SQ_BID_CHANGED", nil)
    end
end)

SideQuest.RegisterSlash("bid", function(rest)
    if rest == "" then
        SideQuest.Print("Usage: /sq bid <itemlink>")
        return
    end
    if Loot.CanManage() then
        Loot.OpenBid(rest)
    else
        -- a raider pasting a link they want to bid on outside the loot
        -- window: just submit a main-spec bid intent for officers to see
        SideQuest.Fire("SQ_RAIDER_BID_REQUEST", rest, SideQuest.NormalizeUnit("player"))
    end
end, "officers: open bidding on an item link (e.g. one traded after pickup)")

SideQuest.RegisterSlash("undo", function(rest)
    local id = rest:match("^%S+")
    if not id then
        SideQuest.Print("Usage: /sq undo <id>")
        return
    end
    if not (Loot.Undo(id) or SideQuest.Recorder.Undo(id)) then
        SideQuest.Print("No matching row for " .. id)
    end
end, "undo an EP/GP award by id")

return Loot
