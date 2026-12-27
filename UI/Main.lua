-- Main.lua: the window, its navigation, and keeping pages fresh.
--
-- The layout: a header plate across the top, a sidebar on the left
-- with section headings over its tabs, and the page in an inset well on the
-- right. A grabber in the corner resizes the window (shift: scales it), its
-- top-left corner staying put either way.

local _, NS = ...
local PGM = NS.PGM
local C = PGM.C
local UI = PGM.UI
local W = UI.W

-- WIDTH and HEIGHT are the smallest the window goes: every page is laid out
-- for at least that.
local WIDTH, HEIGHT, SIDE_W, SIDE_ICONS = 1020, 660, 210, 48

-- Sidebar sections, in order. A page not listed lands in the last one.
local NAV = {
    { heading = "Guild",   ids = { "overview", "roster", "activity", "professions", "notes" } },
    { heading = "Raiding", ids = { "teams", "raids", "loot" } },
    { heading = "Groups",  ids = { "groups", "free", "chat", "keys" } },   -- the group finder (Groups\)
    { heading = "Records", ids = { "log", "users", "bulk", "settings" } },
}

local NAV_ICONS = {
    overview    = "Interface\\Icons\\INV_Misc_Spyglass_03",
    roster      = "Interface\\Icons\\Achievement_GuildPerk_EverybodysFriend",
    professions = "Interface\\Icons\\Trade_BlackSmithing",
    notes       = "Interface\\Icons\\INV_Misc_Note_01",
    activity    = "Interface\\Icons\\INV_Misc_PocketWatch_02",
    teams       = "Interface\\Icons\\INV_Misc_GroupNeedMore",
    raids       = "Interface\\Icons\\Achievement_Boss_Ragnaros",
    loot        = "Interface\\Icons\\INV_Misc_Bag_10",
    log         = "Interface\\Icons\\INV_Scroll_03",
    users       = "Interface\\Icons\\INV_Misc_GroupLooking",
    bulk        = "Interface\\Icons\\Ability_Warrior_RallyingCry",
    settings    = "Interface\\Icons\\Trade_Engineering",
}

UI.tabs = {}
UI.order = {}

-- Pages register themselves: { id, label, build(panel), refresh(panel) }.
-- A module's page adds module = true (it goes under a "Modules" heading)
-- and its own sidebar icon.
function UI:AddTab(tab)
    self.tabs[tab.id] = tab
    table.insert(self.order, tab.id)
    -- A module loading after the window was built: lay the sidebar out again.
    if self.frame then self:BuildNav() end
end

-- The biggest scale at which the whole window fits on screen. Bigger, and
-- the game keeps it on screen by pushing its top past the edge, where the
-- header can't be grabbed to move it.
local function maxScale()
    local w, h = UIParent:GetWidth(), UIParent:GetHeight()
    if not (w and h and w > 0 and h > 0) then return 1.6 end
    local fw, fh = WIDTH, HEIGHT
    if UI.frame then fw, fh = UI.frame:GetWidth() or WIDTH, UI.frame:GetHeight() or HEIGHT end
    return math.max(0.6, math.min(1.6, w * 0.98 / fw, h * 0.98 / fh))
end

-- A scale that fits: the one asked for, or the biggest that fits.
function UI:FitScale(scale)
    return math.min(scale or 1, maxScale())
end

local function savePosition(f)
    local point, _, relPoint, x, y = f:GetPoint()
    PandyGuildDB.window = { point, relPoint, x, y }
end

-- The size picked with the grabber, never under the smallest.
local function savedSize()
    local s = PandyGuildDB.windowSize
    local w, h = s and tonumber(s[1]), s and tonumber(s[2])
    return math.max(WIDTH, w or WIDTH), math.max(HEIGHT, h or HEIGHT)
end

-- A new scale with the top-left corner where it was on screen. A window
-- placed by its centre (or anything else) grows from there, and a scale
-- dragged in the corner pulled the window around under the cursor.
local function scaleInPlace(f, scale)
    local left, top = f:GetLeft(), f:GetTop()
    local old = f:GetEffectiveScale()
    f:SetScale(scale)
    if not (left and top) then return end
    local new = f:GetEffectiveScale()
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left * old / new, top * old / new)
end

