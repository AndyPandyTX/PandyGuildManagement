-- Away.lua: "away until the 12th". A member says so for themselves (it
-- covers all their characters), or an officer says it for them. Everyone
-- running the addon sees it on the roster, raid teams and profiles, and
-- Bulk Actions leaves them alone for kicks and demotions.
--
-- g.away[guid] = { till, note, u, by }: till 0 is "back". Sync.lua shares
-- it (record a: the member's own characters or an officer; newest wins).

local _, NS = ...
local PGM = NS.PGM

PGM.AWAY_NOTE_MAX = 60        -- bytes: one record must fit one message
PGM.AWAY_MAX_DAYS = 365

local function away()
    local g = PGM.GuildDB(true)
    if not g then return nil end
    g.away = g.away or {}
    return g.away, g
end

local function inGroup(guid, other)
    if guid == other then return true end
    for _, id in ipairs(PGM:GroupOf(guid) or {}) do
        if id == other then return true end
    end
    return false
end

-- Is this one of my own characters?
function PGM:IsMine(guid)
    local me = PGM:MyGuid()
    return (me and guid and inGroup(me, guid)) and true or false
end

-- May I say this member is away? Yourself, or anyone if you're an officer.
function PGM:CanSetAway(guid)
    return PGM:IsMine(guid) or PGM:CanEdit()
end

-- The notice covering this character: its own or one of its other
-- characters', whichever was said last, if that one still runs.
-- { till, note, by, guid }, or nil.
function PGM:AwayOf(guid)
    local all = away()
    if not (all and guid) then return nil end
    local newest, from = all[guid], guid
    if PGM.GroupOf then
        for _, id in ipairs(PGM:GroupOf(guid) or {}) do
            local e = all[id]
            if e and (not newest or (e.u or 0) > (newest.u or 0)) then newest, from = e, id end
        end
    end
    if not newest or (newest.till or 0) <= PGM.Now() then return nil end
    return { till = newest.till, note = newest.note, by = newest.by, guid = from }
end

-- "Away until 12 Jan" / "Away until 12 Jan: moving house".
function PGM.AwayText(a, short)
    if not a then return nil end
    local day = date("%d %b", a.till):gsub("^0", "")
    if short then return "Away to " .. day end
    return "Away until " .. day .. ((a.note and a.note ~= "") and (": " .. a.note) or "")
end

local function clean(text)
    text = ((text or ""):gsub("[%c]", " "):gsub("^%s+", ""):gsub("%s+$", ""))
    return PGM.NoteCut and PGM.NoteCut(text, PGM.AWAY_NOTE_MAX) or text:sub(1, PGM.AWAY_NOTE_MAX)
end

local function write(guid, till, note)
    local all = away()
    local e = all[guid] or {}
    all[guid] = e
    e.till, e.note = till, (note ~= "" and note or nil)
    e.by = PGM.Plain(UnitName("player")) or e.by
    e.u = PGM.Stamp(e.u)
    if PGM.SyncAway then PGM:SyncAway(guid) end
end

-- Away for `days` from now (nil or 0: back). Returns true, or nil and why.
function PGM:SetAway(guid, days, note)
    local all, g = away()
    if not all then return nil, "Not in a guild." end
    if not g.members[guid] then return nil, "They're not in the guild." end
    if not PGM:CanSetAway(guid) then return nil, "Only officers can do that for someone else." end
    days = math.floor(tonumber(days) or 0)
    if days > PGM.AWAY_MAX_DAYS then days = PGM.AWAY_MAX_DAYS end
    local till = days > 0 and (PGM.Now() + days * 86400) or 0
    -- One notice a person: any other of their characters' goes.
    for _, id in ipairs(PGM:GroupOf(guid) or {}) do
        if id ~= guid and all[id] and (all[id].till or 0) ~= 0 then write(id, 0, "") end
    end
    if till == 0 and not all[guid] then
        PGM:Fire("AWAY")
        PGM:Fire("ROSTER", false)
        return true
    end
    write(guid, till, till > 0 and clean(note) or "")
    PGM:Fire("AWAY")
    PGM:Fire("ROSTER", false)
    return true
end

-- Everyone away now, soonest back first: { guid, rec, till, note }.
function PGM:AwayList()
    local all, g = away()
    local list, seen = {}, {}
    for guid in pairs(all or {}) do
        local a = g.members[guid] and PGM:AwayOf(guid)
        if a and not seen[a.guid] then
            seen[a.guid] = true
            list[#list + 1] = { guid = a.guid, rec = g.members[a.guid], till = a.till, note = a.note }
        end
    end
    table.sort(list, function(x, y) return x.till < y.till end)
    return list
end

-- Long gone: forget notices a month past, and those of people who left.
PGM:On("LOGIN", function()
    C_Timer.After(20, function()
        local all, g = away()
        if not all then return end
        local now = PGM.Now()
        for guid, e in pairs(all) do
            if (not g.members[guid] and next(g.members)) or now - math.max(e.till or 0, e.u or 0) > 30 * 86400 then
                all[guid] = nil
            end
        end
    end)
end)
