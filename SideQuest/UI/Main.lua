-- SideQuest/UI/Main.lua
-- The Guild Sheet: one movable, resizable window with section and page tabs.
-- Visual authority: sidequest-guild/website/DESIGN.md
-- (night blue, chamfered chamber framing, ribbon headings, class/quality
-- colours paired with text, no unicode icons, no eyebrow labels), carried
-- in Forever's own chamfered Camelot window chrome (UI/Skin.lua).
-- See .impeccable/surfaces/sidequest-ui-main-lua.md for the direction contract.

SideQuest = SideQuest or {}
SideQuest.UI = SideQuest.UI or {}
local UI = SideQuest.UI

if not CreateFrame then
    return UI -- headless (no Blizzard UI environment); nothing to build
end

--------------------------------------------------------------------------
-- Visual chrome lives in UI/Skin.lua (loads first, see SideQuest.toc):
-- colors, fonts, the chamfered chamber/ribbon/button/field-well/scroll/tab
-- builders, the native window chrome and the motion helpers. Main.lua
-- only adds the app-domain vocabulary on top of it (class/quality/role
-- colors, the news icon map, item resolution) -- never a second copy of
-- any chrome primitive.
--------------------------------------------------------------------------

local C = UI.Colors
local setColor = UI.SetColor
local makeFontString = UI.MakeFontString
local shade = UI.Shade
local hairline = UI.Hairline
local trackedCaps = UI.TrackedCaps
local MEDIA_TEX = UI.MediaTex
local FONT_DISPLAY, FONT_BODY, FONT_BODY_ITALIC = UI.FontDisplay, UI.FontBody, UI.FontBodyItalic
local createButton = UI.CreateButton
local skinEditBox = UI.SkinEditBox
local createLinkBox = UI.CreateLinkBox
local createCheckbox = UI.CreateCheckbox
local createChamber = UI.CreateChamber
local createRibbon = UI.CreateRibbon
local createSubHeading = UI.CreateSubHeading
local buildScroll = UI.BuildScroll
local setScrollContentHeight = UI.SetScrollContentHeight

-- Role swatch colors (tiny marker next to text -- never the only carrier,
-- a role word always follows). DESIGN.md has no dedicated role palette, so
-- these are chosen to stay distinct from class/quality tokens.
local ROLE_COLOR = {
    tank = { 0.42, 0.56, 0.86, 1 },
    healer = { 0.35, 0.82, 0.46, 1 },
    dps = { 0xa8 / 255, 0x84 / 255, 0x49 / 255, 1 },
}
local ROLE_WORD = { tank = "Tank", healer = "Healer", dps = "DPS" }

-- Standard WoW class colors; Shaman/Warlock lifted per DESIGN.md "lifted to read on night".
local CLASS_COLOR = {
    WARRIOR = { 0.78, 0.61, 0.43 }, PALADIN = { 0.96, 0.55, 0.73 }, HUNTER = { 0.67, 0.83, 0.45 },
    ROGUE = { 1, 0.96, 0.41 }, PRIEST = { 1, 1, 1 }, SHAMAN = { 0.3, 0.55, 1 },
    MAGE = { 0.41, 0.8, 0.94 }, WARLOCK = { 0.64, 0.56, 0.85 }, DRUID = { 1, 0.49, 0.04 },
}
local CLASS_WORD = {
    WARRIOR = "Warrior", PALADIN = "Paladin", HUNTER = "Hunter", ROGUE = "Rogue",
    PRIEST = "Priest", SHAMAN = "Shaman", MAGE = "Mage", WARLOCK = "Warlock", DRUID = "Druid",
}
local QUALITY_COLOR = {
    [0] = { 0.62, 0.62, 0.62 }, [1] = { 1, 1, 1 }, [2] = { 0.12, 1, 0 },
    [3] = { 0, 0.44, 0.87 }, [4] = { 0.64, 0.21, 0.93 }, [5] = { 1, 0.5, 0 },
}

-- Directory view fallbacks, used only while SideQuest.Data (Data.lua) has
-- not yet populated its tables: a static profession name list (so the
-- Crafters > Professions picker always has something to cycle through)
-- and one placeholder craft cooldown so the Cooldowns view has a shape to
-- show before Data.COOLDOWNS exists. Real data always wins when present.
local PROFESSION_FALLBACK = {
    "Alchemy", "Blacksmithing", "Enchanting", "Engineering", "Herbalism",
    "Inscription", "Jewelcrafting", "Leatherworking", "Mining", "Skinning",
    "Tailoring", "Cooking", "Fishing", "First Aid",
}
local COOLDOWN_FALLBACK = {
    { key = "transmute", label = "Transmute", profession = "Alchemy" },
    { key = "mooncloth", label = "Mooncloth", profession = "Tailoring" },
}
local STANDING_WORD = {
    [1] = "Hated", [2] = "Hostile", [3] = "Unfriendly", [4] = "Neutral",
    [5] = "Friendly", [6] = "Honored", [7] = "Revered", [8] = "Exalted",
}

-- The five directory sections settings.share toggles, in docs/directory
-- .md's table order, each with the one plain sentence the Sharing
-- checklist shows next to it.
local SHARE_SECTIONS = {
    { key = "prof", label = "Professions", sentence = "Shares your professions, skill levels and known recipes." },
    { key = "char", label = "Character", sentence = "Shares your level, spec, item level, attunements and tracked reputations." },
    { key = "cd", label = "Cooldowns", sentence = "Shares your craft cooldowns and when each is ready." },
    { key = "market", label = "Market", sentence = "Shares what you sell, your standing buy offers and your requests." },
    { key = "stock", label = "Stock", sentence = "Shares the crafting materials you hold in bags and bank." },
}

-- Imported class tokens may arrive lowercase from the site (contract v2
-- `members[].class`, `events[].signups[].role`'s sibling `class`); every
-- CLASS_COLOR/CLASS_WORD lookup goes through this so case never hides the
-- colour, in or out of game.
local function classKey(className)
    if type(issecretvalue) == "function" and issecretvalue(className) then
        return nil
    end
    return className and className:upper() or nil
end

-- News item "kind" -> a game atlas/texture icon + a fallback swatch color
-- (the shipped texture is a Blizzard file path the preview renderer can't
-- fetch; the swatch keeps every kind visually distinct there too). Never
-- the unicode "!"/"?" glyphs DESIGN.md's quest-log uses for events -- those
-- are reserved for open/closed sign-ups, not news kinds.
-- Game atlases per news kind (Forever art). Loot shows the item's own icon in
-- a quality-tinted frame instead, see setNewsIcon.
local NEWS_ICON = {
    boss_kill = "DungeonSkull",
    first_kill = "VignetteKillElite",
    announcement = "communities-icon-notification",
    level = "LevelUp-Dot-Gold",
    joined = "socialqueuing-icon-group",
    badge = "UI-Achievement-Shield-1",
}
local LOOT_ICON_FALLBACK = "Interface\\Icons\\INV_Misc_Bag_08"
local NEWS_KIND_WORD = {
    boss_kill = "Boss kill", first_kill = "First kill", loot = "Loot", announcement = "Announcement",
    level = "Level up", joined = "Joined", badge = "Badge",
}
--- Site EventKind -> display label (events.py EVENT_KIND_LABELS), shown next
-- to each event's date/time on the Events tab.
local EVENT_KIND_LABELS = {
    raid = "Raid", dungeon = "Dungeon", world_boss = "World Boss", leveling = "Leveling",
    pvp = "PvP", social = "Social", transmog = "Transmog", other = "Other", recruitment = "Recruitment Drive",
}
-- Site ROLE_KINDS (events.py): only these events carry tank/healer/dps sign-ups and can be
-- raid-invited or placed into groups; the rest take a bare going/maybe/can't RSVP.
local ROLE_KINDS = { raid = true, dungeon = true, world_boss = true }
-- Site NO_SIGNUP_KINDS (events.py): recruitment drives take no sign-up at all (the site rejects one); the Events
-- tab shows the drive's dates and the recruiting rules line instead of answer buttons.
local NO_SIGNUP_KINDS = { recruitment = true }
-- The site's rules line, shown in place of sign-up controls for a drive.
local RECRUITMENT_RULES_LINE = "Invite new players to the guild. Whoever brings in the most recruits who stay 7 days "
    .. "and reach level 10 wins 10g, and ties each win 10g. Payouts go out a week after the drive ends."
-- Why a drive recruit doesn't count (site DriveRecruitReason), as the site's drive page words it.
local DRIVE_REASON_TEXT = {
    returning = "was in the guild before", own_alt = "inviter's own alt", left = "left during the week",
    low_level = "below level 10", never_joined = "never joined", officer = "invited by an officer",
}
local DRIVE_SHOWN_LEADERS, DRIVE_SHOWN_RECRUITS = 5, 8
local DRIVE_LINE_HEIGHT = 14

local function driveRecruitState(r, t)
    if r.status == "qualified" then
        return "qualified"
    elseif r.status == "counting" then
        if not r.qualifies_at then
            return "potential"
        end
        local days = math.max(0, math.ceil((r.qualifies_at - t) / 86400))
        return string.format("potential, %d day%s left", days, days == 1 and "" or "s")
    elseif r.status == "disqualified" then
        return "doesn't count: " .. (DRIVE_REASON_TEXT[r.reason] or DRIVE_REASON_TEXT.left)
    end
    return "invited, not joined yet"
end

--- A drive's leaderboard and recruits as text lines, from the import's `recruitment` block. "Potential" recruits
-- joined and are still inside their 7 days; the leader(s) with the most qualified recruits are marked.
local function driveLines(evt, t)
    local drive = evt.recruitment
    if type(drive) ~= "table" then
        return { "The leaderboard comes with the next site import." }
    end
    local lines = { "Leaderboard" }
    local leaders = drive.leaders or {}
    if #leaders == 0 then
        lines[#lines + 1] = "   No invites yet."
    end
    local top = 0
    for _, l in ipairs(leaders) do
        top = math.max(top, l.qualified or 0)
    end
    for i = 1, math.min(#leaders, DRIVE_SHOWN_LEADERS) do
        local l = leaders[i]
        lines[#lines + 1] = string.format("   %d. %s: %d qualified, %d potential, %d invited%s", i,
            tostring(l.inviter), l.qualified or 0, l.counting or 0, l.invited or 0,
            (top > 0 and l.qualified == top) and "  (leading)" or "")
    end
    if #leaders > DRIVE_SHOWN_LEADERS then
        lines[#lines + 1] = string.format("   +%d more", #leaders - DRIVE_SHOWN_LEADERS)
    end
    local recruits = drive.recruits or {}
    if #recruits > 0 then
        lines[#lines + 1] = "Recruits"
        for i = 1, math.min(#recruits, DRIVE_SHOWN_RECRUITS) do
            local r = recruits[i]
            lines[#lines + 1] = string.format("   %s (invited by %s): %s", tostring(r.recruit), tostring(r.inviter),
                driveRecruitState(r, t))
        end
        if #recruits > DRIVE_SHOWN_RECRUITS then
            lines[#lines + 1] = string.format("   +%d more at sidequest-guild.com", #recruits - DRIVE_SHOWN_RECRUITS)
        end
    end
    if (SideQuestDB.eventsAt or 0) > 0 then
        lines[#lines + 1] = "As of " .. date("%a %b %d, %H:%M", SideQuestDB.eventsAt)
    end
    return lines
end

local WINDOW_MIN_W, WINDOW_MIN_H = 700, 480
local WINDOW_DEFAULT_W, WINDOW_DEFAULT_H = 860, 560
-- The layout is drawn in 860x560 units with 10-13 pt Garamond, which reads
-- small next to the game's own Friz Quadrata windows; 1.25 brings it to the
-- size of Blizzard and big addon option windows. /sq scale changes it.
local WINDOW_DEFAULT_SCALE, WINDOW_SCALE_MIN, WINDOW_SCALE_MAX = 1.25, 0.75, 2
-- room for the tab row hanging below the frame and the crest above it
local WINDOW_OVERHANG_H = 50

-- Non-member join window (contract: website/Discord links, how to join).
local JOIN_W, JOIN_H = 480, 420
local WEBSITE_URL = "https://sidequest-guild.com/"
local DISCORD_URL = "https://discord.gg/nwncP7H9Hh"

-- View as (GM-only UI preview, Core.lua SQ.SetViewAs/ViewAs): display label
-- per role, and the role the "View as" buttons cycle through.
local VIEW_AS_LABEL = { nonmember = "Non-member", member = "Member", officer = "Officer" }
local VIEW_AS_ROLES = { "nonmember", "member", "officer" }

-- Keep saved page keys independent of their location in the two-level menu.
local OFFICER_TAB = "Console"
local TABS = { "You", "Guild", "Raids", "Crafters", "Market", OFFICER_TAB }
local SECTIONS = {
    Guild = { "Guild", "News", "Events", "Recruiting" },
    Raids = { "Reserves", "PUG Loot", "Ledger", "Pulls", "Raid Night", "Loot" },
    Console = { "Roster", "Recruits", "Payouts", "Bank", "Announce", "Sync", "Debug" },
}
local PAGE_LABELS = {
    Guild = "Members", Loot = "Loot Council", Ledger = "Points & Loot",
    Roster = "Roster tools",
}
local CRAFTERS_SUBTABS = { "Professions", "Cooldowns", "Search" }
local MARKET_SUBTABS = { "Browse", "Mine" }
-- "Mine" is the posting/editing form; shown to members as "Post & manage" so
-- nothing user-facing ever reads the internal key (PAGE_LABELS pattern).
local MARKET_LABELS = { Mine = "Post & manage" }

local function now()
    return GetServerTime and GetServerTime() or 0
end

--- "First-Surname" -> "First Surname" on Forever (CHARACTERNAME_SURNAME_SEPARATOR
-- is a space, not a realm separator -- Forever has no realms); elsewhere
-- "Name-Realm" -> "Name" when the realm matches the player's own
-- (DESIGN.md/finding: realm only shown when it differs from yours). Falls
-- back to the full string when there's no "-" to split.
local function displayName(character)
    if not character then
        return ""
    end
    -- Roster.lua already guards GetGuildRosterInfo's name through
    -- SideQuest.Unsecret before it reaches SavedVariables, but this stays
    -- defensive so an unreadable character never breaks the %- pattern
    -- match below or blanks the row silently -- it says so instead
    -- (PRODUCT.md principle 3).
    if type(issecretvalue) == "function" and issecretvalue(character) then
        return "Unknown"
    end
    if SideQuest.IsForever and SideQuest.IsForever() then
        -- The canonical key IS the link form (CHARACTERNAME_LINK_SEPARATOR
        -- = "-"); showing it as typed (CHARACTERNAME_SURNAME_SEPARATOR =
        -- " ") matches how every other Forever UI displays character names.
        local first, surname = character:match("^(.-)%-(.+)$")
        if first then
            return first .. " " .. surname
        end
        return character
    end
    local name, realm = character:match("^(.-)%-(.+)$")
    if not name then
        return character
    end
    local myRealm = GetNormalizedRealmName and GetNormalizedRealmName()
    if myRealm and realm == myRealm then
        return name
    end
    return character
end
UI.DisplayName = displayName

local INVTYPE_WORD = {
    INVTYPE_HEAD = "Head", INVTYPE_CHEST = "Chest", INVTYPE_ROBE = "Chest", INVTYPE_LEGS = "Legs",
    INVTYPE_SHOULDER = "Shoulder", INVTYPE_HAND = "Hands", INVTYPE_WAIST = "Waist", INVTYPE_FEET = "Feet",
    INVTYPE_NECK = "Neck", INVTYPE_WRIST = "Wrist", INVTYPE_CLOAK = "Back", INVTYPE_FINGER = "Ring",
    INVTYPE_HOLDABLE = "Held in off-hand", INVTYPE_SHIELD = "Shield", INVTYPE_TRINKET = "Trinket",
    INVTYPE_WEAPON = "One-Hand", INVTYPE_WEAPONMAINHAND = "Main Hand", INVTYPE_WEAPONOFFHAND = "Off Hand",
    INVTYPE_2HWEAPON = "Two-Hand", INVTYPE_RANGED = "Ranged", INVTYPE_RANGEDRIGHT = "Ranged",
    INVTYPE_THROWN = "Thrown", INVTYPE_RELIC = "Relic",
}

--- Parse an item id out of either a bare id or an "item:<id>[:...]" link
-- string (Comm/Loot pass the raw contract link, not a full |c|H|h hyperlink).
local function parseItemId(itemLink)
    if not itemLink then
        return nil
    end
    return tonumber(itemLink) or tonumber(tostring(itemLink):match("item:(%d+)"))
end

--- The item ID typed or shift-clicked into an item box: an ID, a link or a
-- name the client knows.
local function parseItemInput(box)
    local text = box:GetText()
    if SideQuest.Market and SideQuest.Market.ParseItemArg then
        return SideQuest.Market.ParseItemArg(text)
    end
    return parseItemId(text)
end

-- Editors with multiple targets (Market, Loot Council) require focus. A page
-- with a single item field can opt in to unfocused shift-clicks with a handler.
local itemLinkBoxes = {}
local function acceptItemLinks(box, onLink)
    itemLinkBoxes[box] = onLink or false
end
-- Forever has no ChatEdit_InsertLink global; ChatFrameUtil.InsertLink is the
-- Mainline 12.x function HandleModifiedItemClick calls.
local function onInsertLink(link)
    link = SideQuest.Unsecret(link)
    if type(link) ~= "string" or not (link:find("|Hitem:%d+") or link:find("^item:%d+")) then return end
    local focus = GetCurrentKeyBoardFocus()
    if not focus and (not IsModifiedClick("CHATLINK") or (ChatFrameUtil and ChatFrameUtil.GetActiveWindow())) then return end
    for box, onLink in pairs(itemLinkBoxes) do
        if (box == focus or (not focus and onLink)) and box:IsVisible() then
            if onLink then onLink(box) end
            box:SetText(link)
            return
        end
    end
end
if hooksecurefunc and ChatFrameUtil and ChatFrameUtil.InsertLink then
    hooksecurefunc(ChatFrameUtil, "InsertLink", onInsertLink)
elseif hooksecurefunc and ChatEdit_InsertLink then
    hooksecurefunc("ChatEdit_InsertLink", onInsertLink)
end

--- Escape closes the window (classic WoW special-frame pattern). Only insert into UISpecialFrames: assigning
-- the global itself (even `UISpecialFrames = UISpecialFrames or {}`) taints it, and Blizzard reads it on every
-- Escape press.
local function closeOnEscape(frameName)
    if UISpecialFrames then
        table.insert(UISpecialFrames, frameName)
    end
end

--- Enter in a search field lets go of the keyboard (InputBoxTemplate only
-- does that on Escape) and, given its button, presses it.
local function submitOnEnter(box, btn)
    box:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
        if btn then
            btn:Click()
        end
    end)
end

--- Resolve an item link to its name/quality/icon/slot word/GP cost. Shared
-- by the raider-facing bid popup and the officer console's Loot sub-view,
-- so item resolution (and its "unknown until identified" fallback) lives
-- in exactly one place.
local function resolveItemInfo(itemLink)
    local itemId = parseItemId(itemLink)
    local name, quality, equipLoc, icon, level
    if itemId then
        local n, _, q, ilvl, _, _, _, _, eq, ic = SideQuest.GetItemInfo(itemId)
        name, quality, equipLoc, icon, level = n, q, eq, ic, SideQuest.Unsecret(ilvl)
    end
    if itemId and not equipLoc and C_Item and C_Item.GetItemInfoInstant then
        local _, _, _, eq, ic = C_Item.GetItemInfoInstant(itemId)
        equipLoc, icon = eq, ic or icon
    end
    name = name or tostring(itemLink)
    quality = quality or 1
    local gp = SideQuest.Rules.active.gp[equipLoc] and SideQuest.Rules.ComputeGP(equipLoc, "ms")
    return {
        name = name, quality = quality, equipLoc = equipLoc, icon = icon, gp = gp, level = level,
        slotWord = equipLoc and (INVTYPE_WORD[equipLoc] or equipLoc) or nil,
    }
end

--- One quest-log row: a gold "!" for something open/pending, a dim "?"
-- once it's done, title + a mist meta line. Never color-only: every state
-- also changes the mark glyph and/or adds text.
local function createQuestLogRow(parent)
    local row = CreateFrame("Button", nil, parent)
    -- width and height both: a row with only a height has no valid rect,
    -- and the game then draws nothing anchored to it
    row:SetSize(520, 32)
    -- the game's own quest marks: "!" while sign-ups are open, "?" once closed
    local mark = row:CreateTexture(nil, "ARTWORK")
    mark:SetSize(16, 16)
    mark:SetPoint("LEFT", 2, 0)
    local title = makeFontString(row, FONT_BODY, 14, C.ink, "LEFT")
    title:SetPoint("LEFT", mark, "RIGHT", 8, 6)
    local meta = makeFontString(row, FONT_BODY, 11, C.mist2, "LEFT")
    meta:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -2)
    row.mark, row.title, row.meta = mark, title, meta
    return row
end

--- A news row: the kind's icon, then the line and its meta.
local function createNewsRow(parent)
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(520, 32)
    local icon = row:CreateTexture(nil, "ARTWORK")
    icon:SetSize(20, 20)
    icon:SetPoint("LEFT", 3, 0)
    local frame = row:CreateTexture(nil, "OVERLAY")
    frame:SetSize(24, 24)
    frame:SetPoint("CENTER", icon, "CENTER")
    frame:SetTexture(MEDIA_TEX .. "IconFrame")
    UI.ApplyPlaneSkin("item", icon, { rim = frame, size = 24, atlas = true })
    local title = makeFontString(row, FONT_BODY, 13, C.ink, "LEFT")
    title:SetPoint("LEFT", icon, "RIGHT", 10, 6)
    local meta = makeFontString(row, FONT_BODY, 11, C.mist2, "LEFT")
    meta:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -2)
    row.icon, row.frame, row.title, row.meta = icon, frame, title, meta
    return row
end

--- Fill a news row's icon for `item` (News.Get()/GuildNow shape: kind, and
-- for loot item_id and quality).
local function setNewsIcon(row, item)
    if item.kind == "loot" then
        local tex = item.item_id and C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(item.item_id)
        row.icon:SetTexture(tex or LOOT_ICON_FALLBACK)
        row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        local q = QUALITY_COLOR[item.quality or 1] or QUALITY_COLOR[1]
        row.frame:SetVertexColor(q[1], q[2], q[3], 1)
        row.frame:Show()
    else
        row.icon:SetAtlas(NEWS_ICON[item.kind] or NEWS_ICON.announcement)
        row.frame:Hide()
    end
end

--- Day header for news/quest-log lists ("grouped by day" per finding #9):
-- reuses the sub-heading treatment so there is no second heading style.
local function dayLabel(ts)
    local d = now() - (ts or now())
    if d < 20 * 3600 and date("%j", ts) == date("%j", now()) then
        return "Today"
    elseif date("%j", ts) == date("%j", now() - 86400) then
        return "Yesterday"
    end
    return date("%A, %b %d", ts)
end

--- Empty/error copy in the product's voice (PRODUCT.md principle 3: every
-- automatic thing that can't run says so with the manual path).
local function setStateText(fs, text, isError)
    fs:SetText(text)
    if fs.SetTextColor then
        local c = isError and C.errorC or C.mist2
        if UI.PlaneActive and UI.PlaneActive() then
            fs:SetTextColor(SideQuestPlane.Color(isError and "red" or "text2"))
        else
            fs:SetTextColor(c[1], c[2], c[3], 1)
        end
    end
end

local function createNameRow(parent, size)
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize((size or 13) * 10, (size or 13) + 2)
    local nameFS = makeFontString(row, FONT_BODY, size or 13, C.ink, "LEFT")
    nameFS:SetPoint("LEFT", 0, 0)
    local classFS = makeFontString(row, FONT_BODY, (size or 13) - 1, C.mist, "LEFT")
    classFS:SetPoint("LEFT", nameFS, "RIGHT", 6, 0)
    row.nameFS, row.classFS = nameFS, classFS
    return row
end

local function textColor(fs, native, token)
    if UI.PlaneActive and UI.PlaneActive() then
        fs:SetTextColor(SideQuestPlane.Color(token))
    else
        fs:SetTextColor(native[1], native[2], native[3], 1)
    end
end

local function applyNameColor(fs, key)
    if UI.PlaneActive and UI.PlaneActive() then
        local r, g, b = SideQuestPlane.ClassColor(key)
        if r then fs:SetTextColor(r, g, b) else fs:SetTextColor(SideQuestPlane.Color("text")) end
    else
        local color = CLASS_COLOR[key] or C.ink
        fs:SetTextColor(color[1], color[2], color[3], 1)
    end
end

--- Fill a name row: the character/display name in class colour, then the
-- class word in mist, as two fontstrings (DESIGN.md: class colour always
-- paired with text, never a lone colour). `errorText`, when given, takes
-- over the whole row in the error voice.
local function setNameRow(row, character, className, errorText)
    if errorText then
        setStateText(row.nameFS, errorText, true)
        row.classFS:SetText("")
        return
    end
    local key = classKey(className)
    applyNameColor(row.nameFS, key)
    row.nameFS:SetText(displayName(character))
    row.classFS:SetText(key and CLASS_WORD[key] or "")
end

local function classText(fs, character, className)
    local key = classKey(className)
    applyNameColor(fs, key)
    fs:SetText(displayName(character) .. (key and (" " .. CLASS_WORD[key]) or ""))
end

--------------------------------------------------------------------------
-- Directory helpers: relative time, craft-cooldown countdowns, money,
-- fallback labels and the newest "at" across a stored record's sections
-- (its freshness). Shared by Crafters, Market, Guild-detail and Tooltip.
--------------------------------------------------------------------------

--- "Xh ago" / "Xd ago" / "just now" / "never", for a server-time timestamp.
local function ago(ts)
    if not ts or ts <= 0 then
        return "never"
    end
    local ageSeconds = math.max(0, now() - ts)
    local hours = math.floor(ageSeconds / 3600)
    if hours < 1 then
        return "just now"
    elseif hours < 48 then
        return hours .. "h ago"
    end
    return math.floor(hours / 24) .. "d ago"
end

--- "Ready now" / "Ready in Xm" / "Ready in Xh" / "Ready in Xd" for a craft
-- cooldown's ready_at (0 or past means ready now, per docs/directory.md).
local function readyWord(readyAt)
    if not readyAt or readyAt <= now() then
        return "Ready now"
    end
    local secs = readyAt - now()
    local hours = math.floor(secs / 3600)
    if hours < 1 then
        return "Ready in " .. math.max(1, math.floor(secs / 60)) .. "m"
    elseif hours < 48 then
        return "Ready in " .. hours .. "h"
    end
    return "Ready in " .. math.floor(hours / 24) .. "d"
end

--- Copper to "Ng Ns Nc" (docs/directory.md market prices are copper; nil
-- means "whisper me", per the same contract).
local function formatMoney(copper)
    if not copper then
        return "Whisper me"
    end
    copper = math.floor(copper + 0.5)
    local gold = math.floor(copper / 10000)
    local silver = math.floor((copper % 10000) / 100)
    local cop = copper % 100
    local parts = {}
    if gold > 0 then table.insert(parts, gold .. "g") end
    if silver > 0 or gold > 0 then table.insert(parts, silver .. "s") end
    table.insert(parts, cop .. "c")
    return table.concat(parts, " ")
end

--- Copper to display text: SideQuest.Market.FormatPrice once Market.lua
-- has it (the addon's one source of truth for money formatting), else
-- the local fallback above (headless tests/preview before it loads).
local function money(copper)
    if not copper then
        return "Whisper me"
    end
    if SideQuest.Market and SideQuest.Market.FormatPrice then
        return SideQuest.Market.FormatPrice(copper)
    end
    return formatMoney(copper)
end

--- " (AH 1g 20s)" for an item's guild auction-house price (Market
-- .AuctionPrice, from the last game import), or "" when none is known.
local function ahSuffix(itemId)
    local price = SideQuest.Market and SideQuest.Market.AuctionPrice and SideQuest.Market.AuctionPrice(itemId)
    if not price then
        return ""
    end
    return " (AH " .. money(price.p) .. ")"
end

--- Free-text price ("1g20s", "50s", "3g") to copper, or nil: SideQuest
-- .Market.ParsePrice once Market.lua has it, else a plain gold-number
-- fallback so the editor still works in the meantime.
local function parsePrice(text)
    if not text or text == "" then
        return nil
    end
    if SideQuest.Market and SideQuest.Market.ParsePrice then
        return SideQuest.Market.ParsePrice(text)
    end
    local gold = tonumber(text)
    return gold and math.floor(gold * 10000 + 0.5) or nil
end

--- Caps a request note's display length (the contract allows up to 80
-- chars, which would otherwise run under the row's Whisper/Remove button).
local function truncateNote(note, max)
    max = max or 40
    if not note or #note <= max then
        return note
    end
    return note:sub(1, max - 1) .. "..."
end

--- Title-cases a snake/kebab key into a readable label, for attunement or
-- cooldown keys SideQuest.Data hasn't labelled yet.
local function labelFromKey(key)
    if not key then
        return ""
    end
    local words = {}
    for w in tostring(key):gmatch("[^_%-]+") do
        table.insert(words, w:sub(1, 1):upper() .. w:sub(2))
    end
    return table.concat(words, " ")
end

-- Section keys in storage order, per docs/directory.md's "Where it lives".
local DIRECTORY_SECTIONS = { "prof", "char", "cd", "market", "stock" }

--- The newest `at` across a stored directory entry's sections (how fresh
-- that member's record is), falling back to `seen_at`; nil when nothing
-- has ever been heard about them.
local function recordFreshness(entry)
    if not entry then
        return nil
    end
    local newest
    for _, key in ipairs(DIRECTORY_SECTIONS) do
        local sec = entry[key]
        if sec and sec.at and (not newest or sec.at > newest) then
            newest = sec.at
        end
    end
    return newest or entry.seen_at
end

--- Profession names to cycle through: SideQuest.Data.PROFESSIONS once
-- Data.lua has it, else the static fallback (see PROFESSION_FALLBACK).
local function professionNames()
    local data = SideQuest.Data and SideQuest.Data.PROFESSIONS
    if data and #data > 0 then
        local names = {}
        for _, p in ipairs(data) do
            if p.name then
                table.insert(names, p.name)
            end
        end
        if #names > 0 then
            return names
        end
    end
    return PROFESSION_FALLBACK
end

--- Craft cooldown definitions ({key, label, profession}), label-sorted:
-- SideQuest.Data.COOLDOWNS (a dict keyed by cooldown key) once Data.lua
-- has it, else the static fallback.
local function cooldownDefs()
    local data = SideQuest.Data and SideQuest.Data.COOLDOWNS
    if data and next(data) then
        local out = {}
        for key, def in pairs(data) do
            table.insert(out, { key = key, label = def.label, profession = def.profession })
        end
        table.sort(out, function(a, b) return (a.label or a.key) < (b.label or b.key) end)
        return out
    end
    return COOLDOWN_FALLBACK
end

--- An attunement key's label: SideQuest.Data.ATTUNEMENTS (a dict keyed by
-- attunement key) once Data.lua has it, else the key itself, title-cased.
local function attunementLabel(key)
    local data = SideQuest.Data and SideQuest.Data.ATTUNEMENTS
    local def = data and data[key]
    if def and def.label then
        return def.label
    end
    return labelFromKey(key)
end

--- A faction's display label: the live client data when the faction is
-- known there, else SideQuest.Data.REPUTATIONS's own label, else the ID.
local function reputationLabel(factionId)
    local info = C_Reputation and C_Reputation.GetFactionDataByID and C_Reputation.GetFactionDataByID(factionId)
    if info and info.name then
        return info.name
    end
    local data = SideQuest.Data and SideQuest.Data.REPUTATIONS
    if data then
        for _, r in ipairs(data) do
            if r.faction_id == factionId and r.label then
                return r.label
            end
        end
    end
    return "Faction " .. tostring(factionId)
end

--------------------------------------------------------------------------
-- Exports for sibling UI files (BidPopup.lua): the app-domain vocabulary.
-- Chrome primitives (colors, fonts, chamber/ribbon/button/...) are
-- already exported by UI/Skin.lua.
--------------------------------------------------------------------------

UI.RoleColor, UI.RoleWord = ROLE_COLOR, ROLE_WORD
UI.ClassColor, UI.ClassWord, UI.QualityColor = CLASS_COLOR, CLASS_WORD, QUALITY_COLOR
UI.ClassKey = classKey
UI.CreateQuestLogRow = createQuestLogRow
UI.SetStateText = setStateText
UI.ClassText = classText
UI.CreateNameRow = createNameRow
UI.SetNameRow = setNameRow
UI.ParseItemId = parseItemId
UI.ResolveItemInfo = resolveItemInfo

--------------------------------------------------------------------------
-- Main frame: shell, position/size/scale persistence, combat deferral
--------------------------------------------------------------------------

local function saveGeometry()
    local main = UI.main
    if not main then
        return
    end
    local point, _, _, x, y = main:GetPoint()
    SideQuestDB.ui.pos = { point = point or "CENTER", x = x or 0, y = y or 0 }
    SideQuestDB.ui.width = main:GetWidth()
    SideQuestDB.ui.height = main:GetHeight()
end

--- The "previewing as <role>" bar with a "Back to my view" button, shown
-- only while SideQuest.ViewAs() is set. It sits inside the window (a bar
-- above the window's edge ends up off screen when the window is near the
-- top, and the window is clamped to the screen, not the bar). Both the main
-- and join windows get one, and closing either window also ends the
-- preview (endViewAsOnHide), so the GM can never get stuck.
local function createViewAsBanner(ownerFrame)
    local banner = CreateFrame("Frame", nil, ownerFrame)
    banner:SetSize(420, 28)
    banner:SetFrameLevel(ownerFrame:GetFrameLevel() + 20)
    local bg = banner:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(banner)
    bg:SetColorTexture(0.30, 0.19, 0.04, 0.95)
    local label = makeFontString(banner, FONT_BODY, 12, C.ink, "LEFT")
    label:SetPoint("LEFT", 10, 0)
    shade(label)
    local exitBtn = createButton(banner, "primary", "Back to my view", 130, 20)
    exitBtn:SetPoint("RIGHT", -4, 0)
    exitBtn:SetScript("OnClick", function()
        SideQuest.SetViewAs(nil)
    end)
    banner.label, banner.exitBtn = label, exitBtn
    banner:Hide()
    return banner
end

--- Closing a window while previewing ends the preview. UI.RefreshViewAs
-- hides and reopens the windows itself, so it sets UI.rebuildingViewAs.
local function endViewAsOnHide(frame)
    frame:HookScript("OnHide", function()
        if not UI.rebuildingViewAs and SideQuest.ViewAs() then
            SideQuest.SetViewAs(nil)
            SideQuest.Print("Back to your own view.")
        end
    end)
end

-- Each page has one destination, including officer tools that live under
-- Raids. Buttons share the body rather than belonging to one sibling page.
local function buildSections(main, body)
    main.sections, main.pageButtons = {}, {}
    local console = UI.panels[OFFICER_TAB]
    for section, pages in pairs(SECTIONS) do
        local bar = CreateFrame("Frame", nil, body)
        bar:SetPoint("TOPLEFT", 26, 0)
        bar:SetPoint("TOPRIGHT", -26, 0)
        bar:SetHeight(30)
        bar:Hide()
        bar.buttons = {}
        main.sections[section] = bar
        for _, page in ipairs(pages) do
            local button = UI.CreatePanelTab(bar, PAGE_LABELS[page] or page, true)
            local prev = bar.buttons[#bar.buttons]
            if prev then
                button:SetPoint("LEFT", prev, "RIGHT", 3, 0)
            else
                button:SetPoint("BOTTOMLEFT")
            end
            bar.buttons[#bar.buttons + 1] = button
            main.pageButtons[page] = button
            button.section = section
            UI.SetPanelTabSelected(button, false)
            if console.subPanels[page] then
                console.subButtons[page] = button
                button:SetScript("OnClick", function() UI.ShowConsoleSub(page) end)
            else
                button:SetScript("OnClick", function() UI.ShowTab(page) end)
            end
        end
    end
end

-- A scroll child can't anchor back to its ScrollFrame. Track the viewport
-- width explicitly so rows can stretch to both edges of the child.
local function fitListWidth(scroll, content)
    local function resize(_, width)
        if width > 0 then content:SetWidth(width) end
    end
    scroll:HookScript("OnSizeChanged", resize)
    resize(scroll, scroll:GetWidth())
end

local function sectionChamber(panel, name)
    local chamber = createChamber(panel, name)
    chamber:SetPoint("TOPLEFT", 12, -30)
    chamber:SetPoint("BOTTOMRIGHT", -12, 6)
    return chamber
end

function UI.BuildMainFrame()
    if UI.main then
        return UI.main
    end

    local main = CreateFrame("Frame", "SideQuestMainFrame", UIParent, "BackdropTemplate")
    main:SetSize(SideQuestDB.ui.width or WINDOW_DEFAULT_W, SideQuestDB.ui.height or WINDOW_DEFAULT_H)
    -- Above the world-facing HUD (quest/waypoint arrows and their labels
    -- live at MEDIUM and would otherwise draw over and between the
    -- chambers); toplevel so it rises over other panels when clicked.
    main:SetFrameStrata("HIGH")
    main:SetToplevel(true)
    -- a bigger scale or a smaller screen never leaves it half off-screen
    main:SetClampedToScreen(true)
    local pos = SideQuestDB.ui.pos
    if pos then
        main:SetPoint(pos.point, UIParent, pos.point, pos.x, pos.y)
    else
        main:SetPoint("CENTER")
    end
    UI.ApplyWindowScale(main)
    -- Night ground under the native title band (PortraitFrameTemplate's Bg
    -- runs from (2, -21) to (-2, 2)).
    local fill = main:CreateTexture(nil, "BACKGROUND")
    fill:SetPoint("TOPLEFT", 2, -UI.WINDOW_TITLE_H)
    fill:SetPoint("BOTTOMRIGHT", -2, 2)
    setColor(fill, C.night)

    -- Forever's own chrome: the gilded, chamfered Camelot portrait frame with
    -- the guild crest in its ring, the title in its band, its close button.
    local closeBtn = UI.ApplyWindowChrome(main, "SideQuest")
    closeBtn:SetScript("OnClick", function()
        main:Hide()
    end)

    main:SetMovable(true)
    main:EnableMouse(true)
    main:RegisterForDrag("LeftButton")
    main:SetScript("OnDragStart", main.StartMoving)
    main:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        saveGeometry()
        if main.planeMover then main.planeMover:Capture() end
    end)
    main:SetResizable(true)
    if main.SetResizeBounds then
        main:SetResizeBounds(WINDOW_MIN_W, WINDOW_MIN_H)
    elseif main.SetMinResize then
        main:SetMinResize(WINDOW_MIN_W, WINDOW_MIN_H)
    end
    main:Hide()

    closeOnEscape("SideQuestMainFrame")

    local resizeGrip = CreateFrame("Button", nil, main)
    resizeGrip:SetSize(16, 16)
    resizeGrip:SetPoint("BOTTOMRIGHT", -6, 6)
    resizeGrip:SetScript("OnMouseDown", function()
        main:StartSizing("BOTTOMRIGHT")
    end)
    resizeGrip:SetScript("OnMouseUp", function()
        main:StopMovingOrSizing()
        saveGeometry()
        if main.planeMover then main.planeMover:Capture() end
    end)

    --------------------------------------------------------------
    -- The Great Hall painting under the title band, fading into night at
    -- its foot; the crest's ring overlaps its top-left corner the way a
    -- character portrait overlaps a native window. The freshness line sits
    -- on its own scrim at the right.
    --------------------------------------------------------------
    local header = CreateFrame("Frame", nil, main)
    header:SetPoint("TOPLEFT", 2, -UI.WINDOW_TITLE_H)
    header:SetPoint("TOPRIGHT", -2, -UI.WINDOW_TITLE_H)
    header:SetHeight(78)
    local strip = header:CreateTexture(nil, "BACKGROUND", nil, 1)
    strip:SetAllPoints(header)
    strip:SetTexture(MEDIA_TEX .. "HeaderStrip")
    local foot = header:CreateTexture(nil, "BACKGROUND", nil, 2)
    foot:SetPoint("BOTTOMLEFT")
    foot:SetPoint("BOTTOMRIGHT")
    foot:SetHeight(30)
    foot:SetColorTexture(1, 1, 1, 1)
    foot:SetGradient("VERTICAL", CreateColor(C.night[1], C.night[2], C.night[3], 1),
        CreateColor(C.night[1], C.night[2], C.night[3], 0))

    local freshScrim = header:CreateTexture(nil, "ARTWORK")
    freshScrim:SetSize(200, 20)
    freshScrim:SetPoint("BOTTOMRIGHT", -6, 10)
    freshScrim:SetColorTexture(1, 1, 1, 1)
    freshScrim:SetGradient("HORIZONTAL", CreateColor(C.night[1], C.night[2], C.night[3], 0),
        CreateColor(C.night[1], C.night[2], C.night[3], 0.85))
    local freshness = makeFontString(header, FONT_BODY_ITALIC, 12, C.mist, "RIGHT")
    freshness:SetPoint("RIGHT", freshScrim, "RIGHT", -8, 0)
    shade(freshness)
    main.freshness = freshness

    local options = createButton(main.chrome, "quiet", "Options", 76, 22)
    options:SetPoint("TOPRIGHT", header, "TOPRIGHT", -12, -8)
    options:SetScript("OnClick", UI.Options.ShowMenu)
    main.optionsBtn = options

    --------------------------------------------------------------
    -- Body: everything between the painting and the frame's foot. The tab
    -- row hangs below the window like the Character frame's.
    --------------------------------------------------------------
    local body = CreateFrame("Frame", nil, main)
    body:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 6, 0)
    body:SetPoint("TOPRIGHT", header, "BOTTOMRIGHT", -6, 0)
    body:SetPoint("BOTTOM", main, "BOTTOM", 0, 8)
    main.body = body

    UI.main = main
    UI.panels = {}
    UI.tabButtons = {}

    -- PanelTabButtonTemplate placement: the first tab at (11, 2) under the
    -- frame's bottom-left, each next one 3 to the right of the last.
    local MAIN_TAB_INSET, MAIN_TAB_GAP = 11, 3
    local orderedTabs, prev = {}, nil
    for _, tabName in ipairs(TABS) do
        local btn = UI.CreatePanelTab(main, tabName == OFFICER_TAB and "Officers" or tabName, false, tabName == OFFICER_TAB)
        if prev then
            btn:SetPoint("LEFT", prev, "RIGHT", MAIN_TAB_GAP, 0)
        else
            btn:SetPoint("TOPLEFT", main, "BOTTOMLEFT", MAIN_TAB_INSET, 2)
        end
        prev = btn
        UI.SetPanelTabSelected(btn, false)
        btn:SetScript("OnClick", function()
            UI.ShowTab(tabName)
        end)
        if tabName == OFFICER_TAB then
            btn:Hide() -- shown only for officers, see UI.RefreshOfficerVisibility
        end
        UI.tabButtons[tabName] = btn
        orderedTabs[#orderedTabs + 1] = btn
    end
    UI.BuildYouPanel(body)
    UI.BuildGuildPanel(body)
    UI.BuildCraftersPanel(body)
    UI.BuildMarketPanel(body)
    UI.BuildEventsPanel(body)
    UI.BuildReservesPanel(body)
    UI.BuildPugLoot(body, sectionChamber, acceptItemLinks, parseItemInput, fitListWidth)
    UI.BuildPullsPanel(body, sectionChamber, fitListWidth)
    UI.BuildLedgerPanel(body)
    UI.BuildNewsPanel(body)
    UI.BuildRecruitingPanel(body)
    UI.BuildConsolePanel(body)
    buildSections(main, body)
    function main.FitMainTabs()
        local width = main:GetWidth()
        UI.FitTabRow(orderedTabs, width - 2 * MAIN_TAB_INSET, MAIN_TAB_GAP)
        for _, bar in pairs(main.sections) do
            UI.FitTabRow(bar.buttons, width - 16 - 2 * 26, 3)
        end
    end
    main:HookScript("OnShow", main.FitMainTabs)
    main:HookScript("OnSizeChanged", main.FitMainTabs)

    main.viewAsBanner = createViewAsBanner(main)
    main.viewAsBanner:SetPoint("TOP", header, "TOP", 0, -8)
    if UI.PlaneAvailable and UI.PlaneAvailable() then
        local close = createButton(main.chrome, "quiet", "Close", 60, 22)
        close:SetPoint("TOPRIGHT", -14, -8)
        close:SetScript("OnClick", function() main:Hide() end)
        UI.ApplyPlaneSkin("main", main, {
            art = { fill, strip, foot, freshScrim }, header = header, scrim = freshScrim,
            first = orderedTabs[1], inset = MAIN_TAB_INSET, close = close, title = main.titleText:GetText(),
        })
        main.viewAsBanner:HookScript("OnShow", function() freshness:SetShown(not UI.PlaneActive()) end)
        main.viewAsBanner:HookScript("OnHide", function() freshness:Show() end)
    end
    endViewAsOnHide(main)

    -- Use the grip's bounds: /sq scale controls UI scale separately.
    if _G.SideQuestPlane and type(_G.SideQuestPlane.RegisterMover) == "function" then
        main.planeMover = _G.SideQuestPlane.RegisterMover("SideQuestMain", "SideQuest window", main, {
            visibleOnly = true,
            isHidden = function() return not UI.PlaneActive() end,
            resize = function(w, h)
                main:SetSize(math.max(w, WINDOW_MIN_W), math.max(h, WINDOW_MIN_H))
                saveGeometry()
            end,
        })
    end

    UI.RefreshFreshness()

    return main
end

--------------------------------------------------------------------------
-- Non-member join window: what SideQuest is + how to join, shown instead
-- of the tabbed window for a player who installed the addon but isn't
-- (yet) in the guild. Same chrome/chamber/ribbon vocabulary as the main
-- window, just a single pane -- see SideQuest.IsGuildMember (Core.lua).
--------------------------------------------------------------------------

function UI.BuildJoinFrame()
    if UI.joinFrame then
        return UI.joinFrame
    end

    local frame = CreateFrame("Frame", "SideQuestJoinFrame", UIParent, "BackdropTemplate")
    frame:SetSize(JOIN_W, JOIN_H)
    frame:SetFrameStrata("HIGH")
    frame:SetToplevel(true)
    frame:SetClampedToScreen(true)
    frame:SetPoint("CENTER")
    UI.ApplyWindowScale(frame)

    local fill = frame:CreateTexture(nil, "BACKGROUND")
    fill:SetPoint("TOPLEFT", 2, -UI.WINDOW_TITLE_H)
    fill:SetPoint("BOTTOMRIGHT", -2, 2)
    setColor(fill, C.night)

    local closeBtn = UI.ApplyWindowChrome(frame, "SideQuest")
    closeBtn:SetScript("OnClick", function()
        frame:Hide()
    end)

    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        if frame.planeMover then frame.planeMover:Capture() end
    end)
    frame:Hide()

    closeOnEscape("SideQuestJoinFrame")

    local chamber = createChamber(frame, "SideQuestJoinChamber")
    chamber:SetPoint("TOPLEFT", 14, -(UI.WINDOW_TITLE_H + 14))
    chamber:SetPoint("BOTTOMRIGHT", -14, 14)
    createRibbon(chamber, "Join SideQuest")

    local contentW = JOIN_W - 2 * 14 - 2 * 8

    -- Two short lines rather than one long wrapped paragraph: the preview
    -- renderer (tests/preview/record.lua) doesn't simulate word-wrap, so a
    -- long single-line FontString would read fine in game but overflow the
    -- chamber on screen there.
    local intro1 = makeFontString(chamber.inner, FONT_BODY, 12, C.mist, "LEFT")
    intro1:SetPoint("TOPLEFT", 0, -30)
    intro1:SetText("SideQuest is a guild on WoW: Forever (Alliance, Normal).")

    local intro2 = makeFontString(chamber.inner, FONT_BODY, 12, C.mist, "LEFT")
    intro2:SetPoint("TOPLEFT", intro1, "BOTTOMLEFT", 0, -3)
    intro2:SetText("This addon runs our loot points, events and directory,")

    local intro3 = makeFontString(chamber.inner, FONT_BODY, 12, C.mist, "LEFT")
    intro3:SetPoint("TOPLEFT", intro2, "BOTTOMLEFT", 0, -3)
    intro3:SetText("and opens up once you're a member.")

    local howHeading = createSubHeading(chamber.inner, "How to join")
    howHeading:SetPoint("TOPLEFT", intro3, "BOTTOMLEFT", 0, -20)
    howHeading:SetWidth(contentW)

    local howText1 = makeFontString(chamber.inner, FONT_BODY, 12, C.mist, "LEFT")
    howText1:SetPoint("TOPLEFT", howHeading, "BOTTOMLEFT", 0, -10)
    howText1:SetText("Join the Discord and ask for an invite, or whisper")

    local howText2 = makeFontString(chamber.inner, FONT_BODY, 12, C.mist, "LEFT")
    howText2:SetPoint("TOPLEFT", howText1, "BOTTOMLEFT", 0, -3)
    howText2:SetText("an officer in game -- officers are listed on the site.")

    local websiteLabel = makeFontString(chamber.inner, FONT_DISPLAY, 11, C.gold, "LEFT")
    websiteLabel:SetPoint("TOPLEFT", howText2, "BOTTOMLEFT", 0, -20)
    websiteLabel:SetText(trackedCaps("Website"))

    local websiteBox = createLinkBox(chamber.inner, WEBSITE_URL)
    websiteBox:SetSize(contentW, 20)
    websiteBox:SetPoint("TOPLEFT", websiteLabel, "BOTTOMLEFT", 0, -4)

    local websiteHint = makeFontString(chamber.inner, FONT_BODY_ITALIC, 10, C.mist2, "LEFT")
    websiteHint:SetPoint("TOPLEFT", websiteBox, "BOTTOMLEFT", 0, -3)
    websiteHint:SetText("Click to select, Ctrl+C to copy")

    local discordLabel = makeFontString(chamber.inner, FONT_DISPLAY, 11, C.gold, "LEFT")
    discordLabel:SetPoint("TOPLEFT", websiteHint, "BOTTOMLEFT", 0, -16)
    discordLabel:SetText(trackedCaps("Discord"))

    local discordBox = createLinkBox(chamber.inner, DISCORD_URL)
    discordBox:SetSize(contentW, 20)
    discordBox:SetPoint("TOPLEFT", discordLabel, "BOTTOMLEFT", 0, -4)

    local discordHint = makeFontString(chamber.inner, FONT_BODY_ITALIC, 10, C.mist2, "LEFT")
    discordHint:SetPoint("TOPLEFT", discordBox, "BOTTOMLEFT", 0, -3)
    discordHint:SetText("Click to select, Ctrl+C to copy")

    frame.intro, frame.howText = intro1, howText1
    frame.websiteBox, frame.discordBox = websiteBox, discordBox
    frame.websiteHint, frame.discordHint = websiteHint, discordHint
    frame.viewAsBanner = createViewAsBanner(frame)
    frame.viewAsBanner:SetPoint("BOTTOM", chamber, "BOTTOM", 0, 10)
    frame.viewAsBanner:SetWidth(contentW)
    endViewAsOnHide(frame)

    if _G.SideQuestPlane and type(_G.SideQuestPlane.RegisterMover) == "function" then
        frame.planeMover = _G.SideQuestPlane.RegisterMover("SideQuestJoin", "SideQuest join window", frame,
            { visibleOnly = true, isHidden = function() return not UI.PlaneActive() end })
    end

    UI.joinFrame = frame
    return frame
end

--- Opens the non-member join window in place of the tabbed one.
function UI.ShowJoin()
    local frame = UI.BuildJoinFrame()
    frame:Show()
    UI.PlayOpenAnim(frame)
end

--------------------------------------------------------------------------
-- Whisper box: SideQuest's own one-line whisper, so the Whisper buttons
-- never touch the game's chat box (see SideQuest.Whisper in Core.lua).
-- Replies arrive in chat as usual.
--------------------------------------------------------------------------

function UI.BuildWhisperFrame()
    if UI.whisperFrame then
        return UI.whisperFrame
    end
    local frame = createChamber(UIParent, "SideQuestWhisperFrame")
    frame:SetSize(380, 112)
    -- over the main window (HIGH)
    frame:SetFrameStrata("DIALOG")
    frame:SetToplevel(true)
    frame:SetClampedToScreen(true)
    frame:SetPoint("CENTER", 0, 120)
    UI.ApplyWindowScale(frame)
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        if frame.planeMover then frame.planeMover:Capture() end
    end)
    frame:Hide()
    closeOnEscape("SideQuestWhisperFrame")
    createRibbon(frame, "Whisper")

    local inner = frame.inner
    local title = makeFontString(inner, FONT_BODY, 13, C.ink, "LEFT")
    title:SetPoint("TOPLEFT", 6, -28)

    local box = CreateFrame("EditBox", nil, inner, "InputBoxTemplate")
    box:SetSize(250, 20)
    box:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 6, -8)
    box:SetAutoFocus(false)
    box:SetMaxLetters(255)
    skinEditBox(box, "Message")

    local sendBtn = createButton(inner, "primary", "Send", 70, 22)
    sendBtn:SetPoint("LEFT", box, "RIGHT", 10, 0)

    local hint = makeFontString(inner, FONT_BODY_ITALIC, 10, C.mist2, "LEFT")
    hint:SetPoint("TOPLEFT", box, "BOTTOMLEFT", -6, -6)
    hint:SetText("Enter sends, Esc closes. Replies show in chat.")

    local function send()
        if SideQuest.SendWhisper(frame.target, box:GetText()) then
            box:SetText("")
            frame:Hide()
        end
    end
    sendBtn:SetScript("OnClick", send)
    box:SetScript("OnEnterPressed", send)
    box:SetScript("OnEscapePressed", function()
        frame:Hide()
    end)

    frame.title, frame.box, frame.sendBtn = title, box, sendBtn

    -- Shown only briefly while replying to a whisper -- visibleOnly so Unlock Mode doesn't offer a
    -- handle for it the rest of the session.
    if _G.SideQuestPlane and type(_G.SideQuestPlane.RegisterMover) == "function" then
        frame.planeMover = _G.SideQuestPlane.RegisterMover("SideQuestWhisper", "SideQuest whisper", frame,
            { flowOrder = 103, visibleOnly = true, isHidden = function() return not UI.PlaneActive() end })
    end

    UI.whisperFrame = frame
    return frame
end

--- Not a protected frame, so it opens in combat too.
function UI.OpenWhisper(target)
    local frame = UI.BuildWhisperFrame()
    frame.target = target
    frame.title:SetText(target)
    frame.box:SetText("")
    frame:Show()
    frame.box:SetFocus()
end

SideQuest.On("SQ_OPEN_WHISPER", UI.OpenWhisper)

function UI.RefreshOfficerVisibility()
    if not UI.main or not UI.main.sections then return end
    local officer = SideQuest.DisplayIsOfficer()
    local gm = officer and SideQuest.DisplayIsGuildMaster()
    local console = UI.panels[OFFICER_TAB]
    if UI.tabButtons[OFFICER_TAB]:IsShown() == officer and console.subButtons.Debug:IsShown() == gm
        and console.subButtons.Loot:IsShown() == officer then return end
    UI.tabButtons[OFFICER_TAB]:SetShown(officer)
    console.subButtons["Raid Night"]:SetShown(officer)
    console.subButtons.Loot:SetShown(officer)
    console.subButtons.Debug:SetShown(gm)
    UI.panels.Ledger.chamber.historyBtn:SetShown(officer)
    if UI.activeTab == OFFICER_TAB then
        if not officer then
            UI.ShowTab("You")
        elseif console.activeSub == "Debug" and not gm then
            UI.ShowConsoleSub("Roster")
        end
    end
    UI.main.FitMainTabs()
    if UI.activeTab == "Events" and UI.main:IsShown() then UI.RefreshEvents() end
end

--- Shows/hides and labels the view-as banner on whichever windows exist.
function UI.UpdateViewAsBanner()
    local role = SideQuest.ViewAs and SideQuest.ViewAs()
    for _, frame in ipairs({ UI.main, UI.joinFrame }) do
        if frame and frame.viewAsBanner then
            if role then
                frame.viewAsBanner.label:SetText("Previewing as " .. (VIEW_AS_LABEL[role] or role))
                frame.viewAsBanner:Show()
            else
                frame.viewAsBanner:Hide()
            end
        end
    end
end

--- SQ_VIEW_AS_CHANGED: rebuild whichever window is open so it reflects the
-- new role (a non-member preview needs the join pane instead of the
-- tabbed window and vice versa), then restore the banner.
function UI.RefreshViewAs()
    local wasOpen = (UI.main and UI.main:IsShown()) or (UI.joinFrame and UI.joinFrame:IsShown())
    UI.rebuildingViewAs = true
    if UI.main then UI.main:Hide() end
    if UI.joinFrame then UI.joinFrame:Hide() end
    UI.rebuildingViewAs = false
    UI.RefreshOfficerVisibility()
    UI.UpdateViewAsBanner()
    if wasOpen then
        UI.Show()
        UI.UpdateViewAsBanner()
    end
end

function UI.RefreshFreshness()
    local main = UI.main
    if not main or not main.freshness then
        return
    end
    local at = SideQuestDB.guild and SideQuestDB.guild.generated_at or 0
    if at <= 0 then
        setStateText(main.freshness, "No site data yet -- ask an officer", true)
        return
    end
    local ageSeconds = math.max(0, now() - at)
    local hours = math.floor(ageSeconds / 3600)
    local text
    if hours < 1 then
        text = "Site data from just now"
    elseif hours < 48 then
        text = "Site data from " .. hours .. "h ago"
    else
        text = "Site data from " .. math.floor(hours / 24) .. "d ago"
    end
    setStateText(main.freshness, text, false)
end

local function selectPage(tabName, subName)
    local page = subName or tabName
    local destination = UI.main.pageButtons[page]
    local section = destination and destination.section or tabName
    for name, bar in pairs(UI.main.sections) do
        bar:SetShown(name == section)
        if name == section then
            for _, button in ipairs(bar.buttons) do
                UI.SetPanelTabSelected(button, button == destination)
            end
        end
    end
    for name, panel in pairs(UI.panels) do
        if name == tabName then
            panel:Show()
            UI.PlayCrossfade(panel)
        else
            panel:Hide()
        end
    end
    for name, btn in pairs(UI.tabButtons) do
        UI.SetPanelTabSelected(btn, name == section)
    end
    UI.activeTab = tabName
    SideQuestDB.ui.tab = tabName
    SideQuestDB.ui.consoleSub = subName
end

function UI.ShowTab(tabName)
    if tabName == OFFICER_TAB then
        UI.ShowConsoleSub("Roster")
        return
    end
    if SECTIONS[tabName] then tabName = SECTIONS[tabName][1] end
    if not UI.panels[tabName] then tabName = "You" end
    selectPage(tabName)
    if tabName == "You" then
        UI.RefreshYou()
    elseif tabName == "Guild" then
        UI.RefreshGuild()
    elseif tabName == "Crafters" then
        UI.RefreshCrafters()
    elseif tabName == "Market" then
        UI.RefreshMarket()
    elseif tabName == "Events" then
        UI.RefreshEvents()
    elseif tabName == "Reserves" then
        UI.RefreshReserves()
    elseif tabName == "PUG Loot" then
        UI.RefreshPugLoot()
    elseif tabName == "Pulls" then
        UI.RefreshPullRecap(UI.panels.Pulls)
    elseif tabName == "Ledger" then
        UI.RefreshLedger()
    elseif tabName == "News" then
        UI.RefreshNews()
    elseif tabName == "Recruiting" then
        UI.RefreshRecruiting()
    end
end

--- Open the window at the player's request, in or out of combat (none of its frames
-- are protected). It doesn't animate in combat. Anything that opens it on its own must
-- wait with SideQuest.WhenOutOfCombat. A player who isn't in the SideQuest guild
-- gets the single-pane join window instead of the tabbed one; `nil`
-- (membership not known yet) is treated as "assume member" so a real
-- member never flashes the join pane while login is still settling.
function UI.Show()
    if SideQuest.DisplayIsGuildMember() == false then
        UI.ShowJoin()
        return
    end
    local main = UI.BuildMainFrame()
    UI.RefreshOfficerVisibility()
    main:Show()
    UI.PlayOpenAnim(main)
    local page = SideQuestDB.ui.tab or "You"
    if page == "Raids" then page = "Events" end -- pre-split Events bookmark
    if page == OFFICER_TAB and SideQuestDB.ui.consoleSub then
        UI.ShowConsoleSub(SideQuestDB.ui.consoleSub)
    else
        UI.ShowTab(page)
    end
end

--- Sets the window's scale from SideQuestDB.ui.scale (default 1.25), shrunk
-- if needed so the frame and its tab row still fit the screen's height.
function UI.ApplyWindowScale(main)
    main = main or UI.main
    if not main then
        return
    end
    local scale = SideQuestDB.ui.scale or WINDOW_DEFAULT_SCALE
    local screenH = UIParent:GetHeight() or 0
    local frameH = (main:GetHeight() or 0) + WINDOW_OVERHANG_H
    if screenH > 0 and frameH > 0 then
        scale = math.min(scale, screenH / frameH)
    end
    main:SetScale(scale)
end

SideQuest.RegisterSlash("scale", function(rest)
    local arg = (rest or ""):lower()
    local value = tonumber(arg)
    if arg == "reset" then
        SideQuestDB.ui.scale = nil
    elseif value and value >= WINDOW_SCALE_MIN and value <= WINDOW_SCALE_MAX then
        SideQuestDB.ui.scale = value
    else
        SideQuest.Print(string.format("Usage: /sq scale <%.2f-%.2f> or /sq scale reset (now %.2f)",
            WINDOW_SCALE_MIN, WINDOW_SCALE_MAX, SideQuestDB.ui.scale or WINDOW_DEFAULT_SCALE))
        return
    end
    UI.ApplyWindowScale()
    SideQuest.Print(string.format("Window scale: %.2f", SideQuestDB.ui.scale or WINDOW_DEFAULT_SCALE))
end, "scale <0.75-2>|reset - make the SideQuest window bigger or smaller")

function UI.Toggle()
    if UI.joinFrame and UI.joinFrame:IsShown() then
        UI.joinFrame:Hide()
        return
    end
    if UI.main and UI.main:IsShown() then
        UI.main:Hide()
        return
    end
    UI.Show()
end

--------------------------------------------------------------------------
-- YOU tab (first viewport): YOU chamber + GUILD NOW chamber side by side.
-- Everything below the ribbon lives in a scroll child so content never
-- clips the chamber and there's never a dead gap above the badges.
--------------------------------------------------------------------------

function UI.BuildYouPanel(body)
    local panel = CreateFrame("Frame", nil, body)
    panel:SetAllPoints(body)
    UI.panels.You = panel

    local you = createChamber(panel, "SideQuestYouChamber")
    you:SetPoint("TOPLEFT", 12, -12)
    you:SetPoint("BOTTOMLEFT", 12, 12)
    you:SetWidth(380)
    createRibbon(you, "You")

    local scroll, content = buildScroll(you.inner, -30)
    you.scroll, you.content = scroll, content

    -- state lines ("No standings yet -- ...") run longer than the column:
    -- they wrap at the sub-headings' width instead of running under the
    -- scroll bar and off the chamber
    local function wrapToColumn(fs)
        fs:SetWidth(320)
        fs:SetWordWrap(true)
        return fs
    end
    local nameRow = createNameRow(content, 16)
    nameRow:SetPoint("TOPLEFT", 0, 0)
    nameRow:SetWidth(320)
    nameRow.nameFS:SetWidth(224)
    nameRow.nameFS:SetWordWrap(false)
    nameRow.classFS:ClearAllPoints()
    nameRow.classFS:SetPoint("RIGHT")
    local rankText = wrapToColumn(makeFontString(content, FONT_BODY, 12, C.mist, "LEFT"))
    rankText:SetPoint("TOPLEFT", nameRow, "BOTTOMLEFT", 0, -4)
    local prText = wrapToColumn(makeFontString(content, FONT_BODY, 13, C.ink, "LEFT"))
    prText:SetPoint("TOPLEFT", rankText, "BOTTOMLEFT", 0, -10)

    -- EP/GP history: a compact labelled table (four weeks, dated, EP and GP
    -- as separate tabular-numeral columns) rather than bars, which can't
    -- carry a legend/baseline clearly at 0.64 scale.
    local historyHeading = createSubHeading(content, "EP / GP, last 4 weeks")
    historyHeading:SetPoint("TOPLEFT", prText, "BOTTOMLEFT", 0, -14)
    historyHeading:SetWidth(320)
    local historyTable = CreateFrame("Frame", nil, content)
    historyTable:SetPoint("TOPLEFT", historyHeading, "BOTTOMLEFT", 0, -6)
    historyTable:SetSize(320, 16 * 5)
    local histHeader = { week = makeFontString(historyTable, FONT_BODY, 10, C.mist2, "LEFT"),
        ep = makeFontString(historyTable, FONT_BODY, 10, C.mist2, "RIGHT"),
        gp = makeFontString(historyTable, FONT_BODY, 10, C.mist2, "RIGHT") }
    histHeader.week:SetPoint("TOPLEFT", 0, 0)
    histHeader.week:SetText(trackedCaps("Week"))
    histHeader.ep:SetPoint("TOPLEFT", 190, 0)
    histHeader.ep:SetWidth(55)
    histHeader.ep:SetText(trackedCaps("EP"))
    histHeader.gp:SetPoint("TOPLEFT", 255, 0)
    histHeader.gp:SetWidth(55)
    histHeader.gp:SetText(trackedCaps("GP"))
    historyTable.rows = {}
    for i = 1, 4 do
        local weekFS = makeFontString(historyTable, FONT_BODY, 12, C.ink, "LEFT")
        weekFS:SetPoint("TOPLEFT", 0, -16 * i)
        local epFS = makeFontString(historyTable, FONT_BODY, 12, C.gold, "RIGHT")
        epFS:SetPoint("TOPLEFT", 190, -16 * i)
        epFS:SetWidth(55)
        local gpFS = makeFontString(historyTable, FONT_BODY, 12, C.mist, "RIGHT")
        gpFS:SetPoint("TOPLEFT", 255, -16 * i)
        gpFS:SetWidth(55)
        historyTable.rows[i] = { week = weekFS, ep = epFS, gp = gpFS }
    end
    local baselineText = makeFontString(content, FONT_BODY_ITALIC, 10, C.inkFaint, "LEFT")
    baselineText:SetPoint("TOPLEFT", historyTable, "BOTTOMLEFT", 0, -2)
    baselineText:SetText("GP floor 100 -- it never decays below this baseline.")
    local historyEmpty = wrapToColumn(makeFontString(content, FONT_BODY, 11, C.mist2, "LEFT"))
    historyEmpty:SetPoint("TOPLEFT", historyHeading, "BOTTOMLEFT", 0, -6)
    historyEmpty:Hide()

    local nextEventHeading = createSubHeading(content, "Next event")
    nextEventHeading:SetPoint("TOPLEFT", baselineText, "BOTTOMLEFT", 0, -14)
    nextEventHeading:SetWidth(320)
    local nextEventTitle = wrapToColumn(makeFontString(content, FONT_BODY, 13, C.ink, "LEFT"))
    nextEventTitle:SetPoint("TOPLEFT", nextEventHeading, "BOTTOMLEFT", 0, -6)
    local nextEventMeta = wrapToColumn(makeFontString(content, FONT_BODY, 11, C.mist2, "LEFT"))
    nextEventMeta:SetPoint("TOPLEFT", nextEventTitle, "BOTTOMLEFT", 0, -2)

    local answerButtons = {}
    for i, answer in ipairs({ { "going", "Going" }, { "maybe", "Maybe" }, { "cant", "Can't" } }) do
        local btn = createButton(content, "quiet", answer[2], 72, 24)
        btn:SetPoint("TOPLEFT", nextEventMeta, "BOTTOMLEFT", (i - 1) * 78, -8)
        answerButtons[answer[1]] = btn
    end
    local signupState = wrapToColumn(makeFontString(content, FONT_BODY, 11, C.mist2, "LEFT"))
    signupState:SetPoint("TOPLEFT", answerButtons.going, "BOTTOMLEFT", 0, -8)

    local badgesHeading = createSubHeading(content, "Badges")
    badgesHeading:SetPoint("TOPLEFT", signupState, "BOTTOMLEFT", 0, -16)
    badgesHeading:SetWidth(320)
    local badgesText = wrapToColumn(makeFontString(content, FONT_BODY, 12, C.flavor, "LEFT"))
    badgesText:SetPoint("TOPLEFT", badgesHeading, "BOTTOMLEFT", 0, -6)
    local epgpAltsText = wrapToColumn(makeFontString(content, FONT_BODY, 12, C.mist, "LEFT"))
    epgpAltsText:SetPoint("TOPLEFT", badgesText, "BOTTOMLEFT", 0, -6)

    -- Sharing: five checkboxes for settings.share, one plain sentence each
    -- on what it shares with the guild's directory.
    local sharingHeading = createSubHeading(content, "Sharing")
    sharingHeading:SetPoint("TOPLEFT", epgpAltsText, "BOTTOMLEFT", 0, -16)
    sharingHeading:SetWidth(320)
    local sharingRows = {}
    local prevAnchor = sharingHeading
    for _, section in ipairs(SHARE_SECTIONS) do
        local cb = createCheckbox(content, 16)
        cb:SetPoint("TOPLEFT", prevAnchor, "BOTTOMLEFT", 0, -8)
        local labelFS = makeFontString(content, FONT_BODY, 12, C.ink, "LEFT")
        labelFS:SetPoint("LEFT", cb, "RIGHT", 6, 0)
        labelFS:SetText(section.label)
        local sentenceFS = makeFontString(content, FONT_BODY_ITALIC, 10, C.mist2, "LEFT")
        sentenceFS:SetPoint("TOPLEFT", cb, "BOTTOMLEFT", 2, -2)
        sentenceFS:SetWidth(310)
        if sentenceFS.SetWordWrap then sentenceFS:SetWordWrap(true) end
        sentenceFS:SetText(section.sentence)
        cb:SetScript("OnClick", function()
            SideQuestDB.settings.share = SideQuestDB.settings.share or {}
            SideQuestDB.settings.share[section.key] = cb:GetChecked() and true or false
        end)
        sharingRows[section.key] = { checkbox = cb, sentence = sentenceFS }
        prevAnchor = sentenceFS
    end
    you.sharingHeading, you.sharingRows = sharingHeading, sharingRows

    you.nameRow, you.rankText, you.prText = nameRow, rankText, prText
    you.historyHeading, you.historyTable, you.baselineText, you.historyEmpty =
        historyHeading, historyTable, baselineText, historyEmpty
    you.nextEventHeading, you.nextEventTitle, you.nextEventMeta, you.answerButtons, you.signupState =
        nextEventHeading, nextEventTitle, nextEventMeta, answerButtons, signupState
    you.badgesHeading, you.badgesText, you.epgpAltsText = badgesHeading, badgesText, epgpAltsText
    panel.you = you

    --------------------------------------------------------------
    -- GUILD NOW: online count, a short who's-on list, then the news feed
    --------------------------------------------------------------
    local guildNow = createChamber(panel, "SideQuestGuildNowChamber")
    guildNow:SetPoint("TOPRIGHT", -12, -12)
    guildNow:SetPoint("BOTTOMRIGHT", -12, 12)
    guildNow:SetPoint("LEFT", you, "RIGHT", 12, 0)
    createRibbon(guildNow, "Guild Now")

    local onlineText = makeFontString(guildNow.inner, FONT_BODY, 13, C.gold, "LEFT")
    onlineText:SetPoint("TOPLEFT", 14, -30)
    guildNow.onlineText = onlineText

    local ONLINE_LIST_ROWS = 5
    local onlineList = CreateFrame("Frame", nil, guildNow.inner)
    onlineList:SetPoint("TOPLEFT", 14, -50)
    onlineList:SetPoint("TOPRIGHT", guildNow.inner, "TOPRIGHT", -16, -50)
    onlineList:SetHeight(18 * ONLINE_LIST_ROWS)
    onlineList.rows = {}
    for i = 1, ONLINE_LIST_ROWS do
        local row = createNameRow(onlineList, 11)
        row:SetPoint("TOPLEFT", 0, -18 * (i - 1))
        row:SetPoint("TOPRIGHT", 0, -18 * (i - 1))
        row.nameFS:SetPoint("RIGHT", row, "CENTER", 10, 0)
        row.nameFS:SetWordWrap(false)
        row.classFS:ClearAllPoints()
        row.classFS:SetPoint("LEFT", row, "CENTER", 16, 0)
        local zoneFS = makeFontString(row, FONT_BODY, 10, C.mist2, "RIGHT")
        zoneFS:SetPoint("LEFT", row, "CENTER", 78, 0)
        zoneFS:SetPoint("RIGHT")
        zoneFS:SetWordWrap(false)
        row:HookScript("OnSizeChanged", function(_, width) zoneFS:SetShown(width >= 310) end)
        row.zoneFS = zoneFS
        onlineList.rows[i] = row
    end
    local seeAllBtn = createButton(guildNow.inner, "quiet", "See all", 90, 18)
    seeAllBtn:SetPoint("TOPLEFT", onlineList, "BOTTOMLEFT", 0, -2)
    seeAllBtn:SetScript("OnClick", function()
        UI.ShowTab("Guild")
    end)
    guildNow.onlineList, guildNow.seeAllBtn = onlineList, seeAllBtn

    local newsHeading = createSubHeading(guildNow.inner, "News")
    newsHeading:SetPoint("TOPLEFT", seeAllBtn, "BOTTOMLEFT", 0, -10)
    newsHeading:SetPoint("TOPRIGHT", onlineList, "BOTTOMRIGHT", 0, -30)
    guildNow.newsHeading = newsHeading

    local newsScroll, newsContent = buildScroll(guildNow.inner, nil)
    newsScroll:ClearAllPoints()
    newsScroll:SetPoint("TOPLEFT", newsHeading, "BOTTOMLEFT", 0, -6)
    newsScroll:SetPoint("BOTTOMRIGHT", -28, 14)
    fitListWidth(newsScroll, newsContent)
    guildNow.newsScroll, guildNow.newsContent = newsScroll, newsContent
    guildNow.newsRows = {}
    panel.guildNow = guildNow
end

--- The imported guild-member record owning `character` plus that
-- character's own imported entry, or nil/nil when no import record
-- matches. Site-imported keys are lowercase; a live client always
-- preserves display case (addon-identity-fix), so every lookup against
-- imported data compares lowered.
local function findImportedMember(character)
    if not character then
        return nil, nil
    end
    local key = character:lower()
    for _, m in ipairs((SideQuestDB.guild and SideQuestDB.guild.members) or {}) do
        for _, c in ipairs(m.characters or {}) do
            if c.name and c.name:lower() == key then
                return m, c
            end
        end
    end
    return nil, nil
end

--- This character's entry in the local guild-roster sweep (case-correct,
-- and the freshest source for name/class/rank), or nil when the sweep
-- hasn't run or hasn't reached this character yet.
local function liveRosterEntry(character)
    if not character then
        return nil
    end
    local key = character:lower()
    for _, m in ipairs((SideQuestDB.roster and SideQuestDB.roster.members) or {}) do
        if m.character and m.character:lower() == key then
            return m
        end
    end
    return nil
end

function UI.RefreshYou()
    local panel = UI.panels and UI.panels.You
    if not panel then
        return
    end
    local you, guildNow = panel.you, panel.guildNow
    local me = SideQuest.NormalizeUnit("player")
    local member, myChar = findImportedMember(me)
    local liveMe = liveRosterEntry(me)

    -- A local roster entry proves guild membership, not account ownership.
    local linked = member and member.member_id
    local hasImport = member or (SideQuestDB.guild and ((SideQuestDB.guild.generated_at or 0) > 0
        or next(SideQuestDB.guild.members or {}) ~= nil))
    if member or liveMe then
        setNameRow(you.nameRow, (liveMe and liveMe.character) or me, (liveMe and liveMe.class) or (myChar and myChar.class))
        local guildRank = (liveMe and liveMe.rank) or (member and member.rank) or "Member"
        if linked then
            local alts = #member.characters - 1
            you.rankText:SetText(guildRank .. (alts > 0 and ("  --  " .. alts .. (alts == 1 and " alt" or " alts")) or ""))
        else
            you.rankText:SetText(guildRank .. (hasImport and "  --  no character link in last sync" or "  --  awaiting site data"))
        end
    else
        setNameRow(you.nameRow, nil, nil, "Not in the guild roster yet")
        setStateText(you.rankText, "Waiting on a roster sweep or a site sync.", false)
    end

    local rows = SideQuest.Standings.GetDisplayRows()
    local myRow, rank, total = nil, nil, #rows
    local meKey = me and me:lower()
    for i, row in ipairs(rows) do
        for _, char in ipairs(row.characters or {}) do
            if meKey and char and char:lower() == meKey then
                myRow, rank = row, i
            end
        end
    end
    if myRow then
        you.prText:SetText(string.format("PR %.3f  --  rank %d of %d", myRow.pr or 0, rank, total))
    elseif not hasImport or not (member or liveMe) then
        setStateText(you.prText, "No guild data yet. Sync Companion, then /reload.", false)
    elseif not linked then
        setStateText(you.prText, "sidequest-guild.com/account/#characters\n"
            .. "Enter first and last name, then click Add.", false)
    else
        setStateText(you.prText, "No standings yet. An officer imports them after the first raid.", false)
    end

    -- four-week EP/GP table, drawn from the sheet (if we've asked and gotten an answer)
    local sheet = SideQuest.Sheet.lastAnswer
    if sheet and sheet.found and sheet.ledger and #sheet.ledger > 0 then
        you.historyTable:Show()
        you.baselineText:Show()
        you.historyEmpty:Hide()
        you.nextEventHeading:SetPoint("TOPLEFT", you.baselineText, "BOTTOMLEFT", 0, -14)
        local cutoff = now() - 28 * 24 * 60 * 60
        local epTotals, gpTotals = { 0, 0, 0, 0 }, { 0, 0, 0, 0 }
        for _, entry in ipairs(sheet.ledger) do
            if entry.at and entry.at >= cutoff then
                local weekIdx = math.min(4, math.floor((now() - entry.at) / (7 * 24 * 60 * 60)) + 1)
                local slot = 5 - weekIdx
                if entry.kind == "ep" then
                    epTotals[slot] = epTotals[slot] + (entry.amount or 0)
                elseif entry.kind == "gp" then
                    gpTotals[slot] = gpTotals[slot] + (entry.amount or 0)
                end
            end
        end
        for i = 1, 4 do
            local weekStart = now() - (4 - i + 1) * 7 * 24 * 60 * 60
            local row = you.historyTable.rows[i]
            row.week:SetText(date("%b %d", weekStart))
            row.ep:SetText(string.format("%.0f", epTotals[i]))
            row.gp:SetText(string.format("%.0f", gpTotals[i]))
        end
    else
        you.historyTable:Hide()
        you.baselineText:Hide()
        you.historyEmpty:Show()
        setStateText(you.historyEmpty, sheet and sheet.found and "No points recorded in the last four weeks."
            or "Raids > Points & Loot > Ask for my sheet", false)
        -- hidden regions still hold their space as anchors: hang the next
        -- section off the line that is showing
        you.nextEventHeading:SetPoint("TOPLEFT", you.historyEmpty, "BOTTOMLEFT", 0, -14)
    end

    -- next event + sign-up state, with the current answer highlighted
    local nextEvt = SideQuest.Events.Upcoming()[1]
    if nextEvt then
        you.nextEventTitle:SetText(nextEvt.title or "Event")
        local secs = (nextEvt.starts_at or 0) - now()
        you.nextEventMeta:SetText((secs > 0 and ("in " .. math.floor(secs / 3600) .. "h  --  ") or "in progress  --  ")
            .. date("%a %H:%M", nextEvt.starts_at or now()))
        local state, status = SideQuest.Signups.MyState(nextEvt.id)
        local statusToAnswer = { signed = "going", tentative = "maybe", absent = "cant" }
        local currentAnswer = statusToAnswer[status]
        for answer, btn in pairs(you.answerButtons) do
            btn:Show()
            btn:SetScript("OnClick", function()
                SideQuest.Signups.Answer(nextEvt.id, answer)
                UI.RefreshYou()
            end)
            btn:SetSelected(answer == currentAnswer)
        end
        if state == "sent" then
            setStateText(you.signupState, "Sent -- waiting for an officer", false)
        elseif state == "saved" then
            setStateText(you.signupState, "Saved (" .. status .. ") -- reaches the site at the next sync", false)
        else
            setStateText(you.signupState, "Not signed yet", false)
        end
        you.badgesHeading:SetPoint("TOPLEFT", you.signupState, "BOTTOMLEFT", 0, -16)
    else
        setStateText(you.nextEventTitle, "No events scheduled yet", true)
        you.nextEventMeta:SetText("")
        setStateText(you.signupState, "", false)
        -- nothing to answer: no buttons, and badges follow the title
        for _, btn in pairs(you.answerButtons) do
            btn:SetSelected(false)
            btn:Hide()
        end
        you.badgesHeading:SetPoint("TOPLEFT", you.nextEventTitle, "BOTTOMLEFT", 0, -16)
    end

    local badges = (member and member.badges) or {}
    if #badges > 0 then
        local names = {}
        for _, b in ipairs(badges) do
            table.insert(names, b.name)
        end
        you.badgesText:SetText(table.concat(names, ", "))
    else
        setStateText(you.badgesText, "None yet", true)
    end
    local altNames = {}
    local mainKey = ((member and member.main) or me)
    mainKey = mainKey and mainKey:lower()
    for _, c in ipairs((member and member.characters) or {}) do
        if c.name and (not mainKey or c.name:lower() ~= mainKey) then
            table.insert(altNames, displayName(c.name))
        end
    end
    you.epgpAltsText:SetText(string.format("Guild EP %.0f  --  attendance %.0f%%  --  alts: %s",
        (member and member.guild_ep) or 0, (member and (member.attendance_rate or 0) * 100) or 0,
        #altNames > 0 and table.concat(altNames, ", ") or "none"))
    for _, section in ipairs(SHARE_SECTIONS) do
        local share = SideQuestDB.settings.share
        local checked = not share or share[section.key] ~= false
        you.sharingRows[section.key].checkbox:SetChecked(checked)
    end
    -- the You column is a fixed stack: name, PR, four weeks, next event,
    -- answers, badges, guild EP line, sharing checklist
    setScrollContentHeight(you.scroll, 610)

    -- GUILD NOW
    local rosterMembers = (SideQuestDB.roster and SideQuestDB.roster.members) or {}
    local online = 0
    local onlineRows = {}
    for _, m in ipairs(rosterMembers) do
        if m.online then
            online = online + 1
            table.insert(onlineRows, m)
        end
    end
    table.sort(onlineRows, function(a, b) return (a.character or "") < (b.character or "") end)
    guildNow.onlineText:SetText(online .. " online")
    local shownOnline = math.min(#onlineRows, #guildNow.onlineList.rows)
    for i, row in ipairs(guildNow.onlineList.rows) do
        local m = onlineRows[i]
        if m then
            setNameRow(row, m.character, m.class)
            row.zoneFS:SetText(m.zone or "")
            row.zoneFS:SetShown(row:GetWidth() >= 310)
            row:Show()
        else
            row:Hide()
        end
    end
    -- the list is only as tall as its rows, so "See all" and the news
    -- follow the count instead of leaving five empty lines
    guildNow.onlineList:SetHeight(math.max(1, 18 * shownOnline))

    local newsItems = SideQuest.News.Get()
    for _, row in ipairs(guildNow.newsRows) do
        row:Hide()
    end
    if #newsItems == 0 then
        if not guildNow.emptyText then
            guildNow.emptyText = makeFontString(guildNow.newsContent, FONT_BODY, 12, C.mist2, "LEFT")
            guildNow.emptyText:SetPoint("TOPLEFT")
            guildNow.emptyText:SetPoint("TOPRIGHT")
            guildNow.emptyText:SetWordWrap(true)
        end
        setStateText(guildNow.emptyText, "No news yet -- boss kills, loot and announcements show up here.", true)
    elseif guildNow.emptyText then
        guildNow.emptyText:SetText("")
    end
    local shown = math.min(#newsItems, 5)
    for i = 1, shown do
        local item = newsItems[i]
        local row = guildNow.newsRows[i]
        if not row then
            row = createNewsRow(guildNow.newsContent)
            row:SetPoint("TOPRIGHT", 0, -32 * (i - 1))
            row.title:SetPoint("RIGHT", row, "RIGHT", 0, 6)
            row.title:SetWordWrap(false)
            row.meta:SetPoint("TOPRIGHT", row.title, "BOTTOMRIGHT", 0, -2)
            row.meta:SetWordWrap(false)
            guildNow.newsRows[i] = row
        end
        row:SetPoint("TOPLEFT", 0, -32 * (i - 1))
        setNewsIcon(row, item)
        row.title:SetText(item.text or NEWS_KIND_WORD[item.kind] or item.kind)
        row.meta:SetText((item.character and (displayName(item.character) .. "  ") or "") .. date("%m/%d %H:%M", item.at or now()))
        row:Show()
    end
    setScrollContentHeight(guildNow.newsScroll, 32 * shown)

    UI.RefreshFreshness()
end

--------------------------------------------------------------------------
-- GUILD tab: roster+, header row, search + online/class/rank filters,
-- alts grouped under their main (expand/collapse), online first
--------------------------------------------------------------------------

-- A member's directory detail, shown inline under their row once clicked:
-- level/spec/item level, professions with skill, attunements, tracked
-- reputations, cooldowns and how fresh the record is.
local GUILD_DETAIL_INDENT, GUILD_DETAIL_LINE = 28, 16

local function buildGuildDetail(content)
    local block = CreateFrame("Frame", nil, content)
    block:SetWidth(540)
    block.metaText = makeFontString(block, FONT_BODY, 12, C.ink, "LEFT")
    block.metaText:SetPoint("TOPLEFT", GUILD_DETAIL_INDENT, -6)
    block.metaText:SetWidth(340)
    block.metaText:SetWordWrap(false)
    block.freshnessText = makeFontString(block, FONT_BODY_ITALIC, 11, C.mist2, "RIGHT")
    block.freshnessText:SetPoint("TOPRIGHT", 0, -6)

    block.profHeading = createSubHeading(block, "Professions")
    block.profHeading:SetWidth(520)
    block.attuneHeading = createSubHeading(block, "Attunements")
    block.attuneHeading:SetWidth(520)
    block.attuneText = makeFontString(block, FONT_BODY, 12, C.mist, "LEFT")
    block.attuneText:SetWidth(500)
    if block.attuneText.SetWordWrap then block.attuneText:SetWordWrap(true) end
    block.repHeading = createSubHeading(block, "Reputations")
    block.repHeading:SetWidth(520)
    block.cdHeading = createSubHeading(block, "Cooldowns")
    block.cdHeading:SetWidth(520)
    block.profRows, block.repRows, block.cdRows = {}, {}, {}
    return block
end

--- A character's entry from the last site import ("Game import" contract
-- GameImportCharacter, additive fields all nil/empty when the import
-- predates them or has no record for the character). Only consulted
-- when the live directory hasn't supplied that section's data yet; a
-- live scan always wins.
local function importedCharacter(character)
    if not character then
        return nil
    end
    -- Site-imported keys are lowercase; a live client preserves display
    -- case (addon-identity-fix), so compare lowered.
    local key = character:lower()
    for _, member in ipairs((SideQuestDB.guild and SideQuestDB.guild.members) or {}) do
        for _, char in ipairs(member.characters or {}) do
            if char.name and char.name:lower() == key then
                return char
            end
        end
    end
    return nil
end

--- Imported reputations (GameImportReputation), filtered to
-- SideQuest.Data.REPUTATIONS and ordered by that list, or nil when the
-- import has nothing on the tracked list.
local function importedTrackedReputations(imported)
    local tracked = SideQuest.Data and SideQuest.Data.REPUTATIONS
    if not (tracked and imported and imported.reputations and #imported.reputations > 0) then
        return nil
    end
    local byFaction = {}
    for _, rep in ipairs(imported.reputations) do
        byFaction[rep.faction_id] = rep
    end
    local out = {}
    for _, def in ipairs(tracked) do
        local rep = byFaction[def.faction_id]
        if rep then table.insert(out, rep) end
    end
    if #out == 0 then return nil end
    return out
end

--- A live reputation row: "Label: Standing (value)".
local function liveReputationLine(rep)
    local label = reputationLabel(rep.faction_id)
    return label .. ": " .. (STANDING_WORD[rep.standing] or "--") .. (rep.value and (" (" .. rep.value .. ")") or "")
end

--- An imported reputation row: "Label: Standing (value/max)", or just the
-- standing word at Exalted or when the import has no max.
local function importedReputationLine(rep)
    local label = reputationLabel(rep.faction_id)
    local word = STANDING_WORD[rep.standing] or "--"
    if rep.standing == 8 or not rep.max or rep.max == 0 then
        return label .. ": " .. word
    end
    return label .. ": " .. word .. " (" .. (rep.value or 0) .. "/" .. rep.max .. ")"
end

--- Fills `block` with `character`'s directory record and returns the
-- height it used, so the caller can offset rows below it.
function UI.PaintGuildDetail(block, character)
    local Directory = SideQuest.Directory
    local entry = Directory and Directory.Get and Directory.Get(character)
    local charData = entry and entry.char and entry.char.d
    local profData = entry and entry.prof and entry.prof.d
    local cdData = entry and entry.cd and entry.cd.d
    local imported = importedCharacter(character)

    local metaParts = {}
    local class = charData and CLASS_WORD[classKey(charData.class)]
    if class then table.insert(metaParts, class) end
    if charData and charData.level then table.insert(metaParts, "Level " .. charData.level) end
    local spec, specFromImport = charData and charData.spec, false
    if not spec and imported and imported.spec then
        spec, specFromImport = imported.spec, true
    end
    if spec then table.insert(metaParts, spec .. (specFromImport and " (from Battle.net)" or "")) end
    local ilvl = (charData and charData.item_level) or (imported and imported.item_level)
    if ilvl then table.insert(metaParts, "ilvl " .. string.format("%.1f", ilvl)) end
    block.metaText:SetText(table.concat(metaParts, "  --  "))
    local freshness = recordFreshness(entry)
    setStateText(block.freshnessText, freshness and ("Record " .. ago(freshness)) or "No directory record yet", not freshness)

    local y = 34
    local function listOrEmpty(heading, list, rows, emptyKey, emptyMsg, lineFn)
        heading:ClearAllPoints()
        heading:SetPoint("TOPLEFT", 20, -y)
        y = y + 18
        for _, r in ipairs(rows) do r:Hide() end
        if list and #list > 0 then
            if block[emptyKey] then block[emptyKey]:Hide() end
            for i, item in ipairs(list) do
                local row = rows[i]
                if not row then
                    row = makeFontString(block, FONT_BODY, 12, C.mist, "LEFT")
                    rows[i] = row
                end
                row:ClearAllPoints()
                row:SetPoint("TOPLEFT", GUILD_DETAIL_INDENT, -y)
                row:SetText(lineFn(item))
                row:Show()
                y = y + GUILD_DETAIL_LINE
            end
        else
            if not block[emptyKey] then
                block[emptyKey] = makeFontString(block, FONT_BODY_ITALIC, 11, C.mist2, "LEFT")
            end
            block[emptyKey]:ClearAllPoints()
            block[emptyKey]:SetPoint("TOPLEFT", GUILD_DETAIL_INDENT, -y)
            block[emptyKey]:SetText(emptyMsg)
            block[emptyKey]:Show()
            y = y + GUILD_DETAIL_LINE
        end
        y = y + 6
    end

    local profList, profFromImport = profData and profData.professions, false
    if not (profList and #profList > 0) and imported and imported.professions and #imported.professions > 0 then
        profList, profFromImport = imported.professions, true
    end
    block.profHeading.label:SetText(trackedCaps(profFromImport and "Professions (from Battle.net)" or "Professions"))
    listOrEmpty(block.profHeading, profList, block.profRows, "profEmptyText",
        "No professions on record.", function(p)
            return p.name .. ": " .. (p.skill or 0) .. " / " .. (p.max_skill or "--")
        end)

    block.attuneHeading:ClearAllPoints()
    block.attuneHeading:SetPoint("TOPLEFT", 20, -y)
    y = y + 18
    block.attuneText:ClearAllPoints()
    block.attuneText:SetPoint("TOPLEFT", GUILD_DETAIL_INDENT, -y)
    if charData and charData.attunements and #charData.attunements > 0 then
        local labels = {}
        for _, key in ipairs(charData.attunements) do
            table.insert(labels, attunementLabel(key))
        end
        block.attuneText:SetText(table.concat(labels, ", "))
    else
        block.attuneText:SetText("None on record.")
    end
    y = y + GUILD_DETAIL_LINE + 6

    local repList, repFromImport = charData and charData.reputations, false
    if not (repList and #repList > 0) then
        local trackedImported = importedTrackedReputations(imported)
        if trackedImported then
            repList, repFromImport = trackedImported, true
        end
    end
    block.repHeading.label:SetText(trackedCaps(repFromImport and "Reputations (from Battle.net)" or "Reputations"))
    listOrEmpty(block.repHeading, repList, block.repRows, "repEmptyText",
        "No tracked reputations on record.", repFromImport and importedReputationLine or liveReputationLine)

    listOrEmpty(block.cdHeading, cdData and cdData.cooldowns, block.cdRows, "cdEmptyText",
        "No tracked cooldowns on record.", function(cd)
            local def
            for _, d in ipairs(cooldownDefs()) do
                if d.key == cd.key then def = d break end
            end
            return (def and (def.label or labelFromKey(def.key)) or labelFromKey(cd.key)) .. ": " .. readyWord(cd.ready_at)
        end)

    y = y + 4
    block:SetHeight(y)
    return y
end

-- The same anchors drive the header and every row. Name and zone absorb
-- changes in window width. A long name, rank or zone stays on one line.
local function guildColumns(row, name, class, level, rank, zone, seen)
    name:SetPoint("RIGHT", row, "CENTER", -150, 0)
    class:SetPoint("LEFT", row, "CENTER", -140, 0)
    class:SetWidth(66)
    level:SetPoint("RIGHT", row, "CENTER", -36, 0)
    level:SetWidth(36)
    rank:SetPoint("LEFT", row, "CENTER", -20, 0)
    rank:SetWidth(104)
    zone:SetPoint("LEFT", row, "CENTER", 94, 0)
    zone:SetPoint("RIGHT", row, "RIGHT", -100, 0)
    seen:SetPoint("RIGHT", row, "RIGHT", -4, 0)
    seen:SetWidth(86)
    for _, fs in ipairs({ name, class, level, rank, zone, seen }) do
        fs:SetWordWrap(false)
    end
end

function UI.BuildGuildPanel(body)
    local panel = CreateFrame("Frame", nil, body)
    panel:SetAllPoints(body)
    panel:Hide()
    UI.panels.Guild = panel

    local chamber = sectionChamber(panel, "SideQuestGuildChamber")
    local toolbar = CreateFrame("Frame", nil, chamber.inner)
    toolbar:SetPoint("TOPLEFT", 14, -10)
    toolbar:SetPoint("TOPRIGHT", -24, -10)
    toolbar:SetHeight(26)
    local searchBox = CreateFrame("EditBox", nil, toolbar, "InputBoxTemplate")
    searchBox:SetHeight(26)
    searchBox:SetPoint("LEFT")
    searchBox:SetAutoFocus(false)
    searchBox:SetScript("OnTextChanged", function()
        UI.RefreshGuild()
    end)
    skinEditBox(searchBox, "Search members")
    chamber.searchBox = searchBox
    submitOnEnter(searchBox) -- it filters as you type; Enter just lets go

    local onlineOnly = createCheckbox(toolbar, 16)
    searchBox:SetPoint("RIGHT", onlineOnly, "LEFT", -16, 0)
    local onlineOnlyLabel = makeFontString(toolbar, FONT_BODY, 12, C.mist, "LEFT")
    onlineOnlyLabel:SetPoint("LEFT", onlineOnly, "RIGHT", 4, 0)
    onlineOnlyLabel:SetText("Online only")
    onlineOnly:SetScript("OnClick", function() UI.RefreshGuild() end)
    chamber.onlineOnly = onlineOnly

    local classFilterBtn = createButton(toolbar, "quiet", "Class: All", 116, 26)
    onlineOnly:SetPoint("RIGHT", classFilterBtn, "LEFT", -88, 0)
    chamber.classFilter = nil
    classFilterBtn:SetScript("OnClick", function()
        local order = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }
        local idx = 0
        for i, v in ipairs(order) do
            if v == chamber.classFilter then idx = i end
        end
        chamber.classFilter = order[idx + 1]
        classFilterBtn:SetText("Class: " .. (chamber.classFilter and CLASS_WORD[chamber.classFilter] or "All"))
        UI.RefreshGuild()
    end)
    chamber.classFilterBtn = classFilterBtn

    local rankFilterBtn = createButton(toolbar, "quiet", "Rank: All", 156, 26)
    rankFilterBtn:SetPoint("RIGHT")
    rankFilterBtn.label:SetWidth(144)
    rankFilterBtn.label:SetWordWrap(false)
    classFilterBtn:SetPoint("RIGHT", rankFilterBtn, "LEFT", -8, 0)
    chamber.rankFilter = nil
    rankFilterBtn:SetScript("OnClick", function()
        local ranks, seen = {}, {}
        for _, r in ipairs(SideQuest.Roster.MergedRows()) do
            if r.rank and not seen[r.rank] then
                seen[r.rank] = true
                table.insert(ranks, r.rank)
            end
        end
        local idx = 0
        for i, v in ipairs(ranks) do
            if v == chamber.rankFilter then idx = i end
        end
        chamber.rankFilter = ranks[idx + 1]
        rankFilterBtn:SetText("Rank: " .. (chamber.rankFilter or "All"))
        UI.RefreshGuild()
    end)
    chamber.rankFilterBtn = rankFilterBtn

    local header = CreateFrame("Frame", nil, chamber.inner)
    header:SetPoint("TOPLEFT", toolbar, "BOTTOMLEFT", 0, -8)
    header:SetPoint("TOPRIGHT", toolbar, "BOTTOMRIGHT", 0, -8)
    header:SetHeight(24)
    local function headerLabel(text, justify)
        local fs = makeFontString(header, FONT_DISPLAY, 11, C.mist, justify or "LEFT")
        fs:SetText(text)
        return fs
    end
    local name = headerLabel("Name")
    name:SetPoint("LEFT", 36, 0)
    guildColumns(header, name, headerLabel("Class"), headerLabel("Lvl", "RIGHT"),
        headerLabel("Rank"), headerLabel("Zone"), headerLabel("Last seen", "RIGHT"))
    local headerLine = hairline(header)
    headerLine:SetPoint("BOTTOMLEFT")
    headerLine:SetPoint("BOTTOMRIGHT")

    local scroll, content = buildScroll(chamber.inner)
    scroll:ClearAllPoints()
    scroll:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -2)
    scroll:SetPoint("BOTTOMRIGHT", -24, 12)
    fitListWidth(scroll, content)
    chamber.scroll, chamber.content, chamber.rows = scroll, content, {}
    chamber.expanded = {}
    chamber.detailBlock = buildGuildDetail(content)
    panel.chamber = chamber
end

local function buildGuildRow(content)
    local ui = CreateFrame("Button", nil, content)
    ui:SetHeight(26)
    local highlight = ui:CreateTexture(nil, "BACKGROUND")
    highlight:SetAllPoints(ui)
    highlight:SetColorTexture(0.52, 0.48, 0.94, 0.14)
    -- Everything in the row anchors to the row itself: a region anchored to
    -- a frame whose rect is invalid (one point and no explicit height, as a
    -- width-only spacer frame had here) is never drawn in game, which is
    -- what blanked every name, gem and status word in the Guild tab.
    ui.expandBtn = UI.CreateExpandButton(ui)
    ui.expandBtn:SetPoint("LEFT", 0, 0)
    ui.statusIcon = ui:CreateTexture(nil, "ARTWORK")
    ui.statusIcon:SetSize(10, 10)
    ui.statusIcon:SetTexture(MEDIA_TEX .. "Gem")
    ui.statusIcon:SetPoint("LEFT", 20, 0)
    ui.nameRow = createNameRow(ui, 13)
    ui.nameRow:SetPoint("LEFT", ui.statusIcon, "RIGHT", 6, 0)
    ui.nameRow.classFS:ClearAllPoints()
    ui.levelText = makeFontString(ui, FONT_BODY, 12, C.ink, "RIGHT")
    ui.rankText = makeFontString(ui, FONT_BODY, 12, C.mist, "LEFT")
    ui.zoneText = makeFontString(ui, FONT_BODY, 12, C.mist, "LEFT")
    ui.lastSeenText = makeFontString(ui, FONT_BODY, 11, C.mist2, "RIGHT")
    guildColumns(ui, ui.nameRow.nameFS, ui.nameRow.classFS, ui.levelText, ui.rankText, ui.zoneText, ui.lastSeenText)
    ui.inviteBtn = createButton(ui, "quiet", "Invite", 54, 22)
    ui.inviteBtn:SetPoint("RIGHT", -4, 0)
    ui.whisperBtn = createButton(ui, "quiet", "Whisper", 66, 22)
    ui.whisperBtn:SetPoint("RIGHT", ui.inviteBtn, "LEFT", -6, 0)
    ui.whisperBtn:Hide()
    ui.inviteBtn:Hide()
    -- Whisper/Invite sit inside the row's own hit rect, so moving the
    -- pointer onto either child button still fires the row's OnLeave (the
    -- child takes mouse focus) even though the pointer never left the row;
    -- that used to hide the buttons right back under the pointer, which
    -- immediately re-triggered the row's OnEnter -- an endless flicker.
    -- ui:IsMouseOver() is true for the whole time the pointer is anywhere
    -- over the row OR either button, so only a real exit hides them. The
    -- buttons' own OnLeave (createButton's hover-paint reset) is hooked,
    -- not replaced, as a backstop for the same reason.
    local function updateHoverButtons()
        local active = ui.selected or ui:IsMouseOver()
        highlight:SetShown(active)
        ui.lastSeenText:SetShown(not active)
        ui.zoneText:SetPoint("RIGHT", ui, "RIGHT", active and -140 or -100, 0)
        ui.whisperBtn:SetShown(active)
        ui.inviteBtn:SetShown(active)
    end
    ui:SetScript("OnEnter", updateHoverButtons)
    ui:SetScript("OnLeave", updateHoverButtons)
    ui.whisperBtn:HookScript("OnLeave", updateHoverButtons)
    ui.inviteBtn:HookScript("OnLeave", updateHoverButtons)
    ui.updateHoverButtons = updateHoverButtons
    return ui
end

function UI.RefreshGuild()
    local panel = UI.panels and UI.panels.Guild
    if not panel then
        return
    end
    local chamber = panel.chamber
    if not SideQuest.Roster.IsAvailable() and not (SideQuestDB.guild and #SideQuestDB.guild.members > 0) then
        if not chamber.emptyText then
            chamber.emptyText = makeFontString(chamber.content, FONT_BODY, 12, C.mist2, "LEFT")
            chamber.emptyText:SetPoint("TOPLEFT")
        end
        setStateText(chamber.emptyText, "Roster API unavailable here; sync from the site for a snapshot.", true)
        for _, r in ipairs(chamber.rows) do r:Hide() end
        chamber.detailBlock:Hide()
        return
    elseif chamber.emptyText then
        chamber.emptyText:SetText("")
    end

    local query = (chamber.searchBox:GetText() or ""):lower()
    local rows = SideQuest.Roster.MergedRows()

    -- group by member (main + alts), keeping the main row's identity for sort/filter
    local groups, order = {}, {}
    for _, r in ipairs(rows) do
        local key = r.member_id or ("char:" .. r.character)
        if not groups[key] then
            groups[key] = { main = nil, alts = {}, online = false }
            table.insert(order, key)
        end
        local g = groups[key]
        g.online = g.online or r.online
        if r.is_main or not g.main then
            if g.main then table.insert(g.alts, g.main) end
            g.main = r
        else
            table.insert(g.alts, r)
        end
    end

    local shownGroups = {}
    for _, key in ipairs(order) do
        local g = groups[key]
        local name = (g.main.member_name or g.main.character or ""):lower()
        local matchesQuery = query == "" or name:find(query, 1, true)
        local matchesOnline = not chamber.onlineOnly:GetChecked() or g.online
        local matchesClass = not chamber.classFilter or g.main.class == chamber.classFilter
            or (function() for _, a in ipairs(g.alts) do if a.class == chamber.classFilter then return true end end return false end)()
        local matchesRank = not chamber.rankFilter or g.main.rank == chamber.rankFilter
        if matchesQuery and matchesOnline and matchesClass and matchesRank then
            table.insert(shownGroups, g)
        end
    end
    table.sort(shownGroups, function(a, b)
        if a.online ~= b.online then return a.online end
        return (a.main.member_name or a.main.character or "") < (b.main.member_name or b.main.character or "")
    end)

    for _, r in ipairs(chamber.rows) do
        r:Hide()
    end
    -- shown again below only under its member's row; left up, it would
    -- sit over the empty-list line at its last position
    chamber.detailBlock:Hide()
    if #shownGroups == 0 then
        if not chamber.noResultText then
            chamber.noResultText = makeFontString(chamber.content, FONT_BODY, 12, C.mist2, "LEFT")
            chamber.noResultText:SetPoint("TOPLEFT")
            chamber.noResultText:SetWidth(500)
            chamber.noResultText:SetWordWrap(true)
        end
        local message
        if #order == 0 then
            -- No member groups at all, before any filter is applied: nobody has ever
            -- been imported or swept, not "filters hide everyone".
            message = "No guild data yet -- SideQuest Companion loads it at login, "
                .. "or ask an officer to paste the site's import with /sq import."
        elseif query ~= "" then
            message = "No one matches '" .. query .. "'."
        else
            message = "No members match these filters."
        end
        setStateText(chamber.noResultText, message, true)
        return
    elseif chamber.noResultText then
        chamber.noResultText:SetText("")
    end

    local function paintRow(ui, r, indent)
        ui.expandBtn:ClearAllPoints()
        ui.expandBtn:SetPoint("LEFT", indent - 20, 0)
        ui.statusIcon:ClearAllPoints()
        ui.statusIcon:SetPoint("LEFT", indent, 0)
        local gem = r.online and C.online or C.offline
        ui.statusIcon:SetVertexColor(gem[1], gem[2], gem[3], 1)
        setNameRow(ui.nameRow, r.character, r.class)
        ui.levelText:SetText(r.level and r.level ~= 0 and tostring(r.level) or "--")
        ui.rankText:SetText(r.rank or "")
        ui.zoneText:SetText(r.zone or "")
        -- same tint as the gem: online reads green, offline muted
        ui.lastSeenText:SetText(r.online and "Online"
            or (r.last_online_hours and (r.last_online_hours .. "h ago") or "Offline"))
        textColor(ui.lastSeenText, gem, r.online and "green" or "text2")
        ui.whisperBtn:SetScript("OnClick", function()
            SideQuest.Whisper(r.character)
        end)
        ui.inviteBtn:SetScript("OnClick", function()
            SideQuest.Invite(r.character)
        end)
        ui.inviteBtn:SetEnabled(SideQuest.DisplayIsOfficer())
        ui.selected = (chamber.selectedCharacter == r.character)
        ui.updateHoverButtons()
        ui:SetScript("OnClick", function()
            chamber.selectedCharacter = (chamber.selectedCharacter == r.character) and nil or r.character
            UI.RefreshGuild()
        end)
        ui:Show()
    end

    local y, i = 0, 0
    for _, g in ipairs(shownGroups) do
        i = i + 1
        local ui = chamber.rows[i]
        if not ui then
            ui = buildGuildRow(chamber.content)
            chamber.rows[i] = ui
        end
        local expandKey = g.main.member_id or g.main.character
        local hasAlts = #g.alts > 0
        ui.expandBtn:SetExpanded(chamber.expanded[expandKey])
        ui.expandBtn:SetShown(hasAlts)
        ui.expandBtn:SetScript("OnClick", function()
            chamber.expanded[expandKey] = not chamber.expanded[expandKey]
            UI.RefreshGuild()
        end)
        ui:SetPoint("TOPLEFT", 0, -y)
        ui:SetPoint("TOPRIGHT", 0, -y)
        paintRow(ui, g.main, 20)
        y = y + 26
        if chamber.selectedCharacter == g.main.character then
            chamber.detailBlock:ClearAllPoints()
            chamber.detailBlock:SetPoint("TOPLEFT", 20, -y)
            local used = UI.PaintGuildDetail(chamber.detailBlock, g.main.character)
            chamber.detailBlock:Show()
            y = y + used
        end
        if hasAlts and chamber.expanded[expandKey] then
            for _, alt in ipairs(g.alts) do
                i = i + 1
                local altUi = chamber.rows[i]
                if not altUi then
                    altUi = buildGuildRow(chamber.content)
                    chamber.rows[i] = altUi
                end
                altUi:SetPoint("TOPLEFT", 0, -y)
                altUi:SetPoint("TOPRIGHT", 0, -y)
                paintRow(altUi, alt, 46)
                y = y + 26
                if chamber.selectedCharacter == alt.character then
                    chamber.detailBlock:ClearAllPoints()
                    chamber.detailBlock:SetPoint("TOPLEFT", 20, -y)
                    local used = UI.PaintGuildDetail(chamber.detailBlock, alt.character)
                    chamber.detailBlock:Show()
                    y = y + used
                end
            end
        end
    end
    setScrollContentHeight(chamber.scroll, y)
end

--------------------------------------------------------------------------
-- CRAFTERS tab: three sub-views on native top tabs (the Console's
-- pattern) -- Search (recipe/profession lookup: the legacy CRAFT_Q
-- answers plus the directory's instant WhoCrafts), Professions (who has
-- a profession, best skill first, online first) and Cooldowns (who has a
-- craft cooldown and when it's ready). The selected sub-tab names the
-- view, so these chambers carry no ribbon of their own.
--------------------------------------------------------------------------

function UI.BuildCraftersPanel(body)
    local panel = CreateFrame("Frame", nil, body)
    panel:SetAllPoints(body)
    panel:Hide()
    UI.panels.Crafters = panel

    local CRAFTERS_TAB_TOP = 30
    panel.subButtons = {}
    local prev
    for _, name in ipairs(CRAFTERS_SUBTABS) do
        local btn = UI.CreatePanelTab(panel, name, true)
        if prev then
            btn:SetPoint("LEFT", prev, "RIGHT", 3, 0)
        else
            btn:SetPoint("BOTTOMLEFT", panel, "TOPLEFT", 26, -CRAFTERS_TAB_TOP)
        end
        prev = btn
        UI.SetPanelTabSelected(btn, false)
        btn:SetScript("OnClick", function()
            UI.ShowCraftersSub(name)
        end)
        panel.subButtons[name] = btn
    end
    panel.tabTop = CRAFTERS_TAB_TOP
    panel.subPanels = {}

    UI.BuildCraftersSearch(panel)
    UI.BuildCraftersProfessions(panel)
    UI.BuildCraftersCooldowns(panel)
end

function UI.ShowCraftersSub(name)
    local panel = UI.panels.Crafters
    for subName, sub in pairs(panel.subPanels) do
        if subName == name then
            sub:Show()
            UI.PlayCrossfade(sub)
        else
            sub:Hide()
        end
    end
    for subName, btn in pairs(panel.subButtons) do
        UI.SetPanelTabSelected(btn, subName == name)
    end
    panel.activeSub = name
    if name == "Search" then
        UI.RefreshCraftersSearch()
    elseif name == "Professions" then
        UI.RefreshCraftersProfessions()
    elseif name == "Cooldowns" then
        UI.RefreshCraftersCooldowns()
    end
end

function UI.RefreshCrafters()
    local panel = UI.panels and UI.panels.Crafters
    if not panel then
        return
    end
    UI.ShowCraftersSub(panel.activeSub or CRAFTERS_SUBTABS[1])
end

local function makeCraftersSub(panel, key)
    local sub = CreateFrame("Frame", nil, panel)
    sub:SetPoint("TOPLEFT", panel, "TOPLEFT", 12, -panel.tabTop)
    sub:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -12, 6)
    sub:Hide()
    panel.subPanels[key] = sub
    return sub
end

-- Search: recipe/profession text search, answered from both the legacy
-- CRAFT_Q/CRAFT_A results and the directory's instant WhoCrafts lookup.

function UI.BuildCraftersSearch(panel)
    local sub = makeCraftersSub(panel, "Search")
    local chamber = createChamber(sub, "SideQuestCraftersSearchChamber")
    chamber:SetAllPoints(sub)

    local searchBox = CreateFrame("EditBox", nil, chamber.inner, "InputBoxTemplate")
    skinEditBox(searchBox, "Recipe or profession")
    searchBox:SetSize(260, 26)
    searchBox:SetPoint("TOPLEFT", 14, -10)
    searchBox:SetAutoFocus(false)
    local searchBtn = createButton(chamber.inner, "primary", "Search", 80, 26)
    searchBtn:SetPoint("LEFT", searchBox, "RIGHT", 8, 0)
    searchBtn:SetScript("OnClick", function()
        local text = searchBox:GetText()
        if text and text ~= "" then
            if SideQuest.Crafters and SideQuest.Crafters.Query then
                SideQuest.Crafters.Query(text)
            end
            chamber.lastQuery = text
            UI.RefreshCraftersSearch()
        end
    end)
    chamber.searchBox, chamber.searchBtn = searchBox, searchBtn
    submitOnEnter(searchBox, searchBtn)

    local summaryText = makeFontString(chamber.inner, FONT_BODY, 11, C.mist2, "LEFT")
    summaryText:SetPoint("TOPLEFT", searchBox, "BOTTOMLEFT", 0, -8)
    chamber.summaryText = summaryText

    local scroll, content = buildScroll(chamber.inner, -64)
    fitListWidth(scroll, content)
    chamber.scroll, chamber.content, chamber.groupRows = scroll, content, {}
    panel.searchChamber = chamber
end

function UI.RefreshCraftersSearch()
    local panel = UI.panels and UI.panels.Crafters
    if not panel or not panel.searchChamber then
        return
    end
    local chamber = panel.searchChamber

    for _, g in ipairs(chamber.groupRows) do
        g.header:Hide()
        for _, r in ipairs(g.rows) do r:Hide() end
    end

    -- bucket by recipe name (or by profession, when a crafter matched on
    -- profession rather than a specific recipe), merging the legacy
    -- CRAFT_Q answers with the directory's instant WhoCrafts so the same
    -- character never appears twice under one recipe.
    local recipeBuckets, recipeOrder, seenInRecipe = {}, {}, {}
    local professionMembers, professionOrder = {}, {}
    local seenCharacters, total = {}, 0

    local function countProfession(profession, character)
        if not profession then
            return
        end
        if not professionMembers[profession] then
            professionMembers[profession] = {}
            table.insert(professionOrder, profession)
        end
        professionMembers[profession][character] = true
    end

    local function addEntry(recipeKey, character, skill, online)
        local dedupeKey = recipeKey .. "\0" .. character
        if seenInRecipe[dedupeKey] then
            return
        end
        seenInRecipe[dedupeKey] = true
        if not recipeBuckets[recipeKey] then
            recipeBuckets[recipeKey] = {}
            table.insert(recipeOrder, recipeKey)
        end
        table.insert(recipeBuckets[recipeKey], { character = character, skill = skill, online = online and true or false })
    end

    for character, row in pairs(SideQuest.Crafters.results or {}) do
        if not seenCharacters[character] then
            seenCharacters[character] = true
            total = total + 1
        end
        countProfession(row.profession, character)
        if row.recipes and #row.recipes > 0 then
            for _, recipe in ipairs(row.recipes) do
                addEntry(recipe.name, character, row.skill, row.online)
            end
        else
            addEntry("Profession: " .. (row.profession or "?"), character, row.skill, row.online)
        end
    end

    local query = chamber.lastQuery
    if query and query ~= "" and SideQuest.Directory and SideQuest.Directory.WhoCrafts then
        for _, hit in ipairs(SideQuest.Directory.WhoCrafts(query) or {}) do
            if not seenCharacters[hit.character] then
                seenCharacters[hit.character] = true
                total = total + 1
            end
            countProfession(hit.profession, hit.character)
            local recipeKey = hit.recipe_name or ("Profession: " .. (hit.profession or "?"))
            addEntry(recipeKey, hit.character, hit.skill, hit.online)
        end
    end

    local summaryParts = {}
    for _, prof in ipairs(professionOrder) do
        local count = 0
        for _ in pairs(professionMembers[prof]) do count = count + 1 end
        table.insert(summaryParts, prof .. " (" .. count .. ")")
    end
    if #summaryParts > 0 then
        chamber.summaryText:SetText(table.concat(summaryParts, "  --  "))
    else
        chamber.summaryText:SetText("")
    end

    if total == 0 then
        if not chamber.emptyText then
            chamber.emptyText = makeFontString(chamber.content, FONT_BODY, 12, C.mist2, "LEFT")
            chamber.emptyText:SetPoint("TOPLEFT")
        end
        setStateText(chamber.emptyText, query and "No matching crafters yet. Try a shorter recipe or profession name."
            or "Search a recipe or profession above to see who can craft it.", false)
        return
    elseif chamber.emptyText then
        chamber.emptyText:SetText("")
    end

    local y = 0
    local gi = 0
    for _, recipeName in ipairs(recipeOrder) do
        gi = gi + 1
        local g = chamber.groupRows[gi]
        if not g then
            g = { header = createSubHeading(chamber.content, ""), rows = {} }
            g.header:SetWidth(540)
            chamber.groupRows[gi] = g
        end
        g.header:ClearAllPoints()
        g.header:SetPoint("TOPLEFT", 0, -y)
        g.header.label:SetText(trackedCaps(recipeName))
        g.header:Show()
        y = y + 18

        local crafters = recipeBuckets[recipeName]
        table.sort(crafters, function(a, b)
            if a.online ~= b.online then return a.online end
            return a.character < b.character
        end)
        for ri, entry in ipairs(crafters) do
            local row = g.rows[ri]
            if not row then
                row = CreateFrame("Frame", nil, chamber.content)
                row:SetHeight(26)
                row.nameRow = createNameRow(row, 12)
                row.nameRow:SetPoint("LEFT", 4, 0)
                row.nameRow.nameFS:SetPoint("RIGHT", row, "CENTER", -12, 0)
                row.nameRow.nameFS:SetWordWrap(false)
                row.skillText = makeFontString(row, FONT_BODY, 12, C.mist, "LEFT")
                row.skillText:SetPoint("LEFT", row, "CENTER", 0, 0)
                row.whisperBtn = createButton(row, "quiet", "Whisper", 70, 22)
                row.whisperBtn:SetPoint("RIGHT", 0, 0)
                g.rows[ri] = row
            end
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", 0, -y)
            row:SetPoint("TOPRIGHT", 0, -y)
            setNameRow(row.nameRow, entry.character, nil)
            row.skillText:SetText((entry.skill and ("skill " .. entry.skill) or "") .. (entry.online and "  (online)" or "  (offline)"))
            row.whisperBtn:SetScript("OnClick", function()
                SideQuest.Whisper(entry.character)
            end)
            row:Show()
            y = y + 26
        end
        y = y + 6
    end
    setScrollContentHeight(chamber.scroll, y)
end


--- The learned-recipe count for one member's profession (ByProfession
-- doesn't carry it, so this reads the member's own prof section) and
-- when that member was last heard from at all (Directory.Get's seen_at).
local function craftersRecipeCount(character, profession)
    local Directory = SideQuest.Directory
    local d = Directory and Directory.Section and Directory.Section(character, "prof")
    if not d or not d.professions then
        return nil
    end
    for _, p in ipairs(d.professions) do
        if p.name == profession and p.recipes then
            return #p.recipes
        end
    end
    return nil
end

local function craftersLastSeen(character)
    local Directory = SideQuest.Directory
    local entry = Directory and Directory.Get and Directory.Get(character)
    return entry and entry.seen_at
end

-- Professions: every member's professions by default (online first, then
-- by profession, best skill first); the button narrows to one profession
-- and cycles back round to all. Each row shows the recipe count and when
-- that member was last seen.

local function professionLabel(profession)
    return "Profession: " .. (profession or "All")
end

local function professionColumns(row, name, profession, skill, recipes, seen)
    name:SetPoint("RIGHT", row, "CENTER", -142, 0)
    name:SetWordWrap(false)
    profession:SetPoint("LEFT", row, "CENTER", -130, 0)
    profession:SetPoint("RIGHT", row, "RIGHT", -342, 0)
    profession:SetWordWrap(false)
    skill:SetPoint("RIGHT", row, "RIGHT", -246, 0)
    skill:SetWidth(90)
    recipes:SetPoint("RIGHT", row, "RIGHT", -170, 0)
    recipes:SetWidth(70)
    seen:SetPoint("LEFT", row, "RIGHT", -154, 0)
    seen:SetWidth(78)
    seen:SetWordWrap(false)
end

function UI.BuildCraftersProfessions(panel)
    local sub = makeCraftersSub(panel, "Professions")
    local chamber = createChamber(sub, "SideQuestCraftersProfessionsChamber")
    chamber:SetAllPoints(sub)

    -- chamber.profession nil means all; a click steps All -> first ->
    -- ... -> last -> All
    local professionBtn = createButton(chamber.inner, "quiet", professionLabel(nil), 210, 26)
    professionBtn:SetPoint("TOPLEFT", 14, -10)
    professionBtn:SetScript("OnClick", function()
        local names = professionNames()
        local nextName = names[1]
        for i, v in ipairs(names) do
            if v == chamber.profession then
                nextName = names[i + 1]
            end
        end
        chamber.profession = nextName
        UI.RefreshCraftersProfessions()
    end)
    chamber.professionBtn = professionBtn

    local header = CreateFrame("Frame", nil, chamber.inner)
    header:SetPoint("TOPLEFT", 14, -44)
    header:SetPoint("TOPRIGHT", -24, -44)
    header:SetHeight(16)
    local function heading(text, align)
        local label = makeFontString(header, FONT_BODY, 10, C.mist2, align or "LEFT")
        label:SetText(trackedCaps(text))
        return label
    end
    local name = heading("Name")
    name:SetPoint("LEFT")
    professionColumns(header, name, heading("Profession"), heading("Skill / Max", "RIGHT"),
        heading("Recipes", "RIGHT"), heading("Last seen"))
    local headerLine = hairline(chamber.inner)
    headerLine:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -3)
    headerLine:SetPoint("TOPRIGHT", header, "BOTTOMRIGHT", 0, -3)

    local scroll, content = buildScroll(chamber.inner, -66)
    fitListWidth(scroll, content)
    chamber.scroll, chamber.content, chamber.rows = scroll, content, {}
    panel.professionsChamber = chamber
end

function UI.RefreshCraftersProfessions()
    local panel = UI.panels and UI.panels.Crafters
    if not panel or not panel.professionsChamber then
        return
    end
    local chamber = panel.professionsChamber
    chamber.professionBtn:SetText(professionLabel(chamber.profession))

    for _, r in ipairs(chamber.rows) do r:Hide() end

    if not (SideQuest.Directory and SideQuest.Directory.ByProfession) then
        if not chamber.emptyText then
            chamber.emptyText = makeFontString(chamber.content, FONT_BODY, 12, C.mist2, "LEFT")
            chamber.emptyText:SetPoint("TOPLEFT")
        end
        setStateText(chamber.emptyText, "The directory hasn't synced professions yet.", true)
        return
    elseif chamber.emptyText then
        chamber.emptyText:SetText("")
    end

    local members = SideQuest.Directory.ByProfession(chamber.profession) or {}
    -- Offline/imported crafters (contract SQI1 on-demand "crafters",
    -- additive): a character+profession the live directory already has
    -- wins (fresher skill, recipe counts, online state); the import only
    -- fills in characters/professions the directory hasn't seen at all.
    -- Cooldowns stay live-only -- the import carries none.
    local seenKey = {}
    for _, m in ipairs(members) do
        seenKey[m.character .. "\0" .. (m.profession or "")] = true
    end
    for _, row in ipairs((SideQuestDB.onDemand and SideQuestDB.onDemand.crafters) or {}) do
        local key = row.character .. "\0" .. (row.profession or "")
        if not seenKey[key] and (chamber.profession == nil or row.profession == chamber.profession) then
            seenKey[key] = true
            table.insert(members, { character = row.character, profession = row.profession, skill = row.skill, online = false })
        end
    end
    table.sort(members, function(a, b)
        local aOnline, bOnline = a.online and true or false, b.online and true or false
        if aOnline ~= bOnline then return aOnline end
        if a.profession ~= b.profession then return (a.profession or "") < (b.profession or "") end
        if (a.skill or 0) ~= (b.skill or 0) then return (a.skill or 0) > (b.skill or 0) end
        return a.character < b.character
    end)

    if #members == 0 then
        if not chamber.noResultText then
            chamber.noResultText = makeFontString(chamber.content, FONT_BODY, 12, C.mist2, "LEFT")
            chamber.noResultText:SetPoint("TOPLEFT")
            chamber.noResultText:SetWidth(500)
            chamber.noResultText:SetWordWrap(true)
        end
        setStateText(chamber.noResultText, chamber.profession
            and ("No one in the directory has " .. chamber.profession .. " yet.")
            or "No one has shared their professions yet -- skill levels sync automatically once you're "
                .. "out of combat; open a profession window to also share its recipes.", false)
        return
    elseif chamber.noResultText then
        chamber.noResultText:SetText("")
    end

    for i, m in ipairs(members) do
        local row = chamber.rows[i]
        if not row then
            row = CreateFrame("Frame", nil, chamber.content)
            row:SetHeight(26)
            row:SetPoint("TOPLEFT", 0, -26 * (i - 1))
            row:SetPoint("TOPRIGHT", 0, -26 * (i - 1))
            row.nameRow = createNameRow(row, 12)
            row.nameRow:SetPoint("LEFT")
            row.skillText = makeFontString(row, FONT_BODY, 12, C.ink, "RIGHT")
            row.recipesText = makeFontString(row, FONT_BODY, 12, C.mist, "RIGHT")
            row.professionText = makeFontString(row, FONT_BODY, 12, C.mist, "LEFT")
            row.lastSeenText = makeFontString(row, FONT_BODY, 11, C.mist2, "LEFT")
            professionColumns(row, row.nameRow.nameFS, row.professionText, row.skillText, row.recipesText, row.lastSeenText)
            row.whisperBtn = createButton(row, "quiet", "Whisper", 70, 22)
            row.whisperBtn:SetPoint("RIGHT")
            chamber.rows[i] = row
        end
        setNameRow(row.nameRow, m.character, nil)
        row.professionText:SetText(m.profession or "")
        row.skillText:SetText((m.skill or 0) .. " / " .. (m.max_skill or "--"))
        local recipeCount = craftersRecipeCount(m.character, m.profession)
        row.recipesText:SetText(recipeCount and tostring(recipeCount) or "--")
        row.lastSeenText:SetText(m.online and "Online" or ago(craftersLastSeen(m.character)))
        local seenColor = m.online and C.online or C.offline
        textColor(row.lastSeenText, seenColor, m.online and "green" or "text2")
        row.whisperBtn:SetScript("OnClick", function()
            SideQuest.Whisper(m.character)
        end)
        row:Show()
    end
    setScrollContentHeight(chamber.scroll, 26 * #members)
end

-- Cooldowns: every tracked craft cooldown, who has it and when it's ready
-- (ready-first, soonest-ready-next).

function UI.BuildCraftersCooldowns(panel)
    local sub = makeCraftersSub(panel, "Cooldowns")
    local chamber = createChamber(sub, "SideQuestCraftersCooldownsChamber")
    chamber:SetAllPoints(sub)

    local scroll, content = buildScroll(chamber.inner, -10)
    fitListWidth(scroll, content)
    chamber.scroll, chamber.content, chamber.groupRows = scroll, content, {}
    panel.cooldownsChamber = chamber
end

function UI.RefreshCraftersCooldowns()
    local panel = UI.panels and UI.panels.Crafters
    if not panel or not panel.cooldownsChamber then
        return
    end
    local chamber = panel.cooldownsChamber
    for _, g in ipairs(chamber.groupRows) do
        g.header:Hide()
        for _, r in ipairs(g.rows) do r:Hide() end
    end

    if not (SideQuest.Directory and SideQuest.Directory.Cooldowns) then
        if not chamber.emptyText then
            chamber.emptyText = makeFontString(chamber.content, FONT_BODY, 12, C.mist2, "LEFT")
            chamber.emptyText:SetPoint("TOPLEFT")
        end
        setStateText(chamber.emptyText, "The directory hasn't synced cooldowns yet.", true)
        return
    elseif chamber.emptyText then
        chamber.emptyText:SetText("")
    end

    local y, gi, any = 0, 0, false
    for _, def in ipairs(cooldownDefs()) do
        local holders = SideQuest.Directory.Cooldowns(def.key) or {}
        if #holders > 0 then
            any = true
            gi = gi + 1
            local g = chamber.groupRows[gi]
            if not g then
                g = { header = createSubHeading(chamber.content, ""), rows = {} }
                g.header:SetWidth(540)
                chamber.groupRows[gi] = g
            end
            g.header:ClearAllPoints()
            g.header:SetPoint("TOPLEFT", 0, -y)
            g.header.label:SetText(trackedCaps((def.label or labelFromKey(def.key)) .. (def.profession and (" (" .. def.profession .. ")") or "")))
            g.header:Show()
            y = y + 18

            table.sort(holders, function(a, b)
                local aReady, bReady = (a.ready_at or 0) <= now(), (b.ready_at or 0) <= now()
                if aReady ~= bReady then return aReady end
                return (a.ready_at or 0) < (b.ready_at or 0)
            end)
            for ri, h in ipairs(holders) do
                local row = g.rows[ri]
                if not row then
                    row = CreateFrame("Frame", nil, chamber.content)
                    row:SetHeight(26)
                    row.nameRow = createNameRow(row, 12)
                    row.nameRow:SetPoint("LEFT", 4, 0)
                    row.nameRow.nameFS:SetPoint("RIGHT", row, "CENTER", -114, 0)
                    row.nameRow.nameFS:SetWordWrap(false)
                    row.readyText = makeFontString(row, FONT_BODY, 12, C.mist, "LEFT")
                    row.readyText:SetPoint("LEFT", row, "CENTER", 0, 0)
                    row.whisperBtn = createButton(row, "quiet", "Whisper", 70, 22)
                    row.whisperBtn:SetPoint("RIGHT", 0, 0)
                    g.rows[ri] = row
                end
                row:ClearAllPoints()
                row:SetPoint("TOPLEFT", 0, -y)
                row:SetPoint("TOPRIGHT", 0, -y)
                setNameRow(row.nameRow, h.character, h.class)
                row.readyText:SetText(readyWord(h.ready_at))
                row.whisperBtn:SetScript("OnClick", function()
                    SideQuest.Whisper(h.character)
                end)
                row:Show()
                y = y + 26
            end
            y = y + 6
        end
    end
    if not any then
        if not chamber.emptyText2 then
            chamber.emptyText2 = makeFontString(chamber.content, FONT_BODY, 12, C.mist2, "LEFT")
            chamber.emptyText2:SetPoint("TOPLEFT")
        end
        setStateText(chamber.emptyText2, "No one in the directory has a tracked cooldown yet.", false)
    elseif chamber.emptyText2 then
        chamber.emptyText2:SetText("")
    end
    setScrollContentHeight(chamber.scroll, y)
end

--------------------------------------------------------------------------
-- MARKET tab: Browse (who sells/buys an item and for how much, standing
-- requests, a "who has it" stock lookup) and Mine (the player's own sell,
-- buy and request editor with price-suggestion hints).
--------------------------------------------------------------------------

function UI.BuildMarketPanel(body)
    local panel = CreateFrame("Frame", nil, body)
    panel:SetAllPoints(body)
    panel:Hide()
    UI.panels.Market = panel

    local MARKET_TAB_TOP = 30
    panel.subButtons = {}
    local prev
    for _, name in ipairs(MARKET_SUBTABS) do
        local btn = UI.CreatePanelTab(panel, MARKET_LABELS[name] or name, true)
        if prev then
            btn:SetPoint("LEFT", prev, "RIGHT", 3, 0)
        else
            btn:SetPoint("BOTTOMLEFT", panel, "TOPLEFT", 26, -MARKET_TAB_TOP)
        end
        prev = btn
        UI.SetPanelTabSelected(btn, false)
        btn:SetScript("OnClick", function()
            UI.ShowMarketSub(name)
        end)
        panel.subButtons[name] = btn
    end
    panel.tabTop = MARKET_TAB_TOP
    panel.subPanels = {}

    UI.BuildMarketBrowse(panel)
    UI.BuildMarketMine(panel)
end

function UI.ShowMarketSub(name)
    local panel = UI.panels.Market
    for subName, sub in pairs(panel.subPanels) do
        if subName == name then
            sub:Show()
            UI.PlayCrossfade(sub)
        else
            sub:Hide()
        end
    end
    for subName, btn in pairs(panel.subButtons) do
        UI.SetPanelTabSelected(btn, subName == name)
    end
    panel.activeSub = name
    if name == "Browse" then
        UI.RefreshMarketBrowse()
    elseif name == "Mine" then
        UI.RefreshMarketMine()
    end
end

function UI.RefreshMarket()
    local panel = UI.panels and UI.panels.Market
    if not panel then
        return
    end
    UI.ShowMarketSub(panel.activeSub or "Browse")
end

local function makeMarketSub(panel, key)
    local sub = CreateFrame("Frame", nil, panel)
    sub:SetPoint("TOPLEFT", panel, "TOPLEFT", 12, -panel.tabTop)
    sub:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -12, 6)
    sub:Hide()
    panel.subPanels[key] = sub
    return sub
end

-- Search results and shared stock open the same item view. Never pick a
-- partial match for the player, especially when creating a request.
local function browseItem(chamber, id, matches)
    chamber.lookupItemId, chamber.matches = id, matches
    chamber.scroll:SetVerticalScroll(0)
    UI.RefreshMarketBrowse()
end

function UI.BuildMarketBrowse(panel)
    local sub = makeMarketSub(panel, "Browse")
    local chamber = createChamber(sub, "SideQuestMarketBrowseChamber")
    chamber:SetAllPoints(sub)

    local introText = makeFontString(chamber.inner, FONT_BODY, 12, C.mist, "LEFT")
    introText:SetPoint("TOPLEFT", 14, -10)
    introText:SetPoint("TOPRIGHT", -24, -10)
    introText:SetWordWrap(true)
    introText:SetText("Search by name, item ID or shift-clicked link. Whisper a guildmate to arrange a trade.")

    local lookupBox = CreateFrame("EditBox", nil, chamber.inner, "InputBoxTemplate")
    skinEditBox(lookupBox, "Item name, link or ID")
    lookupBox:SetSize(240, 26)
    lookupBox:SetPoint("TOPLEFT", introText, "BOTTOMLEFT", 0, -10)
    lookupBox:SetAutoFocus(false)
    acceptItemLinks(lookupBox)
    local lookupBtn = createButton(chamber.inner, "primary", "Find item", 100, 26)
    lookupBtn:SetPoint("LEFT", lookupBox, "RIGHT", 8, 0)
    local clearBtn = createButton(chamber.inner, "quiet", "Show all", 90, 26)
    clearBtn:SetPoint("LEFT", lookupBtn, "RIGHT", 8, 0)
    lookupBtn:SetScript("OnClick", function()
        local text = lookupBox:GetText()
        local id, matches = parseItemInput(lookupBox)
        if not id and text:find("%S") then matches = matches or {} end
        browseItem(chamber, id, matches)
    end)
    clearBtn:SetScript("OnClick", function()
        lookupBox:SetText("")
        browseItem(chamber)
    end)
    local request = createButton(chamber.inner, "quiet", "Request item", 108, 26)
    request:SetPoint("TOPRIGHT", introText, "BOTTOMRIGHT", 0, -10)
    request:SetScript("OnClick", function()
        local id = chamber.lookupItemId
        if not id then return end
        UI.ShowMarketSub("Mine")
        local mine = panel.mineChamber
        local editor = mine.requestEditor
        mine.scroll:SetVerticalScroll(math.min(mine.requestTop, math.max(0, mine.content:GetHeight() - mine.scroll:GetHeight())))
        if editor.itemBox:GetText() ~= "" and parseItemInput(editor.itemBox) ~= id then
            setStateText(editor.feedback, "Finish or clear your current request before starting another.", true)
            editor.itemBox:SetFocus()
            return
        end
        local name = SideQuest.Market.ItemLabel(id)
        editor.itemBox:SetText(SideQuest.Market.ParseItemArg(name) == id and name or tostring(id))
        setStateText(editor.feedback, "Draft for " .. name .. ". Check the quantity before posting.", false)
        editor.fields.qty:SetFocus()
    end)
    chamber.requestBtn = request
    chamber.lookupBox, chamber.lookupBtn, chamber.clearBtn = lookupBox, lookupBtn, clearBtn
    submitOnEnter(lookupBox, lookupBtn)

    local lookupFeedback = makeFontString(chamber.inner, FONT_BODY, 11, C.mist2, "LEFT")
    lookupFeedback:SetPoint("TOPLEFT", lookupBox, "BOTTOMLEFT", 0, -4)
    lookupFeedback:SetPoint("TOPRIGHT", request, "BOTTOMRIGHT", 0, -4)
    lookupFeedback:SetWordWrap(true)
    lookupFeedback:SetText("")
    chamber.lookupFeedback = lookupFeedback

    local resultHeading = createSubHeading(chamber.inner, "All listings")
    resultHeading:SetPoint("TOPLEFT", lookupFeedback, "BOTTOMLEFT", 0, -8)
    resultHeading:SetPoint("TOPRIGHT", lookupFeedback, "BOTTOMRIGHT", 0, -8)
    chamber.resultHeading = resultHeading

    -- The scroll anchors off resultHeading's actual bottom edge rather than
    -- a fixed offset, so it always starts right after the header above
    -- regardless of how many lines the intro/feedback text wraps to.
    local scroll, content = buildScroll(chamber.inner, -200)
    scroll:ClearAllPoints()
    scroll:SetPoint("TOPLEFT", resultHeading, "BOTTOMLEFT", 0, -8)
    scroll:SetPoint("BOTTOMRIGHT", chamber.inner, "BOTTOMRIGHT", -24, 12)
    fitListWidth(scroll, content)
    chamber.scroll, chamber.content = scroll, content
    chamber.sellRows, chamber.buyRows, chamber.holdRows, chamber.requestRows = {}, {}, {}, {}
    chamber.craftRows, chamber.itemRows = {}, {}
    chamber.sectionHeads = {}
    panel.browseChamber = chamber
end

--- One compact "name -- detail" row shared by sellers/buyers/holders/
-- requests, since none of those lists need more than a whisper button.
local function marketRow(parent)
    local row = CreateFrame("Frame", nil, parent)
    row:SetHeight(30)
    row.nameRow = createNameRow(row, 12)
    row.nameRow:SetPoint("LEFT", 4, 0)
    row.nameRow.nameFS:SetWidth(150)
    row.nameRow.nameFS:SetWordWrap(false)
    row.whisperBtn = createButton(row, "quiet", "Whisper", 76, 22)
    row.whisperBtn:SetPoint("RIGHT")
    row.whisperBtn:SetScript("OnClick", function()
        if row.mine then UI.ShowMarketSub("Mine") else SideQuest.Whisper(row.character) end
    end)
    row.detailText = makeFontString(row, FONT_BODY, 12, C.mist, "LEFT")
    row.detailText:SetPoint("LEFT", 164, 0)
    row.detailText:SetPoint("RIGHT", row.whisperBtn, "LEFT", -10, 0)
    row.detailText:SetMaxLines(2)
    return row
end

local function byItem(a, b)
    if a.name ~= b.name then return a.name < b.name end
    return a.character < b.character
end

local function allMarketRows()
    local sellers, buyers = {}, {}
    local function collect(out, character, rows)
        for _, row in ipairs(rows) do
            out[#out + 1] = { character = character, name = SideQuest.Market.ItemLabel(row.item_id),
                item_id = row.item_id, price = row.price, qty = row.qty }
        end
    end
    for character, entry in SideQuest.Directory.All() do
        local market = entry.market and entry.market.d
        if market and market.sell then collect(sellers, character, market.sell) end
        if market and market.buy then collect(buyers, character, market.buy) end
    end
    table.sort(sellers, byItem)
    table.sort(buyers, byItem)
    return sellers, buyers
end

-- These are inventory counts, not offers. Only look up names/icons for
-- visible rows, not every item in every character's bags and bank.
local function marketHighlights()
    local totals, items = {}, {}
    local function count(slots)
        if not slots then return end
        for _, slot in ipairs(slots) do
            local id = slot[1]
            if not totals[id] then items[#items + 1] = id end
            totals[id] = (totals[id] or 0) + slot[2]
        end
    end
    for _, entry in SideQuest.Directory.All() do
        local stock = entry.stock and entry.stock.d
        if stock then
            count(stock.bags)
            count(stock.bank)
        end
    end
    -- A site sync can provide demand before anyone shares stock.
    local stock = #items > 0
    if not stock then
        for id, price in pairs(SideQuestDB.prices) do
            if (price.w or 0) > 0 then
                items[#items + 1] = id
                totals[id] = price.w
            end
        end
    end
    table.sort(items, function(a, b)
        if totals[a] ~= totals[b] then return totals[a] > totals[b] end
        return a < b
    end)
    return items, totals, stock
end

local function marketItemRow(chamber)
    local row = CreateFrame("Frame", nil, chamber.content)
    row:SetHeight(30)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(22, 22)
    row.icon:SetPoint("LEFT", 4, 0)
    UI.ApplyPlaneSkin("item", row.icon)
    row.name = makeFontString(row, FONT_BODY, 12, C.ink, "LEFT")
    row.name:SetPoint("LEFT", 34, 0)
    row.name:SetPoint("RIGHT", row, "CENTER", -12, 0)
    row.name:SetWordWrap(false)
    row.view = createButton(row, "quiet", "View", 76, 22)
    row.view:SetPoint("RIGHT")
    row.view:SetScript("OnClick", function()
        chamber.lookupBox:SetText(row.name:GetText())
        browseItem(chamber, row.id)
    end)
    row.detail = makeFontString(row, FONT_BODY, 12, C.mist, "LEFT")
    row.detail:SetPoint("LEFT", row, "CENTER")
    row.detail:SetPoint("RIGHT", row.view, "LEFT", -8, 0)
    row.detail:SetWordWrap(false)
    return row
end

function UI.RefreshMarketBrowse()
    local panel = UI.panels and UI.panels.Market
    if not panel or not panel.browseChamber then
        return
    end
    local chamber = panel.browseChamber
    local me = SideQuest.NormalizeUnit("player")
    for _, rows in ipairs({ chamber.sellRows, chamber.buyRows, chamber.holdRows, chamber.requestRows,
        chamber.craftRows, chamber.itemRows }) do
        for _, row in ipairs(rows) do row:Hide() end
    end
    for _, head in pairs(chamber.sectionHeads) do head:Hide() end
    chamber.stateLines = chamber.stateLines or {}
    for _, fs in pairs(chamber.stateLines) do fs:Hide() end

    local Directory = SideQuest.Directory
    local y = 0

    local function heading(key, title)
        local head = chamber.sectionHeads[key]
        if not head then
            head = createSubHeading(chamber.content, "")
            head:SetWidth(540)
            chamber.sectionHeads[key] = head
        end
        head:ClearAllPoints()
        head:SetPoint("TOPLEFT", 0, -y)
        head.label:SetText(trackedCaps(title))
        head:Show()
        y = y + 18
    end

    -- one plain line in the list's flow, placed at the current y each time
    local function stateLine(key, text)
        local fs = chamber.stateLines[key]
        if not fs then
            fs = makeFontString(chamber.content, FONT_BODY, 12, C.mist2, "LEFT")
            fs:SetWidth(540)
            fs:SetWordWrap(true)
            chamber.stateLines[key] = fs
        end
        fs:ClearAllPoints()
        fs:SetPoint("TOPLEFT", 0, -y)
        setStateText(fs, text, false)
        fs:Show()
        y = y + 26
    end

    local function section(key, title, list, rowSet, detailFn)
        if #list == 0 then
            return
        end
        heading(key, title)
        for i, entry in ipairs(list) do
            local row = rowSet[i]
            if not row then
                row = marketRow(chamber.content)
                rowSet[i] = row
            end
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", 0, -y)
            row:SetPoint("TOPRIGHT", 0, -y)
            row.character, row.mine = entry.character, entry.character == me
            setNameRow(row.nameRow, entry.character)
            row.detailText:SetText(detailFn(entry))
            row.whisperBtn:SetText(row.mine and "Manage" or "Whisper")
            row:Show()
            y = y + 30
        end
        y = y + 6
    end

    local function itemRow(i, id, name, detail)
        local row = chamber.itemRows[i] or marketItemRow(chamber)
        chamber.itemRows[i] = row
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 0, -y)
        row:SetPoint("TOPRIGHT", 0, -y)
        row.id = id
        row.icon:SetTexture(C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(id) or 134400)
        row.name:SetText(name)
        row.detail:SetText(detail .. ahSuffix(id))
        row:Show()
        y = y + 30
    end

    chamber.requestBtn:SetShown(chamber.lookupItemId ~= nil)
    local matches = chamber.matches
    local noMatch = matches and #matches == 0
    setStateText(chamber.lookupFeedback, noMatch and "No match. Try a shorter name, shift-click an item or enter its ID." or "", noMatch)
    if matches then
        chamber.resultHeading.label:SetText(trackedCaps(noMatch and "No matching items" or "Choose an item"))
        for i, match in ipairs(matches) do
            itemRow(i, match.id, match.name, "Item " .. match.id)
        end
        setScrollContentHeight(chamber.scroll, y)
        return
    end

    local requests = Directory.Requests()
    if chamber.lookupItemId then
        local itemId = chamber.lookupItemId
        local count = 0
        for _, request in ipairs(requests) do
            if request.item_id == itemId then
                count = count + 1
                requests[count] = request
            end
        end
        for i = #requests, count + 1, -1 do requests[i] = nil end
        local itemName = SideQuest.Market.ItemLabel(itemId)
        chamber.resultHeading.label:SetText(itemName)
        local price = SideQuest.Market.AuctionPrice(itemId)
        if price then
            local wanted = price.w or 0
            local age = price.at and (" (" .. ago(price.at) .. ")") or ""
            setStateText(chamber.lookupFeedback, "AH" .. age .. ": " .. money(price.p) .. " each, " .. (price.q or 0) .. " listed"
                .. (wanted > 0 and ("   /   On " .. wanted .. (wanted == 1 and " wishlist" or " wishlists")) or ""), false)
        end

        local sellers = Directory.WhoSells(itemId)
        section("sell", "Sellers", sellers, chamber.sellRows, function(e)
            return money(e.price) .. (e.qty and (" (" .. e.qty .. ")") or "") .. ahSuffix(itemId)
        end)

        local buyers = Directory.WhoBuys(itemId)
        section("buy", "Standing buy offers", buyers, chamber.buyRows, function(e)
            return money(e.price) .. ahSuffix(itemId)
        end)

        local holders = Directory.WhoHas(itemId)
        section("hold", "Who has it", holders, chamber.holdRows, function(e)
            local parts = {}
            if e.bags and e.bags > 0 then table.insert(parts, e.bags .. " in bags") end
            if e.bank and e.bank > 0 then table.insert(parts, e.bank .. " in bank") end
            return table.concat(parts, ", ") .. (e.online and "   /   Online" or "   /   Offline")
        end)

        local crafters = Directory.ItemCrafters(itemName)
        if crafters then
            local entries = {}
            for i, character in ipairs(crafters) do entries[i] = { character = character } end
            section("craft", "Can craft", entries, chamber.craftRows, function(e)
                return Directory.IsOnline(e.character) and "Online" or "Offline"
            end)
        end
        if #sellers == 0 and #buyers == 0 and #holders == 0 and #requests == 0 and not crafters then
            stateLine("item", "No guild offers, requests, stock or crafters found. Choose Request item to start a draft.")
        end
    else
        chamber.resultHeading.label:SetText(trackedCaps("All listings"))

        local sellers, buyers = allMarketRows()
        section("sell", "For sale", sellers, chamber.sellRows, function(e)
            return e.name .. "  --  " .. money(e.price) .. (e.qty and (" x" .. e.qty) or "") .. ahSuffix(e.item_id)
        end)
        section("buy", "Wanted", buyers, chamber.buyRows, function(e)
            return e.name .. "  --  offering " .. money(e.price) .. ahSuffix(e.item_id)
        end)
        if #sellers == 0 and #buyers == 0 and #requests == 0 then
            stateLine("item", "No offers or requests yet. Use Post & manage to add one.")
        end
    end

    section("requests", "Requests", requests, chamber.requestRows, function(e)
        local bits = { (e.qty or 1) .. "x " .. SideQuest.Market.ItemLabel(e.item_id) }
        if e.price then table.insert(bits, "up to " .. money(e.price)) end
        if e.note and e.note ~= "" then table.insert(bits, truncateNote(e.note, 40)) end
        return table.concat(bits, " -- ")
    end)

    if not chamber.lookupItemId then
        local ids, totals, stock = marketHighlights()
        if #ids > 0 then
            heading("stock", stock and "Shared inventory" or "Guild wishlists")
            if stock then stateLine("stock", "Counts include bags and banks. These items aren't necessarily for sale.") end
            for i = 1, math.min(12, #ids) do
                local id = ids[i]
                local unit = stock and " held" or (totals[id] == 1 and " member" or " members")
                itemRow(i, id, SideQuest.Market.ItemLabel(id), totals[id] .. unit)
            end
        end
    end

    setScrollContentHeight(chamber.scroll, y)
end

-- Mine: the player's own sell, buy and request editor, each with a
-- Market.SuggestPrice hint above the item field when available.

--- A whole-number quantity (defaulting to 1 when the field is blank) from
-- an editor's quantity box. Second return is whether the text was
-- acceptable at all (blank counts as acceptable), so callers can tell a
-- real typo from "the user didn't touch this field".
local function parseQtyField(text)
    text = text and text:match("^%s*(.-)%s*$") or ""
    if text == "" then
        return 1, true
    end
    local n = tonumber(text)
    if not n or n ~= math.floor(n) or n < 1 then
        return nil, false
    end
    return math.floor(n), true
end

--- A price in copper from an editor's price box. Blank parses to nil, ok
-- unless `required`; unparseable non-blank text is always rejected (never
-- silently coerced to "whisper me").
local function parsePriceField(text, required)
    text = text and text:match("^%s*(.-)%s*$") or ""
    if text == "" then
        return nil, not required
    end
    local price = parsePrice(text)
    return price, price ~= nil
end

local function buildMarketEditorRow(parent, buttonText, quantity, request)
    local row = CreateFrame("Frame", nil, parent)
    row:SetHeight(26)
    local function field(label, example)
        local box = CreateFrame("EditBox", nil, row, "InputBoxTemplate")
        box:SetAutoFocus(false)
        box:SetHeight(26)
        skinEditBox(box, example)
        local caption = makeFontString(row, FONT_BODY, 11, C.mist, "LEFT")
        caption:SetPoint("BOTTOMLEFT", box, "TOPLEFT", 0, 4)
        caption:SetText(label)
        return box
    end

    local add = createButton(row, "primary", buttonText, 88, 26)
    add:SetPoint("RIGHT")
    row.addBtn = add
    local price = field(request and "Max price" or (quantity and "Price (optional)" or "Price (required)"), "1g 20s")
    if request then
        price:SetPoint("LEFT", row, "CENTER", -110, 0)
        price:SetWidth(112)
    else
        -- Reserve the quantity field and both gaps on sell orders.
        price:SetPoint("RIGHT", add, "LEFT", quantity and -84 or -12, 0)
        price:SetWidth(144)
    end
    row.fields = { price = price }

    local item = field("Item", "Name, link or ID")
    item:SetPoint("LEFT", 8, 0) -- the native InputBoxTemplate extends 5 units past its left edge
    item:SetPoint("RIGHT", price, "LEFT", -12, 0)
    acceptItemLinks(item)
    row.itemBox = item

    -- One feedback line per editor (success or error), in the same voice
    -- as the Reserves import result -- no more clicking Add and having
    -- nothing happen with no explanation.
    local feedback = makeFontString(row, FONT_BODY, 11, C.mist2, "LEFT")
    feedback:SetPoint("TOPLEFT", row, "BOTTOMLEFT", 8, -4)
    feedback:SetPoint("TOPRIGHT", row, "BOTTOMRIGHT", 0, -4)
    feedback:SetWordWrap(true)
    feedback:SetText("")
    row.feedback = feedback

    if quantity then
        local qty = field("Quantity", "1")
        qty:SetWidth(60)
        qty:SetPoint("LEFT", price, "RIGHT", 12, 0)
        qty:SetNumeric(true)
        row.fields.qty = qty
    end
    if request then
        local note = field("Note", "Optional")
        note:SetPoint("LEFT", row.fields.qty, "RIGHT", 12, 0)
        note:SetPoint("RIGHT", add, "LEFT", -12, 0)
        row.fields.note = note
    else
        local hint = makeFontString(row, FONT_BODY_ITALIC, 11, C.mist, "RIGHT")
        hint:SetPoint("BOTTOMRIGHT", item, "TOPRIGHT", 0, 4)
        hint:SetPoint("BOTTOMLEFT", item, "TOPLEFT", 42, 4)
        hint:SetWordWrap(false)
        item:HookScript("OnTextChanged", function()
            local market = SideQuest.Market
            local id = market.ParseItemArg(item:GetText(), true)
            local suggestion = id and market.SuggestPrice(id)
            hint:SetText(suggestion and ("Suggested " .. money(suggestion)) or "")
        end)
    end
    return row
end

function UI.BuildMarketMine(panel)
    local sub = makeMarketSub(panel, "Mine")
    local chamber = createChamber(sub, "SideQuestMarketMineChamber")
    chamber:SetAllPoints(sub)

    local scroll, content = buildScroll(chamber.inner, -12)
    fitListWidth(scroll, content)
    chamber.scroll, chamber.content = scroll, content

    chamber.introText = makeFontString(content, FONT_BODY, 12, C.mist, "LEFT")
    chamber.introText:SetWordWrap(true)

    -- Headings and editors are built once and repositioned every refresh
    -- (their y depends on how many rows the section above has); the list
    -- rows below each editor are pooled the same way every other dynamic
    -- list in this file is.
    local sellHeading = createSubHeading(content, "Sell")
    local sellEditor = buildMarketEditorRow(content, "Sell", true, false)
    sellEditor.addBtn:SetScript("OnClick", function()
        local itemId = parseItemInput(sellEditor.itemBox)
        if not itemId then
            setStateText(sellEditor.feedback, "Enter an item name, link or ID to sell.", true)
            return
        end
        local price, priceOk = parsePriceField(sellEditor.fields.price:GetText(), false)
        if not priceOk then
            setStateText(sellEditor.feedback,
                "That price didn't parse -- try '1g20s', '35s' or '1.5', or leave it blank for \"whisper me\".", true)
            return
        end
        local qty, qtyOk = parseQtyField(sellEditor.fields.qty:GetText())
        if not qtyOk then
            setStateText(sellEditor.feedback, "Quantity must be a whole number of 1 or more.", true)
            return
        end
        if SideQuest.Market and SideQuest.Market.SetSell then
            SideQuest.Market.SetSell(itemId, price, qty, false)
            sellEditor.itemBox:SetText("")
            sellEditor.fields.price:SetText("")
            sellEditor.fields.qty:SetText("")
            setStateText(sellEditor.feedback, "Listed " .. SideQuest.Market.ItemLabel(itemId) .. ".", false)
            UI.RefreshMarketMine()
        end
    end)

    local buyHeading = createSubHeading(content, "Buy")
    local buyEditor = buildMarketEditorRow(content, "Buy", false, false)
    buyEditor.addBtn:SetScript("OnClick", function()
        local itemId = parseItemInput(buyEditor.itemBox)
        if not itemId then
            setStateText(buyEditor.feedback, "Enter an item name, link or ID to buy.", true)
            return
        end
        local price, priceOk = parsePriceField(buyEditor.fields.price:GetText(), true)
        if not priceOk then
            setStateText(buyEditor.feedback, "Enter a price to offer -- try '1g20s', '35s' or '1.5'.", true)
            return
        end
        if SideQuest.Market and SideQuest.Market.SetBuy then
            SideQuest.Market.SetBuy(itemId, price)
            buyEditor.itemBox:SetText("")
            buyEditor.fields.price:SetText("")
            setStateText(buyEditor.feedback, "Offer posted for " .. SideQuest.Market.ItemLabel(itemId) .. ".", false)
            UI.RefreshMarketMine()
        end
    end)

    local requestHeading = createSubHeading(content, "Requests")
    local requestEditor = buildMarketEditorRow(content, "Request", true, true)
    requestEditor.addBtn:SetScript("OnClick", function()
        local itemId = parseItemInput(requestEditor.itemBox)
        if not itemId then
            setStateText(requestEditor.feedback, "Enter an item name, link or ID to request.", true)
            return
        end
        local qty, qtyOk = parseQtyField(requestEditor.fields.qty:GetText())
        if not qtyOk then
            setStateText(requestEditor.feedback, "Quantity must be a whole number of 1 or more.", true)
            return
        end
        local price, priceOk = parsePriceField(requestEditor.fields.price:GetText(), false)
        if not priceOk then
            setStateText(requestEditor.feedback,
                "That price didn't parse -- try '1g20s', '35s' or '1.5', or leave it blank.", true)
            return
        end
        local note = requestEditor.fields.note:GetText()
        if SideQuest.Market and SideQuest.Market.AddRequest then
            SideQuest.Market.AddRequest(itemId, qty, price, note)
            requestEditor.itemBox:SetText("")
            requestEditor.fields.price:SetText("")
            requestEditor.fields.qty:SetText("")
            requestEditor.fields.note:SetText("")
            setStateText(requestEditor.feedback, "Requested " .. SideQuest.Market.ItemLabel(itemId) .. ".", false)
            UI.RefreshMarketMine()
        end
    end)

    chamber.sellHeading, chamber.sellEditor = sellHeading, sellEditor
    chamber.buyHeading, chamber.buyEditor = buyHeading, buyEditor
    chamber.requestHeading, chamber.requestEditor = requestHeading, requestEditor
    chamber.sellListRows, chamber.buyListRows, chamber.requestListRows = {}, {}, {}
    panel.mineChamber = chamber
end

--- One "item -- price/qty" editor-list row with a Remove button.
local function buildMineListRow(parent, removeFn)
    local row = CreateFrame("Frame", nil, parent)
    row:SetHeight(24)
    row.text = makeFontString(row, FONT_BODY, 12, C.ink, "LEFT")
    row.text:SetPoint("LEFT", 0, 0)
    row.text:SetPoint("RIGHT", -100, 0)
    row.text:SetWordWrap(false)
    row.removeBtn = createButton(row, "quiet", "Remove", 88, 20)
    row.removeBtn:SetPoint("RIGHT", 0, 0)
    row.removeBtn:SetScript("OnClick", function() removeFn(row.key) end)
    return row
end

function UI.RefreshMarketMine()
    local panel = UI.panels and UI.panels.Market
    if not panel or not panel.mineChamber then
        return
    end
    local chamber = panel.mineChamber
    -- The directory omits private listings; owners must still be able to remove them.
    local marketData = SideQuestDB.market
    local shared = SideQuestDB.settings.share.market
    setStateText(chamber.introText, shared
        and "Sell items, offer to buy them or request materials from guildmates.\nShift-click an item to fill its name. Leave a sale price blank to negotiate by whisper."
        or "Only you can see these listings. Turn on Market under You > Sharing to share them with the guild.", not shared)

    local y = 0
    chamber.introText:ClearAllPoints()
    chamber.introText:SetPoint("TOPLEFT", 8, -y)
    chamber.introText:SetPoint("TOPRIGHT", 0, -y)
    y = y + 34

    local function section(heading, editor, list, rows, formatFn, removeFn)
        heading:ClearAllPoints()
        heading:SetPoint("TOPLEFT", 8, -y)
        heading:SetPoint("TOPRIGHT", 0, -y)
        y = y + 44
        editor:ClearAllPoints()
        editor:SetPoint("TOPLEFT", 0, -y)
        editor:SetPoint("TOPRIGHT", 0, -y)
        y = y + 50 -- editor row plus its feedback line
        for _, r in ipairs(rows) do r:Hide() end
        for i, entry in ipairs(list or {}) do
            local row = rows[i]
            if not row then
                row = buildMineListRow(chamber.content, removeFn)
                rows[i] = row
            end
            row.key = entry.id or entry.item_id
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", 8, -y)
            row:SetPoint("TOPRIGHT", 0, -y)
            row.text:SetText(formatFn(entry))
            row:Show()
            y = y + 24
        end
        y = y + 20
    end

    section(chamber.sellHeading, chamber.sellEditor, marketData.sell, chamber.sellListRows, function(e)
        local name = SideQuest.Market.ItemLabel(e.item_id)
        return name .. " -- " .. money(e.price) .. ahSuffix(e.item_id) .. " x" .. (e.qty or 1)
    end, function(itemId)
        if SideQuest.Market and SideQuest.Market.RemoveSell then
            SideQuest.Market.RemoveSell(itemId)
            UI.RefreshMarketMine()
        end
    end)

    section(chamber.buyHeading, chamber.buyEditor, marketData.buy, chamber.buyListRows, function(e)
        local name = SideQuest.Market.ItemLabel(e.item_id)
        return name .. " -- " .. money(e.price) .. ahSuffix(e.item_id)
    end, function(itemId)
        if SideQuest.Market and SideQuest.Market.RemoveBuy then
            SideQuest.Market.RemoveBuy(itemId)
            UI.RefreshMarketMine()
        end
    end)

    chamber.requestTop = y
    section(chamber.requestHeading, chamber.requestEditor, marketData.requests, chamber.requestListRows, function(e)
        local name = SideQuest.Market.ItemLabel(e.item_id)
        return (e.qty or 1) .. "x " .. name .. (e.price and (" up to " .. money(e.price)) or "") .. (e.note and e.note ~= "" and (" -- " .. truncateNote(e.note, 50)) or "")
    end, function(id)
        if SideQuest.Market and SideQuest.Market.RemoveRequest then
            SideQuest.Market.RemoveRequest(id)
            UI.RefreshMarketMine()
        end
    end)

    setScrollContentHeight(chamber.scroll, y)
end

--------------------------------------------------------------------------
-- EVENTS tab: date/time, role counts, your answer, officer actions
--------------------------------------------------------------------------

function UI.BuildEventsPanel(body)
    local panel = CreateFrame("Frame", nil, body)
    panel:SetAllPoints(body)
    panel:Hide()
    UI.panels.Events = panel

    local chamber = sectionChamber(panel, "SideQuestEventsChamber")
    local scroll, content = buildScroll(chamber.inner, -12)
    chamber.scroll, chamber.content, chamber.rows = scroll, content, {}
    panel.chamber = chamber
end

local function disableWithReason(btn, reasonText, enabled, reason)
    btn:SetEnabled(enabled)
    if reasonText then
        reasonText:SetText(enabled and "" or reason)
    end
end

function UI.RefreshEvents()
    local panel = UI.panels and UI.panels.Events
    if not panel then
        return
    end
    local chamber = panel.chamber
    local events = SideQuest.Events.Upcoming()
    local past = SideQuest.Events.Past()
    for _, r in ipairs(chamber.rows) do
        r:Hide()
    end
    chamber.pastRows = chamber.pastRows or {}
    for _, r in ipairs(chamber.pastRows) do
        r:Hide()
    end
    if not chamber.emptyText then
        chamber.emptyText = makeFontString(chamber.content, FONT_BODY, 12, C.mist2, "LEFT")
        chamber.emptyText:SetPoint("TOPLEFT")
        chamber.emptyText:SetWidth(500)
        chamber.emptyText:SetWordWrap(true)
    end

    local isOfficer = SideQuest.DisplayIsOfficer()
    local y = 0
    if #events == 0 then
        -- tell "nothing ever arrived" apart from a site with nothing coming up
        local text
        if SideQuest.Events.EverReceived() then
            text = "No events scheduled right now."
        elseif isOfficer then
            text = "No event data yet -- with SideQuest Companion running, /reload brings it in, "
                .. "or paste the site's import with /sq import."
        else
            text = "No event data yet -- it comes from an officer's SideQuest while one is online."
        end
        setStateText(chamber.emptyText, text, true)
        y = 44
    else
        chamber.emptyText:SetText("")
    end
    for i, evt in ipairs(events) do
        local row = chamber.rows[i]
        if not row then
            row = createQuestLogRow(chamber.content)
            -- these rows grow downward (counts, answers, officer actions):
            -- pin the mark to the top instead of the row's middle
            row.mark:ClearAllPoints()
            row.mark:SetPoint("TOPLEFT", 2, -10)
            row.roleCounts = makeFontString(row, FONT_BODY, 11, C.mist, "LEFT")
            row.roleCounts:SetPoint("TOPLEFT", row.meta, "BOTTOMLEFT", 0, -4)
            row.roleCounts:SetWidth(500)
            row.roleCounts:SetWordWrap(true)
            row.answers = {}
            for j, a in ipairs({ { "going", "Going" }, { "maybe", "Maybe" }, { "cant", "Can't" } }) do
                local btn = createButton(row, "quiet", a[2], 60, 20)
                btn:SetPoint("TOPLEFT", row.roleCounts, "BOTTOMLEFT", (j - 1) * 64, -6)
                row.answers[a[1]] = btn
            end
            row.inviteBtn = createButton(row, "primary", "Invite signed", 120, 20)
            row.inviteBtn:SetPoint("TOPLEFT", row.answers.going, "BOTTOMLEFT", 0, -6)
            row.placeBtn = createButton(row, "primary", "Place groups", 120, 20)
            row.placeBtn:SetPoint("LEFT", row.inviteBtn, "RIGHT", 8, 0)
            row.officerReason = makeFontString(row, FONT_BODY, 10, C.errorC, "LEFT")
            row.officerReason:SetPoint("TOPLEFT", row.inviteBtn, "BOTTOMLEFT", 0, -2)
            -- a drive's leaderboard and recruits, under its rules line
            row.drive = makeFontString(row, FONT_BODY, 11, C.mist, "LEFT")
            row.drive:SetPoint("TOPLEFT", row.roleCounts, "BOTTOMLEFT", 0, -8)
            row.drive:SetWidth(500)
            row.drive:SetWordWrap(true)
            chamber.rows[i] = row
        end
        local isRoleKind = ROLE_KINDS[evt.kind] == true
        local isNoSignup = NO_SIGNUP_KINDS[evt.kind] == true
        local showsOfficerActions = isOfficer and isRoleKind
        local driveLineCount = 0
        if isNoSignup then
            local lines = driveLines(evt, now())
            driveLineCount = #lines
            row.drive:SetText(table.concat(lines, "\n"))
            row.drive:SetHeight(driveLineCount * DRIVE_LINE_HEIGHT)
        end
        row.drive:SetShown(isNoSignup)
        -- title..answer buttons end at 73, the officer reason line at 111; a drive's wrapped rules line ends near
        -- 72, then its leaderboard/recruit lines follow 8 below.
        local rowHeight = showsOfficerActions and 112 or 76
        if isNoSignup then
            rowHeight = 88 + driveLineCount * DRIVE_LINE_HEIGHT
        end
        row:SetHeight(rowHeight)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 0, -y)
        y = y + rowHeight + 10
        -- a running drive is still open: invites count until it ends
        local isOpen = (evt.starts_at or 0) > now() or (isNoSignup and (evt.ends_at or 0) > now())
        row.mark:SetAtlas(isOpen and "QuestNormal" or "QuestTurnin")
        row.title:SetText(evt.title or "Event")
        if isNoSignup then
            local dates = date("%A %b %d, %H:%M", evt.starts_at or now())
            if evt.ends_at then
                dates = dates .. " to " .. date("%A %b %d, %H:%M", evt.ends_at)
            end
            row.meta:SetText((EVENT_KIND_LABELS[evt.kind] or "Event") .. "  --  " .. dates)
            row.roleCounts:SetText(RECRUITMENT_RULES_LINE)
        else
            row.meta:SetText((EVENT_KIND_LABELS[evt.kind] or "Event") .. "  --  " .. date("%A %b %d, %H:%M", evt.starts_at or now()))
            if isRoleKind then
                local roleCounts = { tank = 0, healer = 0, dps = 0 }
                for _, s in ipairs(evt.signups or {}) do
                    if s.status == "signed" and roleCounts[s.role] ~= nil then
                        roleCounts[s.role] = roleCounts[s.role] + 1
                    end
                end
                row.roleCounts:SetText(string.format("Signed: Tank %d  --  Healer %d  --  DPS %d  (%d total)",
                    roleCounts.tank, roleCounts.healer, roleCounts.dps, #(evt.signups or {})))
            else
                local answerCounts = { signed = 0, tentative = 0, absent = 0 }
                for _, s in ipairs(evt.signups or {}) do
                    if answerCounts[s.status] ~= nil then
                        answerCounts[s.status] = answerCounts[s.status] + 1
                    end
                end
                row.roleCounts:SetText(string.format("Going %d  --  Maybe %d  --  Can't %d",
                    answerCounts.signed, answerCounts.tentative, answerCounts.absent))
            end
        end

        local _, status = SideQuest.Signups.MyState(evt.id)
        local statusToAnswer = { signed = "going", tentative = "maybe", absent = "cant" }
        local currentAnswer = statusToAnswer[status]
        for answer, btn in pairs(row.answers) do
            btn:SetShown(not isNoSignup)
            if not isNoSignup then
                btn:SetScript("OnClick", function()
                    SideQuest.Signups.Answer(evt.id, answer)
                    UI.RefreshEvents()
                end)
                btn:SetSelected(answer == currentAnswer)
            end
        end

        row.inviteBtn:SetShown(showsOfficerActions)
        row.placeBtn:SetShown(showsOfficerActions)
        row.officerReason:SetShown(showsOfficerActions)
        if showsOfficerActions then
            local inCombat = SideQuest.InCombat()
            local isLeader = SideQuest.IsGroupLeader()
            local enabled = not inCombat and isLeader
            local reason = inCombat and "Disabled in combat" or (not isLeader and "Disabled: you are not the raid leader" or "")
            disableWithReason(row.inviteBtn, row.officerReason, enabled, reason)
            disableWithReason(row.placeBtn, row.officerReason, enabled, reason)
            row.inviteBtn:SetScript("OnClick", function()
                SideQuest.Events.InviteSigned(evt.id)
            end)
            row.placeBtn:SetScript("OnClick", function()
                SideQuest.Prep.PlaceGroups(evt.id)
            end)
        end
        row:Show()
    end

    if #past > 0 then
        if not chamber.pastHeading then
            chamber.pastHeading = createSubHeading(chamber.content, "Past events")
            chamber.pastHeading:SetWidth(520)
        end
        chamber.pastHeading:ClearAllPoints()
        chamber.pastHeading:SetPoint("TOPLEFT", 0, -y)
        chamber.pastHeading:Show()
        y = y + 24
        for i, evt in ipairs(past) do
            local row = chamber.pastRows[i]
            if not row then
                row = createQuestLogRow(chamber.content)
                row.mark:SetAtlas("QuestTurnin")
                chamber.pastRows[i] = row
            end
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", 0, -y)
            y = y + 40
            row.title:SetText(evt.title or "Event")
            if NO_SIGNUP_KINDS[evt.kind] then
                row.meta:SetText(string.format("%s  --  %s to %s", EVENT_KIND_LABELS[evt.kind] or "Event",
                    date("%a %b %d", evt.starts_at or now()), date("%a %b %d", evt.ends_at or evt.starts_at or now())))
            else
                row.meta:SetText(string.format("%s  --  %s  --  Going %d, Maybe %d, Can't %d",
                    EVENT_KIND_LABELS[evt.kind] or "Event", date("%a %b %d, %H:%M", evt.starts_at or now()),
                    evt.going or 0, evt.maybe or 0, evt.cant or 0))
            end
            row:Show()
        end
    elseif chamber.pastHeading then
        chamber.pastHeading:Hide()
    end
    setScrollContentHeight(chamber.scroll, y)
end

--------------------------------------------------------------------------
-- RESERVES tab: paste a site "SQS1:" soft reserve sheet, check it against
-- the live raid roster (mistyped/missing names), whisper the missing, and
-- see the full reserves list. Open to everyone -- a PUG leader is any
-- member, not necessarily an officer.
--------------------------------------------------------------------------

local function hexColor(color)
    return string.format("%02x%02x%02x", math.floor((color[1] or 1) * 255 + 0.5),
        math.floor((color[2] or 1) * 255 + 0.5), math.floor((color[3] or 1) * 255 + 0.5))
end

local function coloredCharacter(character, class, count)
    local key = classKey(class)
    local color = (key and CLASS_COLOR[key]) or C.ink
    local label = displayName(character) .. ((count or 1) > 1 and (" x" .. count) or "")
    return "|cff" .. hexColor(color) .. label .. "|r"
end

local function formatSheetHeader(sheet)
    local lockedText = sheet.ended_at and "Ended" or sheet.locked and "Locked" or "Open"
    return string.format("%s    /    %s (%d)    /    %d SR%s each    /    %s %s", lockedText,
        sheet.raid or "Raid", sheet.size or 0,
        sheet.reserves or 2, (sheet.reserves == 1) and "" or "s",
        sheet.url and "imported" or "created", date("%H:%M", sheet.imported_at or now()))
end

local function createMismatchRow(parent)
    local row = CreateFrame("Frame", nil, parent)
    row:SetHeight(42)
    row.nameText = makeFontString(row, FONT_BODY, 12, C.ink, "LEFT")
    row.nameText:SetPoint("TOPLEFT", 0, -4)
    row.nameText:SetPoint("TOPRIGHT", -58, -4)
    row.nameText:SetWordWrap(false)
    row.suggestText = makeFontString(row, FONT_BODY, 11, C.mist, "LEFT")
    row.suggestText:SetPoint("TOPLEFT", 0, -21)
    row.suggestText:SetPoint("TOPRIGHT", -58, -21)
    row.suggestText:SetWordWrap(false)
    row.useBtn = createButton(row, "quiet", "Use", 50, 21)
    row.useBtn:SetPoint("RIGHT", 0, 0)
    return row
end

local function createNoReserveRow(parent)
    local row = CreateFrame("Frame", nil, parent)
    row:SetHeight(38)
    row.nameRow = createNameRow(row, 12)
    row.nameRow:SetPoint("TOPLEFT", 0, -4)
    row.nameRow:SetPoint("TOPRIGHT", -74, -4)
    row.nameRow.nameFS:SetPoint("RIGHT")
    row.nameRow.nameFS:SetWordWrap(false)
    row.nameRow.classFS:ClearAllPoints()
    row.nameRow.classFS:SetPoint("TOPLEFT", 0, -16)
    row.whisperBtn = createButton(row, "quiet", "Whisper", 66, 21)
    row.whisperBtn:SetPoint("RIGHT", 0, 0)
    return row
end

local reserveUI = {}

-- Attach once to the pooled button. Always resolve its current item, including
-- links that weren't cached when the raid sheet was pasted.
function reserveUI.itemButton(parent, width, height)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(width, height)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetHyperlink("item:" .. self.itemID)
        for _, line in ipairs(self.lines or {}) do GameTooltip:AddLine(line, C.goldHi[1], C.goldHi[2], C.goldHi[3], true) end
        GameTooltip:Show()
    end)
    local function leave(self)
        if GameTooltip and GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end
    b:SetScript("OnLeave", leave)
    b:SetScript("OnHide", leave)
    b:SetScript("OnClick", function(self, button)
        local ref = "item:" .. self.itemID
        local _, link = SideQuest.GetItemInfo(self.itemID)
        if IsModifiedClick("CHATLINK") then
            if not link or not link:find("|Hitem:", 1, true) then
                link = "|H" .. ref .. "|h[" .. (self.itemName or SideQuest.ItemName(self.itemID)) .. "]|h"
            end
            UI.LinkInChat(link)
        elseif _G.SetItemRef then
            _G.SetItemRef(ref, link or ref, button, self)
        else
            _G.ItemRefTooltip:SetOwner(self, "ANCHOR_RIGHT")
            _G.ItemRefTooltip:SetHyperlink(ref)
            _G.ItemRefTooltip:Show()
        end
    end)
    return b
end

-- Hover text for a button that posts SoftRes lines. `build` returns them, or nil and why not.
function reserveUI.preview(btn, build, warn, note)
    UI.PreviewPost(btn, function()
        local channel, reason = SideQuest.SoftRes.PostChannel(warn)
        if not channel then return nil, reason end
        local lines, why = build()
        if not lines then return nil, why end
        return channel, lines, note and note()
    end)
end

function reserveUI.post(name)
    local ok, reason = SideQuest.SoftRes.PostBoss(name)
    if not ok then SideQuest.Print(reason) end
end

function reserveUI.header(view, index, y, sheet, group)
    view.bossRows = view.bossRows or {}
    local r = view.bossRows[index]
    if not r then
        r = CreateFrame("Button", nil, view.content)
        r:SetHeight(30)
        local band = r:CreateTexture(nil, "BACKGROUND")
        band:SetAllPoints()
        band:SetColorTexture(unpack(C.goldDeep))
        band:SetAlpha(0.12)
        r.expand = UI.CreateExpandButton(r)
        r.expand:SetPoint("LEFT", 0, 0)
        r.name = makeFontString(r, FONT_BODY, 14, C.gold, "LEFT")
        r.name:SetPoint("LEFT", 22, 0)
        r.name:SetWordWrap(false)
        r.state = createButton(r, "quiet", "", 84, 21)
        r.state:SetPoint("RIGHT", -4, 0)
        r.post = createButton(r, "quiet", "Post SRs", 72, 21)
        r.post:SetPoint("RIGHT", r.state, "LEFT", -6, 0)
        reserveUI.preview(r.post, function() return SideQuest.SoftRes.BossLines(r.boss) end)
        view.bossRows[index] = r
    end
    r:ClearAllPoints()
    r:SetPoint("TOPLEFT", 0, -y)
    r:SetPoint("TOPRIGHT", 0, -y)
    r:Show()
    r.name:SetText(group.name .. "   (" .. #group.hits .. ")" .. (group.down and "   Down" or ""))
    textColor(r.name, group.down and C.mist or C.gold, group.down and "text2" or "text")
    r.expand:SetExpanded(not group.folded)
    r.expand:SetShown(#group.hits > 0)
    local function toggle()
        sheet.route.folded[group.name] = not group.folded
        UI.RefreshReserves()
    end
    r:SetScript("OnClick", toggle)
    r.expand:SetScript("OnClick", toggle)
    r.post:SetShown(group.boss and not group.down and SideQuest.PugRoster.CanRunLoot())
    r.name:SetPoint("RIGHT", r.post:IsShown() and -176 or (group.boss and -96 or -8), 0)
    r.boss = group.name
    r.post:SetScript("OnClick", function() reserveUI.post(group.name) end)
    r.state:SetShown(group.boss)
    r.state.label:SetText(group.down and "Undo down" or "Mark down")
    r.state:SetScript("OnClick", function()
        SideQuest.SoftRes.SetBossDown(sheet, group.name, not group.down)
    end)
end

function reserveUI.plan(chamber, sheet)
    local sr = SideQuest.SoftRes
    local groups = sr.BossGroups(sheet, true)
    local plan, route = chamber.plan, sheet.route
    local function button(owner, x, text, width, action, y)
        local btn = createButton(owner, "quiet", text, width, 22)
        btn:SetPoint("TOPLEFT", x, y or 0)
        btn:SetScript("OnClick", action)
        return btn
    end
    if not plan.rows then
        plan.rows = {}
        local function selectAll(hide)
            local current = sr.ActiveSheet()
            current.route.planned = true
            for _, g in ipairs(sr.BossGroups(current, true)) do current.route.hidden[g.name] = hide end
            sr.RouteChanged(current)
        end
        plan.showAll = button(plan, 0, "Show all", 88, function() selectAll(nil) end)
        plan.hideAll = button(plan, 96, "Hide all", 88, function() selectAll(true) end)
        button(plan, 192, "Raid order", 104, function()
            local current = sr.ActiveSheet()
            current.route.order = nil
            sr.RouteChanged(current)
        end)
        plan.post = button(plan, 304, "Post order", 104, function()
            local _, message = sr.PostPlan(sr.ActiveSheet())
            plan.said = message
            UI.RefreshReserves()
        end)
        reserveUI.preview(plan.post, function() return sr.PlanLines(sr.ActiveSheet()) end)
        plan.note = makeFontString(plan, FONT_BODY, 12, C.mist, "LEFT")
        plan.note:SetPoint("TOPLEFT", 0, -28)
    end
    plan.note:SetText(plan.said or #groups > 0 and "Move bosses up or down. Not this run skips a boss without removing picks."
        or "Add a reserve from this raid to start planning.")
    plan.said = nil
    for i, g in ipairs(groups) do
        local r = plan.rows[i]
        if not r then
            r = CreateFrame("Frame", nil, plan)
            r:SetSize(520, 26)
            r:SetPoint("TOPLEFT", 0, -48 - (i - 1) * 27)
            r.name = makeFontString(r, FONT_BODY, 13, C.ink, "LEFT")
            r.name:SetPoint("LEFT", 2, 0)
            r.up = button(r, 280, "Up", 54, function() sr.MoveBoss(sr.ActiveSheet(), i, -1) end)
            r.down = button(r, 340, "Down", 60, function() sr.MoveBoss(sr.ActiveSheet(), i, 1) end)
            r.include = button(r, 406, "", 108)
            plan.rows[i] = r
        end
        r:Show()
        r.up:SetShown(g.boss)
        r.down:SetShown(g.boss)
        r.up:SetEnabled(i > 1)
        r.down:SetEnabled(groups[i + 1] and groups[i + 1].boss or false)
        r.name:SetText((g.hidden and "Skip   " or "") .. g.name .. "   (" .. #g.hits .. ")")
        r.name:SetTextColor(unpack(g.hidden and C.mist2 or C.gold))
        r.include.label:SetText(g.hidden and "Include" or "Not this run")
        r.include:SetScript("OnClick", function()
            route.planned = true
            route.hidden[g.name] = not g.hidden or nil
            sr.RouteChanged(sheet)
        end)
    end
    for i = #groups + 1, #plan.rows do plan.rows[i]:Hide() end
    setScrollContentHeight(chamber.planScroll, 48 + #groups * 27)
end

--- The head of a page with several parts: its name, two buttons in the corner and a row of tabs that never moves.
-- `tabs` are { key, name, what's there }, and `open(key)` shows one. Hide either button when it has nothing to do.
function UI.CreateTabStrip(panel, chamber, tabs, open)
    local strip = CreateFrame("Frame", nil, panel)
    strip:SetPoint("TOPLEFT", 34, -48)
    strip:SetPoint("TOPRIGHT", -34, -48)
    strip:SetHeight(52)
    strip:SetFrameLevel(chamber:GetFrameLevel() + 20)
    strip.title = makeFontString(strip, FONT_BODY, 16, C.ink, "LEFT")
    strip.title:SetPoint("TOPLEFT", 0, -3)
    strip.title:SetWordWrap(false)
    strip.main = createButton(strip, "primary", "", 104, 23)
    strip.main:SetPoint("TOPRIGHT")
    strip.side = createButton(strip, "quiet", "", 92, 23)
    strip.meta = makeFontString(strip, FONT_BODY, 12, C.mist, "LEFT")
    strip.meta:SetPoint("LEFT", strip.title, "RIGHT", 14, 0)
    strip.meta:SetPoint("RIGHT", strip.side, "LEFT", -10, 0)
    strip.meta:SetWordWrap(false)
    local line = strip:CreateTexture(nil, "ARTWORK")
    line:SetHeight(1)
    line:SetPoint("BOTTOMLEFT")
    line:SetPoint("BOTTOMRIGHT")
    line:SetColorTexture(unpack(C.mist))
    line:SetAlpha(0.22)
    strip.tabs = {}
    for _, info in ipairs(tabs) do
        local tab = CreateFrame("Button", nil, strip)
        tab:SetHeight(24)
        tab.label = makeFontString(tab, FONT_BODY, 14, C.mist, "CENTER")
        tab.label:SetPoint("CENTER", 0, 1)
        tab.on = tab:CreateTexture(nil, "OVERLAY")
        tab.on:SetHeight(2)
        tab.on:SetPoint("BOTTOMLEFT")
        tab.on:SetPoint("BOTTOMRIGHT")
        local over = tab:CreateTexture(nil, "HIGHLIGHT")
        over:SetAllPoints(tab)
        over:SetColorTexture(1, 1, 1, 0.07)
        tab:SetScript("OnClick", function() if not tab.reason then open(info[1]) end end)
        tab:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(self.reason or info[3])
            GameTooltip:Show()
        end)
        tab:SetScript("OnLeave", function() GameTooltip:Hide() end)
        strip.tabs[info[1]] = tab
    end
    --- Marks `view` as the open tab. `state(key)` returns false to leave a tab out, and optionally another name for it
    --- and why it can't be opened now: that one stays in place, dimmed.
    function strip:Select(view, state)
        self.side:ClearAllPoints()
        if self.main:IsShown() then self.side:SetPoint("RIGHT", self.main, "LEFT", -6, 0)
        else self.side:SetPoint("TOPRIGHT") end
        local x = 0
        for _, info in ipairs(tabs) do
            local key, tab = info[1], self.tabs[info[1]]
            local shown, name, reason = state(key)
            local on = key == view
            tab.reason = reason
            tab.label:SetText(name or info[2])
            textColor(tab.label, on and C.goldHi or reason and C.inkFaint or C.mist, on and "accentText" or reason and "text3" or "text2")
            if UI.PlaneActive and UI.PlaneActive() then tab.on:SetColorTexture(SideQuestPlane.Color("accent"))
            else tab.on:SetColorTexture(unpack(C.goldHi)) end
            tab.on:SetShown(on)
            tab:SetShown(shown)
            if shown then
                tab:SetWidth(tab.label:GetStringWidth() + 24)
                tab:ClearAllPoints()
                tab:SetPoint("BOTTOMLEFT", x, 0)
                x = x + tab:GetWidth() + 4
            end
        end
    end
    return strip
end

-- Every reserve page has the same tabs, in the same place. Each opens one page.
reserveUI.TABS = {
    { "raid", "Raid", "The bosses in order, who reserved what, and what to post." },
    { "picks", "Pick items", "The raid's loot. Reserve items, or hard reserve one." },
    { "players", "Players", "Everyone's picks, swaps, extra reserves and whispered requests." },
    { "rules", "Rules", "How many reserves each, late players, and what's hard reserved and why." },
    { "history", "History", "Who got what, and every change to the sheet." },
    { "sheets", "Sheets", "Start, import, share or switch sheets, and the website sync." },
    { "options", "Options", "What the addon does on your own screen and in chat." },
}
function reserveUI.strip(panel, chamber)
    local strip = UI.CreateTabStrip(panel, chamber, reserveUI.TABS, function(key)
        if key == "picks" then panel.picker:Open()
        elseif key == "history" then panel.history:Open()
        else panel:Go(key) end
    end)
    strip.loot, strip.finish = strip.main, strip.side
    strip.loot:SetScript("OnClick", function()
        local pug = SideQuest.PugLoot
        local run = pug.Run()
        if not run or run.mode ~= "sr" then
            local ok, reason
            if pug.SheetToUse() then ok, reason = pug.UseSheet() else ok, reason = pug.Start("sr") end
            if not ok then
                strip.note = reason
                return UI.RefreshReserves()
            end
        end
        UI.ShowTab("PUG Loot")
    end)
    strip.finish:SetScript("OnClick", function()
        local sheet = SideQuest.SoftRes.ActiveSheet()
        if not sheet then return end
        local _, message = SideQuest.SoftRes.EndRaid(sheet, not sheet.ended_at)
        strip.note = message
        UI.RefreshReserves()
    end)
    --- `view` is the open page. `leads` also shows what only the leader uses.
    function strip:Refresh(sheet, view, leads, note)
        local sr, run = SideQuest.SoftRes, SideQuest.PugLoot.Run()
        self.title:SetText(sheet and (sheet.title or sheet.raid) or "Soft reserves")
        self.meta:SetText(self.note or sheet and formatSheetHeader(sheet) .. note or "")
        self.note = nil
        self.loot:SetShown(sheet ~= nil and not sheet.ended_at)
        self.loot.label:SetText(run and run.mode == "sr" and "Loot rolls" or "Start loot")
        self.finish:SetShown(sheet ~= nil and leads)
        self.finish.label:SetText(sheet and sheet.ended_at and "Reopen raid" or "End raid")
        self:Select(view, function(key)
            local waiting = key == "players" and #sr.requests or 0
            return leads or key ~= "players" and key ~= "rules", waiting > 0 and "Players (" .. waiting .. ")" or nil
        end)
    end
    return strip
end

-- Limit, raid and Start for a new sheet. `report` shows what happened.
function reserveUI.newSheet(parent, x, y, report)
    local sr = SideQuest.SoftRes
    local controls = CreateFrame("Frame", nil, parent)
    controls:SetSize(360, 24)
    controls:SetPoint("TOPLEFT", x, -y)
    local caption = makeFontString(controls, FONT_BODY, 13, C.mist, "LEFT")
    caption:SetPoint("TOPLEFT", 0, -5)
    caption:SetText("SR limit")
    controls.limit = CreateFrame("EditBox", nil, controls, "InputBoxTemplate")
    controls.limit:SetSize(32, 22)
    controls.limit:SetPoint("TOPLEFT", 58, 0)
    controls.limit:SetAutoFocus(false)
    controls.limit:SetNumeric(true)
    controls.limit:SetMaxLetters(1)
    skinEditBox(controls.limit, "")
    controls.limit:SetText("2")
    controls.raid = createButton(controls, "quiet", "", 114, 23)
    controls.raid:SetPoint("TOPLEFT", 96, 0)
    controls.loot = createButton(controls, "quiet", "Loot", 50, 23)
    controls.loot:SetPoint("TOPLEFT", 214, 0)
    controls.start = createButton(controls, "primary", "New sheet", 90, 23)
    controls.start:SetPoint("TOPLEFT", 270, 0)
    local raids = sr.SiteRaids()
    raids[#raids + 1] = false
    local function pick()
        if controls.choice ~= nil then return controls.choice end
        -- The raid you are standing in, then the sheet you have open.
        local zone, sheet = GetInstanceInfo and SideQuest.Unsecret((GetInstanceInfo())), sr.ActiveSheet()
        for _, raid in ipairs(raids) do if raid == zone then return raid end end
        for _, raid in ipairs(raids) do if raid and sheet and raid == sheet.raid then return raid end end
        return raids[1]
    end
    function controls:Refresh()
        self.raid.label:SetText(pick() or "Other group")
        self.loot:SetEnabled(pick() ~= false)
    end
    controls.loot:SetScript("OnClick", function() UI.panels.Reserves.picker:Open(pick()) end)
    controls.raid:SetScript("OnClick", function()
        local current = pick()
        for i, raid in ipairs(raids) do
            if raid == current then controls.choice = raids[i % #raids + 1]; break end
        end
        controls:Refresh()
    end)
    controls.start:SetScript("OnClick", function()
        report(sr.NewSheet(tonumber(controls.limit:GetText()), pick() or nil))
    end)
    controls:Refresh()
    return controls
end

-- Separate workspace so a long roster never pushes requests or item search out of reach.
local function buildPickManager(panel)
    local sr = SideQuest.SoftRes
    local page = sectionChamber(panel, "SideQuestPickManager")
    page:Hide()
    local parent = CreateFrame("Frame", nil, page.inner)
    parent:SetPoint("TOPLEFT", 0, -29)
    parent:SetPoint("BOTTOMRIGHT")
    local function btn(owner, text, x, y, width, primary)
        local b = createButton(owner, primary and "primary" or "quiet", text, width, 23)
        b:SetPoint("TOPLEFT", x, -y)
        return b
    end
    local function field(hint, x, y, width)
        local box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
        box:SetSize(width, 22)
        box:SetPoint("TOPLEFT", x, -y)
        box:SetAutoFocus(false)
        skinEditBox(box, hint)
        return box
    end
    local function line(owner, x, y, width, color)
        local fs = makeFontString(owner, FONT_BODY, 13, color, "LEFT")
        fs:SetPoint("TOPLEFT", x, -y)
        fs:SetWidth(width)
        fs:SetWordWrap(false)
        return fs
    end
    page.listen = btn(parent, "Whispers off", 14, 43, 104)
    page.post = btn(parent, "Post instructions", 126, 43, 126)
    line(parent, 14, 78, 164, C.mist):SetText("Player for SR")
    page.itemHint = line(parent, 186, 78, 320, C.mist)
    page.player = field("", 14, 97, 164)
    page.swapPlayer = line(parent, 14, 101, 164, C.gold)
    page.item = field("", 186, 97, 236)
    page.find = btn(parent, "Find", 430, 97, 80, true)
    page.filter = field("Filter players", 518, 97, 102)
    page.filter:SetPoint("TOPRIGHT", -24, -97)
    page.cancel = btn(parent, "Cancel swap", 518, 97, 100)
    page.reason = field("Optional, sent to the player", 186, 97, 236)
    page.reason:SetMaxLetters(140)
    page.deny = btn(parent, "Deny", 430, 97, 80, true)
    page.status = line(parent, 14, 129, 606, C.mist)
    page.scroll, page.content = buildScroll(parent, -155)
    fitListWidth(page.scroll, page.content)
    page.rows, page.hits = {}, {}
    page.empty = line(page.content, 0, 6, 530, C.mist)
    local function endSwap()
        page.swap, page.hits = nil, {}
        page.item:SetText("")
        page.item:ClearFocus()
    end
    local function report(ok, message)
        setStateText(page.status, message, not ok)
    end
    page.deny:SetScript("OnClick", function()
        local request = page.denying
        page.denying = nil
        page.reason:ClearFocus()
        report(sr.Deny(request, page.reason:GetText()))
        page:Refresh()
    end)
    UI.PreviewPost(page.deny, function()
        local request = page.denying
        if request then return "Whispers " .. displayName(request.player) .. ":", { (sr.DenyText(request, page.reason:GetText())) } end
    end)
    submitOnEnter(page.reason, page.deny)
    page.cancel:SetScript("OnClick", function()
        if page.denying then
            page.denying = nil
            report(true, "Request kept.")
            return page:Refresh()
        end
        endSwap()
        report(true, "Swap cancelled. No picks changed.")
        page:Refresh()
    end)
    page.filter:HookScript("OnTextChanged", function()
        page.scroll:SetVerticalScroll(0)
        page:Refresh()
    end)
    page.player:HookScript("OnTextChanged", function() page:Refresh() end)
    page:HookScript("OnHide", function()
        page.denying = nil
        if page.swap then endSwap(); report(true, "Swap cancelled. No picks changed.") end
    end)
    page.listen:SetScript("OnClick", function() report(sr.SetListening(not sr.Listening())) end)
    page.post:SetScript("OnClick", function()
        if not sr.Listening() and not SideQuest.LootReserve.IsOpen() then
            local ok, message = sr.SetListening(true)
            if not ok then report(ok, message); return end
        end
        local ok = sr.PostLinks(sr.ActiveSheet())
        report(ok, ok and "Posted instructions to your group." or "Could not post. Join a group and check chat.")
    end)
    local function turnsOn() return not sr.Listening() and not SideQuest.LootReserve.IsOpen() end
    UI.PreviewPost(page.post, function()
        local sheet = sr.ActiveSheet()
        if not sheet then return nil, "Start or import a sheet first." end
        local lines, open = sr.LinkLines(sheet, nil, nil, nil, true)
        local channel, reason = sr.PostChannel(open)
        if not channel then return nil, reason end
        return channel, lines, turnsOn() and "Also turns whispers on. You approve each request." or nil
    end)
    local function find()
        if not sr.ActiveSheet() then report(false, "Start or import a sheet first."); return end
        page.hits = sr.FindItems(page.item:GetText())
        page.item:ClearFocus()
        page.scroll:SetVerticalScroll(0)
        if #page.hits == 0 then
            report(false, "No match. Shift-click a link or enter an item ID.")
        elseif page.swap then
            local old = page.sheet.items[page.swap.id]
            report(true, "Replace pick " .. page.swap.slot .. ": " .. (old.name or SideQuest.ItemName(old.id)))
        else
            report(true, "Choose Add SR for the named player, or Add HR for the raid.")
        end
        page:Refresh()
    end
    page.find:SetScript("OnClick", find)
    submitOnEnter(page.item, page.find)
    acceptItemLinks(page.item, function(box) box:SetFocus() end)
    page.item:HookScript("OnTextChanged", function()
        if #page.hits > 0 then
            page.hits = {}
            page:Refresh()
        end
    end)

    local function row(i)
        local r = page.rows[i]
        if not r then
            r = CreateFrame("Frame", nil, page.content)
            r:SetHeight(26)
            r.divider = r:CreateTexture(nil, "BACKGROUND")
            r.divider:SetPoint("TOPLEFT", 0, 4)
            r.divider:SetPoint("TOPRIGHT", 0, 4)
            r.divider:SetHeight(1)
            r.divider:SetColorTexture(1, 1, 1, 0.12)
            r.player = line(r, 0, 4, 158, C.ink)
            r.slot = line(r, 164, 4, 40, C.mist)
            r.choose = CreateFrame("Button", nil, r)
            r.choose:SetSize(158, 24)
            r.choose:SetPoint("TOPLEFT")
            r.item = reserveUI.itemButton(r, 332, 24)
            r.item:SetPoint("TOPRIGHT", -168, 0)
            r.text = line(r.item, 0, 4, 332, C.ink)
            r.text:SetPoint("TOPRIGHT", 0, -4)
            r.first = createButton(r, "quiet", "", 76, 23)
            r.first:SetPoint("TOPRIGHT", -82, 0)
            UI.PreviewPost(r.first, function()
                if r.request then return "Whispers " .. displayName(r.request.player) .. ":", { sr.ApproveText(r.request) } end
            end)
            r.last = createButton(r, "quiet", "", 76, 23)
            r.last:SetPoint("TOPRIGHT")
            page.rows[i] = r
        end
        r:Show()
        return r
    end
    function page:Refresh()
        local sheet = sr.ActiveSheet()
        if sheet ~= self.sheet then
            self.sheet, self.request, self.hits, self.swap = sheet, nil, {}, nil
            self.player:SetText("")
            self.item:SetText("")
            self.filter:SetText("")
            report(true, sheet and sr.Syncing(sheet) and "Changes here go to the website on your next /reload."
                or "Swap replaces one pick. Changes stay in this addon.")
        end
        if not sheet then report(true, "Start a sheet under Sheets first. Then you can add picks and collect !sr whispers.") end
        self.listen.label:SetText((sr.Listening() or SideQuest.LootReserve.IsOpen()) and "Whispers on" or "Whispers off")
        self.listen:SetEnabled(sheet ~= nil)
        self.post:SetEnabled(sheet ~= nil)
        self.find:SetEnabled(sheet ~= nil)
        local swap, denying = self.swap, nil
        for _, request in ipairs(sr.requests) do if request == self.denying then denying = request end end
        self.denying = denying
        local busy = swap or denying
        self.cancel:SetShown(busy ~= nil)
        self.cancel.label:SetText(denying and "Cancel" or "Cancel swap")
        self.filter:SetShown(not busy)
        self.player:SetShown(not busy)
        self.swapPlayer:SetShown(busy ~= nil)
        self.item:SetShown(not denying)
        self.find:SetShown(not denying)
        self.reason:SetShown(denying ~= nil)
        self.deny:SetShown(denying ~= nil)
        self.itemHint:SetText(denying and "Reason for saying no" or "Item name, ID or Shift-click link")
        if busy then self.swapPlayer:SetText(displayName(denying and denying.player or swap.entry.character)) end
        local count, y, limits = 0, 0, {}
        if sheet then
            for _, entry in ipairs(sheet.entries) do limits[entry] = sheet.reserves or 2 end
            for character, entry in pairs(sr.EntriesByMember(sheet)) do
                limits[entry] = limits[entry] + (sheet.extra and sheet.extra[character] or 0)
            end
        end
        local function draw(text, first, onFirst, last, onLast, color, item, entry, slot)
            count = count + 1
            local r = row(count)
            local start = slot == 1
            if start and count > 1 then y = y + 9 end
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", 0, -y)
            r:SetPoint("TOPRIGHT", 0, -y)
            r.divider:SetShown(start and count > 1)
            r.player:SetText(start and displayName(entry.character) or "")
            if start then applyNameColor(r.player, classKey(entry.class)) end
            r.choose:SetShown(start)
            r.choose:SetScript("OnClick", function() self.player:SetText(entry.character) end)
            r.slot:SetText(entry and (slot .. "/" .. limits[entry]) or "")
            r.item:SetPoint("TOPLEFT", entry and 206 or 0, 0)
            y = y + 27
            r.item.itemID, r.item.itemName = item and item.id, item and item.name
            r.item:EnableMouse(item ~= nil)
            r.text:SetTextColor(unpack(color or C.ink))
            r.text:SetText(text)
            r.request = nil
            r.first:SetShown(first ~= nil)
            r.first.label:SetText(first or "")
            r.first:SetScript("OnClick", onFirst)
            r.last:SetShown(last ~= nil)
            r.last.label:SetText(last or "")
            r.last:SetScript("OnClick", onLast)
            return r
        end
        local member = sheet and not busy and SideQuest.PugRoster.Resolve(SideQuest.PugRoster.Members(), self.player:GetText())
        if member then
            local who, extra = member.character, sheet.extra and sheet.extra[member.character] or 0
            local function give(delta) return function() report(sr.AddExtra(sheet, who, delta)) end end
            draw(displayName(who) .. ":   " .. sr.PickLimit(sheet, nil, who) .. " SR" .. (extra > 0 and ", " .. extra .. " of them extra" or ""),
                "Extra SR", give(1), extra > 0 and "Take back" or nil, give(-1), C.gold)
            if sheet.keep then
                local kept = sr.IsKept(sheet, who)
                draw(displayName(who) .. (kept and ":   picks lock once made" or ":   can change their picks"),
                    kept and "Unlock" or "Lock", function() report(sr.ToggleFreed(sheet, who)) end, nil, nil, C.gold)
            end
        end
        for _, item in ipairs(self.hits) do
            local function choose()
                local player = self.player:GetText()
                local ok, msg
                if swap then
                    ok, msg = sr.EditSlot(sheet, swap.entry, swap.slot, swap.id, item)
                else
                    ok, msg = sr.ChangePick(sheet, item, player, false,
                        self.request ~= nil and self.request.player == player and "Approved whisper" or nil)
                end
                report(ok, msg)
                if ok then
                    endSwap()
                    if self.request and self.request.player == player then sr.Dismiss(self.request) end
                    self.request = nil
                    self:Refresh()
                end
            end
            draw((item.name or SideQuest.ItemName(item.id)) .. "  #" .. item.id, swap and "Replace" or "Add SR",
                choose, not swap and "Add HR" or nil, function() report(sr.ChangePick(sheet, item)) end, C.gold, item)
        end
        if swap then
            local old = sheet.items[swap.id]
            draw("Replacing pick " .. swap.slot .. " for " .. displayName(swap.entry.character) .. ":   "
                .. (old.name or SideQuest.ItemName(old.id)), nil, nil, nil, nil, C.mist, old)
        end
        for _, request in ipairs(sr.requests) do
            if swap then break end
            local id = tonumber(request.query)
            local item = id and (sheet.items[id] or { id = id, name = SideQuest.ItemName(id) })
            local name = item and item.name or request.query
            local r = draw(displayName(request.player) .. " asks for   " .. name, item and "Approve" or "Find item", function()
                if item then
                    report(sr.Approve(request))
                    return self:Refresh()
                end
                self.request = request
                self.player:SetText(request.player)
                self.item:SetText(request.query)
                find()
            end, "Deny", function()
                if self.request == request then self.request, self.hits = nil, {} end
                self.denying = request
                self.reason:SetText("")
                report(true, "Add a reason if you like, then click Deny. " .. displayName(request.player) .. " gets a whisper.")
                self:Refresh()
                self.reason:SetFocus()
            end, C.gold, item)
            r.request = item and request
        end
        local filter = self.filter:GetText():lower():gsub(" ", "-")
        if sheet and not swap then
            local entries = {}
            for _, entry in ipairs(sheet.entries) do
                if filter == "" or entry.character:lower():find(filter, 1, true) then
                    entries[#entries + 1] = entry
                end
            end
            table.sort(entries, function(a, b) return a.character < b.character end)
            for _, entry in ipairs(entries) do
                for slot, id in ipairs(entry.items) do
                    local item = sheet.items[id]
                    draw(item.name or SideQuest.ItemName(id), "Swap", function()
                        self.swap = { entry = entry, slot = slot, id = id }
                        self.request, self.hits = nil, {}
                        self.player:ClearFocus()
                        self.item:SetText("")
                        self.scroll:SetVerticalScroll(0)
                        report(true, "Find a new item, then click Replace. Your old pick stays until then.")
                        self:Refresh()
                        self.item:SetFocus()
                    end, "Remove", function()
                        report(sr.EditSlot(sheet, entry, slot, id))
                    end, C.ink, item, entry, slot)
                end
            end
            if filter == "" then
                for _, id in ipairs(sheet.itemOrder) do
                    if sheet.hard_reserves[id] then
                        local item = sheet.items[id]
                        draw("HR   " .. (item.name or SideQuest.ItemName(id)), nil, nil, "Remove", function()
                            report(sr.ChangePick(sheet, item, nil, true))
                        end, C.gold, item)
                    end
                end
            end
        end
        self.empty:SetShown(count == 0 and sheet ~= nil)
        self.empty:SetText(filter ~= "" and "No matching player. Clear the filter to see everyone."
            or "No picks yet. Find an item above or turn on whispers.")
        for i = count + 1, #self.rows do self.rows[i]:Hide() end
        setScrollContentHeight(self.scroll, y)
    end
    return page
end

-- Everyone's page: the raid's loot by boss, with a button to reserve each item. The leader sets hard reserves here too.
function reserveUI.picker(panel)
    local lr, sr = SideQuest.LootReserve, SideQuest.SoftRes
    local page = sectionChamber(panel, "SideQuestReservePicker")
    page:Hide()
    local parent = CreateFrame("Frame", nil, page.inner)
    parent:SetPoint("TOPLEFT", 0, -72)
    parent:SetPoint("BOTTOMRIGHT")
    local function text(owner, size, color, point, x, y)
        local fs = makeFontString(owner, FONT_BODY, size, color, "LEFT")
        fs:SetPoint(point, x, y)
        fs:SetWordWrap(false)
        return fs
    end
    local function tip(button, words)
        button:HookScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(type(words) == "function" and words() or words)
            GameTooltip:Show()
        end)
    end
    page.open = createButton(parent, "primary", "", 160, 23)
    page.open:SetPoint("TOPRIGHT", -14, 0)
    page.choose = createButton(parent, "quiet", "", 126, 23)
    page.choose:SetPoint("TOPLEFT", 14, 0)
    tip(page.choose, "Click for the next raid's loot.")

    -- What the leader sets before opening picks. Kept for next time, and applied to the sheet once there is one.
    local function defaults()
        local db = SideQuestDB.softres
        db.hosting = db.hosting or { limit = 2, single = false, keep = false, blind = false, usable = false, timer = 0 }
        return db.hosting
    end
    local TIMERS = { 0, 180, 300, 600, 900 }
    local host = CreateFrame("Frame", nil, parent)
    host:SetPoint("TOPLEFT", 14, 0)
    host:SetPoint("TOPRIGHT", -14, 0)
    host:SetHeight(24)
    page.host = host
    local function option(x, width, words, onClick)
        local b = createButton(host, "quiet", "", width, 23)
        b:SetPoint("TOPLEFT", x, 0)
        b:SetScript("OnClick", onClick)
        if words then tip(b, words) end
        return b
    end
    text(host, 13, C.mist, "TOPLEFT", 0, -5):SetText("SRs each")
    host.count = text(host, 14, C.ink, "TOPLEFT", 91, -4)
    -- Filled in by Refresh: the sheet these buttons change, or nil when it doesn't exist yet.
    local target
    local function report(ok, message)
        lr.note, lr.noteBad = message, not ok
        page:Refresh()
    end
    local function limits(change)
        local d = defaults()
        if target then d.limit, d.single = target.reserves or 2, not target.allow_double end
        change(d)
        d.limit = math.max(1, math.min(4, d.limit))
        if d.copies and d.copies >= d.limit then d.copies = nil end
        local ok, message = true, nil
        if target then ok, message = sr.SetLimits(target, d.limit, not d.single) end
        report(ok, message)
    end
    local function websiteLimit() return target and not sr.CanSetLimits(target) and " Set on the website for this sheet." or "" end
    host.less = option(62, 24, function() return "Fewer reserves for each player." .. websiteLimit() end,
        function() limits(function(d) d.limit = d.limit - 1 end) end)
    host.less.label:SetText("-")
    host.more = option(106, 24, function() return "More reserves for each player." .. websiteLimit() end,
        function() limits(function(d) d.limit = d.limit + 1 end) end)
    host.more.label:SetText("+")
    text(host, 13, C.mist, "TOPLEFT", 142, -5):SetText("Per item")
    host.copies = text(host, 14, C.ink, "TOPLEFT", 226, -4)
    -- Most reserves one player may put on an item: 1 is no doubles.
    local function perItem()
        local d = defaults()
        if target then return math.min(sr.CopyLimit(target), target.reserves or 2) end
        return d.single and 1 or math.min(d.copies or d.limit, d.limit)
    end
    local function setPerItem(n)
        local d = defaults()
        if target then
            local ok, message = sr.SetCopies(target, n)
            if not ok then return report(ok, message) end
        end
        d.single, d.copies = n == 1, n > 1 and n < (target and target.reserves or d.limit) and n or nil
        report(true)
    end
    host.fewer = option(197, 24, function() return "How often one player may reserve the same item. 1 is no doubles." .. websiteLimit() end,
        function() setPerItem(perItem() - 1) end)
    host.fewer.label:SetText("-")
    host.further = option(239, 24, function() return "How often one player may reserve the same item. 1 is no doubles." .. websiteLimit() end,
        function() setPerItem(perItem() + 1) end)
    host.further.label:SetText("+")
    local function toggle(key, onSheet)
        return function()
            local d = defaults()
            if target then onSheet(target); d[key] = target[key] == true else d[key] = not d[key] end
            page:Refresh()
        end
    end
    host.keep = option(272, 84, "Players can't take back a pick they made in game. You still can, and the Players tab can unlock one player.",
        toggle("keep", sr.ToggleKeep))
    host.keep.label:SetText("Lock picks")
    host.blind = option(362, 90, "In game, players only see their own picks. You see them all. The website still shows everyone's.",
        toggle("blind", sr.ToggleBlind))
    host.blind.label:SetText("Hide names")
    host.usable = option(458, 96, "Players can't reserve armor or weapons their class can't use.", toggle("usable", sr.ToggleUsable))
    host.usable.label:SetText("Usable only")
    host.timer = option(560, 98, "Closes picks by itself after this long.", function()
        local d = defaults()
        for i, seconds in ipairs(TIMERS) do
            if seconds == d.timer then d.timer = TIMERS[i % #TIMERS + 1]; break end
        end
        page:Refresh()
    end)

    page.search = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    page.search:SetSize(236, 22)
    page.search:SetPoint("TOPLEFT", 148, 0)
    page.search:SetAutoFocus(false)
    skinEditBox(page.search, "Item name, ID or Shift-click link")
    page.pass = createButton(parent, "quiet", "", 118, 23)
    -- One line: whose picks these are, how many you have left, and what's going on.
    page.title = text(parent, 13, C.gold, "TOPLEFT", 14, -31)
    page.left = makeFontString(parent, FONT_BODY, 13, C.ink, "LEFT")
    page.left:SetWordWrap(false)
    page.status = makeFontString(parent, FONT_BODY, 13, C.mist, "LEFT")
    page.status:SetWordWrap(false)
    local RAIL, LIST = 168, -54
    page.rail, page.railContent = buildScroll(parent, LIST)
    page.scroll, page.content = buildScroll(parent, LIST)
    page.rail:ClearAllPoints()
    page.rail:SetPoint("TOPLEFT", 14, LIST)
    page.rail:SetPoint("BOTTOMLEFT", 14, 12)
    page.rail:SetWidth(RAIL)
    page.scroll:ClearAllPoints()
    page.scroll:SetPoint("TOPLEFT", 14 + RAIL + 26, LIST)
    page.scroll:SetPoint("BOTTOMRIGHT", -24, 12)
    fitListWidth(page.scroll, page.content)
    fitListWidth(page.rail, page.railContent)
    local function placeLine()
        local last
        for _, fs in ipairs({ page.title, page.left, page.status }) do
            fs:ClearAllPoints()
            if last then fs:SetPoint("TOPLEFT", last, "TOPRIGHT", 14, 0) else fs:SetPoint("TOPLEFT", 14, -31) end
            if (fs:GetText() or "") ~= "" then last = fs end
        end
        page.status:SetPoint("TOPRIGHT", -14, -31)
    end
    page.rows, page.bosses, page.asked = {}, {}, {}
    page.empty = text(page.content, 13, C.mist, "TOPLEFT", 0, -6)
    page.pass:SetScript("OnClick", function()
        local view = lr.View()
        local ok, message = lr.Pass(not view.out)
        report(ok, message or view.out and "You're picking again." or "You're down as not reserving anything.")
    end)
    page.search:HookScript("OnTextChanged", function()
        page.scroll:SetVerticalScroll(0)
        page:Refresh()
    end)
    acceptItemLinks(page.search)

    local function row(i)
        local r = page.rows[i]
        if r then return r end
        r = CreateFrame("Frame", nil, page.content)
        r:SetHeight(38)
        r.heading = text(r, 13, C.goldHi, "LEFT", 0, 0)
        r.item = reserveUI.itemButton(r, 10, 36)
        r.item:SetPoint("TOPLEFT")
        r.icon = r.item:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(30, 30)
        r.icon:SetPoint("LEFT", 0, 0)
        r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.name = text(r.item, 14, C.ink, "TOPLEFT", 38, -2)
        r.name:SetPoint("TOPRIGHT", 0, -2)
        r.who = text(r.item, 12, C.mist, "TOPLEFT", 38, -20)
        r.who:SetPoint("TOPRIGHT", 0, -20)
        r.hr = createButton(r, "quiet", "", 108, 22)
        r.hr:SetPoint("RIGHT")
        r.more = createButton(r, "quiet", "...", 26, 22)
        r.more:SetPoint("RIGHT", -112, 0)
        tip(r.more, "This item's own note, classes and number of players.")
        r.last = createButton(r, "quiet", "Remove", 70, 22)
        r.pick = createButton(r, "quiet", "", 74, 22)
        page.rows[i] = r
        return r
    end
    local function boss(i)
        local b = page.bosses[i]
        if b then return b end
        b = CreateFrame("Button", nil, page.railContent)
        b:SetHeight(21)
        b:SetPoint("TOPLEFT", 0, -(i - 1) * 21)
        b:SetPoint("TOPRIGHT", 0, -(i - 1) * 21)
        b.on = b:CreateTexture(nil, "BACKGROUND")
        b.on:SetPoint("TOPLEFT")
        b.on:SetPoint("BOTTOMRIGHT")
        b.on:SetColorTexture(C.gold[1], C.gold[2], C.gold[3], 0.2)
        local over = b:CreateTexture(nil, "HIGHLIGHT")
        over:SetPoint("TOPLEFT")
        over:SetPoint("BOTTOMRIGHT")
        over:SetColorTexture(1, 1, 1, 0.07)
        b.name = text(b, 13, C.ink, "LEFT", 5, 0)
        b.name:SetPoint("RIGHT", -34, 0)
        b.note = makeFontString(b, FONT_BODY, 12, C.gold, "RIGHT")
        b.note:SetPoint("RIGHT", -5, 0)
        b:SetScript("OnClick", function(self)
            page.boss = self.key
            page.search:SetText("")
            page.scroll:SetVerticalScroll(0)
            page:Refresh()
        end)
        page.bosses[i] = b
        return b
    end

    local function groups(view)
        local out, listed = {}, {}
        local mine, hard = { name = "Your picks", items = {} }, { name = "HR and disenchant", items = {} }
        for _, raid in ipairs(view.raids) do
            for _, group in ipairs(SideQuest.Data.RAID_DROPS[raid] or {}) do
                out[#out + 1] = group
                for _, id in ipairs(group.items) do listed[id] = true end
            end
        end
        local other = {}
        for id in pairs(view.custom) do if not listed[id] then other[#other + 1] = id end end
        table.sort(other)
        if #other > 0 then out[#out + 1] = { name = "Other items", items = other } end
        local had = {}
        for _, group in ipairs(out) do
            for _, id in ipairs(group.items) do
                if not had[id] then
                    had[id] = true
                    if lr.Mine(view, id) > 0 then table.insert(mine.items, id) end
                    if view.hard(id) then table.insert(hard.items, id) end
                end
            end
        end
        return out, mine, hard
    end

    -- "Leather Legs", "Trinket", "Two-Handed Swords"
    local function kind(id)
        local _, _, sub, slot, _, class, subclass = C_Item.GetItemInfoInstant(id)
        slot = slot and slot ~= "" and _G[slot]
        slot = type(slot) == "string" and slot or nil
        if class == 4 and slot and sub and subclass and subclass >= 1 and subclass <= 4 and slot ~= _G.INVTYPE_CLOAK then
            return sub .. " " .. slot
        end
        return class == 2 and sub or slot or sub or ""
    end

    -- The open picks, or any raid's loot to look through: with the saved sheet's reserves when it's for that raid.
    local raids = sr.SiteRaids()
    local function current()
        local view, sheet = lr.View(), sr.ActiveSheet()
        -- Rules are always the open sheet's, whatever raid's loot was looked at last.
        local picked = not (sheet and panel.view == "rules") and page.raid or nil
        if view and (not picked or picked == view.raids[1]) then return view end
        local zone = GetInstanceInfo and SideQuest.Unsecret((GetInstanceInfo()))
        local raid = picked or SideQuest.Data.RAID_DROPS[zone] and zone
            or sheet and SideQuest.Data.RAID_DROPS[sheet.raid] and sheet.raid or raids[1]
        sheet = sheet and sheet.raid == raid and sheet or nil
        return { browsing = true, open = view, raids = { raid }, left = 0, max = 0, multi = 0, total = 0, missing = 0,
            custom = sheet and sheet.items or {}, hosting = lr.CanHost() and not lr.IsOpen(),
            sheet = sheet, hard = function(id) return sheet ~= nil and sr.IsHard(sheet, id) end,
            openRoll = function(id) return sheet ~= nil and sr.IsOpen(sheet, id) end,
            classes = function(id) if sheet then return sr.Classes(sheet, id) end return SideQuest.PugRoster.ItemClasses(id) end,
            cap = function(id) return sheet and sr.Cap(sheet, id) end,
            names = function(id)
                local names = {}
                for _, r in ipairs(sr.Reservers(sheet, id)) do
                    for _ = 1, r.count do names[#names + 1] = r.character end
                end
                return names
            end }
    end
    page.choose:SetScript("OnClick", function()
        local shown, at = current().raids[1], 0
        for i, raid in ipairs(raids) do if raid == shown then at = i end end
        page.raid, page.boss, lr.note = raids[at % #raids + 1], nil, nil
        page.scroll:SetVerticalScroll(0)
        page:Refresh()
    end)

    -- The sheet for the raid on screen, started now if there isn't one.
    local function ensureSheet()
        local view = current()
        if view.mine then return view.sheet end
        if target and panel.view == "rules" then return target end
        local d = defaults()
        local ok, message = sr.NewSheet(d.limit, view.raids[1], d.single)
        if not ok then report(ok, message); return end
        local sheet = sr.ActiveSheet()
        if d.keep then sr.ToggleKeep(sheet) end
        if d.blind then sr.ToggleBlind(sheet) end
        if d.usable then sr.ToggleUsable(sheet) end
        if d.copies then sr.SetCopies(sheet, d.copies) end
        return sheet
    end
    page.open:SetScript("OnClick", function()
        if lr.IsOpen() then return report(lr.SetOpen(false)) end
        if lr.Theirs() or ensureSheet() then report(lr.SetOpen(true, defaults().timer)) end
    end)
    reserveUI.preview(page.open, function()
        if lr.IsOpen() then return lr.SetOpenLines(false) end
        local view, d = current(), defaults()
        local sheet = lr.Theirs() and sr.ActiveSheet() or view.mine and view.sheet
        -- What ensureSheet would start. It has no link until the website has it.
            or { create = {}, raid = view.raids[1], reserves = d.limit, allow_double = not d.single, copies = d.copies,
                keep = d.keep, blind = d.blind, usable = d.usable, items = {}, itemOrder = {}, entries = {}, hard_reserves = {},
                route = { hidden = {}, down = {}, folded = {} } }
        return lr.SetOpenLines(true, sheet, d.timer)
    end, true)

    -- The Rules tab: what's hard reserved and why, then the other limits.
    local paneScroll, pane = buildScroll(parent, LIST)
    paneScroll:ClearAllPoints()
    paneScroll:SetPoint("TOPLEFT", 14, LIST)
    paneScroll:SetPoint("BOTTOMRIGHT", -24, 12)
    fitListWidth(paneScroll, pane)
    paneScroll:Hide()
    page.rules, pane.scroll = pane, paneScroll
    local NAME, REASON, REASON_W = 0, 290, 300
    -- What a box is for is fixed when typing starts: the row may show another item by the time it loses focus.
    local function reasonBox(owner, y, hint, save)
        local box = CreateFrame("EditBox", nil, owner, "InputBoxTemplate")
        box:SetSize(REASON_W, 22)
        box:SetPoint("TOPLEFT", REASON, y)
        box:SetAutoFocus(false)
        box:SetMaxLetters(sr.MAX_WHY)
        skinEditBox(box, hint)
        box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
        box:HookScript("OnEditFocusGained", function(self) self.editing = self.key end)
        box:HookScript("OnEditFocusLost", function(self)
            local key = self.editing or self.key
            self.editing = nil
            save(key, self:GetText())
        end)
        return box
    end
    local function saveWhy(key, typed)
        if not target and typed:match("^%s*$") then return end
        local sheet = target or ensureSheet()
        if sheet then sr.SetWhy(sheet, key, typed) end
    end
    text(pane, 13, C.goldHi, "TOPLEFT", NAME, -2):SetText("Hard reserve a whole type")
    text(pane, 13, C.goldHi, "TOPLEFT", REASON, -2):SetText("Why")
    pane.kinds, pane.kindWhy = {}, {}
    for i, rule in ipairs(sr.KINDS) do
        local y = -22 - (i - 1) * 27
        text(pane, 14, C.ink, "TOPLEFT", NAME, y - 4):SetText((rule.label:gsub("^%l", string.upper)))
        local b = createButton(pane, "quiet", "", 108, 23)
        b:SetPoint("TOPLEFT", 164, y)
        b:SetScript("OnClick", function()
            local sheet = ensureSheet()
            if sheet then sr.CycleKind(sheet, rule.key); page:Refresh() end
        end)
        tip(b, "Reservable, hard reserved or for disenchant. An item someone already reserved still goes to a roll.")
        pane.kinds[i] = b
        local box = reasonBox(pane, y, "Uses the general reason", saveWhy)
        box.key = rule.key
        pane.kindWhy[rule.key] = box
    end
    local below = -32 - #sr.KINDS * 27
    pane.why = {}
    for i, mark in ipairs({ { "hr", "Any other hard reserve", "Group repair bot and flasks" },
        { "de", "Any other disenchant", "Shards pay for the repair bot" } }) do
        local y = below - (i - 1) * 27
        text(pane, 14, C.ink, "TOPLEFT", NAME, y - 4):SetText(mark[2])
        local box = reasonBox(pane, y, mark[3], saveWhy)
        box.key = mark[1]
        pane.why[mark[1]] = box
    end
    below = below - 66
    text(pane, 13, C.goldHi, "TOPLEFT", NAME, below):SetText("Single items")
    pane.items, pane.itemsAt = {}, below - 20
    pane.noItems = text(pane, 13, C.mist, "TOPLEFT", NAME, pane.itemsAt - 3)
    pane.noItems:SetText("None yet. Under Pick items, click Reservable beside an item to hard reserve it.")
    local function itemReason(i)
        local r = pane.items[i]
        if r then return r end
        r = reserveUI.itemButton(pane, 280, 24)
        local y = pane.itemsAt - (i - 1) * 27
        r:SetPoint("TOPLEFT", NAME, y)
        r.name = text(r, 14, C.ink, "LEFT", 0, 0)
        r.name:SetPoint("RIGHT", -84, 0)
        r.fate = makeFontString(r, FONT_BODY, 12, C.mist, "RIGHT")
        r.fate:SetPoint("RIGHT", -8, 0)
        r.why = reasonBox(pane, y, "Uses the general reason", function(id, typed)
            local rule = target and target.itemRules and target.itemRules[id]
            if not target or typed:match("^%s*(.-)%s*$") == (rule and rule.note or "") then return end
            report(sr.SetItemRule(target, id, "note", typed))
        end)
        pane.items[i] = r
        return r
    end
    -- Everything after the list of items, which grows.
    local rest = CreateFrame("Frame", nil, pane)
    text(rest, 13, C.goldHi, "TOPLEFT", 0, 0):SetText("Players who join after the first kill")
    pane.late = createButton(rest, "quiet", "", 126, 23)
    pane.late:SetPoint("TOPLEFT", REASON, 4)
    pane.late:SetScript("OnClick", function()
        local sheet = ensureSheet()
        if sheet then sr.NextLateRule(sheet) end
    end)
    tip(pane.late, "How many reserves they get. With none, they roll MS > OS on items nobody reserved.")
    below = -32
    text(rest, 13, C.goldHi, "TOPLEFT", 0, below):SetText("Players who may reserve the same item")
    pane.cap = text(rest, 14, C.ink, "TOPLEFT", REASON + 32, below + 1)
    local function stepCap(delta)
        return function()
            local sheet = ensureSheet()
            if sheet then report(sr.SetCap(sheet, math.max(0, (sheet.cap or 0) + delta))) end
        end
    end
    pane.capLess = createButton(rest, "quiet", "-", 24, 23)
    pane.capLess:SetPoint("TOPLEFT", REASON, below + 4)
    pane.capLess:SetScript("OnClick", stepCap(-1))
    pane.capMore = createButton(rest, "quiet", "+", 24, 23)
    pane.capMore:SetPoint("TOPLEFT", REASON + 64, below + 4)
    pane.capMore:SetScript("OnClick", stepCap(1))
    tip(pane.capMore, "Under Pick items, click the dots beside an item to give it its own number.")
    below = below - 34
    text(rest, 13, C.goldHi, "TOPLEFT", 0, below):SetText("Extra reserves")
    pane.bonus = {}
    local bonuses = { { "role:tank", "Tanks" }, { "role:healer", "Healers" }, { "role:dps", "Damage" } }
    for _, class in ipairs(SideQuest.PugRoster.CLASSES) do
        bonuses[#bonuses + 1] = { "class:" .. class, SideQuest.PugRoster.ClassName(class) }
    end
    for i, bonus in ipairs(bonuses) do
        local b = createButton(rest, "quiet", "", 126, 23)
        b:SetPoint("TOPLEFT", (i - 1) % 4 * 132, below - 20 - math.floor((i - 1) / 4) * 27)
        b:SetScript("OnClick", function()
            local sheet = ensureSheet()
            if sheet then report(sr.CycleBonus(sheet, bonus[1])) end
        end)
        tip(b, "Click for 1, 2 or 3 more reserves each. A role and a class add up. For one player, use the Players tab.")
        b.key, b.name = bonus[1], bonus[2]
        pane.bonus[i] = b
    end
    local restHeight = 20 - below + math.ceil(#bonuses / 4) * 27 + 10
    rest:SetHeight(restHeight)
    function pane:Refresh()
        for i, rule in ipairs(sr.KINDS) do
            local on, de = false, false
            if target then on, de = sr.KindOn(target, rule.key) end
            self.kinds[i].label:SetText(de and "Disenchant" or on and "Hard reserved" or "Reservable")
            self.kinds[i]:SetSelected(on)
            local box = self.kindWhy[rule.key]
            box:SetShown(on == true)
            if not box:HasFocus() then box:SetText(target and target.why and target.why.kinds and target.why.kinds[rule.key] or "") end
        end
        for fate, box in pairs(self.why) do
            if not box:HasFocus() then box:SetText(target and target.why and target.why[fate] or "") end
        end
        local n = 0
        for _, id in ipairs(target and target.itemOrder or {}) do
            if target.hard_reserves[id] then
                n = n + 1
                local r, rule = itemReason(n), target.itemRules and target.itemRules[id]
                local name, _, quality = SideQuest.GetItemInfo(id)
                if not name and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end
                r.itemID, r.itemName = id, name
                r.name:SetText(name or SideQuest.ItemName(id))
                r.name:SetTextColor(unpack(QUALITY_COLOR[quality] or C.ink))
                r.fate:SetText(sr.Fate(target, id) == "de" and "Disenchant" or "")
                r.why.key = id
                if not r.why:HasFocus() then r.why:SetText(rule and rule.note or "") end
                r:Show()
                r.why:Show()
            end
        end
        for i = n + 1, #self.items do
            self.items[i]:Hide()
            self.items[i].why:Hide()
        end
        self.noItems:SetShown(n == 0)
        local top = self.itemsAt - math.max(1, n) * 27 - 12
        rest:ClearAllPoints()
        rest:SetPoint("TOPLEFT", 0, top)
        rest:SetPoint("TOPRIGHT", 0, top)
        self.late.label:SetText((sr.LATE[target and target.rules and target.rules.late or "full"]:gsub("^%l", string.upper)))
        local cap = target and target.cap
        self.cap:SetText(cap and tostring(cap) or "any")
        self.capLess:SetEnabled(cap ~= nil)
        self.capMore:SetEnabled((cap or 0) < 40)
        for _, b in ipairs(self.bonus) do
            local extra = target and target.bonus and target.bonus[b.key]
            b.label:SetText(b.name .. (extra and "  +" .. extra or ""))
            b:SetSelected(extra ~= nil)
        end
        setScrollContentHeight(paneScroll, restHeight - top)
    end

    -- One item's own rules, opened under its row.
    local editor = CreateFrame("Frame", nil, page.content)
    editor:SetHeight(56)
    editor:Hide()
    page.editor = editor
    editor.note = CreateFrame("EditBox", nil, editor, "InputBoxTemplate")
    editor.note:SetSize(218, 22)
    editor.note:SetPoint("TOPLEFT", 6, -2)
    editor.note:SetAutoFocus(false)
    editor.note:SetMaxLetters(sr.MAX_WHY)
    skinEditBox(editor.note, "Note: who or what it's for")
    local function change(key, value)
        local sheet = target or ensureSheet()
        if sheet then report(sr.SetItemRule(sheet, editor.id, key, value)) end
    end
    editor.note:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    -- The item it was typed for: the editor may have moved on when the box loses focus.
    editor.note:HookScript("OnEditFocusGained", function(self) self.id = editor.id end)
    editor.note:HookScript("OnEditFocusLost", function(self)
        local typed, id = self:GetText(), self.id
        self.id = nil
        local rule = target and id and target.itemRules and target.itemRules[id]
        if not id or typed:match("^%s*(.-)%s*$") == (rule and rule.note or "") then return end
        local sheet = target or ensureSheet()
        if sheet then report(sr.SetItemRule(sheet, id, "note", typed)) end
    end)
    text(editor, 13, C.mist, "TOPLEFT", 236, -6):SetText("Players")
    editor.cap = text(editor, 14, C.ink, "TOPLEFT", 316, -5)
    editor.less = createButton(editor, "quiet", "-", 24, 22)
    editor.less:SetPoint("TOPLEFT", 288, -2)
    editor.more = createButton(editor, "quiet", "+", 24, 22)
    editor.more:SetPoint("TOPLEFT", 346, -2)
    for _, step in ipairs({ { editor.less, -1 }, { editor.more, 1 } }) do
        step[1]:SetScript("OnClick", function()
            local rule = target and target.itemRules and target.itemRules[editor.id]
            change("cap", math.max(0, (rule and rule.cap or 0) + step[2]))
        end)
        tip(step[1], "How many players may reserve this item. \"all\" uses the sheet's number.")
    end
    editor.classes = {}
    for i, class in ipairs(SideQuest.PugRoster.CLASSES) do
        local name = SideQuest.PugRoster.ClassName(class)
        local b = createButton(editor, "quiet", class == "WARLOCK" and "Lock" or name:sub(1, 3), 40, 22)
        b:SetPoint("TOPLEFT", (i - 1) * 43, -29)
        b:SetScript("OnClick", function() change("class", class) end)
        tip(b, "Only the classes you pick can reserve this item. With none picked, every class can. " .. name .. ".")
        b.class = class
        editor.classes[i] = b
    end
    function editor:Refresh()
        local rule = target and target.itemRules and target.itemRules[self.id] or {}
        if not self.note:HasFocus() then self.note:SetText(rule.note or "") end
        self.cap:SetText(rule.cap and tostring(rule.cap) or "all")
        self.less:SetEnabled(rule.cap ~= nil)
        for _, b in ipairs(self.classes) do
            local on = false
            for _, class in ipairs(rule.classes or {}) do on = on or class == b.class end
            b:SetSelected(on)
        end
    end

    -- "Paladin only", "2 of 3 players", "main tank first"
    local function rulesOf(view, id, players)
        local parts, classes = {}, view.classes and view.classes(id)
        local openRoll = view.openRoll(id)
        if openRoll then parts[1] = sr.OPEN
        elseif classes then
            local names = {}
            for i, class in ipairs(classes) do names[i] = SideQuest.PugRoster.ClassName(class) end
            parts[1] = table.concat(names, "/") .. " only"
        end
        local cap = not openRoll and view.cap and view.cap(id)
        if cap then parts[#parts + 1] = (view.blind and "" or players .. " of ") .. cap .. (cap == 1 and " player" or " players") end
        local rule = view.sheet and view.sheet.itemRules and view.sheet.itemRules[id]
        if rule and rule.note and not view.hard(id) then parts[#parts + 1] = rule.note end
        return parts
    end

    function page:Refresh()
        local view = current()
        local leads = view.mine or view.hosting
        target = view.mine and view.sheet or nil
        self.shownRaid = view.raids[1]
        local onRules = panel.view == "rules"
        -- The Rules tab is about the open sheet, even before there's a group to lead.
        if onRules and not target and (leads or not IsInGroup() or not view.open) then target = sr.ActiveSheet() end
        host:SetShown(onRules)
        if onRules then
            local d, open = defaults(), lr.IsOpen()
            local can = not target or sr.CanSetLimits(target)
            local limit = target and target.reserves or d.limit
            host.count:SetText(tostring(limit))
            host.less:SetEnabled(can and limit > 1)
            host.more:SetEnabled(can and limit < 4)
            local per = perItem()
            host.copies:SetText(tostring(per))
            -- The website decides whether doubles are allowed at all, not how many.
            host.fewer:SetEnabled(per > (can and 1 or 2))
            host.further:SetEnabled(per < limit and (can or per > 1))
            local from = target or d
            host.keep:SetSelected(from.keep == true)
            host.blind:SetSelected(from.blind == true)
            host.usable:SetSelected(from.usable == true)
            host.timer.label:SetText(d.timer > 0 and "Timer: " .. d.timer / 60 .. " min" or "No timer")
            host.timer:SetEnabled(not open)
        end
        self.choose:SetShown(not onRules)
        self.search:SetShown(not onRules)
        self.rail:SetShown(not onRules)
        self.scroll:SetShown(not onRules)
        self.rules.scroll:SetShown(onRules)
        self.open:SetShown(leads == true and not onRules)
        self.pass:SetShown(not onRules and not view.browsing and (not view.mine or lr.IsOpen()))
        self.pass:ClearAllPoints()
        if self.open:IsShown() then self.pass:SetPoint("RIGHT", self.open, "LEFT", -6, 0)
        else self.pass:SetPoint("TOPRIGHT", -14, 0) end
        self.empty:SetText("")
        self.choose.label:SetText(view.raids[1] or "Raid")
        self.ends = view.ends
        self:Clock()
        self.pass.label:SetText(view.out and "Pick after all" or "No reserves for me")
        self.left:SetText((onRules or view.browsing) and "" or view.locked and "Your picks are locked in"
            or string.format("%d of %d left%s", view.left, view.max, view.multi > 1 and "  /  up to " .. view.multi .. " per item" or ""))
        local waiting = view.total > 0 and view.missing > 0 and string.format("%d of %d still picking.", view.missing, view.total) or ""
        setStateText(self.status, lr.note or onRules and (target and "Reasons are posted with your instructions, before each boss and when the item drops."
            or "Change anything here and a new sheet starts.") or view.browsing and (view.hosting and "Mark what's hard reserved, then open picks. That starts a new sheet."
            or view.open and "Just looking. Picks are for " .. (view.open.raids[1] or "another raid") .. "."
            or "Nobody in your group has picks open.")
            or (not view.accepting and (lr.Theirs() and view.mine
            and "LootReserve has these picks. Change anything, or take them over, and SideQuest carries on with them."
            or view.mine and "Only you can pick until you open picks to the raid." or "Picks are closed.") or waiting ~= "" and waiting
            or "Click Reserve on the items you want."), lr.note and lr.noteBad)
        placeLine()
        if onRules then
            editor:Hide()
            return self.rules:Refresh()
        end
        local query = self.search:GetText():match("^%s*(.-)%s*$")
        local wanted = tonumber(query) or tonumber(query:match("item:(%d+)"))
        local needle = not wanted and query:lower() or ""
        local n, y, found = 0, 0, false
        local editing = false
        local function next_(height)
            n = n + 1
            local r = row(n)
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", 0, -y)
            r:SetPoint("TOPRIGHT", 0, -y)
            r:SetHeight(height - 2)
            r:Show()
            y = y + height
            return r
        end
        local function itemRow(id)
            local r = next_(40)
            r.heading:Hide()
            r.item:Show()
            local name, _, quality = SideQuest.GetItemInfo(id)
            if not name and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end
            r.item.itemID, r.item.itemName = id, name
            r.icon:SetTexture(select(5, C_Item.GetItemInfoInstant(id)))
            r.name:SetText(name or SideQuest.ItemName(id))
            r.name:SetTextColor(unpack(QUALITY_COLOR[quality] or C.ink))
            local hard, openRoll, mine, names, copies = view.hard(id), view.openRoll(id), lr.Mine(view, id), {}, {}
            for _, character in ipairs(view.names(id)) do
                if not copies[character] then names[#names + 1] = character end
                copies[character] = (copies[character] or 0) + 1
            end
            table.sort(names)
            for i, character in ipairs(names) do
                names[i] = displayName(character) .. (copies[character] > 1 and " x" .. copies[character] or "")
            end
            local what = kind(id)
            local who = hard and (view.sheet and sr.HardLabel(view.sheet, id) or "Hard reserved") or view.blind and (mine > 0 and "You" or "") or table.concat(names, ", ")
            -- The names come first: the row is cut where it runs out of room, and the tooltip has the rules too.
            local rules, parts = hard and {} or rulesOf(view, id, #names), {}
            r.item.lines = rules
            if #rules == 0 or who == "" then parts[1] = what ~= "" and what or nil end
            if who ~= "" then parts[#parts + 1] = who end
            for _, rule in ipairs(rules) do parts[#parts + 1] = rule end
            r.who:SetText(table.concat(parts, "  ·  "))
            r.who:SetTextColor(unpack(hard and C.gold or mine > 0 and C.ink or C.mist))
            local edge = leads and 146 or 0
            local canPick = not hard and (view.accepting or view.mine) and not view.locked and not lr.Pending(id)
            r.pick:SetShown(not hard and not openRoll and not view.browsing)
            r.pick:ClearAllPoints()
            r.pick:SetPoint("RIGHT", -edge - 76, 0)
            r.pick.label:SetText(lr.Pending(id) and "..." or mine > 0 and view.multi > mine and "Again" or "Reserve")
            r.pick:SetEnabled(canPick and view.left > 0 and mine < math.max(1, view.multi))
            r.pick:SetScript("OnClick", function() report(lr.Pick(id)) end)
            r.last:SetShown(not view.browsing and mine > 0)
            r.last:ClearAllPoints()
            r.last:SetPoint("RIGHT", -edge, 0)
            r.last:SetEnabled(canPick)
            r.last:SetScript("OnClick", function() report(lr.Unpick(id)) end)
            -- A type rule from the Rules tab isn't this item's to lift, and a soft reserve has to go first.
            local byRule = hard and not (target and target.hard_reserves[id])
            r.hr:SetShown(leads == true)
            local de = hard and view.sheet and sr.Fate(view.sheet, id) == "de"
            r.hr.label:SetText(byRule and (de and "DE by type" or "HR by type") or de and "Disenchant" or hard and "Hard reserved"
                or openRoll and "No reserve" or "Reservable")
            r.hr:SetSelected(hard or openRoll)
            r.hr:SetEnabled(not byRule and (hard or openRoll or #names == 0))
            r.hr:SetScript("OnClick", function()
                local sheet = ensureSheet()
                if not sheet then return end
                report(sr.CycleItem(sheet, sheet.items[id] or { id = id, name = name }))
            end)
            r.more:SetShown(leads == true)
            r.more:SetSelected(self.edit == id)
            r.more:SetScript("OnClick", function()
                editor.note:ClearFocus()
                self.edit = self.edit ~= id and id or nil
                self:Refresh()
            end)
            if leads and self.edit == id and not editing then
                editing, editor.id = true, id
                editor:ClearAllPoints()
                editor:SetPoint("TOPLEFT", 0, -y)
                editor:SetPoint("TOPRIGHT", 0, -y)
                editor:Show()
                editor:Refresh()
                y = y + 60
            end
            r.item:SetPoint("BOTTOMRIGHT", -(view.browsing and edge or edge + 154), 0)
        end
        local bosses, mine, hard = groups(view)
        local list = {}
        if #mine.items > 0 then list[#list + 1] = mine end
        if #hard.items > 0 then list[#list + 1] = hard end
        for _, group in ipairs(bosses) do list[#list + 1] = group end
        local chosen
        for _, group in ipairs(list) do if group.name == self.boss then chosen = group end end
        if not chosen then self.boss = nil end
        local searching = wanted ~= nil or needle ~= ""
        for i = 1, #list + 1 do
            local b, group = boss(i), list[i - 1]
            b.key = group and group.name
            b.name:SetText(group and group.name or "All loot")
            local count = 0
            for _, id in ipairs(group and group ~= mine and group ~= hard and group.items or {}) do
                if view.hard(id) then count = count + 1 end
            end
            b.note:SetText((group == mine or group == hard) and tostring(#group.items) or count > 0 and count .. " HR" or "")
            local selected = not searching and b.key == self.boss
            b.on:SetShown(selected)
            b.name:SetTextColor(unpack(selected and C.goldHi or (group == mine or group == hard) and C.gold or C.ink))
            b:Show()
        end
        for i = #list + 2, #self.bosses do self.bosses[i]:Hide() end
        setScrollContentHeight(self.rail, (#list + 1) * 21)
        for _, group in ipairs(chosen and not searching and { chosen } or list) do
            local show = {}
            for _, id in ipairs(group.items) do
                local name = SideQuest.GetItemInfo(id)
                if needle ~= "" and not name and not self.asked[id] and C_Item.RequestLoadItemDataByID then
                    self.asked[id] = true -- once: an item the game doesn't know would ask forever
                    C_Item.RequestLoadItemDataByID(id)
                end
                if wanted and id == wanted or not wanted and (needle == "" or name and name:lower():find(needle, 1, true)) then
                    show[#show + 1] = id
                end
            end
            if #show > 0 then
                found = true
                if n > 0 then y = y + 6 end
                local r = next_(24)
                r.heading:SetText(group.name)
                r.heading:Show()
                r.item:Hide()
                r.pick:Hide()
                r.last:Hide()
                r.hr:Hide()
                r.more:Hide()
                for _, id in ipairs(show) do itemRow(id) end
            end
        end
        -- Something the loot list doesn't have, by link or ID. The host decides whether it counts.
        if wanted and not found and SideQuest.GetItemInfo(wanted) then
            itemRow(wanted)
            found = true
        end
        editor:SetShown(editing)
        self.empty:SetText(found and "" or query ~= "" and "Nothing in this raid matches. Try a link or an item ID."
            or "This raid isn't in the loot list. Search by link or item ID.")
        for i = n + 1, #self.rows do self.rows[i]:Hide() end
        setScrollContentHeight(self.scroll, y)
    end

    -- The parts that count down.
    function page:Clock()
        local left = self.ends and math.max(0, self.ends - GetServerTime())
        local clock = left and sr.Clock(left)
        local view = lr.View()
        self.open.label:SetText(not lr.IsOpen() and (lr.Theirs() and "Take over the picks" or "Open picks to raid") or clock and "Close picks (" .. clock .. ")" or "Close picks")
        local theirs = panel.view ~= "rules" and view and not view.mine and view.raids[1] == self.shownRaid
        self.title:SetText(theirs and displayName(view.host) .. "'s picks" .. (clock and "  /  " .. clock .. " left" or "") or "")
    end
    page:HookScript("OnUpdate", function(self, elapsed)
        if not self.ends then return end
        self.waited = (self.waited or 0) + elapsed
        if self.waited < 0.5 then return end
        self.waited = 0
        self:Clock()
    end)
    page:RegisterEvent("ITEM_DATA_LOAD_RESULT")
    page:HookScript("OnEvent", function()
        if page.waiting or not page:IsVisible() then return end
        page.waiting = true -- names arrive one by one: draw once for a batch
        C_Timer.After(0.2, function()
            page.waiting = false
            if page:IsVisible() then page:Refresh() end
        end)
    end)
    --- `raid` opens that raid's loot; without it, the open picks.
    function page:Open(raid)
        self.raid, self.boss, lr.note = raid or nil, nil, nil
        self.search:SetText("")
        self.search:ClearFocus()
        panel:Go("picks")
    end
    return page
end

-- Who got what, every recorded change and the other saved sheets, newest first.
local function buildSheetHistory(panel)
    local sr = SideQuest.SoftRes
    local page = sectionChamber(panel, "SideQuestSheetHistory")
    page:Hide()
    local body = CreateFrame("Frame", nil, page.inner)
    body:SetPoint("TOPLEFT", 0, -30)
    body:SetPoint("BOTTOMRIGHT")
    page.scope = createButton(body, "quiet", "All sheets", 104, 23)
    page.scope:SetPoint("TOPRIGHT", -14, -42)
    page.status = makeFontString(body, FONT_BODY, 12, C.mist, "LEFT")
    page.status:SetPoint("TOPLEFT", 14, -73)
    page.status:SetPoint("TOPRIGHT", -262, -73)
    page.status:SetWordWrap(false)
    page.post = createButton(body, "quiet", "", 104, 23)
    page.post:SetPoint("TOPRIGHT", -14, -70)
    page.onlyDE = createButton(body, "quiet", "", 130, 23)
    page.onlyDE:SetPoint("RIGHT", page.post, "LEFT", -6, 0)
    page.picked = {}
    page.scroll, page.content = buildScroll(body, -101)
    fitListWidth(page.scroll, page.content)
    page.rows, page.tabs = {}, {}
    local HINTS = {
        loot = "Tick drops to post only those.",
        changes = "Go back restores the sheet as it was just before that change.",
    }
    function page:SetView(view)
        self.view = view
        setStateText(self.status, HINTS[view], false)
        self.scroll:SetVerticalScroll(0)
        self:Refresh()
    end
    for i, view in ipairs({ "loot", "changes" }) do
        local tab = createButton(body, "quiet", "", 104, 23)
        tab:SetPoint("TOPLEFT", 14 + (i - 1) * 110, -42)
        tab:SetScript("OnClick", function() page:SetView(view) end)
        page.tabs[view] = tab
    end
    page.onlyDE:SetScript("OnClick", function()
        page.filterDE = not page.filterDE
        page.scroll:SetVerticalScroll(0)
        page:Refresh()
    end)
    local function chosen()
        local rows = {}
        for _, row in ipairs(page.listed) do
            if page.picked[row] or page.ticked == 0 then rows[#rows + 1] = row end
        end
        return rows
    end
    page.post:SetScript("OnClick", function()
        local ok, message = sr.PostLoot(chosen())
        setStateText(page.status, message, not ok)
        if ok then page.picked = {}; page:Refresh() end
    end)
    reserveUI.preview(page.post, function() return sr.LootLines(chosen()) end)
    function page:Open()
        self.picked, self.filterDE = {}, false
        self.all = sr.ActiveSheet() == nil
        self.view = "loot"
        panel:Go("history")
        self:SetView("loot")
    end
    page.scope:SetScript("OnClick", function()
        page.all = not page.all
        page.scroll:SetVerticalScroll(0)
        page:Refresh()
    end)
    page.scroll:HookScript("OnSizeChanged", function(_, width)
        if width > 0 and width ~= page.width and page:IsVisible() then page:Refresh() end
    end)
    function page:Refresh()
        local active = sr.ActiveSheet()
        local width = self.scroll:GetWidth()
        self.width = width
        if width <= 0 then width = 560 end
        self.scope:SetShown(active ~= nil)
        self.scope:SetSelected(self.all == true)
        local count, y = 0, 0
        local function draw(text, meta, action, onClick, color, itemID, loot)
            count = count + 1
            local r = self.rows[count]
            if not r then
                r = CreateFrame("Frame", nil, self.content)
                r:SetScript("OnEnter", function(row)
                    if not row.itemID then return end
                    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
                    GameTooltip:SetHyperlink("item:" .. row.itemID)
                    GameTooltip:Show()
                end)
                r:SetScript("OnLeave", function() GameTooltip:Hide() end)
                r.icon = r:CreateTexture(nil, "ARTWORK")
                r.icon:SetSize(30, 30)
                r.icon:SetPoint("TOPLEFT", 26, -3)
                r.check = createCheckbox(r, 17)
                r.check:SetPoint("TOPLEFT", 0, -9)
                r.check:SetScript("OnClick", function(box)
                    self.picked[r.loot] = box:GetChecked() and true or nil
                    self:Refresh()
                end)
                r.text = makeFontString(r, FONT_BODY, 13, C.ink, "LEFT")
                r.text:SetWordWrap(true)
                r.meta = makeFontString(r, FONT_BODY, 12, C.mist, "LEFT")
                r.meta:SetPoint("TOPLEFT", r.text, "BOTTOMLEFT", 0, -3)
                r.meta:SetWordWrap(false)
                r.button = createButton(r, "quiet", "", 76, 23)
                r.button:SetPoint("TOPRIGHT", 0, -3)
                self.rows[count] = r
            end
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", 0, -y)
            r:SetPoint("TOPRIGHT", 0, -y)
            local indent = itemID and 66 or 0
            r.loot = loot
            r.check:SetShown(loot ~= nil)
            r.check:SetChecked(loot and self.picked[loot] or false)
            r.icon:SetShown(itemID ~= nil)
            if itemID then r.icon:SetTexture(select(5, C_Item.GetItemInfoInstant(itemID)) or 134400) end
            r.text:SetPoint("TOPLEFT", indent, -3)
            r.text:SetWidth(width - 92 - indent)
            r.meta:SetWidth(width - 92 - indent)
            r.itemID = itemID
            r:EnableMouse(itemID ~= nil)
            r.text:SetText(text)
            r.text:SetTextColor(unpack(color or C.ink))
            r.meta:SetText(meta or "")
            r.button:SetShown(action ~= nil)
            r.button.label:SetText(action or "")
            r.button:SetScript("OnClick", onClick)
            local height = r.text:GetStringHeight() + (meta and 32 or 10)
            r:SetHeight(height)
            r:Show()
            y = y + height
        end
        local function report(ok, message)
            setStateText(self.status, message, not ok)
            self.scroll:SetVerticalScroll(0)
            self:Refresh()
        end
        local loot, changes = {}, {}
        for _, row in ipairs(sr.LootLog()) do
            if self.all or (active and row.code == active.code) then loot[#loot + 1] = row end
        end
        for _, entry in ipairs(sr.History()) do
            if self.all or (active and entry.code == active.code) then changes[#changes + 1] = entry end
        end
        self.tabs.loot.label:SetText("Loot (" .. #loot .. ")")
        self.tabs.changes.label:SetText("Changes (" .. #changes .. ")")
        for view, tab in pairs(self.tabs) do tab:SetSelected(view == self.view) end
        local set, disenchants = {}, {}
        for _, row in ipairs(loot) do
            set[row] = true
            if row.kind == "de" then disenchants[#disenchants + 1] = row end
        end
        for row in pairs(self.picked) do if not set[row] then self.picked[row] = nil end end
        if #disenchants == 0 then self.filterDE = false end
        if self.filterDE then loot = disenchants end
        self.listed = loot
        local ticked = 0
        for _, row in ipairs(loot) do if self.picked[row] then ticked = ticked + 1 end end
        self.ticked = ticked
        self.post:SetShown(self.view == "loot" and #loot > 0)
        self.post.label:SetText(ticked > 0 and "Post " .. ticked or "Post all")
        self.onlyDE:SetShown(self.view == "loot" and #disenchants > 0)
        self.onlyDE.label:SetText(self.filterDE and "Show all loot" or "Disenchants (" .. #disenchants .. ")")
        if self.view == "loot" then
            for _, row in ipairs(loot) do
                local parts = {}
                if row.kind == "looted" then parts[1] = "Looted, no roll recorded"
                elseif row.kind == "traded" then parts[1] = "Traded by " .. displayName(row.from)
                elseif row.kind == "award" or row.kind == "de" then parts[1] = row.detail end
                parts[#parts + 1] = sr.DropSource(row.id)
                parts[#parts + 1] = date("%a %b %d, %I:%M %p", row.at)
                local quality = select(3, SideQuest.GetItemInfo(row.id)) or 4
                local color = QUALITY_COLOR[quality] or QUALITY_COLOR[4]
                local where = row.kind == "de" and (row.destroyed and "disenchanted" or "for disenchant")
                    or row.kind == "dropped" and "not handed out yet"
                local mark = row.was and "Undo DE" or not where and row.kind ~= "award" and "Mark DE"
                    or row.kind == "dropped" and "Mark DE" or nil
                draw(string.format("|cff%02x%02x%02x%s|r   |cff%s%s|r", color[1] * 255, color[2] * 255, color[3] * 255,
                    row.name or SideQuest.ItemName(row.id), row.kind == "de" and "ff9d4d" or "9aa4b2", where or "to") .. (where and "" or "   "
                    .. displayName(row.character or "Unknown")), table.concat(parts, "   /   "), mark,
                    function() sr.MarkDisenchanted(row, not row.was) end, nil, row.id, row)
            end
            if #loot == 0 then
                draw("No loot recorded for this sheet yet. Raid drops appear here as they are awarded or looted.",
                    nil, nil, nil, C.mist)
            end
        else
            for _, entry in ipairs(changes) do
                draw(entry.text, date("%a %b %d, %I:%M %p", entry.at) .. "   /   "
                    .. (entry.auto and "Detected by " or "") .. displayName(entry.who)
                    .. (self.all and "   /   " .. (entry.title or entry.code) or ""),
                    entry.sheet and "Go back" or nil, function() report(sr.Restore(entry)) end)
            end
            if #changes == 0 then
                draw("Nothing recorded yet. Changes appear here from now on.", nil, nil, nil, C.mist)
            end
        end
        for i = count + 1, #self.rows do self.rows[i]:Hide() end
        setScrollContentHeight(self.scroll, y)
    end
    return page
end

function UI.BuildReservesPanel(body)
    local panel = CreateFrame("Frame", nil, body)
    panel:SetAllPoints(body)
    panel:Hide()
    UI.panels.Reserves = panel

    local chamber = sectionChamber(panel, "SideQuestReservesChamber")
    panel.strip = reserveUI.strip(panel, chamber)
    chamber.headerText, chamber.meta, chamber.lootBtn = panel.strip.title, panel.strip.meta, panel.strip.loot

    -- The Sheets page. Its sections stack by what this sheet has; placeTools gives each its place.
    local sheets = CreateFrame("Frame", nil, chamber.inner)
    chamber.tools = sheets
    sheets:SetPoint("TOPLEFT", 14, -72)
    sheets:SetPoint("BOTTOMRIGHT", 0, 12)
    chamber.toolsScroll, chamber.toolsContent = buildScroll(sheets, 0)
    chamber.toolsScroll:ClearAllPoints()
    chamber.toolsScroll:SetPoint("TOPLEFT")
    chamber.toolsScroll:SetPoint("BOTTOMRIGHT", -296, 0)
    fitListWidth(chamber.toolsScroll, chamber.toolsContent)
    local function section(height)
        local frame = CreateFrame("Frame", nil, chamber.toolsContent)
        frame:SetHeight(height)
        return frame
    end
    local tools = section(84)
    local importHeading = createSubHeading(tools, "Import or update")
    importHeading:SetPoint("TOPLEFT")
    importHeading:SetPoint("TOPRIGHT")
    local editBox = CreateFrame("EditBox", nil, tools, "InputBoxTemplate")
    editBox:SetHeight(23)
    editBox:SetPoint("TOPLEFT", 0, -24)
    editBox:SetPoint("TOPRIGHT", -130, -24)
    editBox:SetAutoFocus(false)
    skinEditBox(editBox, "Paste a Softres.it raid link or SQS1: sheet")

    local importBtn = createButton(tools, "primary", "Import", 122, 23)
    importBtn:SetPoint("LEFT", editBox, "RIGHT", 8, 0)

    local importResult = makeFontString(chamber.toolsContent, FONT_BODY, 13, C.mist, "LEFT")
    importResult:SetPoint("TOPLEFT")
    importResult:SetPoint("TOPRIGHT")
    importResult:SetWordWrap(true)

    function chamber:ShowRaidLink(raidID)
        panel:Go("sheets")
        self.editBox:SetText(WEBSITE_URL .. "softres/?softres=" .. raidID)
        self.editBox:SetFocus()
        self.editBox:HighlightText()
        setStateText(importResult, "Open this URL in your browser. Import, then use Copy for addon.", false)
        UI.RefreshReserves()
    end

    local pending, replacement
    chamber:HookScript("OnHide", function() pending, replacement = nil, nil end)
    local function runImport()
        local text = (editBox:GetText() or ""):match("^%s*(.-)%s*$")
        if text == "" then
            editBox:SetFocus()
            return
        end
        local raidID = SideQuest.SoftRes.RaidLinkID(text)
        if raidID then
            chamber:ShowRaidLink(raidID)
            return
        end
        local previous = SideQuest.SoftRes.ActiveSheet()
        local ok, conflict = SideQuest.SoftRes.ImportString(text, pending == text and replacement or nil)
        pending, replacement = nil, nil
        if conflict then
            pending, replacement = text, conflict
            setStateText(importResult, "Click again to replace local picks and progress with the website copy.", true)
            return
        end
        if ok then
            editBox:SetText("")
            editBox:ClearFocus()
            local current = SideQuest.SoftRes.ActiveSheet()
            local action = previous and previous.code == current.code and "Updated" or "Imported"
            setStateText(importResult, string.format("%s: %d players.", action, #current.entries), false)
            return panel:Go("raid")
        else
            setStateText(importResult, "That isn't a soft reserve string -- see chat for why.", true)
        end
        UI.RefreshReserves()
    end
    importBtn:SetScript("OnClick", runImport)
    editBox:SetScript("OnEnterPressed", runImport)

    local hint = makeFontString(tools, FONT_BODY, 12, C.mist, "LEFT")
    hint:SetPoint("TOPLEFT", 0, -54)
    hint:SetPoint("TOPRIGHT", 0, -54)
    hint:SetWordWrap(true)
    hint:SetText("Officers get their own website sheets on /reload. Paste Copy for addon for anyone else's sheet.")
    local start = section(84)
    chamber.startHeading = createSubHeading(start, "Start a new sheet")
    chamber.startHeading:SetPoint("TOPLEFT")
    chamber.startHeading:SetPoint("TOPRIGHT")
    chamber.newSheet = reserveUI.newSheet(start, 0, 24, function(ok, message)
        setStateText(importResult, message, not ok)
        if ok then panel:Go("raid") else UI.RefreshReserves() end
    end)
    chamber.newSheetHint = makeFontString(start, FONT_BODY, 12, C.mist, "LEFT")
    chamber.newSheetHint:SetPoint("TOPLEFT", 0, -54)
    chamber.newSheetHint:SetPoint("TOPRIGHT", 0, -54)
    chamber.newSheetHint:SetWordWrap(true)
    chamber.newSheetHint:SetText("Type /reload to put it on the website and share its link. Players can also whisper you !sr [item link].")
    local share = section(50)
    chamber.shareHeading = createSubHeading(share, "Share with the raid")
    chamber.shareHeading:SetPoint("TOPLEFT")
    chamber.shareHeading:SetPoint("TOPRIGHT")
    local linkBox = createLinkBox(share, "")
    linkBox:SetHeight(23)
    linkBox:SetPoint("TOPLEFT", 0, -24)
    linkBox:SetPoint("TOPRIGHT", -130, -24)
    linkBox:Hide()

    local postLinksBtn = createButton(share, "quiet", "Post to raid", 122, 23)
    postLinksBtn:SetPoint("TOPRIGHT", 0, -24)
    postLinksBtn:Hide()
    postLinksBtn:SetScript("OnClick", function()
        local sheet = SideQuest.SoftRes.ActiveSheet()
        if not SideQuest.SoftRes.PostLinks(sheet) then
            setStateText(importResult, "Join a group first.", true)
            UI.RefreshReserves()
        end
    end)
    UI.PreviewPost(postLinksBtn, function()
        local lines, open = SideQuest.SoftRes.LinkLines(SideQuest.SoftRes.ActiveSheet())
        local channel, reason = SideQuest.SoftRes.PostChannel(open)
        if not channel then return nil, reason end
        return channel, lines
    end)

    chamber.editBox, chamber.importBtn, chamber.importResult = editBox, importBtn, importResult
    chamber.linkBox, chamber.postLinksBtn = linkBox, postLinksBtn
    local outgoing = section(132)
    chamber.outgoing = outgoing
    local exportTitle = createSubHeading(outgoing, "Website sync")
    exportTitle:SetPoint("TOPLEFT")
    exportTitle:SetPoint("TOPRIGHT")
    outgoing.status = makeFontString(outgoing, FONT_BODY, 12, C.ink, "LEFT")
    outgoing.status:SetPoint("TOPLEFT", 0, -22)
    outgoing.status:SetPoint("TOPRIGHT", 0, -22)
    outgoing.status:SetWordWrap(false)
    outgoing.toggle = createButton(outgoing, "quiet", "Pause sync", 122, 23)
    outgoing.toggle:SetPoint("TOPRIGHT", 0, -42)
    local copyHint = makeFontString(outgoing, FONT_BODY, 12, C.mist, "LEFT")
    copyHint:SetPoint("TOPLEFT", 0, -72)
    copyHint:SetPoint("TOPRIGHT", 0, -72)
    copyHint:SetWordWrap(true)
    copyHint:SetText("Without Companion: copy this, then paste it into From addon on the website. Newer website edits block it.")
    outgoing.keep = createButton(outgoing, "quiet", "Keep mine", 122, 23)
    outgoing.keep:SetPoint("RIGHT", outgoing.toggle, "LEFT", -6, 0)
    outgoing.keep:SetScript("OnClick", function()
        local _, message = SideQuest.SoftRes.KeepMine(SideQuest.SoftRes.ActiveSheet())
        setStateText(importResult, message, false)
        UI.RefreshReserves()
    end)
    outgoing.box = createLinkBox(outgoing, "")
    outgoing.box:SetPoint("TOPLEFT", 0, -104)
    outgoing.box:SetPoint("TOPRIGHT", 0, -104)
    outgoing.box:SetHeight(23)
    outgoing.toggle:SetScript("OnClick", function()
        local sr, sheet = SideQuest.SoftRes, SideQuest.SoftRes.ActiveSheet()
        if sheet.site then
            local ok, message = sr.UseSite(sheet)
            setStateText(importResult, message, not ok)
            return UI.RefreshReserves()
        end
        sr.SetSync(sheet, not sr.Syncing(sheet))
    end)
    function chamber:PlaceTools(sheet, linked)
        local y = 0
        local note = importResult:GetText()
        importResult:SetShown(note ~= nil and note ~= "")
        if importResult:IsShown() then y = importResult:GetStringHeight() + 12 end
        share:SetShown(sheet ~= nil and self.shareHeading:IsShown())
        outgoing:SetShown(not not linked)
        for _, frame in ipairs({ share, start, tools, outgoing }) do
            if frame:IsShown() then
                frame:ClearAllPoints()
                frame:SetPoint("TOPLEFT", 0, -y)
                frame:SetPoint("TOPRIGHT", 0, -y)
                y = y + frame:GetHeight() + 14
            end
        end
        setScrollContentHeight(self.toolsScroll, y)
    end
    -- The other sheets saved here, beside the sections.
    local savedRail = CreateFrame("Frame", nil, sheets)
    savedRail:SetPoint("TOPRIGHT")
    savedRail:SetPoint("BOTTOMRIGHT")
    savedRail:SetWidth(268)
    local savedLine = savedRail:CreateTexture(nil, "ARTWORK")
    savedLine:SetWidth(1)
    savedLine:SetPoint("TOPLEFT")
    savedLine:SetPoint("BOTTOMLEFT")
    savedLine:SetColorTexture(unpack(C.mist))
    savedLine:SetAlpha(0.22)
    chamber.savedScroll, chamber.saved = buildScroll(savedRail, -4)
    fitListWidth(chamber.savedScroll, chamber.saved)
    chamber.savedRows = {}
    local savedHeading = createSubHeading(chamber.saved, "Your other sheets")
    savedHeading:SetPoint("TOPLEFT")
    savedHeading:SetPoint("TOPRIGHT")
    chamber.savedEmpty = makeFontString(chamber.saved, FONT_BODY, 12, C.mist, "LEFT")
    chamber.savedEmpty:SetPoint("TOPLEFT", 0, -26)
    chamber.savedEmpty:SetText("No other saved sheets.")
    function chamber:ListSaved(active)
        local n = 0
        for _, sheet in ipairs(SideQuest.SoftRes.Sheets()) do
            if sheet ~= active then
                n = n + 1
                local r = self.savedRows[n]
                if not r then
                    r = CreateFrame("Frame", nil, self.saved)
                    r:SetHeight(42)
                    r:SetPoint("TOPLEFT", 0, -24 - (n - 1) * 44)
                    r:SetPoint("TOPRIGHT", 0, -24 - (n - 1) * 44)
                    r.text = makeFontString(r, FONT_BODY, 13, C.ink, "LEFT")
                    r.text:SetPoint("TOPLEFT", 0, -3)
                    r.text:SetPoint("TOPRIGHT", -66, -3)
                    r.text:SetWordWrap(false)
                    r.meta = makeFontString(r, FONT_BODY, 12, C.mist, "LEFT")
                    r.meta:SetPoint("TOPLEFT", 0, -21)
                    r.meta:SetPoint("TOPRIGHT", -66, -21)
                    r.meta:SetWordWrap(false)
                    r.button = createButton(r, "quiet", "Open", 58, 23)
                    r.button:SetPoint("TOPRIGHT", 0, -7)
                    self.savedRows[n] = r
                end
                r.text:SetText(sheet.title or sheet.raid or sheet.code)
                r.meta:SetText(#sheet.entries .. " players  /  " .. date("%a %b %d", sheet.imported_at))
                r.button:SetScript("OnClick", function()
                    local ok, reason = SideQuest.SoftRes.SetActive(sheet.code)
                    setStateText(importResult, ok and "" or reason, not ok)
                    if ok then panel:Go("raid") else UI.RefreshReserves() end
                end)
                r:Show()
            end
        end
        for i = n + 1, #self.savedRows do self.savedRows[i]:Hide() end
        self.savedEmpty:SetShown(n == 0)
        setScrollContentHeight(self.savedScroll, 24 + math.max(1, n) * 44)
    end
    chamber.upcoming = makeFontString(chamber.inner, FONT_BODY, 13, C.goldHi, "LEFT")
    chamber.upcoming:SetPoint("TOPLEFT", 14, -77)
    chamber.upcoming:SetWordWrap(false)
    chamber.orderBtn = createButton(chamber.inner, "quiet", "Change order", 104, 23)
    chamber.orderBtn:SetPoint("TOPRIGHT", -284, -72)
    chamber.orderBtn:SetScript("OnClick", function()
        chamber.planning = not chamber.planning
        UI.RefreshReserves()
    end)
    chamber.postNext = createButton(chamber.inner, "primary", "Post next", 86, 23)
    chamber.postNext:SetPoint("RIGHT", chamber.orderBtn, "LEFT", -6, 0)
    chamber.postNext:SetScript("OnClick", function() reserveUI.post() end)
    chamber.upcoming:SetPoint("TOPRIGHT", chamber.postNext, "TOPLEFT", -8, -5)
    reserveUI.preview(chamber.postNext, function() return SideQuest.SoftRes.BossLines() end)

    local scroll, content = buildScroll(chamber.inner, -100)
    scroll:ClearAllPoints()
    scroll:SetPoint("TOPLEFT", 14, -100)
    scroll:SetPoint("BOTTOMRIGHT", -284, 12)
    fitListWidth(scroll, content)
    chamber.scroll, chamber.content = scroll, content
    scroll:HookScript("OnSizeChanged", function(_, width)
        if width > 0 and width ~= chamber.listWidth and chamber.sheet and scroll:IsVisible() then
            UI.RefreshReserves()
        end
    end)
    local rail = CreateFrame("Frame", nil, chamber.inner)
    chamber.rail = rail
    rail:SetWidth(256)
    rail:SetPoint("TOPRIGHT", 0, -72)
    rail:SetPoint("BOTTOMRIGHT")
    local divider = rail:CreateTexture(nil, "ARTWORK")
    divider:SetWidth(1)
    divider:SetPoint("TOPLEFT")
    divider:SetPoint("BOTTOMLEFT", 0, 12)
    divider:SetColorTexture(unpack(C.mist))
    divider:SetAlpha(0.22)
    chamber.rosterScroll, chamber.roster = buildScroll(rail, -4)
    fitListWidth(chamber.rosterScroll, chamber.roster)
    chamber.mismatchRows, chamber.noReserveRows, chamber.reserveRows = {}, {}, {}
    panel.chamber = chamber
    panel.manager = buildPickManager(panel)
    panel.history = buildSheetHistory(panel)
    panel.picker = reserveUI.picker(panel)
    chamber.planScroll, chamber.plan = buildScroll(chamber.inner, -102)
    --- Opens one of the tabs' pages.
    function panel:Go(view)
        self.view = view
        pending, replacement = nil, nil
        SideQuest.LootReserve.note = nil
        if view ~= "sheets" and view ~= "raid" then importResult:SetText("") end
        chamber:SetShown(view == "raid" or view == "sheets" or view == "options")
        self.manager:SetShown(view == "players")
        self.history:SetShown(view == "history")
        self.picker:SetShown(view == "picks" or view == "rules")
        chamber.planning = false
        UI.RefreshReserves()
    end
    chamber.options = CreateFrame("Frame", nil, chamber.inner)
    chamber.options:SetPoint("TOPLEFT", 14, -78)
    chamber.options:SetPoint("BOTTOMRIGHT", -14, 10)
    for i, option in ipairs({
        { "announceLoot", "Announce reservers when loot drops", false },
        { "tooltips", "Show reserves on item tooltips", true },
        { "groupOnly", "Only show group members in tooltips and drop announcements", false },
        { "rollNames", "Name reservers when opening a roll", true },
        { "rollPopup", "Show the roll window when your group's leader calls a roll", true },
        { "lookup", "Reply to !sr and !softres with the sender's picks while whispers are on", true },
        { "openPicker", "Open the pick window when your group's leader opens reserves", true },
        { "autoRoll", "Roll for me when an item I reserved comes up", false },
        { "contested", "Whisper players who reserve in chat when someone else reserves their item", false },
    }) do
        local box = createCheckbox(chamber.options, 17)
        box:SetPoint("TOPLEFT", 0, -28 * (i - 1))
        local label = makeFontString(chamber.options, FONT_BODY, 13, C.ink, "LEFT")
        label:SetPoint("LEFT", box, "RIGHT", 6, 0)
        label:SetText(option[2])
        local value = SideQuestDB.softres[option[1]]
        box:SetChecked(value == true or (value == nil and option[3]))
        box:SetScript("OnClick", function() SideQuestDB.softres[option[1]] = not not box:GetChecked() end)
    end
    chamber.options:Hide()
end

function UI.RefreshReserves()
    local panel = UI.panels and UI.panels.Reserves
    if not panel then
        return
    end
    local chamber = panel.chamber
    local SoftRes = SideQuest.SoftRes
    local sheet = SoftRes.ActiveSheet()

    chamber.importBtn.label:SetText(sheet and "Import / Update" or "Import")
    -- Until a tab is picked: the sheet, or where to get one.
    local view = panel.view or (sheet and "raid" or "sheets")
    -- A leader edits everyone's picks; everyone else only has their own to pick.
    local leads = SideQuest.PugRoster.CanRunLoot() or not IsInGroup() or SideQuest.LootReserve.View() == nil
    if not leads and (view == "players" or view == "rules") then
        return panel:Go("raid") -- the lead went to someone else
    end
    local syncing = sheet and SoftRes.Syncing(sheet)
    local note = syncing and "    /    Sync on reload" or sheet and (sheet.edited or sheet.routeEdited) and "    /    Local edits" or ""
    if sheet and sheet.site then note = "    /    Changed on the website too. Open Sheets." end
    if sheet and sheet.create and not sheet.sent then note = "    /    Type /reload to publish" end
    panel.strip:Refresh(sheet, view, leads, note)
    if view == "players" then return panel.manager:Refresh() end
    if view == "history" then return panel.history:Refresh() end
    if view == "picks" or view == "rules" then return panel.picker:Refresh() end

    if chamber.sheet ~= sheet then
        chamber.sheet, chamber.planning = sheet, false
        chamber.rosterScroll:SetVerticalScroll(0)
        chamber.scroll:SetVerticalScroll(0)
        chamber.planScroll:SetVerticalScroll(0)
    end
    local onRaid = view == "raid"
    local planning = onRaid and sheet ~= nil and chamber.planning == true
    local browsing = onRaid and sheet ~= nil and not planning
    chamber.tools:SetShown(view == "sheets")
    chamber.options:SetShown(view == "options")
    chamber.orderBtn:SetShown(onRaid and sheet ~= nil)
    chamber.orderBtn:SetSelected(planning)
    chamber.planScroll:SetShown(planning)
    chamber.scroll:SetShown(onRaid and not planning)
    chamber.rail:SetShown(browsing)
    chamber.upcoming:Hide()
    chamber.postNext:Hide()
    local linked = SoftRes.CanExport(sheet)
    if linked then
        local out = chamber.outgoing
        out.keep:SetShown(sheet.site ~= nil)
        out.toggle.label:SetText(sheet.site and "Use website's" or syncing and "Pause sync" or "Resume sync")
        out.status:SetText(sheet.site and "Picks changed on the website and here."
            or syncing and "Sync is on. Companion sends your changes on /reload or logout."
            or "Sync is paused. Resume it, or copy the update below.")
        if out.sheet ~= sheet or out.revision ~= sheet.revision then
            out.sheet, out.revision = sheet, sheet.revision
            out.box:SetLinkText(SoftRes.WebsiteExport(sheet))
        end
    end
    chamber.newSheet:Refresh()
    local links = sheet and sheet.url or ""
    if sheet and sheet.discord then links = sheet.discord .. "  " .. links end
    chamber.linkBox:SetLinkText(links)
    chamber.linkBox:SetShown(links ~= "")
    chamber.postLinksBtn:SetShown(sheet ~= nil and (links ~= "" or SoftRes.Listening()))
    chamber.shareHeading:SetShown(chamber.postLinksBtn:IsShown())
    chamber:PlaceTools(sheet, linked)
    chamber:ListSaved(sheet)
    if not sheet then
        if not chamber.emptyText then
            chamber.emptyText = makeFontString(chamber.content, FONT_BODY, 13, C.mist2, "LEFT")
            chamber.emptyText:SetPoint("TOPLEFT")
            chamber.emptyText:SetWidth(460)
            chamber.emptyText:SetWordWrap(true)
        end
        setStateText(chamber.emptyText, "No soft reserve sheet yet. Start or import one under Sheets, or make it on the website "
            .. "and type /reload.", false)
    elseif chamber.emptyText then
        chamber.emptyText:SetText("")
    end
    for _, header in ipairs(chamber.bossRows or {}) do header:Hide() end
    for _, r in ipairs(chamber.mismatchRows) do r:Hide() end
    for _, r in ipairs(chamber.noReserveRows) do r:Hide() end
    for _, r in ipairs(chamber.reserveRows) do r:Hide() end
    if planning then
        chamber.upcoming:SetText("Boss order for this run")
        chamber.upcoming:Show()
        return reserveUI.plan(chamber, sheet)
    end
    if not browsing then return end
    local matched, noReserve, notInRaid = SoftRes.RosterCheck(sheet)
    -- With nobody to check against, every name would be missing.
    local grouped = IsInGroup()
    if not grouped then noReserve, notInRaid = {}, {} end
    local canMatch = SideQuest.PugRoster.CanRunLoot()
    local y = 0
    if not chamber.mismatchHeading then
        chamber.mismatchHeading = createSubHeading(chamber.roster, "Check names")
        chamber.mismatchHeading:SetPoint("TOPLEFT")
        chamber.mismatchHeading:SetPoint("TOPRIGHT")
    end
    chamber.mismatchHeading:SetShown(#notInRaid > 0)
    if #notInRaid > 0 then y = 22 end
    for i, hit in ipairs(notInRaid) do
        local row = chamber.mismatchRows[i]
        if not row then
            row = createMismatchRow(chamber.roster)
            chamber.mismatchRows[i] = row
        end
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 0, -y)
        row:SetPoint("TOPRIGHT", 0, -y)
        y = y + 42
        row.nameText:SetText(hit.entry.character)
        if hit.suggestion then
            row.suggestText:SetText(displayName(hit.suggestion.character) .. "?")
            row.useBtn:SetEnabled(canMatch)
            row.useBtn:SetScript("OnClick", function()
                SoftRes.ConfirmAlias(sheet.code, hit.entry.character, hit.suggestion.character)
                UI.RefreshReserves()
            end)
        else
            row.suggestText:SetText("Not in the raid")
            row.useBtn:SetEnabled(false)
            row.useBtn:SetScript("OnClick", nil)
        end
        row:Show()
    end
    if y > 0 then y = y + 12 end
    if not chamber.noReserveHeading then
        chamber.noReserveHeading = createSubHeading(chamber.roster, "No reserve")
        chamber.whisperAllBtn = createButton(chamber.roster, "quiet", "Whisper all", 92, 21)
        UI.PreviewPost(chamber.whisperAllBtn, function()
            local n = chamber.whisperCount
            return "Whispers " .. n .. (n == 1 and " player:" or " players:"), { SoftRes.WhisperText(SoftRes.ActiveSheet()) }
        end)
        chamber.noReserveEmptyText = makeFontString(chamber.roster, FONT_BODY, 12, C.mist, "LEFT")
    end
    chamber.whisperCount = #noReserve
    local whisper = #noReserve > 0 and (sheet.url ~= nil or SoftRes.Listening())
    chamber.noReserveHeading:SetPoint("TOPLEFT", 0, -y - 3)
    chamber.noReserveHeading:SetPoint("TOPRIGHT", whisper and -100 or 0, -y - 3)
    chamber.whisperAllBtn:SetPoint("TOPRIGHT", 0, -y)
    chamber.whisperAllBtn:SetShown(whisper)
    chamber.whisperAllBtn:SetScript("OnClick", function()
        local text = SoftRes.WhisperText(sheet)
        for _, m in ipairs(noReserve) do
            SideQuest.SendWhisper(m.character, text)
        end
    end)
    y = y + 28
    chamber.noReserveHeading:SetShown(#noReserve > 0 or #notInRaid == 0)
    chamber.noReserveEmptyText:SetShown(#noReserve == 0 and #notInRaid == 0)
    if #noReserve == 0 and #notInRaid == 0 then
        chamber.noReserveEmptyText:SetPoint("TOPLEFT", 0, -y)
        chamber.noReserveEmptyText:SetText(not grouped and "Join a group to check names."
            or #matched > 0 and "Everyone has a reserve." or "No raid members found.")
        y = y + 22
    end
    for i, m in ipairs(noReserve) do
        local row = chamber.noReserveRows[i]
        if not row then
            row = createNoReserveRow(chamber.roster)
            chamber.noReserveRows[i] = row
            UI.PreviewPost(row.whisperBtn, function()
                return "Whispers " .. displayName(row.character) .. ":", { SoftRes.WhisperText(SoftRes.ActiveSheet()) }
            end)
        end
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 0, -y)
        row:SetPoint("TOPRIGHT", 0, -y)
        y = y + 38
        setNameRow(row.nameRow, m.character, m.class)
        row.character = m.character
        row.whisperBtn:SetShown(sheet.url ~= nil or SoftRes.Listening())
        row.whisperBtn:SetScript("OnClick", function()
            SideQuest.SendWhisper(m.character, SoftRes.WhisperText(sheet))
        end)
        row:Show()
    end
    y = y + 10

    setScrollContentHeight(chamber.rosterScroll, y)
    y = 0
    local groups, upcoming = SoftRes.BossGroups(sheet)
    if upcoming then
        local n = #upcoming.hits
        local summary = n == 0 and "No reserves" or (n .. (n == 1 and " reserved item" or " reserved items"))
        chamber.upcoming:SetText("Next: " .. upcoming.name .. "   /   " .. summary)
        chamber.upcoming:Show()
        chamber.postNext:SetShown(canMatch and not sheet.ended_at)
    else
        chamber.upcoming:SetText("Reserves by boss")
        chamber.upcoming:Show()
    end
    if #groups == 0 then
        if not chamber.reserveEmptyText then
            chamber.reserveEmptyText = makeFontString(chamber.content, FONT_BODY, 11, C.mist2, "LEFT")
        end
        chamber.reserveEmptyText:ClearAllPoints()
        chamber.reserveEmptyText:SetPoint("TOPLEFT", 4, -y)
        chamber.reserveEmptyText:SetText(next(sheet.route.hidden) and "No picks shown. Use Change order to include bosses."
            or "Nobody has reserved an item yet.")
        chamber.reserveEmptyText:Show()
        y = y + 18
    elseif chamber.reserveEmptyText then
        chamber.reserveEmptyText:Hide()
    end
    chamber.listWidth = chamber.content:GetWidth()
    local stacked = chamber.listWidth < 440
    local count = 0
    for i, group in ipairs(groups) do
        reserveUI.header(chamber, i, y, sheet, group)
        y = y + 32
        if not group.folded then
            for _, hit in ipairs(group.hits) do
                count = count + 1
                local row = chamber.reserveRows[count]
                if not row then
                    row = reserveUI.itemButton(chamber.content, 1, 28)
                    row.icon = row:CreateTexture(nil, "ARTWORK")
                    row.icon:SetSize(20, 20)
                    row.icon:SetPoint("LEFT", 4, 0)
                    UI.ApplyPlaneSkin("item", row.icon)
                    row.itemLabel = makeFontString(row, FONT_BODY, 12, C.ink, "LEFT")
                    row.itemLabel:SetWordWrap(true)
                    row.text = makeFontString(row, FONT_BODY, 12, C.ink, "LEFT")
                    row.text:SetWordWrap(true)
                    chamber.reserveRows[count] = row
                end
                if row.stacked ~= stacked then
                    row.stacked = stacked
                    row.itemLabel:ClearAllPoints()
                    row.text:ClearAllPoints()
                    if stacked then
                        row.itemLabel:SetPoint("TOPLEFT", 32, -4)
                        row.itemLabel:SetPoint("TOPRIGHT", -4, -4)
                        row.text:SetPoint("TOPLEFT", row.itemLabel, "BOTTOMLEFT", 0, -3)
                        row.text:SetPoint("TOPRIGHT", row.itemLabel, "BOTTOMRIGHT", 0, -3)
                    else
                        row.itemLabel:SetPoint("LEFT", 32, 0)
                        row.itemLabel:SetPoint("RIGHT", row, "CENTER", -4, 0)
                        row.text:SetPoint("LEFT", row, "CENTER", 8, 0)
                        row.text:SetPoint("RIGHT", -4, 0)
                    end
                end
                row.itemID, row.itemName = hit.item.id, hit.item.name
                row.icon:SetTexture(C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(row.itemID) or 134400)
                row:ClearAllPoints()
                row:SetPoint("TOPLEFT", 0, -y)
                row:SetPoint("TOPRIGHT", 0, -y)
                local _, link = SideQuest.GetItemInfo(row.itemID)
                if not link or not link:find("|Hitem:", 1, true) then
                    local color = QUALITY_COLOR[hit.item.quality] or QUALITY_COLOR[1]
                    link = "|cff" .. hexColor(color) .. (row.itemName or SideQuest.ItemName(row.itemID)) .. "|r"
                end
                local names = {}
                if hit.hard then names[1] = SideQuest.SoftRes.HardLabel(sheet, hit.item.id) end
                for _, r in ipairs(hit.reservers) do
                    names[#names + 1] = coloredCharacter(r.character, r.class, r.count)
                end
                row.itemLabel:SetText(link)
                row.text:SetText(table.concat(names, ", "))
                row:Show()
                local itemHeight, nameHeight = row.itemLabel:GetStringHeight(), row.text:GetStringHeight()
                local height = stacked and math.max(38, itemHeight + nameHeight + 11)
                    or math.max(28, math.max(itemHeight, nameHeight) + 8)
                row:SetHeight(height)
                y = y + height
            end
        end
        y = y + 5
    end

    setScrollContentHeight(chamber.scroll, y)
end

--------------------------------------------------------------------------
-- LEDGER tab: standings table, your sheet history (with loading/offline
-- states), recent loot log with quality-coloured item icons
--------------------------------------------------------------------------

function UI.BuildLedgerPanel(body)
    local panel = CreateFrame("Frame", nil, body)
    panel:SetAllPoints(body)
    panel:Hide()
    UI.panels.Ledger = panel

    local chamber = sectionChamber(panel, "SideQuestLedgerChamber")
    local sheetBtn = createButton(chamber.inner, "primary", "Ask for my sheet", 140, 24)
    sheetBtn:SetPoint("TOPLEFT", 14, -10)
    local history = createButton(chamber.inner, "quiet", "Loot history", 110, 24)
    history:SetPoint("LEFT", sheetBtn, "RIGHT", 8, 0)
    history:SetScript("OnClick", function() UI.ShowLootHistory() end)
    chamber.historyBtn = history
    local status = makeFontString(chamber.inner, FONT_BODY, 11, C.mist, "LEFT")
    status:SetPoint("LEFT", history, "RIGHT", 10, 0)
    status:SetPoint("RIGHT", chamber.inner, "RIGHT", -14, 0)
    status:SetWordWrap(false)
    chamber.sheetStatus = status
    sheetBtn:SetScript("OnClick", function()
        chamber.sheetState = "loading"
        chamber.sheetAskedAt = now()
        SideQuest.Sheet.Request()
        UI.RefreshLedger()
        if C_Timer and C_Timer.After then
            C_Timer.After(8, function()
                if chamber.sheetState == "loading" and chamber.sheetAskedAt and (now() - chamber.sheetAskedAt) >= 8 then
                    chamber.sheetState = "timeout"
                    UI.RefreshLedger()
                end
            end)
        end
    end)
    chamber.sheetBtn = sheetBtn
    chamber.sheetState = SideQuest.Sheet.lastAnswer and "answered" or "idle"

    local header = CreateFrame("Frame", nil, chamber.inner)
    header:SetPoint("TOPLEFT", sheetBtn, "BOTTOMLEFT", 0, -12)
    header:SetWidth(560)
    header:SetHeight(14)
    local LCOLS = { name = 4, ep = 300, gp = 370, pr = 440, rank = 500 }
    chamber.ledgerCols = LCOLS
    local function lh(text, x, width)
        local fs = makeFontString(header, FONT_BODY, 10, C.mist2, "RIGHT")
        fs:SetPoint("TOPLEFT", x, 0)
        fs:SetWidth(width)
        fs:SetText(trackedCaps(text))
        return fs
    end
    local nameHdr = makeFontString(header, FONT_BODY, 10, C.mist2, "LEFT")
    nameHdr:SetPoint("TOPLEFT", LCOLS.name, 0)
    nameHdr:SetText(trackedCaps("Name"))
    lh("EP", LCOLS.ep, 60)
    lh("GP", LCOLS.gp, 60)
    lh("PR", LCOLS.pr, 50)
    local rankHdr = makeFontString(header, FONT_BODY, 10, C.mist2, "LEFT")
    rankHdr:SetPoint("TOPLEFT", LCOLS.rank, 0)
    rankHdr:SetText(trackedCaps("Rank"))
    local headerLine = hairline(chamber.inner)
    headerLine:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -3)
    headerLine:SetPoint("TOPRIGHT", header, "BOTTOMRIGHT", 0, -3)

    local scroll, content = buildScroll(chamber.inner, -68)
    chamber.scroll, chamber.content, chamber.rows, chamber.lootRows = scroll, content, {}, {}
    panel.chamber = chamber
end

function UI.RefreshLedger()
    local panel = UI.panels and UI.panels.Ledger
    if not panel then
        return
    end
    local chamber = panel.chamber
    local me = SideQuest.NormalizeUnit("player")
    local meKey = me and me:lower()
    local LCOLS = chamber.ledgerCols
    local rows = SideQuest.Standings.GetDisplayRows()
    for _, r in ipairs(chamber.rows) do
        r:Hide()
    end
    if #rows == 0 then
        if not chamber.emptyText then
            chamber.emptyText = makeFontString(chamber.content, FONT_BODY, 12, C.mist2, "LEFT")
            chamber.emptyText:SetPoint("TOPLEFT")
        end
        setStateText(chamber.emptyText, "No standings yet -- an officer imports them after the first raid.", true)
    elseif chamber.emptyText then
        chamber.emptyText:SetText("")
    end

    for i, row in ipairs(rows) do
        local ui = chamber.rows[i]
        if not ui then
            ui = CreateFrame("Frame", nil, chamber.content)
            ui:SetSize(560, 20)
            ui.highlight = ui:CreateTexture(nil, "BACKGROUND")
            ui.highlight:SetAllPoints(ui)
            setColor(ui.highlight, C.royal2)
            ui.highlight:Hide()
            ui.nameRow = createNameRow(ui, 13)
            ui.nameRow:SetPoint("LEFT", LCOLS.name, 0)
            ui.epText = makeFontString(ui, FONT_BODY, 12, C.gold, "RIGHT")
            ui.epText:SetPoint("LEFT", LCOLS.ep, 0)
            ui.epText:SetWidth(60)
            ui.gpText = makeFontString(ui, FONT_BODY, 12, C.mist, "RIGHT")
            ui.gpText:SetPoint("LEFT", LCOLS.gp, 0)
            ui.gpText:SetWidth(60)
            ui.prText = makeFontString(ui, FONT_BODY, 12, C.ink, "RIGHT")
            ui.prText:SetPoint("LEFT", LCOLS.pr, 0)
            ui.prText:SetWidth(50)
            ui.rankText = makeFontString(ui, FONT_BODY, 11, C.mist2, "LEFT")
            ui.rankText:SetPoint("LEFT", LCOLS.rank, 0)
            chamber.rows[i] = ui
        end
        ui:SetPoint("TOPLEFT", 0, -22 * (i - 1))
        setNameRow(ui.nameRow, row.name or row.main, row.class)
        ui.epText:SetText(string.format("%.0f", row.ep or 0))
        ui.gpText:SetText(string.format("%.0f", row.gp or 0))
        ui.prText:SetText(string.format("%.3f%s", row.pr or 0, row.provisional and "*" or ""))
        ui.rankText:SetText(row.trial and "Trial" or "")
        local isMe = false
        for _, char in ipairs(row.characters or {}) do
            if meKey and char:lower() == meKey then
                isMe = true
                break
            end
        end
        ui.highlight:SetShown(isMe)
        ui:Show()
    end

    -- your sheet history: loading / no-officer-online / answered states
    local sheet = SideQuest.Sheet.lastAnswer
    local loot = (sheet and sheet.loot) or {}
    for _, r in ipairs(chamber.lootRows) do
        r:Hide()
    end
    local lootTop = -22 * (math.max(1, #rows) + 1)
    if not chamber.lootHeading then
        chamber.lootHeading = createSubHeading(chamber.content, "Your recent loot")
        chamber.lootHeading:SetWidth(540)
        chamber.lootStateText = makeFontString(chamber.content, FONT_BODY, 11, C.mist2, "LEFT")
    end
    chamber.lootHeading:ClearAllPoints()
    chamber.lootHeading:SetPoint("TOPLEFT", 0, lootTop)
    chamber.lootStateText:ClearAllPoints()
    chamber.lootStateText:SetPoint("TOPLEFT", 0, lootTop - 18)

    local status = ""
    if chamber.sheetState == "loading" then
        status = "Asking an officer for your sheet..."
    elseif chamber.sheetState == "timeout" then
        status = "No reply yet. Try again later."
    elseif sheet and sheet.found == false then
        status = "The officer's data has no sheet for this character."
    elseif sheet then
        status = "Sheet received. See You for points history."
    end
    chamber.sheetStatus:SetText(status)
    if #loot > 0 then
        chamber.lootStateText:SetText("")
    elseif status ~= "" then
        setStateText(chamber.lootStateText, sheet and sheet.found and "No recent awards." or status, false)
    else
        setStateText(chamber.lootStateText, "Ask for your sheet above to see your awards.", false)
    end

    for i, item in ipairs(loot) do
        local ui = chamber.lootRows[i]
        if not ui then
            ui = CreateFrame("Frame", nil, chamber.content)
            ui:SetSize(560, 20)
            ui.swatch = ui:CreateTexture(nil, "BACKGROUND")
            ui.swatch:SetSize(16, 16)
            ui.swatch:SetPoint("LEFT", 0, 0)
            ui.icon = ui:CreateTexture(nil, "ARTWORK")
            ui.icon:SetSize(14, 14)
            ui.icon:SetPoint("CENTER", ui.swatch, "CENTER")
            UI.ApplyPlaneSkin("item", ui.icon)
            ui.nameText = makeFontString(ui, FONT_BODY, 12, C.ink, "LEFT")
            ui.nameText:SetPoint("LEFT", ui.swatch, "RIGHT", 8, 0)
            chamber.lootRows[i] = ui
        end
        ui:SetPoint("TOPLEFT", 0, lootTop - 22 - 20 * i)
        local qColor = QUALITY_COLOR[item.quality or 1] or QUALITY_COLOR[1]
        setColor(ui.swatch, qColor)
        if ui.icon.SetTexture and item.item_id and C_Item and C_Item.GetItemInfoInstant then
            local _, _, _, _, icon = C_Item.GetItemInfoInstant(item.item_id)
            if icon then ui.icon:SetTexture(icon) end
        end
        ui.nameText:SetTextColor(qColor[1], qColor[2], qColor[3], 1)
        ui.nameText:SetText((item.item_name or "Item") .. "  GP " .. (item.gp or 0) .. "  (" .. (item.response or "ms") .. ")")
        ui:Show()
    end
    setScrollContentHeight(chamber.scroll, -lootTop + 42 + 20 * #loot)
end

--------------------------------------------------------------------------
-- NEWS tab: one icon per kind, grouped by day
--------------------------------------------------------------------------

function UI.BuildNewsPanel(body)
    local panel = CreateFrame("Frame", nil, body)
    panel:SetAllPoints(body)
    panel:Hide()
    UI.panels.News = panel

    local chamber = sectionChamber(panel, "SideQuestNewsChamber")
    local scroll, content = buildScroll(chamber.inner, -12)
    chamber.scroll, chamber.content, chamber.rows, chamber.dayHeadings = scroll, content, {}, {}
    panel.chamber = chamber
end

function UI.RefreshNews()
    local panel = UI.panels and UI.panels.News
    if not panel then
        return
    end
    local chamber = panel.chamber
    local items = SideQuest.News.Get()
    for _, r in ipairs(chamber.rows) do r:Hide() end
    for _, h in ipairs(chamber.dayHeadings) do h:Hide() end
    if #items == 0 then
        if not chamber.emptyText then
            chamber.emptyText = makeFontString(chamber.content, FONT_BODY, 12, C.mist2, "LEFT")
            chamber.emptyText:SetPoint("TOPLEFT")
        end
        setStateText(chamber.emptyText, "Nothing's happened yet.", true)
        return
    elseif chamber.emptyText then
        chamber.emptyText:SetText("")
    end

    local y, hi, ri, lastDay = 0, 0, 0, nil
    for _, item in ipairs(items) do
        local day = dayLabel(item.at or now())
        if day ~= lastDay then
            hi = hi + 1
            local h = chamber.dayHeadings[hi]
            if not h then
                h = createSubHeading(chamber.content, "")
                h:SetWidth(540)
                chamber.dayHeadings[hi] = h
            end
            h:ClearAllPoints()
            h:SetPoint("TOPLEFT", 0, -y)
            h.label:SetText(trackedCaps(day))
            h:Show()
            y = y + 20
            lastDay = day
        end
        ri = ri + 1
        local row = chamber.rows[ri]
        if not row then
            row = createNewsRow(chamber.content)
            chamber.rows[ri] = row
        end
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 0, -y)
        setNewsIcon(row, item)
        row.title:SetText(item.text or NEWS_KIND_WORD[item.kind] or item.kind)
        row.meta:SetText((item.character and (displayName(item.character) .. "  ") or "") .. date("%H:%M", item.at or now()))
        row:Show()
        y = y + 32
    end
    setScrollContentHeight(chamber.scroll, y)
end

--------------------------------------------------------------------------
-- Announcement toast
--------------------------------------------------------------------------

function UI.BuildToast()
    if UI.toast then
        return UI.toast
    end
    local toast = createChamber(UIParent, "SideQuestToast")
    toast:SetSize(360, 80)
    toast:SetPoint("TOP", 0, -60)
    toast:SetFrameStrata("DIALOG")
    local ribbon = createRibbon(toast, "Announcement", 22)
    local officerText = makeFontString(toast.inner, FONT_BODY, 12, C.gold, "CENTER")
    officerText:SetPoint("TOP", 0, -10)
    local textFs = makeFontString(toast.inner, FONT_BODY_ITALIC, 14, C.flavor, "CENTER")
    textFs:SetPoint("CENTER", 0, -8)
    if textFs.SetWordWrap then
        textFs:SetWidth(300)
        textFs:SetWordWrap(true)
    end
    toast.ribbon, toast.officerText, toast.textFs = ribbon, officerText, textFs
    toast:Hide()
    UI.toast = toast
    return toast
end

function UI.ShowToast(item)
    -- announcements never show during combat; queue like everything else
    SideQuest.WhenOutOfCombat(function()
        local toast = UI.BuildToast()
        toast.officerText:SetText(displayName(item.officer) or "An officer")
        toast.textFs:SetText(item.text or "")
        toast:Show()
        UI.PlayToastIn(toast)
        if C_Timer and C_Timer.After then
            C_Timer.After(6, function()
                toast:Hide()
            end)
        end
    end)
end

SideQuest.On("SQ_ANNOUNCEMENT_RECEIVED", function(item)
    UI.ShowToast(item)
end)

--------------------------------------------------------------------------
-- RECRUITING tab: live standings for who's winning the current drive -- a
-- drive picker with its prize, a ranked recruiter leaderboard (ties called
-- out, every count its own aligned column) -- then this drive's activity
-- (funnel, daily invites/joins) and lifetime stats below (contract
-- GameImportRecruiting, SideQuest.Recruiting). The site already leaves
-- officers and the Guild Master out of every drive and the all-time
-- recruiters list, so there is nothing to filter here.
--------------------------------------------------------------------------

local RECRUITING_CONTENT_W = 756
local RECRUITING_STATE_LABEL = { live = "Live", settling = "Settling", settled = "Settled" }
local RECRUITING_STATE_COLOR = { live = C.online, settling = C.gold, settled = C.mist2 }
-- Plane palette tokens (API.COLORS) for the same three states -- used wherever a native colour above is
-- painted straight onto a texture or a FontString outside makeFontString's own text-colour mapping.
local RECRUITING_STATE_TOKEN = { live = "green", settling = "yellow", settled = "text2" }

local RECRUITING_STATS = {
    { key = "drives", label = "Drives" },
    { key = "invited", label = "Invited" },
    { key = "joined", label = "Joined" },
    { key = "qualified", label = "Qualified" },
    { key = "wonCopper", label = "Won" },
}
-- Funnel steps and their bar colours, faintest (least-qualified) to gold (qualified).
local RECRUITING_FUNNEL_STEPS = {
    { key = "invited", label = "Invited", color = C.mist2, token = "text3" },
    { key = "joined", label = "Joined", color = C.mist, token = "text2" },
    { key = "counting", label = "Pending", color = C.goldDeep, token = "blue" },
    { key = "qualified", label = "Qualified", color = C.gold, token = "accent" },
}
-- Leaderboard/all-time bars: solid gold for a leader's qualified share, a faint track for the rest of their
-- invites -- the exact qualified/counting/invited split reads from the aligned number columns beside it
-- instead of a fourth, barely-visible bar segment.
local RECRUITING_BAR_QUALIFIED = { C.gold[1], C.gold[2], C.gold[3], 1 }
local RECRUITING_BAR_REST = { C.mist2[1], C.mist2[2], C.mist2[3], 0.4 }

-- Ranked-list column geometry, shared by the drive leaderboard and the all-time list so both read as one
-- aligned grid: place, name, bar, then fixed-width right-aligned numbers.
local RECRUITING_RANK_W, RECRUITING_NAME_W = 22, 160
local RECRUITING_BAR_X = RECRUITING_RANK_W + 6 + RECRUITING_NAME_W + 10
local RECRUITING_COLUMN_W = 74

--- Whether `name` is in `list` (a drive's winners/paid, both plain inviter-name arrays).
local function listHas(list, name)
    for _, v in ipairs(list or {}) do
        if v == name then
            return true
        end
    end
    return false
end

--- `token`'s Plane palette colour (r, g, b) while the player has Plane active, else nil -- every call site
-- falls back to its own native colour, so headless tests/previews (no SideQuestPlane) and players who never
-- installed it never pay for the lookup.
local function planeRGB(token)
    if UI.PlaneActive and UI.PlaneActive() and _G.SideQuestPlane then
        return _G.SideQuestPlane.Color(token)
    end
end

--- Fills a texture with `native`, or `token`'s Plane colour (same alpha) while Plane is active: the fill-side
-- equivalent of this file's textColor() for FontStrings, for the plain colour textures this tab draws by
-- hand (bar tracks/segments, chip backgrounds, dividers, the state dot) instead of through a Skin.lua
-- builder that already wires itself into UI.ApplyPlaneSkin.
local function fillColor(region, native, token)
    local r, g, b = planeRGB(token)
    if r then
        region:SetColorTexture(r, g, b, native[4] or 1)
    else
        setColor(region, native)
    end
end

-- Rows arrive sorted by qualified count. Equal scores share a place;
-- a tie at zero doesn't mean anyone is winning the prize.
local function standing(list, i, prevRank)
    local score = list[i].qualified or 0
    local same = i > 1 and (list[i - 1].qualified or 0) == score
    local tied = same or (list[i + 1] and (list[i + 1].qualified or 0) == score)
    return same and prevRank or i, tied
end

--- A lifetime stat cell: a plain label over a big number, divided from its neighbour by a thin right-edge
-- hairline instead of a bordered box -- a quieter, denser read for a row of five numbers.
local function createStatCell(parent, isLast)
    local cell = CreateFrame("Frame", nil, parent)
    local label = makeFontString(cell, FONT_BODY, 11, C.mist2, "LEFT")
    label:SetPoint("TOPLEFT", 0, 0)
    local big = makeFontString(cell, FONT_DISPLAY, 15, C.gold, "LEFT")
    big:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -4)
    cell.big, cell.label = big, label
    if not isLast then
        local div = cell:CreateTexture(nil, "ARTWORK")
        div:SetWidth(1)
        div:SetPoint("TOPRIGHT", cell, "TOPRIGHT", -10, -2)
        div:SetPoint("BOTTOMRIGHT", cell, "BOTTOMRIGHT", -10, 2)
        fillColor(div, { 1, 1, 1, 0.09 }, "line")
    end
    return cell
end

--- A drive's state as a small coloured dot plus word -- the same Gem-plus-word language the Guild list uses
-- for online/offline, in place of a filled badge.
local function createStateTag(parent)
    local tag = CreateFrame("Frame", nil, parent)
    tag:SetSize(72, 14)
    local dot = tag:CreateTexture(nil, "ARTWORK")
    dot:SetSize(8, 8)
    dot:SetTexture(MEDIA_TEX .. "Gem")
    dot:SetPoint("LEFT", 0, 0)
    local label = makeFontString(tag, FONT_BODY, 10, C.mist2, "LEFT")
    label:SetPoint("LEFT", dot, "RIGHT", 5, 0)
    tag.dot, tag.label = dot, label
    function tag:SetState(state)
        local native = RECRUITING_STATE_COLOR[state] or C.mist2
        local r, g, b = planeRGB(RECRUITING_STATE_TOKEN[state] or "text3")
        if r then
            dot:SetVertexColor(r, g, b, 1)
            label:SetTextColor(r, g, b, 1)
        else
            dot:SetVertexColor(native[1], native[2], native[3], 1)
            label:SetTextColor(native[1], native[2], native[3], 1)
        end
        label:SetText(trackedCaps(RECRUITING_STATE_LABEL[state] or state or "?"))
    end
    return tag
end

--- A plain horizontal bar of `segCount` stacked segments over a track, mouse-enabled for a hover tooltip.
local function createBar(parent, width, height, segCount)
    local bar = CreateFrame("Frame", nil, parent)
    bar:SetSize(width, height)
    bar.track = bar:CreateTexture(nil, "BACKGROUND")
    bar.track:SetAllPoints(bar)
    bar.segs = {}
    for i = 1, segCount do
        local seg = bar:CreateTexture(nil, "ARTWORK", nil, i)
        seg:SetHeight(height)
        bar.segs[i] = seg
    end
    return bar
end

--- Fills a bar's segments left to right; `parts` is an ordered list of { value = n, color = {r,g,b,a},
-- token = "planeName" }, `scale` converts a value into pixels.
local function setBarParts(bar, parts, scale)
    fillColor(bar.track, C.night3, "track")
    local x = 0
    for i, seg in ipairs(bar.segs) do
        local part = parts[i]
        local w = part and math.max(0, math.floor((part.value or 0) * scale + 0.5)) or 0
        seg:ClearAllPoints()
        if w > 0 then
            seg:SetWidth(w)
            seg:SetPoint("LEFT", bar, "LEFT", x, 0)
            fillColor(seg, part.color, part.token)
            seg:Show()
        else
            seg:Hide()
        end
        x = x + w
    end
end

local function showHoverTooltip(frame, text)
    local wired = frame.hoverText
    frame.hoverText = text
    if wired then return end
    frame:EnableMouse(true)
    frame:SetScript("OnEnter", function()
        if GameTooltip then
            GameTooltip:SetOwner(frame, "ANCHOR_TOP")
            GameTooltip:SetText(frame.hoverText)
            GameTooltip:Show()
        end
    end)
    frame:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)
end

--- A row of colour-swatch + label legend items, left to right; `items` is an ordered list of
-- { color = {r,g,b,a}, token = "planeName", text = "...", w = approxPixelWidth }.
local function createLegendRow(parent, items)
    local row = CreateFrame("Frame", nil, parent)
    row:SetHeight(10)
    local x = 0
    for _, item in ipairs(items) do
        local sw = row:CreateTexture(nil, "ARTWORK")
        sw:SetSize(8, 8)
        sw:SetPoint("LEFT", x, 0)
        fillColor(sw, item.color, item.token)
        local label = makeFontString(row, FONT_BODY, 9, C.mist2, "LEFT")
        label:SetPoint("LEFT", sw, "RIGHT", 4, 0)
        label:SetText(item.text)
        x = x + 12 + (item.w or 50) + 14
    end
    row:SetWidth(math.max(1, x - 14))
    return row
end

-- Pin numbers and headers to the right. Only the bar changes length
-- when the window is resized.
local function standingsField(row, column, size, color)
    local label = makeFontString(row, FONT_BODY, size, color, "RIGHT")
    label:SetPoint("RIGHT", row, "RIGHT", (column - 4) * RECRUITING_COLUMN_W, 0)
    label:SetWidth(RECRUITING_COLUMN_W - 4)
    label:SetWordWrap(false)
    return label
end

local function createColumnHeader(parent, captions)
    local header = CreateFrame("Frame", nil, parent)
    header:SetSize(RECRUITING_CONTENT_W, 18)
    for column, caption in ipairs(captions) do
        standingsField(header, column, 11, C.mist2):SetText(caption)
    end
    local line = hairline(header)
    line:SetPoint("BOTTOMLEFT", header, "BOTTOMLEFT", 0, -2)
    line:SetPoint("BOTTOMRIGHT", header, "BOTTOMRIGHT", 0, -2)
    fillColor(line, { 1, 1, 1, 0.09 }, "line")
    return header
end

--- Which 1-based day indices of an `n`-long daily array get a date label: every `step` days, always the first
-- and last -- except when the automatic step's last mark would land right next to the final label (e.g. day 30
-- of a 31-day drive sitting one column before day 31), in which case that mark is dropped so the two dates
-- never overlap.
local function dailyLabelIndices(n, step)
    step = step or 5
    local idx = {}
    for i = 1, n, step do
        idx[#idx + 1] = i
    end
    if idx[#idx] ~= n then
        idx[#idx + 1] = n
    end
    if #idx >= 2 and (idx[#idx] - idx[#idx - 1]) < step then
        table.remove(idx, #idx - 1)
    end
    local shown = {}
    for _, i in ipairs(idx) do
        shown[i] = true
    end
    return shown
end

local RECRUITING_DRIVE_CHIP_W, RECRUITING_DRIVE_CHIP_H, RECRUITING_DRIVE_CHIP_GAP = 192, 42, 8

--- A compact drive-pick chip: title, then its dates and state word (coloured by state) on one line below,
-- laid out in a wrapping grid so the picker stays short and the recruiter leaderboard below it needs no
-- scrolling to reach. Lightens on hover when it isn't the selected drive, so clicking it reads as the
-- interactive switch it is.
local function createDriveChip(parent)
    local chip = CreateFrame("Button", nil, parent)
    chip:SetSize(RECRUITING_DRIVE_CHIP_W, RECRUITING_DRIVE_CHIP_H)
    local bg = chip:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(chip)
    local title = makeFontString(chip, FONT_BODY, 12, C.ink, "LEFT")
    title:SetPoint("TOPLEFT", 8, -5)
    title:SetWidth(RECRUITING_DRIVE_CHIP_W - 16)
    title:SetWordWrap(false)
    local meta = makeFontString(chip, FONT_BODY, 10, C.mist2, "LEFT")
    meta:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -3)
    chip.bg, chip.title, chip.meta = bg, title, meta
    function chip:Paint(selected)
        chip.selected = selected
        fillColor(bg, selected and C.royal or C.night3, selected and "accentSoft" or "sunk")
    end
    chip:SetScript("OnEnter", function()
        if not chip.selected then
            fillColor(bg, C.night2, "hover")
        end
    end)
    chip:SetScript("OnLeave", function()
        chip:Paint(chip.selected)
    end)
    return chip
end

local function createStandingRow(parent, lifetime)
    local row = CreateFrame("Frame", nil, parent)
    row:SetHeight(26)
    row.rank = makeFontString(row, FONT_DISPLAY, 11, C.mist2, "LEFT")
    row.rank:SetPoint("LEFT")
    row.rank:SetWidth(RECRUITING_RANK_W)
    row.name = makeFontString(row, FONT_BODY, 12, C.ink, "LEFT")
    row.name:SetPoint("LEFT", RECRUITING_RANK_W + 6, 0)
    row.name:SetWidth(RECRUITING_NAME_W)
    row.name:SetWordWrap(false)
    row.bar = createBar(row, 1, 9, lifetime and 1 or 2)
    row.bar:SetPoint("LEFT", row, "LEFT", RECRUITING_BAR_X, 0)
    row.qualified = standingsField(row, 1, 12, C.ink)
    if lifetime then
        row.wins = standingsField(row, 2, 12, C.mist)
        row.won = standingsField(row, 3, 12, C.gold)
    else
        row.counting = standingsField(row, 2, 12, C.mist)
        row.invited = standingsField(row, 3, 12, C.mist)
        row.status = standingsField(row, 4, 11, C.gold)
    end
    return row
end

function UI.BuildRecruitingPanel(body)
    local panel = CreateFrame("Frame", nil, body)
    panel:SetAllPoints(body)
    UI.panels.Recruiting = panel

    local chamber = sectionChamber(panel, "SideQuestRecruitingChamber")
    local scroll, content = buildScroll(chamber.inner, -12)
    chamber.scroll, chamber.content = scroll, content
    panel.chamber = chamber

    chamber.emptyText = makeFontString(content, FONT_BODY, 12, C.mist2, "LEFT")
    chamber.emptyText:SetPoint("TOPLEFT")
    chamber.emptyText:SetWidth(RECRUITING_CONTENT_W)
    chamber.emptyText:SetWordWrap(true)
    chamber.emptyText:Hide()

    -- drive picker
    chamber.drivesHeading = createSubHeading(content, "Drives")
    chamber.drivesHeading:SetWidth(RECRUITING_CONTENT_W)
    chamber.driveRows = {}

    -- selected drive: title, state and prize on one line; its dates below
    chamber.driveTitle = makeFontString(content, FONT_BODY, 14, C.ink, "LEFT")
    chamber.driveTitle:SetWordWrap(false)
    chamber.driveStateTag = createStateTag(content)
    chamber.drivePrize = makeFontString(content, FONT_DISPLAY, 13, C.gold, "RIGHT")
    chamber.drivePrize:SetWidth(220)
    chamber.driveMeta = makeFontString(content, FONT_BODY, 11, C.mist2, "LEFT")

    -- this drive's ranked recruiters: the question this tab exists to answer
    chamber.recruitersHeading = createSubHeading(content, "Recruiters")
    chamber.recruitersHeading:SetWidth(RECRUITING_CONTENT_W)
    chamber.tieNote = makeFontString(content, FONT_BODY, 12, C.mist, "LEFT")
    chamber.tieNote:SetWidth(RECRUITING_CONTENT_W)
    chamber.tieNote:SetWordWrap(true)
    chamber.leaderHeader = createColumnHeader(content, { "Qualified", "Pending", "Invited", "Status" })
    chamber.leaderRows = {}
    chamber.leadersEmpty = makeFontString(content, FONT_BODY, 11, C.mist2, "LEFT")
    chamber.leadersEmpty:SetWidth(RECRUITING_CONTENT_W)

    -- this drive's activity: funnel, then the daily chart
    chamber.activityHeading = createSubHeading(content, "Activity")
    chamber.activityHeading:SetWidth(RECRUITING_CONTENT_W)
    local funnel = CreateFrame("Frame", nil, content)
    funnel:SetSize(RECRUITING_CONTENT_W, 70)
    funnel.cols = {}
    local funnelColW = math.floor((RECRUITING_CONTENT_W - 3 * 16) / 4)
    for i, step in ipairs(RECRUITING_FUNNEL_STEPS) do
        local col = CreateFrame("Frame", nil, funnel)
        col:SetSize(funnelColW, 70)
        col:SetPoint("TOPLEFT", (i - 1) * (funnelColW + 16), 0)
        local number = makeFontString(col, FONT_DISPLAY, 16, C.ink, "LEFT")
        number:SetPoint("TOPLEFT", 0, 0)
        local bar = createBar(col, funnelColW, 8, 1)
        bar:SetPoint("TOPLEFT", number, "BOTTOMLEFT", 0, -6)
        local label = makeFontString(col, FONT_BODY, 10, C.mist2, "LEFT")
        label:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -6)
        label:SetText(trackedCaps(step.label))
        col.number, col.bar = number, bar
        funnel.cols[i] = col
    end
    chamber.funnel = funnel
    chamber.funnelNote = makeFontString(content, FONT_BODY, 11, C.mist2, "LEFT")
    chamber.funnelNote:SetWidth(RECRUITING_CONTENT_W)
    chamber.funnelNote:SetWordWrap(true)

    chamber.dailyLegend = createLegendRow(content, {
        { color = C.mist2, token = "text3", text = "Invites", w = 40 },
        { color = C.gold, token = "accent", text = "Joins", w = 30 },
    })
    local dailyChart = CreateFrame("Frame", nil, content)
    dailyChart:SetSize(RECRUITING_CONTENT_W, 152)
    dailyChart.cols = {}
    chamber.dailyChart = dailyChart
    chamber.dailyMaxTick = makeFontString(dailyChart, FONT_BODY, 9, C.mist2, "LEFT")
    chamber.dailyMaxTick:SetPoint("TOPLEFT", dailyChart, "TOPLEFT", 0, 0)
    chamber.dailyEmpty = makeFontString(content, FONT_BODY, 11, C.mist2, "LEFT")
    chamber.dailyEmpty:SetWidth(RECRUITING_CONTENT_W)

    -- lifetime: the all-time stat strip, then all-time top recruiters ranked the same way
    chamber.lifetimeHeading = createSubHeading(content, "Lifetime")
    chamber.lifetimeHeading:SetWidth(RECRUITING_CONTENT_W)
    chamber.tiles = {}
    local cellW = math.floor(RECRUITING_CONTENT_W / #RECRUITING_STATS)
    chamber.statCellW = cellW
    for i, def in ipairs(RECRUITING_STATS) do
        local cell = createStatCell(content, i == #RECRUITING_STATS)
        cell:SetSize(cellW, 34)
        cell.label:SetText(def.label)
        chamber.tiles[def.key] = cell
    end
    chamber.allTimeHeader = createColumnHeader(content, { "Qualified", "Wins", "Gold won" })
    chamber.allTimeRows = {}
    chamber.allTimeEmpty = makeFontString(content, FONT_BODY, 11, C.mist2, "LEFT")
    chamber.allTimeEmpty:SetWidth(RECRUITING_CONTENT_W)

    chamber.footnote = makeFontString(content, FONT_BODY_ITALIC, 10, C.mist2, "LEFT")
    chamber.footnote:SetWidth(RECRUITING_CONTENT_W)
    chamber.footnote:SetWordWrap(true)

    local function resize(_, width)
        width = math.floor(width)
        if width <= 0 or width == chamber.width then return end
        chamber.width = width
        content:SetWidth(width)
        for _, region in ipairs({ chamber.emptyText, chamber.drivesHeading, chamber.recruitersHeading,
            chamber.tieNote, chamber.leaderHeader, chamber.leadersEmpty, chamber.activityHeading,
            chamber.funnel, chamber.funnelNote, chamber.dailyChart, chamber.dailyEmpty, chamber.lifetimeHeading,
            chamber.allTimeHeader, chamber.allTimeEmpty, chamber.footnote }) do
            region:SetWidth(width)
        end
        local colW = math.floor((width - 48) / 4)
        for i, col in ipairs(funnel.cols) do
            col:SetWidth(colW)
            col.bar:SetWidth(colW)
            col:ClearAllPoints()
            col:SetPoint("TOPLEFT", (i - 1) * (colW + 16), 0)
        end
        chamber.statCellW = math.floor(width / #RECRUITING_STATS)
        for _, cell in pairs(chamber.tiles) do cell:SetWidth(chamber.statCellW) end
        if panel:IsShown() then UI.RefreshRecruiting() end
    end
    scroll:HookScript("OnSizeChanged", resize)
    resize(scroll, scroll:GetWidth())
end

function UI.RefreshRecruiting()
    local panel = UI.panels and UI.panels.Recruiting
    if not panel then
        return
    end
    local chamber = panel.chamber
    local Recruiting = SideQuest.Recruiting
    local width = chamber.width or RECRUITING_CONTENT_W
    local barWidth = math.max(1, width - RECRUITING_BAR_X - 4 * RECRUITING_COLUMN_W - 8)

    if not Recruiting.EverReceived() then
        for _, tile in pairs(chamber.tiles) do tile:Hide() end
        chamber.drivesHeading:Hide()
        for _, r in ipairs(chamber.driveRows) do r:Hide() end
        chamber.driveTitle:Hide()
        chamber.driveStateTag:Hide()
        chamber.drivePrize:Hide()
        chamber.driveMeta:Hide()
        chamber.recruitersHeading:Hide()
        chamber.tieNote:Hide()
        chamber.leaderHeader:Hide()
        for _, r in ipairs(chamber.leaderRows) do r:Hide() end
        chamber.leadersEmpty:Hide()
        chamber.activityHeading:Hide()
        chamber.funnel:Hide()
        chamber.funnelNote:Hide()
        chamber.dailyLegend:Hide()
        chamber.dailyChart:Hide()
        chamber.dailyEmpty:Hide()
        chamber.lifetimeHeading:Hide()
        chamber.allTimeHeader:Hide()
        for _, r in ipairs(chamber.allTimeRows) do r:Hide() end
        chamber.allTimeEmpty:Hide()
        chamber.footnote:Hide()
        chamber.emptyText:SetText("No recruiting data yet. It arrives from an officer's next site sync.")
        chamber.emptyText:Show()
        setScrollContentHeight(chamber.scroll, 40)
        return
    end
    chamber.emptyText:Hide()
    chamber.drivesHeading:Show()
    chamber.driveTitle:Show()
    chamber.lifetimeHeading:Show()
    chamber.allTimeHeader:Show()
    chamber.footnote:Show()

    local y = 0
    chamber.drivesHeading:ClearAllPoints()
    chamber.drivesHeading:SetPoint("TOPLEFT", 0, -y)
    y = y + 20

    local drives = Recruiting.Drives()
    for _, r in ipairs(chamber.driveRows) do r:Hide() end
    local selectedDrive = Recruiting.FindDrive(panel.selectedDriveId) or Recruiting.DefaultDrive()
    panel.selectedDriveId = selectedDrive and selectedDrive.event_id
    local chipCols = math.max(1, math.floor((width + RECRUITING_DRIVE_CHIP_GAP)
        / (RECRUITING_DRIVE_CHIP_W + RECRUITING_DRIVE_CHIP_GAP)))
    for i, drive in ipairs(drives) do
        local chip = chamber.driveRows[i]
        if not chip then
            chip = createDriveChip(chamber.content)
            chip:SetScript("OnClick", function()
                panel.selectedDriveId = chip.driveId
                UI.RefreshRecruiting()
            end)
            chamber.driveRows[i] = chip
        end
        chip.driveId = drive.event_id
        local col, gridRow = (i - 1) % chipCols, math.floor((i - 1) / chipCols)
        chip:ClearAllPoints()
        chip:SetPoint("TOPLEFT", col * (RECRUITING_DRIVE_CHIP_W + RECRUITING_DRIVE_CHIP_GAP),
            -y - gridRow * (RECRUITING_DRIVE_CHIP_H + RECRUITING_DRIVE_CHIP_GAP))
        chip:Paint(drive.event_id == panel.selectedDriveId)
        chip.title:SetText(drive.title or "Recruitment drive")
        textColor(chip.meta, RECRUITING_STATE_COLOR[drive.state] or C.mist2, chip.selected and "accentText" or "text2")
        chip.meta:SetText(date("%b %d", drive.starts_at or now()) .. " - " .. date("%b %d", drive.ends_at or now())
            .. "   " .. (RECRUITING_STATE_LABEL[drive.state] or drive.state or "?"))
        chip:Show()
    end
    if #drives > 0 then
        y = y + math.ceil(#drives / chipCols) * (RECRUITING_DRIVE_CHIP_H + RECRUITING_DRIVE_CHIP_GAP)
            - RECRUITING_DRIVE_CHIP_GAP
    end
    y = y + 14

    chamber.driveTitle:ClearAllPoints()
    chamber.driveTitle:SetPoint("TOPLEFT", 0, -y)
    if not selectedDrive then
        chamber.driveTitle:SetText("No drives have run yet.")
        chamber.driveStateTag:Hide()
        chamber.drivePrize:Hide()
        chamber.driveMeta:Hide()
        chamber.recruitersHeading:Hide()
        chamber.tieNote:Hide()
        chamber.leaderHeader:Hide()
        for _, r in ipairs(chamber.leaderRows) do r:Hide() end
        chamber.leadersEmpty:Hide()
        chamber.activityHeading:Hide()
        chamber.funnel:Hide()
        chamber.funnelNote:Hide()
        chamber.dailyLegend:Hide()
        chamber.dailyChart:Hide()
        chamber.dailyEmpty:Hide()
        y = y + 20
    else
        chamber.driveTitle:SetText(selectedDrive.title or "Recruitment drive")
        chamber.driveTitle:SetWidth(math.min(width - 240, chamber.driveTitle:GetStringWidth() + 4))
        chamber.driveStateTag:ClearAllPoints()
        chamber.driveStateTag:SetPoint("LEFT", chamber.driveTitle, "RIGHT", 10, -1)
        chamber.driveStateTag:SetState(selectedDrive.state)
        chamber.driveStateTag:Show()
        chamber.drivePrize:ClearAllPoints()
        chamber.drivePrize:SetPoint("TOPRIGHT", chamber.content, "TOPRIGHT", 0, -y)
        local prize = money(selectedDrive.prize_copper or 0)
        local ends = selectedDrive.ends_at
        if selectedDrive.state == "live" and ends and ends > now() and chamber.driveTitle:GetText():find(prize, 1, true) then
            local days = math.ceil((ends - now()) / 86400)
            chamber.drivePrize:SetText(days == 1 and "Last day" or days .. " days left")
        else
            chamber.drivePrize:SetText("Prize " .. prize)
        end
        chamber.drivePrize:Show()
        y = y + 20
        chamber.driveMeta:ClearAllPoints()
        chamber.driveMeta:SetPoint("TOPLEFT", 0, -y)
        chamber.driveMeta:SetText(date("%A %b %d", selectedDrive.starts_at or now()) .. " to "
            .. date("%A %b %d", selectedDrive.ends_at or now()))
        chamber.driveMeta:Show()
        y = y + 24

        -- who recruited how many, ranked, first: the question this tab exists to answer
        chamber.recruitersHeading:Show()
        chamber.recruitersHeading:ClearAllPoints()
        chamber.recruitersHeading:SetPoint("TOPLEFT", 0, -y)
        y = y + 20
        local leaders = selectedDrive.leaders or {}
        for _, r in ipairs(chamber.leaderRows) do r:Hide() end
        if #leaders == 0 then
            chamber.tieNote:Hide()
            chamber.leaderHeader:Hide()
            chamber.leadersEmpty:ClearAllPoints()
            chamber.leadersEmpty:SetPoint("TOPLEFT", 0, -y)
            chamber.leadersEmpty:SetText("No invites yet.")
            chamber.leadersEmpty:Show()
            y = y + 20
        else
            chamber.leadersEmpty:Hide()
            local high = leaders[1].qualified or 0
            local tiedCount = 1
            while leaders[tiedCount + 1] and leaders[tiedCount + 1].qualified == high do
                tiedCount = tiedCount + 1
            end
            if high > 0 and tiedCount > 1 then
                chamber.tieNote:ClearAllPoints()
                chamber.tieNote:SetPoint("TOPLEFT", 0, -y)
                local outcome = selectedDrive.state == "settled" and " tied for first" or " share the lead"
                local recruits = high == 1 and " qualified recruit each." or " qualified recruits each."
                chamber.tieNote:SetText(tiedCount .. " recruiters" .. outcome .. " with " .. high .. recruits)
                chamber.tieNote:Show()
                y = y + 16
            else
                chamber.tieNote:Hide()
            end
            chamber.leaderHeader:ClearAllPoints()
            chamber.leaderHeader:SetPoint("TOPLEFT", 0, -y)
            chamber.leaderHeader:Show()
            y = y + 22
            local rank, tied
            local maxInvited = 1
            for _, l in ipairs(leaders) do
                maxInvited = math.max(maxInvited, l.invited or 0)
            end
            for i, leader in ipairs(leaders) do
                local row = chamber.leaderRows[i]
                if not row then
                    row = createStandingRow(chamber.content, false)
                    chamber.leaderRows[i] = row
                end
                row:ClearAllPoints()
                row:SetPoint("TOPLEFT", 0, -y)
                local isWinner = high > 0 and listHas(selectedDrive.winners, leader.inviter)
                row:SetWidth(width)
                row.bar:SetWidth(barWidth)
                rank, tied = standing(leaders, i, rank)
                row.rank:SetText((tied and "T" or "") .. tostring(rank))
                textColor(row.rank, isWinner and C.gold or C.mist2, isWinner and "accentText" or "text2")
                textColor(row.name, isWinner and C.gold or C.ink, isWinner and "accentText" or "text")
                row.name:SetText(leader.member_name or displayName(leader.inviter))
                local parts = {
                    { value = leader.qualified or 0, color = RECRUITING_BAR_QUALIFIED, token = "accent" },
                    { value = math.max(0, (leader.invited or 0) - (leader.qualified or 0)),
                        color = RECRUITING_BAR_REST, token = "text3" },
                }
                setBarParts(row.bar, parts, barWidth / maxInvited)
                row.qualified:SetText(tostring(leader.qualified or 0))
                row.counting:SetText(tostring(leader.counting or 0))
                row.invited:SetText(tostring(leader.invited or 0))
                local status = ""
                if isWinner then
                    if selectedDrive.state == "settled" then
                        status = listHas(selectedDrive.paid, leader.inviter) and "Paid" or "Owed"
                    else
                        status = "Leading"
                    end
                end
                row.status:SetText(status)
                showHoverTooltip(row, string.format("%s%s\n%d qualified, %d pending, %d joined, %d invited",
                    row.name:GetText(), tied and (" (tied at rank " .. rank .. ")") or "",
                    leader.qualified or 0, leader.counting or 0, leader.joined or 0, leader.invited or 0))
                row:Show()
                y = y + 26
            end
        end
        y = y + 14

        chamber.activityHeading:Show()
        chamber.activityHeading:ClearAllPoints()
        chamber.activityHeading:SetPoint("TOPLEFT", 0, -y)
        y = y + 20
        local funnelData = Recruiting.DriveFunnel(selectedDrive)
        local maxVal = math.max(1, funnelData.invited)
        chamber.funnel:ClearAllPoints()
        chamber.funnel:SetPoint("TOPLEFT", 0, -y)
        chamber.funnel:Show()
        for i, step in ipairs(RECRUITING_FUNNEL_STEPS) do
            local col = chamber.funnel.cols[i]
            local val = funnelData[step.key] or 0
            col.number:SetText(tostring(val))
            setBarParts(col.bar, { { value = val, color = step.color, token = step.token } },
                col.bar:GetWidth() / maxVal)
            showHoverTooltip(col.bar, string.format("%s: %d", step.label, val))
        end
        y = y + 58
        chamber.funnelNote:ClearAllPoints()
        chamber.funnelNote:SetPoint("TOPLEFT", 0, -y)
        chamber.funnelNote:SetText(string.format("Disqualified: %d. Officer invites: %d. Recruits qualify at level 10 after 7 days in the guild.",
            funnelData.disqualified, funnelData.officer))
        chamber.funnelNote:Show()
        y = y + 14 + 14

        local invites, joins = selectedDrive.daily_invites or {}, selectedDrive.daily_joins or {}
        if #invites == 0 then
            chamber.dailyLegend:Hide()
            chamber.dailyChart:Hide()
            chamber.dailyEmpty:ClearAllPoints()
            chamber.dailyEmpty:SetPoint("TOPLEFT", 0, -y)
            chamber.dailyEmpty:SetText("No days recorded for this drive yet.")
            chamber.dailyEmpty:Show()
            y = y + 20
        else
            chamber.dailyLegend:ClearAllPoints()
            chamber.dailyLegend:SetPoint("TOPLEFT", 0, -y)
            chamber.dailyLegend:Show()
            chamber.dailyEmpty:Hide()
            y = y + 14
            chamber.dailyChart:ClearAllPoints()
            chamber.dailyChart:SetPoint("TOPLEFT", 0, -y)
            chamber.dailyChart:Show()
            local maxDaily = 1
            for i = 1, #invites do
                maxDaily = math.max(maxDaily, invites[i] or 0, joins[i] or 0)
            end
            chamber.dailyMaxTick:SetText(tostring(maxDaily))
            local TICK_H, barMaxH = 12, 96
            local colW = width / #invites
            local todayIndex = Recruiting.DriveTodayIndex(selectedDrive, now())
            local labeled = dailyLabelIndices(#invites, 5)
            for i = 1, #invites do
                local col = chamber.dailyChart.cols[i]
                if not col then
                    col = CreateFrame("Frame", nil, chamber.dailyChart)
                    col:EnableMouse(true)
                    local invBar = col:CreateTexture(nil, "ARTWORK")
                    local joinBar = col:CreateTexture(nil, "ARTWORK", nil, 1)
                    local dayLbl = makeFontString(col, FONT_BODY, 10, C.mist2, "CENTER")
                    col.invBar, col.joinBar, col.dayLbl = invBar, joinBar, dayLbl
                    chamber.dailyChart.cols[i] = col
                end
                col:SetSize(colW - 2, barMaxH + 16)
                col:ClearAllPoints()
                col:SetPoint("TOPLEFT", (i - 1) * colW, -TICK_H)
                local invVal, joinVal = invites[i] or 0, joins[i] or 0
                -- a live drive hasn't happened yet past today: show no bar at all for those days, instead of a
                -- zero-height one indistinguishable from "measured, zero invites"
                local isFuture = todayIndex and i > todayIndex
                col.invBar:ClearAllPoints()
                col.joinBar:ClearAllPoints()
                if isFuture then
                    col.invBar:Hide()
                    col.joinBar:Hide()
                else
                    local invH = math.max(1, math.floor(invVal / maxDaily * barMaxH))
                    local joinH = joinVal > 0 and math.max(1, math.floor(joinVal / maxDaily * barMaxH)) or 0
                    col.invBar:SetSize(colW - 4, invH)
                    col.invBar:SetPoint("BOTTOM", col, "BOTTOM", 0, 16)
                    fillColor(col.invBar, C.mist2, "text3")
                    col.invBar:Show()
                    col.joinBar:SetSize(math.max(1, (colW - 4) * 0.5), joinH)
                    col.joinBar:SetPoint("BOTTOM", col, "BOTTOM", 0, 16)
                    fillColor(col.joinBar, C.gold, "accent")
                    col.joinBar:SetShown(joinH > 0)
                end
                col.dayLbl:ClearAllPoints()
                local inset = math.max(0, 21 - colW / 2)
                col.dayLbl:SetPoint("BOTTOM", col, "BOTTOM", i == 1 and inset or (i == #invites and -inset or 0), 0)
                textColor(col.dayLbl, i == todayIndex and C.gold or C.mist2, i == todayIndex and "accentText" or "text2")
                col.dayLbl:SetText(labeled[i]
                    and date("%b %d", (selectedDrive.starts_at or now()) + (i - 1) * 86400) or "")
                showHoverTooltip(col, isFuture and date("%a %b %d (not yet)",
                    (selectedDrive.starts_at or now()) + (i - 1) * 86400)
                    or string.format("%s: %d invited, %d joined",
                        date("%a %b %d", (selectedDrive.starts_at or now()) + (i - 1) * 86400), invVal, joinVal))
                col:Show()
            end
            for i = #invites + 1, #chamber.dailyChart.cols do
                chamber.dailyChart.cols[i]:Hide()
            end
            y = y + TICK_H + barMaxH + 16 + 14
        end
    end

    chamber.lifetimeHeading:ClearAllPoints()
    chamber.lifetimeHeading:SetPoint("TOPLEFT", 0, -y)
    y = y + 20

    local stats = Recruiting.AllTimeStats()
    local tileValues = {
        drives = { text = tostring(stats.drives),
            hover = string.format("%d recruitment drive%s run, all time", stats.drives, stats.drives == 1 and "" or "s") },
        invited = { text = tostring(stats.invited),
            hover = string.format("%d recruits invited, all time", stats.invited) },
        joined = { text = string.format("%d (%d%%)", stats.joined, stats.joinedPct),
            hover = string.format("%d of %d invited joined (%d%%)", stats.joined, stats.invited, stats.joinedPct) },
        qualified = { text = string.format("%d (%d%%)", stats.qualified, stats.qualifiedPct),
            hover = string.format("%d of %d joined stayed to qualify (%d%%)", stats.qualified, stats.joined,
                stats.qualifiedPct) },
        wonCopper = { text = money(stats.wonCopper),
            hover = string.format("%s won across every settled drive", money(stats.wonCopper)) },
    }
    for i, def in ipairs(RECRUITING_STATS) do
        local cell = chamber.tiles[def.key]
        cell:ClearAllPoints()
        cell:SetPoint("TOPLEFT", (i - 1) * chamber.statCellW, -y)
        cell.big:SetText(tileValues[def.key].text)
        cell:Show()
        showHoverTooltip(cell, tileValues[def.key].hover)
    end
    y = y + 34 + 14

    local recruiters = Recruiting.Recruiters()
    chamber.allTimeHeader:SetShown(#recruiters > 0)
    if #recruiters > 0 then
        chamber.allTimeHeader:ClearAllPoints()
        chamber.allTimeHeader:SetPoint("TOPLEFT", 0, -y)
        y = y + 22
    end
    for _, r in ipairs(chamber.allTimeRows) do r:Hide() end
    if #recruiters == 0 then
        chamber.allTimeEmpty:ClearAllPoints()
        chamber.allTimeEmpty:SetPoint("TOPLEFT", 0, -y)
        chamber.allTimeEmpty:SetText("No recruiters yet.")
        chamber.allTimeEmpty:Show()
        y = y + 20
    else
        chamber.allTimeEmpty:Hide()
        local rank, tied
        local maxQualified = 1
        for _, r in ipairs(recruiters) do
            maxQualified = math.max(maxQualified, r.qualified or 0)
        end
        for i, r in ipairs(recruiters) do
            local row = chamber.allTimeRows[i]
            if not row then
                row = createStandingRow(chamber.content, true)
                chamber.allTimeRows[i] = row
            end
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", 0, -y)
            row:SetWidth(width)
            row.bar:SetWidth(barWidth)
            rank, tied = standing(recruiters, i, rank)
            row.rank:SetText((tied and "T" or "") .. tostring(rank))
            textColor(row.rank, C.mist2, "text2")
            textColor(row.name, C.ink, "text")
            row.name:SetText(r.name or "?")
            setBarParts(row.bar, { { value = r.qualified or 0, color = RECRUITING_BAR_QUALIFIED, token = "accent" } },
                barWidth / maxQualified)
            row.qualified:SetText(tostring(r.qualified or 0))
            local wins = r.wins or 0
            row.wins:SetText(tostring(wins))
            row.won:SetText(wins > 0 and money(r.won_copper or 0) or "")
            showHoverTooltip(row, string.format("%s\n%d qualified of %d joined, %d invited", r.name or "?",
                r.qualified or 0, r.joined or 0, r.invited or 0))
            row:Show()
            y = y + 26
        end
    end
    y = y + 14

    chamber.footnote:ClearAllPoints()
    chamber.footnote:SetPoint("TOPLEFT", 0, -y)
    local officerRecruits = Recruiting.OfficerRecruits()
    local freshness = (SideQuestDB.recruitingAt or 0) > 0
        and (" Last synced " .. date("%b %d, %H:%M", SideQuestDB.recruitingAt) .. ".") or ""
    chamber.footnote:SetText("Officers and the Guild Master can't win, so they're left out. "
        .. "Officers invited " .. officerRecruits .. " recruit" .. (officerRecruits == 1 and "" or "s") .. "." .. freshness)
    y = y + 28

    setScrollContentHeight(chamber.scroll, y)
end

--------------------------------------------------------------------------
-- CONSOLE tab (officers/GMs only, gold-edged): sub-views, tabs chrome
--------------------------------------------------------------------------

function UI.BuildConsolePanel(body)
    local panel = CreateFrame("Frame", nil, body)
    panel:SetAllPoints(body)
    panel:Hide()
    UI.panels[OFFICER_TAB] = panel

    panel.subButtons = {}
    panel.tabTop = 30

    panel.subPanels = {}
    UI.BuildConsoleRaidNight(panel)
    UI.BuildConsoleLoot(panel)
    UI.BuildConsoleRoster(panel)
    UI.BuildConsoleRecruits(panel)
    UI.BuildConsolePayouts(panel)
    UI.BuildConsoleBank(panel)
    UI.BuildConsoleAnnounce(panel)
    UI.BuildConsoleSync(panel)
    UI.BuildConsoleDebug(panel)
end

function UI.ShowConsoleSub(name)
    local panel = UI.panels[OFFICER_TAB]
    if not SideQuest.DisplayIsOfficer() then
        UI.ShowTab("You")
        return
    end
    if not panel.subPanels[name] or (name == "Debug" and not SideQuest.DisplayIsGuildMaster()) then
        name = "Roster"
    end
    selectPage(OFFICER_TAB, name)
    for subName, sub in pairs(panel.subPanels) do
        if subName == name then
            sub:Show()
            UI.PlayCrossfade(sub)
        else
            sub:Hide()
        end
    end
    panel.activeSub = name
    if name == "Raid Night" then
        UI.RefreshConsoleRaidNight()
    elseif name == "Loot" then
        UI.RefreshBidRanking()
    elseif name == "Roster" then
        UI.RefreshConsoleRoster()
    elseif name == "Recruits" then
        UI.RefreshConsoleRecruits()
    elseif name == "Payouts" then
        UI.RefreshConsolePayouts()
    elseif name == "Bank" then
        UI.RefreshConsoleBank()
    elseif name == "Announce" then
        UI.RefreshConsoleAnnounce()
    elseif name == "Sync" then
        UI.RefreshConsoleSync()
    elseif name == "Debug" then
        UI.RefreshConsoleDebug()
    end
end

local function makeConsoleSub(panel, key)
    local sub = CreateFrame("Frame", nil, panel)
    -- The chamber's top edge is the line the sub-tabs stand on.
    sub:SetPoint("TOPLEFT", panel, "TOPLEFT", 12, -panel.tabTop)
    sub:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -12, 6)
    sub:Hide()
    panel.subPanels[key] = sub
    return sub
end

-- Raid Night: a recording control (Start/Stop, status, who else can
-- record), the numbered course (Prep, Invite, Start, each boss, Loot, End)
-- tied to the real recording state, roster presence, the standby list and
-- the auto-award log with Undo.

-- "who can record" row text: recording/ready state, or "unknown" if the
-- sender's HELLO predates the officer/recording fields.
local function knownOfficerLine(entry)
    if entry.officer == nil then
        return displayName(entry.character) .. " -- version " .. tostring(entry.version or "?") .. ", unknown"
    elseif entry.recording then
        return displayName(entry.character) .. " -- recording " .. tostring(entry.recording.instance or "a raid")
            .. " since " .. date("%H:%M", entry.recording.since or now())
    else
        return displayName(entry.character) .. " -- ready"
    end
end

function UI.BuildConsoleRaidNight(panel)
    local sub = makeConsoleSub(panel, "Raid Night")
    local chamber = createChamber(sub, "SideQuestRaidNightChamber")
    chamber:SetAllPoints(sub)

    -- Recording control lives above the scroll, like the Roster tab's
    -- Sweep button: the one action that matters most on this view, always
    -- visible. It's the only place that actually starts or stops a
    -- session; the course's Start raid/End raid steps below still award
    -- their EP but never toggle recording.
    local recordBtn = createButton(chamber.inner, "primary", "Start recording", 170, 24)
    recordBtn:SetPoint("TOPLEFT", 14, -12)
    recordBtn:SetScript("OnClick", function()
        UI.OnClickRecordButton()
    end)
    local recordStatusText = makeFontString(chamber.inner, FONT_BODY, 12, C.mist, "LEFT")
    recordStatusText:SetPoint("LEFT", recordBtn, "RIGHT", 10, 0)
    recordStatusText:SetPoint("RIGHT", chamber.inner, "RIGHT", -24, 0)
    if recordStatusText.SetWordWrap then recordStatusText:SetWordWrap(true) end
    chamber.recordBtn, chamber.recordStatusText, chamber.recordConfirmArmed = recordBtn, recordStatusText, false

    local scroll, content = buildScroll(chamber.inner, -50)
    fitListWidth(scroll, content)
    chamber.scroll, chamber.content = scroll, content

    local whoHeading = createSubHeading(content, "Who can record")
    whoHeading:SetPoint("TOPLEFT", 0, 0)
    whoHeading:SetPoint("TOPRIGHT")
    local whoList = CreateFrame("Frame", nil, content)
    whoList:SetPoint("TOPLEFT", whoHeading, "BOTTOMLEFT", 0, -6)
    whoList:SetPoint("TOPRIGHT", whoHeading, "BOTTOMRIGHT", 0, -6)
    chamber.whoHeading, chamber.whoList, chamber.whoRows = whoHeading, whoList, {}

    local courseHeading = createSubHeading(content, "Raid checklist")
    courseHeading:SetPoint("TOPLEFT", whoList, "BOTTOMLEFT", 0, -10)
    courseHeading:SetPoint("TOPRIGHT", whoList, "BOTTOMRIGHT", 0, -10)
    local list = CreateFrame("Frame", nil, content)
    list:SetPoint("TOPLEFT", courseHeading, "BOTTOMLEFT", 0, -6)
    list:SetPoint("TOPRIGHT", courseHeading, "BOTTOMRIGHT", 0, -6)
    chamber.stepRows = {}

    local steps = {
        { key = "prep", label = "Check food, flasks and repairs", button = "Check prep", action = function()
            SideQuest.Prep.RequestCheck({})
            SideQuest.Recorder.MarkPrepDone()
        end },
        { key = "invite", label = "Invite players signed up for the next event", button = "Invite", action = function()
            local evt = SideQuest.Events.Upcoming()[1]
            if not evt then return end
            SideQuest.Events.InviteSigned(evt.id)
            SideQuest.Recorder.MarkInviteDone()
        end },
        { key = "start", label = "Award on-time EP", button = "Start raid", action = function()
            SideQuest.Recorder.StartRaid()
        end },
        { key = "boss", label = "Boss encounters record automatically" },
        { key = "loot", label = "Review drops and bids", button = "Loot Council", action = function()
            UI.ShowConsoleSub("Loot")
        end },
        { key = "end", label = "Award full-night EP", button = "End raid", action = function()
            SideQuest.Recorder.EndRaid()
        end },
    }
    chamber.steps = steps
    list:SetHeight(26 * #steps)

    for i, step in ipairs(steps) do
        local row = CreateFrame("Frame", nil, list)
        row:SetHeight(24)
        row:SetPoint("TOPLEFT", 0, -26 * (i - 1))
        row:SetPoint("TOPRIGHT", 0, -26 * (i - 1))
        -- one number, on a chamfered metal plate tinted per state (never
        -- doubled with the label).
        local numPlate = row:CreateTexture(nil, "BACKGROUND")
        numPlate:SetSize(22, 22)
        numPlate:SetPoint("LEFT", 0, 0)
        numPlate:SetTexture(MEDIA_TEX .. "Plate")
        numPlate:SetTexCoord(0, 0.75, 0, 0.75) -- 48 px of art in a 64 px file
        numPlate:SetVertexColor(C.goldDeep[1], C.goldDeep[2], C.goldDeep[3], 1)
        local num = makeFontString(row, FONT_DISPLAY, 12, C.inkOnGold, "CENTER")
        num:SetPoint("CENTER", numPlate, "CENTER", 0, 0)
        num:SetText(tostring(i))
        local label = makeFontString(row, FONT_BODY, 13, C.ink, "LEFT")
        label:SetPoint("LEFT", numPlate, "RIGHT", 10, 0)
        label:SetPoint("RIGHT", row, "RIGHT", -204, 0)
        label:SetWordWrap(false)
        label:SetText(step.label)
        -- state + time, each its own right-aligned column.
        local timeText = makeFontString(row, FONT_BODY, 11, C.mist2, "RIGHT")
        timeText:SetPoint("RIGHT", 0, 0)
        timeText:SetWidth(70)
        local btn = step.action and createButton(row, "primary", step.button, 110, 22) or nil
        if btn then
            btn:SetPoint("RIGHT", timeText, "LEFT", -8, 0)
            btn:SetScript("OnClick", function()
                if step.action then step.action() end
                UI.RefreshConsoleRaidNight()
            end)
        end
        row.numPlate, row.num, row.label, row.timeText, row.btn = numPlate, num, label, timeText, btn
        chamber.stepRows[i] = row
    end

    local presenceHeading = createSubHeading(content, "Roster presence")
    presenceHeading:SetPoint("TOPLEFT", list, "BOTTOMLEFT", 0, -10)
    presenceHeading:SetWidth(520)
    local presenceText = makeFontString(content, FONT_BODY, 12, C.mist, "LEFT")
    presenceText:SetPoint("TOPLEFT", presenceHeading, "BOTTOMLEFT", 0, -6)
    presenceText:SetWidth(520)
    if presenceText.SetWordWrap then presenceText:SetWordWrap(true) end

    local standbyHeading = createSubHeading(content, "Standby")
    standbyHeading:SetPoint("TOPLEFT", presenceText, "BOTTOMLEFT", 0, -10)
    standbyHeading:SetWidth(520)
    local standbyText = makeFontString(content, FONT_BODY, 12, C.mist, "LEFT")
    standbyText:SetPoint("TOPLEFT", standbyHeading, "BOTTOMLEFT", 0, -6)
    standbyText:SetWidth(520)
    if standbyText.SetWordWrap then standbyText:SetWordWrap(true) end

    local awardHeading = createSubHeading(content, "Auto-award log")
    awardHeading:SetPoint("TOPLEFT", standbyText, "BOTTOMLEFT", 0, -10)
    awardHeading:SetWidth(520)
    local awardList = CreateFrame("Frame", nil, content)
    awardList:SetPoint("TOPLEFT", awardHeading, "BOTTOMLEFT", 0, -6)
    awardList:SetPoint("TOPRIGHT", awardHeading, "BOTTOMRIGHT", 0, -6)
    awardList:SetHeight(18 * 8) -- the newest 8 awards
    chamber.awardRows = {}

    chamber.presenceText, chamber.standbyText, chamber.awardHeading, chamber.awardList =
        presenceText, standbyText, awardHeading, awardList
    panel.raidNightChamber = chamber
end

--- Start/Stop recording click handler: delegates all the conflict/officer/
-- instance logic to Recorder.CanRecord and Recorder.StartRecording, and
-- only tracks the local "has the user clicked once already" latch for the
-- double-record confirm.
function UI.OnClickRecordButton()
    local Recorder = SideQuest.Recorder
    local panel = UI.panels[OFFICER_TAB]
    local chamber = panel and panel.raidNightChamber
    if not chamber then
        return
    end
    if Recorder.current then
        Recorder.StopRecording()
        chamber.recordConfirmArmed = false
        UI.RefreshConsoleRaidNight()
        return
    end
    local ok = Recorder.CanRecord()
    if not ok then
        return
    end
    local name, _, difficultyID, _, _, _, _, instanceID, groupSize = GetInstanceInfo()
    local session, other = Recorder.StartRecording(name, instanceID, difficultyID, groupSize, chamber.recordConfirmArmed)
    chamber.recordConfirmArmed = (session == nil and other ~= nil)
    UI.RefreshConsoleRaidNight()
end

function UI.RefreshConsoleRaidNight()
    local panel = UI.panels[OFFICER_TAB]
    if not panel or not panel.raidNightChamber then
        return
    end
    local chamber = panel.raidNightChamber
    local Recorder = SideQuest.Recorder

    -- Recording control: status line + Start/Stop button, the only place
    -- that actually starts or stops a session.
    local canRecord, cantReason = Recorder.CanRecord()
    local instanceID = nil
    if IsInInstance and IsInInstance() then
        local _, instanceType = IsInInstance()
        if instanceType == "raid" then
            instanceID = select(8, GetInstanceInfo())
        end
    end
    if Recorder.current then
        chamber.recordConfirmArmed = false
        local raidCount = 0
        for _, status in pairs(Recorder.present) do
            if status == "raid" then raidCount = raidCount + 1 end
        end
        chamber.recordBtn:SetText("Stop recording")
        chamber.recordBtn:SetEnabled(true)
        local bosses = Recorder.EncounterCountThisSession()
        setStateText(chamber.recordStatusText, string.format("Recording %s since %s -- %d %s, %d %s",
            tostring(Recorder.current.instance_name or "raid"), date("%H:%M", Recorder.current.started_at or now()),
            bosses, bosses == 1 and "boss" or "bosses", raidCount, raidCount == 1 and "player" or "players"))
    else
        local other = Recorder.OtherRecorder(instanceID)
        if other then
            chamber.recordBtn:SetText(chamber.recordConfirmArmed and "Start anyway?"
                or (displayName(other.character) .. " is already recording"))
            chamber.recordBtn:SetEnabled(canRecord, cantReason)
            setStateText(chamber.recordStatusText, displayName(other.character) .. " is recording this raid.")
        else
            chamber.recordConfirmArmed = false
            chamber.recordBtn:SetText("Start recording")
            chamber.recordBtn:SetEnabled(canRecord, cantReason)
            setStateText(chamber.recordStatusText, canRecord and "Not recording." or cantReason, not canRecord)
        end
    end

    -- Who can record: self, plus officers heard from recently who can.
    local whoLines = {}
    if Recorder.current then
        table.insert(whoLines, "You -- recording " .. tostring(Recorder.current.instance_name or "a raid")
            .. " since " .. date("%H:%M", Recorder.current.started_at or now()))
    elseif canRecord then
        table.insert(whoLines, "You -- ready")
    else
        table.insert(whoLines, "You -- " .. cantReason)
    end
    for _, entry in ipairs(SideQuest.Prep.KnownOfficers(600)) do
        table.insert(whoLines, knownOfficerLine(entry))
    end
    for _, r in ipairs(chamber.whoRows) do r:Hide() end
    for i, line in ipairs(whoLines) do
        local row = chamber.whoRows[i]
        if not row then
            row = CreateFrame("Frame", nil, chamber.whoList)
            row:SetSize(500, 18)
            row.text = makeFontString(row, FONT_BODY, 11, C.ink, "LEFT")
            row.text:SetPoint("LEFT")
            chamber.whoRows[i] = row
        end
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 0, -18 * (i - 1))
        row.text:SetText(line)
        row:Show()
    end
    chamber.whoList:SetHeight(18 * #whoLines)

    -- course steps: Prep/Invite/Start raid/End raid read from the real
    -- recording state. Loot Council stays accessible for every drop.
    local recording = Recorder.current ~= nil
    chamber.steps[1].doneAt = Recorder.prepDoneAt
    chamber.steps[2].doneAt = Recorder.inviteDoneAt
    chamber.steps[3].doneAt = Recorder.started and Recorder.startedAt or nil
    chamber.steps[6].doneAt = Recorder.ended and Recorder.endedAt or nil

    -- the first not-yet-done step after at least one done step is "current" (mid-course)
    local sawDone, current = false, nil
    for i, step in ipairs(chamber.steps) do
        if step.doneAt then
            sawDone = true
        elseif sawDone and not current then
            current = i
        end
    end
    for i, step in ipairs(chamber.steps) do
        local row = chamber.stepRows[i]
        if step.doneAt then
            row.timeText:SetText(date("%H:%M", step.doneAt))
            textColor(row.label, C.mist2, "text2")
            row.numPlate:SetVertexColor(C.stone[1], C.stone[2], C.stone[3], 1)
            row.num:Hide() -- the seal stands in for the number once a step is done
            if row.btn then
                row.btn:SetText("Done")
                row.btn:Disable()
            end
            if not row.seal then
                -- the one authored moment: a wax seal bearing the crest
                -- stamps onto the plate the first time this step is seen
                -- done; it is never replayed on later refreshes, and the
                -- seal itself (not an animation) is what persists.
                row.seal = UI.StampWaxSeal(row, "CENTER", row.numPlate, "CENTER", 0, 0, true)
            end
        elseif i == current then
            row.timeText:SetText("In progress")
            textColor(row.label, C.gold, "accentText")
            row.numPlate:SetVertexColor(C.gold[1], C.gold[2], C.gold[3], 1)
            row.num:Show()
        else
            row.timeText:SetText("")
            textColor(row.label, C.ink, "text")
            row.numPlate:SetVertexColor(C.goldDeep[1], C.goldDeep[2], C.goldDeep[3], 1)
            row.num:Show()
        end
        if row.btn and not step.doneAt then
            row.btn:SetText(step.button)
            if step.key == "start" or step.key == "end" then
                row.btn:SetEnabled(recording, "Start recording first")
            elseif step.key == "invite" then
                row.btn:SetEnabled(SideQuest.Events.Upcoming()[1] ~= nil, "No upcoming event")
            else
                row.btn:Enable()
            end
        end
        if step.key == "boss" then
            row.timeText:SetText(Recorder.EncounterCountThisSession() .. " recorded")
        end
    end

    -- roster presence (who the recorder currently counts as raid/standby)
    local present = SideQuest.Recorder.present or {}
    local raidNames, standbyFromPresent = {}, {}
    for char, status in pairs(present) do
        if status == "standby" then
            table.insert(standbyFromPresent, displayName(char))
        else
            table.insert(raidNames, displayName(char))
        end
    end
    table.sort(raidNames)
    chamber.presenceText:SetText(#raidNames > 0 and (#raidNames .. " in raid: " .. table.concat(raidNames, ", "))
        or "No one marked present yet -- recording starts this automatically.")

    -- a standby player is usually in both lists (the standby roster and the recorder's presence), so list each once
    local standbyNames, seen = {}, {}
    local function addStandby(name)
        if not seen[name] then
            seen[name] = true
            table.insert(standbyNames, name)
        end
    end
    for _, char in ipairs(SideQuestDB.standby or {}) do
        addStandby(displayName(char))
    end
    for _, n in ipairs(standbyFromPresent) do
        addStandby(n)
    end
    if #standbyNames > 0 then
        chamber.standbyText:SetText(table.concat(standbyNames, ", "))
    else
        setStateText(chamber.standbyText, "No one on standby.", true)
    end

    -- auto-award log with Undo (most recent first)
    local awards = SideQuestDB.pending.awards or {}
    for _, r in ipairs(chamber.awardRows) do r:Hide() end
    if #awards == 0 then
        if not chamber.awardEmptyText then
            chamber.awardEmptyText = makeFontString(chamber.awardList, FONT_BODY, 11, C.mist2, "LEFT")
        end
        setStateText(chamber.awardEmptyText, "No awards recorded yet tonight.", true)
    elseif chamber.awardEmptyText then
        chamber.awardEmptyText:SetText("")
    end
    local shown = math.min(#awards, 8)
    for i = 1, shown do
        local award = awards[#awards - i + 1]
        local row = chamber.awardRows[i]
        if not row then
            row = CreateFrame("Frame", nil, chamber.awardList)
            row:SetSize(500, 18)
            row.text = makeFontString(row, FONT_BODY, 11, C.ink, "LEFT")
            row.text:SetPoint("LEFT")
            row.undoBtn = createButton(row, "quiet", "Undo", 50, 16)
            row.undoBtn:SetPoint("RIGHT")
            chamber.awardRows[i] = row
        end
        row:SetPoint("TOPLEFT", 0, -18 * (i - 1))
        local voided = award.voided
        row.text:SetTextColor(voided and C.mist2[1] or C.ink[1], voided and C.mist2[2] or C.ink[2], voided and C.mist2[3] or C.ink[3], 1)
        row.text:SetText(string.format("%s%s %s %+d (%s)%s", voided and "[voided] " or "", displayName(award.character or ""),
            award.kind == "ep" and "EP" or "GP", award.amount or 0, award.reason or "", award.note and (" -- " .. award.note) or ""))
        row.undoBtn:SetShown(not voided)
        row.undoBtn:SetScript("OnClick", function()
            SideQuest.Recorder.Undo(award.id)
            UI.RefreshConsoleRaidNight()
        end)
        row:Show()
    end
    chamber.awardHeading.label:SetText(trackedCaps("Auto-award log (" .. #awards .. ")"))
    -- Who can record, checklist, presence and standby above the award log.
    setScrollContentHeight(chamber.scroll, 330 + 18 * #whoLines + 18 * shown)
end

-- Council award: officers pick the winner, item, its kind (contract:
-- chase, legendary = legendary/special/rare, tier = crafted tier) and a
-- required one-line reason, independent of the ranked bid table above
-- (council items are never auto-ranked -- Loot.GroupFor drops them).
local COUNCIL_KINDS = { { "chase", "Chase" }, { "legendary", "Legendary" }, { "tier", "Tier" } }
local COUNCIL_TIER_SLOTS = {
    { "INVTYPE_HEAD", "Head" }, { "INVTYPE_SHOULDER", "Shoulder" }, { "INVTYPE_CHEST", "Chest" },
    { "INVTYPE_HAND", "Hands" }, { "INVTYPE_LEGS", "Legs" },
}

--- Recompute the council-award form's GP preview and the Award button's
-- enabled state from whatever is currently typed/selected. Called after
-- every edit so Award stays disabled until item, winner, kind (and slot,
-- for tier) and a 1-200 char reason are all present.
local function refreshCouncilAward(chamber)
    for _, kind in ipairs(COUNCIL_KINDS) do
        chamber.councilKindButtons[kind[1]]:SetSelected(chamber.councilKind == kind[1])
    end
    local showSlots = chamber.councilKind == "tier"
    for _, slot in ipairs(COUNCIL_TIER_SLOTS) do
        local btn = chamber.councilSlotButtons[slot[1]]
        btn:SetShown(showSlots)
        btn:SetSelected(showSlots and chamber.councilSlot == slot[1])
    end

    local itemId = parseItemInput(chamber.councilItemBox)
    local info = itemId and resolveItemInfo(tostring(itemId)) or nil
    local reason = chamber.councilReasonBox:GetText():gsub("^%s+", ""):gsub("%s+$", "")
    local winner = chamber.councilWinnerBox:GetText():gsub("^%s+", ""):gsub("%s+$", "")

    local gp
    if info and chamber.councilKind then
        if chamber.councilKind == "chase" and info.gp then
            gp = SideQuest.Rules.ComputeGP(info.equipLoc, "council", { isChase = true })
        elseif chamber.councilKind == "legendary" then
            gp = SideQuest.Rules.ComputeGP(info.equipLoc, "council", { isLegendary = true })
        elseif chamber.councilKind == "tier" and chamber.councilSlot then
            gp = SideQuest.Rules.ComputeGP(info.equipLoc, "council",
                { isTierToken = true, tierSlotInvType = chamber.councilSlot })
        end
    end
    chamber.councilGpText:SetText(gp and ("GP " .. gp) or "")

    local bid = SideQuest.Loot.activeBid
    local valid = SideQuest.Loot.CanManage() and gp ~= nil
        and (not bid or (bid.owner == SideQuest.NormalizeUnit("player") and itemId == parseItemId(bid.itemLink)))
        and itemId ~= nil and itemId > 0 and winner ~= "" and chamber.councilKind ~= nil
        and (chamber.councilKind ~= "tier" or chamber.councilSlot ~= nil)
        and reason ~= "" and #reason <= 200
    chamber.councilAwardBtn:SetEnabled(valid,
        "Pick the item, winner, kind (and slot for tier), and write a one-line reason.")
    chamber.councilValid = valid
end

-- The board and the manual award form share a chamber, but votes never
-- write to the ledger. Only the officer awarding the drop does that.
function UI.BuildConsoleLoot(panel)
    local sub = makeConsoleSub(panel, "Loot")
    local chamber = createChamber(sub, "SideQuestConsoleLootChamber")
    chamber:SetAllPoints(sub)
    local form = CreateFrame("Frame", nil, chamber.inner)
    form:SetAllPoints(chamber.inner)
    chamber.form = form
    local councilHeading = createSubHeading(form, "Council award")
    councilHeading:SetPoint("BOTTOMLEFT", 14, 116)
    councilHeading:SetWidth(550)

    local councilItemBox = CreateFrame("EditBox", nil, form, "InputBoxTemplate")
    councilItemBox:SetSize(150, 20)
    councilItemBox:SetPoint("TOPLEFT", councilHeading, "BOTTOMLEFT", 0, -8)
    councilItemBox:SetAutoFocus(false)
    skinEditBox(councilItemBox, "Item name, link or ID")
    acceptItemLinks(councilItemBox)

    local councilWinnerBox = CreateFrame("EditBox", nil, form, "InputBoxTemplate")
    councilWinnerBox:SetSize(140, 20)
    councilWinnerBox:SetPoint("LEFT", councilItemBox, "RIGHT", 8, 0)
    councilWinnerBox:SetAutoFocus(false)
    councilWinnerBox:SetMaxLetters(64)
    skinEditBox(councilWinnerBox, "Winner's character name")

    local councilKindButtons = {}
    local prevKindBtn
    for _, kind in ipairs(COUNCIL_KINDS) do
        local btn = createButton(form, "quiet", kind[2], 70, 20)
        if prevKindBtn then
            btn:SetPoint("LEFT", prevKindBtn, "RIGHT", 4, 0)
        else
            btn:SetPoint("LEFT", councilWinnerBox, "RIGHT", 8, 0)
        end
        councilKindButtons[kind[1]] = btn
        prevKindBtn = btn
    end

    local councilSlotButtons = {}
    local prevSlotBtn
    for _, slot in ipairs(COUNCIL_TIER_SLOTS) do
        local btn = createButton(form, "quiet", slot[2], 62, 18)
        if prevSlotBtn then
            btn:SetPoint("LEFT", prevSlotBtn, "RIGHT", 4, 0)
        else
            btn:SetPoint("TOPLEFT", councilItemBox, "BOTTOMLEFT", 0, -8)
        end
        councilSlotButtons[slot[1]] = btn
        prevSlotBtn = btn
    end

    local councilReasonBox = CreateFrame("EditBox", nil, form, "InputBoxTemplate")
    councilReasonBox:SetSize(280, 20)
    councilReasonBox:SetPoint("TOPLEFT", councilItemBox, "BOTTOMLEFT", 0, -36)
    councilReasonBox:SetAutoFocus(false)
    councilReasonBox:SetMaxLetters(200)
    skinEditBox(councilReasonBox, "Reason (required, posted to #loot-log)")

    local councilGpText = makeFontString(form, FONT_BODY, 12, C.gold, "LEFT")
    councilGpText:SetWidth(66)
    councilGpText:SetPoint("LEFT", councilReasonBox, "RIGHT", 10, 0)

    local councilAwardBtn = createButton(form, "primary", "Award by council", 150, 22)
    councilAwardBtn:SetPoint("LEFT", councilGpText, "RIGHT", 10, 0)

    chamber.councilItemBox, chamber.councilWinnerBox, chamber.councilReasonBox = councilItemBox, councilWinnerBox, councilReasonBox
    chamber.councilGpText, chamber.councilAwardBtn = councilGpText, councilAwardBtn
    chamber.councilKindButtons, chamber.councilSlotButtons = councilKindButtons, councilSlotButtons

    local function onCouncilEdit() refreshCouncilAward(chamber) end
    councilItemBox:HookScript("OnTextChanged", onCouncilEdit)
    councilWinnerBox:HookScript("OnTextChanged", onCouncilEdit)
    councilReasonBox:HookScript("OnTextChanged", onCouncilEdit)
    for _, kind in ipairs(COUNCIL_KINDS) do
        councilKindButtons[kind[1]]:SetScript("OnClick", function()
            chamber.councilKind = kind[1]
            if kind[1] ~= "tier" then
                chamber.councilSlot = nil
            end
            refreshCouncilAward(chamber)
        end)
    end
    for _, slot in ipairs(COUNCIL_TIER_SLOTS) do
        councilSlotButtons[slot[1]]:SetScript("OnClick", function()
            chamber.councilSlot = slot[1]
            refreshCouncilAward(chamber)
        end)
    end
    councilAwardBtn:SetScript("OnClick", function()
        refreshCouncilAward(chamber)
        if not chamber.councilValid or chamber.bid ~= SideQuest.Loot.activeBid then
            return
        end
        local itemId = parseItemInput(councilItemBox)
        local info = resolveItemInfo(tostring(itemId))
        local trimmedWinner = councilWinnerBox:GetText():gsub("^%s+", ""):gsub("%s+$", "")
        local winner = SideQuest.NormalizeName(trimmedWinner)
        local reason = councilReasonBox:GetText():gsub("^%s+", ""):gsub("%s+$", "")
        local gpOpts = { councilKind = chamber.councilKind, councilReason = reason }
        if chamber.councilKind == "chase" then
            gpOpts.isChase = true
        elseif chamber.councilKind == "legendary" then
            gpOpts.isLegendary = true
        elseif chamber.councilKind == "tier" then
            gpOpts.isTierToken = true
            gpOpts.tierSlotInvType = chamber.councilSlot
        end
        local sessionId = chamber.bid and chamber.bid.sessionId
        if not chamber.bid and SideQuest.Recorder.current then sessionId = SideQuest.Recorder.current.id end
        local lootId = SideQuest.Loot.AwardLoot(
            { item_id = itemId, item_name = info.name, quality = info.quality, inv_type = info.equipLoc },
            winner, "council", sessionId, chamber.bid and chamber.bid.encounterRowId, gpOpts)
        if lootId then
            councilItemBox:SetText("")
            councilWinnerBox:SetText("")
            councilReasonBox:SetText("")
            chamber.councilKind = nil
            chamber.councilSlot = nil
            refreshCouncilAward(chamber)
            if chamber.bid then SideQuest.Loot.CloseBid() end
        end
    end)

    panel.lootChamber = chamber
    UI.BuildLootBoard(chamber, acceptItemLinks, parseItemInput, submitOnEnter)
    refreshCouncilAward(chamber)
end

function UI.RefreshBidRanking()
    local panel = UI.panels and UI.panels[OFFICER_TAB]
    if not panel or not panel.lootChamber then return end
    UI.RefreshLootBoard(panel.lootChamber, SideQuest.Loot.activeBid)
    refreshCouncilAward(panel.lootChamber)
end

SideQuest.On("SQ_BID_OPENED", function(bid)
    SideQuest.WhenOutOfCombat(function()
        if SideQuest.Loot.activeBid ~= bid or not SideQuest.DisplayIsOfficer() then return end
        UI.Show()
        if UI.panels and UI.panels[OFFICER_TAB] then
            UI.ShowConsoleSub("Loot")
        end
    end)
end)

SideQuest.On("SQ_BID_CHANGED", function()
    local panel = UI.panels and UI.panels[OFFICER_TAB]
    if panel and panel.activeSub == "Loot" and UI.activeTab == OFFICER_TAB then
        UI.RefreshBidRanking()
    end
end)

-- Roster management sub-view: inactivity, rank suggestions, notes, main/alt
function UI.BuildConsoleRoster(panel)
    local sub = makeConsoleSub(panel, "Roster")
    local chamber = createChamber(sub, "SideQuestConsoleRosterChamber")
    chamber:SetAllPoints(sub)

    local sweepBtn = createButton(chamber.inner, "primary", "Read roster now", 160, 22)
    sweepBtn:SetPoint("TOPLEFT", 14, -30)
    sweepBtn:SetScript("OnClick", function()
        SideQuest.Roster.Sweep()
        UI.RefreshConsoleRoster()
    end)

    local sweepHint = makeFontString(chamber.inner, FONT_BODY_ITALIC, 10, C.mist2, "LEFT")
    sweepHint:SetPoint("TOPLEFT", sweepBtn, "BOTTOMLEFT", 0, -4)
    sweepHint:SetText("Reads the guild roster now and sends it with the next sync. Removes no one.")

    local scroll, content = buildScroll(chamber.inner, -78)
    chamber.scroll, chamber.content, chamber.rows = scroll, content, {}
    chamber.sweepBtn, chamber.sweepHint = sweepBtn, sweepHint
    panel.rosterChamber = chamber
end

function UI.RefreshConsoleRoster()
    local panel = UI.panels[OFFICER_TAB]
    if not panel or not panel.rosterChamber then
        return
    end
    local chamber = panel.rosterChamber
    local inactive = SideQuestDB.officerData.inactive or {}
    local unseen = SideQuestDB.officerData.unseen or {}
    for _, r in ipairs(chamber.rows) do
        r:Hide()
    end
    if not SideQuest.Roster.IsAvailable() then
        if not chamber.emptyText then
            chamber.emptyText = makeFontString(chamber.content, FONT_BODY, 12, C.mist2, "LEFT")
            chamber.emptyText:SetPoint("TOPLEFT")
        end
        setStateText(chamber.emptyText, "Guild roster API unavailable here; use the site's roster page instead.", true)
        return
    elseif chamber.emptyText then
        chamber.emptyText:SetText("")
    end
    local y = 0
    if not chamber.inactiveHeading then
        chamber.inactiveHeading = createSubHeading(chamber.content, "Inactive members")
        chamber.inactiveHeading:SetWidth(520)
    end
    chamber.inactiveHeading:ClearAllPoints()
    chamber.inactiveHeading:SetPoint("TOPLEFT", 0, -y)
    chamber.inactiveHeading.label:SetText(trackedCaps("Inactive members (" .. #inactive .. ")"))
    y = y + 20
    if #inactive == 0 then
        if not chamber.inactiveEmpty then
            chamber.inactiveEmpty = makeFontString(chamber.content, FONT_BODY, 11, C.mist2, "LEFT")
        end
        chamber.inactiveEmpty:ClearAllPoints()
        chamber.inactiveEmpty:SetPoint("TOPLEFT", 0, -y)
        setStateText(chamber.inactiveEmpty, "No one has been away more than 14 days.", true)
        y = y + 20
    elseif chamber.inactiveEmpty then
        chamber.inactiveEmpty:SetText("")
    end
    for i, m in ipairs(inactive) do
        local row = chamber.rows[i]
        if not row then
            row = CreateFrame("Frame", nil, chamber.content)
            row:SetSize(500, 20)
            row.text = makeFontString(row, FONT_BODY, 12, C.ink, "LEFT")
            row.text:SetPoint("LEFT")
            row.rankBtn = createButton(row, "quiet", "Suggest: demote", 130, 18)
            row.rankBtn:SetPoint("RIGHT")
            chamber.rows[i] = row
        end
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 0, -y)
        local levelPart = m.level and (" -- level " .. tostring(m.level)) or ""
        local lastSeenPart = m.last_seen_at
            and (" -- last seen " .. date("%Y-%m-%d", m.last_seen_at))
            or " -- no login on record"
        local lastRaidPart = m.last_raid_at and (", last raid " .. date("%Y-%m-%d", m.last_raid_at)) or ""
        row.text:SetText(m.name .. levelPart .. lastSeenPart .. lastRaidPart)
        row.rankBtn:SetScript("OnClick", function()
            SideQuest.Recruits.AddNote(m.name, "Rank suggestion: demote for inactivity")
        end)
        row:Show()
        y = y + 22
    end
    if not chamber.unseenText then
        chamber.unseenText = makeFontString(chamber.content, FONT_BODY, 11, C.mist2, "LEFT")
    end
    chamber.unseenText:ClearAllPoints()
    chamber.unseenText:SetPoint("TOPLEFT", 0, -y)
    if #unseen == 1 then
        chamber.unseenText:SetText("1 member has no login on record yet.")
        y = y + 20
    elseif #unseen > 1 then
        chamber.unseenText:SetText(#unseen .. " members have no login on record yet.")
        y = y + 20
    else
        chamber.unseenText:SetText("")
    end
    setScrollContentHeight(chamber.scroll, y)
end

-- Recruits sub-view: applicants/trials, checklist, votes, and an add-recruit
-- form. Recruits are officer-only data, shared with other officers over
-- OFFICER and with the site's Officers page via the next export.
local RECRUIT_STATUSES = { "applicant", "trial", "accepted", "declined" }

local function nextRecruitStatus(status)
    for i, s in ipairs(RECRUIT_STATUSES) do
        if s == status then
            return RECRUIT_STATUSES[(i % #RECRUIT_STATUSES) + 1]
        end
    end
    return RECRUIT_STATUSES[1]
end

-- Prefill the add-recruit name/class from the current target, if it's a
-- player not already on the guild roster. UnitExists/UnitIsPlayer/UnitName/
-- UnitClass can all read as secret on Forever, so every value runs through
-- SQ.Unsecret before use.
local function targetRecruitPrefill()
    if not (UnitExists and SideQuest.Unsecret(UnitExists("target"))) then
        return nil
    end
    if not (UnitIsPlayer and SideQuest.Unsecret(UnitIsPlayer("target"))) then
        return nil
    end
    local character = SideQuest.NormalizeUnit("target")
    if not character then
        return nil
    end
    for _, m in ipairs((SideQuestDB.roster and SideQuestDB.roster.members) or {}) do
        if m.character == character then
            return nil -- already in the guild
        end
    end
    local class = UnitClass and SideQuest.Unsecret(select(2, UnitClass("target")))
    return character, class
end

function UI.BuildConsoleRecruits(panel)
    local sub = makeConsoleSub(panel, "Recruits")
    local chamber = createChamber(sub, "SideQuestConsoleRecruitsChamber")
    chamber:SetAllPoints(sub)

    local introLine1 = makeFontString(chamber.inner, FONT_BODY, 11, C.mist, "LEFT")
    introLine1:SetPoint("TOPLEFT", 14, -10)
    introLine1:SetText("Track applicants and trials: tick the checklist and vote on each.")
    local introLine2 = makeFontString(chamber.inner, FONT_BODY, 11, C.mist, "LEFT")
    introLine2:SetPoint("TOPLEFT", introLine1, "BOTTOMLEFT", 0, -2)
    introLine2:SetText("Shared with every officer, and with the site's Officers page.")

    local addHeading = createSubHeading(chamber.inner, "Add recruit")
    addHeading:SetPoint("TOPLEFT", introLine2, "BOTTOMLEFT", 0, -10)
    addHeading:SetWidth(540)

    local nameBox = CreateFrame("EditBox", nil, chamber.inner, "InputBoxTemplate")
    nameBox:SetSize(150, 20)
    nameBox:SetPoint("TOPLEFT", addHeading, "BOTTOMLEFT", 0, -8)
    nameBox:SetAutoFocus(false)
    nameBox:SetMaxLetters(64)
    skinEditBox(nameBox, "Character name")
    nameBox:SetScript("OnTextChanged", function(_, userInput)
        if userInput then
            chamber.nameEdited = true
        end
    end)

    local noteBox = CreateFrame("EditBox", nil, chamber.inner, "InputBoxTemplate")
    noteBox:SetSize(250, 20)
    noteBox:SetPoint("LEFT", nameBox, "RIGHT", 8, 0)
    noteBox:SetAutoFocus(false)
    noteBox:SetMaxLetters(500)
    skinEditBox(noteBox, "Note (optional)")

    local addBtn = createButton(chamber.inner, "primary", "Add", 76, 20)
    addBtn:SetPoint("LEFT", noteBox, "RIGHT", 8, 0)
    addBtn:SetScript("OnClick", function()
        local raw = nameBox:GetText()
        local class = nil
        if chamber.prefillCharacter and raw and SideQuest.NormalizeName(raw) == chamber.prefillCharacter then
            class = chamber.prefillClass
        end
        local recruit, err = SideQuest.Recruits.AddCandidate(raw, class, noteBox:GetText())
        if recruit then
            nameBox:SetText("")
            noteBox:SetText("")
            chamber.nameEdited = false
            UI.RefreshConsoleRecruits()
        elseif err then
            SideQuest.Print(err)
        end
    end)

    chamber.nameBox, chamber.noteBox, chamber.addBtn = nameBox, noteBox, addBtn

    local scroll, content = buildScroll(chamber.inner, -96)
    chamber.scroll, chamber.content, chamber.rows = scroll, content, {}
    panel.recruitsChamber = chamber
end

function UI.RefreshConsoleRecruits()
    local panel = UI.panels[OFFICER_TAB]
    if not panel or not panel.recruitsChamber then
        return
    end
    local chamber = panel.recruitsChamber
    local isOfficer = SideQuest.DisplayIsOfficer()
    chamber.addBtn:SetEnabled(isOfficer, "Only officers can add recruits.")

    if not chamber.nameEdited and chamber.nameBox:GetText() == "" then
        local character, class = targetRecruitPrefill()
        chamber.prefillCharacter, chamber.prefillClass = character, class
        if character then
            chamber.nameBox:SetText(character)
        end
    end

    local recruits = SideQuest.Recruits.List()
    for _, r in ipairs(chamber.rows) do
        r:Hide()
    end
    if #recruits == 0 then
        if not chamber.emptyText then
            chamber.emptyText = makeFontString(chamber.content, FONT_BODY, 12, C.mist2, "LEFT")
            chamber.emptyText:SetPoint("TOPLEFT")
        end
        setStateText(chamber.emptyText, "No recruits yet. Add one above, or on the site's Officers page.", true)
        return
    elseif chamber.emptyText then
        chamber.emptyText:SetText("")
    end
    local CHECK_DEFS = {
        { key = "gear_check", label = "Gear" }, { key = "first_raid", label = "First raid" },
        { key = "vouched", label = "Vouched" }, { key = "talked", label = "Talked" },
    }
    for i, r in ipairs(recruits) do
        local row = chamber.rows[i]
        if not row then
            row = CreateFrame("Frame", nil, chamber.content)
            row:SetSize(560, 54)
            row.nameRow = createNameRow(row, 13)
            row.nameRow:SetPoint("TOPLEFT")
            row.statusBtn = createButton(row, "quiet", "", 84, 18)
            -- votes sit in the recruit's own row, next to their status --
            -- never pinned to the row's far edge, well clear of the name.
            row.yesBtn = createButton(row, "quiet", "Yes", 44, 18)
            row.noBtn = createButton(row, "quiet", "No", 44, 18)
            row.checks = {}
            for ci, def in ipairs(CHECK_DEFS) do
                -- an empty box until done, then the box with its check: the
                -- state reads by shape, never by colour alone
                local box = row:CreateTexture(nil, "ARTWORK")
                box:SetSize(14, 14)
                box:SetPoint("TOPLEFT", row.nameRow, "BOTTOMLEFT", (ci - 1) * 96, -6)
                box:SetAtlas("checkbox-minimal")
                local tick = row:CreateTexture(nil, "OVERLAY")
                tick:SetSize(14, 14)
                tick:SetPoint("CENTER", box, "CENTER")
                tick:SetAtlas("checkmark-minimal")
                local label = makeFontString(row, FONT_BODY, 11, C.mist2, "LEFT")
                label:SetPoint("LEFT", box, "RIGHT", 5, 0)
                label:SetText(def.label)
                row.checks[def.key] = { tick = tick, label = label }
            end
            row.votesText = makeFontString(row, FONT_BODY, 11, C.mist2, "LEFT")
            row.votesText:SetPoint("TOPLEFT", row.nameRow, "BOTTOMLEFT", 0, -28)
            chamber.rows[i] = row
        end
        row:SetPoint("TOPLEFT", 0, -58 * (i - 1))
        setNameRow(row.nameRow, r.character, r.class)
        row.statusBtn:ClearAllPoints()
        row.statusBtn:SetPoint("LEFT", row.nameRow, "RIGHT", 10, 0)
        row.statusBtn:SetText("(" .. (r.status or "applicant") .. ")")
        row.statusBtn:SetEnabled(isOfficer, "Only officers can change a recruit's status.")
        row.statusBtn:SetScript("OnClick", function()
            SideQuest.Recruits.SetStatus(r.id, nextRecruitStatus(r.status or "applicant"))
            UI.RefreshConsoleRecruits()
        end)
        row.yesBtn:ClearAllPoints()
        row.yesBtn:SetPoint("LEFT", row.statusBtn, "RIGHT", 14, 0)
        row.noBtn:ClearAllPoints()
        row.noBtn:SetPoint("LEFT", row.yesBtn, "RIGHT", 6, 0)
        for key, ui in pairs(row.checks) do
            local checked = r.checklist and r.checklist[key]
            ui.tick:SetShown(checked and true or false)
            local col = checked and C.ink or C.mist2
            ui.label:SetTextColor(col[1], col[2], col[3], 1)
        end
        local votes = {}
        for _, v in ipairs(r.votes or {}) do
            table.insert(votes, displayName(v.officer) .. ": " .. v.vote)
        end
        row.votesText:SetText(#votes > 0 and ("Votes: " .. table.concat(votes, ", ")) or "No votes yet.")
        row.yesBtn:SetScript("OnClick", function()
            SideQuest.Recruits.Vote(r.id, "yes")
            UI.RefreshConsoleRecruits()
        end)
        row.noBtn:SetScript("OnClick", function()
            SideQuest.Recruits.Vote(r.id, "no")
            UI.RefreshConsoleRecruits()
        end)
        row:Show()
    end
    setScrollContentHeight(chamber.scroll, 58 * #recruits)
end

-- Payouts sub-view: each settled drive's winner(s) and their 10g prize (contract GameImportRecruitPayout), each
-- mailed in one click while standing at an open mailbox. A row disappears once mailed (Payouts.List() already
-- excludes anything this client has paid).
function UI.BuildConsolePayouts(panel)
    local sub = makeConsoleSub(panel, "Payouts")
    local chamber = createChamber(sub, "SideQuestConsolePayoutsChamber")
    chamber:SetAllPoints(sub)

    local introLine = makeFontString(chamber.inner, FONT_BODY, 11, C.mist, "LEFT")
    introLine:SetPoint("TOPLEFT", 14, -10)
    introLine:SetWidth(540)
    introLine:SetWordWrap(true)
    introLine:SetText("Recruitment drive winners, settled a week after each drive ends. Stand at a mailbox, then "
        .. "click Mail to send the prize; nothing sends until then.")
    chamber.introLine = introLine

    local scroll, content = buildScroll(chamber.inner, -46)
    chamber.scroll, chamber.content, chamber.rows = scroll, content, {}
    panel.payoutsChamber = chamber
end

function UI.RefreshConsolePayouts()
    local panel = UI.panels[OFFICER_TAB]
    if not panel or not panel.payoutsChamber then
        return
    end
    local chamber = panel.payoutsChamber
    local rows = SideQuest.Payouts.List()
    for _, r in ipairs(chamber.rows) do
        r:Hide()
    end
    if #rows == 0 then
        if not chamber.emptyText then
            chamber.emptyText = makeFontString(chamber.content, FONT_BODY, 12, C.mist2, "LEFT")
            chamber.emptyText:SetPoint("TOPLEFT")
        end
        setStateText(chamber.emptyText, "No recruitment payouts owed right now.", true)
        setScrollContentHeight(chamber.scroll, 0)
        return
    elseif chamber.emptyText then
        chamber.emptyText:SetText("")
    end
    local isOfficer = SideQuest.DisplayIsOfficer()
    for i, row in ipairs(rows) do
        local r = chamber.rows[i]
        if not r then
            r = CreateFrame("Frame", nil, chamber.content)
            r:SetSize(560, 40)
            r.titleText = makeFontString(r, FONT_BODY, 13, C.ink, "LEFT")
            r.titleText:SetPoint("TOPLEFT")
            r.metaText = makeFontString(r, FONT_BODY, 11, C.mist2, "LEFT")
            r.metaText:SetPoint("TOPLEFT", r.titleText, "BOTTOMLEFT", 0, -2)
            r.metaText:SetWidth(540)
            r.metaText:SetWordWrap(true)
            r.mailBtn = createButton(r, "primary", "Mail", 100, 20)
            r.mailBtn:SetPoint("LEFT", r.titleText, "RIGHT", 16, -2)
            chamber.rows[i] = r
        end
        r:ClearAllPoints()
        -- the Mail button is 20 tall against a 13pt title line at the row's own top; pin TOPLEFT 2px down so its
        -- top edge clears the scroll frame's clip instead of poking 1px above row 1's title.
        r:SetPoint("TOPLEFT", 0, -2 - 46 * (i - 1))
        r.titleText:SetText(tostring(row.title or "Recruitment drive") .. "  --  " .. displayName(row.inviter))
        r.metaText:SetText((row.recruits and #row.recruits or 0) .. " recruit(s): "
            .. table.concat(row.recruits or {}, ", "))
        r.mailBtn:SetText("Mail " .. money(row.copper))
        local enabled, reason = true, nil
        if not isOfficer then
            enabled, reason = false, "Only officers can send recruitment payouts."
        elseif not SideQuest.Payouts.mailboxOpen then
            enabled, reason = false, "Open a mailbox first."
        elseif SideQuest.Payouts.pendingSend then
            enabled, reason = false, "A payout mail is already sending."
        end
        r.mailBtn:SetEnabled(enabled, reason)
        r.mailBtn:SetScript("OnClick", function()
            local ok, err = SideQuest.Payouts.Send(row)
            if not ok then
                SideQuest.Print(err)
            end
            UI.RefreshConsolePayouts()
        end)
        r:Show()
    end
    setScrollContentHeight(chamber.scroll, 2 + 46 * #rows)
end

-- Bank sub-view: who has put what into the guild bank (Bank.Contributors, kept across syncs), then the log rows
-- captured since the last sync.
function UI.BuildConsoleBank(panel)
    local sub = makeConsoleSub(panel, "Bank")
    local chamber = createChamber(sub, "SideQuestConsoleBankChamber")
    chamber:SetAllPoints(sub)

    local captureBtn = createButton(chamber.inner, "primary", "Capture bank log", 150, 22)
    captureBtn:SetPoint("TOPLEFT", 14, -30)
    captureBtn:SetScript("OnClick", function()
        SideQuest.Bank.RequestCapture()
    end)

    local captureHint = makeFontString(chamber.inner, FONT_BODY_ITALIC, 10, C.mist2, "LEFT")
    captureHint:SetPoint("TOPLEFT", captureBtn, "BOTTOMLEFT", 0, -4)
    captureHint:SetWidth(540)
    captureHint:SetText("The game only keeps each tab's latest entries. Open every tab now and then so no gift is missed.")

    local scroll, content = buildScroll(chamber.inner, -78)
    chamber.scroll, chamber.content, chamber.rows, chamber.contribRows = scroll, content, {}, {}
    chamber.captureHint = captureHint
    panel.bankChamber = chamber
end

local BANK_TOP_ITEMS = 3

-- "12g 30s and 45 items (~3g at AH)" for what a contributor gave.
local function bankGaveText(c)
    local parts = {}
    if c.gold_in > 0 then
        table.insert(parts, money(c.gold_in))
    end
    if c.items_in > 0 then
        local value = c.item_value > 0 and (" (~" .. money(c.item_value) .. " at AH)") or ""
        table.insert(parts, c.items_in .. (c.items_in == 1 and " item" or " items") .. value)
    end
    return #parts > 0 and table.concat(parts, " and ") or "nothing"
end

-- "2g, 50s in repairs and 5 items" for what a contributor took out.
local function bankTookText(c)
    local parts = {}
    if c.gold_out > 0 then
        table.insert(parts, money(c.gold_out))
    end
    if c.repairs > 0 then
        table.insert(parts, money(c.repairs) .. " in repairs")
    end
    if c.items_out > 0 then
        table.insert(parts, c.items_out .. (c.items_out == 1 and " item" or " items"))
    end
    return #parts > 0 and table.concat(parts, ", ") or "nothing"
end

local function bankTopItemsText(items)
    local parts = {}
    for _, item in ipairs(items) do
        if item.given == 0 or #parts == BANK_TOP_ITEMS then
            break
        end
        table.insert(parts, SideQuest.ItemName(item.item_id) .. " x" .. item.given)
    end
    return #parts > 0 and ("  Most given: " .. table.concat(parts, ", ") .. ".") or ""
end

function UI.RefreshConsoleBank()
    local panel = UI.panels[OFFICER_TAB]
    if not panel or not panel.bankChamber then
        return
    end
    local chamber = panel.bankChamber
    local rows = SideQuestDB.pending.bank or {}
    local contributors = SideQuest.Bank.Contributors()
    for _, r in ipairs(chamber.rows) do
        r:Hide()
    end
    for _, r in ipairs(chamber.contribRows) do
        r:Hide()
    end
    if chamber.contribHeading then
        chamber.contribHeading:Hide()
        chamber.pendingHeading:Hide()
    end
    if not chamber.emptyText then
        chamber.emptyText = makeFontString(chamber.content, FONT_BODY, 12, C.mist2, "LEFT")
        chamber.emptyText:SetPoint("TOPLEFT")
    end
    if not SideQuest.Bank.IsAvailable() then
        setStateText(chamber.emptyText, "Guild bank log API unavailable here; record deposits/withdrawals on the site.", true)
        setScrollContentHeight(chamber.scroll, 0)
        return
    elseif #rows == 0 and #contributors == 0 then
        setStateText(chamber.emptyText, "Open the guild bank to read its log; rows appear here automatically.", true)
        setScrollContentHeight(chamber.scroll, 0)
        return
    end
    chamber.emptyText:SetText("")

    if not chamber.contribHeading then
        chamber.contribHeading = createSubHeading(chamber.content, "Contributors")
        chamber.contribHeading:SetWidth(540)
        chamber.pendingHeading = createSubHeading(chamber.content, "Waiting to sync")
        chamber.pendingHeading:SetWidth(540)
    end
    local y = 0
    local since = SideQuest.Bank.ContributionsSince()
    chamber.contribHeading:ClearAllPoints()
    chamber.contribHeading:SetPoint("TOPLEFT", 0, -y)
    chamber.contribHeading.label:SetText(trackedCaps("Contributors (" .. #contributors .. ")"
        .. (since and (" since " .. date("%Y-%m-%d", since)) or "")))
    chamber.contribHeading:Show()
    y = y + 20
    for i, c in ipairs(contributors) do
        local row = chamber.contribRows[i]
        if not row then
            row = CreateFrame("Frame", nil, chamber.content)
            row:SetSize(540, 46)
            row.titleText = makeFontString(row, FONT_BODY, 13, C.ink, "LEFT")
            row.titleText:SetPoint("TOPLEFT")
            row.metaText = makeFontString(row, FONT_BODY, 11, C.mist2, "LEFT")
            row.metaText:SetPoint("TOPLEFT", row.titleText, "BOTTOMLEFT", 0, -2)
            row.metaText:SetWidth(540)
            row.metaText:SetWordWrap(true)
            chamber.contribRows[i] = row
        end
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 0, -y)
        row.titleText:SetText(displayName(c.character) .. "  --  last used the bank " .. ago(c.last_at))
        row.metaText:SetText("Gave " .. bankGaveText(c) .. ". Took " .. bankTookText(c) .. "."
            .. bankTopItemsText(c.items))
        row:Show()
        y = y + 50
    end

    y = y + 8
    chamber.pendingHeading:ClearAllPoints()
    chamber.pendingHeading:SetPoint("TOPLEFT", 0, -y)
    chamber.pendingHeading.label:SetText(trackedCaps("Waiting to sync (" .. #rows .. ")"))
    chamber.pendingHeading:Show()
    y = y + 20
    for i, b in ipairs(rows) do
        local row = chamber.rows[i]
        if not row then
            row = CreateFrame("Frame", nil, chamber.content)
            row:SetSize(500, 18)
            row.text = makeFontString(row, FONT_BODY, 11, C.ink, "LEFT")
            row.text:SetPoint("LEFT")
            chamber.rows[i] = row
        end
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 0, -y)
        local what = b.money and b.money > 0 and money(b.money) or ((b.item_name or "") .. " x" .. (b.count or 0))
        row.text:SetText(b.kind .. "  " .. what .. "  " .. displayName(b.character or ""))
        row:Show()
        y = y + 20
    end
    setScrollContentHeight(chamber.scroll, y)
end

-- Announce sub-view: compose -> toast + guild chat + queued for Discord,
-- plus a recent list of what's already gone out.
function UI.BuildConsoleAnnounce(panel)
    local sub = makeConsoleSub(panel, "Announce")
    local chamber = createChamber(sub, "SideQuestConsoleAnnounceChamber")
    chamber:SetAllPoints(sub)

    local editBox = CreateFrame("EditBox", nil, chamber.inner, "InputBoxTemplate")
    editBox:SetSize(400, 20)
    editBox:SetPoint("TOPLEFT", 14, -30)
    editBox:SetAutoFocus(false)
    skinEditBox(editBox, "Announcement text")

    local discordCheck = createCheckbox(chamber.inner, 16)
    discordCheck:SetPoint("TOPLEFT", editBox, "BOTTOMLEFT", 0, -8)
    local discordLabel = makeFontString(chamber.inner, FONT_BODY, 12, C.mist, "LEFT")
    discordLabel:SetPoint("LEFT", discordCheck, "RIGHT", 2, 0)
    discordLabel:SetText("Also post to Discord")

    local postBtn = createButton(chamber.inner, "primary", "Post", 100, 22)
    postBtn:SetPoint("TOPLEFT", discordCheck, "BOTTOMLEFT", 0, -10)
    postBtn:SetScript("OnClick", function()
        local text = editBox:GetText()
        if text and text ~= "" then
            SideQuest.Announce.Post(text, discordCheck:GetChecked())
            editBox:SetText("")
            UI.RefreshConsoleAnnounce()
        end
    end)
    UI.PreviewPost(postBtn, function()
        local text = editBox:GetText()
        if not text or text == "" then return nil, "Write something first." end
        return "GUILD", { SideQuest.Announce.Line(text) }, "Members also see it in their SideQuest window"
            .. (discordCheck:GetChecked() and ", and it goes to Discord with your next sync." or ".")
    end)

    local recentHeading = createSubHeading(chamber.inner, "Recently posted")
    recentHeading:SetPoint("TOPLEFT", postBtn, "BOTTOMLEFT", 0, -14)
    recentHeading:SetWidth(520)
    local recentList = CreateFrame("Frame", nil, chamber.inner)
    recentList:SetPoint("TOPLEFT", recentHeading, "BOTTOMLEFT", 0, -6)
    recentList:SetPoint("TOPRIGHT", recentHeading, "BOTTOMRIGHT", 0, -6)
    recentList:SetHeight(18 * 5) -- the newest 5 posts
    chamber.recentRows = {}
    chamber.recentHeading, chamber.recentList = recentHeading, recentList
    panel.announceChamber = chamber
    UI.RefreshConsoleAnnounce()
end

function UI.RefreshConsoleAnnounce()
    local panel = UI.panels[OFFICER_TAB]
    if not panel or not panel.announceChamber then
        return
    end
    local chamber = panel.announceChamber
    local items = SideQuestDB.pending.announcements or {}
    for _, r in ipairs(chamber.recentRows) do r:Hide() end
    if #items == 0 then
        if not chamber.recentEmpty then
            chamber.recentEmpty = makeFontString(chamber.recentList, FONT_BODY, 11, C.mist2, "LEFT")
        end
        setStateText(chamber.recentEmpty, "Nothing posted this session yet.", true)
        return
    elseif chamber.recentEmpty then
        chamber.recentEmpty:SetText("")
    end
    local shown = math.min(#items, 5)
    for i = 1, shown do
        local item = items[#items - i + 1]
        local row = chamber.recentRows[i]
        if not row then
            row = makeFontString(chamber.recentList, FONT_BODY_ITALIC, 12, C.flavor, "LEFT")
            chamber.recentRows[i] = row
        end
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 0, -18 * (i - 1))
        row:SetText("\"" .. item.text .. "\"  --  " .. date("%m/%d %H:%M", item.at or now())
            .. (item.discord and "  (Discord queued)" or ""))
        row:Show()
    end
end

-- Sync sub-view: export/import, last sync, pending counts per section
function UI.BuildConsoleSync(panel)
    local sub = makeConsoleSub(panel, "Sync")
    local chamber = createChamber(sub, "SideQuestConsoleSyncChamber")
    chamber:SetAllPoints(sub)

    local lastSyncText = makeFontString(chamber.inner, FONT_BODY, 12, C.mist, "LEFT")
    lastSyncText:SetPoint("TOPLEFT", 14, -30)
    chamber.lastSyncText = lastSyncText

    local exportBtn = createButton(chamber.inner, "primary", "Export", 120, 22)
    exportBtn:SetPoint("TOPLEFT", lastSyncText, "BOTTOMLEFT", 0, -10)
    exportBtn:SetScript("OnClick", function()
        SideQuest.Fire("SQ_SHOW_EXPORT", SideQuest.Sync.BuildExport())
    end)

    local importBtn = createButton(chamber.inner, "primary", "Import", 120, 22)
    importBtn:SetPoint("LEFT", exportBtn, "RIGHT", 8, 0)

    local editBox = CreateFrame("EditBox", nil, chamber.inner, "InputBoxTemplate")
    editBox:SetSize(500, 20)
    editBox:SetPoint("TOPLEFT", exportBtn, "BOTTOMLEFT", 0, -10)
    editBox:SetAutoFocus(false)
    skinEditBox(editBox, "Paste import text")

    local importResult = makeFontString(chamber.inner, FONT_BODY, 11, C.mist, "LEFT")
    importResult:SetPoint("LEFT", importBtn, "RIGHT", 12, 0)
    importResult:SetWidth(240)
    chamber.importResult = importResult

    -- Import applies whatever is pasted in the box; with nothing pasted it
    -- just puts the cursor there.
    local function runImport()
        local text = (editBox:GetText() or ""):match("^%s*(.-)%s*$")
        if text == "" or text:sub(1, 5) == "SQX1:" then
            editBox:SetText("")
            editBox:SetFocus()
            setStateText(importResult, "Paste the site's import text in the box, then click Import.", false)
            return
        end
        if SideQuest.Sync.ImportString(text) then
            editBox:SetText("")
            editBox:ClearFocus()
            setStateText(importResult, "Imported.", false)
        else
            setStateText(importResult, "That isn't a SideQuest import -- see chat for why.", true)
        end
        UI.RefreshConsoleSync()
    end
    importBtn:SetScript("OnClick", runImport)
    editBox:SetScript("OnEnterPressed", runImport)

    local syncHelpText = makeFontString(chamber.inner, FONT_BODY, 11, C.mist2, "LEFT")
    syncHelpText:SetPoint("TOPLEFT", editBox, "BOTTOMLEFT", 0, -10)
    syncHelpText:SetWidth(520)
    if syncHelpText.SetWordWrap then syncHelpText:SetWordWrap(true) end
    syncHelpText:SetText("SideQuest Companion uploads Export on its own after /reload or logout, and loads "
        .. "the site's latest Import the next time you log in -- nothing to paste. Without it, paste Export above "
        .. "on sidequest-guild.com/officers/sync/, then paste the site's Import text above or with /sq import.")
    chamber.syncHelpText = syncHelpText

    local pendingHeading = createSubHeading(chamber.inner, "Pending (not yet exported)")
    pendingHeading:SetPoint("TOPLEFT", syncHelpText, "BOTTOMLEFT", 0, -14)
    pendingHeading:SetWidth(520)

    -- two labelled columns instead of one long "--"-joined line.
    local PENDING_KEYS = {
        { key = "sessions", label = "Sessions" }, { key = "encounters", label = "Encounters" },
        { key = "loot", label = "Loot" }, { key = "awards", label = "Awards" },
        { key = "professions", label = "Professions" }, { key = "signups", label = "Signups" },
        { key = "bank", label = "Bank" }, { key = "announcements", label = "Announcements" },
        { key = "recruits", label = "Recruits" }, { key = "member_notes", label = "Member notes" },
        { key = "battlegrounds", label = "Battlegrounds" }, { key = "roster", label = "Roster" },
    }
    chamber.pendingKeys = PENDING_KEYS
    local pendingGrid = CreateFrame("Frame", nil, chamber.inner)
    pendingGrid:SetPoint("TOPLEFT", pendingHeading, "BOTTOMLEFT", 0, -8)
    local gridRows = math.ceil(#PENDING_KEYS / 2)
    pendingGrid:SetSize(520, 16 * gridRows)
    chamber.pendingCells = {}
    local COLW = 230
    for i = 1, gridRows do
        for col = 1, 2 do
            local label = makeFontString(pendingGrid, FONT_BODY, 11, C.mist2, "LEFT")
            label:SetPoint("TOPLEFT", (col - 1) * COLW, -16 * (i - 1))
            local value = makeFontString(pendingGrid, FONT_BODY, 11, C.gold, "LEFT")
            value:SetPoint("LEFT", label, "RIGHT", 6, 0)
            table.insert(chamber.pendingCells, { label = label, value = value })
        end
    end

    -- Guild calendar: one change per click, since the game only adds calendar events inside a click.
    local calendarHeading = createSubHeading(chamber.inner, "Guild calendar")
    calendarHeading:SetPoint("TOPLEFT", pendingGrid, "BOTTOMLEFT", 0, -14)
    calendarHeading:SetWidth(520)
    local calendarBtn = createButton(chamber.inner, "quiet", "Update calendar", 140, 22)
    calendarBtn:SetPoint("TOPLEFT", calendarHeading, "BOTTOMLEFT", 0, -8)
    calendarBtn:SetScript("OnClick", function()
        StaticPopup_Hide("SIDEQUEST_CALENDAR_PENDING")
        SideQuest.Calendar.Step()
    end)
    local calendarText = makeFontString(chamber.inner, FONT_BODY, 11, C.mist2, "LEFT")
    calendarText:SetPoint("LEFT", calendarBtn, "RIGHT", 10, 0)
    calendarText:SetWidth(370)

    chamber.pendingHeading, chamber.editBox, chamber.importBtn = pendingHeading, editBox, importBtn
    chamber.calendarBtn, chamber.calendarText = calendarBtn, calendarText
    panel.syncChamber = chamber
end

function UI.RefreshConsoleSync()
    local panel = UI.panels[OFFICER_TAB]
    if not panel or not panel.syncChamber then
        return
    end
    local chamber = panel.syncChamber
    local at = SideQuestDB.guild and SideQuestDB.guild.generated_at or 0
    if at > 0 then
        chamber.lastSyncText:SetText("Site data from: " .. date("%Y-%m-%d %H:%M", at))
    else
        setStateText(chamber.lastSyncText, "No site data imported yet.", true)
    end
    local p = SideQuestDB.pending
    for i, def in ipairs(chamber.pendingKeys) do
        local cell = chamber.pendingCells[i]
        local count = def.key == "roster" and (p.roster and 1 or 0) or #(p[def.key] or {})
        cell.label:SetText(trackedCaps(def.label))
        cell.value:SetText(tostring(count))
    end
    UI.RefreshConsoleCalendar()
end

--- The Sync tab's guild calendar row: how many changes the next clicks will make, or why it can't run.
function UI.RefreshConsoleCalendar()
    local panel = UI.panels[OFFICER_TAB]
    local chamber = panel and panel.syncChamber
    if not chamber then
        return
    end
    local Calendar = SideQuest.Calendar
    Calendar.Request()
    local actions, reason = Calendar.Plan()
    if not actions then
        chamber.calendarBtn:SetEnabled(false, reason)
        setStateText(chamber.calendarText, reason, Calendar.loaded)
        return
    end
    local adds, removes = 0, 0
    for _, a in ipairs(actions) do
        if a.op == "add" then adds = adds + 1 else removes = removes + 1 end
    end
    if #actions == 0 then
        if #SideQuest.Events.Upcoming() == 0 then
            chamber.calendarBtn:SetEnabled(false, "No upcoming site events.")
            setStateText(chamber.calendarText, SideQuest.Events.EverReceived()
                and "The site has no events in the next 14 days. Schedule one there and, with SideQuest Companion "
                    .. "running, /reload brings it in."
                or "No site data yet. With SideQuest Companion running, /reload brings it in.",
                true)
        else
            chamber.calendarBtn:SetEnabled(false, "Nothing to change.")
            setStateText(chamber.calendarText, "Matches the site's events.")
        end
        return
    end
    local parts = {}
    if adds > 0 then parts[#parts + 1] = adds .. " to add" end
    if removes > 0 then parts[#parts + 1] = removes .. " to take off" end
    local summary = table.concat(parts, ", ")
    if Calendar.IsBusy() then
        chamber.calendarBtn:SetEnabled(false, "The calendar is saving the last change.")
        setStateText(chamber.calendarText, summary .. ". Saving the last change...")
        return
    end
    chamber.calendarBtn:SetEnabled(true)
    setStateText(chamber.calendarText, summary .. ". One change per click.")
end

--- Debug sub-view (Guild Master only, see UI.RefreshOfficerVisibility):
-- ADDON_ACTION_BLOCKED/FORBIDDEN events and swallowed handler errors
-- (SQ.LogDebug, Core.lua), newest first, a Clear button, a read-only Copy
-- box holding the full text, and "View as" preview buttons.
function UI.BuildConsoleDebug(panel)
    local sub = makeConsoleSub(panel, "Debug")
    local chamber = createChamber(sub, "SideQuestConsoleDebugChamber")
    chamber:SetAllPoints(sub)

    local clearBtn = createButton(chamber.inner, "quiet", "Clear", 80, 22)
    clearBtn:SetPoint("TOPLEFT", 14, -30)
    clearBtn:SetScript("OnClick", function()
        SideQuestDB.debug = { log = {} }
        UI.RefreshConsoleDebug()
    end)

    local viewAsLabel = makeFontString(chamber.inner, FONT_DISPLAY, 11, C.gold, "LEFT")
    viewAsLabel:SetPoint("LEFT", clearBtn, "RIGHT", 16, 0)
    viewAsLabel:SetText(trackedCaps("View as"))

    local viewAsButtons = {}
    local prevBtn = nil
    for _, role in ipairs(VIEW_AS_ROLES) do
        local btn = createButton(chamber.inner, "quiet", VIEW_AS_LABEL[role], 90, 22)
        if prevBtn then
            btn:SetPoint("LEFT", prevBtn, "RIGHT", 6, 0)
        else
            btn:SetPoint("LEFT", viewAsLabel, "RIGHT", 10, 0)
        end
        btn:SetScript("OnClick", function()
            SideQuest.SetViewAs(role)
        end)
        viewAsButtons[role] = btn
        prevBtn = btn
    end
    chamber.viewAsButtons = viewAsButtons

    local copyLabel = makeFontString(chamber.inner, FONT_DISPLAY, 11, C.gold, "LEFT")
    copyLabel:SetPoint("TOPLEFT", clearBtn, "BOTTOMLEFT", 0, -14)
    copyLabel:SetText(trackedCaps("Copy"))

    local copyBox = createLinkBox(chamber.inner, "")
    copyBox:SetSize(540, 20)
    copyBox:SetPoint("TOPLEFT", copyLabel, "BOTTOMLEFT", 0, -4)
    chamber.copyBox = copyBox

    local scroll, content = buildScroll(chamber.inner, -112)
    chamber.scroll, chamber.content, chamber.rows = scroll, content, {}
    chamber.clearBtn = clearBtn
    panel.debugChamber = chamber
end

function UI.RefreshConsoleDebug()
    local panel = UI.panels[OFFICER_TAB]
    if not panel or not panel.debugChamber then
        return
    end
    local chamber = panel.debugChamber
    local log = (SideQuestDB.debug and SideQuestDB.debug.log) or {}
    for _, r in ipairs(chamber.rows) do
        r:Hide()
    end
    if #log == 0 then
        if not chamber.emptyText then
            chamber.emptyText = makeFontString(chamber.content, FONT_BODY, 12, C.mist2, "LEFT")
            chamber.emptyText:SetPoint("TOPLEFT")
        end
        setStateText(chamber.emptyText, "Nothing logged yet.", true)
    elseif chamber.emptyText then
        chamber.emptyText:SetText("")
    end
    local lines = {}
    for i, e in ipairs(log) do
        local when = date and date("%Y-%m-%d %H:%M:%S", e.at or 0) or tostring(e.at or 0)
        local what, stack
        if e.kind == "blocked" then
            -- the game already names it with "()"; the stack recorded by
            -- older versions was only SideQuest's own event handler, so skip it
            local func = e.func or "?"
            what = func .. (func:find("%)$") and "" or "()") .. " (" .. (e.event or "?") .. ")"
        else
            what = (e.event or "?") .. ": " .. (e.message or "?")
            stack = e.stack
        end
        local firstStackLine = stack and stack:match("[^\n]+")
        local summary = when .. "  [" .. e.kind .. "]  " .. what .. (firstStackLine and ("  -- " .. firstStackLine) or "")
        local row = chamber.rows[i]
        if not row then
            row = CreateFrame("Frame", nil, chamber.content)
            row:SetSize(560, 16)
            row.text = makeFontString(row, FONT_BODY, 11, C.ink, "LEFT")
            row.text:SetPoint("LEFT")
            chamber.rows[i] = row
        end
        row:SetPoint("TOPLEFT", 0, -16 * (i - 1))
        row.text:SetText(summary)
        row:Show()
        table.insert(lines, summary .. (stack and ("\n" .. stack) or ""))
    end
    setScrollContentHeight(chamber.scroll, 16 * #log)
    chamber.copyBox:SetLinkText(table.concat(lines, "\n\n"))
    for role, btn in pairs(chamber.viewAsButtons) do
        btn:SetSelected(SideQuest.ViewAs() == role)
    end
end

function UI.ShowExportBox(str)
    local chamber = UI.panels[OFFICER_TAB].syncChamber
    UI.ShowConsoleSub("Sync")
    chamber.editBox:SetText(str)
    chamber.editBox:HighlightText()
    chamber.editBox:SetFocus()
end

function UI.ShowImportBox()
    local chamber = UI.panels[OFFICER_TAB].syncChamber
    UI.ShowConsoleSub("Sync")
    chamber.editBox:SetText("")
    chamber.editBox:SetFocus()
end

--------------------------------------------------------------------------
-- Event wiring
--------------------------------------------------------------------------

SideQuest.On("SQ_PROMPT_RECORD", function()
    SideQuest.Print("You're in a raid instance. Open Raids > Raid Night and click Start recording, or type /sq record.")
end)

SideQuest.On("SQ_SHOW_EXPORT", function(str)
    UI.Show()
    UI.ShowExportBox(str)
end)

SideQuest.On("SQ_SHOW_IMPORT", function()
    UI.Show()
    UI.ShowImportBox()
end)

SideQuest.On("SQ_OPEN_MAIN_WINDOW", function()
    UI.Toggle()
end)

-- Group invites and placement are off during combat.
local function refreshEventActions()
    if UI.activeTab == "Events" and UI.main and UI.main:IsShown() then UI.RefreshEvents() end
end
SideQuest.On("PLAYER_REGEN_DISABLED", refreshEventActions)
SideQuest.On("PLAYER_REGEN_ENABLED", refreshEventActions)

SideQuest.On("SQ_OPEN_SOFTRES", function(raidID)
    UI.Show()
    if not UI.main or not UI.main:IsShown() then return end
    UI.ShowTab("Reserves")
    if raidID then
        UI.panels.Reserves.chamber:ShowRaidLink(raidID)
    end
end)

-- /sq sr pick, and by itself when the group's leader opens picks.
SideQuest.On("SQ_RESERVES_OPENED", function(auto)
    if auto and SideQuestDB.softres.openPicker == false then return end
    SideQuest.WhenOutOfCombat(function()
        UI.Show()
        if not UI.main or not UI.main:IsShown() then return end
        UI.ShowTab("Reserves")
        UI.panels.Reserves.picker:Open()
    end)
end)

SideQuest.On("SQ_VIEW_AS_CHANGED", function()
    UI.RefreshViewAs()
end)

-- Guild permissions can arrive after the player has already opened the window.
SideQuest.On("GUILD_ROSTER_UPDATE", UI.RefreshOfficerVisibility)
SideQuest.On("PLAYER_GUILD_UPDATE", UI.RefreshOfficerVisibility)

SideQuest.On("SQ_STANDINGS_UPDATED", function()
    if UI.activeTab == "You" then UI.RefreshYou() end
    if UI.activeTab == "Ledger" then UI.RefreshLedger() end
end)

SideQuest.On("SQ_EVENTS_UPDATED", function()
    if UI.activeTab == "You" then UI.RefreshYou() end
    if UI.activeTab == "Events" then UI.RefreshEvents() end
    if UI.activeTab == OFFICER_TAB and UI.panels[OFFICER_TAB].activeSub == "Raid Night" then
        UI.RefreshConsoleRaidNight()
    end
end)

local function refreshOpenReserves()
    if UI.activeTab == "Reserves" then UI.RefreshReserves() end
end
SideQuest.On("SQ_SOFTRES_CHANGED", refreshOpenReserves)
SideQuest.On("SQ_RESERVES_CHANGED", refreshOpenReserves)
SideQuest.On("PARTY_LOOT_METHOD_CHANGED", refreshOpenReserves)
SideQuest.On("GROUP_ROSTER_UPDATE", refreshOpenReserves)

SideQuest.On("SQ_SOFTRES_ALIAS_CONFIRMED", function()
    if UI.activeTab == "Reserves" then UI.RefreshReserves() end
end)

SideQuest.On("SQ_RECRUITING_UPDATED", function()
    if UI.activeTab == "Recruiting" then UI.RefreshRecruiting() end
end)

SideQuest.On("SQ_IMPORT_APPLIED", function()
    UI.RefreshOfficerVisibility()
    if UI.activeTab == "You" then UI.RefreshYou() end
    if UI.activeTab == "Ledger" then UI.RefreshLedger() end
    if UI.activeTab == "Market" then UI.RefreshMarket() end
    UI.RefreshFreshness()
end)

SideQuest.On("SQ_GUILD_UPDATED", function()
    if UI.activeTab == "You" then UI.RefreshYou() end
    if UI.activeTab == "Guild" then UI.RefreshGuild() end
    UI.RefreshFreshness()
end)

-- A roster sweep can finish after the site import already rendered the You
-- tab (members load before the client's own roster sweep catches up, or
-- vice versa); re-render on whichever arrives last so the name/class/rank
-- and Guild Now online list never stay stuck on stale or empty data.
SideQuest.On("SQ_ROSTER_UPDATED", function()
    if UI.activeTab == "You" then UI.RefreshYou() end
end)

SideQuest.On("SQ_NEWS_UPDATED", function()
    if UI.activeTab == "You" then UI.RefreshYou() end
    if UI.activeTab == "News" then UI.RefreshNews() end
end)

SideQuest.On("SQ_CRAFT_ANSWER", function()
    if UI.activeTab == "Crafters" then UI.RefreshCrafters() end
end)

SideQuest.On("SQ_SHEET_ANSWERED", function()
    local chamber = UI.panels and UI.panels.Ledger and UI.panels.Ledger.chamber
    if chamber then
        chamber.sheetState = "answered"
    end
    if UI.activeTab == "You" then UI.RefreshYou() end
    if UI.activeTab == "Ledger" then UI.RefreshLedger() end
end)

SideQuest.On("SQ_RECRUIT_SAVED", function()
    if UI.activeTab == OFFICER_TAB then UI.RefreshConsoleRecruits() end
end)

SideQuest.On("SQ_BANK_CAPTURED", function()
    if UI.activeTab == OFFICER_TAB then UI.RefreshConsoleBank() end
end)

SideQuest.On("MAIL_SHOW", function()
    if UI.activeTab == OFFICER_TAB then UI.RefreshConsolePayouts() end
end)
SideQuest.On("MAIL_CLOSED", function()
    if UI.activeTab == OFFICER_TAB then UI.RefreshConsolePayouts() end
end)
SideQuest.On("SQ_PAYOUT_SENT", function()
    if UI.activeTab == OFFICER_TAB then UI.RefreshConsolePayouts() end
end)
SideQuest.On("SQ_PAYOUT_FAILED", function()
    if UI.activeTab == OFFICER_TAB then UI.RefreshConsolePayouts() end
end)

local function refreshCalendarRow()
    local panel = UI.panels and UI.panels[OFFICER_TAB]
    if UI.activeTab == OFFICER_TAB and panel and panel.activeSub == "Sync" then
        UI.RefreshConsoleCalendar()
    end
end
SideQuest.On("SQ_CALENDAR_CHANGED", refreshCalendarRow)
SideQuest.On("SQ_IMPORT_APPLIED", refreshCalendarRow)

SideQuest.On("SQ_PREP_ANSWER", function() end) -- surfaced via the Raid Night step buttons' tooltips in-game

-- The directory updates constantly (every received DIR_R/DIR_L section);
-- debounce to at most one refresh every 2 s, and only for whichever
-- directory-backed tab is actually open.
local directoryRefreshPending = false
SideQuest.On("SQ_DIRECTORY_UPDATED", function()
    if directoryRefreshPending then
        return
    end
    directoryRefreshPending = true
    local function run()
        directoryRefreshPending = false
        if not UI.main or not UI.main:IsShown() then
            return
        end
        if UI.activeTab == "Crafters" then
            UI.RefreshCrafters()
        elseif UI.activeTab == "Market" then
            UI.RefreshMarket()
        elseif UI.activeTab == "Guild" then
            UI.RefreshGuild()
        end
    end
    if C_Timer and C_Timer.After then
        C_Timer.After(2, run)
    else
        run()
    end
end)

return UI