-- The scale from Settings, or after the screen changed.
function UI:SetWindowScale(scale)
    local f = self.frame
    if not f then return end
    self:HideSecure()
    scaleInPlace(f, self:FitScale(scale))
    savePosition(f)
    self:Fire("MOVED")
end

-- An icon path the client actually has, or nil (so a wrong guess shows
-- nothing rather than a green square).
local function knownIcon(path)
    if not path then return nil end
    if GetFileIDFromPath and not GetFileIDFromPath(path) then return nil end
    return path
end

local function navTab(parent, id, label, iconPath)
    local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
    b:SetHeight(28)
    W.Backdrop(b, C.side, C.side, 1)
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.06)
    -- The selected page gets an accent bar down its left edge.
    b.mark = b:CreateTexture(nil, "ARTWORK")
    b.mark:SetPoint("TOPLEFT", 1, -1)
    b.mark:SetPoint("BOTTOMLEFT", 1, 1)
    b.mark:SetWidth(3)
    b.mark:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 1)
    local icon = knownIcon(iconPath or NAV_ICONS[id])
    if icon then
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetSize(16, 16)
        b.icon:SetTexture(icon)
        b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    end
    b.fs = W.FS(b, 13, C.text2)
    -- Icons only: the label moves to a tooltip. A page with no icon on this
    -- client keeps its first letter, so its button isn't blank.
    function b:SetCollapsed(on)
        self.collapsed = on
        self:SetWidth((on and SIDE_ICONS or SIDE_W) - 22)
        if self.icon then
            self.icon:ClearAllPoints()
            if on then self.icon:SetPoint("CENTER") else self.icon:SetPoint("LEFT", 10, 0) end
        end
        self.fs:ClearAllPoints()
        if on then
            self.fs:SetPoint("CENTER")
            self.fs:SetText(self.icon and "" or label:sub(1, 1))
        else
            self.fs:SetPoint("LEFT", self.icon and 34 or 12, 0)
            self.fs:SetText(label .. (self.suffix or ""))
        end
    end
    -- A count after the label, such as unread notes.
    function b:SetSuffix(text)
        if text == self.suffix then return end
        self.suffix = text
        if not self.collapsed then self.fs:SetText(label .. (text or "")) end
    end
    b:SetScript("OnEnter", function(s)
        if not s.collapsed then return end
        GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
        GameTooltip:SetText(label, 1, 1, 1)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    function b:SetSelected(on)
        if on then
            W.AccentFill(self, 0.16)
            self:SetBackdropBorderColor(C.accent[1] * 0.45, C.accent[2] * 0.45, C.accent[3] * 0.45, 1)
            self.fs:SetTextColor(C.text[1], C.text[2], C.text[3])
            self.mark:Show()
            if self.icon then self.icon:SetDesaturated(false) self.icon:SetAlpha(1) end
        else
            self:SetBackdropColor(C.side[1], C.side[2], C.side[3], 1)
            self:SetBackdropBorderColor(C.side[1], C.side[2], C.side[3], 1)
            self.fs:SetTextColor(C.text2[1], C.text2[2], C.text2[3])
            self.mark:Hide()
            -- With no label beside them, grey icons are hard to tell apart.
            if self.icon then
                self.icon:SetDesaturated(not self.collapsed)
                self.icon:SetAlpha(self.collapsed and 0.85 or 0.7)
            end
        end
    end
    b:SetScript("OnClick", function() UI:Show(id) end)
    return b
end

-- The sidebar: each section's heading over its tabs. A page not in NAV
-- lands in the last section, or under "Modules" if a module added it. A page
-- whose hidden() says so is left out (the group finder, when switched off).
-- Run again whenever a page is added or hidden, reusing its buttons. Collapsed
-- to icons, a line stands where each heading was, so nothing changes height.
function UI:BuildNav()
    local f = self.frame
    local side = f.side
    local collapsed = PGM.opt("navCollapsed")
    local sections, placed = {}, {}
    for _, sec in ipairs(NAV) do
        local ids = {}
        for _, id in ipairs(sec.ids) do
            ids[#ids + 1] = id
            placed[id] = true
        end
        sections[#sections + 1] = { heading = sec.heading, ids = ids }
    end
    local modules = { heading = "Modules", ids = {} }
    for _, id in ipairs(self.order) do
        if not placed[id] then
            local ids = self.tabs[id].module and modules.ids or sections[#sections].ids
            ids[#ids + 1] = id
        end
    end
    sections[#sections + 1] = modules

    f.navButtons = f.navButtons or {}
    f.navHeads = f.navHeads or {}
    f.navLines = f.navLines or {}
    for _, h in ipairs(f.navHeads) do h:Hide() end
    for _, l in pairs(f.navLines) do l:Hide() end
    local function shown(id)
        local tab = self.tabs[id]
        return tab ~= nil and not (tab.hidden and tab.hidden())
    end
    for id, b in pairs(f.navButtons) do b:SetShown(shown(id)) end
    local y, heads = -12, 0
    for _, sec in ipairs(sections) do
        local any = false
        for _, id in ipairs(sec.ids) do if shown(id) then any = true end end
        if any then
            heads = heads + 1
            local h = f.navHeads[heads] or W.Heading(side, "", 10)
            f.navHeads[heads] = h
            h:SetText(sec.heading:upper())
            h:ClearAllPoints()
            h:SetPoint("TOPLEFT", 14, y)
            h:SetShown(not collapsed)
            -- The first heading's place belongs to the collapse button.
            if collapsed and heads > 1 then
                local l = f.navLines[heads] or W.Divider(side)
                f.navLines[heads] = l
                l:ClearAllPoints()
                l:SetPoint("TOPLEFT", 11, y - 5)
                l:SetPoint("TOPRIGHT", -11, y - 5)
                l:Show()
            end
            y = y - 17
            for _, id in ipairs(sec.ids) do
                local tab = self.tabs[id]
                if shown(id) then
                    local b = f.navButtons[id] or navTab(side, id, tab.label, tab.icon)
                    f.navButtons[id] = b
                    b:ClearAllPoints()
                    b:SetPoint("TOPLEFT", 11, y)
                    b:SetCollapsed(collapsed)
                    b:SetSelected(id == self.current)
                    y = y - 30
                end
            end
            y = y - 10
        end
    end
end

-- The sidebar's width, its collapse button and footer, and its tabs.
local function layoutSide(f)
    local collapsed = PGM.opt("navCollapsed")
    f.side:SetWidth(collapsed and SIDE_ICONS or SIDE_W)
    local toggle = f.navToggle
    toggle:ClearAllPoints()
    if collapsed then toggle:SetPoint("TOP", 0, -8) else toggle:SetPoint("TOPRIGHT", -8, -8) end
    toggle:SetLabel(collapsed and ">" or "<")
    toggle.tip = collapsed and "Show the full menu" or "Collapse the menu to icons, for a wider page"
    f.foot:SetShown(not collapsed)
    f.footLine:SetShown(not collapsed)
    UI:BuildNav()
end

-- The page's edge moves, so what's placed over it by position goes back too,
-- and what fits its width to the page is drawn again. Next frame, once the
-- page has its new size.
function UI:ToggleNav()
    PGM.setOpt("navCollapsed", not PGM.opt("navCollapsed"))
    if not self.frame then return end
    self:HideSecure()
    layoutSide(self.frame)
    C_Timer.After(0, function()
        self:Fire("MOVED")
        self:Refresh()
    end)
end

function UI:Create()
    if self.frame then return self.frame end
    local f = CreateFrame("Frame", "PandyGuildManagementFrame", UIParent, "BackdropTemplate")
    self.frame = f
    f:SetSize(savedSize())
    local pos = PandyGuildDB.window
    if pos then f:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4]) else f:SetPoint("CENTER") end
    f:SetScale(UI:FitScale(PGM.opt("scale")))
    f:SetFrameStrata("HIGH")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    if f.SetDontSavePosition then f:SetDontSavePosition(true) end
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    -- Moved by hand, from where the cursor is against where the window was
    -- when the drag started. The client's own StartMoving keeps its idea of
    -- the window's place, which goes stale after a /pgm reset or a rescale:
    -- the window jumped and then trailed the cursor.
    local mover = CreateFrame("Frame", nil, f)
    mover:Hide()
    mover:SetScript("OnUpdate", function(s)
        local scale = f:GetEffectiveScale()
        local cx, cy = GetCursorPosition()
        local x = s.left + cx / scale - s.cx
        local y = s.top + cy / scale - s.cy
        local sw = UIParent:GetWidth() * UIParent:GetEffectiveScale() / scale
        local sh = UIParent:GetHeight() * UIParent:GetEffectiveScale() / scale
        x = math.max(0, math.min(x, sw - f:GetWidth()))
        y = math.min(sh, math.max(y, f:GetHeight()))
        f:ClearAllPoints()
        f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, y)
    end)
    f:SetScript("OnDragStart", function()
        UI:HideSecure()
        local scale = f:GetEffectiveScale()
        local cx, cy = GetCursorPosition()
        mover.cx, mover.cy = cx / scale, cy / scale
        mover.left, mover.top = f:GetLeft(), f:GetTop()
        if mover.left and mover.top then mover:Show() end
    end)
    f:SetScript("OnDragStop", function()
        if not mover:IsShown() then return end
        mover:Hide()
        savePosition(f)
        UI:Fire("MOVED")
    end)
    W.Backdrop(f, C.bg, C.frame, 0.98)
    tinsert(UISpecialFrames, f:GetName())
    f:Hide()

    -- Header plate.
    local header = CreateFrame("Frame", nil, f, "BackdropTemplate")
    header:SetPoint("TOPLEFT", 15, -10)
    header:SetPoint("TOPRIGHT", -15, -10)
    header:SetHeight(54)
    W.Backdrop(header, C.panel, C.frame, 1)
    header:EnableMouse(true)
    header:RegisterForDrag("LeftButton")
    header:SetScript("OnDragStart", f:GetScript("OnDragStart"))
    header:SetScript("OnDragStop", f:GetScript("OnDragStop"))

    local portrait = W.FramedIcon(header, 42, "Interface\\AddOns\\PandyGuildManagement\\Media\\Logo")
    portrait:SetPoint("LEFT", 6, 0)

    local title = W.FS(header, 17, C.text)
    title:SetPoint("TOPLEFT", portrait, "TOPRIGHT", 10, -3)
    title:SetText(PGM.Hex(C.jade) .. "Pandy|r Guild & Groups")
    f.guildName = W.FS(header, 12, C.text2)
    f.guildName:SetPoint("BOTTOMLEFT", portrait, "BOTTOMRIGHT", 10, 4)
    f.guildName:SetWidth(420)

    f.statusTop = W.FS(header, 12, C.text, "RIGHT")
    f.statusTop:SetPoint("TOPRIGHT", -42, -10)
    f.statusTop:SetWidth(360)
    f.statusBottom = W.FS(header, 11, C.text3, "RIGHT")
    f.statusBottom:SetPoint("BOTTOMRIGHT", -42, 10)
    f.statusBottom:SetWidth(360)

    local close = W.Button(header, "X", 24, 24, C.text2)
    close:SetPoint("TOPRIGHT", -8, -8)
    close:HookScript("OnEnter", function(s) s:SetBackdropBorderColor(C.red[1], C.red[2], C.red[3], 1) s:SetAccent(C.red) end)
    close:HookScript("OnLeave", function(s) s:SetAccent(C.text2) end)
    close:SetScript("OnClick", function() f:Hide() end)

    -- Sidebar.
    local side = CreateFrame("Frame", nil, f, "BackdropTemplate")
    side:SetPoint("TOPLEFT", 16, -73)
    side:SetPoint("BOTTOMLEFT", 16, 17)
    W.Backdrop(side, C.side, C.frame, 1)

    f.side = side

    f.navToggle = W.Button(side, "<", 22, 18, C.text2)
    f.navToggle:SetScript("OnClick", function()
        GameTooltip:Hide()
        UI:ToggleNav()
    end)

    local foot = W.FS(side, 10, C.text3, "CENTER")
    foot:SetPoint("BOTTOM", 0, 12)
    foot:SetText("/pgm  -  v" .. PGM.VERSION)
    f.foot = foot
    local footLine = W.Divider(side)
    footLine:SetPoint("BOTTOMLEFT", 14, 30)
    footLine:SetPoint("BOTTOMRIGHT", -14, 30)
    f.footLine = footLine
    layoutSide(f)

    -- The page well.
    local main = CreateFrame("Frame", nil, f, "BackdropTemplate")
    main:SetPoint("TOPLEFT", side, "TOPRIGHT", 13, 0)
    main:SetPoint("BOTTOMRIGHT", -16, 17)
    W.Backdrop(main, C.panel, C.frame, 1)
    f.main = main
    f.content = CreateFrame("Frame", nil, main)
    f.content:SetPoint("TOPLEFT", 12, -12)
    f.content:SetPoint("BOTTOMRIGHT", -12, 12)

    -- The page fills the well again. While the window is being resized it
    -- keeps a fixed size instead, caught up a few times a second: pages that
    -- redraw on a new size (Activity redraws everything) would otherwise do
    -- it every frame of the drag.
    local function fillWell()
        f.content:ClearAllPoints()
        f.content:SetPoint("TOPLEFT", 12, -12)
        f.content:SetPoint("BOTTOMRIGHT", -12, 12)
    end
    local function pinPage()
        local w, h = main:GetWidth(), main:GetHeight()
        if not (w and h) then return end
        f.content:ClearAllPoints()
        f.content:SetPoint("TOPLEFT", 12, -12)
        f.content:SetSize(w - 24, h - 24)
    end

    -- Corner grabber: drag to resize, shift-drag to scale. The top-left
    -- corner stays where it is.
    local grab = CreateFrame("Button", nil, f)
    f.grab = grab
    grab:SetSize(16, 16)
    grab:SetPoint("BOTTOMRIGHT", -3, 3)
    grab:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grab:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grab:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grab:SetScript("OnEnter", function(s)
        GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
        GameTooltip:SetText("Drag to resize", 1, 1, 1)
        GameTooltip:AddLine("Shift-drag to scale everything instead.", C.text2[1], C.text2[2], C.text2[3])
        GameTooltip:Show()
    end)
    grab:SetScript("OnLeave", function() GameTooltip:Hide() end)
    grab:SetScript("OnMouseDown", function(s, button)
        if button ~= "LeftButton" then return end
        local left, top = f:GetLeft(), f:GetTop()
        if not (left and top) then return end
        GameTooltip:Hide()
        UI:HideSecure()
        f:ClearAllPoints()
        f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
        local x, yy = GetCursorPosition()
        s.dragging, s.x, s.y, s.since = true, x, yy, 0
        s.scaling = IsShiftKeyDown() and true or false
        s.scale, s.w, s.h, s.left, s.top = f:GetScale(), f:GetWidth(), f:GetHeight(), left, top
        if not s.scaling then pinPage() end
    end)
    grab:SetScript("OnUpdate", function(s, elapsed)
        if not s.dragging then return end
        local x, yy = GetCursorPosition()
        if s.scaling then
            local delta = ((x - s.x) - (yy - s.y)) / (2 * UIParent:GetEffectiveScale())
            scaleInPlace(f, math.max(0.6, math.min(maxScale(), s.scale + delta / 800)))
            return
        end
        -- Bigger down and to the right, never past the screen's edge.
        local es = f:GetEffectiveScale()
        local sw = UIParent:GetWidth() * UIParent:GetEffectiveScale() / es
        local sh = UIParent:GetHeight() * UIParent:GetEffectiveScale() / es
        local w = math.max(WIDTH, math.min(s.w + (x - s.x) / es, sw * 0.98, sw - s.left))
        local h = math.max(HEIGHT, math.min(s.h + (s.y - yy) / es, sh * 0.98, s.top))
        f:SetSize(w, h)
        s.since = s.since + (elapsed or 0)
        if s.since >= 0.15 then
            s.since = 0
            pinPage()
        end
    end)
    grab:SetScript("OnMouseUp", function(s)
        if not s.dragging then return end
        s.dragging = false
        if s.scaling then
            local scale = UI:FitScale(math.floor(f:GetScale() * 20 + 0.5) / 20)
            scaleInPlace(f, scale)
            PGM.setOpt("scale", scale)
        else
            local w, h = math.floor(f:GetWidth() + 0.5), math.floor(f:GetHeight() + 0.5)
            f:SetSize(w, h)
            PandyGuildDB.windowSize = (w > WIDTH or h > HEIGHT) and { w, h } or nil
            fillWell()
        end
        savePosition(f)
        -- Next frame, once the page has its new size.
        C_Timer.After(0, function()
            UI:Fire("MOVED")
            UI:Refresh()
        end)
    end)

    f:SetScript("OnShow", function()
        -- The screen may have changed since (resolution, UI scale).
        scaleInPlace(f, UI:FitScale(PGM.opt("scale")))
        PGM:RequestRoster()
        UI:Refresh()
    end)
    -- Closing the window closes the profile too, or the after-combat refresh
    -- would put the secure buttons back on screen with no window behind them.
    f:SetScript("OnHide", function() UI:HideProfile() end)
    return f
end

-- ============================================================
-- PAGES
-- ============================================================

function UI:Show(id)
    local f = self:Create()
    if UI.NotesCount then UI.NotesCount() end
    id = (id and self.tabs[id]) and id or self.current or "overview"
    -- A hidden page (the group finder, switched off) has no button, and
    -- isn't opened: the overview is.
    local asked = self.tabs[id]
    if asked and asked.hidden and asked.hidden() then id = "overview" end
    for tid, tab in pairs(self.tabs) do
        if tab.panel then tab.panel:SetShown(tid == id) end
        local b = f.navButtons[tid]
        if b then b:SetSelected(tid == id) end
    end
    local tab = self.tabs[id]
    if not tab.panel then
        tab.panel = CreateFrame("Frame", nil, f.content)
        tab.panel:SetAllPoints()
        tab.build(tab.panel)
    end
    tab.panel:Show()
    if self.current ~= id then
        UI:HideProfile()
        UI:HideSecure()
    end
    self.current = id
    -- Showing the window refreshes it (OnShow); only an open one needs it here.
    if f:IsShown() then self:Refresh() else f:Show() end
end

-- Back to the middle of the screen at normal size (/pgm reset), for a
-- window that ended up somewhere it can't be dragged back from.
function UI:ResetWindow()
    PandyGuildDB.window, PandyGuildDB.windowSize = nil, nil
    PGM.setOpt("scale", 1)
    local f = self.frame
    if f then
        f:SetSize(WIDTH, HEIGHT)
        f:ClearAllPoints()
        f:SetPoint("CENTER")
        f:SetScale(UI:FitScale(1))
        UI:Fire("MOVED")
    end
end

function UI:Toggle()
    local f = self:Create()
    if f:IsShown() then f:Hide() else self:Show() end
end

function UI:Refresh()
    local f = self.frame
    if not (f and f:IsShown()) then return end
    local key, name = PGM.GuildKey()
    local realm = key and key:match("%-(.+)$")
    f.guildName:SetText(name and (PGM.Hex(C.text) .. "<" .. name .. ">|r" .. (realm and ("  " .. realm) or ""))
        or "Not in a guild on this character")
    local g = PGM.GuildDB()
    if g and g.lastScan then
        local total, online = PGM:CountMembers()
        f.statusTop:SetText(("%s%d|r members   %s%d online|r"):format(PGM.Hex(C.text), total, PGM.Hex(C.jade), online))
        f.statusBottom:SetText("Roster read " .. PGM.AgoText(g.lastScan))
    else
        f.statusTop:SetText(key and "Reading the roster..." or "")
        f.statusBottom:SetText("")
    end
    local newer = PGM.UpdateAvailable and PGM:UpdateAvailable()
    if f.foot then
        f.foot:SetText("/pgm  -  v" .. PGM.VERSION
            .. (newer and ("  " .. PGM.Hex(C.amber) .. "(v" .. newer .. " is out)|r") or ""))
    end
    local tab = self.tabs[self.current]
    if tab and tab.panel and tab.refresh then tab.refresh(tab.panel) end
    if self.profile and self.profile:IsVisible() and self.RefreshProfile then self:RefreshProfile() end
    self.refreshedAt = GetTime()
end

-- Roster scans can arrive every few seconds; repaint at most twice a second.
local refreshQueued = false
local function queueRefresh()
    if refreshQueued then return end
    refreshQueued = true
    C_Timer.After(0.5, function()
        refreshQueued = false
        UI:Refresh()
    end)
end
-- For modules: repaint soon, after their own data changes.
function UI:QueueRefresh() queueRefresh() end
-- A roster read that changed nothing (ROSTER with false: most of them)
-- only moves "Roster read just now". The page is still redrawn once a
-- minute, for what counts time on it ("5m ago").
local QUIET_REDRAW = 60
PGM:On("ROSTER", function(changed)
    if changed == false and GetTime() - (UI.refreshedAt or 0) < QUIET_REDRAW then
        local f, g = UI.frame, PGM.GuildDB()
        if f and f:IsShown() and g and g.lastScan then
            f.statusBottom:SetText("Roster read " .. PGM.AgoText(g.lastScan))
        end
        return
    end
    queueRefresh()
end)
PGM:On("RAIDS", queueRefresh)
PGM:On("TEAMS", queueRefresh)
PGM:On("SYNC", queueRefresh)
PGM:On("ACTIVITY", queueRefresh)
PGM:On("LOG", queueRefresh)
PGM:On("AWAY", queueRefresh)
-- Unread guild notes, counted on the Notes tab.
local function notesCount()
    local b = UI.frame and UI.frame.navButtons and UI.frame.navButtons.notes
    if not (b and b.SetSuffix and PGM.UnreadNotes) then return end
    local n = PGM:UnreadNotes()
    b:SetSuffix(n > 0 and (PGM.Hex(C.jade) .. "  " .. n .. " new|r") or nil)
end
UI.NotesCount = notesCount
PGM:On("NOTES", function()
    notesCount()
    queueRefresh()
end)

-- UI-only messages (window moved, and so on).
local uiListeners = {}
function UI:On(msg, fn)
    uiListeners[msg] = uiListeners[msg] or {}
    table.insert(uiListeners[msg], fn)
end
function UI:Fire(msg, ...)
    for _, fn in ipairs(uiListeners[msg] or {}) do fn(...) end
end

-- ============================================================
-- SECURE BUTTONS
-- ============================================================

-- Promote, demote and remove are protected: an addon can only offer a secure
-- button that runs Blizzard's own /gpromote when you click it. A protected
-- frame inside our window would make the whole window protected, and then it
-- couldn't be closed in combat. So the secure buttons live in their own
-- holder parented to UIParent and are placed over the profile page by
-- position, never anchored to it.
function UI:SecureHolder()
    if self.secure then return self.secure end
    local h = CreateFrame("Frame", "PandyGuildManagementSecure", UIParent)
    h:SetSize(330, 26)
    h:SetFrameStrata("DIALOG")
    h:Hide()
    self.secure = h
    return h
end

-- holder: another secure holder to place (Bulk's), or the shared one.
function UI:PlaceSecure(anchor, holder)
    if InCombatLockdown() then return false end
    local left, bottom = anchor:GetLeft(), anchor:GetBottom()
    if not left or not bottom then return false end
    local h = holder or self:SecureHolder()
    local f = self.frame
    h:SetScale(f:GetEffectiveScale() / UIParent:GetEffectiveScale())
    h:ClearAllPoints()
    h:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", left, bottom)
    h:Show()
    return true
end

-- Hiding also disarms Remove, so it can never come back already armed.
function UI:HideSecure()
    if self.secure and not InCombatLockdown() then
        if self.DisarmRemove then self:DisarmRemove() end
        if self.secure:IsShown() then self.secure:Hide() end
    end
end

-- Combat lockdown starts right after this event, while it still allows it:
-- tuck the secure buttons away so they can't be left floating mid-fight.
PGM:RegisterEvent("PLAYER_REGEN_DISABLED", function() UI:HideSecure() end)
PGM:RegisterEvent("PLAYER_REGEN_ENABLED", function()
    if UI.profile and UI.profile:IsVisible() and UI.RefreshProfile then UI:RefreshProfile() end
end)

-- The holder is placed by screen position, so a UI scale or resolution
-- change leaves it in the wrong spot. Put it back where it belongs.
-- Resolution or UI scale changed: refit an open window, and put the secure
-- buttons back where their anchors now are.
local function replaceSecure()
    if UI.frame then scaleInPlace(UI.frame, UI:FitScale(PGM.opt("scale"))) end
    if InCombatLockdown() then return end
    UI:HideSecure()
    if UI.profile and UI.profile:IsVisible() and UI.RefreshProfile then UI:RefreshProfile() end
    UI:Fire("MOVED")   -- anything else placed by position goes back too
end
PGM:RegisterEvent("UI_SCALE_CHANGED", replaceSecure)
PGM:RegisterEvent("DISPLAY_SIZE_CHANGED", replaceSecure)
