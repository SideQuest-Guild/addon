-- SideQuest/Herald.lua
-- The SideQuest Herald, the guild's weekly newsletter (sidequest-guild.com/weekly/). The issue
-- rides the existing SQI1 v2 import contract as an optional "herald" field: an officer's import
-- (Sync.ApplyImport) and every member's own ROSTERPUB broadcast (Sync.lua's "SQ_COMM_MESSAGE"
-- handler) both feed it through Herald.AcceptIssue, which keeps the newest week seen and never
-- rolls back to an absent or older one. SideQuest itself never makes a web API call.

SideQuest = SideQuest or {}
SideQuest.Herald = {}
local Herald = SideQuest.Herald

Herald.SITE_URL = "https://sidequest-guild.com"

--- The newest issue this client knows about (from an officer's import or the guild's broadcast),
-- or nil before any import has carried one.
function Herald.Latest()
    return SideQuestDB.guild.herald
end

--- Accepts `issue` (the v2 import's or ROSTERPUB's optional "herald" field) as the newest one this
-- client knows, but never replaces a newer week with one that's absent or older -- a payload from
-- before this field existed, or a stale cached import, must never roll back what's already stored.
function Herald.AcceptIssue(issue)
    if type(issue) ~= "table" or type(issue.week) ~= "string" or not issue.week:match("^%d%d%d%d%-%d%d%-%d%d$") then
        return
    end
    local current = SideQuestDB.guild.herald
    -- A correction replaces this week's copy without resetting the read badge.
    if not current or not current.week or issue.week > current.week
        or (issue.week == current.week and (tonumber(issue.revision) or 1) > (tonumber(current.revision) or 1)) then
        SideQuestDB.guild.herald = issue
        SideQuest.Fire("SQ_HERALD_UPDATED")
    end
end

--- The permanent link to an issue's page on the site: sidequest-guild.com/weekly/?week=YYYY-MM-DD.
function Herald.PermaLink(week)
    return Herald.SITE_URL .. "/weekly/?week=" .. tostring(week)
end

--- The minimap badge is shared by the account's characters, like the cached issue.
function Herald.IsUnread(issue)
    return issue ~= nil and issue.week ~= nil and SideQuestDB.herald.seenWeek ~= issue.week
end

--- Remember the edition the player opened.
function Herald.MarkSeen(issue)
    if issue and issue.week then
        SideQuestDB.herald.seenWeek = issue.week
    end
end

-- Guild broadcasts are not signed. Never offer a script, chat message, or
-- inventory command for copying, even if someone sends a bogus edition.
local commands = {
    cast = true, stopcasting = true, stopattack = true, assist = true, targetenemy = true,
    focus = true, dismount = true, cancelform = true, follow = true, petattack = true, rc = true,
}
local function safeMacro(code)
    if type(code) ~= "string" or #code > 255 or not code:match("^/") or code:find("[|%z\r]") then
        return false
    end
    for line in code:gmatch("[^\n]+") do
        if not commands[line:match("^/(%S+)")] then return false end
    end
    return true
end

--- `issue.macros` filtered to the player's own class plus every "General" macro, in the order the
-- issue lists them -- never another class's macro, so there's nothing to skip past. Returns {} for
-- no issue or no match.
function Herald.MacrosForPlayer(issue)
    local out = {}
    if not issue or not issue.macros then
        return out
    end
    local class, token
    if UnitClass then class, token = UnitClass("player") end
    for _, macro in ipairs(issue.macros) do
        if safeMacro(macro.code) and (macro.wow_class == "General" or macro.wow_class == class
            or (token and type(macro.wow_class) == "string" and macro.wow_class:upper() == token)) then
            table.insert(out, macro)
        end
    end
    return out
end

-- The Companion import and guild broadcast can arrive after the loading screen.
-- Dismissing the seal suppresses repeat deliveries this login, not the unread badge.
local loggedIn, offeredWeek
local function deliver()
    local issue = Herald.Latest()
    if not loggedIn or not Herald.IsUnread(issue) or offeredWeek == issue.week then return end
    offeredWeek = issue.week
    SideQuest.WhenOutOfCombat(function()
        local latest = Herald.Latest()
        if Herald.IsUnread(latest) and latest.week == issue.week then SideQuest.Fire("SQ_SHOW_HERALD") end
    end)
end

SideQuest.On("PLAYER_ENTERING_WORLD", function(initialLogin, reloading)
    if not initialLogin or reloading then return end
    loggedIn, offeredWeek = true, nil
    deliver()
end)
SideQuest.On("SQ_HERALD_UPDATED", deliver)

SideQuest.RegisterSlash("herald", function()
    SideQuest.Fire("SQ_SHOW_HERALD")
end, "herald - open this week's SideQuest Herald")

return Herald
