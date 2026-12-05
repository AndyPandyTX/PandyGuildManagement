-- Notes.lua (UI): the guild's notes. Everyone reads them; officers get New,
-- Edit and Delete. Left: the notes by title. Right: the one picked, or its
-- editor.

local _, NS = ...
local PGM = NS.PGM
local C = PGM.C
local UI = PGM.UI
local W = UI.W

-- picked: the note showing. editing: its id, "new", or nil.
-- quiet: the editor's "Don't notify", for this save only.
local state = { picked = nil, editing = nil, quiet = false }

StaticPopupDialogs.PANDYGUILD_DELETE_NOTE = {
    text = "Delete the note \"%s\" for everyone?",
    button1 = YES, button2 = NO,
    OnAccept = function(_, id)
        PGM:DeleteNote(id)
        if state.picked == id then state.picked = nil end
        -- Another note being written meanwhile is left as it is.
        if state.editing == id then state.editing = nil end
        UI:Refresh()
    end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
}

local function noteRow(list)
    local r = W.Row(list)
    r.sel = r:CreateTexture(nil, "ARTWORK")
    r.sel:SetAllPoints()
    r.sel:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 0.14)
    r.title = W.FS(r, 12, C.text)
    r.title:SetPoint("LEFT", 10, 0)
    r.title:SetPoint("RIGHT", -6, 0)
    r:SetScript("OnClick", function(s)
        if state.editing then return end   -- Save or Cancel first
        state.picked = s.note.id
        UI:Refresh()
    end)
    return r
end

local function noteUpdate(r, note)
    r.note = note
    -- Unread: added or changed since you last looked.
    r.title:SetText(PGM:NoteUnread(note.id) and (PGM.Hex(C.jade) .. "* |r" .. note.title) or note.title)
    r.sel:SetShown(note.id == state.picked)
end

local function whoWhen(note)
    local when = note.u and PGM.AgoText(note.u) or ""
    if note.by then return "Edited by " .. note.by .. (when ~= "" and (", " .. when) or "") end
    return when ~= "" and ("Edited " .. when) or ""
end

-- The editor's multi-line box, in a scroll frame like the paste box's.
local function textArea(parent)
    local box = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    W.Backdrop(box, C.panel, C.frame, 1)
    local sf = CreateFrame("ScrollFrame", nil, box, "UIPanelScrollFrameTemplate")
    sf:SetPoint("TOPLEFT", 6, -6)
    sf:SetPoint("BOTTOMRIGHT", -26, 6)
    local edit = CreateFrame("EditBox", nil, sf)
    edit:SetMultiLine(true)
    edit:SetAutoFocus(false)
    edit:SetFont(STANDARD_TEXT_FONT, 12, "")
    edit:SetTextColor(C.text[1], C.text[2], C.text[3])
    edit:SetWidth(400)
    edit:SetScript("OnEscapePressed", function(s) s:ClearFocus() end)
    sf:SetScrollChild(edit)
    sf:SetScript("OnSizeChanged", function(_, w) edit:SetWidth(math.max(50, w - 4)) end)
    box:EnableMouse(true)
    box:SetScript("OnMouseDown", function() edit:SetFocus() end)
    box.edit = edit
    return box
end

