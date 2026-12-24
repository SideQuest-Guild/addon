-- SideQuest/UI/PlaneTheme.lua
-- The opt-in Plane theme: when the SideQuestPlane addon (../ellesmere-plane/SideQuestPlane, loaded first via
-- this addon's OptionalDeps) is installed, enabled and the player has ticked "Use the Plane theme" in
-- /sq options, every shared primitive UI/Skin.lua builds (the window chrome, chambers, ribbons, sub-headings,
-- buttons, field wells, checkboxes, tabs and the scrollbar) hides its native Forever/Camelot art and wears
-- Plane's flat card, palette and Plane Sans instead, through Plane's public API (SideQuestPlane.lua:
-- SkinCard/SetCardColors/Color/Font/IsActive/OnThemeChanged). Absent, disabled, or not selected, every hook
-- below is a no-op and UI/Skin.lua's own look is untouched.
--
-- Each builder in Skin.lua calls UI.ApplyPlaneSkin(kind, widget[, opts]) once, right after it finishes
-- building that widget. This file is the only thing that knows what "kind" means: it hides/shows the
-- matching ornate pieces (already created by Skin.lua, by name -- chamber.rim, chamber.diamonds, btn.slices,
-- ...) and paints Plane's own card/text/font on top, registering a repaint closure so the same widget comes
-- right back when the player flips the theme setting, or when Plane's own light/dark theme changes under it.
--
-- Loads right after UI/Skin.lua and before UI/Main.lua (see SideQuest.toc).

SideQuest = SideQuest or {}
SideQuest.UI = SideQuest.UI or {}
local UI = SideQuest.UI

if not CreateFrame then
    return UI -- headless (no Blizzard UI environment); nothing to build
end

--------------------------------------------------------------------------
-- Availability
--------------------------------------------------------------------------

local function planeAPI()
    return _G.SideQuestPlane
end

--- Whether the SideQuestPlane addon is present at all (for /sq options to decide whether to offer the
-- checkbox).
local function planeAvailable()
    return planeAPI() ~= nil
end
UI.PlaneAvailable = planeAvailable

--- Whether the player has ticked "Use the Plane theme" (SideQuestDB.settings.theme == "plane"), independent
-- of whether Plane itself is installed/enabled right now.
local function planeWanted()
    return SideQuestDB ~= nil and SideQuestDB.settings ~= nil and SideQuestDB.settings.theme == "plane"
end

--- Whether a widget built right now should actually wear Plane's look: installed, its own look applied
-- (API.IsActive, false while the addon is disabled in the AddOns list), and selected here.
local function planeActive()
    local api = planeAPI()
    return api ~= nil and api.IsActive() == true and planeWanted()
end
UI.PlaneActive = planeActive

--------------------------------------------------------------------------
-- Repaint registry: every widget UI.ApplyPlaneSkin ever touched, so a later theme flip (our own setting, or
-- Plane's internal light/dark) can run every one of them again in its current state.
--------------------------------------------------------------------------

local registry = {}

local function remember(widget, paint)
    registry[#registry + 1] = { widget = widget, paint = paint }
    local ok, err = pcall(paint, widget)
    if not ok and geterrorhandler then
        geterrorhandler()(err)
    end
end

local function repaintAll()
    for _, entry in ipairs(registry) do
        local ok, err = pcall(entry.paint, entry.widget)
        if not ok and geterrorhandler then
            geterrorhandler()(err)
        end
    end
    if UI.main and UI.main.FitMainTabs then UI.main.FitMainTabs() end
    if UI.main and UI.main.freshness then UI.RefreshFreshness() end
    if UI.activeTab == "Guild" and UI.panels and UI.panels.Guild then UI.RefreshGuild() end
    if UI.activeTab == "Recruiting" and UI.panels and UI.panels.Recruiting and UI.RefreshRecruiting then
        UI.RefreshRecruiting()
    end
end
UI.RepaintTheme = repaintAll

local planeHookRegistered = false
--- Hooks Plane's own OnThemeChanged (its light/dark switch) the first time a widget is skinned after Plane
-- becomes available; safe to call every time, cheap once hooked.
local function ensurePlaneHook()
    if planeHookRegistered then
        return
    end
    local api = planeAPI()
    if api and type(api.OnThemeChanged) == "function" then
        api.OnThemeChanged(repaintAll)
        planeHookRegistered = true
    end
end

--------------------------------------------------------------------------
-- Shared bits
--------------------------------------------------------------------------

--- r, g, b of a Plane palette colour, or nil (Plane absent, or an unknown name) -- every call site checks.
local function color(name)
    local api = planeAPI()
    if not api then
        return nil
    end
    return api.Color(name)
end

--------------------------------------------------------------------------
-- Body/display text: Skin.lua's makeFontString calls UI.RetextColor for every coloured FontString it builds
-- (headings, buttons, tabs and every plain label Main.lua/BidPopup.lua/... paint directly with C.ink/C.mist/
-- ...), but only once SideQuestPlane is actually installed -- the whole point is to stop the rest of the UI
-- reading pale/low-contrast on Plane's light theme (mist/mist2 in particular were tuned for the native dark
-- chamber, not a light card), without spending a single table lookup or registry slot for the vast majority
-- of players who never installed Plane.
--------------------------------------------------------------------------

-- Reverse lookup from one of Skin.lua's own default colour tables (by identity: every call site passes
-- C.ink, C.mist, ... straight through, never a copy) back to the semantic name Skin.lua gave it.
local colorNames
local function nameOf(defaultColor)
    if not colorNames then
        colorNames = {}
        for name, value in pairs(UI.Colors or {}) do
            if type(value) == "table" then
                colorNames[value] = name
            end
        end
    end
    return colorNames[defaultColor]
end

-- Every one of those names that can land on a FontString, mapped to the Plane palette token (API.COLORS)
-- that reads correctly on both of Plane's themes. Fill/background names (night, royal, stone, menuVeil, ...)
-- never reach here: makeFontString only ever receives a text colour.
local TEXT_COLOR_TOKEN = {
    ink = "text", inkMuted = "text2", inkFaint = "text3", inkOnGold = "accentText",
    gold = "accentText", goldDeep = "accentText", goldHi = "accentText",
    mist = "text2", mist2 = "text2",
    flavor = "yellow", errorC = "red", online = "green", offline = "text3",
}

--- Recolours `fs` (and keeps recolouring it on every theme flip) to whichever Plane token `defaultColor`
-- maps to; a no-op (and no registry entry) for an unmapped colour, so a fill/background colour someone
-- mistakenly passes here is simply left as Skin.lua drew it.
function UI.RetextColor(fs, defaultColor, font, size)
    local token = TEXT_COLOR_TOKEN[nameOf(defaultColor)]
    if not token then
        return
    end
    local function paint()
        if not fs.SetTextColor then
            return
        end
        local active = planeActive()
        if font then
            local weight = font == UI.FontDisplay and "semibold" or "medium"
            fs:SetFont(active and planeAPI().Font(weight) or font, size, "")
        end
        if active then
            local r, g, b = color(token)
            if r then
                fs:SetTextColor(r, g, b, defaultColor[4] or 1)
                return
            end
        end
        fs:SetTextColor(defaultColor[1], defaultColor[2], defaultColor[3], defaultColor[4] or 1)
    end
    remember(fs, paint)
end

--- Remembers each piece's shown state the first time Plane touches it -- always true at that point, since
-- this runs synchronously right after Skin.lua finishes building the widget, before anything else can hide
-- it -- so switching Plane off restores exactly that instead of blindly forcing every piece back to shown
-- (a single piece works too, not just a table of them: chamber.fill, main.crest, ...).
local function showNativeArt(pieces, show)
    if not pieces then
        return
    end
    if pieces.SetShown then
        pieces = { pieces }
    end
    for _, piece in pairs(pieces) do
        if piece.__planeNativeShown == nil then
            piece.__planeNativeShown = piece:IsShown()
        end
        piece:SetShown(show and piece.__planeNativeShown or false)
    end
end

--- Shows/hides a card built by a previous SkinCard call (its shapes, and the shadow when it has one).
local function setCardShown(frame, shown)
    local card = frame.planeCard
    if not card then
        return
    end
    card.edge:SetShown(shown)
    card.fill:SetShown(shown)
    if card.shadow then
        card.shadow:SetShown(shown)
    end
end

--------------------------------------------------------------------------
-- Chamber: Skin.lua's own chamfered rim + diamonds give way to Plane's rounded, bordered card. chamber.inner
-- (the only field Main.lua reads off a chamber) keeps its position either way.
--------------------------------------------------------------------------

local function paintChamber(chamber)
    local active = planeActive()
    showNativeArt(chamber.fill, not active)
    showNativeArt(chamber.rim, not active)
    showNativeArt(chamber.diamonds, not active)
    if active then
        local api = planeAPI()
        if not chamber.planeCard then
            api.SkinCard(chamber, { surface = "bg", border = "line", radius = 6 })
        end
        setCardShown(chamber, true)
    else
        setCardShown(chamber, false)
    end
end

--------------------------------------------------------------------------
-- Ribbon heading: the swallowtail banner has no Plane equivalent; Plane reads as a plain accent-coloured
-- caption instead, same position and size-to-text behaviour.
--------------------------------------------------------------------------

local function paintRibbon(ribbon, opts)
    local active = planeActive()
    showNativeArt(ribbon.slices, not active)
    if active then
        local api = planeAPI()
        if not ribbon.planeCard then
            api.SkinCard(ribbon, { surface = "bg", border = "line", radius = 6 })
        end
        setCardShown(ribbon, true)
        local r, g, b = color("accentText")
        if r then
            ribbon.label:SetTextColor(r, g, b, 1)
        end
        local font = api.Font("semibold")
        if font and ribbon.label.SetFont then
            ribbon.label:SetFont(font, opts.fontSize, "")
        end
        if ribbon.label.SetShadowColor then
            ribbon.label:SetShadowColor(0, 0, 0, 0)
        end
    else
        setCardShown(ribbon, false)
        local ink = UI.Colors.ink
        ribbon.label:SetTextColor(ink[1], ink[2], ink[3], ink[4] or 1)
        if ribbon.label.SetFont then
            ribbon.label:SetFont(UI.FontDisplay, opts.fontSize, "")
        end
        if ribbon.label.SetShadowColor then
            ribbon.label:SetShadowColor(0, 0, 0, 0.85)
        end
    end
end

--------------------------------------------------------------------------
-- Sub-heading: tracked-caps label + fading divider; Plane keeps the caps but swaps gold for accent and the
-- divider for its own "line" colour.
--------------------------------------------------------------------------

local function paintSubHeading(row, opts)
    local active = planeActive()
    showNativeArt(row.gem, not active)
    local hasGradient = row.line.SetGradient and CreateColor
    if active then
        local api = planeAPI()
        local r, g, b = color("accent")
        if r then
            row.label:SetTextColor(r, g, b, 1)
        end
        local font = api.Font("semibold")
        if font and row.label.SetFont then
            row.label:SetFont(font, opts.fontSize, "")
        end
        local lr, lg, lb = color("line")
        if lr and hasGradient then
            row.line:SetGradient("HORIZONTAL", CreateColor(lr, lg, lb, 0.9), CreateColor(lr, lg, lb, 0))
        elseif lr then
            row.line:SetColorTexture(lr, lg, lb, 0.9)
        end
    else
        local gold, goldDeep = UI.Colors.gold, UI.Colors.goldDeep
        row.label:SetTextColor(gold[1], gold[2], gold[3], gold[4] or 1)
        if row.label.SetFont then
            row.label:SetFont(UI.FontDisplay, opts.fontSize, "")
        end
        if hasGradient then
            row.line:SetGradient("HORIZONTAL", CreateColor(goldDeep[1], goldDeep[2], goldDeep[3], 0.9),
                CreateColor(goldDeep[1], goldDeep[2], goldDeep[3], 0))
        else
            row.line:SetColorTexture(goldDeep[1], goldDeep[2], goldDeep[3], goldDeep[4] or 1)
        end
    end
end

--------------------------------------------------------------------------
-- Buttons: hides the chamfered 3-slice art and gives the button a Plane card. Skin.lua's OnEnter/OnLeave/
-- OnMouseDown/OnMouseUp scripts call their own `paint` *local* directly, not the btn.Paint field, so a
-- button's hover/press state is picked up here through HookScript (chains, same pattern as skinEditBox's
-- focus hooks) instead of wrapping btn.Paint, which those scripts would never actually call.
--------------------------------------------------------------------------

