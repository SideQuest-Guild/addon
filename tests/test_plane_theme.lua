-- tests/test_plane_theme.lua
-- The opt-in Plane theme (UI/PlaneTheme.lua): every shared Skin.lua builder reskins itself through Plane's
-- public API when SideQuestPlane is installed, enabled (IsActive) and selected (settings.theme == "plane"),
-- falls back to the native Forever look otherwise, and repaints already-built widgets in place on both a
-- settings.theme flip and Plane's own light/dark OnThemeChanged.

return function(h)
    --------------------------------------------------------------------------
    -- A small fake SideQuestPlane, implementing exactly API.lua's contract
    -- (ellesmere-plane/SideQuestPlane/API.lua) so these tests exercise the
    -- real integration surface without needing that addon's files loaded.
    --------------------------------------------------------------------------

    local listeners
    local FakePlane = { active = true, theme = "dark" }

    local PALETTES = {
        dark = {
            accent = { 0.40, 0.60, 1.00 }, accentText = { 1, 1, 1 }, accentSoft = { 0.30, 0.45, 0.80 },
            text = { 0.90, 0.90, 0.90 }, text2 = { 0.70, 0.70, 0.70 }, text3 = { 0.50, 0.50, 0.50 },
            bg = { 0.08, 0.08, 0.10 }, sunk = { 0.05, 0.05, 0.06 }, hover = { 0.12, 0.12, 0.15 },
            line = { 0.20, 0.20, 0.25 }, track = { 0.15, 0.15, 0.18 },
        },
        light = {
            accent = { 0.10, 0.30, 0.90 }, accentText = { 1, 1, 1 }, accentSoft = { 0.60, 0.70, 1.00 },
            text = { 0.10, 0.10, 0.10 }, text2 = { 0.30, 0.30, 0.30 }, text3 = { 0.55, 0.55, 0.55 },
            bg = { 0.95, 0.95, 0.97 }, sunk = { 0.90, 0.90, 0.92 }, hover = { 0.85, 0.85, 0.90 },
            line = { 0.80, 0.80, 0.82 }, track = { 0.85, 0.85, 0.88 },
        },
    }

    local nativeOnThemeChanged -- set once below; restored after the one test that overrides it

    function FakePlane.IsActive()
        return FakePlane.active
    end

    function FakePlane.Color(name)
        local c = PALETTES[FakePlane.theme][name]
        if c then
            return c[1], c[2], c[3]
        end
    end

    function FakePlane.Font(weight)
        return "Fake" .. (weight or "medium") .. "Font"
    end

    local function fakeShape(frame)
        local t = frame:CreateTexture(nil, "BACKGROUND")
        return {
            SetShown = function(_, shown) t:SetShown(shown) end,
            IsShown = function() return t:IsShown() end,
            SetColor = function(_, r, g, b, a) t:SetVertexColor(r, g, b, a or 1) end,
            tex = t,
        }
    end

    local function paintFakeCard(card)
        local r, g, b = FakePlane.Color(card.surface)
        if r then
            card.fill:SetColor(r, g, b, 1)
        end
        local br, bg, bb = FakePlane.Color(card.border)
        if br then
            card.edge:SetColor(br, bg, bb, 1)
        end
    end

    function FakePlane.SkinCard(frame, opts)
        opts = opts or {}
        local card = { surface = opts.surface or "bg", border = opts.border or "line" }
        card.fill = fakeShape(frame)
        card.edge = fakeShape(frame)
        if opts.shadow then
            card.shadow = fakeShape(frame)
        end
        frame.planeCard = card
        paintFakeCard(card)
        listeners[#listeners + 1] = function() paintFakeCard(card) end
        return frame
    end

    function FakePlane.SetCardColors(frame, surface, border)
        local card = frame.planeCard
        if not card then
            return
        end
        if surface then card.surface = surface end
        if border then card.border = border end
        paintFakeCard(card)
    end

    nativeOnThemeChanged = function(fn)
        listeners[#listeners + 1] = fn
    end
    FakePlane.OnThemeChanged = nativeOnThemeChanged

    local function installPlane(active, theme)
        listeners = listeners or {}
        FakePlane.active = active
        FakePlane.theme = theme or FakePlane.theme
        _G.SideQuestPlane = FakePlane
    end

    local function removePlane()
        _G.SideQuestPlane = nil
    end

    local function fresh()
        h.resetAddon()
        listeners = {}
        removePlane()
        SideQuestDB.settings.theme = "default"
    end

    --- The stub doesn't keep state behind SetVertexColor/SetTextColor (they fall back to a chainable no-op),
    -- so calls are tracked here instead of read back through a getter. Wrap *before* the call under test.
    local function trackCalls(region, methodName)
        local calls = {}
        local native = region[methodName]
        region[methodName] = function(self, ...)
            calls[#calls + 1] = { ... }
            if native then
                return native(self, ...)
            end
        end
        return calls
    end

    --------------------------------------------------------------------------
    -- This has to run before anything else in the file builds a single widget with Plane installed: Plane's
    -- own OnThemeChanged is hooked exactly once, the first time any widget is Plane-skinned, so it can only
    -- be observed being wired up the very first time that happens in this process.
    --------------------------------------------------------------------------

    h.test("plane theme: hooks Plane's own OnThemeChanged once, to repaint every Plane-skinned widget", function()
        fresh()
        local recorded
        FakePlane.OnThemeChanged = function(fn) recorded = fn end
        installPlane(true, "dark")
        SideQuestDB.settings.theme = "plane"

        local parent = CreateFrame("Frame")
        local chamber = SideQuest.UI.CreateChamber(parent)
        h.assertTrue(recorded ~= nil, "UI.ApplyPlaneSkin hooked Plane's OnThemeChanged on first use")
        h.assertTrue(not chamber.rim.tl:IsShown(), "chamber already wears Plane's look")

        -- Plane turning itself off mid-session (its own OnThemeChanged is also how Plane would tell a
        -- dependent addon its look no longer applies) should put the native rim straight back, driven by the
        -- registry-wide repaint (UI.RepaintTheme), not just this chamber's own card-fill listener.
        FakePlane.active = false
        recorded("dark")
        h.assertTrue(chamber.rim.tl:IsShown(), "registry repaint restores the native rim once Plane turns off")

        FakePlane.OnThemeChanged = nativeOnThemeChanged
    end)

    --------------------------------------------------------------------------
    -- Availability/activity
    --------------------------------------------------------------------------

    h.test("plane theme: unavailable and inactive with SideQuestPlane absent", function()
        fresh()
        h.assertTrue(not SideQuest.UI.PlaneAvailable(), "not available")
        h.assertTrue(not SideQuest.UI.PlaneActive(), "not active")
    end)

    h.test("plane theme: available but inactive until settings.theme is \"plane\"", function()
        fresh()
        installPlane(true, "dark")
        h.assertTrue(SideQuest.UI.PlaneAvailable(), "available once installed")
        h.assertTrue(not SideQuest.UI.PlaneActive(), "still inactive: not selected")
        SideQuestDB.settings.theme = "plane"
        h.assertTrue(SideQuest.UI.PlaneActive(), "active once selected")
    end)

    h.test("plane theme: selected but gracefully falls back while Plane itself is disabled", function()
        fresh()
        installPlane(false, "dark") -- installed, IsActive() false (disabled in the AddOns list)
        SideQuestDB.settings.theme = "plane"
        h.assertTrue(not SideQuest.UI.PlaneActive(), "inactive: Plane disabled")
    end)

    --------------------------------------------------------------------------
    -- Chamber
    --------------------------------------------------------------------------

    h.test("plane theme: a chamber keeps its native rim by default and picks up Plane's flat card when active", function()
        fresh()
        -- Plane has to be *available* before the chamber is built: UI.ApplyPlaneSkin only ever registers a
        -- widget the first time it's skinned, to cost nothing for players who never installed Plane at all
        -- (OptionalDeps means availability can't change mid-session in the real game either).
        installPlane(true, "dark")
        local parent = CreateFrame("Frame")
        local chamber = SideQuest.UI.CreateChamber(parent)
        h.assertTrue(chamber.fill:IsShown(), "native fill shown by default (not yet selected)")
        h.assertTrue(chamber.rim.tl:IsShown(), "native rim shown by default")
        h.assertTrue(chamber.planeCard == nil, "no Plane card built yet")

        SideQuestDB.settings.theme = "plane"
        SideQuest.UI.RepaintTheme()
        h.assertTrue(not chamber.fill:IsShown(), "native fill hidden once Plane is active")
        h.assertTrue(not chamber.rim.tl:IsShown(), "native rim hidden once Plane is active")
        h.assertTrue(chamber.planeCard ~= nil, "Plane card built")
        h.assertTrue(chamber.planeCard.fill:IsShown(), "Plane card fill shown")

        SideQuestDB.settings.theme = "default"
        SideQuest.UI.RepaintTheme()
        h.assertTrue(chamber.fill:IsShown(), "native fill shown again after switching back")
        h.assertTrue(not chamber.planeCard.fill:IsShown(), "Plane card fill hidden again")
    end)

    --------------------------------------------------------------------------
    -- Button
    --------------------------------------------------------------------------

    h.test("plane theme: a button swaps its chamfered art for a Plane card and back", function()
        fresh()
        installPlane(true, "dark")
        local parent = CreateFrame("Frame")
        local btn = SideQuest.UI.CreateButton(parent, "primary", "Go", 90, 24)
        h.assertTrue(btn.slices.left:IsShown(), "native slices shown by default (not yet selected)")

        SideQuestDB.settings.theme = "plane"
        SideQuest.UI.RepaintTheme()
        h.assertTrue(not btn.slices.left:IsShown(), "native slices hidden once Plane is active")
        h.assertTrue(btn.planeCard ~= nil, "Plane card built")
        h.assertEq(btn.planeCard.surface, "accentSoft", "accent text needs a contrasting surface")

        SideQuestDB.settings.theme = "default"
        SideQuest.UI.RepaintTheme()
        h.assertTrue(btn.slices.left:IsShown(), "native slices shown again")
    end)

    h.test("plane theme: a button's own hover paint still reflects Plane while active", function()
        fresh()
        installPlane(true, "dark")
        SideQuestDB.settings.theme = "plane"
        local parent = CreateFrame("Frame")
        local btn = SideQuest.UI.CreateButton(parent, "quiet", "Go", 90, 24)
        h.assertEq(btn.planeCard.surface, "sunk", "quiet, not hovered: sunk surface")
        btn:GetScript("OnEnter")()
        h.assertEq(btn.planeCard.surface, "hover", "hovering swaps to the hover surface")
        btn:GetScript("OnLeave")()
        h.assertEq(btn.planeCard.surface, "sunk", "leaving reverts to sunk")
    end)

    --------------------------------------------------------------------------
    -- Checkbox, tab
    --------------------------------------------------------------------------

    h.test("plane theme: a checkbox tints toward Plane's accent/line and back to white", function()
        fresh()
        installPlane(true, "dark")
        local parent = CreateFrame("Frame")
        local cb = SideQuest.UI.CreateCheckbox(parent)
        local checkCalls = trackCalls(cb.check, "SetVertexColor")

        SideQuestDB.settings.theme = "plane"
        SideQuest.UI.RepaintTheme()
        local ar, ag, ab = FakePlane.Color("accent")
        local last = checkCalls[#checkCalls]
        h.assertEq(last[1], ar, "checkmark tinted to accent (r)")
        h.assertEq(last[2], ag, "checkmark tinted to accent (g)")
        h.assertEq(last[3], ab, "checkmark tinted to accent (b)")

        SideQuestDB.settings.theme = "default"
        SideQuest.UI.RepaintTheme()
        last = checkCalls[#checkCalls]
        h.assertEq(last[1], 1, "checkmark back to white (r)")
        h.assertEq(last[2], 1, "checkmark back to white (g)")
        h.assertEq(last[3], 1, "checkmark back to white (b)")
    end)

    h.test("plane theme: a selected tab's label colours to Plane's accent through the wrapped SetPanelTabSelected", function()
        fresh()
        installPlane(true, "dark")
        SideQuestDB.settings.theme = "plane"
        local parent = CreateFrame("Frame")
        local tab = SideQuest.UI.CreatePanelTab(parent, "You")
        local labelCalls = trackCalls(tab.label, "SetTextColor")
        SideQuest.UI.SetPanelTabSelected(tab, true)
        local ar, ag, ab = FakePlane.Color("accentText")
        local last = labelCalls[#labelCalls]
        h.assertTrue(not tab.MiddleActive:IsShown(), "no native art under Plane")
        h.assertTrue(tab.planeCard.fill:IsShown())
        SideQuestDB.settings.theme = "default"
        SideQuest.UI.RepaintTheme()
        h.assertTrue(tab.MiddleActive:IsShown(), "restore native selection")
        h.assertTrue(not tab.planeCard.fill:IsShown())
        h.assertEq(last[1], ar, "selected tab label uses Plane's accent (r)")
        h.assertEq(last[2], ag, "selected tab label uses Plane's accent (g)")
        h.assertEq(last[3], ab, "selected tab label uses Plane's accent (b)")
    end)

    --------------------------------------------------------------------------
    -- Window chrome
    --------------------------------------------------------------------------

    h.test("plane theme: window chrome hides the crest/metal and gains a Plane card", function()
        fresh()
        installPlane(true, "dark")
        local main = CreateFrame("Frame")
        SideQuest.UI.ApplyWindowChrome(main, "Test")
        h.assertTrue(main.crest:IsShown(), "crest shown by default")

        SideQuestDB.settings.theme = "plane"
        SideQuest.UI.RepaintTheme()
        h.assertTrue(not main.crest:IsShown(), "crest hidden once Plane is active")
        h.assertTrue(main.planeCard ~= nil, "window gains a Plane card")
        h.assertTrue(main.planeCard.fill:IsShown(), "window card fill shown")
    end)

    --------------------------------------------------------------------------
    -- Body/display text (UI.RetextColor): not just the chrome UI.ApplyPlaneSkin reskins structurally, but
    -- every plain label Main.lua/BidPopup.lua/... build directly with C.mist/C.ink/... (the pale-body-text-
    -- on-a-light-card complaint).
    --------------------------------------------------------------------------

    h.test("plane theme: a plain C.mist body label reads Plane's text2, not its own pale mist, once selected", function()
        fresh()
        installPlane(true, "dark")
        local parent = CreateFrame("Frame")
        local label = SideQuest.UI.MakeFontString(parent, SideQuest.UI.FontBody, 12, SideQuest.UI.Colors.mist, "LEFT")
        local calls = trackCalls(label, "SetTextColor")

        SideQuestDB.settings.theme = "plane"
        SideQuest.UI.RepaintTheme()
        local r, g, b = FakePlane.Color("text2")
        local last = calls[#calls]
        h.assertEq(last[1], r, "mist body text recoloured to Plane's text2 (r)")
        h.assertEq(last[2], g, "mist body text recoloured to Plane's text2 (g)")
        h.assertEq(last[3], b, "mist body text recoloured to Plane's text2 (b)")

        SideQuestDB.settings.theme = "default"
        SideQuest.UI.RepaintTheme()
        last = calls[#calls]
        local mist = SideQuest.UI.Colors.mist
        h.assertEq(last[1], mist[1], "back to SideQuest's own mist once deselected (r)")
    end)

    h.test("plane theme: a label never installed Plane isn't touched at all isn't retexted once selected later", function()
        fresh()
        -- Built with no SideQuestPlane global at all: UI.PlaneAvailable() is false, so makeFontString never
        -- calls UI.RetextColor and this label never enters the registry.
        local parent = CreateFrame("Frame")
        local label = SideQuest.UI.MakeFontString(parent, SideQuest.UI.FontBody, 12, SideQuest.UI.Colors.mist, "LEFT")
        local calls = trackCalls(label, "SetTextColor")

        installPlane(true, "dark")
        SideQuestDB.settings.theme = "plane"
        SideQuest.UI.RepaintTheme()
        h.assertEq(#calls, 0, "never registered, so a later repaint never touches this label's colour")
    end)

    h.test("plane theme: an unmapped colour (a fill, not a text token) is left exactly as Skin.lua drew it", function()
        fresh()
        installPlane(true, "dark")
        local parent = CreateFrame("Frame")
        -- UI.Colors.night is a chamber *fill* colour, never one of makeFontString's text names.
        local label = SideQuest.UI.MakeFontString(parent, SideQuest.UI.FontBody, 12, SideQuest.UI.Colors.night, "LEFT")
        local calls = trackCalls(label, "SetTextColor")
        SideQuestDB.settings.theme = "plane"
        SideQuest.UI.RepaintTheme()
        h.assertEq(#calls, 0, "an unmapped colour is never recoloured or registered")
    end)

    --------------------------------------------------------------------------
    -- Options panel
    --------------------------------------------------------------------------

    h.test("plane theme: the options checkbox only appears when SideQuestPlane is installed", function()
        fresh()
        SideQuest.UI.Options.category = nil
        WowStub.FireEvent("ADDON_LOADED", "SideQuest")
        local layout = SettingsPanel:GetLayout(SideQuest.UI.Options.category)
        local found = false
        for _, initializer in ipairs(layout.initializers) do
            local setting = initializer.setting
            if setting and setting:GetVariable() == "SIDEQUEST_PLANE_THEME" then
                found = true
            end
        end
        h.assertTrue(not found, "no Plane checkbox without SideQuestPlane installed")
    end)

    h.test("guild window: Options switches both rows of tabs in place and shares the Settings preference", function()
        fresh()
        installPlane(true, "dark")
        local ui = SideQuest.UI
        ui.Options.category, ui.main = nil, nil
        WowStub.FireEvent("ADDON_LOADED", "SideQuest")
        ui.Show()
        ui.ShowTab("News")
        local main, section = ui.main, ui.tabButtons.Guild
        local page = main.pageButtons.News
        local plane = {
            checked = function()
                if not (ui.menu and ui.menu:IsShown()) then main.optionsBtn:GetScript("OnClick")(main.optionsBtn) end
                for _, row in ipairs(ui.menu.rows) do
                    if row.text:GetText() == "Use the Plane theme" then return row.mark:GetChecked() end
                end
            end,
            click = function()
                if not (ui.menu and ui.menu:IsShown()) then main.optionsBtn:GetScript("OnClick")(main.optionsBtn) end
                assert(WowStub.PickMenu("Use the Plane theme"))
            end,
        }
        h.assertTrue(not plane.checked())
        local original = section.label:GetText()
        local primary, secondary = trackCalls(section.label, "SetFont"), trackCalls(page.label, "SetFont")
        plane.click()
        h.assertTrue(plane.checked() and ui.PlaneActive() and section.indicator:IsShown() and page.indicator:IsShown())
        h.assertEq(section.label:GetText(), "Guild")
        h.assertEq(primary[#primary][1], FakePlane.Font("medium"))
        h.assertTrue(primary[#primary][2] > secondary[#secondary][2], "section titles stand out from page labels")
        h.assertEq(ui.activeTab, "News")
        plane.click()
        h.assertEq(SideQuestDB.settings.theme, "default")
        h.assertEq(section.label:GetText(), original)
        h.assertEq(primary[#primary][1], ui.FontDisplay)
        h.assertTrue(section.MiddleActive:IsShown() and page.MiddleActive:IsShown())
        main.optionsBtn:GetScript("OnClick")(main.optionsBtn)
        assert(WowStub.PickMenu("All settings"))
        h.assertEq(WowStub.openedSettingsCategoryID, ui.Options.category:GetID())
        main:Hide()
        removePlane()
    end)

    h.test("Reserves tabs: the open one uses Plane's accent, and the native gold without Plane", function()
        fresh()
        installPlane(true, "dark")
        SideQuestDB.settings.theme = "plane"
        local ui = SideQuest.UI
        ui.main = nil
        ui.Show()
        ui.ShowTab("Reserves")
        local tab = ui.panels.Reserves.strip.tabs.rules
        local text, line = trackCalls(tab.label, "SetTextColor"), trackCalls(tab.on, "SetColorTexture")
        WowStub.ReservesTab("rules")
        h.assertEq(text[#text][1], (FakePlane.Color("accentText")))
        h.assertEq(line[#line][1], (FakePlane.Color("accent")))
        WowStub.ReservesTab("options")
        h.assertEq(text[#text][1], (FakePlane.Color("text2")))
        removePlane()
        WowStub.ReservesTab("rules")
        h.assertEq(text[#text][1], ui.Colors.goldHi[1])
        h.assertEq(line[#line][1], ui.Colors.goldHi[1])
        ui.main:Hide()
    end)

    h.test("plane theme: the options checkbox saves settings.theme and fires a repaint", function()
        fresh()
        installPlane(true, "dark")
        SideQuest.UI.Options.category = nil
        WowStub.FireEvent("ADDON_LOADED", "SideQuest")
        local layout = SettingsPanel:GetLayout(SideQuest.UI.Options.category)
        local setting
        for _, initializer in ipairs(layout.initializers) do
            local s = initializer.setting
            if s and s:GetVariable() == "SIDEQUEST_PLANE_THEME" then
                setting = s
            end
        end
        h.assertTrue(setting ~= nil, "Plane checkbox registered once SideQuestPlane is installed")
        h.assertEq(setting:GetValue(), false, "off by default")

        local parent = CreateFrame("Frame")
        local chamber = SideQuest.UI.CreateChamber(parent)
        setting:SetValue(true)
        h.assertEq(SideQuestDB.settings.theme, "plane", "setting saved")
        h.assertTrue(chamber.planeCard ~= nil and chamber.planeCard.fill:IsShown(),
            "flipping the checkbox repaints an already-built chamber immediately")

        setting:SetValue(false)
        h.assertEq(SideQuestDB.settings.theme, "default", "setting saved back")
        h.assertTrue(not chamber.planeCard.fill:IsShown(), "chamber reverts immediately")
    end)
end
