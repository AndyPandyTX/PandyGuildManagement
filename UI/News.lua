-- News.lua (UI): one small window for "What's new" (once per version) and
-- "Since you were last on". It opens with the main window when there's
-- something to say, and /pgm news opens it any time. News.lua has the facts.

local _, NS = ...
local PGM = NS.PGM
local C = PGM.C
local UI = PGM.UI
local W = UI.W

local WIDTH = 460

local function create()
    local f = CreateFrame("Frame", "PandyGuildManagementNews", UIParent, "BackdropTemplate")
    f:SetSize(WIDTH, 200)
    f:SetPoint("CENTER", 0, 60)
    f:SetFrameStrata("DIALOG")
    f:SetToplevel(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    W.Backdrop(f, C.bg, C.frame, 1)
    tinsert(UISpecialFrames, f:GetName())

    f.title = W.FS(f, 14, C.text)
    f.title:SetPoint("TOPLEFT", 14, -12)
    f.title:SetText(PGM.NAME)

    f.body = W.FS(f, 12, C.text2)
    f.body:SetPoint("TOPLEFT", 14, -40)
    f.body:SetWidth(WIDTH - 28)
    f.body:SetWordWrap(true)
    f.body:SetJustifyH("LEFT")
    f.body:SetJustifyV("TOP")
    f.body:SetSpacing(3)

    local close = W.Button(f, "Close", 70, 22, C.text2)
    close:SetPoint("BOTTOMRIGHT", -12, 12)
    close:SetScript("OnClick", function() f:Hide() end)
    f.history = W.Button(f, "History", 80, 22)
    f.history:SetPoint("RIGHT", close, "LEFT", -8, 0)
    f.history:SetScript("OnClick", function()
        f:Hide()
        UI:Show("log")
    end)
    f.bulk = W.Button(f, "Bulk Actions", 110, 22)
    f.bulk:SetPoint("RIGHT", f.history, "LEFT", -8, 0)
    f.bulk:SetScript("OnClick", function()
        f:Hide()
        UI:Show("bulk")
    end)
    return f
end

local function head(text)
    return PGM.Hex(C.accent) .. text .. "|r"
end

-- all: asked for (/pgm news), so the newest version's lines show even if
-- they've been seen, and an empty "since" says so.
local function text(all)
    local out = {}
    local new = PGM:WhatsNew() or (all and PGM.WHATS_NEW.lines)
    if new then
        out[#out + 1] = head("What's new in " .. PGM.WHATS_NEW.version)
        for _, line in ipairs(new) do out[#out + 1] = "- " .. line end
        out[#out + 1] = ""
    end
    local n = PGM:SinceLastOn()
    local due = false
    if n and (n.since or n.any) then
        out[#out + 1] = head(n.since and ("Since you were last on (" .. PGM.AgoText(n.since) .. ")") or "In the guild now")
        local function line(list, one, many)
            if #list > 0 then
                out[#out + 1] = ("%s%d|r %s: %s"):format(PGM.Hex(C.text), #list, #list == 1 and one or many, PGM.NewsNames(list))
            end
        end
        line(n.joined, "joined", "joined")
        line(n.left, "left", "left")
        line(n.maxed, "reached level " .. PGM.MaxLevel(), "reached level " .. PGM.MaxLevel())
        if n.ranks > 0 then
            out[#out + 1] = ("%s%d|r rank change%s (see History)"):format(PGM.Hex(C.text), n.ranks, n.ranks == 1 and "" or "s")
        end
        line(n.notes, "guild note to read", "guild notes to read")
        line(n.away, "away", "away")
        line(n.due, "matches your promotion rules", "match your promotion rules")
        due = #n.due > 0
        if not n.any and #n.away == 0 then out[#out + 1] = "Nothing has changed." end
    elseif all then
        out[#out + 1] = head("Since you were last on")
        out[#out + 1] = "Nothing to tell yet: this fills in from your next visit."
    end
    return table.concat(out, "\n"), due
end

function UI:ShowNews(all)
    self.news = self.news or create()
    local f = self.news
    local body, due = text(all)
    f.body:SetText(body)
    f.bulk:SetShown(due)
    f:SetHeight(math.max(140, (f.body:GetStringHeight() or 100) + 40 + 50))
    f:Show()
    f:Raise()
    PGM:NewsShown()
end

-- With the main window, the first time it opens after there's news.
local checked = false
hooksecurefunc(UI, "Show", function()
    if checked then return end
    checked = true
    if PGM:NewsDue() then UI:ShowNews() end
end)