local BTN_FONT_SIZE = 12

--- Paints `btn`'s Plane card/label for one hover/press state; a no-op once the theme switches away (so a
-- stale hover from before the switch can't repaint Plane colours back in).
local function paintPlaneButtonState(btn, hover, pressed)
    if not planeActive() then
        return
    end
    local api = planeAPI()
    local primary = btn.__enabled and (btn.__selected or btn.kind == "primary")
    local surface = primary and "accentSoft" or (hover and btn.__enabled and "hover" or "sunk")
    api.SetCardColors(btn, surface, (primary or (hover and btn.__enabled)) and "accent" or "line")
    local font = api.Font("medium")
    if font and btn.label.SetFont then
        btn.label:SetFont(font, BTN_FONT_SIZE, "")
    end
    local r, g, b = color(not btn.__enabled and "text3" or primary and "accentText" or "text")
    if r then
        btn.label:SetTextColor(r, g, b, 1)
    end
end

local function paintButton(btn)
    local active = planeActive()
    showNativeArt(btn.slices, not active)
    btn.label:SetShadowColor(0, 0, 0, active and 0 or 0.85)
    showNativeArt(btn.glow, not active)
    local api = planeAPI()
    if active then
        if not btn.planeCard then
            api.SkinCard(btn, { surface = "sunk", border = "line", radius = 6 })
            if btn.HookScript then
                btn:HookScript("OnEnter", function() paintPlaneButtonState(btn, true, false) end)
                btn:HookScript("OnLeave", function() paintPlaneButtonState(btn, false, false) end)
                btn:HookScript("OnMouseDown", function() paintPlaneButtonState(btn, true, true) end)
                btn:HookScript("OnMouseUp", function() paintPlaneButtonState(btn, btn:IsMouseOver(), false) end)
            end
            -- SetEnabled/SetSelected are real fields Main.lua/BidPopup.lua call through (unlike the OnEnter
            -- script above, calling Skin.lua's `paint` local directly), so wrapping them here does reach.
            local nativeSetEnabled = btn.SetEnabled
            btn.SetEnabled = function(self, enabled, reason)
                nativeSetEnabled(self, enabled, reason)
                paintPlaneButtonState(self, self:IsMouseOver(), false)
            end
            local nativeSetSelected = btn.SetSelected
            btn.SetSelected = function(self, selected)
                nativeSetSelected(self, selected)
                paintPlaneButtonState(self, self:IsMouseOver(), false)
            end
        end
        setCardShown(btn, true)
        paintPlaneButtonState(btn, btn:IsMouseOver(), false)
    else
        setCardShown(btn, false)
        if btn.label.SetFont then
            btn.label:SetFont(UI.FontBody, BTN_FONT_SIZE, "")
        end
        btn.Paint(false, false)
    end
end

--------------------------------------------------------------------------
-- Field wells: the sunken chamfered well gives way to a Plane sunk card; the gold-focus tint becomes an
-- accent-coloured border, applied through the box's own focus hooks (HookScript chains, never replaces).
--------------------------------------------------------------------------

local EDITBOX_FONT_SIZE = 12

local function paintEditBox(editBox)
    local active = planeActive()
    showNativeArt(editBox.slices, not active)
    showNativeArt(editBox.templateArt, not active)
    local api = planeAPI()
    if active then
        if not editBox.planeCard then
            local path, height, flags = editBox:GetFont()
            if type(path) == "string" then editBox.nativeFont = { path, height, flags } end
            api.SkinCard(editBox, { surface = "sunk", border = "lineStrong", radius = 4 })
            if editBox.HookScript then
                editBox:HookScript("OnEditFocusGained", function()
                    if planeActive() then
                        api.SetCardColors(editBox, "sunk", "accent")
                    end
                end)
                editBox:HookScript("OnEditFocusLost", function()
                    if planeActive() then
                        api.SetCardColors(editBox, "sunk", "lineStrong")
                    end
                end)
            end
        end
        setCardShown(editBox, true)
        if not editBox.planeNativeTextColor then
            local r, g, b, a = editBox:GetTextColor()
            if type(r) == "number" then editBox.planeNativeTextColor = { r, g, b, a } end
        end
        editBox:SetTextColor(color("text"))
        local font = api.Font("medium")
        if font and editBox.nativeFont then editBox:SetFont(font, EDITBOX_FONT_SIZE, "") end
        if editBox.placeholder then
            if font and editBox.placeholder.SetFont then
                editBox.placeholder:SetFont(font, EDITBOX_FONT_SIZE, "")
            end
            local r, g, b = color("text2")
            if r then
                editBox.placeholder:SetTextColor(r, g, b, 1)
            end
        end
    else
        setCardShown(editBox, false)
        if editBox.nativeFont then editBox:SetFont(unpack(editBox.nativeFont)) end
        if editBox.planeNativeTextColor then
            editBox:SetTextColor(unpack(editBox.planeNativeTextColor))
        end
        if editBox.placeholder then
            local mist2 = UI.Colors.mist2
            if editBox.placeholder.SetFont then
                editBox.placeholder:SetFont(UI.FontBodyItalic, EDITBOX_FONT_SIZE, "")
            end
            editBox.placeholder:SetTextColor(mist2[1], mist2[2], mist2[3], mist2[4] or 1)
        end
    end
end

--------------------------------------------------------------------------
-- Checkboxes: Forever's own checkbox-minimal/checkmark-minimal atlases keep their shape (Plane has none to
-- offer); only the checkmark and ring tint toward Plane's accent/line.
--------------------------------------------------------------------------

