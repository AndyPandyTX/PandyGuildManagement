-- Notes.lua: the guild's notes, such as who brings which raid mats, or the
-- raid rules. Everyone running the addon can read them; officers write them.
-- Sync.lua shares them (records n and k, officers only, newest wins), and a
-- catch-up brings them to anyone who was offline.

local _, NS = ...
local PGM = NS.PGM

PGM.NOTE_TITLE_MAX = 40      -- bytes
PGM.NOTE_TEXT_MAX = 2000     -- bytes: about ten addon messages
PGM.NOTES_MAX = 20

local function notes()
    local g = PGM.GuildDB(true)
    if not g then return nil end
    return PGM.GuildNotes(g)
end

-- At most `max` bytes, cut between characters, not inside one.
local function cut(text, max)
    if #text <= max then return text end
    local to = max
    while to > 0 and text:byte(to + 1) and text:byte(to + 1) >= 0x80 and text:byte(to + 1) < 0xC0 do
        to = to - 1
    end
    return text:sub(1, to)
end
PGM.NoteCut = cut

local function trim(s)
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- ============================================================
-- READ AND UNREAD
-- ============================================================
-- Each copy remembers the version of each note it has shown: a newer one
-- is unread. The first time (an upgrade), what's already here counts as
-- read, so nobody is told about notes they've had for weeks.

local function seen()
    local g = PGM.GuildDB(true)
    if not g then return nil end
    if not g.noteSeen then
        g.noteSeen = {}
        for id, e in pairs(PGM.GuildNotes(g)) do g.noteSeen[id] = e.u or 0 end
    end
    return g.noteSeen
end

function PGM:NoteUnread(id)
    local all, s = notes(), seen()
    local e = all and id and all[id]
    return (e and s and (e.u or 0) > (s[id] or 0)) and true or false
end

