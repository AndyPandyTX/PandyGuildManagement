-- GuildEvents.lua: who made each change.
--
-- The roster shows that someone was promoted, demoted or is gone, but not
-- who did it. Two things say:
--   * the game's system messages ("X has demoted Y to Member.", "Y has been
--     kicked out of the guild by X."), which arrive at once but only while
--     you're online;
--   * the guild event log, the game's own record of the last hundred or so
--     invites, joins, promotions, demotions, kicks and leaves, with who did
--     each and roughly when.
-- A History entry is credited from a system message when there was one,
-- and otherwise from the event log, so changes made while you were offline
-- get credited too. The event log also gives join dates this copy doesn't
-- have: everyone already in the guild when it first read the roster.

local _, NS = ...
local PGM = NS.PGM
local P = PGM.Plain

local MESSAGE_KEEP = 600        -- a system message counts for ten minutes
local LOOKBACK = 14 * 86400     -- History entries this recent can still be credited
local QUERY_GAP = 60

local function shortName(name)
    name = P(name)
    if type(name) ~= "string" or name == "" then return nil end
    return name:match("^([^%-]+)") or name
end

local function nameKey(name)
    local s = shortName(name)
    return s and s:lower()
end

-- ============================================================
-- SYSTEM MESSAGES
-- ============================================================

