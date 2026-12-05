-- Whispers.lua: who's whispering about my group, on WoW Forever only.
-- Forever's Looking for Group has no applications: people whisper the
-- leader, and those whispers scroll away between everything else in chat.
-- While my group is listed there and it's mine to fill (I lead it, or I'm
-- alone), each whisper is kept under the person who sent it, with their
-- class, their level when it can be known, and my replies. Only whispers:
-- never say, yell, party or raid. Nothing is sent and nothing is saved, so
-- the list is gone at a reload.

local _, NS = ...
local G = NS.G
local PGM = G.PGM

if not PGM.IS_FOREVER then return end

local KEEP = 30 * 60     -- a person goes this long after the last line with them
local MAX_PEOPLE = 60
local MAX_MSGS = 30      -- per person; the oldest go first
local WRAP = 60          -- characters to a line when a person is opened

local people = {}        -- [key] = { key, name, short, guid, class, level, role, first, last, msgs, unread, open }

local function secret(v)
    return issecretvalue and issecretvalue(v)
end

local plain = G.PlainChat   -- colours and links down to their names (Chat.lua)

-- "Maku Stormblade" and "Maku Stormblade-Realm" are the same person: a name
-- with no realm is on mine.
local function keyOf(name)
    if not name:find("-", 1, true) then
        name = name .. "-" .. ((GetNormalizedRealmName and GetNormalizedRealmName()) or "")
    end
    return name:lower()
end

-- ============================================================
-- READING A WHISPER
-- ============================================================

local ROLE_WORD = { tank = "T", tanks = "T", tanking = "T", heal = "H", heals = "H", healer = "H", healing = "H",
                    healz = "H", dps = "D", dd = "D", damage = "D" }
local LEVEL_WORD = { lvl = true, level = true, lv = true, lev = true, l = true }
local CLASS_WORD = { warrior = "WARRIOR", warr = "WARRIOR", priest = "PRIEST", mage = "MAGE", rogue = "ROGUE",
                     druid = "DRUID", paladin = "PALADIN", pally = "PALADIN", pala = "PALADIN", shaman = "SHAMAN",
                     sham = "SHAMAN", shammy = "SHAMAN", hunter = "HUNTER", warlock = "WARLOCK", lock = "WARLOCK" }
-- The game's own class names too, for clients not in English.
for _, names in ipairs({ LOCALIZED_CLASS_NAMES_MALE or {}, LOCALIZED_CLASS_NAMES_FEMALE or {} }) do
    for token, name in pairs(names) do
        if type(name) == "string" and type(token) == "string" then CLASS_WORD[name:lower()] = token end
    end
end

