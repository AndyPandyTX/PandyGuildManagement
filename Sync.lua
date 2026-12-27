-- Sync.lua: shares raid teams, raid nights, hand-made alt links and the
-- guild's notes with everyone in the guild running the addon, over hidden
-- guild addon messages. Private notes and settings are never sent.
--
-- WHO MAY WRITE: officers only, and that is checked by every receiver, not
-- just the sender's UI. A record is applied only if its sender is an officer
-- in the receiver's own guild roster, so an edited copy of the addon on a
-- member's PC can't push changes. The guild master decides which ranks count
-- as officers (Settings); until then, ranks named like "Officer", "Leader" or
-- "Guild Master" do. One exception: anyone may say which of their own
-- characters is their main (record B), their own profession skill (record
-- L) and recipes (record r), but only about the character sending it;
-- officers may relay everyone's during a catch-up.
--
-- HOW IT MERGES: every record carries the time it was made, and newest wins,
-- record by record (one team member, one alt link). A raid night's attendees
-- only ever grow, so those just merge. Seeing a record twice changes nothing,
-- so sending too much is always safe.
--
-- THE BUDGET: an addon gets about 10 messages, refilling one a second, shared
-- by everyone in the guild using it, 255 bytes each. So: one queue, one
-- message every 1.1s; small records; and catch-up is elected. A player who
-- logs in says how current they are ("H"); officers with newer data offer
-- ("O") after a random wait, standing down if someone else already has; the
-- player picks one ("R"); that officer sends the newer records on the guild
-- channel, where every listener merges them, then "E".
--
-- MIDNIGHT: addon messages don't work inside instances, so the queue simply
-- waits until you're out. Inbound fields that arrive secret are dropped.
--
-- WIRE: fields joined by \031; the first is protocol "1" + record type.
--   H newest version             I'm here, this is how current I am
--   V version                    I'm here too (an answer to H, so everyone
--                                learns who runs the addon and which version)
--   O target newest              I can catch target up
--   R target since               target: send me everything newer than since
--   E target count newest        end of that catch-up; target is now this current
--   T id u name schedule tags auto by                  team details
--   K id u                                          team deleted
--   M team guid u state role status                 one team spot (i = on, x = removed)
--   A guid u main [guid u main ...]                 alt links ("0" = not an alt, "" = none)
--   S id u start stop instance diff team teamU name bosses leaders   raid night
--   P id guid,guid,...                              raid night attendees (merged in)
--   D id u [instance diff start stop leaders]        raid night deleted
--   C u officerRank                                 guild master's officer cut-off
--   J guid u joined [guid u joined ...]             join dates (e.g. from GRM)
--   B guid u main [guid u main ...]                 "this character's main is main"
--                                                   (itself, if it's the main)
--   L guid u id:skill,... [guid u list ...]         profession skill (Forever),
--                                                   about the sender's own character
--   r guid u profession piece pieces ids            recipes known (Forever), about
--                                                   the sender's own character: one
--                                                   profession's list in pieces, each
--                                                   readable alone (Crafters.lua)
--   W Y Z w y z h                                   play-time hours (Activity.lua)
--   n id u piece pieces text                        a guild note (Notes.lua), in
--                                                   pieces: "by\ntitle\ntext" cut up,
--                                                   used once every piece is in
--   k id u                                          guild note deleted
--
-- MODULES: the letters above are the core's. Modules claim one of their own
-- with PGM.SyncRegister: G is the group finder's (Groups\), and F I N Q U X are
-- kept free for others. A module's records aren't officer-only and aren't
-- kept at logout, so each module checks its own senders.

local _, NS = ...
local PGM = NS.PGM
local P = PGM.Plain

local PREFIX = "PandyGuildMgmt"
local SEP = "\031"
local SEND_GAP = 1.1
local SKEW = 300            -- most a record's clock may run ahead of ours
local OVERLAP = 3600        -- catch-up re-asks this much before our newest
local HELLO_GAP = 120
local HELLO_EVERY = 20 * 60
local MAX_DUMP_RAIDS = 30   -- a first-time catch-up brings this many recent raid nights
local GONE_KEEP = 90 * 86400   -- how long a deleted night is remembered by raid and time

local Sync = { queue = {}, officers = {}, helloAt = 0, tries = {},
               offerTimers = {}, offered = {}, dumped = {}, overheard = {}, catchUp = {} }
PGM.Sync = Sync

if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
    C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
end

-- ============================================================
-- SMALL PIECES
-- ============================================================

local function store()
    local g = PGM.GuildDB(true)
    if not g then return nil end
    -- A store made now has nothing from before 0.7.1 to re-share (see the
    -- one-time resend at login).
    g.sync = g.sync or { resent071 = true }
    local s = g.sync
    -- Two different "how current": `newest` is the newest record we hold
    -- (it decides whether we can offer someone a catch-up); `caught` is how
    -- far a catch-up has brought us (what we ask from). Our own edits and
    -- records we overhear move only `newest`, so they can't make us look
    -- caught up on things we missed.
    s.newest = s.newest or 0
    s.caught = s.caught or s.newest
    s.teamDel = s.teamDel or {}
    s.raidDel = s.raidDel or {}
    -- Deleted nights by raid, difficulty, times and leaders (not just id),
    -- so another officer's record of the same night, saved later under its
    -- own id, doesn't bring it back: { instance, diffID, start, stop,
    -- leaders, u }.
    s.raidGone = s.raidGone or {}
    s.alias = s.alias or {}
    s.joinU = s.joinU or {}
    s.noteDel = s.noteDel or {}
    g.notes = g.notes or {}
    PGM.GuildNotes(g)
    g.linkU = g.linkU or {}
    g.users = g.users or {}
    g.claims = g.claims or {}
    g.claimU = g.claimU or {}
    g.skills = g.skills or {}
    g.skillU = g.skillU or {}
    g.known = g.known or {}
    g.away = g.away or {}
    return g, s
end

local function enabled()
    return IsInGuild() and PGM.opt("syncEnabled") ~= false
        and C_ChatInfo and C_ChatInfo.SendAddonMessage ~= nil
end

-- Our clock is the server's, so everyone agrees; a record from the future
-- (a bad clock, or a hostile one) is pulled back so it can't win forever.
local function clampU(u)
    u = tonumber(u)
    if not u or u <= 0 then return nil end
    return math.floor(math.min(u, PGM.Now() + SKEW))
end

local function bump(u)
    local _, s = store()
    if s and u and u > s.newest then s.newest = u end
end

