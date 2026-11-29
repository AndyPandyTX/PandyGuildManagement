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
    g.notes = g.notes or {}
    return g.notes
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
-- and why not.
function PGM:SaveNote(id, title, text)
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