-- What a whisper says about its sender: { level, class, role }, each only
-- when it's said. A number is a level after "lvl" or before it, beside a
-- class or a role ("60 mage", "tank 58"), or alone as the whole whisper.
-- A bare number anywhere else isn't ("can I bring 2 friends?"), and beside
-- a class or role it has to be 10 or more ("we have 2 dps").
function G.ReadWhisper(text)
    local out = {}
    if type(text) ~= "string" then return out end
    local low = plain(text):lower():gsub("(%d)(%a)", "%1 %2"):gsub("(%a)(%d)", "%1 %2")
    local words = {}
    for w in low:gmatch("[^%s%p]+") do words[#words + 1] = w end
    local cap = PGM.MaxLevel()
    for i, w in ipairs(words) do
        out.role = out.role or ROLE_WORD[w]
        out.class = out.class or CLASS_WORD[w]
        local n = w:match("^%d+$") and tonumber(w)
        if n and not out.level and n >= 1 and n <= cap then
            local before, after = words[i - 1] or "", words[i + 1] or ""
            local beside = ROLE_WORD[before] or ROLE_WORD[after] or CLASS_WORD[before] or CLASS_WORD[after]
            if LEVEL_WORD[before] or LEVEL_WORD[after] or #words == 1 or (beside and n >= 10) then
                out.level = n
            end
        end
    end
    return out
end

-- Text cut into lines of at most `width` characters, at spaces. A word
-- longer than a line is cut too, never inside a character.
function G.WrapText(text, width)
    local lines, line = {}, ""
    for word in text:gmatch("%S+") do
        while #word > width do
            if line ~= "" then lines[#lines + 1], line = line, "" end
            local cut = width
            while cut > 1 and (word:byte(cut + 1) or 0) >= 128 and (word:byte(cut + 1) or 0) < 192 do cut = cut - 1 end
            lines[#lines + 1] = word:sub(1, cut)
            word = word:sub(cut + 1)
        end
        if line == "" then
            line = word
        elseif #line + 1 + #word <= width then
            line = line .. " " .. word
        else
            lines[#lines + 1], line = line, word
        end
    end
    if line ~= "" or #lines == 0 then lines[#lines + 1] = line end
    return lines
end

-- ============================================================
-- WHO'S WHISPERED
-- ============================================================

-- Collecting now? Only while my group is in Looking for Group and it's mine
-- to fill. Someone else's group is theirs to handle.
function G:WhispersOn()
    return G:IsListed() and G.IsLeader()
end

local function inMyGroup(key)
    for _, m in ipairs(G.GroupNames()) do
        if keyOf(m.name) == key then return true end
    end
    return false
end

-- Class and level from what the game or the guild roster knows. The game
-- may not know a stranger's class yet when their first whisper lands, so
-- this is asked again each time the list is drawn.
local function lookUp(p)
    p.rec = p.rec or G.RecByName(p.name)
    if p.rec then
        p.class = p.class or p.rec.class
        if not p.said then p.level = p.rec.level or p.level end
    end
    if not p.class and p.guid and GetPlayerInfoByGUID then
        local ok, _, class = pcall(GetPlayerInfoByGUID, p.guid)
        if ok and type(class) == "string" and not secret(class) and class ~= "" then p.class = class end
    end
end

-- True when anyone went.
local function prune()
    local now, n, oldest, oldestAt, went = GetTime(), 0, nil, math.huge, false
    for key, p in pairs(people) do
        if now - p.last > KEEP then
            people[key], went = nil, true
        else
            n = n + 1
            if p.last < oldestAt then oldest, oldestAt = key, p.last end
        end
    end
    if n > MAX_PEOPLE and oldest then people[oldest], went = nil, true end
    return went
end

local function addLine(p, text, mine)
    p.msgs[#p.msgs + 1] = { at = GetTime(), text = text, mine = mine or nil }
    if #p.msgs > MAX_MSGS then table.remove(p.msgs, 1) end
    p.last = GetTime()
end

-- A whisper to me. Someone new gets a row only while collecting; someone
-- already listed keeps theirs going either way.
function G:OnWhisper(text, sender, guid)
    if secret(text) or secret(sender) or type(text) ~= "string" or type(sender) ~= "string" or sender == "" then return end
    if secret(guid) or type(guid) ~= "string" then guid = nil end
    if guid and guid == UnitGUID("player") then return end
    local key = keyOf(sender)
    local p, new = people[key], false
    if not p then
        if not G:WhispersOn() or inMyGroup(key) then return end
        p = { key = key, name = sender, short = sender:match("^([^-]+)") or sender, guid = guid,
              first = GetTime(), last = GetTime(), msgs = {}, unread = 0 }
        people[key], new = p, true
    end
    p.guid = p.guid or guid
    addLine(p, text)
    if not p.open then p.unread = p.unread + 1 end
    local read = G.ReadWhisper(text)
    -- The first level they give is theirs; a later number may be a friend's.
    if read.level and not p.said then p.level, p.said = read.level, true end
    p.role = read.role or p.role
    lookUp(p)
    p.class = p.class or read.class
    prune()
    G:Fire("WHISPERS", new and p or nil)
end

-- My reply: kept only under someone who's already here.
function G:OnWhisperSent(text, target)
    if secret(text) or secret(target) or type(text) ~= "string" or type(target) ~= "string" then return end
    local p = people[keyOf(target)]
    if not p then return end
    addLine(p, text, true)
    p.unread = 0   -- answered is read
    G:Fire("WHISPERS")
end

-- The game told us someone's level (a /who answer): fill it in, unless
-- they've said it themselves.
function G:WhisperSeen(name, level, class)
    if type(name) ~= "string" or secret(name) then return end
    local p = people[keyOf(name)]
    if not p then return end
    if type(level) == "number" and level > 0 and not p.said then p.level = level end
    if type(class) == "string" and class ~= "" then p.class = p.class or class end
    G:Fire("WHISPERS")
end

-- By class, then level (highest first), then who whispered first. What
-- isn't known sorts last.
local function className(p)
    return p.class and ((LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[p.class]) or p.class) or nil
end
local function order(a, b)
    local ca, cb = className(a), className(b)
    if ca ~= cb then
        if not ca or not cb then return ca ~= nil end
        return ca < cb
    end
    if a.level ~= b.level then
        if not a.level or not b.level then return a.level ~= nil end
        return a.level > b.level
    end
    if a.first ~= b.first then return a.first < b.first end
    return a.key < b.key
end

-- The rows to draw and how many people they are: each person, and under an
-- opened one their whispers and my replies as { line, mine, at, full, p },
-- oldest first, long ones over several rows (`at` on the first only).
function G:WhisperRows()
    prune()
    local list = {}
    for _, p in pairs(people) do
        lookUp(p)
        p.className = className(p)
        list[#list + 1] = p
    end
    table.sort(list, order)
    local rows = {}
    for _, p in ipairs(list) do
        rows[#rows + 1] = p
        if p.open then
            for _, m in ipairs(p.msgs) do
                local shown = (m.mine and "You: " or "") .. plain(m.text)
                for i, line in ipairs(G.WrapText(shown, WRAP)) do
                    rows[#rows + 1] = { line = line, mine = m.mine, at = i == 1 and m.at or nil, full = shown, p = p }
                end
            end
        end
    end
    return rows, #list
end

function G:WhisperCount()
    local n, unread = 0, 0
    for _, p in pairs(people) do
        n = n + 1
        if p.unread > 0 then unread = unread + 1 end
    end
    return n, unread
end

-- Open or close a person's whispers. Opening reads them.
function G:WhisperToggle(key)
    local p = people[key]
    if not p then return end
    p.open = not p.open
    if p.open then p.unread = 0 end
    G:Fire("WHISPERS")
end

function G:WhisperDismiss(key)
    if not people[key] then return end
    people[key] = nil
    G:Fire("WHISPERS")
end

function G:WhisperClear()
    if not next(people) then return end
    people = {}
    G:Fire("WHISPERS")
end

-- Invite from the row. A raid listing's party becomes a raid first, when
-- it has to, so the invite goes through.
function G:WhisperInvite(key)
    local p = people[key]
    if not p then return false end
    if G.RaidUp then G:RaidUp() end
    PGM.UI:Invite({ name = p.name, short = p.short })
    p.invited = GetTime()
    p.unread = 0   -- dealt with is read
    G:Fire("WHISPERS")
    return true
end

function G:WhisperReply(key)
    local p = people[key]
    if not p then return false end
    PGM.UI:Whisper({ name = p.name, short = p.short })
    if p.unread > 0 then
        p.unread = 0
        G:Fire("WHISPERS")
    end
    return true
end

-- ============================================================
-- WHEN
-- ============================================================

G:RegisterEvent("CHAT_MSG_WHISPER", function(_, text, sender, _, _, _, _, _, _, _, _, _, guid)
    G:OnWhisper(text, sender, guid)
end)
G:RegisterEvent("CHAT_MSG_WHISPER_INFORM", function(_, text, target)
    G:OnWhisperSent(text, target)
end)

-- In my group now: no longer someone asking.
G:RegisterEvent("GROUP_ROSTER_UPDATE", function()
    if not next(people) then return end
    local gone = false
    for _, m in ipairs(G.GroupNames()) do
        local key = keyOf(m.name)
        if people[key] then people[key], gone = nil, true end
    end
    if gone then G:Fire("WHISPERS") end
end)

-- /who answers, wherever the game puts them: the Who window's list, or a
-- line in chat ("[Name]: Level 60 Human Mage - Stormwind").
G:RegisterEvent("WHO_LIST_UPDATE", function()
    local F = C_FriendList
    if not (next(people) and F and F.GetNumWhoResults and F.GetWhoInfo) then return end
    local ok, n = pcall(F.GetNumWhoResults)
    if not ok or type(n) ~= "number" or secret(n) then return end
    for i = 1, n do
        local good, info = pcall(F.GetWhoInfo, i)
        if good and type(info) == "table" and not secret(info.fullName) then
            G:WhisperSeen(info.fullName, not secret(info.level) and info.level or nil,
                not secret(info.filename) and info.filename or nil)
        end
    end
end)

-- The game's own who line as a pattern, and which capture is the level.
local function whoPattern(fmt)
    if type(fmt) ~= "string" then return nil end
    local n, levelAt = 0, nil
    local pat = fmt:gsub("%%%d*%$?([sd])", function(kind)
        n = n + 1
        if kind == "d" then levelAt = levelAt or n end
        return kind == "d" and "\1" or "\2"
    end)
    pat = pat:gsub("[%(%)%.%+%-%*%?%[%]%^%$%%]", "%%%0"):gsub("\1", "(%%d+)"):gsub("\2", "(.-)")
    return levelAt and ("^" .. pat .. "$") or nil, levelAt
end
local whoLines
G:RegisterEvent("CHAT_MSG_SYSTEM", function(_, text)
    if not next(people) or secret(text) or type(text) ~= "string" then return end
    if not whoLines then
        whoLines = {}
        for _, name in ipairs({ "WHO_LIST_GUILD_FORMAT", "WHO_LIST_FORMAT" }) do
            local pat, levelAt = whoPattern(_G[name])
            if pat then whoLines[#whoLines + 1] = { pat, levelAt } end
        end
    end
    for _, w in ipairs(whoLines) do
        local caps = { text:match(w[1]) }
        if #caps > 0 then
            G:WhisperSeen(caps[1], tonumber(caps[w[2]]))
            return
        end
    end
end)

-- Old rows go by themselves. (The window keeps its own ages ticking.)
G.Every(30, function()
    if next(people) and prune() then G:Fire("WHISPERS") end
end)
