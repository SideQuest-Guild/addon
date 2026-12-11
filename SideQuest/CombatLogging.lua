-- SideQuest/CombatLogging.lua
-- Auto-starts the Advanced Combat Log in raids (and, if enabled, 5-player
-- dungeons) so after-pull reviews work the moment a pull ends, without
-- anyone typing /combatlog. Forever gives addons no CLEU: this never reads
-- the log, only switches the client's log writer and the
-- advancedCombatLogging CVar, the same thing typing /combatlog does.
--
-- The retry schedule and state-tracking approach below -- LoggingCombat()'s
-- own read lags a real toggle by several seconds; Forever silently ignores
-- a start for ~10s after a loading screen; each retry while already
-- logging only writes another COMBAT_LOG_VERSION header into the same
-- file, so retrying is always safe -- is adapted from
-- FangYuanWoW/forever-logs-companion (MIT):
-- https://github.com/FangYuanWoW/forever-logs-companion

SideQuest = SideQuest or {}
SideQuest.CombatLogging = {}
local CL = SideQuest.CombatLogging

--------------------------------------------------------------------------
-- "Is it logging right now?" -- trust our own last call for a while, since
-- the client's own report lags a real toggle by several seconds.
--------------------------------------------------------------------------

local KNOWN_FOR = 35 -- seconds; longer than the last start retry below
local known -- true / false / nil: our best guess, nil until we've ever called
local knownAt = 0

local function nowClock()
    return (GetTime and GetTime()) or 0
end

local function setKnown(state)
    known = state
    knownAt = nowClock()
end

--- The client's own (laggy) report of whether combat is being logged.
function CL.ClientReportsLogging()
    local ok, on = pcall(LoggingCombat)
    return ok and on and true or false
end

--- Best current guess: our own recent call if we have one, the client's
-- report otherwise.
function CL.IsLogging()
    if known ~= nil and nowClock() - knownAt < KNOWN_FOR then
        return known
    end
    return CL.ClientReportsLogging()
end

-- Direct call; not a toggle (unlike /combatlog), prints nothing itself.
local function setLogging(on)
    local ok = pcall(LoggingCombat, on)
    if ok then
        setKnown(on)
    else
        setKnown(CL.ClientReportsLogging())
    end
    return ok
end
CL.SetLogging = setLogging

--------------------------------------------------------------------------
-- State: whether a session this code itself started is running
--------------------------------------------------------------------------

CL.startedByUs = false -- never stop a session the player or another addon started
CL.startedAt = nil
CL.lastKind = nil -- the instance kind (raid/dungeon) last acted on

--- Test-only: resets module state between tests.
function CL.ResetState()
    known = nil
    knownAt = 0
    CL.startedByUs = false
    CL.startedAt = nil
    CL.lastKind = nil
end

--------------------------------------------------------------------------
-- Advanced Combat Logging CVar: without it, an uploaded log has no specs,
-- gear or item levels (no COMBATANT_INFO).
--------------------------------------------------------------------------

local function ensureAdvancedLogging()
    if not (GetCVar and SetCVar) then
        return
    end
    if GetCVar("advancedCombatLogging") == "1" then
        return
    end
    pcall(SetCVar, "advancedCombatLogging", 1)
end
CL.EnsureAdvancedLogging = ensureAdvancedLogging

--------------------------------------------------------------------------
-- Start, retried until the client confirms
--------------------------------------------------------------------------

-- Delay (seconds) of each retry after the initial call, if the client still
-- hasn't confirmed logging is on. The last entry also ends the wait and
-- warns if logging never confirmed.
local START_RETRIES = { 3, 6, 10, 15, 20, 30 }
local CONFIRM_GRACE = 8 -- the client's own read lags a real start by ~5s

--- Starts combat logging for a pull review, turning on Advanced Combat
-- Logging first. Does nothing if something is already logging (ours
-- across zones, started by the player, or another addon). Prints a short
-- chat note once the call succeeds, and a warning if the client never
-- confirms logging turned on after the retries above.
function CL.Start()
    ensureAdvancedLogging()
    if CL.IsLogging() then
        return
    end

    if not setLogging(true) then
        SideQuest.Print("|cffff5555Combat logging could not be started.|r Type /combatlog to start it yourself.")
        return
    end

    CL.startedByUs = true
    CL.startedAt = (GetServerTime and GetServerTime()) or 0
    SideQuest.Print("Combat logging on for pull reviews.")

    if not C_Timer then
        return -- headless: nothing left to schedule
    end

    local done = false
    local function confirmed()
        if done then
            return true
        end
        if known == false then -- stopped meanwhile (e.g. we left the instance)
            done = true
            return true
        end
        if CL.ClientReportsLogging() then
            done = true
            return true
        end
        return false
    end

    for _, delay in ipairs(START_RETRIES) do
        C_Timer.After(delay, function()
            if confirmed() then
                return
            end
            pcall(LoggingCombat, true)
        end)
    end

    C_Timer.After(START_RETRIES[#START_RETRIES] + CONFIRM_GRACE, function()
        if confirmed() then
            return
        end
        SideQuest.Print("|cffff5555Combat logging may not have started.|r Type /combatlog to start it yourself.")
    end)
end

--- Stops combat logging, but only a session this code itself started.
-- Never touches logging the player or another addon turned on.
function CL.Stop()
    if not CL.startedByUs then
        return
    end
    setLogging(false)
    CL.startedByUs = false
    CL.startedAt = nil
end

--------------------------------------------------------------------------
-- Zone gating: raids always (settings.autoCombatLog), 5-player dungeons
-- only when settings.autoCombatLogDungeons is also on (default off).
--------------------------------------------------------------------------

--- "raid", "dungeon", or nil (not in an instance SideQuest watches).
function CL.InstanceKind()
    local inInstance, instanceType = IsInInstance()
    if not inInstance then
        return nil
    end
    if instanceType == "raid" then
        return "raid"
    end
    if instanceType == "party" then
        return "dungeon"
    end
    return nil
end

local function wantedHere(kind)
    if kind == "raid" then
        return SideQuestDB.settings.autoCombatLog
    end
    if kind == "dungeon" then
        return SideQuestDB.settings.autoCombatLogDungeons
    end
    return false
end

--- Re-checks the current instance and starts/stops logging as needed. Safe
-- to call repeatedly; only acts when the instance kind actually changed
-- since the last call (so it doesn't re-ask on every unrelated event).
function CL.Check()
    local kind = CL.InstanceKind()
    if kind == CL.lastKind then
        return
    end
    CL.lastKind = kind
    if kind then
        if wantedHere(kind) then
            CL.Start()
        end
    else
        CL.Stop()
    end
end

--------------------------------------------------------------------------
-- Event wiring + status command
--------------------------------------------------------------------------

SideQuest.On("PLAYER_ENTERING_WORLD", function()
    CL.Check()
end)

SideQuest.RegisterSlash("log", function()
    local onNow = CL.IsLogging()
    local acl = (GetCVar and GetCVar("advancedCombatLogging") == "1") or false
    local who
    if not onNow then
        who = "nobody"
    elseif CL.startedByUs then
        who = "SideQuest"
    else
        who = "something else (you, or another addon)"
    end
    SideQuest.Print("Combat logging: " .. (onNow and "on" or "off")
        .. ". Advanced Combat Logging: " .. (acl and "on" or "off")
        .. ". Started by: " .. who .. ".")
end, "log - combat logging status (on/off, Advanced Combat Logging, who started it)")

return CL