-- How many are unread, and their titles by name.
function PGM:UnreadNotes()
    local titles = {}
    for id, e in pairs(notes() or {}) do
        if PGM:NoteUnread(id) then titles[#titles + 1] = e.title or "?" end
    end
    table.sort(titles, function(a, b) return a:lower() < b:lower() end)
    return #titles, titles
end

function PGM:MarkNoteRead(id)
    local all, s = notes(), seen()
    local e = all and id and all[id]
    if not (e and s) or (s[id] or 0) >= (e.u or 0) then return false end
    s[id] = e.u or 0
    PGM:Fire("NOTES")
    return true
end

-- Told in chat, to this player only (never guild chat), once a few have
-- had time to arrive together: a catch-up at login brings them in a burst.
local NOTICE_WAIT = 5
local arrived, waiting, told = {}, false, false

local function wantsNotice()
    local opts = PGM.opt("announce")
    return not (type(opts) == "table" and opts.note == false)
end

local function tell()
    waiting = false
    local all = notes() or {}
    local added, changed, last = {}, {}, nil
    for id, isNew in pairs(arrived) do
        local e = all[id]
        if e and PGM:NoteUnread(id) then
            local list = isNew and added or changed
            list[#list + 1] = e.title or "?"
            last = e
        end
    end
    arrived = {}
    local n = #added + #changed
    if n == 0 or not wantsNotice() then return end
    told = true
    local open = " |cff55d194/pgm notes|r"
    if n == 1 then
        PGM.Print(("Guild note %s: %s%s.%s"):format(#added == 1 and "added" or "updated", last.title or "?",
            last.by and (" (by " .. last.by .. ")") or "", open))
        return
    end
    local titles = {}
    for _, t in ipairs(added) do titles[#titles + 1] = t end
    for _, t in ipairs(changed) do titles[#titles + 1] = t end
    table.sort(titles, function(a, b) return a:lower() < b:lower() end)
    local more = #titles > 4 and (" +" .. (#titles - 4)) or ""
    for i = #titles, 5, -1 do titles[i] = nil end
    PGM.Print(("%d guild notes added or updated: %s%s.%s"):format(n, table.concat(titles, ", "), more, open))
end

-- Sync.lua, before it stores a note that came in: was the version we had
-- read (or is there none)? Asked first, so the first-time baseline above
-- doesn't swallow the newcomer.
function PGM:NoteWasRead(id)
    local all, s = notes(), seen()
    local e = all and all[id]
    if not e then return true, true end   -- read, and new
    return (s and (s[id] or 0) >= (e.u or 0)) and true or false, false
end

-- ...and after: a note saved with "Don't notify" stays read if it was
-- (a typo fix); anything else is unread, and told soon.
function PGM:NoteArrived(id, wasRead, isNew)
    local all, s = notes(), seen()
    local e = all and all[id]
    if not (e and s) then return end
    if e.q then
        if wasRead then s[id] = e.u or 0 end
        return
    end
    arrived[id] = isNew and true or false
    if not waiting then
        waiting = true
        C_Timer.After(NOTICE_WAIT, tell)
    end
end

-- At login: anything still unread from before, once the catch-up has had
-- its say (it tells of what it brings itself).
PGM:On("LOGIN", function()
    C_Timer.After(30, function()
        if told or waiting or not wantsNotice() then return end
        local n, titles = PGM:UnreadNotes()
        if n == 0 then return end
        local more = n > 4 and (" +" .. (n - 4)) or ""
        for i = #titles, 5, -1 do titles[i] = nil end
        PGM.Print(("%d guild note%s you haven't read: %s%s. |cff55d194/pgm notes|r"):format(
            n, n == 1 and "" or "s", table.concat(titles, ", "), more))
    end)
end)

-- The notes, by title: { id, title, text, by, u }.
function PGM:Notes()
    local list = {}
    for id, e in pairs(notes() or {}) do
        list[#list + 1] = { id = id, title = e.title or "", text = e.text or "", by = e.by, u = e.u }
    end
    table.sort(list, function(a, b)
        local x, y = a.title:lower(), b.title:lower()
        if x ~= y then return x < y end
        return a.id < b.id
    end)
    return list
end

function PGM:NoteById(id)
    local e = id and (notes() or {})[id]
    if not e then return nil end
    return { id = id, title = e.title or "", text = e.text or "", by = e.by, u = e.u }
end

-- An officer's new note (id nil) or edit. Returns the note's id, or nil
-- and why not. quiet: don't tell the guild it changed (a small fix).
function PGM:SaveNote(id, title, text, quiet)
    if not PGM:CanEdit() then return nil, "Only officers can change the guild's notes." end
    local all = notes()
    if not all then return nil, "Not in a guild." end
    title = cut(trim(((title or ""):gsub("[%z\031\r\n]", " "))), PGM.NOTE_TITLE_MAX)
    if title == "" then return nil, "Give the note a title." end
    text = cut(((text or ""):gsub("[%z\031\r]", "")), PGM.NOTE_TEXT_MAX)
    local e = id and all[id]
    if not e then
        local n = 0
        for _ in pairs(all) do n = n + 1 end
        if n >= PGM.NOTES_MAX then return nil, ("At most %d notes: delete one first."):format(PGM.NOTES_MAX) end
        id = ("%d-%d"):format(PGM.Now(), math.random(1000, 9999))
        e = {}
        all[id] = e
    end
    e.title, e.text = title, text
    e.by = PGM.Plain(UnitName("player")) or e.by
    e.u = PGM.Stamp(e.u)
    e.q = quiet and true or nil
    local s = seen()
    if s then s[id] = e.u end   -- my own edit is read
    PGM:SyncNote(id)
    PGM:Fire("NOTES")
    return id
end

function PGM:DeleteNote(id)
    if not PGM:CanEdit() then return false end
    local all = notes()
    if not (all and id and all[id]) then return false end
    local u = all[id].u
    all[id] = nil
    PGM:SyncNoteDeleted(id, u)
    PGM:Fire("NOTES")
    return true
end
