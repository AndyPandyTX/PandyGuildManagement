-- News.lua: what the News window (UI\News.lua) says.
--   What's new: a few plain lines per version, shown once.
--   Since you were last on: joins, leaves, max levels, rank changes, unread
--   guild notes, who's away, and who your promotion rules pick.
-- Nothing here is sent anywhere; it's all read from what's already kept.

local _, NS = ...
local PGM = NS.PGM

-- Newest first. Only the first is shown by itself; keep each line short.
PGM.WHATS_NEW = {
    version = "0.14.0",
    lines = {
        "Away notices: right-click yourself on the Roster (or /pgm away 10 moving house). Officers can set one for anybody. Bulk Actions won't kick or demote someone who's away.",
        "This window: what happened in the guild since you were last on. /pgm news opens it again.",
        "Raid teams: Invite team invites everyone who's online, on whichever character they're on.",
        "Promotion rules: you're told at login when your Bulk Actions rules pick someone.",
        "The Guild crafters panel beside the profession window has an x, and a tick in Settings.",
        "WoW Forever: History that went missing on 20 November is back.",
    },
}

-- The lines to show unasked: nil once this version's have been seen.
function PGM:WhatsNew()
    if not PandyGuildDB or PandyGuildDB.newsSeen == PGM.WHATS_NEW.version then return nil end
    return PGM.WHATS_NEW.lines
end

function PGM:WhatsNewSeen()
    if PandyGuildDB then PandyGuildDB.newsSeen = PGM.WHATS_NEW.version end
end

-- ============================================================
-- SINCE YOU WERE LAST ON
-- ============================================================
-- g.lastOn is kept current while you play; a gap of more than RELOAD_GAP
-- before a login makes it "last time" (g.lastSince), so a /reload or a
-- quick relog doesn't wipe the news.

local RELOAD_GAP = 15 * 60
PGM.NEWS_MIN_GAP = 8 * 3600     -- shown unasked only after this long away
local started, sessionStart = false, nil

local function begin()
    local g = PGM.GuildDB()
    if not g then return nil end
    if not started then
        started = true
        local now = PGM.Now()
        sessionStart = now
        if g.lastOn and now - g.lastOn > RELOAD_GAP then g.lastSince = g.lastOn end
        g.lastOn = now
    end
    return g
end

local function touch()
    local g = started and PGM.GuildDB()
    if g then g.lastOn = PGM.Now() end
end

PGM:On("LOGIN", function()
    C_Timer.After(6, begin)
    C_Timer.NewTicker(60, touch)
end)
PGM:RegisterEvent("PLAYER_LOGOUT", touch)

local function names(list, max)
    max = max or 6
    local out = {}
    for i = 1, math.min(max, #list) do out[i] = list[i] end
    return table.concat(out, ", ") .. (#list > max and (" +" .. (#list - max)) or "")
end
PGM.NewsNames = names

-- Who my enabled promotion rules pick now (not the ones I've unticked).
function PGM:PromotionDue()
    local out = {}
    if not (PGM.BulkAllowed and PGM:BulkAllowed().promote) then return out end
    for _, it in ipairs(PGM:BulkMatches("promote")) do
        if not it.ignored then out[#out + 1] = it.rec.short or "?" end
    end
    return out
end

-- { since, joined, left, maxed, ranks, notes, away, due, any }: lists of
-- names (notes: titles; ranks: a count). since is nil the first time.
function PGM:SinceLastOn()
    local g = begin()
    if not g then return nil end
    local since = g.lastSince
    local n = { since = since, joined = {}, left = {}, maxed = {}, ranks = 0, notes = {}, away = {}, due = {} }
    if since then
        local seen = { joined = {}, left = {}, maxed = {} }
        local function add(key, e)
            local who = e.name or "?"
            if not seen[key][who] then
                seen[key][who] = true
                table.insert(n[key], PGM.ClassHex(e.class) .. who .. "|r")
            end
        end
        for _, e in ipairs(g.log or {}) do
            if (e.t or 0) > since then
                if e.kind == "join" or e.kind == "rejoin" then add("joined", e)
                elseif e.kind == "leave" then add("left", e)
                elseif e.kind == "maxlevel" then add("maxed", e)
                elseif e.kind == "promote" or e.kind == "demote" then n.ranks = n.ranks + 1
                end
            end
        end
    end
    if PGM.UnreadNotes then
        local _, titles = PGM:UnreadNotes()
        n.notes = titles or {}
    end
    for _, a in ipairs(PGM.AwayList and PGM:AwayList() or {}) do
        n.away[#n.away + 1] = PGM.ColorName(a.rec) .. " (" .. PGM.AwayText(a, true):lower():gsub("^away ", "") .. ")"
    end
    n.due = PGM:PromotionDue()
    n.any = #n.joined + #n.left + #n.maxed + n.ranks + #n.notes + #n.due > 0
    return n
end

-- Should the window open by itself with the main one? Once per absence.
function PGM:NewsDue()
    if PGM:WhatsNew() then return true end
    local g = begin()
    if not (g and g.lastSince) or g.newsFor == g.lastSince then return false end
    if (sessionStart or PGM.Now()) - g.lastSince < PGM.NEWS_MIN_GAP then return false end
    local n = PGM:SinceLastOn()
    return (n and n.any) and true or false
end

function PGM:NewsShown()
    PGM:WhatsNewSeen()
    local g = begin()
    if g then g.newsFor = g.lastSince end
end

-- A fresh install has nothing to be told is new.
PGM:On("LOGIN", function()
    if PandyGuildDB and PandyGuildDB.newsSeen == nil and next(PandyGuildDB.guilds or {}) == nil then
        PGM:WhatsNewSeen()
    end
end)

-- Promotion rules: told in chat at login when they pick someone they
-- didn't pick last time (to this player only).
PGM:On("LOGIN", function()
    C_Timer.After(45, function()
        local g = PGM.GuildDB()
        if not g then return end
        local due = PGM:PromotionDue()
        local sig = table.concat(due, ",")
        if #due == 0 then
            g.dueTold = nil
            return
        end
        if g.dueTold == sig then return end
        g.dueTold = sig
        PGM.Print(("%d member%s your promotion rules: %s. |cff55d194/pgm bulk|r"):format(
            #due, #due == 1 and " matches" or "s match", names(due, 5)))
    end)
end)