local function build(p)
    p.title = W.FS(p, 14, C.accent)
    p.title:SetPoint("TOPLEFT", 0, -2)
    p.title:SetText("Guild notes")
    p.sub = W.FS(p, 11, C.text2)
    p.sub:SetPoint("TOPLEFT", 0, -26)
    p.sub:SetPoint("TOPRIGHT", -110, -26)
    p.sub:SetWordWrap(true)
    p.new = W.Button(p, "New note", 96, 24, C.jade)
    p.new:SetPoint("TOPRIGHT", 0, 0)
    p.new:SetScript("OnClick", function()
        state.editing = "new"
        UI:Refresh()
    end)

    p.list = W.List(p, 26, noteRow, noteUpdate)
    p.list:SetPoint("TOPLEFT", 0, -54)
    p.list:SetPoint("BOTTOMLEFT")
    p.list:SetWidth(210)

    local card = W.Card(p, "", "")
    card:SetPoint("TOPLEFT", 222, -54)
    card:SetPoint("BOTTOMRIGHT")
    p.card = card
    p.empty = W.FS(p, 12, C.text3)
    p.empty:SetPoint("TOPLEFT", 0, -60)
    p.empty:SetWidth(210)
    p.empty:SetWordWrap(true)

    -- Reading.
    p.edit = W.Button(card, "Edit", 60, 24, C.text2)
    p.edit:SetPoint("TOPRIGHT", -12, -10)
    p.edit:SetScript("OnClick", function()
        state.editing = state.picked
        UI:Refresh()
    end)
    p.delete = W.Button(card, "Delete", 64, 24, C.red)
    p.delete:SetPoint("RIGHT", p.edit, "LEFT", -6, 0)
    p.delete:SetScript("OnClick", function()
        local note = PGM:NoteById(state.picked)
        if note then StaticPopup_Show("PANDYGUILD_DELETE_NOTE", note.title, nil, note.id) end
    end)
    p.scroll = W.Scroll(card)
    p.scroll:SetPoint("TOPLEFT", 14, -50)
    p.scroll:SetPoint("BOTTOMRIGHT", -8, 10)
    p.body = W.FS(p.scroll.child, 12, C.text)
    p.body:SetPoint("TOPLEFT", 0, 0)
    p.body:SetPoint("TOPRIGHT", 0, 0)
    p.body:SetWordWrap(true)
    p.body:SetJustifyV("TOP")

    -- Editing.
    p.save = W.Button(card, "Save", 60, 24, C.jade)
    p.save:SetPoint("TOPRIGHT", -12, -10)
    p.cancel = W.Button(card, "Cancel", 64, 24, C.text2)
    p.cancel:SetPoint("RIGHT", p.save, "LEFT", -6, 0)
    p.cancel:SetScript("OnClick", function()
        state.editing = nil
        UI:Refresh()
    end)
    p.quiet = W.Check(card, "Don't notify", function() return state.quiet end,
        function(on) state.quiet = on and true or false end)
    p.quiet:SetWidth(120)
    p.quiet:SetPoint("TOPLEFT", 130, -11)
    p.quiet.tip = "For a small fix. Otherwise everyone with the addon is told in chat that this note was added or changed, and it's marked unread for them."
    p.titleBox = W.EditBox(card, 10, 22, "Title, such as Raid mats")
    p.titleBox:SetPoint("TOPLEFT", 14, -40)
    p.titleBox:SetPoint("RIGHT", card, "RIGHT", -12, 0)
    p.titleBox:SetMaxBytes(PGM.NOTE_TITLE_MAX + 1)
    p.area = textArea(card)
    p.area:SetPoint("TOPLEFT", 14, -70)
    p.area:SetPoint("BOTTOMRIGHT", -12, 30)
    p.area.edit:SetMaxBytes(PGM.NOTE_TEXT_MAX + 1)
    p.titleBox.onEnter = function() p.area.edit:SetFocus() end
    p.count = W.FS(card, 10, C.text3)
    p.count:SetPoint("BOTTOMRIGHT", -14, 12)
    p.why = W.FS(card, 11, C.red)
    p.why:SetPoint("BOTTOMLEFT", 14, 12)
    p.area.edit:SetScript("OnTextChanged", function(s)
        p.count:SetText(("%d/%d"):format(#(s:GetText() or ""), PGM.NOTE_TEXT_MAX))
    end)
    p.save:SetScript("OnClick", function()
        local id, why = PGM:SaveNote(state.editing ~= "new" and state.editing or nil,
            p.titleBox:GetText(), p.area.edit:GetText(), state.quiet)
        if not id then
            p.why:SetText(why or "")
            return
        end
        p.titleBox:ClearFocus()
        p.area.edit:ClearFocus()
        state.picked, state.editing = id, nil
        UI:Refresh()
    end)
end

local function showEditing(p, on)
    for _, f in ipairs({ p.save, p.cancel, p.titleBox, p.area, p.count, p.why, p.quiet }) do f:SetShown(on) end
end

local function refresh(p)
    local canEdit = PGM:CanEdit()
    local notes = PGM:Notes()
    -- An officer who lost the rank mid-edit, or a note deleted by someone
    -- else while it was open: back to reading.
    if state.editing and (not canEdit or (state.editing ~= "new" and not PGM:NoteById(state.editing))) then
        state.editing = nil
    end
    if not (state.picked and PGM:NoteById(state.picked)) then
        state.picked = notes[1] and notes[1].id or nil
    end

    p.sub:SetText(canEdit and "Everyone with the addon can read these. You can add, change and delete them."
        or "Kept by the officers: who brings what to raid, the rules, and the like.")
    p.new:SetShown(canEdit and not state.editing and #notes < PGM.NOTES_MAX)
    p.list:SetData(notes, true)
    p.empty:SetText(#notes == 0 and not state.editing and (canEdit and "No notes yet. Add one with New note."
        or "The officers haven't written any notes yet.") or "")

    local card = p.card
    if state.editing then
        -- Filled once, when the editor opens; after that it's what's typed.
        if p.editorFor ~= state.editing then
            p.editorFor = state.editing
            local note = state.editing ~= "new" and PGM:NoteById(state.editing)
            p.titleBox:SetText(note and note.title or "")
            p.area.edit:SetText(note and note.text or "")
            p.why:SetText("")
            state.quiet = false
            p.quiet:Sync()
            if not note then p.titleBox:SetFocus() end
        end
        card.title:SetText(state.editing == "new" and "New note" or "Edit note")
        card.sub:SetText("")
        card:Show()
        p.scroll:Hide()
        showEditing(p, true)
        p.edit:Hide()
        p.delete:Hide()
        return
    end
    p.editorFor = nil
    showEditing(p, false)
    local note = state.picked and PGM:NoteById(state.picked)
    card:SetShown(note ~= nil)
    if not note then return end
    PGM:MarkNoteRead(note.id)   -- it's on screen
    card.title:SetText(note.title)
    card.sub:SetText(whoWhen(note))
    p.body:SetText(note.text ~= "" and note.text or (PGM.Hex(C.text3) .. "Nothing written yet.|r"))
    p.scroll.child:SetHeight(math.max(1, p.body:GetStringHeight() or 1))
    p.scroll:UpdateBar()
    p.scroll:Show()
    p.edit:SetShown(canEdit)
    p.delete:SetShown(canEdit)
end

UI:AddTab({ id = "notes", label = "Notes", build = build, refresh = refresh })