local function paintCheckbox(cb)
    if planeActive() then
        local r, g, b = color("accent")
        if r then
            cb.check:SetVertexColor(r, g, b, 1)
        end
        local br, bg, bb = color("text2")
        if br then
            cb.bg:SetVertexColor(br, bg, bb, 1)
        end
    else
        cb.check:SetVertexColor(1, 1, 1, 1)
        cb.bg:SetVertexColor(1, 1, 1, 1)
    end
end

--------------------------------------------------------------------------
-- The native tabs are dark even in light mode. Use Plane cards and untracked labels instead.
--------------------------------------------------------------------------

local nativeSelect = UI.SetPanelTabSelected
local function selectTab(tab, selected)
    if not (tab.planeCard and planeActive()) then
        nativeSelect(tab, selected)
        return
    end
    tab.selected = selected
    local surface = selected and "accentSoft" or (tab:IsMouseOver() and "hover" or "bg")
    planeAPI().SetCardColors(tab, surface, surface)
    tab.label:SetTextColor(color(selected and "accentText" or "text"))
    tab.indicator:SetShown(selected)
end
UI.SetPanelTabSelected = selectTab

local function paintTab(tab, opts)
    local active = planeActive()
    showNativeArt(opts.highlights, not active)
    showNativeArt(tab.mark, not active)
    if active then
        if not tab.planeCard then
            planeAPI().SkinCard(tab, { surface = "bg", border = "bg", radius = 4 })
            local line = tab:CreateTexture(nil, "ARTWORK")
            line:SetPoint("BOTTOMLEFT", 6, 0)
            line:SetPoint("BOTTOMRIGHT", -6, 0)
            line:SetHeight(2)
            tab.indicator = line
            local function hover()
                if planeActive() then selectTab(tab, tab.selected) end
            end
            tab:HookScript("OnEnter", hover)
            tab:HookScript("OnLeave", hover)
        end
        tab.Left:Hide()
        tab.Middle:Hide()
        tab.Right:Hide()
        tab.LeftActive:Hide()
        tab.MiddleActive:Hide()
        tab.RightActive:Hide()
        tab.label:ClearAllPoints()
        tab.label:SetPoint("CENTER")
        tab.indicator:SetColorTexture(color("accent"))
    elseif tab.indicator then
        tab.indicator:Hide()
    end
    setCardShown(tab, active)
    tab.label:SetShadowColor(0, 0, 0, active and 0 or 0.85)
    if active then
        tab.label:SetFont(planeAPI().Font("medium"), tab.isTop and 12 or 14, "")
    else
        tab.label:SetFont(UI.FontDisplay, 11, "")
    end
    tab.label:SetText(active and opts.text or opts.nativeText)
    tab.Refit()
    selectTab(tab, tab.selected or false)