-- "%s has promoted %s to %s." -> "^(%S.-) has promoted (%S.-) to (.+)%.$".
-- A name can have a space (every WoW Forever name is two words), so each
-- name is as short as fits; the last capture (a rank, in promote and
-- demote) takes the rest, so "Ready to Raid" doesn't swallow the member.
local function toPattern(fmt)
    if type(fmt) ~= "string" then return nil end
    local parts = {}
    for piece in (fmt .. "%s"):gmatch("(.-)%%%d*%$?s") do
        parts[#parts + 1] = (piece:gsub("[%(%)%.%+%-%*%?%[%]%^%$%%]", "%%%0"))
    end
    local out = parts[1]
    for i = 2, #parts do
        out = out .. (i < #parts and "(%S.-)" or "(.+)") .. parts[i]
    end
    return "^" .. out .. "$"
end

-- Which capture is the doer and which the member, per message.
local MESSAGES = {
    { name = "ERR_GUILD_PROMOTE_SSS", kind = "promote", by = 1, who = 2 },
    { name = "ERR_GUILD_DEMOTE_SSS",  kind = "demote",  by = 1, who = 2 },
    { name = "ERR_GUILD_REMOVE_SS",   kind = "remove",  who = 1, by = 2 },
    { name = "ERR_GUILD_LEAVE_S",     kind = "quit",    who = 1 },
}

local recent = {}   -- ["kind:member"] = { by = name, t = when }

PGM:RegisterEvent("CHAT_MSG_SYSTEM", function(_, text)
    text = P(text)
    if type(text) ~= "string" then return end
    for _, m in ipairs(MESSAGES) do
        if m.pattern == nil then m.pattern = toPattern(_G[m.name]) or false end
        if m.pattern then
            local caps = { text:match(m.pattern) }
            if #caps > 0 then
                local who = nameKey(caps[m.who])
                if who then
                    recent[m.kind .. ":" .. who] = { by = m.by and shortName(caps[m.by]), t = PGM.Now() }
                end
                return
            end
        end
    end
end)

local function take(kind, who)
    local k = kind .. ":" .. (who or "")
    local r = recent[k]
    if r and PGM.Now() - r.t <= MESSAGE_KEEP then
        recent[k] = nil
        return r
    end
end

-- Called for every new History entry (Roster.lua): credit it from a system
-- message if one just came in.
function PGM:CreditLog(e)
    if e.credited then return end
    local who = e.name and e.name:lower()
    if e.kind == "promote" or e.kind == "demote" then
        local r = take(e.kind, who)
        if r and r.by then e.by, e.credited = r.by, true end
    elseif e.kind == "leave" then
        local r = take("remove", who)
        if r then
            e.removed, e.by, e.credited = true, r.by or e.by, true
        elseif take("quit", who) then
            e.removed, e.credited = nil, true
        end
    end
end

-- ============================================================
-- THE GUILD EVENT LOG
-- ============================================================

local CREDIT = { promote = true, demote = true, leave = true, join = true, rejoin = true }

local function uncredited(g, now)
    for i = #g.log, 1, -1 do
        local e = g.log[i]
        if not e.t or now - e.t > LOOKBACK then return false end
        if CREDIT[e.kind] and not e.credited then return true end
    end
    return false
end

-- Newest first. "join" and "quit" name only the member; the others name the
-- doer first and the member second.
local function readEvents(now)
    local events = {}
    if type(GetNumGuildEvents) ~= "function" or type(GetGuildEventInfo) ~= "function" then return events end
    local ok, n = pcall(GetNumGuildEvents)
    n = ok and P(n) or 0
    for i = n, 1, -1 do
        local okI, typ, p1, p2, _, year, month, day, hour = pcall(GetGuildEventInfo, i)
        typ = okI and P(typ)
        if type(typ) == "string" then
            local solo = typ == "join" or typ == "quit"
            local ago = ((((P(year) or 0) * 365 + (P(month) or 0) * 30 + (P(day) or 0)) * 24) + (P(hour) or 0)) * 3600
            events[#events + 1] = {
                typ = typ,
                by = not solo and shortName(p1) or nil,
                who = nameKey(solo and p1 or p2),
                at = now - ago,
            }
        end
    end
    return events
end

-- Match uncredited entries to events, newest to newest, each event used
-- once. An event can't be after the entry it explains (give or take the
-- log's one-hour rounding), nor more than a week before it.
function PGM:CreditFromEventLog(events)
    local g = PGM.GuildDB()
    if not g then return 0 end
    local now = PGM.Now()
    events = events or readEvents(now)
    local used, n = {}, 0
    for i = #g.log, 1, -1 do
        local e = g.log[i]
        if not e.t or now - e.t > LOOKBACK then break end
        if CREDIT[e.kind] and not e.credited then
            local who = e.name and e.name:lower()
            local function fits(j, ev, typ)
                return not used[j] and ev.who == who and ev.typ == typ
                    and ev.at <= e.t + 3600 and ev.at >= e.t - 7 * 86400
            end
            -- The event types that explain this entry: a join was an invite
            -- (it names who invited) or a Guild Finder join; a leave, a
            -- removal or a quit. The event closest in time wins (to the hour
            -- the log keeps), so Monday's kick doesn't explain Thursday's
            -- quit after a re-invite; on a tie, the earlier type here.
            local order = (e.kind == "join" or e.kind == "rejoin") and { "invite", "join" }
                or (e.kind == "leave" and { "remove", "quit" }) or { e.kind }
            local found, bestGap, bestPref
            for pref, typ in ipairs(order) do
                for j, ev in ipairs(events) do
                    if fits(j, ev, typ) then
                        local gap = math.floor(math.abs(ev.at - e.t) / 3600)
                        if not found or gap < bestGap or (gap == bestGap and pref < bestPref) then
                            found, bestGap, bestPref = j, gap, pref
                        end
                    end
                end
            end
            if found then
                local ev = events[found]
                used[found] = true
                if ev.typ == "remove" then
                    e.removed, e.by = true, ev.by
                elseif ev.typ == "quit" then
                    e.removed = nil
                elseif ev.typ ~= "join" then
                    e.by = ev.by
                end
                e.credited = true
                n = n + 1
            end
        end
    end
    if n > 0 then PGM:Fire("LOG") end
    return n
end

-- Join dates from the event log. Someone already in the guild when this
-- copy first read the roster has none, and someone who joined while we were
-- offline has when we first saw them; the log's latest invite or join for
-- them is closer (to the hour it keeps). A date only ever moves earlier, and
-- a name two members share is left alone.
function PGM:JoinsFromEventLog(events)
    local g = PGM.GuildDB()
    if not (g and g.members) then return 0 end
    local now = PGM.Now()
    events = events or readEvents(now)
    local latest = {}
    for _, ev in ipairs(events) do
        if (ev.typ == "join" or ev.typ == "invite") and ev.who and ev.at <= now then
            if not latest[ev.who] or ev.at > latest[ev.who] then latest[ev.who] = ev.at end
        end
    end
    if not next(latest) then return 0 end
    local byName, shared = {}, {}
    for guid, rec in pairs(g.members) do
        local k = nameKey(rec.name or rec.short)
        if k then
            if byName[k] then shared[k] = true else byName[k] = guid end
        end
    end
    local seeded = g.seeded or now
    local filled = {}
    for k, at in pairs(latest) do
        local guid = not shared[k] and byName[k]
        local rec = guid and g.members[guid]
        -- No date: they were here when tracking began, so they joined
        -- before that. A date: they joined after it, and before we saw them.
        local fits = rec and (rec.joined == nil and at <= seeded + 3600
            or rec.joined ~= nil and at < rec.joined and at >= seeded - 3600)
        if fits then
            rec.joined = at
            filled[#filled + 1] = guid
        end
    end
    if #filled == 0 then return 0 end
    local me = PGM.MyGuid and g.members[PGM:MyGuid() or ""]
    if me and PGM.IsOfficerRec and PGM:IsOfficerRec(me) and PGM.SyncJoins then PGM:SyncJoins(filled) end
    PGM:Fire("LOG")
    return #filled
end

PGM:RegisterEvent("GUILD_EVENT_LOG_UPDATE", function()
    PGM:CreditFromEventLog()
    PGM:JoinsFromEventLog()
end)

local function missingJoins(g)
    for _, rec in pairs(g.members or {}) do
        if not rec.joined then return true end
    end
    return false
end

-- After a roster read turns up changes nobody has been credited for, ask
-- the game for its event log (at most once a minute); and once a session
-- when someone's join date is missing.
local lastQuery = -QUERY_GAP
local askedForJoins = false
PGM:On("ROSTER", function()
    local g = PGM.GuildDB()
    if not (g and g.log and g.seeded) or type(QueryGuildEventLog) ~= "function" then return end
    if GetTime() - lastQuery < QUERY_GAP then return end
    local forJoins = not askedForJoins and missingJoins(g)
    if not (forJoins or uncredited(g, PGM.Now())) then return end
    askedForJoins = true
    lastQuery = GetTime()
    pcall(QueryGuildEventLog)
end)