-- Our own edit: `newest` moves, and so does `caught` if we were caught up
-- before it (making a change can't have made us miss anything). Otherwise
-- the officer who made a change was sent it back at their next hello.
-- Not before the login catch-up, though: until then "caught up" only means
-- nothing has arrived yet, and an edit made that early (a join date filled
-- in, a raid night closed) would hide everything we missed while away.
local function mine(u)
    local _, s = store()
    if not (s and u) then return end
    local wasCaught = Sync.settled and s.caught >= s.newest
    bump(u)
    if wasCaught and u > s.caught then s.caught = u end
end

local function clean(text)
    return ((text or ""):gsub("[%z\031]", ""))
end

local function isGuid(v)
    return type(v) == "string" and v:match("^Player%-%d+%-%x+$") ~= nil
end

-- "Name-Realm" made comparable: no spaces or punctuation, lower case.
local function norm(full)
    return ((full or ""):gsub("[%s%p]", "")):lower()
end

local function myFullName()
    local name, realm = UnitFullName("player")
    name, realm = P(name), P(realm)
    if not name then return nil end
    realm = realm or (GetNormalizedRealmName and GetNormalizedRealmName()) or ""
    return name .. "-" .. realm
end

-- Is a message's target me? Never when either name is unknown or empty
-- (norm of nothing is "", which would match any empty target).
local function isMe(target)
    local me = myFullName()
    return me ~= nil and type(target) == "string" and target ~= "" and norm(target) == norm(me)
end

-- The roster record of whoever sent a message, or nil. The name index is
-- rebuilt after each roster read.
local byName
PGM:On("ROSTER", function() byName = nil end)
local function senderRec(sender)
    local g = PGM.GuildDB()
    if not (g and sender) then return nil end
    if not byName then
        byName = {}
        for _, rec in pairs(g.members) do
            if rec.name then byName[norm(rec.name)] = rec end
        end
    end
    if not sender:find("-", 1, true) then
        sender = sender .. "-" .. ((GetNormalizedRealmName and GetNormalizedRealmName()) or "")
    end
    return byName[norm(sender)]
end
-- For the rest of the addon (the group finder, LFG chat): a member by name.
PGM.RecByName = senderRec

-- ============================================================
-- OFFICERS
-- ============================================================

-- Patterns; "gm" only as a word of its own, or "Sigma" and "Enigma" would count.
local OFFICER_WORDS = { "officer", "leader", "guild master", "%f[%w]gm%f[%W]" }

-- Does this member's rank count as an officer?
function PGM:IsOfficerRec(rec)
    if not (rec and rec.rankIndex) then return false end
    if rec.rankIndex == 0 then return true end
    local g = PGM.GuildDB()
    local cut = g and g.sync and g.sync.officerRank
    if cut then return rec.rankIndex <= cut end
    local name = (rec.rank or ""):lower()
    for _, w in ipairs(OFFICER_WORDS) do
        if name:find(w) then return true end
    end
    return false
end

-- May I edit shared things (raid teams, raid nights, alt links)?
function PGM:CanEdit()
    local g = PGM.GuildDB()
    local me = g and g.members[PGM:MyGuid() or ""]
    return PGM:IsOfficerRec(me)
end

function PGM:IsGuildMaster()
    local g = PGM.GuildDB()
    local me = g and g.members[PGM:MyGuid() or ""]
    return me ~= nil and me.rankIndex == 0
end

-- ============================================================
-- OUTBOUND
-- ============================================================

-- Inside an instance (or any chat lockdown) messages can't go out; they wait.
-- Any instance at all, delves and battlegrounds included: waiting until
-- you're out costs nothing, and a record sent where it's blocked is lost.
local function blocked()
    if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown then
        local ok, locked = pcall(C_ChatInfo.InChatMessagingLockdown)
        if ok and P(locked) then return true end
    end
    local inInstance, kind = IsInInstance()
    kind = P(kind)
    return (P(inInstance) and kind ~= nil and kind ~= "none") or false
end
-- For modules: true while nothing can reach the guild, so they can say so
-- rather than queue something that goes out stale an hour later.
PGM.SyncBlocked = blocked

-- Two queues: live edits go first; bulk work (an import, a catch-up) only
-- uses the gaps, so an officer's change never waits behind 300 join dates.
Sync.bulk = {}

local ticker
local function pump()
    if blocked() then return end
    local q = #Sync.queue > 0 and Sync.queue or Sync.bulk
    local msg = table.remove(q, 1)
    if not msg then
        if ticker then ticker:Cancel() ticker = nil end
        return
    end
    local ok, result = pcall(C_ChatInfo.SendAddonMessage, PREFIX, msg, "GUILD")
    local R = Enum and Enum.SendAddonMessageResult or {}
    if ok and (result == nil or result == true or result == 0 or result == R.Success) then
        Sync.tries[msg] = nil
        Sync.catchUp[msg] = nil
        return
    end
    -- A malformed record will never go; anything else (the allowance ran
    -- out, a lockdown began, a hiccup) is tried again next tick, up to a
    -- point.
    local hopeless = ok and (result == R.InvalidPrefix or result == R.InvalidMessage or result == R.InvalidChatType)
    local tries = (Sync.tries[msg] or 0) + 1
    if hopeless or tries > 20 then
        Sync.tries[msg] = nil
        PGM.Debug("sync: gave up on a record", tostring(result))
        return
    end
    Sync.tries[msg] = tries
    table.insert(q, 1, msg)
end

-- True while a catch-up for someone else is being queued (see dump): those
-- records are noted in Sync.catchUp, so they aren't kept at logout.
local dumping = false

local function enqueue(msg, bulk)
    if not enabled() then return end
    if #msg > 255 then
        PGM.Debug("sync: oversized record dropped", #msg)
        return
    end
    local q = bulk and Sync.bulk or Sync.queue
    q[#q + 1] = msg
    if dumping then Sync.catchUp[msg] = true end
    if not ticker then
        ticker = C_Timer.NewTicker(SEND_GAP, pump)
        pump()
    end
end

-- While a catch-up is being sent, everything it sends is bulk too.
local bulkMode = false
-- For other modules: queue a record (fields joined like every other record).
function PGM.SyncSend(bulk, ...)
    enqueue(table.concat({ ... }, SEP), bulk)
end
PGM.SyncNorm = norm
PGM.SyncIsMe = isMe

local function send(...)
    enqueue(table.concat({ ... }, SEP), bulkMode)
end

-- Packs many small records of one kind into as few messages as fit:
-- { {a, b, c}, {a, b, c} } -> "1A" a b c a b c ..., each under 250 bytes.
local function sendPacked(kind, rows, bulk)
    local parts, size = { kind }, #kind
    for _, row in ipairs(rows) do
        local piece = table.concat(row, SEP)
        if #parts > 1 and size + #SEP + #piece > 250 then
            enqueue(table.concat(parts, SEP), bulk)
            parts, size = { kind }, #kind
        end
        parts[#parts + 1] = piece
        size = size + #SEP + #piece
    end
    if #parts > 1 then enqueue(table.concat(parts, SEP), bulk) end
end

-- One profession's recipe list (record r), in as many pieces as it takes.
local MAX_PIECES = 9
local function sendRecipes(guid, base, e, bulk)
    local ids = PGM.RecipeParse(e.ids)
    if not ids then return end
    local head = table.concat({ "1r", guid, e.u, base, "9", "9" }, SEP) .. SEP
    local chunks = PGM.RecipeChunks(ids, 250 - #head)
    if #chunks > MAX_PIECES then return end
    for i, text in ipairs(chunks) do
        enqueue(table.concat({ "1r", guid, e.u, base, i, #chunks, text }, SEP), bulk)
    end
end

function PGM:SyncQueued()
    return #Sync.queue + #Sync.bulk
end

-- Fits text into what's left of the 255 bytes after the other fields.
local function fit(text, used)
    text = clean(text)
    local room = 250 - used
    if room <= 0 then return "" end
    return #text > room and text:sub(1, room) or text
end

-- ---- record senders ----

local function sendTeam(t)
    -- Fixed fields, the separators still to come, the 1-byte auto flag, and
    -- who made it (last, so older copies ignore it).
    local by = clean(t.by or ""):sub(1, 24)
    local used = #table.concat({ "1T", t.id, t.u or 0 }, SEP) + 5 * #SEP + 1 + #by
    local name = fit(t.name, used)
    local schedule = fit(t.schedule, used + #name)
    local tags = fit(t.tags, used + #name + #schedule)
    send("1T", t.id, t.u or 0, name, schedule, tags, t.autoSync and "1" or "0", by)
end

local function sendSpot(t, guid)
    local e = t.members[guid]
    if e then
        send("1M", t.id, guid, e.u or 0, "i", e.role or "DPS", e.status or "core")
    elseif t.removed and t.removed[guid] then
        send("1M", t.id, guid, t.removed[guid], "x", "", "")
    end
end

local function linkRow(g, guid)
    local v = g.links[guid]
    return { guid, g.linkU[guid] or 0, v == false and "0" or (v or "") }
end

local function sendLink(g, guid)
    sendPacked("1A", { linkRow(g, guid) }, bulkMode)
end

-- The raid leaders a night saw, at most three, as "guid,guid". Sent last in
-- S and D records (older copies ignore it) so two teams' raids at the same
-- time stay two nights (Attendance.lua's SameRaidNight).
local function leadersText(s)
    local list = {}
    for guid in pairs(s and s.leaders or {}) do
        if #list < 3 then list[#list + 1] = guid end
    end
    table.sort(list)
    return table.concat(list, ",")
end

local function leadersOf(text)
    local out
    for guid in (text or ""):gmatch("[^,]+") do
        if isGuid(guid) then
            out = out or {}
            out[guid] = true
        end
    end
    return out
end

local function sendRaid(s)
    local leaders = leadersText(s)
    local fixed = table.concat({ "1S", s.id, s.u or 0, s.start or 0, s.stop or 0, s.instance or 0,
        s.diffID or 0, s.team or "", s.teamU or 0 }, SEP)
    local name = fit(s.name or "Raid", #fixed + #leaders + 3)
    -- Whole bosses only: as many as fit, never half a name.
    local room = 250 - (#fixed + #name + #leaders + 3)
    local kept = {}
    for _, boss in ipairs(s.bosses or {}) do
        boss = clean(boss)
        local size = #table.concat(kept, ";") + (#kept > 0 and 1 or 0) + #boss
        if size > room then break end
        kept[#kept + 1] = boss
    end
    local bosses = table.concat(kept, ";")
    send("1S", s.id, s.u or 0, s.start or 0, s.stop or 0, s.instance or 0, s.diffID or 0,
        s.team or "", s.teamU or 0, name, bosses, leaders)
    -- Attendees in as many records as it takes; each one only adds.
    local batch, size = {}, #("1P" .. SEP .. s.id .. SEP)
    for guid in pairs(s.present or {}) do
        if size + #guid + 1 > 250 then
            send("1P", s.id, table.concat(batch, ","))
            batch, size = {}, #("1P" .. SEP .. s.id .. SEP)
        end
        batch[#batch + 1] = guid
        size = size + #guid + 1
    end
    if #batch > 0 then send("1P", s.id, table.concat(batch, ",")) end
end

-- ---- what the rest of the addon calls when an officer changes something ----

function PGM:SyncTeam(t)
    t.u = PGM.Stamp(t.u)
    mine(t.u)
    sendTeam(t)
end

-- The spot's stamp moves past whatever it was last (its add or its removal).
function PGM:SyncSpot(t, guid)
    local u
    if t.members[guid] then
        u = PGM.Stamp(t.members[guid].u)
        t.members[guid].u = u
    elseif t.removed and t.removed[guid] then
        u = PGM.Stamp(t.removed[guid])
        t.removed[guid] = u
    end
    if not u then return end
    mine(u)
    sendSpot(t, guid)
end

function PGM:SyncTeamDeleted(id, teamU)
    local _, s = store()
    if not s then return end
    local t = PGM:TeamById(id)
    -- Past the team's last stamp (passed in: the team may be gone already).
    -- A delete wins over any edit, older or newer, so every copy agrees.
    local now = PGM.Stamp(math.max(teamU or 0, t and t.u or 0))
    s.teamDel[id] = now
    mine(now)
    send("1K", id, now)
end

function PGM:SyncLink(guid)
    local g = store()
    if not g then return end
    g.linkU[guid] = PGM.Stamp(g.linkU[guid])
    mine(g.linkU[guid])
    sendLink(g, guid)
end

-- Many links at once (an import): stamped, packed, sent at low priority.
function PGM:SyncLinks(guids)
    local g = store()
    if not g then return end
    local rows = {}
    for _, guid in ipairs(guids) do
        g.linkU[guid] = PGM.Stamp(g.linkU[guid])
        mine(g.linkU[guid])
        rows[#rows + 1] = linkRow(g, guid)
    end
    sendPacked("1A", rows, true)
end

function PGM:SyncRaid(s)
    s.u = PGM.Stamp(s.u)
    mine(s.u)
    sendRaid(s)
end

-- Many nights at once (Match past raids): at low priority, so they don't
-- hold up everything else.
function PGM:SyncRaids(list)
    bulkMode = true
    for _, s in ipairs(list) do PGM:SyncRaid(s) end
    bulkMode = false
end

-- A night can be known by several ids (each officer who recorded it made
-- one; s.alias maps theirs to ours). Delete under all of them, stamped past
-- the night's own stamp so a retag in the same second can't outlive it, and
-- say which raid and when, so copies that matched it by time find it too.
function PGM:SyncRaidDeleted(session)
    local _, s = store()
    if not (s and session and session.id) then return end
    local stamp = PGM.Stamp(math.max(session.u or 0, s.raidDel[session.id] or 0))
    local ids = { session.id }
    for remote, localId in pairs(s.alias) do
        if localId == session.id then ids[#ids + 1] = remote end
    end
    mine(stamp)
    PGM:RememberGoneNight(session, stamp)
    for _, id in ipairs(ids) do
        s.raidDel[id] = stamp
        send("1D", id, stamp, session.instance or 0, session.diffID or 0, session.start or 0, session.stop or 0,
            leadersText(session))
    end
end

-- A deleted night, kept by raid, difficulty, times and leaders (pruned
-- after GONE_KEEP). True if `night` is one of them.
function PGM:RememberGoneNight(night, u)
    local _, s = store()
    if not (s and night and night.instance and night.start) then return end
    local leaders
    for guid in pairs(night.leaders or {}) do
        leaders = leaders or {}
        leaders[guid] = true
    end
    table.insert(s.raidGone, { instance = night.instance, diffID = night.diffID, start = night.start,
        stop = night.stop, leaders = leaders, u = u })
    local cutoff = PGM.Now() - GONE_KEEP
    for i = #s.raidGone, 1, -1 do
        if (s.raidGone[i].start or 0) < cutoff then table.remove(s.raidGone, i) end
    end
end

function PGM:IsGoneNight(night)
    local _, s = store()
    for _, gone in ipairs(s and s.raidGone or {}) do
        if PGM:SameRaidNight(gone, night) then return true end
    end
    return false
end

-- Join dates an officer knows (from GRM, say) go to everyone: stamped,
-- packed, sent at low priority.
function PGM:SyncJoins(guids)
    local g, s = store()
    if not g then return end
    local rows = {}
    for _, guid in ipairs(guids) do
        local rec = g.members[guid]
        if rec and rec.joined then
            s.joinU[guid] = PGM.Stamp(s.joinU[guid])
            mine(s.joinU[guid])
            rows[#rows + 1] = { guid, s.joinU[guid], rec.joined }
        end
    end
    sendPacked("1J", rows, true)
end

-- Tell the guild which character is this account's main. Each character
-- speaks only for itself, so every alt needs logging in once; a main says
-- it's a main, which is what lets its alts' claims count. Sent once a
-- session and whenever the main changes. Claims don't move `newest`: every
-- character repeats its own each login, so they never need a catch-up.
function PGM:SyncMyMain()
    local g = store()
    local me = PGM:MyGuid()
    if not (g and me and g.members[me] and enabled()) then return end
    local main = PGM:AccountMain(g.members) or me
    if g.claims[me] ~= main or not g.claimU[me] then
        g.claims[me] = main
        g.claimU[me] = PGM.Stamp(g.claimU[me])
        PGM:RebuildAlts()
    end
    sendPacked("1B", { { me, g.claimU[me], main } }, false)
end

-- An away notice (Away.lua): guid, stamp, until (0: back), reason.
local function awayRow(guid, e)
    return { guid, e.u or 0, e.till or 0, (e.note and e.note ~= "") and clean(e.note) or "-" }
end

function PGM:SyncAway(guid)
    local g = store()
    local e = g and g.away[guid]
    if not (e and enabled()) then return end
    mine(e.u)
    sendPacked("1a", { awayRow(guid, e) }, false)
end

function PGM:SyncOfficerRank(rank)
    local _, s = store()
    if not s then return end
    s.officerRank = rank
    s.cfgU = PGM.Stamp(s.cfgU)
    mine(s.cfgU)
    send("1C", s.cfgU, rank or "")
end

-- ---- guild notes (Notes.lua) ----

local NOTE_PIECES = 12

-- Cut into pieces of at most `room` bytes, never inside a character.
local function notePieces(whole, room)
    local out, from = {}, 1
    while from <= #whole do
        local to = math.min(#whole, from + room - 1)
        while to < #whole and to > from do
            local b = whole:byte(to + 1)
            if b < 0x80 or b >= 0xC0 then break end
            to = to - 1
        end
        out[#out + 1] = whole:sub(from, to)
        from = to + 1
    end
    return out
end

local function sendNote(id, e)
    local function line(v) return (clean(v):gsub("\n", " ")) end
    local whole = line(e.by or "") .. "\n" .. line(e.title or "") .. "\n" .. clean(e.text)
    -- A last field, "q", on a note saved with Don't notify (older copies
    -- ignore it: they don't tell of notes at all).
    local head = #table.concat({ "1n", id, e.u or 0, NOTE_PIECES, NOTE_PIECES, "" }, SEP) + (e.q and #SEP + 1 or 0)
    local pieces = notePieces(whole, 250 - head)
    if #pieces > NOTE_PIECES then return end
    for i, text in ipairs(pieces) do
        if e.q then send("1n", id, e.u or 0, i, #pieces, text, "q")
        else send("1n", id, e.u or 0, i, #pieces, text) end
    end
end

function PGM:SyncNote(id)
    local g = store()
    local e = g and g.guildNotes[id]
    if not e then return end
    mine(e.u)
    sendNote(id, e)
end

-- Stamped past the note's own stamp, so the delete is the newest word on it.
function PGM:SyncNoteDeleted(id, noteU)
    local _, s = store()
    if not s then return end
    s.noteDel[id] = PGM.Stamp(math.max(s.noteDel[id] or 0, noteU or 0))
    mine(s.noteDel[id])
    send("1k", id, s.noteDel[id])
end

-- ============================================================
-- CATCH-UP
-- ============================================================

local function sendHello()
    local _, s = store()
    if not (s and enabled()) then return end
    Sync.helloAt = GetTime()
    Sync.versionAt = GetTime()
    send("1H", s.caught, PGM.VERSION)
end
PGM.SyncNow = sendHello

-- Ask for everything again, from the beginning: for a copy that looks wrong
-- or behind (a team others see that this one doesn't). "Sync now" only asks
-- for what's newer than the last catch-up; this forgets there was one, so
-- the next officer to offer sends the lot. That's a lot of the guild's
-- addon messages, so not more than once every few minutes. Returns true,
-- or false and why not.
local RESYNC_GAP = 300
function PGM:SyncResync()
    local _, s = store()
    if not (s and enabled()) then return false, "Sharing with the guild is off." end
    local now = GetTime()
    if Sync.resyncAt and now - Sync.resyncAt < RESYNC_GAP then
        return false, ("Already asked. Try again in %d min."):format(math.ceil((RESYNC_GAP - (now - Sync.resyncAt)) / 60))
    end
    Sync.resyncAt = now
    s.caught = 0
    sendHello()
    -- An officer who caught this player up in the last few minutes won't
    -- do it again yet (DUMP_GAP, further down), and says nothing. So if
    -- nothing has come by then, ask once more.
    C_Timer.After(200, function()
        local _, later = store()
        if later and later.caught == 0 and enabled() then sendHello() end
    end)
    return true
end

-- Everything newer than `since`, onto the guild channel, then "E".
local function dump(target, since)
    local g, s = store()
    if not g then return end
    bulkMode, dumping = true, true
    local n = 0
    if (s.cfgU or 0) > since then send("1C", s.cfgU, s.officerRank or "") n = n + 1 end
    for _, t in ipairs(g.teams or {}) do
        if (t.u or 0) > since then sendTeam(t) n = n + 1 end
        for guid, e in pairs(t.members) do
            if (e.u or 0) > since then sendSpot(t, guid) n = n + 1 end
        end
        for guid, u in pairs(t.removed or {}) do
            if type(u) == "number" and u > since then sendSpot(t, guid) n = n + 1 end
        end
    end
    for id, u in pairs(s.teamDel) do
        if u > since then send("1K", id, u) n = n + 1 end
    end
    local links = {}
    for guid, u in pairs(g.linkU) do
        if u > since and g.links[guid] ~= nil then links[#links + 1] = linkRow(g, guid) n = n + 1 end
    end
    sendPacked("1A", links, true)
    local sessions = g.raids and g.raids.sessions or {}
    local sent = 0
    for i = #sessions, 1, -1 do
        local r = sessions[i]
        -- A first catch-up brings the recent nights only; after that,
        -- every night changed since.
        if since == 0 and sent >= MAX_DUMP_RAIDS then break end
        if r.id and (r.u or 0) > since then
            sendRaid(r)
            sent, n = sent + 1, n + 1
        end
    end
    -- Deletes say which raid and when, so a copy that knows the night
    -- under its own id finds it too.
    local goneAt = {}
    for _, gone in ipairs(s.raidGone) do goneAt[gone.u] = gone end
    for id, u in pairs(s.raidDel) do
        if u > since then
            local gone = goneAt[u]
            if gone then
                send("1D", id, u, gone.instance or 0, gone.diffID or 0, gone.start or 0, gone.stop or 0, leadersText(gone))
            else
                send("1D", id, u)
            end
            n = n + 1
        end
    end
    local joins = {}
    for guid, u in pairs(s.joinU) do
        local rec = g.members[guid]
        if u > since and rec and rec.joined then joins[#joins + 1] = { guid, u, rec.joined } n = n + 1 end
    end
    sendPacked("1J", joins, true)
    local claims = {}
    for guid, u in pairs(g.claimU) do
        if u > since and g.claims[guid] then claims[#claims + 1] = { guid, u, g.claims[guid] } n = n + 1 end
    end
    sendPacked("1B", claims, true)
    local skills = {}
    for guid, u in pairs(g.skillU) do
        if u > since and g.skills[guid] and g.members[guid] then
            skills[#skills + 1] = { guid, u, PGM.SkillText(g.skills[guid]) } n = n + 1
        end
    end
    sendPacked("1L", skills, true)
    for guid, profs in pairs(g.known) do
        if g.members[guid] then
            for base, e in pairs(profs) do
                if (e.u or 0) > since then sendRecipes(guid, base, e, true) n = n + 1 end
            end
        end
    end
    for id, e in pairs(g.guildNotes) do
        if (e.u or 0) > since then sendNote(id, e) n = n + 1 end
    end
    local aways = {}
    for guid, e in pairs(g.away) do
        if (e.u or 0) > since and g.members[guid] then aways[#aways + 1] = awayRow(guid, e) n = n + 1 end
    end
    sendPacked("1a", aways, true)
    for id, u in pairs(s.noteDel) do
        if u > since then send("1k", id, u) n = n + 1 end
    end
    send("1E", target, n, s.newest)   -- bulk too, so it arrives after what it follows
    bulkMode, dumping = false, false
end

-- ============================================================
-- INBOUND
-- ============================================================

-- Pages and caches refresh at most every few seconds while records pour
-- in (a catch-up is a record a second for minutes).
local dirty = {}
local function changed(what)
    if dirty[what] then return end
    dirty[what] = true
    C_Timer.After(3, function()
        dirty[what] = nil
        if what == "ROSTER" and PGM.RebuildAlts then PGM:RebuildAlts() end
        PGM:Fire(what)
    end)
end

local function applied(u)
    Sync.lastApplied = PGM.Now()
    bump(u)
end

-- A team we hear about before its details: a placeholder they'll fill.
local function ensureTeam(id)
    local g, s = store()
    if not g or (s.teamDel[id]) then return nil end
    local t = PGM:TeamById(id)
    if not t then
        g.teams = g.teams or {}
        t = { id = id, name = "Raid team", schedule = "", tags = "", members = {}, removed = {}, u = 0 }
        table.insert(g.teams, t)
    end
    t.removed = t.removed or {}
    return t
end

-- The local raid night a remote one is: same id, a known alias, or the same
-- night by raid, difficulty and time (Attendance.lua's PGM:SameRaidNight),
-- which then becomes an alias.
--
-- A record from an older copy has no leaders, and its attendees come after
-- it: matched by time alone it could be another team's raid at the same
-- time. So it isn't (handlers.P matches it once its attendees are in), and
-- a delete without leaders only takes a night if exactly one fits.
local function findRaid(id, night, forDelete)
    local g, s = store()
    local localId = s.alias[id] or id
    for _, r in ipairs(g.raids and g.raids.sessions or {}) do
        if r.id == localId then return r end
    end
    if not (night and night.instance and night.start) then return nil end
    if night.leaders then
        local r = PGM:FindRaidNight(night)
        if r then
            if r.id ~= id then s.alias[id] = r.id end
            return r
        end
    elseif forDelete then
        local hit, n = nil, 0
        for _, r in ipairs(g.raids and g.raids.sessions or {}) do
            if PGM:SameRaidNight(r, night) then hit, n = r, n + 1 end
        end
        if n == 1 then
            if hit.id ~= id then s.alias[id] = hit.id end
            return hit
        end
    end
end

-- A remote id, "0" and the like as nil.
local function known(n)
    n = tonumber(n)
    return (n and n ~= 0) and n or nil
end

local handlers = {}
-- Other modules (Activity.lua) add their own record types here. Records they
-- add aren't in WRITES, so any guild member's copy may send them.
PGM.SyncHandlers = handlers

-- Record letters the core uses, and the ones kept for modules (see WIRE).
local CORE_KINDS = "HVORETKMASPDCJBWYZLwyzhrnka"

-- A module claims a record letter: fn(fields, sender, senderRec) gets each
-- record of that kind from a guild member, never one of our own. False if
-- the letter is the core's or already taken.
function PGM.SyncRegister(kind, fn)
    if type(kind) ~= "string" or #kind ~= 1 or CORE_KINDS:find(kind, 1, true) or handlers[kind] then
        PGM.Debug("sync: record letter refused", tostring(kind))
        return false
    end
    handlers[kind] = fn
    return true
end

function handlers.T(f)
    local id, u = f[2], clampU(f[3])
    local _, s = store()
    -- A deleted team stays deleted: an edit made elsewhere at the same time
    -- (even a newer one) doesn't bring it back.
    if not (id and u) or s.teamDel[id] then return end
    local t = ensureTeam(id)
    if t and u > (t.u or 0) then
        t.u, t.name, t.schedule, t.tags = u, f[4] ~= "" and f[4] or t.name, f[5] or "", f[6] or ""
        t.autoSync = f[7] == "1" or nil
        applied(u)
        changed("TEAMS")
    end
    -- Who made it never changes; older copies don't send it.
    if t and not t.by and f[8] and f[8] ~= "" then t.by = f[8] end
end

function handlers.K(f)
    local id, u = f[2], clampU(f[3])
    local g, s = store()
    if not (id and u) or (s.teamDel[id] or 0) >= u then return end
    -- Gone whatever its own stamp: a newer local edit doesn't keep it, or
    -- this copy would keep a team nobody else has (see handlers.T).
    s.teamDel[id] = u
    for i, tt in ipairs(g.teams or {}) do
        if tt.id == id then table.remove(g.teams, i) break end
    end
    for _, r in ipairs(g.raids and g.raids.sessions or {}) do
        if r.team == id then r.team, r.teamFreed = nil, true end
    end
    applied(u)
    changed("TEAMS")
end

function handlers.M(f)
    local id, guid, u, state = f[2], f[3], clampU(f[4]), f[5]
    local g = PGM.GuildDB()
    if not (id and isGuid(guid) and u) or not (g.members[guid] or g.former[guid]) then return end
    local t = ensureTeam(id)
    if not t then return end
    local cur = (t.members[guid] and t.members[guid].u) or (type(t.removed[guid]) == "number" and t.removed[guid]) or 0
    if u <= cur then return end
    if state == "i" then
        local role = PGM.ROLE_LABEL[f[6]] and f[6] or "DPS"
        local status = PGM.STATUS_LABEL[f[7]] and f[7] or "core"
        t.members[guid] = { role = role, status = status, added = (t.members[guid] and t.members[guid].added) or u, u = u }
        t.removed[guid] = nil
    elseif state == "x" then
        t.members[guid] = nil
        t.removed[guid] = u
    else
        return
    end
    applied(u)
    changed("TEAMS")
end

local function applyLink(g, guid, u, main)
    u = clampU(u)
    main = main or ""
    if not (isGuid(guid) and u) or not g.members[guid] then return end
    if u <= (g.linkU[guid] or 0) then return end
    if main == "0" then
        g.links[guid] = false
    elseif main == "" then
        g.links[guid] = nil
    elseif isGuid(main) and g.members[main] and main ~= guid then
        g.links[guid] = main
    else
        return
    end
    g.linkU[guid] = u
    applied(u)
    changed("ROSTER")
end

function handlers.A(f)
    local g = store()
    for i = 2, #f, 3 do applyLink(g, f[i], f[i + 1], f[i + 2]) end
end

function handlers.S(f)
    local id, u = f[2], clampU(f[3])
    local start, stop = tonumber(f[4]), tonumber(f[5])
    local instance, diffID = known(f[6]), known(f[7])
    local team, teamU = f[8] ~= "" and f[8] or nil, clampU(f[9]) or 0
    if not (id and u and start and stop) then return end
    local g, s = store()
    if (s.raidDel[id] or 0) >= u then return end
    g.raids = g.raids or { sessions = {} }
    g.raids.sessions = g.raids.sessions or {}
    local leaders = leadersOf(f[12])
    local r = findRaid(id, { instance = instance, diffID = diffID, start = start, stop = stop, leaders = leaders })
    -- Deleted here under our own id for it.
    if r and (s.raidDel[r.id] or 0) >= u then return end
    if not r then
        if s.alias[id] and (s.raidDel[s.alias[id]] or 0) >= u then return end
        -- A night that was deleted, recorded again under another id.
        if PGM:IsGoneNight({ instance = instance, diffID = diffID, start = start, stop = stop, leaders = leaders }) then
            s.raidDel[id] = u
            return
        end
        r = { id = id, start = start, stop = stop, instance = instance, diffID = diffID,
              name = f[10] ~= "" and f[10] or "Raid", present = {}, bosses = {}, u = 0, teamU = 0 }
        -- Keep the list in time order, and no longer than our own cap.
        local at = #g.raids.sessions + 1
        for i, other in ipairs(g.raids.sessions) do
            if (other.start or 0) > start then at = i break end
        end
        table.insert(g.raids.sessions, at, r)
        while #g.raids.sessions > (PGM.MAX_RAID_NIGHTS or 300) do table.remove(g.raids.sessions, 1) end
    end
    r.diffID = r.diffID or diffID
    r.start = math.min(r.start or start, start)
    r.stop = math.max(r.stop or stop, stop)
    r.instance = r.instance or instance
    for boss in (f[11] or ""):gmatch("[^;]+") do
        if not tContains(r.bosses, boss) then table.insert(r.bosses, boss) end
    end
    for guid in pairs(leaders or {}) do
        r.leaders = r.leaders or {}
        r.leaders[guid] = true
    end
    if teamU > (r.teamU or 0) then r.team, r.teamU = team, teamU end
    r.u = math.max(r.u or 0, u)
    applied(u)
    changed("RAIDS")
end

function handlers.P(f)
    local id = f[2]
    local g, s = store()
    local localId = s.alias[id] or id
    local r
    for _, x in ipairs(g.raids and g.raids.sessions or {}) do
        if x.id == localId then r = x break end
    end
    if not r then return end
    local added = 0
    for guid in (f[3] or ""):gmatch("[^,]+") do
        if isGuid(guid) and (g.members[guid] or g.former[guid]) and not r.present[guid] then
            r.present[guid] = true
            added = added + 1
        end
    end
    if added > 0 then
        local n = 0
        for _ in pairs(r.present) do n = n + 1 end
        r.count = n
        -- An older copy's night (no leaders) wasn't matched by time when it
        -- came; now its attendees say whether it's a night we have.
        if not r.leaders then
            for i, x in ipairs(g.raids.sessions) do
                if x ~= r and PGM:SameRaidNight(x, r) then
                    PGM:MergeRaidNight(x, r)
                    s.alias[r.id] = x.id
                    for j, y in ipairs(g.raids.sessions) do
                        if y == r then table.remove(g.raids.sessions, j) break end
                    end
                    break
                end
            end
        end
        changed("RAIDS")
    end
end

-- D id u [instance diffID start stop leaders]: the night is found by id, by alias,
-- or (when the sender said which raid and when) by matching it, so a copy
-- that knows it under its own id deletes it too.
function handlers.D(f)
    local id, u = f[2], clampU(f[3])
    local g, s = store()
    if not (id and u) or (s.raidDel[id] or 0) >= u then return end
    s.raidDel[id] = u
    local night = { instance = known(f[4]), diffID = known(f[5]), start = known(f[6]), stop = known(f[7]),
                    leaders = leadersOf(f[8]) }
    local r = findRaid(id, night, true)
    PGM:RememberGoneNight(r or night, u)
    -- Gone whatever its own stamp, as handlers.S drops a gone night whatever
    -- its stamp: a delete wins, so every copy agrees.
    if r then
        for i, x in ipairs(g.raids.sessions) do
            if x == r then table.remove(g.raids.sessions, i) break end
        end
        s.raidDel[r.id] = math.max(s.raidDel[r.id] or 0, u)
    end
    applied(u)
    changed("RAIDS")
end

function handlers.J(f)
    local g, s = store()
    for i = 2, #f, 3 do
        local guid, u, joined = f[i], clampU(f[i + 1]), tonumber(f[i + 2])
        local rec = isGuid(guid) and g.members[guid]
        -- A join date can't be in the future.
        if rec and u and joined and u > (s.joinU[guid] or 0) and joined <= PGM.Now() + SKEW then
            rec.joined = joined
            s.joinU[guid] = u
            applied(u)
            changed("ROSTER")
        end
    end
end

-- A guild note's pieces; the note is used once they're all in. A deleted
-- note stays deleted.
local noteParts = {}   -- [id] = { u, n, got = { [piece] = text }, count }

function handlers.n(f)
    local g, s = store()
    local id, u, i, n = f[2], clampU(f[3]), tonumber(f[4]), tonumber(f[5])
    if not (id and id ~= "" and #id <= 32 and u and i and n and n >= 1 and n <= NOTE_PIECES
            and i >= 1 and i <= n and f[6]) then
        return
    end
    if s.noteDel[id] then return end
    local have = g.guildNotes[id]
    if have and u <= (have.u or 0) then return end
    local parts = noteParts[id]
    if parts and parts.u > u then return end   -- a newer edit is already coming in
    if not parts or parts.u ~= u or parts.n ~= n then
        parts = { u = u, n = n, got = {}, count = 0 }
        noteParts[id] = parts
    end
    if f[7] == "q" then parts.q = true end
    if parts.got[i] then return end
    parts.got[i] = f[6]
    parts.count = parts.count + 1
    if parts.count < n then return end
    noteParts[id] = nil
    local by, title, text = table.concat(parts.got, "", 1, n):match("^([^\n]*)\n([^\n]*)\n(.*)$")
    if not (title and title ~= "") then return end
    local wasRead, isNew = true, false
    if PGM.NoteWasRead then wasRead, isNew = PGM:NoteWasRead(id) end
    g.guildNotes[id] = { title = PGM.NoteCut(title, PGM.NOTE_TITLE_MAX), text = PGM.NoteCut(text, PGM.NOTE_TEXT_MAX),
                    by = by ~= "" and by or nil, u = u, q = parts.q }
    if PGM.NoteArrived then PGM:NoteArrived(id, wasRead, isNew) end
    applied(u)
    changed("NOTES")
end

function handlers.k(f)
    local g, s = store()
    local id, u = f[2], clampU(f[3])
    if not (id and id ~= "" and #id <= 32 and u) or (s.noteDel[id] or 0) >= u then return end
    s.noteDel[id] = u
    g.guildNotes[id] = nil
    noteParts[id] = nil
    applied(u)
    changed("NOTES")
end

-- A player about their own character, or an officer relaying claims in a
-- catch-up. Anything else about someone else's character is ignored.
function handlers.B(f, sender, rec)
    if not rec then return end
    local g = store()
    local relay = PGM:IsOfficerRec(rec)
    for i = 2, #f, 3 do
        local guid, u, main = f[i], clampU(f[i + 1]), f[i + 2]
        if (guid == rec.guid or relay) and isGuid(guid) and isGuid(main) and u
            and g.members[guid] and g.members[main] and u > (g.claimU[guid] or 0) then
            g.claims[guid] = main
            g.claimU[guid] = u
            Sync.lastApplied = PGM.Now()
            changed("ROSTER")
        end
    end
end

-- An away notice: from one of that player's own characters, or an officer
-- (who may set one for anybody, and relays them in a catch-up).
function handlers.a(f, sender, rec)
    if not rec then return end
    local g = store()
    local officer = PGM:IsOfficerRec(rec)
    local group
    for i = 2, #f, 4 do
        local guid, u, till, note = f[i], clampU(f[i + 1]), tonumber(f[i + 2]), f[i + 3]
        local own = guid == rec.guid
        if not own and not officer and isGuid(guid) then
            group = group or PGM:GroupOf(rec.guid) or {}
            for _, id in ipairs(group) do own = own or id == guid end
        end
        if (own or officer) and isGuid(guid) and u and till and g.members[guid]
            and u > ((g.away[guid] and g.away[guid].u) or 0) then
            note = (note and note ~= "-" and note ~= "") and PGM.NoteCut(clean(note), PGM.AWAY_NOTE_MAX) or nil
            g.away[guid] = { till = math.max(0, till), note = note, u = u, by = rec.short }
            applied(u)
            changed("AWAY")
            changed("ROSTER")
        end
    end
end

-- ---- profession skill (Forever) ----
-- The guild roster's skill reads 1 for everyone on Forever, so each copy
-- reads its own character's from the game and tells the guild.

-- { [171] = 245, [182] = 300 } <-> "171:245,182:300"
function PGM.SkillText(t)
    local ids = {}
    for id in pairs(t or {}) do ids[#ids + 1] = id end
    table.sort(ids)
    for i, id in ipairs(ids) do ids[i] = id .. ":" .. t[id] end
    return table.concat(ids, ",")
end

local function skillParse(text)
    local t, any = {}, false
    for id, v in tostring(text or ""):gmatch("(%d+):(%d+)") do
        id, v = tonumber(id), tonumber(v)
        if id and v and v >= 1 and v <= 525 then t[id], any = v, true end
    end
    return any and t or nil
end

function handlers.L(f, sender, rec)
    if not rec then return end
    local g = store()
    local relay = PGM:IsOfficerRec(rec)
    for i = 2, #f, 3 do
        local guid, u, t = f[i], clampU(f[i + 1]), skillParse(f[i + 2])
        if (guid == rec.guid or relay) and isGuid(guid) and u and t
            and g.members[guid] and u > (g.skillU[guid] or 0) then
            g.skills[guid] = t
            g.skillU[guid] = u
            Sync.lastApplied = PGM.Now()
            changed("ROSTER")
        end
    end
end

local function sendMySkills()
    local g = store()
    local me = PGM:MyGuid()
    if not (g and me and g.skills[me] and g.skillU[me] and g.members[me] and enabled()) then return end
    sendPacked("1L", { { me, g.skillU[me], PGM.SkillText(g.skills[me]) } }, false)
end

-- Reads my skill and keeps it. A change goes out within five minutes (a
-- skinning session is a skill-up every few seconds); sendNow sends it now.
local skillTimer
function PGM:SyncMySkills(sendNow)
    if not PGM.IS_FOREVER then return end
    local g = store()
    local me = PGM:MyGuid()
    local mineNow = PGM.ReadMySkills and PGM.ReadMySkills()
    if not (g and me and g.members[me] and mineNow) then return end
    local text = PGM.SkillText(mineNow)
    if text ~= PGM.SkillText(g.skills[me]) or not g.skillU[me] then
        g.skills[me] = mineNow
        g.skillU[me] = PGM.Stamp(g.skillU[me])
        changed("ROSTER")
        if not (sendNow or skillTimer) then
            skillTimer = C_Timer.NewTimer(300, function()
                skillTimer = nil
                sendMySkills()
            end)
        end
    end
    if sendNow then sendMySkills() end
end

do
    local f = CreateFrame("Frame")
    for _, e in ipairs({ "SKILL_LINES_CHANGED", "TRADE_SKILL_SHOW", "CHAT_MSG_SKILL" }) do
        pcall(f.RegisterEvent, f, e)   -- not every client has every one
    end
    local pending
    f:SetScript("OnEvent", function()
        if pending or not PGM.IS_FOREVER then return end
        pending = true
        C_Timer.After(2, function()
            pending = nil
            PGM:SyncMySkills()
        end)
    end)
end

-- ---- recipes known (Forever) ----
-- The server won't say who knows a recipe there, so each copy tells the
-- guild what its own character knows, one profession at a time, when that
-- profession's window opens (Crafters.lua).

local PROFESSIONS = { [129] = true, [164] = true, [165] = true, [171] = true, [182] = true, [185] = true,
                      [186] = true, [197] = true, [202] = true, [333] = true, [356] = true, [393] = true,
                      [755] = true, [773] = true }
local recipeParts = {}   -- ["guid:base"] = { u, n, got = { [piece] = ids }, count }

function handlers.r(f, sender, rec)
    if not rec then return end
    local g = store()
    local guid, u, base = f[2], clampU(f[3]), tonumber(f[4])
    local i, n = tonumber(f[5]), tonumber(f[6])
    if not ((guid == rec.guid or PGM:IsOfficerRec(rec)) and isGuid(guid) and g.members[guid] and u
            and base and PROFESSIONS[base] and i and n and n >= 1 and n <= MAX_PIECES and i >= 1 and i <= n) then
        return
    end
    local have = g.known[guid] and g.known[guid][base]
    if have and u <= (have.u or 0) then return end
    local ids = PGM.RecipeParse(f[7] or "")
    if not ids then return end
    -- A list is used once all its pieces are in; a newer list starts over.
    local key = guid .. ":" .. base
    local parts = recipeParts[key]
    if not parts or parts.u ~= u or parts.n ~= n then
        parts = { u = u, n = n, got = {}, count = 0 }
        recipeParts[key] = parts
    end
    if parts.got[i] then return end
    parts.got[i] = ids
    parts.count = parts.count + 1
    if parts.count < n then return end
    recipeParts[key] = nil
    local all = {}
    for k = 1, n do
        for _, id in ipairs(parts.got[k]) do all[#all + 1] = id end
    end
    g.known[guid] = g.known[guid] or {}
    g.known[guid][base] = { u = u, ids = PGM.RecipeText(all) }
    Sync.lastApplied = PGM.Now()
    PGM:IndexSharedRecipes(base, all)
    changed("CRAFTERS")
end

-- Reads what my character knows in the profession window that's open and
-- keeps it; a change goes to the guild a few seconds later (learning
-- several recipes at a trainer is one list, not several).
local recipeTimers = {}
function PGM:SyncMyRecipes()
    if not PGM.IS_FOREVER then return end
    local g = store()
    local me = PGM:MyGuid()
    if not (g and me and g.members[me]) then return end
    local base, ids = PGM:ReadMyRecipes()
    if not base then return end
    local text = PGM.RecipeText(ids)
    g.known[me] = g.known[me] or {}
    local e = g.known[me][base]
    if e and e.ids == text then return end
    g.known[me][base] = { u = PGM.Stamp(e and e.u), ids = text }
    changed("CRAFTERS")
    if recipeTimers[base] then recipeTimers[base]:Cancel() end
    recipeTimers[base] = C_Timer.NewTimer(10, function()
        recipeTimers[base] = nil
        local now = g.known[me] and g.known[me][base]
        if now and enabled() then sendRecipes(me, base, now, true) end
    end)
end

function handlers.C(f, sender, rec)
    if not (rec and rec.rankIndex == 0) then return end   -- the guild master's call alone
    local u = clampU(f[2])
    local _, s = store()
    if not u or u <= (s.cfgU or 0) then return end
    s.officerRank = tonumber(f[3])
    s.cfgU = u
    applied(u)
    changed("ROSTER")
end

-- ---- catch-up choreography ----

local pickTimer
local offers = {}

-- Who runs the addon, and which version. Kept between sessions.
local function noteUser(rec, version)
    local g = PGM.GuildDB()
    if not (g and rec and rec.guid) then return end
    g.users = g.users or {}
    local u = g.users[rec.guid] or {}
    -- Versions before 0.4.0 didn't say theirs.
    u.v = (version and version ~= "") and clean(version):sub(1, 16) or u.v or "0.3"
    u.seen = PGM.Now()
    g.users[rec.guid] = u
    PGM:NoteVersionSeen(u.v)
    changed("SYNC")
end

-- Answer a hello with our version, at most once every five minutes and
-- after a random wait, so a crowded login doesn't become a flood.
local versionTimer
local function answerVersion()
    if versionTimer or GetTime() - (Sync.versionAt or -1000) < 300 then return end
    versionTimer = C_Timer.NewTimer(2 + math.random() * 10, function()
        versionTimer = nil
        Sync.versionAt = GetTime()
        send("1V", PGM.VERSION)
        sendMySkills()
    end)
end

function handlers.V(f, sender, rec)
    noteUser(rec, f[2])
end

function handlers.H(f, sender, rec)
    local theirs = tonumber(f[2]) or 0
    local _, s = store()
    noteUser(rec, f[3])
    answerVersion()
    -- They're further along than me: say hello myself, so an officer
    -- catches me up. Once: several hellos in a row don't each schedule one.
    if theirs > s.caught and not Sync.helloPending and GetTime() - Sync.helloAt > HELLO_GAP then
        Sync.helloPending = true
        C_Timer.After(2 + math.random() * 4, function()
            Sync.helloPending = nil
            sendHello()
        end)
    end
    -- I'm an officer and hold something newer than they've caught up to:
    -- offer, unless another officer offers them as much first. One offer
    -- per player, so a second hello doesn't cancel the first player's.
    local key = norm(sender)
    if PGM:CanEdit() and s.newest > theirs and key ~= "" then
        local pending = Sync.offerTimers[key]
        if pending then pending.timer:Cancel() end
        local have = s.newest
        Sync.offerTimers[key] = { newest = have, timer = C_Timer.NewTimer(1 + math.random() * 4, function()
            Sync.offerTimers[key] = nil
            Sync.offered[key] = GetTime()
            send("1O", sender, have)
        end) }
    end
end

function handlers.O(f, sender, rec)
    local target, theirs = f[2], tonumber(f[3]) or 0
    -- Someone else offered the same player at least as much: stand down.
    local pending = Sync.offerTimers[norm(target or "")]
    if pending and theirs >= pending.newest then
        pending.timer:Cancel()
        Sync.offerTimers[norm(target)] = nil
    end
    -- An offer to me, from an officer: gather them for a few seconds, take
    -- the best, and ask from how far I'd caught up.
    if isMe(target) and PGM:IsOfficerRec(rec) then
        offers[#offers + 1] = { sender = sender, newest = theirs }
        if not pickTimer then
            pickTimer = C_Timer.NewTimer(4, function()
                pickTimer = nil
                table.sort(offers, function(a, b) return a.newest > b.newest end)
                local best = offers[1]
                wipe(offers)
                local _, s = store()
                if best and s then
                    Sync.awaiting = GetTime()
                    send("1R", best.sender, math.max(0, s.caught - OVERLAP))
                end
            end)
        end
    end
end

-- Only a request I offered (in the last minute), and one catch-up per
-- player every few minutes: anyone can send an R, and each one costs the
-- whole guild's message allowance.
local DUMP_GAP = 180
function handlers.R(f, sender)
    local target, since = f[2], tonumber(f[3]) or 0
    -- A catch-up for someone else: note it, in case I hear all of it (E).
    if not isMe(target) and target then
        Sync.overheard[norm(target) .. "|" .. norm(sender)] = { since = since, at = GetTime() }
        return
    end
    if not (isMe(target) and PGM:CanEdit()) then return end
    local key = norm(sender)
    local now = GetTime()
    if not (Sync.offered[key] and now - Sync.offered[key] < 60) then return end
    if Sync.dumped[key] and now - Sync.dumped[key] < DUMP_GAP then return end
    Sync.offered[key] = nil
    Sync.dumped[key] = now
    dump(sender, since)
end

function handlers.E(f, sender, rec)
    -- Someone else's catch-up that I heard from its request on, asked from
    -- no later than I'd caught up to: I now hold all of it too. Without
    -- this, each officer edit set off a catch-up for every player online at
    -- their next hello.
    local key = norm(sender) .. "|" .. norm(f[2] or "")
    local heard = Sync.overheard[key]
    if not isMe(f[2]) and heard and PGM:IsOfficerRec(rec) then
        Sync.overheard[key] = nil
        local _, s = store()
        local theirs = clampU(f[4])
        -- A loading screen since (into or out of an instance) means we
        -- may have missed some of it.
        local zoned = (Sync.zonedAt or 0) >= heard.at
        if s and theirs and heard.since <= s.caught and not zoned and not blocked() and GetTime() - heard.at < 600 then
            s.caught = math.max(s.caught, theirs)
            bump(theirs)
        end
    end
    if isMe(f[2]) and PGM:IsOfficerRec(rec) then
        -- I now hold everything that officer had (a record I couldn't use,
        -- like a spot for someone not in my roster, included), so I've
        -- caught up to them. Otherwise we'd keep catching up forever.
        local theirs = clampU(f[4])
        local _, s = store()
        if theirs and s then
            s.caught = math.max(s.caught or 0, theirs)
            bump(theirs)
            -- For Settings: when this copy last caught up, and from whom.
            s.caughtAt, s.caughtFrom = PGM.Now(), rec and rec.short or nil
        end
        Sync.awaiting = nil
        Sync.settled = true
        changed("SYNC")
    end
end

-- Records that write shared data: officers only. "C" is checked inside
-- (guild master only). H/O/R/E are control messages, open to everyone.
local WRITES = { T = true, K = true, M = true, A = true, S = true, P = true, D = true, J = true,
                 n = true, k = true }

local frame = CreateFrame("Frame")
frame:RegisterEvent("CHAT_MSG_ADDON")
PGM:RegisterEvent("PLAYER_ENTERING_WORLD", function() Sync.zonedAt = GetTime() end)
frame:SetScript("OnEvent", function(_, _, prefix, msg, channel, sender)
    prefix, msg, channel, sender = P(prefix), P(msg), P(channel), P(sender)
    if prefix ~= PREFIX or channel ~= "GUILD" or not (msg and sender) then return end
    if not enabled() then return end
    if norm(sender) == norm(myFullName()) then return end
    local g = PGM.GuildDB()
    if not (g and g.seeded) then return end
    local f = { strsplit(SEP, msg) }
    local head = f[1] or ""
    if head:sub(1, 1) ~= "1" then return end   -- a newer protocol than ours
    local kind = head:sub(2, 2)
    local h = handlers[kind]
    if not h then return end
    local rec = senderRec(sender)
    if rec then Sync.officers[sender] = PGM:IsOfficerRec(rec) and PGM.Now() or nil end
    if WRITES[kind] and not PGM:IsOfficerRec(rec) then
        PGM.Debug("sync: ignored", kind, "from non-officer", sender)
        return
    end
    local ok, err = pcall(h, f, sender, rec)
    if not ok then PGM.Debug("sync: error in", kind, err) end
end)

-- ============================================================
-- SESSION
-- ============================================================

-- Once the roster has been read (so we can tell who's an officer), say hello,
-- and again every 20 minutes in case anything was missed.
local started = false
PGM:On("ROSTER", function()
    if started then return end
    local g = PGM.GuildDB()
    if not (g and g.seeded) then return end
    started = true
    -- Count ourselves among the people running it.
    local me = g.members[PGM:MyGuid() or ""]
    if me then
        g.users = g.users or {}
        g.users[me.guid] = { v = PGM.VERSION, seen = PGM.Now() }
    end
    C_Timer.After(8, sendHello)
    C_Timer.NewTicker(HELLO_EVERY, sendHello)
    C_Timer.After(15, function() PGM:SyncMyMain() end)
    C_Timer.After(20, function() PGM:SyncMySkills(true) end)
    -- Bookkeeping that would only grow: ids of nights no longer kept (an
    -- alias for one would only re-add a night past the oldest kept, which
    -- is trimmed again), and addon users not heard from in six months.
    do
        local _, s = store()
        local kept = {}
        for _, r in ipairs(g.raids and g.raids.sessions or {}) do if r.id then kept[r.id] = true end end
        for remote, localId in pairs(s.alias) do
            if not kept[localId] then s.alias[remote] = nil end
        end
        local cutoff = PGM.Now() - 180 * 86400
        for guid, u in pairs(g.users or {}) do
            if (u.seen or 0) < cutoff then g.users[guid] = nil end
        end
    end
    -- Settled: caught up, or clearly not getting a catch-up (no offer in a
    -- minute and a half, or one that never finished in ten minutes). Until
    -- then this copy may be behind on what other officers changed, so
    -- Teams.lua waits for it before importing from notes.
    -- Messages don't go out inside an instance, so time spent there doesn't
    -- count: settled once a hello has been out a minute and a half with no
    -- catch-up under way.
    local quiet = 0
    local settler
    settler = C_Timer.NewTicker(15, function()
        if Sync.settled then settler:Cancel() return end
        if blocked() or Sync.awaiting then return end
        quiet = quiet + 15
        if quiet >= 90 then Sync.settled = true end
    end)
    C_Timer.After(600, function() Sync.settled = true end)
    -- Before 0.7.1 a team's rename, schedule, tags and "Keep in sync" stayed
    -- on the officer's own copy, and didn't change the team's stamp. So once,
    -- the copy that created each team (only it has `created`) re-shares it
    -- one tick newer than that stamp: enough to beat everyone's placeholder,
    -- which has the same stamp, never enough to beat a real edit since.
    C_Timer.After(25, function()
        local _, s = store()
        if not s or s.resent071 or not PGM:CanEdit() then return end
        s.resent071 = true
        for _, t in ipairs(g.teams or {}) do
            if t.created then
                t.u = (t.u or 0) + 1
                mine(t.u)
                sendTeam(t)
            end
        end
    end)
    -- Re-announce the officer cut-off so newcomers get it.
    C_Timer.After(12, function()
        local _, s = store()
        if PGM:IsGuildMaster() and s and s.cfgU then send("1C", s.cfgU, s.officerRank or "") end
    end)
end)

-- Records still waiting to go out when the game closes or reloads (a big
-- import takes a minute or more to send) are kept and sent next session.
-- Only data records (what officers write, plus C and B): hellos would be
-- stale by then, and a catch-up sent for someone else is theirs, not ours to
-- send the whole guild again. Seeing a record twice changes nothing, so
-- resending is always safe.
local KEEP = { C = true, B = true, a = true }
for kind in pairs(WRITES) do KEEP[kind] = true end
local MAX_PENDING = 300
local logout = CreateFrame("Frame")
logout:RegisterEvent("PLAYER_LOGOUT")
logout:SetScript("OnEvent", function()
    local g = PGM.GuildDB()
    if not (g and g.sync) then return end
    local keep = {}
    -- Last session's leftovers that haven't been re-queued yet (a reload
    -- right after login) come along too, first.
    if not Sync.resumedDone then
        for _, msg in ipairs(g.sync.pending or {}) do
            if #keep < MAX_PENDING then keep[#keep + 1] = msg end
        end
    end
    for _, q in ipairs({ Sync.queue, Sync.bulk }) do
        for _, msg in ipairs(q) do
            if #keep < MAX_PENDING and KEEP[msg:sub(2, 2)] and not Sync.catchUp[msg] then keep[#keep + 1] = msg end
        end
    end
    g.sync.pending = #keep > 0 and keep or nil
end)

PGM:On("ROSTER", function()
    local g = PGM.GuildDB()
    if Sync.resumed or not (g and g.seeded) then return end
    Sync.resumed = true
    C_Timer.After(20, function()
        Sync.resumedDone = true
        local _, s = store()
        local pending = s and s.pending
        if not pending then return end
        s.pending = nil
        for _, msg in ipairs(pending) do enqueue(msg, true) end
    end)
end)

function PGM:SyncSettled()
    return Sync.settled or not enabled()
end

-- How many officers with the addon we've heard from in the last hour.
function PGM:SyncPeers()
    local n, now = 0, PGM.Now()
    for _, t in pairs(Sync.officers) do
        if now - t < 3600 then n = n + 1 end
    end
    return n
end

-- ============================================================
-- WHO HAS THE ADDON
-- ============================================================

-- "0.10.2" as comparable numbers; anything odd sorts as oldest.
local function versionParts(v)
    local a, b, c = tostring(v or ""):match("^(%d+)%.(%d+)%.?(%d*)")
    return tonumber(a) or 0, tonumber(b) or 0, tonumber(c) or 0
end

function PGM.NewerVersion(a, b)
    local a1, a2, a3 = versionParts(a)
    local b1, b2, b3 = versionParts(b)
    if a1 ~= b1 then return a1 > b1 end
    if a2 ~= b2 then return a2 > b2 end
    return a3 > b3
end

-- ============================================================
-- IS OURS OUT OF DATE?
-- ============================================================
-- A guildie's copy newer than ours means there's an update out. Said once a
-- session, in chat and only to us (nothing ever goes to guild chat), and
-- kept for the window's footer. Builds that aren't releases ("dev") never
-- compare.

local UPDATE_HEARD_WITHIN = 14 * 86400

local function release(v)
    return type(v) == "string" and v:match("^%d+%.%d+") ~= nil
end

function PGM:NoteVersionSeen(v)
    if not (release(v) and release(PGM.VERSION)) then return end
    if not PGM.NewerVersion(v, PGM.VERSION) then return end
    if Sync.newerSeen and not PGM.NewerVersion(v, Sync.newerSeen) then return end
    Sync.newerSeen = v
    if not Sync.toldUpdate then
        Sync.toldUpdate = true
        PGM.Print((PGM.NAME .. " v%s is out (you have v%s). Update from CurseForge or GitHub.")
            :format(v, PGM.VERSION))
    end
    changed("SYNC")
end

-- The newest version heard from the guild, if it's newer than ours.
function PGM:UpdateAvailable()
    return Sync.newerSeen
end

-- At login, versions heard in earlier sessions count too, so an update is
-- mentioned even when nobody running it is online right now.
PGM:On("ROSTER", function()
    if Sync.checkedSaved then return end
    local g = PGM.GuildDB()
    if not (g and g.seeded) then return end
    Sync.checkedSaved = true
    local now = PGM.Now()
    for _, u in pairs(g.users or {}) do
        if u.seen and now - u.seen <= UPDATE_HEARD_WITHIN then PGM:NoteVersionSeen(u.v) end
    end
end)

-- Members known to run the addon: { guid, rec, v, seen, outdated }, newest
-- version first. "Latest" is the newest anyone in the guild has.
function PGM:AddonUsers()
    local g = PGM.GuildDB()
    local out, latest = {}, PGM.VERSION
    for guid, u in pairs(g and g.users or {}) do
        local rec = g.members[guid]
        if rec then
            out[#out + 1] = { guid = guid, rec = rec, v = u.v, seen = u.seen }
            if PGM.NewerVersion(u.v, latest) then latest = u.v end
        end
    end
    for _, it in ipairs(out) do it.outdated = PGM.NewerVersion(latest, it.v) end
    table.sort(out, function(a, b)
        if a.rec.online ~= b.rec.online then return a.rec.online end
        return PGM.NameLess(a.rec.short, b.rec.short)
    end)
    return out, latest
end

-- The same, one row per player: their main (or the character itself when
-- no main is known), with every character of theirs that runs it, newest
-- heard first. A player's version is their newest; they're out of date if
-- even that is behind. Online first, then by name.
function PGM:AddonUsersByMain()
    local users, latest = PGM:AddonUsers()
    local g = PGM.GuildDB()
    local byMain, out = {}, {}
    for _, it in ipairs(users) do
        local main = PGM:MainOf(it.guid) or it.guid
        local p = byMain[main]
        if not p then
            p = { guid = main, rec = g.members[main] or it.rec, chars = {}, seen = 0 }
            byMain[main] = p
            out[#out + 1] = p
        end
        table.insert(p.chars, it)
        if not p.v or PGM.NewerVersion(it.v, p.v) then p.v = it.v end
        p.seen = math.max(p.seen, it.seen or 0)
        p.online = p.online or it.rec.online or false
    end
    for _, p in ipairs(out) do
        p.outdated = PGM.NewerVersion(latest, p.v)
        table.sort(p.chars, function(a, b)
            if a.guid == p.guid then return true end
            if b.guid == p.guid then return false end
            return (a.seen or 0) > (b.seen or 0)
        end)
    end
    table.sort(out, function(a, b)
        if a.online ~= b.online then return a.online end
        return PGM.NameLess(a.rec.short, b.rec.short)
    end)
    return out, latest, #users
end

function PGM:AddonUserOf(guid)
    local g = PGM.GuildDB()
    return g and g.users and g.users[guid]
end
