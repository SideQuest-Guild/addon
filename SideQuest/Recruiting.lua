-- SideQuest/Recruiting.lua
-- The site's recruitment drives and all-time recruiter stats (contract GameImportRecruiting). Officers get it from
-- the site's import; everyone else from an officer's standings broadcast (Standings.lua), exactly like Events.lua.
-- Officers and the Guild Master are left out everywhere upstream (the site is the source of truth); there is
-- nothing to filter here.

SideQuest = SideQuest or {}
SideQuest.Recruiting = {}
local Recruiting = SideQuest.Recruiting

local function now()
    return GetServerTime and GetServerTime() or 0
end

--- The raw contract shape: { drives = {}, recruiters = {}, officer_recruits = 0 }.
function Recruiting.Get()
    return SideQuestDB.recruiting or {}
end

--- Whether recruiting data ever reached this addon (an import or an officer's broadcast).
function Recruiting.EverReceived()
    return (SideQuestDB.recruitingAt or 0) > 0
end

--- Store the site's recruiting data from an import or an officer's broadcast.
function Recruiting.Load(data, generatedAt)
    SideQuestDB.recruiting = data or {}
    SideQuestDB.recruitingAt = generatedAt or now()
    SideQuest.Fire("SQ_RECRUITING_UPDATED")
end

--- Drives newest first (contract order, cap 12).
function Recruiting.Drives()
    return Recruiting.Get().drives or {}
end

--- All-time recruiters, sorted by the contract's order (qualified desc, wins desc, joined desc, invited desc, name
-- asc), cap 25.
function Recruiting.Recruiters()
    return Recruiting.Get().recruiters or {}
end

--- All-time recruits invited by officers (footnote only; they never appear in drives/recruiters).
function Recruiting.OfficerRecruits()
    return Recruiting.Get().officer_recruits or 0
end

--- The default drive to show: the live one, else the newest (drives are already newest first).
function Recruiting.DefaultDrive()
    local drives = Recruiting.Drives()
    for _, d in ipairs(drives) do
        if d.state == "live" then
            return d
        end
    end
    return drives[1]
end

function Recruiting.FindDrive(eventId)
    for _, d in ipairs(Recruiting.Drives()) do
        if d.event_id == eventId then
            return d
        end
    end
    return nil
end

--- 1-based index into a live drive's `daily_invites`/`daily_joins` for today (UTC-day offset from `starts_at`),
-- nil when the drive isn't live or today falls outside its daily arrays (before the drive starts, or the arrays
-- were capped at 31 days).
function Recruiting.DriveTodayIndex(drive, t)
    if not drive or drive.state ~= "live" then
        return nil
    end
    t = t or now()
    local count = drive.daily_invites and #drive.daily_invites or 0
    local dayIndex = math.floor((t - (drive.starts_at or t)) / 86400) + 1
    if dayIndex < 1 or dayIndex > count then
        return nil
    end
    return dayIndex
end

--- A percentage of `num`/`den`, rounded to the nearest integer; 0 when `den` is 0 or missing (never divides by
-- zero, e.g. a drive with no invites yet).
function Recruiting.Pct(num, den)
    if not den or den == 0 then
        return 0
    end
    return math.floor((num or 0) / den * 100 + 0.5)
end

--- All-time stat tiles: drives run, recruits invited, joined (and its % of invited), qualified (and its % of
-- joined), gold won, all summed from `recruiters` (officers already left out by the site).
function Recruiting.AllTimeStats()
    local invited, joined, qualified, wonCopper = 0, 0, 0, 0
    for _, r in ipairs(Recruiting.Recruiters()) do
        invited = invited + (r.invited or 0)
        joined = joined + (r.joined or 0)
        qualified = qualified + (r.qualified or 0)
        wonCopper = wonCopper + (r.won_copper or 0)
    end
    return {
        drives = #Recruiting.Drives(),
        invited = invited,
        joined = joined,
        joinedPct = Recruiting.Pct(joined, invited),
        qualified = qualified,
        qualifiedPct = Recruiting.Pct(qualified, joined),
        wonCopper = wonCopper,
    }
end

--- A drive's funnel: invited -> joined -> still counting -> qualified, with disqualified (and the officer share of
-- it) shown alongside.
function Recruiting.DriveFunnel(drive)
    local t = (drive and drive.totals) or {}
    return {
        invited = t.invited or 0,
        joined = t.joined or 0,
        counting = t.counting or 0,
        qualified = t.qualified or 0,
        disqualified = t.disqualified or 0,
        officer = t.officer or 0,
    }
end

return Recruiting