end

--------------------------------------------------------------------------
-- Scrollbar: the gilded chamfered thumb and dark channel tint toward Plane's accent/track.
--------------------------------------------------------------------------

local function paintScroll(scroll)
    local active = planeActive()
    if scroll.channel then
        if active then
            local r, g, b = color("track")
            if r then
                scroll.channel:SetVertexColor(r, g, b, 1)
            end
        else
            scroll.channel:SetVertexColor(1, 1, 1, 1)
        end
    end
    local bar = scroll.ScrollBar
    local thumb = bar and (bar.ThumbTexture or (bar.GetThumbTexture and bar:GetThumbTexture()))
    if thumb then
        if active then
            local r, g, b = color("accent")
            if r then
                thumb:SetVertexColor(r, g, b, 1)
            end
        else
            thumb:SetVertexColor(1, 1, 1, 1)
        end
    end
end

--------------------------------------------------------------------------
-- Window chrome: Forever's gilded portrait-frame metal and crest give way to a plain Plane card behind the
-- whole window; the native close button (the one field Main.lua reads off this call) is untouched.
--------------------------------------------------------------------------

local CHROME_BORDER_PIECES = {
    "TopLeftCorner", "TopRightCorner", "BottomLeftCorner", "BottomRightCorner",
    "TopEdge", "BottomEdge", "LeftEdge", "RightEdge",
}
local TITLE_FONT_SIZE = 13

