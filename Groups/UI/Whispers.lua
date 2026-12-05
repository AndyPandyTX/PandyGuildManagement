-- Whispers.lua (UI): the Whispers window, on WoW Forever only. A small
-- window of its own with a row for each person who whispered while my
-- group was listed: by class, then level, then who came first. Click a row
-- to open their whispers (and my replies) under it. Invite, Reply and
-- dismiss sit on the row; right-click for the rest. It opens by itself for
-- someone new (never in combat) unless that's unticked, and stays where
-- it's dragged. Escape doesn't close it: it's there to be glanced at while
-- the group fills.

local _, NS = ...
local G = NS.G
local PGM = G.PGM
if not (PGM.IS_FOREVER and G.WhisperRows) then return end

local C = PGM.C
local UI = PGM.UI
local W = UI.W
local GU = G.UI

local INVITE_AGAIN = 90   -- seconds before Invited offers Again
local frame

local function age(s)
    s = math.max(0, math.floor(s))
    if s < 60 then return "now" end
    return math.floor(s / 60) .. "m"
end

local function who(p)
    if C_FriendList and C_FriendList.SendWho then pcall(C_FriendList.SendWho, 'n-"' .. p.short .. '"') end
end

local function menu(owner, p)
    local entries = {
        { p.open and "Close whispers" or "Open whispers", function() G:WhisperToggle(p.key) end },
        { "Reply", function() G:WhisperReply(p.key) end },
        { "Invite", function() G:WhisperInvite(p.key) end },
        { "Who is this?", function() who(p) end },
    }
    if p.rec and p.rec.guid then
        entries[#entries + 1] = { "Profile", function() UI:OpenProfile(p.rec.guid) end }
    end
    entries[#entries + 1] = { divider = true }
    entries[#entries + 1] = { "Dismiss", function() G:WhisperDismiss(p.key) end }
    W.Menu(owner, p.short, entries)
end

-- full: with a guildie's "alt of Main", for the tooltip. The row has room
-- for the name alone (two words each, on WoW Forever).
local function nameText(p, full)
    if p.rec then return full and G.WhoText(p.rec) or PGM.ColorName(p.rec) end
    local c = p.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[p.class]
    return c and (PGM.Hex({ c.r, c.g, c.b }) .. p.short .. "|r") or p.short
end

local function onEnter(r)
    local it = r.it
    if not it then return end
    GameTooltip:SetOwner(r, "ANCHOR_RIGHT")
    if it.line then
        GameTooltip:SetText(it.mine and "You" or it.p.short)
        GameTooltip:AddLine(it.full, 1, 1, 1, true)
        GameTooltip:Show()
        return
    end
    GameTooltip:SetText(nameText(it, true))
    local what = {}
    if it.level then what[#what + 1] = "Level " .. it.level end
    if it.className then what[#what + 1] = it.className end
    if it.role then what[#what + 1] = G.RoleText(it.role, true) end
    GameTooltip:AddLine(#what > 0 and table.concat(what, " ") or "Class and level not known yet", 0.7, 0.73, 0.77, true)
    if not it.level then
        GameTooltip:AddLine("No level: they haven't said it. Right-click, Who is this? asks the game.", 0.5, 0.52, 0.56, true)
    end
    local newest = it.msgs[#it.msgs]
    if newest then GameTooltip:AddLine((newest.mine and "You: " or "") .. newest.text, 1, 1, 1, true) end
    GameTooltip:AddLine(("First whispered %s."):format(GetTime() - it.first < 60 and "just now" or (age(GetTime() - it.first) .. " ago")),
        0.5, 0.52, 0.56)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Click: " .. (it.open and "close" or "open") .. " their whispers.  Right-click: more.", 0.5, 0.52, 0.56, true)
    GameTooltip:AddLine("Shift-click: who is this?  Ctrl-click: invite.", 0.5, 0.52, 0.56, true)
    GameTooltip:Show()
end

local PERSON = { "arrow", "name", "level", "class", "role", "count", "age", "invite", "reply", "x" }
local LINE = { "when", "text" }

local function buildRow(list)
    local r = W.Row(list)
    r.arrow = W.FS(r, 12, C.text3)
    r.arrow:SetPoint("LEFT", 6, 0)
    r.arrow:SetWidth(12)
    r.name = W.FS(r, 12, C.text)
    r.name:SetPoint("LEFT", 20, 0)
    r.name:SetWidth(150)
    r.level = W.FS(r, 12, C.text, "RIGHT")
    r.level:SetPoint("LEFT", 172, 0)
    r.level:SetWidth(22)
    r.class = W.FS(r, 11, C.text2)
    r.class:SetPoint("LEFT", 202, 0)
    r.class:SetWidth(62)
    r.role = W.FS(r, 12, C.text)
    r.role:SetPoint("LEFT", 266, 0)
    r.role:SetWidth(20)
    r.count = W.FS(r, 11, C.text2, "RIGHT")
    r.count:SetPoint("LEFT", 288, 0)
    r.count:SetWidth(26)
    r.age = W.FS(r, 11, C.text3, "RIGHT")
    r.age:SetPoint("LEFT", 318, 0)
    r.age:SetWidth(30)

    r.x = W.Button(r, "x", 20, 18, C.text3)
    r.x:SetPoint("RIGHT", -4, 0)
    r.x.tip = "Dismiss: take them off the list. They're back if they whisper again while you're listed."
    r.x:SetScript("OnClick", function() if r.it then G:WhisperDismiss(r.it.key) end end)
    r.reply = W.Button(r, "Reply", 46, 18, C.text2)
    r.reply:SetPoint("RIGHT", r.x, "LEFT", -4, 0)
    r.reply.tip = "Open a whisper to them."
    r.reply:SetScript("OnClick", function() if r.it then G:WhisperReply(r.it.key) end end)
    r.invite = W.Button(r, "Invite", 52, 18, C.jade)
    r.invite:SetPoint("RIGHT", r.reply, "LEFT", -4, 0)
    r.invite:SetScript("OnClick", function() if r.it then G:WhisperInvite(r.it.key) end end)

    r.when = W.FS(r, 11, C.text3, "RIGHT")
    r.when:SetPoint("LEFT", 20, 0)
    r.when:SetWidth(30)
    r.text = W.FS(r, 12, C.text)
    r.text:SetPoint("LEFT", 58, 0)
    r.text:SetPoint("RIGHT", -6, 0)

    r:SetScript("OnClick", function(s, button)
        local it = s.it
        if not it or it.line then return end
        -- The same modifier clicks as LFG Chat's rows.
        if button == "RightButton" then menu(s, it)
        elseif IsShiftKeyDown() then who(it)
        elseif IsControlKeyDown() then G:WhisperInvite(it.key)
        else G:WhisperToggle(it.key) end
    end)
    r.onEnter = onEnter
    return r
end

local function updateRow(r, it)
    r.it = it
    local isLine = it.line ~= nil
    for _, k in ipairs(PERSON) do r[k]:SetShown(not isLine) end
    for _, k in ipairs(LINE) do r[k]:SetShown(isLine) end
    if isLine then
        -- Their whispers sit on the well's colour, a shade under the rows.
        r.stripe:SetColorTexture(C.panel[1], C.panel[2], C.panel[3], 1)
        r.when:SetText(it.at and age(GetTime() - it.at) or "")
        r.text:SetText(PGM.Hex(it.mine and C.text3 or C.text) .. it.line .. "|r")
        return
    end
    r.arrow:SetText(it.open and "-" or "+")
    r.name:SetText(nameText(it))
    r.level:SetText(it.level and tostring(it.level) or (PGM.Hex(C.text3) .. "?|r"))
    r.class:SetText(it.className or "")
    r.role:SetText(it.role and G.RoleIcon(it.role) or "")
    local theirs = 0
    for _, m in ipairs(it.msgs) do
        if not m.mine then theirs = theirs + 1 end
    end
    r.count:SetText(it.unread > 0 and (PGM.Hex(C.jade) .. theirs .. "|r") or tostring(theirs))
    r.age:SetText(age(GetTime() - it.last))
    local fresh = it.invited and GetTime() - it.invited < INVITE_AGAIN
    r.invite:SetLabel(fresh and "Invited" or (it.invited and "Again" or "Invite"))
    r.invite:SetAccent(fresh and C.text3 or C.jade)
    r.invite.tip = it.invited and ("Invited %s. Click to invite again."):format(
        GetTime() - it.invited < 60 and "just now" or (age(GetTime() - it.invited) .. " ago")) or "Invite them to your group."
end

local function refresh()
    if not (frame and frame:IsShown()) then return end
    local rows, n = G:WhisperRows()
    frame.title:SetText(n > 0 and ("Whispers: %d"):format(n) or "Whispers")
    if G:WhispersOn() then
        frame.status:SetText("Your group is listed. Whispers gather here under who sent them.")
    elseif n > 0 then
        frame.status:SetText(PGM.Hex(C.amber) .. "Not listed now: nobody new is added.|r These stay 30 minutes.")
    else
        frame.status:SetText("While your group is in Looking for Group and you lead it, whispers gather here.")
    end
    frame.list:SetData(rows, true)
    frame.empty:SetText(n == 0 and "Nobody has whispered yet." or "")
    frame.auto:Sync()
end

local function create()
    local f = CreateFrame("Frame", "PandyGuildGroupsWhispers", UIParent, "BackdropTemplate")
    f:SetSize(520, 300)
    local at = G.opt("whisperPos")
    if type(at) == "table" and at[1] then
        f:SetPoint(at[1], UIParent, at[2], at[3], at[4])
    else
        f:SetPoint("RIGHT", UIParent, "RIGHT", -80, 60)
    end
    -- The main window's layer, and both come forward when clicked: whichever
    -- was touched last is on top.
    f:SetFrameStrata("HIGH")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(s)
        s:StopMovingOrSizing()
        local point, _, rel, x, y = s:GetPoint(1)
        G.setOpt("whisperPos", { point, rel, x, y })
    end)
    W.Backdrop(f, C.bg, C.frame, 1)

    f.title = W.FS(f, 14, C.accent)
    f.title:SetPoint("TOPLEFT", 12, -10)
    f.status = W.FS(f, 11, C.text2)
    f.status:SetPoint("TOPLEFT", 12, -30)
    f.status:SetPoint("TOPRIGHT", -12, -30)

    local close = W.Button(f, "Close", 54, 20, C.text2)
    close:SetPoint("TOPRIGHT", -10, -8)
    close:SetScript("OnClick", function() f:Hide() end)
    local clear = W.Button(f, "Clear", 54, 20, C.text2)
    clear:SetPoint("RIGHT", close, "LEFT", -4, 0)
    clear.tip = "Take everyone off the list."
    clear:SetScript("OnClick", function() G:WhisperClear() end)

    f.list = W.List(f, 22, buildRow, updateRow)
    f.list:SetPoint("TOPLEFT", 10, -50)
    f.list:SetPoint("BOTTOMRIGHT", -10, 34)
    f.empty = W.FS(f, 12, C.text3)
    f.empty:SetPoint("TOPLEFT", 16, -58)

    f.auto = W.Check(f, "Open this when someone new whispers",
        function() return G.opt("whisperOpen") ~= false end,
        function(on) G.setOpt("whisperOpen", on and true or false) end)
    f.auto:SetPoint("BOTTOMLEFT", 12, 8)
    f.auto.tip = "Never in combat: it opens when the fight ends. /pgg whispers opens it by hand."

    -- Ages tick on while it's up.
    f.ticker = 0
    f:SetScript("OnUpdate", function(s, elapsed)
        s.ticker = s.ticker + elapsed
        if s.ticker >= 20 then
            s.ticker = 0
            refresh()
        end
    end)
    f:Hide()
    frame = f
end

function GU.ShowWhispers()
    if not frame then create() end
    frame:Show()
    frame:Raise()   -- opened over the main window, not under it
    refresh()
end

function GU.ToggleWhispers()
    if frame and frame:IsShown() then frame:Hide() else GU.ShowWhispers() end
end

-- Someone new: open it, unless that's off. A fight comes first.
local waiting = false
G:On("WHISPERS", function(newcomer)
    if newcomer and G.opt("whisperOpen") ~= false and not (frame and frame:IsShown()) then
        if InCombatLockdown() then waiting = true else GU.ShowWhispers() end
    end
    refresh()
end)
G:RegisterEvent("PLAYER_REGEN_ENABLED", function()
    if not waiting then return end
    waiting = false
    if G:WhisperCount() > 0 and G.opt("whisperOpen") ~= false then GU.ShowWhispers() end
end)
G:On("LISTED", refresh)