local function paintWindowChrome(main)
    local active = planeActive()
    showNativeArt(main.crest, not active)
    if main.chrome then
        for _, key in ipairs(CHROME_BORDER_PIECES) do
            showNativeArt(rawget(main.chrome, key), not active)
        end
    end
    if active then
        local api = planeAPI()
        if not main.planeCard then
            api.SkinCard(main, { surface = "bg", border = "line", radius = 10, shadow = true })
        end
        setCardShown(main, true)
        if main.titleText then
            local r, g, b = color("accent")
            if r then
                main.titleText:SetTextColor(r, g, b, 1)
            end
            local font = api.Font("semibold")
            if font and main.titleText.SetFont then
                main.titleText:SetFont(font, TITLE_FONT_SIZE, "")
            end
            if main.titleText.SetShadowColor then
                main.titleText:SetShadowColor(0, 0, 0, 0)
            end
        end
    else
        setCardShown(main, false)
        if main.titleText then
            local gold = UI.Colors.gold
            main.titleText:SetTextColor(gold[1], gold[2], gold[3], gold[4] or 1)
            if main.titleText.SetFont then
                main.titleText:SetFont(UI.FontDisplay, TITLE_FONT_SIZE, "")
            end
            if main.titleText.SetShadowColor then
                main.titleText:SetShadowColor(0, 0, 0, 0.85)
            end
        end
    end
end

--------------------------------------------------------------------------
-- Main window only. The native header is a painting, while Plane puts
-- navigation inside the window, directly beneath the title and sync time.
--------------------------------------------------------------------------
local function paintMain(main, parts)
    local active = planeActive()
    showNativeArt(parts.art, not active)
    main.closeBtn:SetShown(not active)
    parts.close:SetShown(active)
    local title, freshness, options = main.titleText, main.freshness, main.optionsBtn
    options:ClearAllPoints()
    title:ClearAllPoints()
    freshness:ClearAllPoints()
    parts.first:ClearAllPoints()
    main.viewAsBanner:ClearAllPoints()
    title:SetShadowColor(0, 0, 0, active and 0 or 0.85)
    freshness:SetShadowColor(0, 0, 0, active and 0 or 0.85)
    if active then
        parts.header:SetHeight(56)
        title:SetText("SideQuest")
        title:SetTextColor(color("text"))
        title:SetFont(planeAPI().Font("semibold"), 16, "")
        title:SetPoint("TOPLEFT", main, "TOPLEFT", 20, -10)
        options:SetPoint("RIGHT", parts.close, "LEFT", -6, 0)
        freshness:SetPoint("RIGHT", options, "LEFT", -16, 0)
        parts.first:SetPoint("TOPLEFT", main, "TOPLEFT", parts.inset, -38)
        main.viewAsBanner:SetWidth(380)
        main.viewAsBanner:SetPoint("TOP", main, "TOP", -8, -4)
    else
        parts.header:SetHeight(78)
        title:SetText(parts.title)
        title:SetPoint("TOPLEFT", main, "TOPLEFT", 60, -1)
        title:SetPoint("TOPRIGHT", main, "TOPRIGHT", -60, -1)
        options:SetPoint("TOPRIGHT", parts.header, "TOPRIGHT", -12, -8)
        freshness:SetPoint("RIGHT", parts.scrim, "RIGHT", -8, 0)
        parts.first:SetPoint("TOPLEFT", main, "BOTTOMLEFT", parts.inset, 2)
        main.viewAsBanner:SetWidth(420)
        main.viewAsBanner:SetPoint("TOP", parts.header, "TOP", 0, -8)
    end
    freshness:SetShown(not active or not main.viewAsBanner:IsShown())
end

--------------------------------------------------------------------------
-- Dispatch
--------------------------------------------------------------------------

-- Reuse the owner's rim so pooled loot, quality tints and visibility stay in sync.
local function paintItem(icon, opts)
    local api, rim = planeAPI(), opts.rim
    if planeActive() and api.SkinIcon then
        if not icon.planeItem then
            icon.planeItem = api.SkinIcon(icon:GetParent(), icon, nil, { rim = not rim, crop = not opts.atlas })
            if rim then
                rim:SetTexture(api.Texture("iconRim"))
                rim:ClearAllPoints()
                rim:SetAllPoints(icon)
            end
        end
    elseif icon.planeItem then
        icon.planeItem:Restore()
        icon.planeItem = nil
        if rim then
            rim:SetTexture(UI.MediaTex .. "IconFrame")
            rim:ClearAllPoints()
            rim:SetSize(opts.size, opts.size)
            rim:SetPoint("CENTER", icon)
        end
    end
end

local PAINTERS = {
    item = paintItem,
    chamber = paintChamber,
    ribbon = paintRibbon,
    subheading = paintSubHeading,
    button = paintButton,
    editbox = paintEditBox,
    checkbox = paintCheckbox,
    tab = paintTab,
    scroll = paintScroll,
    windowchrome = paintWindowChrome,
    main = paintMain,
}

--- Called once by each UI/Skin.lua builder right after it finishes a widget. `kind` picks the painter above;
-- `opts` carries whatever that painter needs that Skin.lua already knows (a label's font size, say) and
-- isn't otherwise readable off the widget. A no-op, with no registry entry and no closure allocated, for the
-- vast majority of players who never installed SideQuestPlane: OptionalDeps guarantees it's already loaded
-- (or not) by the time any widget is ever built, so availability can only go from false to false for the
-- rest of the session once it's checked here.
function UI.ApplyPlaneSkin(kind, widget, opts)
    if not planeAvailable() then
        return
    end
    local paint = PAINTERS[kind]
    if not paint then
        return
    end
    ensurePlaneHook()
    remember(widget, function(w)
        paint(w, opts or {})
    end)
end

return UI
