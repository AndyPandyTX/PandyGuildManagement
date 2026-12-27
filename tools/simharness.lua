-- Multi-client simulation of PandyGuildManagement's guild sync.
-- Each simulated player loads the real addon files into its own environment
-- with stubbed WoW APIs; addon messages travel over a shared fake guild channel.

local BASE = 1800000000
local T = 0
local timers, bus = {}, {}
local clients = {}
local failures, passes = 0, 0

local function check(cond, label)
    if cond then passes = passes + 1 else failures = failures + 1 print("FAIL: " .. label) end
end

-- ---------- scheduler ----------
local function schedule(at, fn, every)
    local t = { at = at, fn = fn, every = every }
    table.insert(timers, t)
    return t
end
local C_Timer = {
    After = function(d, fn) schedule(T + d, fn) end,
    NewTicker = function(d, fn)
        local t = schedule(T + d, fn, d)
        return { Cancel = function() t.cancelled = true end }
    end,
    NewTimer = function(d, fn)
        local t = schedule(T + d, fn)
        return { Cancel = function() t.cancelled = true end }
    end,
}

local function run(seconds, step)
    step = step or 0.05
    local stop = T + seconds
    while T < stop do
        T = T + step
        -- deliver addon messages
        local due = {}
        for i = #bus, 1, -1 do
            if bus[i].at <= T then table.insert(due, 1, table.remove(bus, i)) end
        end
        for _, m in ipairs(due) do
            for _, c in pairs(clients) do
                c.fire("CHAT_MSG_ADDON", m.prefix, m.msg, m.chan, m.from)
            end
        end
        -- run timers
        table.sort(timers, function(a, b) return a.at < b.at end)
        local i = 1
        while i <= #timers do
            local t = timers[i]
            if t.cancelled then
                table.remove(timers, i)
            elseif t.at <= T then
                if t.every then t.at = t.at + t.every else table.remove(timers, i) i = i - 1 end
                local ok, err = pcall(t.fn)
                if not ok then print("TIMER ERROR: " .. tostring(err)) failures = failures + 1 end
                i = i + 1
            else
                break
            end
        end
    end
end

-- ---------- the guild ----------
local REALM = "MalGanis"
local function gid(n) return ("Player-3676-%08X"):format(n) end
local ROSTER = {
    { gid(1),  "Deathsquaad", "Guild Master",    0, "PALADIN", "", "" },
    { gid(10), "Nattypandy",  "Officer",         1, "DRUID",   "VA/Main/325/DPS/Heal/Pandy", "" },
    { gid(11), "Magicpayne",  "Officer",         1, "MAGE",    "HO/Main/308/DPS/Payne", "" },
    { gid(12), "Tamarynn",    "Raid Leadership", 2, "MAGE",    "H&M raidlead/Tam", "" },
    { gid(13), "Codiex",      "Member",          5, "DEMONHUNTER", "", "M+ / Social / Fill-in" },
    { gid(14), "Anvar",       "Raider",          4, "HUNTER",  "VA/Main/312/DPS/Anvar", "Team Valor" },
    { gid(15), "Demonpandy",  "Officer Alt",     3, "DEMONHUNTER", "NattyPandy", "" },
    { gid(21), "Atlasqt",     "Raider",          4, "DEATHKNIGHT", "VA/Main/311/DPS+Tank/Atlas.xd", "Team Valor" },
    { gid(22), "Funkyshade",  "Raider",          4, "PRIEST",  "VA/Main/323/HLS/Funky", "" },
    { gid(23), "Selwyne",     "Raider",          4, "DRUID",   "Valor/Main/DPS/317/Reed", "" },
    { gid(24), "Triclops",    "Raid Leadership", 2, "DEATHKNIGHT", "VA/Main/310/Tank/Triclops", "" },
    { gid(25), "Tiferis",     "Raider",          4, "PALADIN", "", "Holy. Valor. 3/12" },
    { gid(26), "Yinsane",     "Trial",           6, "SHAMAN",  "", "Valor Trial" },
    { gid(30), "Codiexalt",   "Member",          5, "WARRIOR", "", "" },
    { gid(40), "Trollboi",    "Member",          5, "ROGUE",   "", "" },
}
local function memberTable()
    local m = {}
    for _, r in ipairs(ROSTER) do
        m[r[1]] = { guid = r[1], name = r[2] .. "-" .. REALM, short = r[2], realm = REALM, rank = r[3],
                    rankIndex = r[4], level = 90, class = r[5], note = r[6], onote = r[7], online = true,
                    lastOnline = BASE }
    end
    return m
end

-- ---------- a client ----------
local function newClient(guid, name)
    local frames = {}
    local env = setmetatable({}, { __index = _G })
    local c = { env = env, name = name .. "-" .. REALM, guid = guid }
    function c.fire(event, ...)
        for _, f in ipairs(frames) do
            if f.events[event] and f.scripts.OnEvent then
                local ok, err = pcall(f.scripts.OnEvent, f, event, ...)
                if not ok then print("EVENT ERROR [" .. name .. "] " .. event .. ": " .. tostring(err)) failures = failures + 1 end
            end
        end
    end
    env.CreateFrame = function()
        local f = { events = {}, scripts = {} }
        function f:RegisterEvent(e) self.events[e] = true end
        function f:UnregisterEvent(e) self.events[e] = nil end
        function f:SetScript(k, fn) self.scripts[k] = fn end
        table.insert(frames, f)
        return f
    end
    env.C_Timer = C_Timer
    env.strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
    env.strjoin = function(sep, ...) return table.concat({ ... }, sep) end
    env.tostringall = function(...) local t = { ... } for i = 1, select("#", ...) do t[i] = tostring(t[i]) end return table.unpack(t, 1, select("#", ...)) end
    env.strsplit = function(sep, s)
        local out, from = {}, 1
        while true do
            local a, b = s:find(sep, from, true)
            if not a then out[#out + 1] = s:sub(from) break end
            out[#out + 1] = s:sub(from, a - 1)
            from = b + 1
        end
        return table.unpack(out)
    end
    env.wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
    env.tContains = function(t, v) for _, x in ipairs(t) do if x == v then return true end end return false end
    env.tIndexOf = function(t, v) for i, x in ipairs(t) do if x == v then return i end end end
    env.unpack = table.unpack
    env.date = os.date
    env.time = os.time
    env.geterrorhandler = function() return function(e) print("ERROR: " .. tostring(e)) failures = failures + 1 end end
    env.DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) c.chat = (c.chat or "") .. m .. "\n" end }
    env.C_AddOns = { GetAddOnMetadata = function() return "sim" end }
    env.SlashCmdList = {}
    env.IsInGuild = function() return true end
    env.GetGuildInfo = function() return "For Honor and Mercy", "x", 1, REALM end
    env.GetNormalizedRealmName = function() return REALM end
    env.UnitGUID = function(u) if u == "player" then return guid end end
    env.UnitFullName = function() return name, REALM end
    env.UnitName = function() return name end
    env.UnitClass = function() return "Druid", "DRUID" end
    env.UnitLevel = function() return 90 end
    env.GetServerTime = function() return BASE + math.floor(T) end
    env.GetTime = function() return T end
    env.InCombatLockdown = function() return false end
    env.IsInInstance = function() return false, "none" end
    env.IsInRaid = function() return false end
    env.GetNumGroupMembers = function() return 0 end
    env.GetInstanceInfo = function() return "Town", "none", 0, "" end
    env.GetNumGuildMembers = function() return 0 end
    env.GetMaxLevelForLatestExpansion = function() return 90 end
    env._G = env
    env.ERR_GUILD_PROMOTE_SSS = "%s has promoted %s to %s."
    env.ERR_GUILD_DEMOTE_SSS = "%s has demoted %s to %s."
    env.ERR_GUILD_REMOVE_SS = "%s has been kicked out of the guild by %s."
    env.ERR_GUILD_LEAVE_S = "%s has left the guild."
    env.GetNumGuildEvents = function() return #(GUILD_EVENTS or {}) end
    env.GetGuildEventInfo = function(i) return table.unpack(GUILD_EVENTS[i]) end
    env.QueryGuildEventLog = function() end
    if FOREVER then
        -- WoW Forever: interface 16001, and the engine's latest expansion
        -- still says 90 while the player's cap is 60.
        env.GetBuildInfo = function() return "1.60.1", "70000", "", 16001 end
        env.GetMaxLevelForPlayerExpansion = function() return 60 end
        -- The loot records below use retail's raid ids; here the game calls
        -- them 30-player raids, so they're found the way Forever's own are.
        env.GetDifficultyInfo = function(id)
            if id >= 14 and id <= 17 then return "Raid", "raid", false, false, false, false, nil, false, 10, 30 end
            return "Dungeon", "party", false, false, false, false, nil, false, 1, 5
        end
    end
    env.C_GuildInfo = {
        GuildRoster = function() end,
        QueryGuildMembersForRecipe = function(line, recipe) LAST_RECIPE_QUERY = { line, recipe } end,
    }
    env.GetGuildRecipeInfoPostQuery = function()
        local a = RECIPE_ANSWER
        if not a then return nil end
        return a.line, a.recipe, #a.members
    end
    env.GetGuildRecipeMember = function(i)
        local m = RECIPE_ANSWER and RECIPE_ANSWER.members[i]
        return m, m
    end
    env.C_TradeSkillUI = {
        IsTradeSkillReady = function() return true end,
        GetAllRecipeIDs = function() return TRADE and TRADE.ids or {} end,
        GetRecipeInfo = function(id) return TRADE.info[id] end,
        GetProfessionInfoByRecipeID = function(id) return TRADE.prof[id] end,
        GetRecipeOutputItemData = function(id) return { itemID = TRADE.item[id] } end,
        GetBaseProfessionInfo = function() return TRADE and TRADE.base and { professionID = TRADE.base } or {} end,
    }
    env.Enum = { SendAddonMessageResult = { AddonMessageThrottle = 3 } }
    c.chatFilters = {}
    env.ChatFrameUtil = { AddMessageEventFilter = function(e, fn) c.chatFilters[e] = fn end }
    env.C_ChatInfo = {
        RegisterAddonMessagePrefix = function() end,
        InChatMessagingLockdown = function() return false end,
        SendAddonMessage = function(prefix, msg, chan)
            assert(#msg <= 255, "message over 255 bytes: " .. #msg)
            table.insert(bus, { at = T + 0.05, prefix = prefix, msg = msg, chan = chan, from = c.name })
            c.sent = (c.sent or 0) + 1
            KINDS = KINDS or {}
            local k = msg:sub(2, 2)
            KINDS[k] = (KINDS[k] or 0) + 1
            return 0
        end,
    }
    local NS = {}
    for _, f in ipairs({ "Core.lua", "Club.lua", "Roster.lua", "GuildEvents.lua", "Alts.lua", "Attendance.lua", "Teams.lua", "Sync.lua", "Grm.lua", "Activity.lua", "Bulk.lua", "Crafters.lua", "Notes.lua", "Away.lua", "News.lua", "Check.lua" }) do
        local fn, err = load(FILES[f], "@" .. f, "t", env)
        if not fn then error(err) end
        fn("PandyGuildManagement", NS)
    end
    c.NS = NS
    c.fire("ADDON_LOADED", "PandyGuildManagement")
    c.fire("PLAYER_LOGIN")
    c.PGM = env.PandyGuildManagement
    local g = c.PGM.GuildDB(true)
    g.members = memberTable()
    g.seeded = BASE
    c.g = g
    c.PGM:Fire("ROSTER")
    clients[name] = c
    return c
end

local function teamNamed(c, name)
    for _, t in ipairs(c.g.teams or {}) do if t.name == name then return t end end
end

-- ================== SCENARIO ==================
local A = newClient(gid(10), "Nattypandy")   -- officer
local B = newClient(gid(11), "Magicpayne")   -- officer
local C = newClient(gid(13), "Codiex")       -- member
local RL = newClient(gid(12), "Tamarynn")    -- raid leadership
local GM = newClient(gid(1), "Deathsquaad")  -- guild master
run(15)

print("-- who has the addon")
run(30)
local users = A.PGM:AddonUsers()
check(#users == 5, "officer sees all 5 copies running (got " .. #users .. ")")
local cUsers = C.PGM:AddonUsers()
check(#cUsers == 5, "member sees all 5 copies running (got " .. #cUsers .. ")")

print("-- permissions")
check(A.PGM:CanEdit(), "officer can edit")
check(RL.PGM:CanEdit(), "raid leadership can edit by default")
check(not C.PGM:CanEdit(), "member cannot edit")
check(C.PGM:CreateTeam("Hack") == nil, "member CreateTeam refused")

print("-- officer creates a team")
local t = A.PGM:CreateTeam("Team Valor")
A.PGM:AddToTeam(t.id, gid(14))
A.PGM:AddToTeam(t.id, gid(21))
A.PGM:CycleRole(t.id, gid(21))          -- DPS -> TANK
-- Straight to a role or status, from the row's menu: only a real change counts.
check(A.PGM:SetSpot(t.id, gid(14), "HEALER", "bench") and t.members[gid(14)].role == "HEALER"
    and t.members[gid(14)].status == "bench", "a role and status can be set outright")
check(not A.PGM:SetSpot(t.id, gid(14), "HEALER") and not C.PGM:SetSpot(t.id, gid(14), "TANK"),
    "...the same again is no change, and a member can't")
A.PGM:SetSpot(t.id, gid(14), "DPS", "core")
run(20)
for _, cl in ipairs({ B, C, RL, GM }) do
    local tt = teamNamed(cl, "Team Valor")
    check(tt ~= nil, cl.name .. " got the team")
    check(tt and tt.members[gid(14)] ~= nil and tt.members[gid(21)] ~= nil, cl.name .. " got both members")
    check(tt and tt.members[gid(21)] and tt.members[gid(21)].role == "TANK", cl.name .. " got the role change")
end

print("-- member forges a write")
C.env.C_ChatInfo.SendAddonMessage("PandyGuildMgmt", table.concat({ "1T", "999-1", tostring(BASE + 100), "Hacked", "", "", "0" }, "\031"), "GUILD")
run(3)
check(teamNamed(A, "Hacked") == nil, "officer ignored member's forged team")
check(teamNamed(B, "Hacked") == nil, "other officer ignored forged team")

print("-- removal sticks through note import")
A.PGM:RemoveFromTeam(t.id, gid(14))     -- Anvar removed by hand
run(10)
local tb = teamNamed(B, "Team Valor")
check(tb and tb.members[gid(14)] == nil and tb.removed and tb.removed[gid(14)], "B sees Anvar removed")
tb.tags = "Valor, VA, V"
B.PGM:TouchTeam(tb)
-- Not before B's catch-up is in (it could undo a removal B hasn't heard of).
check(B.PGM:ImportTeamFromNotes(tb.id) == nil, "importing from notes waits for the catch-up")
B.PGM.Sync.settled = true
local added = B.PGM:ImportTeamFromNotes(tb.id)
check(added == 6, "B imported 6 tagged mains (got " .. tostring(added) .. ")")
check(tb.members[gid(14)] == nil, "import did not re-add removed Anvar")
check(tb.members[gid(15)] == nil, "import skipped the alt Demonpandy")
check(tb.members[gid(10)] ~= nil, "import added officer main Nattypandy (VA note)")
check(tb.members[gid(26)] and tb.members[gid(26)].status == "trial", "Yinsane imported as trial")
check(tb.members[gid(22)] and tb.members[gid(22)].role == "HEALER", "Funkyshade imported as healer (HLS)")
run(25)
local tc = teamNamed(C, "Team Valor")
check(tc and tc.tags == "Valor, VA, V", "member got tags")
local n = 0 for _ in pairs(tc and tc.members or {}) do n = n + 1 end
check(n == 7, "member sees 7 on team (got " .. n .. ")")
check(tc and tc.members[gid(14)] == nil, "member sees Anvar still removed")

print("-- two officers record the same raid night")
local function raid(cl, id, startOff, present, boss)
    local s = { id = id, start = BASE + startOff, stop = BASE + startOff + 3 * 3600, instance = 2810, diffID = 15,
                name = "Manaforge", present = {}, bosses = { boss } }
    for _, gu in ipairs(present) do s.present[gu] = true end
    cl.g.raids = cl.g.raids or { sessions = {} }
    cl.g.raids.sessions = cl.g.raids.sessions or {}
    table.insert(cl.g.raids.sessions, s)
    cl.PGM:SyncRaid(s)
end
raid(A, "r-A", 1000, { gid(10), gid(21), gid(22) }, "Boss One")
raid(B, "r-B", 1300, { gid(11), gid(23), gid(24) }, "Boss Two")
run(25)
for _, cl in ipairs({ A, B, C }) do
    local sessions = cl.g.raids and cl.g.raids.sessions or {}
    check(#sessions == 1, cl.name .. " has one merged raid night (got " .. #sessions .. ")")
    local s = sessions[1] or { present = {}, bosses = {} }
    local p = 0 for _ in pairs(s.present) do p = p + 1 end
    check(p == 6, cl.name .. " merged attendees = 6 (got " .. p .. ")")
    check(#s.bosses == 2, cl.name .. " merged both bosses")
end

print("-- alt link by hand")
A.PGM:LinkAlt(gid(26), gid(25))
run(5)
check(C.g.links[gid(26)] == gid(25), "member got hand-made alt link")
check(C.PGM:KnownMain(gid(26)) == gid(25), "member's alt view updated")
check(not C.PGM:LinkAlt(gid(24), gid(25)), "member can't link alts")

print("-- mains in chat")
do
    local f = C.chatFilters.CHAT_MSG_GUILD
    local function say(msg, guid)
        return f(nil, "CHAT_MSG_GUILD", msg, "Yinsane-" .. REALM, "", "", "", "", 0, 0, "", 0, 1, guid)
    end
    check(f and C.chatFilters.CHAT_MSG_WHISPER and C.chatFilters.CHAT_MSG_PARTY, "filters guild, whisper and party chat")
    local stop, msg, author, _, _, _, _, _, _, _, _, _, guid = say("hi all", gid(26))
    check(stop == false and msg and msg:find("(Tiferis)", 1, true) and msg:sub(-6) == "hi all", "an alt's line starts with their main")
    check(author == "Yinsane-" .. REALM and guid == gid(26), "...and the rest of the line is passed on")
    local _, plain = say("hi all", gid(25))
    check(plain == nil, "a main's own line is left alone")
    C.env.issecretvalue = function(v) return v == "secret" end
    local _, hidden = say("secret", gid(26))
    check(hidden == nil, "a line the game keeps secret is left alone")
    C.env.issecretvalue = nil
    -- In Trade and General too: off keeps mains out of public chat only.
    local function chan(event, msg)
        return C.chatFilters[event](nil, event, msg, "Yinsane-" .. REALM, "", "", "", "", 0, 0, "", 0, 1, gid(26))
    end
    local _, trade = chan("CHAT_MSG_CHANNEL", "wts stuff")
    check(trade and trade:find("(Tiferis)", 1, true), "mains show in Trade by default")
    C.PGM.setOpt("chatMainsPublic", false)
    local _, tradeOff = chan("CHAT_MSG_CHANNEL", "wts stuff")
    local _, sayOff = chan("CHAT_MSG_SAY", "hello")
    local _, yellOff = chan("CHAT_MSG_YELL", "hello")
    check(tradeOff == nil and sayOff == nil and yellOff == nil, "...not in Trade, Say or Yell with the option off")
    local _, guildOn = say("hi all", gid(26))
    local _, partyOn = chan("CHAT_MSG_PARTY", "pull")
    local _, whisperOn = chan("CHAT_MSG_WHISPER", "inv")
    check(guildOn and partyOn and whisperOn and guildOn:find("(Tiferis)", 1, true),
        "...but still in guild, party and whispers")
    C.PGM.setOpt("chatMainsPublic", true)
    C.PGM.setOpt("chatMains", false)
    local _, off = say("hi all", gid(26))
    check(off == nil, "...and every line, with Mains in chat off")
    C.PGM.setOpt("chatMains", true)
end

print("-- late joiner catches up")
local D = newClient(gid(14), "Anvar")
-- While an officer is still sending Anvar's catch-up, they log out: what's
-- left of it is Anvar's, not something to send the whole guild next time.
local dumper
for _ = 1, 60 do
    run(1)
    for _, o in ipairs({ A, B, RL, GM }) do
        if next(o.PGM.Sync.catchUp or {}) and (#o.PGM.Sync.bulk > 0) then dumper = o end
    end
    if dumper then break end
end
check(dumper ~= nil, "(setup: an officer is sending the catch-up)")
if dumper then
    local before = dumper.g.sync.pending
    dumper.fire("PLAYER_LOGOUT")
    local kept = 0
    for _, m in ipairs(dumper.g.sync.pending or {}) do
        if dumper.PGM.Sync.catchUp[m] then kept = kept + 1 end
    end
    check(kept == 0, "a catch-up still going out isn't kept at logout (" .. kept .. ")")
    dumper.g.sync.pending = before
end
run(90)
local td = teamNamed(D, "Team Valor")
check(td ~= nil, "late joiner got the team")
local nd = 0 for _ in pairs(td and td.members or {}) do nd = nd + 1 end
check(nd == 7, "late joiner got 7 members (got " .. nd .. ")")
check(td and td.removed and td.removed[gid(14)], "late joiner knows Anvar was removed")
check(D.g.raids and #D.g.raids.sessions == 1, "late joiner got the raid night")
check(D.g.links[gid(26)] == gid(25), "late joiner got the alt link")

print("-- guild master sets the officer cut-off")
C.env.C_ChatInfo.SendAddonMessage("PandyGuildMgmt", table.concat({ "1C", tostring(BASE + 5000), "5" }, "\031"), "GUILD")
run(3)
check(A.g.sync.officerRank == nil, "member's cut-off message ignored")
GM.PGM:SyncOfficerRank(1)
run(5)
check(RL.g.sync.officerRank == 1, "raid leader received GM cut-off")
check(not RL.PGM:CanEdit(), "raid leadership lost edit after cut-off to rank 2")
check(A.PGM:CanEdit(), "officer keeps edit")
GM.PGM:SyncOfficerRank(nil)
run(5)
check(RL.PGM:CanEdit(), "raid leadership back after GM resets")

print("-- remove then re-add in the same second")
A.PGM:RemoveFromTeam(t.id, gid(21))
A.PGM:AddToTeam(t.id, gid(21))
run(8)
check(teamNamed(C, "Team Valor").members[gid(21)] ~= nil, "member sees the re-add, not the removal")

print("-- inside an instance, messages wait")
A.env.IsInInstance = function() return true, "raid" end
A.PGM:CycleStatus(t.id, gid(21))         -- core -> trial
run(10)
check(teamNamed(C, "Team Valor").members[gid(21)].status == "core", "nothing sent while in the instance")
A.env.IsInInstance = function() return false, "none" end
run(10)
check(teamNamed(C, "Team Valor").members[gid(21)].status == "trial", "sent once out of the instance")

print("-- a member's own recording merges with the officer's")
local mine = { id = "r-C", start = BASE + 90000, stop = BASE + 99000, instance = 2900, name = "Abyss",
               present = { [gid(13)] = true }, bosses = {} }
table.insert(C.g.raids.sessions, mine)
local s2 = { id = "r-A2", start = BASE + 90300, stop = BASE + 99300, instance = 2900, diffID = 16, name = "Abyss",
             present = { [gid(10)] = true, [gid(13)] = true, [gid(21)] = true }, bosses = { "Ula'tek" } }
table.insert(A.g.raids.sessions, s2)
A.PGM:SyncRaid(s2)
run(10)
local abyss = 0
for _, s in ipairs(C.g.raids.sessions) do if s.instance == 2900 then abyss = abyss + 1 end end
check(abyss == 1, "member's own night merged with the officer's (got " .. abyss .. ")")

print("-- team deletion")
A.PGM:DeleteTeam(t.id)
run(5)
check(teamNamed(C, "Team Valor") == nil, "member's team deleted")
check(teamNamed(D, "Team Valor") == nil, "late joiner's team deleted")

print("-- a delete beats an edit made at the same moment")
do
    local race = A.PGM:CreateTeam("Race Team")
    run(5)
    -- One officer deletes it while another renames it twice, so the rename
    -- is newer than the delete. Every copy must still agree.
    A.PGM:DeleteTeam(race.id)
    B.PGM:UpdateTeam(race.id, { name = "Race Team 2" })
    B.PGM:UpdateTeam(race.id, { name = "Race Team 3" })
    run(10)
    local left = {}
    for _, c in ipairs({ A, B, C, D }) do
        if c.PGM:TeamById(race.id) then left[#left + 1] = c.name or "?" end
    end
    check(#left == 0, "every copy agrees the team is gone (" .. table.concat(left, ",") .. ")")
end

print("-- guild notes")
do
    local function note(c, title)
        for _, n in ipairs(c.PGM:Notes()) do if n.title == title then return n end end
    end
    -- An officer's private note about a member is a different thing, kept
    -- in its own table: it's never a guild note.
    A.g.notes[gid(3)] = "Owes me a flask"
    check(#A.PGM:Notes() == 0, "a private member note isn't a guild note")
    local old = { notes = { [gid(3)] = "mine", ["1-1"] = { title = "Old", text = "t", u = 1 } } }
    A.PGM.GuildNotes(old)
    check(old.guildNotes["1-1"] and old.guildNotes["1-1"].title == "Old" and old.notes["1-1"] == nil
        and old.notes[gid(3)] == "mine", "guild notes saved by a test build move to their own table")
    check(C.PGM:SaveNote(nil, "Hack", "x") == nil, "a member can't write a note")
    check(A.PGM:SaveNote(nil, "  ", "x") == nil, "a note needs a title")
    -- A long note, with lines and accented letters, goes out in pieces.
    local lines = {}
    for i = 1, 60 do lines[i] = ("%d. Flasks: Nattypandy, Feasts: Magicpayne, Mats: Tiferis (élixirs)"):format(i) end
    local long = table.concat(lines, "\n")
    local id = A.PGM:SaveNote(nil, "Raid mats", long)
    check(id ~= nil, "an officer writes a note")
    local kept = A.PGM:NoteById(id)
    check(kept and #kept.text <= A.PGM.NOTE_TEXT_MAX and #kept.text > 1900, "it's cut to the cap (" .. (kept and #kept.text or 0) .. " bytes)")
    check(kept and kept.text:sub(-1):byte() < 0x80 or kept.text:sub(-2):match("[\192-\244][\128-\191]$"),
        "...between characters, not inside one")
    run(20)
    for _, c in ipairs({ B, C, D }) do
        local n = note(c, "Raid mats")
        check(n and n.text == kept.text and n.by == "Nattypandy", c.name .. " got the note whole, and who wrote it")
    end
    B.PGM:SaveNote(id, "Raid mats", "Flasks: Magicpayne")
    run(10)
    local n = note(C, "Raid mats")
    check(n and n.text == "Flasks: Magicpayne" and n.by == "Magicpayne", "another officer's edit reaches a member")
    check(#C.PGM:Notes() == 1, "an edit doesn't make a second note")
    -- A member's copy forging a note is ignored.
    C.env.C_ChatInfo.SendAddonMessage("PandyGuildMgmt", table.concat({ "1n", id, tostring(BASE + T + 60), "1", "1", "Codiex\nRaid mats\nhacked" }, "\031"), "GUILD")
    run(3)
    check(note(A, "Raid mats").text == "Flasks: Magicpayne", "a member's forged note is ignored")
    -- An older copy of a piece (a resend from a reload) doesn't undo the edit.
    A.env.C_ChatInfo.SendAddonMessage("PandyGuildMgmt", table.concat({ "1n", id, tostring(kept.u), "1", "1", "Nattypandy\nRaid mats\nold" }, "\031"), "GUILD")
    run(3)
    check(note(C, "Raid mats").text == "Flasks: Magicpayne", "an older version doesn't win")
    local id2 = A.PGM:SaveNote(nil, "Raid rules", "Be on time.")
    run(10)
    -- Someone who wasn't online gets them in their catch-up.
    local NL = newClient(gid(26), "Yinsane")
    run(90)
    check(note(NL, "Raid mats") and note(NL, "Raid mats").text == "Flasks: Magicpayne", "a late joiner gets the notes in catch-up")
    check(note(NL, "Raid rules") ~= nil, "...all of them")
    check(C.PGM:DeleteNote(id2) == false, "a member can't delete a note")
    A.PGM:DeleteNote(id2)
    run(10)
    check(note(B, "Raid rules") == nil and note(C, "Raid rules") == nil and note(NL, "Raid rules") == nil, "a delete reaches everyone")
    -- The deleted note's last version, heard late, doesn't bring it back.
    B.env.C_ChatInfo.SendAddonMessage("PandyGuildMgmt", table.concat({ "1n", id2, tostring(BASE + T), "1", "1", "Magicpayne\nRaid rules\nback" }, "\031"), "GUILD")
    run(3)
    check(note(C, "Raid rules") == nil, "a deleted note stays deleted")
    check(A.g.notes[gid(3)] == "Owes me a flask", "the private note is untouched by all of it")
    -- Told in chat (to yourself only), and unread until it's looked at.
    -- (The notes C was sent before this are unread too: read them first.)
    check(C.PGM:UnreadNotes() > 0, "notes that came in a catch-up are unread")
    for _, n in ipairs(C.PGM:Notes()) do C.PGM:MarkNoteRead(n.id) end
    C.chat, A.chat = "", ""
    local id3 = A.PGM:SaveNote(nil, "Raid times", "Wed and Thu.")
    run(20)
    check(C.chat:find("Guild note added: Raid times (by Nattypandy)", 1, true) ~= nil, "a new note is told in chat: " .. C.chat)
    check(C.PGM:NoteUnread(id3) and select(2, C.PGM:UnreadNotes())[1] == "Raid times", "...and is unread")
    check(not A.PGM:NoteUnread(id3) and not A.chat:find("Guild note", 1, true), "...but not to whoever wrote it")
    check(C.PGM:MarkNoteRead(id3) and not C.PGM:NoteUnread(id3) and C.PGM:UnreadNotes() == 0, "looking at it reads it")
    C.chat = ""
    A.PGM:SaveNote(id3, "Raid times", "Wed and Thurs.", true)
    run(20)
    check(note(C, "Raid times").text == "Wed and Thurs." and not C.PGM:NoteUnread(id3)
        and not C.chat:find("Guild note", 1, true), "a Don't notify save arrives without a word")
    A.PGM:SaveNote(id3, "Raid times", "Wed, Thu and Sun.")
    run(20)
    check(C.chat:find("Guild note updated: Raid times", 1, true) ~= nil and C.PGM:NoteUnread(id3), "the next ordinary edit is told again")
    C.PGM.opt("announce").note = false
    C.PGM:MarkNoteRead(id3)
    C.chat = ""
    A.PGM:SaveNote(id3, "Raid times", "Wed, Thu, Sun.")
    run(20)
    check(not C.chat:find("Guild note", 1, true) and C.PGM:NoteUnread(id3), "with the setting off: no chat line, still marked unread")
    C.PGM.opt("announce").note = nil
    A.PGM:DeleteNote(id3)
    run(10)
    check(C.PGM:UnreadNotes() == 0, "a deleted note isn't left unread")
    -- The Notes page, drawn with stand-ins that keep text and click
    -- handlers: an officer adds, edits and deletes; a member only reads.
    local function notesPage(c)
        local MockMT = {}
        local function Mock() return setmetatable({}, MockMT) end
        MockMT.__index = function() return Mock() end
        MockMT.__call = function() return Mock() end
        local function box()
            local b, text = Mock(), ""
            rawset(b, "SetScript", function(self, k, f) rawset(self, k, f) end)
            rawset(b, "SetText", function(_, t) text = t end)
            rawset(b, "GetText", function() return text end)
            rawset(b, "HasFocus", function() return false end)
            rawset(b, "GetStringHeight", function() return 12 end)
            return b
        end
        local shown = {}
        local W = setmetatable({}, { __index = function() return function() return box() end end })
        rawset(W, "List", function(_, _, buildRow, updateRow)
            local l = Mock()
            rawset(l, "SetData", function(self, data)
                for i, d in ipairs(data or {}) do updateRow(buildRow(self, i), d, i) end
            end)
            return l
        end)
        local UI = { W = W, tabs = {} }
        function UI:AddTab(t) self.tabs[t.id] = t end
        function UI:Refresh() end
        local realUI, realCreate = c.PGM.UI, c.env.CreateFrame
        c.PGM.UI = UI
        c.env.CreateFrame = function() return box() end
        c.env.GameTooltip = Mock()
        c.env.StaticPopupDialogs = {}
        c.env.StaticPopup_Show = function(which, a, b, data) shown[#shown + 1] = { which, a, data } end
        local fn, err = load(FILES["UI/Notes.lua"], "@UI/Notes.lua", "t", c.env)
        if not fn then error(err) end
        fn("PandyGuildManagement", c.NS)
        local tab, page = UI.tabs.notes, Mock()
        tab.build(page)
        tab.refresh(page)
        return tab, page, shown, function() c.PGM.UI, c.env.CreateFrame = realUI, realCreate end
    end
    local ok, why = pcall(function()
        local tab, page, shown, done = notesPage(A)
        local new, save = rawget(page, "new"), rawget(page, "save")
        new.OnClick(new)
        tab.refresh(page)
        rawget(page, "titleBox"):SetText("Loot rules")
        rawget(page, "area").edit:SetText("Council decides.")
        save.OnClick(save)
        tab.refresh(page)
        local n = note(A, "Loot rules")
        check(n and n.text == "Council decides.", "the Notes page: an officer adds a note")
        check(rawget(page, "body"):GetText() == "Council decides.", "...and it shows")
        local editB = rawget(page, "edit")
        editB.OnClick(editB)
        tab.refresh(page)
        check(rawget(page, "titleBox"):GetText() == "Loot rules", "...Edit fills in the note")
        rawget(page, "area").edit:SetText("Council decides. Ties roll.")
        save.OnClick(save)
        tab.refresh(page)
        check(note(A, "Loot rules").text == "Council decides. Ties roll.", "...and Save changes it")
        new.OnClick(new)
        tab.refresh(page)
        rawget(page, "titleBox"):SetText("")
        save.OnClick(save)
        check(rawget(page, "why"):GetText() ~= "", "...a note with no title says why it wasn't saved")
        local cancel = rawget(page, "cancel")
        cancel.OnClick(cancel)
        tab.refresh(page)
        -- A delete confirmed for one note while another is being edited
        -- leaves that edit alone.
        local temp = A.PGM:SaveNote(nil, "Temp", "x")
        editB.OnClick(editB)
        tab.refresh(page)
        rawget(page, "area").edit:SetText("Council decides. Ties roll twice.")
        A.env.StaticPopupDialogs.PANDYGUILD_DELETE_NOTE.OnAccept(nil, temp)
        tab.refresh(page)
        save.OnClick(save)
        tab.refresh(page)
        local same = 0
        for _, x in ipairs(A.PGM:Notes()) do if x.title == "Loot rules" then same = same + 1 end end
        check(same == 1 and note(A, "Loot rules").text == "Council decides. Ties roll twice." and note(A, "Temp") == nil,
            "...deleting one note doesn't drop the edit of another")
        local del = rawget(page, "delete")
        del.OnClick(del)
        check(#shown == 1 and shown[1][2] == "Loot rules", "...Delete asks first")
        A.env.StaticPopupDialogs.PANDYGUILD_DELETE_NOTE.OnAccept(nil, shown[1][3])
        tab.refresh(page)
        check(note(A, "Loot rules") == nil, "...and deletes")
        done()
        local _, mpage, _, mdone = notesPage(C)
        check(rawget(mpage, "body"):GetText() == "Flasks: Magicpayne", "a member reads the notes")
        mdone()
    end)
    check(ok, "the Notes page draws (" .. tostring(why) .. ")")
    run(10)
    A.PGM:DeleteNote(id)
    run(10)
end

print("-- play-time activity")
-- Everyone's roster: four people in game, one on the mobile app.
local onlineSet = { [gid(10)] = true, [gid(11)] = true, [gid(21)] = true, [gid(22)] = true }
local function rosterTick()
    for _, cl in pairs(clients) do
        for guid, rec in pairs(cl.g.members) do
            rec.online = onlineSet[guid] or guid == gid(23)
            rec.mobile = guid == gid(23)
        end
        cl.g.lastComplete = BASE + math.floor(T)
        cl.PGM:Fire("ROSTER")
    end
end
local sentBefore = 0
for _, cl in pairs(clients) do sentBefore = sentBefore + (cl.sent or 0) end
local wBefore = (KINDS and KINDS.W) or 0
for i = 1, 3 * 60 do rosterTick() run(60, 1) end   -- three hours
local sentDuring = 0
for _, cl in pairs(clients) do sentDuring = sentDuring + (cl.sent or 0) end
print("  messages sent by all copies over 3 hours:", sentDuring - sentBefore)
local oA = A.PGM:ComputeActivity(7, false)
check(oA.observed >= 3, "officer observed 3+ hours (got " .. oA.observed .. ")")
check(oA.peak == 4, "peak online is 4, mobile not counted (got " .. oA.peak .. ")")
local natty
for _, p in ipairs(oA.people) do if p.guid == gid(10) then natty = p end end
check(natty and natty.hours >= 3, "Nattypandy has 3+ hours played")
local wSent = ((KINDS and KINDS.W) or 0) - wBefore
print("  of which activity hours:", wSent)
check(wSent <= 6, "each finished hour shared about once (got " .. wSent .. " for 3 hours)")

-- A copy that logs in now catches up on the hours it missed.
local E = newClient(gid(25), "Tiferis")
for i = 1, 3 do rosterTick() run(60, 1) end
local oE = E.PGM:ComputeActivity(7, false)
check(oE.observed >= 3, "late copy caught up on missed hours (got " .. oE.observed .. ")")
local mainsView = A.PGM:ComputeActivity(7, true)
local alt
for _, p in ipairs(mainsView.people) do if p.guid == gid(15) then alt = p end end
check(alt == nil, "mains-only view doesn't list the alt separately")

print("-- activity catch-up fills gaps, by person")
do
    local function hourNow() return math.floor((BASE + T) / 3600) end
    local function id(n) return (gid(n):gsub("^Player%-", "")) end
    -- Nattypandy's copy has 20 days from three weeks ago, beyond the old
    -- week's reach: four people on 6pm-11pm each day.
    local now = hourNow()
    local old0 = now - 25 * 24
    local filled, injected = 0, {}
    for d = 0, 19 do
        for hr = 18, 22 do
            local key = old0 + d * 24 + hr
            A.g.activity.hours[key] = { p = 4, n = 12, s = 36, m = table.concat({ id(10), id(14), id(21), id(22) }, ",") }
            filled = filled + 1
            injected[#injected + 1] = key
        end
    end
    local KY, Kw, Kh, KW = KINDS.Y or 0, KINDS.w or 0, KINDS.h or 0, KINDS.W or 0
    local NEW = newClient(gid(26), "Yinsane")
    -- One gap request goes astray: the first "h" it would hear is lost.
    local realFire, dropped = NEW.fire, 0
    NEW.fire = function(event, prefix, msg, ...)
        if event == "CHAT_MSG_ADDON" and type(msg) == "string" and msg:sub(1, 2) == "1h" and dropped == 0 then
            dropped = 1
            return
        end
        return realFire(event, prefix, msg, ...)
    end
    for i = 1, 4 do rosterTick() run(60, 1) end
    local got = 0
    for _, k in ipairs(injected) do
        local h = NEW.g.activity.hours[k]
        if h and h.n == 12 then got = got + 1 end
    end
    check(dropped == 1, "a catch-up message was dropped on the way")
    check(got == filled, "a new copy gets hours older than a week (" .. got .. " of " .. filled .. ")")
    local h1 = NEW.g.activity.hours[old0 + 18]
    check(h1 and h1.p == 4 and h1.m:find(id(21), 1, true), "...with who was on and the peak")
    check((KINDS.Y or 0) == KY, "the older ask isn't needed when this version answers")
    local catchUp = (KINDS.w or 0) - Kw + (KINDS.h or 0) - Kh
    print("  messages for " .. filled .. " hours of 4 people: " .. catchUp .. " (one hour each before: " .. filled .. ")")
    check(catchUp < filled / 3, "far fewer messages than an hour each (" .. catchUp .. ")")
    check((KINDS.W or 0) - KW <= 8, "the catch-up doesn't use one-hour records")

    -- A gap in the middle (a week ago) is filled next time, not just what's
    -- after the newest hour.
    local mid = now - 7 * 24 + 19
    A.g.activity.hours[mid] = { p = 3, n = 12, s = 30, m = table.concat({ id(10), id(14), id(21) }, ",") }
    local NEW2 = newClient(gid(26), "Yinsane")
    for k, v in pairs(NEW.g.activity.hours) do NEW2.g.activity = NEW2.g.activity or { hours = {} } NEW2.g.activity.hours[k] = v end
    NEW2.g.activity.hours[mid] = nil
    for i = 1, 3 do rosterTick() run(60, 1) end
    check(NEW2.g.activity.hours[mid] and NEW2.g.activity.hours[mid].n == 12, "a gap between hours it has is filled")

    -- Nonsense is ignored: someone not in the guild, an impossible peak.
    local key = now - 30
    C.PGM.SyncSend(false, "1w", key, "9999-0BADBEEF:0+3")
    C.PGM.SyncSend(false, "1h", key, ".zz.zz.c")
    run(5)
    local hk = A.g.activity.hours[key]
    check(not (hk and (hk.p or 0) > 20), "an impossible peak from a catch-up is ignored")
    check(not (hk and (hk.m or ""):find("0BADBEEF", 1, true)), "someone not in the guild isn't added")

    -- With nobody on this version, it falls back to the older ask.
    local saved = {}
    for name, cl in pairs(clients) do
        saved[name] = cl.PGM.SyncHandlers.y
        cl.PGM.SyncHandlers.y = nil
    end
    local KY2 = KINDS.Y or 0
    local OLD = newClient(gid(24), "Triclops")
    for i = 1, 2 do rosterTick() run(60, 1) end
    check((KINDS.Y or 0) > KY2, "no answer: asks the older way")
    for name, cl in pairs(clients) do
        if saved[name] then cl.PGM.SyncHandlers.y = saved[name] end
    end
    local oO = OLD.PGM:ComputeActivity(7, false)
    check(oO.observed >= 3, "...and older copies catch it up (" .. oO.observed .. " hours)")

    -- The copy with the history comes along after that ask (here: Sync now,
    -- which asks too). Its ask shows hours the newer copy is missing, so
    -- that copy asks again and gets the rest.
    local function oldGot(cl)
        local n = 0
        for _, k in ipairs(injected) do
            local h = cl.g.activity.hours[k]
            if h and h.n == 12 then n = n + 1 end
        end
        return n
    end
    check(oldGot(OLD) < filled / 2, "(setup: the older catch-up left out the older hours: " .. oldGot(OLD) .. ")")
    run(130, 1)   -- past the wait between asks
    A.PGM.SyncNow()
    run(240, 1)
    check(oldGot(OLD) == filled, "a copy that comes along later fills in one that asked before it ("
        .. oldGot(OLD) .. " of " .. filled .. ")")

    -- Asked twice while the first answer is still going out: the hours
    -- aren't queued twice.
    local others = {}
    for name, cl in pairs(clients) do
        if cl ~= A then
            others[name] = cl.PGM.SyncHandlers.y
            cl.PGM.SyncHandlers.y = nil
        end
    end
    local LATE = newClient(gid(26), "Yinsane")
    LATE.PGM.SyncHandlers.y = nil
    run(300, 1)   -- its own login ask is answered and sent first
    local from, count = injected[1], injected[#injected] - injected[1] + 1
    -- Answers to this ask: "z" naming Lateone and this ask's first hour.
    local answers, lateFire = 0, LATE.fire
    LATE.fire = function(event, prefix, msg, ...)
        if event == "CHAT_MSG_ADDON" and type(msg) == "string" and msg:sub(1, 2) == "1z"
                and msg:find("\031" .. from, 1, true) then
            answers = answers + 1
        end
        return lateFire(event, prefix, msg, ...)
    end
    LATE.PGM.SyncSend(false, "1y", from, count, "")
    run(5)
    local queued = A.PGM:SyncQueued()
    LATE.PGM.SyncSend(false, "1y", from, count, "")
    run(5)
    check(queued > 0 and answers == 1, "asked again mid-answer: the hours aren't queued twice ("
        .. answers .. " answers, " .. queued .. " still queued)")
    run(120, 1)
    LATE.PGM.SyncSend(false, "1y", from, count, "")
    run(10)
    LATE.fire = lateFire
    check(answers == 2, "...but once they've all gone, asking again means some went missing: sent again")
    run(120, 1)
    for name, h in pairs(others) do clients[name].PGM.SyncHandlers.y = h end
end

print("-- players linking their own characters")
-- Codiex's account also has Codiexalt. Codiex is the main (same rank and
-- level, so the name decides).
local function shareAccount(c, guids)
    local key = c.env.PandyGuildDB.chars[c.guid].guild
    for _, g2 in ipairs(guids) do
        local r = c.g.members[g2]
        c.env.PandyGuildDB.chars[g2] = c.env.PandyGuildDB.chars[g2] or { name = r.short, class = r.class, guild = key, t = 0 }
    end
end
shareAccount(C, { gid(30) })
C.PGM:SyncMyMain()
run(5)
local CA = newClient(gid(30), "Codiexalt")
shareAccount(CA, { gid(13) })
run(40)
check(A.PGM:KnownMain(gid(30)) == gid(13), "officer sees Codiexalt as Codiex's alt")
check(A.PGM:AltSource(gid(30)) == "player", "...marked as set by the player")
check(D.PGM:KnownMain(gid(30)) == gid(13), "another member sees it too")

-- A troll claims Anvar as their alt, and their own character as an alt of
-- Funkyshade (who never ran the addon, so never claimed to be a main).
local TR = newClient(gid(40), "Trollboi")
run(20)
TR.PGM.SyncSend(false, "1B", gid(14), BASE + math.floor(T), gid(40))
TR.PGM.SyncSend(false, "1B", gid(40), BASE + math.floor(T), gid(22))
run(10)
check(A.PGM:KnownMain(gid(14)) == nil, "a claim about someone else's character is ignored")
check(A.PGM:KnownMain(gid(40)) == nil, "a claim onto a main that never claimed itself doesn't count")
check(A.PGM:MainOf(gid(13)) == gid(13), "Codiex is still a main")
-- The known weak spot: attaching your own character to a main that did
-- claim itself. It can only ever move the troll's character.
TR.PGM.SyncSend(false, "1B", gid(40), BASE + math.floor(T) + 1, gid(10))
run(10)
check(A.PGM:KnownMain(gid(40)) == gid(10), "a troll can attach only their own character")
check(A.PGM:KnownMain(gid(15)) == gid(10) and A.PGM:MainOf(gid(10)) == gid(10), "...and Nattypandy's group is otherwise untouched")
A.PGM:UnlinkAlt(gid(40))
run(10)
check(D.PGM:KnownMain(gid(40)) == nil, "an officer's Not an alt undoes it")

-- Someone logging in fresh gets the claims in their catch-up.
local LJ = newClient(gid(26), "Yinsane")
run(90)
check(LJ.PGM:KnownMain(gid(30)) == gid(13), "a late joiner learns the link in catch-up")

-- An officer's "Not an alt" beats the player's claim, for everyone.
A.PGM:UnlinkAlt(gid(30))
run(10)
check(A.PGM:KnownMain(gid(30)) == nil, "officer's Not an alt wins locally")
check(D.PGM:KnownMain(gid(30)) == nil, "...and for everyone else")

print("-- an officer's link against the player's own: no loop")
do
    -- Funkyshade (Uncleloupy), Selwyne (Aldrimord) and Triclops (another
    -- alt) are one player's. Their copy picked Selwyne as the main; an
    -- officer then linked Selwyne to Funkyshade. That loop used to leave the
    -- whole group with no main: every character unlinked, for everyone.
    local P, g = A.PGM, A.g
    local U, AL, X = gid(22), gid(23), gid(24)
    local saved = {}
    for _, k in ipairs({ U, AL, X }) do saved[k] = { g.claims[k], g.links[k] } end
    local function reset()
        for _, k in ipairs({ U, AL, X }) do g.claims[k], g.links[k] = nil, nil end
    end
    reset()
    P:RebuildAlts()
    check(P:MainOf(U) == U and P:MainOf(AL) == AL and P:MainOf(X) == X, "three separate players to start")

    g.claims[AL], g.claims[U], g.claims[X] = AL, AL, AL
    g.links[AL] = U
    P:RebuildAlts()
    check(P:KnownMain(AL) == U and P:AltSource(AL) == "manual", "the officer's link wins the loop")
    check(P:KnownMain(X) == U, "...and the rest of the group follows it")
    check(P:MainOf(U) == U and P:AltCount(U) == 2, "...under one main with both alts")

    -- The player then picks Funkyshade as their main. Triclops hasn't logged
    -- in since, so still says Selwyne: it follows Selwyne's new claim.
    reset()
    g.claims[U], g.claims[AL], g.claims[X] = U, U, AL
    P:RebuildAlts()
    check(P:KnownMain(AL) == U and P:KnownMain(X) == U, "an alt not logged in since follows its old main to the new one")

    -- Hammer's copy: Aldrimord says Hazmina (Triclops here) is its main,
    -- Hazmina still says Aldrimord from before, and the rest say Aldrimord.
    -- The newer claim wins, and everyone ends up under Hazmina.
    reset()
    local savedU = { g.claimU[U], g.claimU[AL], g.claimU[X] }
    g.claims[AL], g.claimU[AL] = X, BASE + 200
    g.claims[X], g.claimU[X] = AL, BASE + 100
    g.claims[U], g.claimU[U] = AL, BASE + 50
    P:RebuildAlts()
    check(P:MainOf(X) == X and P:KnownMain(AL) == X and P:KnownMain(U) == X,
        "two claims in a loop: the newer wins, and the rest follow it")
    -- The other way round in time: Aldrimord is the main.
    g.claimU[AL], g.claimU[X] = BASE + 100, BASE + 200
    P:RebuildAlts()
    check(P:MainOf(AL) == AL and P:KnownMain(X) == AL and P:KnownMain(U) == AL, "...whichever is newer")
    g.claimU[U], g.claimU[AL], g.claimU[X] = savedU[1], savedU[2], savedU[3]

    -- Two officers link them to each other: one main, not none.
    reset()
    g.links[U], g.links[AL] = AL, U
    P:RebuildAlts()
    local a, b = P:KnownMain(U), P:KnownMain(AL)
    check((a == AL and b == nil) or (a == nil and b == U), "two hand-made links in a loop still leave one main")

    -- On the player's own copy: the account makes Funkyshade Selwyne's alt,
    -- and an officer links Selwyne under Funkyshade. That used to do nothing
    -- (Funkyshade's main was Selwyne itself); now Funkyshade is the main.
    reset()
    local db = A.env.PandyGuildDB
    local savedMain, me = db.myMain, A.guid
    shareAccount(A, { U })
    db.myMain = me
    P:RebuildAlts()
    check(P:KnownMain(U) == me, "the officer's own alt, by account")
    local realShare = P.SyncLink
    P.SyncLink = function() end
    check(P:LinkAlt(me, U), "linking a main under its own alt works")
    P.SyncLink = realShare
    check(P:KnownMain(me) == U and P:MainOf(U) == U, "...and makes that alt the main")
    g.links[me] = nil
    db.chars[U], db.myMain = nil, savedMain

    reset()
    for k, v in pairs(saved) do g.claims[k], g.links[k] = v[1], v[2] end
    P:RebuildAlts()
end

print("-- editing a team's details syncs")
local nt = A.PGM:CreateTeam()   -- default name, like "+ New raid team"
run(5)
check(C.PGM:TeamById(nt.id) ~= nil, "a new team reaches a member")
A.PGM:UpdateTeam(nt.id, { name = "Team Honor", schedule = "Tue 8pm", tags = "Honor, HO", autoSync = true })
run(10)
local ct = C.PGM:TeamById(nt.id)
check(ct and ct.name == "Team Honor", "a rename reaches a member (got " .. tostring(ct and ct.name) .. ")")
check(ct and ct.schedule == "Tue 8pm" and ct.tags == "Honor, HO", "schedule and tags reach a member")
check(ct and ct.autoSync == true, "Keep in sync reaches a member")
check(C.PGM:UpdateTeam(nt.id, { name = "Hax" }) == false, "a member can't rename a team")
check(A.PGM:TeamById(nt.id).name == "Team Honor", "...and the officer's copy is unchanged")

print("-- a change made just after one you have still arrives")
clients["Codiex"] = nil          -- Codiex steps away
A.PGM:UpdateTeam(nt.id, { name = "Team Honour" })
run(5)
clients["Codiex"] = C            -- and comes back, a few seconds behind
C.PGM.SyncNow()
run(60)
check(C.PGM:TeamById(nt.id).name == "Team Honour", "a small gap is caught up")
local before = C.sent or 0
run(1800)
check((C.sent or 0) - before < 10, "catch-up doesn't repeat (sent " .. ((C.sent or 0) - before) .. " in 30 min)")

print("-- unsent records survive a reload")
A.env.IsInInstance = function() return true, "raid" end
A.PGM:UpdateTeam(nt.id, { name = "Team Mercy" })
run(5)
A.fire("PLAYER_LOGOUT")
local pend = A.g.sync.pending
local hasT = false
for _, m in ipairs(pend or {}) do if m:sub(1, 2) == "1T" then hasT = true end end
check(hasT, "the rename is kept for next session")
local A2 = newClient(gid(10), "Nattypandy")   -- logs back in, out of the instance
A2.g.sync = A2.g.sync or {}
A2.g.sync.pending = pend
run(60)
check(C.PGM:TeamById(nt.id).name == "Team Mercy", "...and sent after logging back in")
A = A2

print("-- teams renamed before 0.7.1 get their names out")
-- The bug: the officer renamed a team, but only their own copy knew.
local ot = A.PGM:CreateTeam()
run(5)
A.PGM:TeamById(ot.id).name = "Team Zenith"          -- the old, unshared rename
local ph = A.PGM:CreateTeam()                        -- and one this copy never named
run(5)
check(C.PGM:TeamById(ot.id).name ~= "Team Zenith", "(setup: member has the placeholder)")
local A3 = newClient(gid(10), "Nattypandy")          -- the officer updates and logs in
A3.g.teams = A.g.teams
A3.g.sync = A3.g.sync or {}
A3.g.sync.resent071 = nil                            -- a store from before 0.7.1
run(60)
check(C.PGM:TeamById(ot.id).name == "Team Zenith", "a real name is re-shared once")
check(C.PGM:TeamById(ph.id).name == A.PGM:TeamById(ph.id).name, "a placeholder name isn't pushed over anyone")
A = A3

print("-- names sort with their plain letters")
local names = { "Zzivejr", "Ÿøu", "Ühtréd", "Ûzi", "Ôdin", "Ðonsÿ", "Ånonymous", "Ènso", "Ëdgard", "Zuluwest", "Codiex", "Anvar" }
table.sort(names, A.PGM.NameLess)
local got = table.concat(names, ", ")
print("  " .. got)
check(got == "Ånonymous, Anvar, Codiex, Ðonsÿ, Ëdgard, Ènso, Ôdin, Ühtréd, Ûzi, Ÿøu, Zuluwest, Zzivejr", "accented names sort among plain ones")
check(A.PGM.NameLess("Odin", "Ôdin") ~= A.PGM.NameLess("Ôdin", "Odin"), "an accent-only difference still has a fixed order")

print("-- bulk actions")
local P, g = A.PGM, A.g
local now = BASE + math.floor(T)
local function away(guid, days) local r = g.members[guid] r.online = false r.lastOnline = now - days * 86400 end
away(gid(30), 100)   -- Codiexalt: member, gone a long time
away(gid(40), 100)   -- Trollboi: same
away(gid(15), 100)   -- Demonpandy: Nattypandy's alt, and Nattypandy is online
away(gid(14), 100)   -- Anvar: on a raid team
P:Teams()[1].members[gid(14)] = { role = "DPS", status = "core" }
P:RebuildAlts()
away(gid(11), 100)   -- Magicpayne: an officer, same rank as me
away(gid(1), 400)    -- the guild master
local kr = P:BulkNewRule("kick")   -- away 60+, skip teams, keep if an alt or main is on
local m = P:BulkMatches("kick")
local names = {}
for _, it in ipairs(m) do names[#names + 1] = it.rec.short end
print("  kick picks: " .. table.concat(names, ", "))
check(table.concat(names, ",") == "Codiexalt,Trollboi", "kick rule picks only the right people")
-- A kick rule with no condition would be the whole guild: it picks nobody.
do
    local open = P:BulkNewRule("kick")
    open.awayDays, open.keepIfGroupActive, open.skipTeams = nil, nil, nil
    local list, counts = P:BulkMatches("kick")
    check(P.BulkRuleOpen(open) and counts[open.id] == 0 and #list == 2, "a kick rule with no condition picks nobody")
    open.awayDays, open.skipTeams = 0, true
    check(P.BulkRuleOpen(open) and select(2, P:BulkMatches("kick"))[open.id] == 0, "...away 0 days and skipping raid teams aren't conditions")
    open.minLevel = 80
    check(not P.BulkRuleOpen(open) and select(2, P:BulkMatches("kick"))[open.id] > 0, "...a level range is")
    check(not P.BulkRuleOpen(kr), "the usual away rule is fine")
    P:BulkDeleteRule("kick", open.id)
end

-- A big run: twenty more long-gone members.
for i = 1, 20 do
    local guid = gid(100 + i)
    g.members[guid] = { guid = guid, name = ("Inactivechar%02d-%s"):format(i, REALM), short = ("Inactivechar%02d"):format(i),
        realm = REALM, rank = "Member", rankIndex = 5, level = 90, class = "MAGE", note = "", onote = "",
        online = false, lastOnline = now - 200 * 86400 }
end
P:BulkSetIgnored("kick", gid(40), true)
check(P:BulkStart("kick") == 21, "an ignored member is left out of the run (got " .. P:BulkProgress().total .. ")")
local text, items = P:BulkBatch()
print(("  first batch: %d people, %d characters"):format(#items, #text))
check(#text <= 255 and #items >= 6, "a batch fills one macro and does several people")
if FOREVER then
    check(text:find("^/gremove Codiexalt\n"), "commands use the plain name: Forever finds nobody by Name-Realm")
else
    check(text:find("^/gremove Codiexalt%-MalGanis\n"), "commands use the full name")
end
-- Forever names have spaces, and the command takes them as they are.
check(P.CommandName({ short = "Totems Reddeath", name = "Totems Reddeath-CAMWOWUS2Realm4PvP" })
    == (FOREVER and "Totems Reddeath" or "Totems Reddeath-CAMWOWUS2Realm4PvP"), "a name with a space goes in whole")
P:BulkSent(items)
for _, it in ipairs(items) do g.members[it.guid] = nil end
P:Fire("ROSTER")
check(P:BulkProgress().done == #items, "people gone from the roster count as done")
check(P:BulkKicked(gid(30)), "...and History will say they were removed")
local text2, items2 = P:BulkBatch()
check(items2 and items2[1].guid ~= items[1].guid, "the next batch moves on")
P:BulkSent(items2)
run(25)   -- nobody leaves: tried again
check(P:BulkState(items2[1].guid) == nil, "a batch that didn't take is queued again")
local _, again = P:BulkBatch()
P:BulkSent(again)
run(25)
check(P:BulkState(items2[1].guid) == "failed", "...and fails after a second try")
P:BulkStop()

print("-- bulk promote")
local yin = g.members[gid(26)]
yin.rankIndex, yin.rank, yin.online = 6, "Trial", true
local pr = P:BulkNewRule("promote")
pr.ranks, pr.toRank, pr.skipTeams = { [6] = true }, 4, nil
check((select(2, P:BulkMatches("promote"))[pr.id] or 0) == 1, "promote rule picks the trial")
P:BulkStart("promote")
local pt, pi = P:BulkBatch()
local yinCmd = "/gpromote " .. (FOREVER and "Yinsane" or "Yinsane-MalGanis")
check(pt == yinCmd, "two ranks up is one command per press")
P:BulkSent(pi)
yin.rankIndex = 5
P:Fire("ROSTER")
check(P:BulkState(gid(26)) == nil, "partway there: queued for the rest")
local pt2 = P:BulkBatch()
check(pt2 == yinCmd, "...which is one more command")
yin.rankIndex = 4
P:BulkSent(select(2, P:BulkBatch()))
P:Fire("ROSTER")
check(P:BulkState(gid(26)) == "done", "reaching the target rank is done")
P:BulkStop()

print("-- a bulk run acts on the guild as it is now")
do
    -- Started, then left paused: by the next press Trollboi is back online
    -- and one of the others has been given a raid team spot.
    P:BulkSetIgnored("kick", gid(40), false)
    local n = P:BulkStart("kick")
    local waiting = {}
    for _, it in ipairs(P:BulkMatches("kick")) do if it.guid ~= gid(40) then waiting[#waiting + 1] = it.guid end end
    local onTeam = waiting[#waiting]
    g.members[gid(40)].online = true
    P:Teams()[1].members[onTeam] = { role = "DPS", status = "core" }
    local text, items = P:BulkBatch()
    local sent = {}
    for _, it in ipairs(items or {}) do sent[it.guid] = true end
    check(n >= 3 and text and not sent[gid(40)] and not sent[onTeam], "a paused run leaves out people who no longer match")
    check(P:BulkState(gid(40)) == "skipped" and P:BulkState(onTeam) == "skipped" and P:BulkProgress().skipped == 2,
        "...and says so, even past the end of the first batch")
    check(P:BulkProgress().waiting == n - 2, "...the rest are still to go")
    P:BulkStop()
    g.members[gid(40)].online = false
    P:Teams()[1].members[onTeam] = nil
    P:BulkSetIgnored("kick", gid(40), true)

    -- A promote under way keeps going though they've left the rank the rule
    -- picked them at, and stops if they're no longer in the guild's reach.
    yin.rankIndex, yin.rank = 6, "Trial"
    P:BulkStart("promote")
    P:BulkSent(select(2, P:BulkBatch()))
    yin.rankIndex = 5
    P:Fire("ROSTER")
    check(P:BulkBatch() == yinCmd, "a promote half done isn't skipped for having left its old rank")
    yin.rankIndex = 4
    check(P:BulkBatch() == nil and P:BulkState(gid(26)) == "done", "moved the rest of the way by someone else: nothing more is sent")
    P:BulkStop()
end

-- "In guild 5 days or more" for someone who was already here when this copy
-- first read the roster: no join date, but at least since then.
do
    local function picks() return select(2, P:BulkMatches("promote"))[pr.id] or 0 end
    local t = BASE + math.floor(T)
    local seededWas = g.seeded
    yin.rankIndex, yin.rank, yin.joined = 6, "Trial", nil
    pr.joinedDays = 5
    g.seeded = t - 2 * 86400
    check(picks() == 0, "no join date, tracking began 2 days ago: not 5 days in the guild yet")
    g.seeded = t - 10 * 86400
    check(picks() == 1, "no join date, tracking began 10 days ago: in the guild at least that long")

    -- The guild event log says when they joined.
    g.seeded = t - 2 * 86400
    GUILD_EVENTS = { { "invite", "Nattypandy-MalGanis", "Yinsane-MalGanis", "", 0, 0, 8, 0 } }
    A.fire("GUILD_EVENT_LOG_UPDATE")
    check(yin.joined and math.abs(yin.joined - (t - 8 * 86400)) < 7200, "the event log fills in a missing join date")
    check(picks() == 1, "...so the rule picks them")

    -- First seen a day ago (they joined while we were offline): the log's
    -- earlier join is closer. A later one never moves a date forward.
    g.seeded = t - 10 * 86400
    yin.joined = t - 86400
    GUILD_EVENTS = { { "join", "Yinsane-MalGanis", "", "", 0, 0, 3, 0 } }
    A.fire("GUILD_EVENT_LOG_UPDATE")
    check(math.abs(yin.joined - (t - 3 * 86400)) < 7200, "a join first seen late gets the log's earlier date")
    GUILD_EVENTS = { { "join", "Yinsane-MalGanis", "", "", 0, 0, 0, 2 } }
    A.fire("GUILD_EVENT_LOG_UPDATE")
    check(math.abs(yin.joined - (t - 3 * 86400)) < 7200, "...and a later entry doesn't move it forward")

    -- Two members sharing a name: neither is guessed at.
    local twin = { guid = gid(150), name = "Yinsane-Otherrealm", short = "Yinsane", realm = "Otherrealm",
                   rank = "Trial", rankIndex = 6, level = 90, class = "MAGE", note = "", onote = "", online = true }
    g.members[gid(150)] = twin
    yin.joined = nil
    GUILD_EVENTS = { { "join", "Yinsane", "", "", 0, 0, 4, 0 } }
    A.fire("GUILD_EVENT_LOG_UPDATE")
    check(yin.joined == nil and twin.joined == nil, "a name two members share isn't guessed at")
    g.members[gid(150)] = nil

    GUILD_EVENTS = {}
    g.seeded, yin.joined, pr.joinedDays = seededWas, nil, nil
    yin.rankIndex, yin.rank = 4, "Raider"
end

pr.toRank = 1
check((select(2, P:BulkMatches("promote"))[pr.id] or 0) == 0, "nobody can be moved to your own rank")

print("-- bulk actions are officers only")
check(C.PGM:BulkNewRule("kick") == nil, "a member can't make a bulk rule")
check(C.PGM:BulkStart("kick") == 0, "...or start a run")
check(C.PGM:BulkAllowed().officer == false, "...and the page knows it")

print("-- who made each change")
local P, g = A.PGM, A.g
A.fire("CHAT_MSG_SYSTEM", "Nattypandy has demoted Codiex to Trial.")
local e1 = P:AddLog(g, "demote", g.members[gid(13)], { from = "Member", to = "Trial" })
check(e1.by == "Nattypandy", "a system message credits a demotion")
check(P.LogText(e1):find("demoted by Nattypandy: Member > Trial", 1, true), "...and History says so: " .. P.LogText(e1))
A.fire("CHAT_MSG_SYSTEM", "Trollboi-MalGanis has been kicked out of the guild by Magicpayne-MalGanis.")
local e2 = P:AddLog(g, "leave", { guid = gid(40), short = "Trollboi", class = "ROGUE" })
check(e2.removed and e2.by == "Magicpayne", "a kick message credits a removal, realm dropped")
A.fire("CHAT_MSG_SYSTEM", "Someoneelse has left the guild.")
local e2b = P:AddLog(g, "leave", { guid = gid(41), short = "Someoneelse", class = "ROGUE" })
check(not e2b.removed and P.LogText(e2b):find("left the guild", 1, true), "a leave message means they left")
-- No message for this one: the guild event log (newest last) credits it.
GUILD_EVENTS = {
    { "promote", "Magicpayne-MalGanis", "Tiferis-MalGanis", "Trial", 0, 0, 2, 0 },   -- an older one
    { "invite", "Deathsquaad", "Freshface", nil, 0, 0, 0, 1 },
    { "promote", "Dazibanu-MalGanis", "Tiferis-MalGanis", "Raider", 0, 0, 0, 0 },
}
local e3 = P:AddLog(g, "promote", g.members[gid(25)], { from = "Trial", to = "Raider" })
local e4 = P:AddLog(g, "join", { guid = gid(42), short = "Freshface", class = "MONK" })
check(not e3.by and not e4.by, "(no messages for these)")
A.fire("GUILD_EVENT_LOG_UPDATE")
check(e3.by == "Dazibanu", "the event log credits the newest matching promotion")
check(P.LogText(e4):find("(invited by Deathsquaad)", 1, true), "...and who invited a new member")
-- A Guild Finder join has only a "join" event: settled, nobody credited.
GUILD_EVENTS[#GUILD_EVENTS + 1] = { "join", "Finderjoin", nil, nil, 0, 0, 0, 0 }
GUILD_EVENTS[#GUILD_EVENTS + 1] = { "join", "Freshface", nil, nil, 0, 0, 0, 0 }
local e5 = P:AddLog(g, "join", { guid = gid(43), short = "Finderjoin", class = "MAGE" })
A.fire("GUILD_EVENT_LOG_UPDATE")
check(e5.credited and not e5.by, "a Guild Finder join is settled without an inviter")
check(e4.by == "Deathsquaad", "...and an invited join keeps its inviter")

print("-- leaving lists the characters still here")
local snap = {}
for guid, rec in pairs(g.members) do
    if guid ~= gid(15) then
        local c = {}
        for k, v in pairs(rec) do c[k] = v end
        snap[guid] = c
    end
end
P:ApplyRoster(snap, true)
local last = g.log[#g.log]
check(last.kind == "leave" and last.name == "Demonpandy", "Demonpandy's leave is logged")
check(P.LogText(last):find("left the guild. Still here: Nattypandy", 1, true), "her main still here is listed: " .. P.LogText(last))

print("-- rank shuffles and who's online")
do
    local function copy()
        local snap = {}
        for guid, rec in pairs(g.members) do
            local c = {}
            for k, v in pairs(rec) do c[k] = v end
            snap[guid] = c
        end
        return snap
    end
    local orig = copy()
    -- The guild master adds a rank: everyone below it moves down an index
    -- and keeps their rank's name.
    local at, moved = #g.log, 0
    local snap = copy()
    for _, rec in pairs(snap) do
        if (rec.rankIndex or 0) >= 4 then rec.rankIndex = rec.rankIndex + 1 moved = moved + 1 end
    end
    P:ApplyRoster(snap, true)
    check(moved > 3 and #g.log == at, "a rank the guild master adds isn't " .. moved .. " demotes")
    snap = copy()
    snap[gid(13)].rankIndex, snap[gid(13)].rank = snap[gid(13)].rankIndex + 1, "Lowly"
    P:ApplyRoster(snap, true)
    check(#g.log == at + 1 and g.log[#g.log].kind == "demote" and g.log[#g.log].name == "Codiex", "a real demote still is one")

    -- "Show Offline" unticked: the read lists only who's online.
    g.members[gid(13)].online = true
    local me = {}
    for k, v in pairs(g.members[gid(10)]) do me[k] = v end
    me.online = true
    P:ApplyRoster({ [gid(10)] = me }, false, true)
    check(g.members[gid(13)].online == false and g.members[gid(10)].online == true,
        "someone missing from an online-only read isn't online")
    g.members[gid(13)].online = true
    P:ApplyRoster({ [gid(10)] = g.members[gid(10)] }, false, false)
    check(g.members[gid(13)].online == true, "a read that's just partial marks nobody offline")
    g.lastScan = g.lastScan - 3600
    P:ApplyRoster({ [gid(10)] = g.members[gid(10)] }, false, false)
    check(g.members[gid(13)].online == false, "...unless the last read was long ago: a saved 'online' isn't believed")

    for guid, rec in pairs(orig) do
        local m = g.members[guid]
        if m then m.rankIndex, m.rank, m.online = rec.rankIndex, rec.rank, rec.online end
    end

    -- A read that changes nothing says so, and nothing redraws for it.
    local heard = {}
    P:On("ROSTER", function(changed) heard[#heard + 1] = changed end)
    P:ApplyRoster(copy(), true)
    P:ApplyRoster(copy(), true)
    check(heard[#heard] == false, "a read with nothing new is announced as that")
    snap = copy()
    snap[gid(13)].zone = "Somewhere Else"
    P:ApplyRoster(snap, true)
    check(heard[#heard] == true, "someone changing zone is a change")
    snap = copy()
    snap[gid(13)].lastOnline = (snap[gid(13)].lastOnline or 0) + 30
    P:ApplyRoster(snap, true)
    check(heard[#heard] == false, "last-seen moving with the clock isn't")
    snap = copy()
    snap[gid(13)].note = "new note"
    P:ApplyRoster(snap, true)
    check(heard[#heard] == true, "a note edited is")
    snap = copy()
    snap[gid(13)].note = orig[gid(13)].note
    P:ApplyRoster(snap, true)
end

print("-- raid nights: no duplicates, no wrong merges, deletes stick")
do
    local now = BASE + math.floor(T)
    local function night(id, startOff, diff, present)
        local n = { id = id, start = now + startOff, stop = now + startOff + 7200, instance = 4242, diffID = diff,
                    name = "Abyss", present = {}, bosses = {} }
        for _, gu in ipairs(present) do n.present[gu] = true end
        return n
    end
    local function abyss(cl)
        local list = {}
        for _, x in ipairs(cl.g.raids and cl.g.raids.sessions or {}) do
            if x.instance == 4242 then list[#list + 1] = x end
        end
        return list
    end
    -- B saves and shares first; A's own record of the night is still open.
    A.g.raids = A.g.raids or { sessions = {} }
    A.g.raids.open = night("open-A", -7300, 16, { gid(10), gid(21) })
    A.g.raids.open.last = now - 100
    local bn = night("n-B", -7000, 16, { gid(11), gid(22) })
    table.insert(B.g.raids.sessions, bn)
    B.PGM:SyncRaid(bn)
    run(10)
    A.PGM:CloseRaid(true)
    run(15)
    check(#abyss(A) == 1, "an open record merges into the night that arrived (A has " .. #abyss(A) .. ")")
    check(#abyss(C) == 1, "...and nobody else gets a second copy (C has " .. #abyss(C) .. ")")
    local p = 0 for _ in pairs((abyss(C)[1] or { present = {} }).present) do p = p + 1 end
    check(p == 4, "...with everyone from both records (got " .. p .. ")")

    -- Heroic, starting while the Normal one was on: a different night.
    local hn = night("n-B-heroic", -6500, 15, { gid(11) })
    table.insert(B.g.raids.sessions, hn)
    B.PGM:SyncRaid(hn)
    run(10)
    check(#abyss(C) == 2, "a Heroic night doesn't merge with the Normal one (C has " .. #abyss(C) .. ")")

    -- A deletes the Normal night: gone everywhere, and stays gone.
    local an
    for _, x in ipairs(abyss(A)) do if x.diffID == 16 then an = x end end
    A.PGM:DeleteRaid(an)
    run(15)
    local function normals(cl) local n = 0 for _, x in ipairs(abyss(cl)) do if x.diffID == 16 then n = n + 1 end end return n end
    check(normals(A) == 0 and normals(B) == 0 and normals(C) == 0, "a deleted night is gone for everyone")
    B.PGM.SyncSend(false, "1S", "n-B", now - 50, now - 7000, now + 200, 4242, 16, "", 0, "Abyss", "")
    run(5)
    check(normals(C) == 0, "a stale copy re-sent under another id doesn't bring it back")
    check(#abyss(C) == 1, "...and the Heroic night is untouched")
end

print("-- sync hardening")
do
    -- "gm" only as its own word (checked without the GM's cut-off).
    local cut = A.g.sync.officerRank
    A.g.sync.officerRank = nil
    check(not A.PGM:IsOfficerRec({ rankIndex = 5, rank = "Sigma" }), "a rank called Sigma isn't an officer rank")
    check(A.PGM:IsOfficerRec({ rankIndex = 3, rank = "GM Alt" }), "...but GM Alt is")
    A.g.sync.officerRank = cut

    -- A member asking for full catch-ups nobody offered gets nothing.
    local before = B.sent or 0
    for _ = 1, 3 do C.PGM.SyncSend(false, "1R", "Magicpayne-MalGanis", 0) end
    C.PGM.SyncSend(false, "1R", "", 0)
    run(40)
    check((B.sent or 0) - before < 5, "unrequested catch-up requests are ignored (officer sent " .. ((B.sent or 0) - before) .. ")")

    -- Two players logging in together both get caught up.
    local X = newClient(gid(23), "Selwyne")
    local Y = newClient(gid(22), "Funkyshade")
    check(not X.PGM:SyncSettled(), "a fresh login isn't settled before its catch-up")
    run(150)
    local function names(cl) local t = {} for _, x in ipairs(cl.g.teams or {}) do t[#t + 1] = x.name end return table.concat(t, "/") end
    check(names(X) == names(A) and names(Y) == names(A), "two logins at once are both caught up (" .. names(X) .. ")")
    check(X.PGM:SyncSettled(), "...and settled after it")

    -- An officer who edits right after logging in is still caught up.
    local G = newClient(gid(1), "Deathsquaad")
    G.PGM:CreateTeam("Scratch")
    run(150)
    check(teamNamed(G, "Team Mercy") ~= nil and teamNamed(G, "Team Zenith") ~= nil, "an edit right after login doesn't skip the catch-up")

    -- The same when what it missed is hours old, with a newer change since
    -- and everyone else caught up: nothing but its own catch-up brings it.
    local tue = A.PGM:CreateTeam("Tuesday")
    run(4000, 1)
    local later = A.PGM:CreateTeam("Later")
    run(4000, 1)
    for _, c in pairs(clients) do
        local sy = c.g and c.g.sync
        if sy then sy.caught = sy.newest end
    end
    local G2 = newClient(gid(15), "Demonpandy")
    check(G2.PGM:CanEdit(), "(an officer logs in)")
    local scratch = G2.PGM:CreateTeam("Scratch2")
    run(150)
    check(teamNamed(G2, "Tuesday") ~= nil and teamNamed(G2, "Later") ~= nil, "...nor when what it missed is hours old")
    check(teamNamed(A, "Scratch2") ~= nil, "...and its own edit still goes out")
    local sy = G2.g.sync
    check(sy.caught >= sy.newest, "...and it ends caught up")
    for _, t in ipairs({ tue, later, scratch }) do
        if t then A.PGM:DeleteTeam(type(t) == "table" and t.id or t) end
    end
    run(10)

    -- A copy that lost something: Sync now asks only for what's new, Full
    -- resync for everything.
    local lost = table.remove(X.g.teams, 1)
    X.PGM.SyncNow()
    run(60)
    check(lost and teamNamed(X, lost.name) == nil, "Sync now doesn't bring back what a copy lost")
    -- Straight after that Sync now, the officer who answered it may not
    -- answer again yet; the resync asks once more by itself.
    check(X.PGM:SyncResync() == true, "Full resync asks for everything")
    local again, why = X.PGM:SyncResync()
    check(again == false and why ~= nil, "...but not twice in a row")
    run(400)
    check(teamNamed(X, lost.name) ~= nil, "...and it comes back, even right after another catch-up")
    check(X.g.sync.caughtAt ~= nil and X.g.sync.caughtFrom ~= nil, "...and the copy knows when it caught up, and from whom")

    -- Wild activity numbers are kept within what's possible.
    local hour = math.floor((BASE + T) / 3600) - 3
    C.PGM.SyncSend(false, "1W", hour, 4000, 99999, 99999, "")
    C.PGM.SyncSend(false, "1W", hour + 10, 5, 50, 12, "")
    run(5)
    local ha = A.g.activity and A.g.activity.hours or {}
    check(not (ha[hour] and (ha[hour].p or 0) >= 4000), "a peak bigger than the guild is ignored")
    check(not ha[hour + 10], "an hour in the future is ignored")
end

print("-- professions by player")
do
    local fn = load(FILES["Stats.lua"], "@Stats.lua", "t", A.env)
    fn("PandyGuildManagement", A.NS)
    local P, g = A.PGM, A.g
    local now = BASE + math.floor(T)
    local function member(n, name, note, online, daysAgo, profs)
        local guid = gid(n)
        local prof = {}
        for _, id in ipairs(profs) do prof[#prof + 1] = { id = id } end
        g.members[guid] = { guid = guid, name = name .. "-" .. REALM, short = name, realm = REALM, rank = "Member",
            rankIndex = 5, level = 90, class = "MAGE", note = note, onote = "", online = online,
            lastOnline = now - daysAgo * 86400, prof = prof }
        return guid
    end
    -- One player: a main (offline 2 days) and an alt (online), both enchanters;
    -- the main is also the only scribe. Another player, gone 20 days.
    local main = member(200, "Crafterone", "", false, 2, { 333, 444 })
    local alt = member(201, "Crafteralt", "alt of Crafterone", true, 0, { 333 })
    local lone = member(202, "Loneone", "", false, 20, { 333 })
    P:RebuildAlts()
    local st = P:ProfessionStats()[333]
    check(st and st.chars == 3 and st.players == 2, "enchanting: 3 characters, 2 players")
    check(st and st.activePlayers == 1 and st.onlinePlayers == 1 and st.onlineChars == 1, "...1 active, 1 online")
    check(st and st.thin, "...which is thin")
    local list = P:ProfessionCrafters(333, true)
    check(#list == 2 and list[1].guid == alt, "by player: the online alt stands for its player")
    check(list[1] and #list[1].others == 1 and list[1].others[1].short == "Crafterone", "...with the main as another crafter")
    check(#P:ProfessionCrafters(333, false) == 3, "by character: everyone listed")
    local scribe = P:ProfessionCrafters(444, true)[1]
    check(scribe and scribe.guid == main and scribe.onlineAs and scribe.onlineAs.short == "Crafteralt",
        "an offline crafter whose player is online shows who to ask")
    -- The roster as CSV: the whole guild by name, or the members asked
    -- for, in the order asked.
    local function names(text)
        local out = {}
        for line in (text .. "\n"):gmatch("(.-)\n") do out[#out + 1] = line:match("^([^,]*)") end
        return out
    end
    -- (Progress.lua, with the M+ score, isn't loaded here.)
    local noScore = not P.MPlusScore
    if noScore then P.MPlusScore = function() end end
    local members = 0
    for _ in pairs(g.members) do members = members + 1 end
    local all = names(P:RosterCSV())
    local sorted = true
    for i = 3, #all do if P.NameLess(all[i], all[i - 1]) then sorted = false end end
    check(all[1] == "Name" and #all == members + 1 and sorted, "roster CSV: a heading, then everyone by name (" .. members .. ")")
    local some = names(P:RosterCSV({ lone, "Player-0-GONE", alt }))
    check(#some == 3 and some[2] == "Loneone" and some[3] == "Crafteralt",
        "...or just the members asked for, in that order, skipping anyone who's left")
    check(P:RosterCSV({ alt }):find("\nCrafteralt,[^\n]*Crafterone") ~= nil, "...with an alt's main on its line")
    check(#names(P:RosterCSV({})) == 1, "...and nobody showing is a heading alone")
    if noScore then P.MPlusScore = nil end

    -- History as CSV: all of it newest first, or the entries asked for.
    local function cells(line)
        local out = {}
        for cell in (line .. ","):gmatch("(.-),") do out[#out + 1] = cell end
        return out
    end
    local hist = {}
    for line in (P:LogCSV() .. "\n"):gmatch("(.-)\n") do hist[#hist + 1] = line end
    check(hist[1]:sub(1, 20) == "Date,Time,Event,Name" and #hist == #g.log + 1,
        "History CSV: a heading, then every entry (" .. #g.log .. ")")
    local newest = g.log[#g.log]
    check(cells(hist[2])[4] == newest.name and cells(hist[2])[1] == os.date("%Y-%m-%d", newest.t), "...newest first, with its date")
    local kick = { t = now, kind = "leave", name = "Trollboi", class = "ROGUE", removed = true, by = "Magicpayne",
        alts = { "Bank One", "Trollalt" } }
    local up = { t = now, kind = "promote", name = "Tiferis", class = "MAGE", by = "Dazibanu", from = "Trial", to = "Raider" }
    local ding = { t = now, kind = "maxlevel", name = "Speedy", class = "MAGE", level = 60 }
    local some = {}
    for line in (P:LogCSV({ kick, up, ding }) .. "\n"):gmatch("(.-)\n") do some[#some + 1] = line end
    local k, u, d = cells(some[2]), cells(some[3]), cells(some[4])
    check(#some == 4 and k[3] == "Removed" and k[4] == "Trollboi" and k[5] == P.ClassName("ROGUE") and k[6] == "Magicpayne",
        "...or the entries asked for: a kick is Removed, with who did it")
    check(k[9] == "Bank One; Trollalt" and not some[2]:find("|c", 1, true), "...the characters left behind, and no colour codes")
    check(u[3] == "Promoted" and u[7] == "Trial" and u[8] == "Raider" and d[3] == "Max level" and d[8] == "60",
        "...ranks under From and To, a ding's level under To")
    for _, guid in ipairs({ main, alt, lone }) do g.members[guid] = nil end
    P:RebuildAlts()
end

print("-- telling you when your copy is out of date")
do
    local P = A.PGM
    local saved = P.VERSION
    P.VERSION = "0.8.2"
    A.chat = ""
    C.PGM.SyncSend(false, "1V", "0.8.1")
    run(3)
    check(not A.chat:find("is out", 1, true) and not P:UpdateAvailable(), "an older guildie's copy says nothing")
    C.PGM.SyncSend(false, "1V", "0.9.0")
    run(3)
    check(A.chat:find("v0.9.0 is out (you have v0.8.2)", 1, true) ~= nil, "a newer copy is mentioned in chat")
    check(P:UpdateAvailable() == "0.9.0", "...and kept for the footer")
    A.chat = ""
    C.PGM.SyncSend(false, "1V", "0.9.1")
    run(3)
    check(not A.chat:find("is out", 1, true), "...but only once a session")
    check(P:UpdateAvailable() == "0.9.1", "...while the footer shows the newest")
    C.PGM.SyncSend(false, "1V", "dev")
    run(3)
    check(P:UpdateAvailable() == "0.9.1", "a dev build is never compared")
    P.VERSION = saved
end

print("-- who can craft a recipe")
do
    local P = A.PGM
    -- Two Midnight Alchemy recipes and an older one, as a profession window lists them.
    TRADE = {
        ids = { 1001, 1002, 900 },
        info = { [1001] = { name = "Light's Potential" }, [1002] = { name = "Silvermoon Health Potion" }, [900] = { name = "Old Elixir" } },
        prof = { [1001] = { professionID = 2906, parentProfessionID = 171 }, [1002] = { professionID = 2906, parentProfessionID = 171 },
                 [900] = { professionID = 2871, parentProfessionID = 171 } },
        item = { [1001] = 5001, [1002] = 5002, [900] = 4900 },
    }
    check(P:LearnOpenRecipes() == 2 and P:RecipeCount() == 2, "an open profession window teaches its newest expansion's recipes")
    local byName = P:FindRecipes("light")
    check(byName[1] and byName[1].recipe == 1001 and byName[1].line == 171, "recipes are found by name")
    local byItem = P:FindRecipes("|cffffffff|Hitem:5002::::::::90:::::|h[Silvermoon Health Potion]|h|r")
    check(#byItem == 1 and byItem[1].recipe == 1002, "...and by item link")
    check(#P:FindRecipes("old elixir") == 0, "older expansions' recipes aren't kept")

    -- Asking the guild who knows one (retail: Forever's server doesn't
    -- answer, see the Classic professions below).
    if not FOREVER then
        LAST_RECIPE_QUERY, RECIPE_ANSWER = nil, nil
        local got
        P:RecipeCrafters(171, 1001, function(list) got = list end)
        check(LAST_RECIPE_QUERY and LAST_RECIPE_QUERY[1] == 171 and LAST_RECIPE_QUERY[2] == 1001, "the game is asked about the recipe")
        RECIPE_ANSWER = { line = 171, recipe = 1001, members = { "Magicpayne-MalGanis", "Nattypandy-MalGanis", "Stranger-Elsewhere" } }
        A.fire("GUILD_RECIPE_KNOWN_BY_MEMBERS")
        check(got and #got == 2, "the answer lists the guildies who know it (" .. (got and #got or "none") .. ")")
        check(#(P:KnownCrafters(171, 1001) or {}) == 2, "...and is kept")
        LAST_RECIPE_QUERY = nil
        local again
        P:RecipeCrafters(171, 1001, function(list) again = list end)
        check(again and #again == 2 and LAST_RECIPE_QUERY == nil, "asking again soon uses the kept answer")
        -- Who's online is read fresh, not kept with the answer.
        local g = A.g
        local wasOnline = g.members[gid(11)].online
        g.members[gid(11)] = setmetatable({ online = not wasOnline }, { __index = g.members[gid(11)] })
        local fresh
        for _, it in ipairs(P:KnownCrafters(171, 1001)) do if it.guid == gid(11) then fresh = it end end
        check(fresh and fresh.rec.online == not wasOnline, "the kept answer shows who's online now")
        g.members[gid(11)] = getmetatable(g.members[gid(11)]).__index
        -- The server never answers: the question is dropped, so asking again asks again.
        RECIPE_ANSWER = { line = 171, recipe = 1001, members = {} }   -- an old answer, for another recipe
        P:RecipeCrafters(171, 1003, function() end)
        check(P:CraftersAsking(171, 1003), "while waiting, it's asking")
        run(4)
        check(not P:CraftersAsking(171, 1003) and P:KnownCrafters(171, 1003) == nil, "no answer: it stops waiting")
        LAST_RECIPE_QUERY = nil
        P:RecipeCrafters(171, 1003, function() end)
        check(LAST_RECIPE_QUERY and LAST_RECIPE_QUERY[2] == 1003, "...and picking it again asks the server again")
        -- No event: the answer is read after a moment anyway.
        RECIPE_ANSWER = { line = 171, recipe = 1002, members = { "Magicpayne-MalGanis" } }
        local late
        P:RecipeCrafters(171, 1002, function(list) late = list end)
        run(4)
        check(late and #late == 1, "an answer without the event is still read")
    end
    TRADE, RECIPE_ANSWER = nil, nil
end

print("-- names of two words")
do
    -- Every WoW Forever name is two words.
    local P, g = A.PGM, A.g
    local function add(n, short, note, rank, rankIndex)
        local guid = gid(n)
        g.members[guid] = { guid = guid, name = short .. "-" .. REALM, short = short, realm = REALM, rank = rank or "Member",
            rankIndex = rankIndex or 5, level = 60, class = "MAGE", note = note or "", onote = "", online = false }
        return guid
    end
    local main = add(301, "Maku Stormblade")
    local alts = {
        add(302, "Wig Splitta", "alt of Maku Stormblade"),
        add(303, "Veneri Nox", "Maku Stormblade's alt"),
        add(304, "God Korbius", "healer / alt / Maku Stormblade"),
        add(305, "Uriel Noctis", "Maku Stormblade", "Alt", 6),
        add(306, "Sir Dialuplover", "main: Maku Stormblade - tank"),
        add(307, "Risk Breaker", "Maku Stormblade alt"),
    }
    local half = add(308, "Aether Touchner", "alt of Maku")
    P:RebuildAlts()
    for _, guid in ipairs(alts) do
        check(P:KnownMain(guid) == main, "a two-word main is found in \"" .. g.members[guid].note .. "\"")
    end
    check(P:KnownMain(half) == nil, "half a name isn't a name")

    A.fire("CHAT_MSG_SYSTEM", "Maku Stormblade has promoted Wig Splitta to Ready to Raid.")
    local e = P:AddLog(g, "promote", g.members[alts[1]], { from = "Member", to = "Ready to Raid" })
    check(e.by == "Maku Stormblade", "a promotion between two-word names is credited (" .. tostring(e.by) .. ")")
    A.fire("CHAT_MSG_SYSTEM", "Veneri Nox has been kicked out of the guild by Maku Stormblade.")
    local e2 = P:AddLog(g, "leave", { guid = alts[2], short = "Veneri Nox", class = "MAGE" })
    check(e2.removed and e2.by == "Maku Stormblade", "...and so is a kick")
    A.fire("CHAT_MSG_SYSTEM", "Risk Breaker has left the guild.")
    local e3 = P:AddLog(g, "leave", { guid = alts[6], short = "Risk Breaker", class = "MAGE" })
    check(e3.credited and not e3.removed, "...and a leave")

    local pt = P:CreateTeam("Two Words")
    local plan = P:PlanTeamPaste(pt.id, "Maku Stormblade Tank\nWig Splitta, Healer\nGodKorbius\tDPS\nNobody Here Tank")
    local got = {}
    for _, a in ipairs(plan.add) do got[a.guid] = a.role end
    check(#plan.add == 3 and got[main] == "TANK" and got[alts[1]] == "HEALER" and got[alts[3]] == "DPS",
        "a pasted list finds two-word names, spaced, comma'd or run together")
    check(#plan.unknown == 1, "...and still lists a stranger")
    P:DeleteTeam(pt.id)
    for n = 301, 308 do g.members[gid(n)] = nil end
    P:RebuildAlts()
end

print("-- pasting a list into a team")
do
    local P = A.PGM
    local pt = P:CreateTeam("Paste Test")
    P:AddToTeam(pt.id, gid(22))   -- Funkyshade, on it as DPS
    local function addOf(plan, guid)
        for _, a in ipairs(plan.add) do if a.guid == guid then return a end end
    end
    local sheet = "Name\tRole\tStatus\n"
        .. "Anvar\tRanged DPS\tCore\n"
        .. "Funkyshade-MalGanis\tHealer\tCore\n"
        .. "Tiferis\tHoly\tTrial\n"
        .. "Yinsane\t\t\n"
        .. "Notinguild\tTank\tBench\n"
        .. "anvar\tTank\tBench\n"
    local plan = P:PlanTeamPaste(pt.id, sheet)
    check(#plan.add == 3, "spreadsheet paste adds 3 (got " .. #plan.add .. ")")
    check(#plan.change == 1 and plan.change[1].role == "HEALER" and plan.change[1].status == nil,
        "Funkyshade's role changes to Healer, status untouched")
    check(#plan.unknown == 1 and plan.unknown[1] == "Notinguild", "the stranger is listed, the header isn't")
    local an, ti, yi = addOf(plan, gid(14)), addOf(plan, gid(25)), addOf(plan, gid(26))
    check(an and an.role == "DPS" and an.status == "core", "Anvar as DPS Core (first line wins over the duplicate)")
    check(ti and ti.role == "HEALER" and ti.status == "trial", "a spec word (Holy) reads as Healer")
    check(yi and yi.status == "trial", "no status given: Yinsane's Trial rank counts")
    check(pt.members[gid(14)] == nil, "planning changes nothing")
    local added, changed = P:ApplyTeamPaste(pt.id, plan)
    check(added == 3 and changed == 1, "applied: 3 added, 1 updated")
    check(pt.members[gid(22)].role == "HEALER", "Funkyshade is a healer now")

    local csv = P:PlanTeamPaste(pt.id, 'Triclops,Tank,Bench\n"Selwyne", Resto, Core')
    local tr, se = addOf(csv, gid(24)), addOf(csv, gid(23))
    check(#csv.add == 2 and tr and tr.role == "TANK" and tr.status == "bench", "CSV: Triclops Tank Bench")
    check(se and se.role == "HEALER" and se.status == "core", "CSV with quotes: Selwyne Resto Core")
    local json = P:PlanTeamPaste(pt.id, '{"characters":[{"name":"Atlasqt","realm":"MalGanis","role":"Tank","rank":"Trial"}]}')
    local at = addOf(json, gid(21))
    check(#json.add == 1 and at and at.role == "TANK" and at.status == "trial", "JSON: Atlasqt Tank Trial")
    local plain = P:PlanTeamPaste(pt.id, "Codiex\nTrollboi\n")
    check(#plain.add == 2, "one name per line works")
    local realm = P:PlanTeamPaste(pt.id, "Codiex-Stormrage")
    check(#realm.add == 0 and #realm.unknown == 1, "a name on another realm isn't a guild member")
    local again = P:PlanTeamPaste(pt.id, sheet)
    check(#again.add == 0 and #again.change == 0 and again.same == 4, "pasting it again changes nothing")

    local cTeam = teamNamed(C, "Paste Test")
    run(30)
    cTeam = teamNamed(C, "Paste Test")
    check(cTeam and cTeam.members[gid(25)] and cTeam.members[gid(25)].status == "trial", "the guild gets the pasted spots")
    check(cTeam and cTeam.members[gid(22)] and cTeam.members[gid(22)].role == "HEALER", "...and the role change")
    local cAdded = C.PGM:ApplyTeamPaste(cTeam.id, C.PGM:PlanTeamPaste(cTeam.id, "Codiex"))
    check(cAdded == 0, "a member can't import a list")
    P:DeleteTeam(pt.id)
    run(10)
end

print("-- two teams in the same raid at the same time")
do
    local now = BASE + math.floor(T)
    local function night(id, startOff, present, leaders)
        local n = { id = id, start = now + startOff, stop = now + startOff + 7200, instance = 5151, diffID = 15,
                    name = "Voidspire", present = {}, bosses = {} }
        for _, gu in ipairs(present) do n.present[gu] = true end
        if leaders then
            n.leaders = {}
            for _, gu in ipairs(leaders) do n.leaders[gu] = true end
        end
        return n
    end
    local function voidspire(cl)
        local list = {}
        for _, x in ipairs(cl.g.raids and cl.g.raids.sessions or {}) do
            if x.instance == 5151 then list[#list + 1] = x end
        end
        return list
    end
    local function share(cl, n)
        table.insert(cl.g.raids.sessions, n)
        cl.PGM:SyncRaid(n)
    end
    -- Mercy (led by Nattypandy) and Honor (led by Magicpayne), same raid,
    -- same difficulty, same start.
    share(A, night("mercy-A", -7200, { gid(10), gid(21), gid(22) }, { gid(10) }))
    share(B, night("honor-B", -7100, { gid(11), gid(23), gid(24) }, { gid(11) }))
    run(15)
    check(#voidspire(C) == 2, "two raids led by different people stay two nights (C has " .. #voidspire(C) .. ")")
    check(#voidspire(A) == 2 and #voidspire(B) == 2, "...for the officers too")
    -- RL recorded Mercy's raid as well: it joins Mercy's night.
    share(RL, night("mercy-RL", -7000, { gid(12), gid(25) }, { gid(10) }))
    run(15)
    check(#voidspire(C) == 2, "a second record of Mercy's raid merges (C has " .. #voidspire(C) .. ")")
    local mercy
    for _, x in ipairs(voidspire(C)) do if x.leaders and x.leaders[gid(10)] then mercy = x end end
    local p = 0 for _ in pairs(mercy and mercy.present or {}) do p = p + 1 end
    check(p == 5, "...into Mercy's night, not Honor's (got " .. p .. " there)")
    -- Deleting Honor's night leaves Mercy's alone.
    local honorA
    for _, x in ipairs(voidspire(A)) do if x.leaders and x.leaders[gid(11)] then honorA = x end end
    A.PGM:DeleteRaid(honorA)
    run(15)
    check(#voidspire(C) == 1 and voidspire(C)[1].leaders[gid(10)], "deleting one team's night keeps the other")
    check(#voidspire(B) == 1, "...for the officer who recorded it too")

    -- Records from older copies (no leaders): two full raids with nobody in
    -- common stay apart; small ones still merge as before.
    for _, cl in ipairs({ A, B, C, RL }) do
        for i = #cl.g.raids.sessions, 1, -1 do
            if cl.g.raids.sessions[i].instance == 5151 then table.remove(cl.g.raids.sessions, i) end
        end
    end
    local older = night("old-1", -3600, { gid(1), gid(10), gid(12), gid(13), gid(14) })
    local other = night("old-2", -3500, { gid(11), gid(21), gid(22), gid(23), gid(24) })
    check(not A.PGM:SameRaidNight(older, other), "older records: two full raids with nobody shared are two nights")
    local small = night("old-3", -3500, { gid(11), gid(21), gid(22) })
    check(A.PGM:SameRaidNight(older, small), "...but a small record still merges")
    local sameRaid = night("old-4", -3500, { gid(10), gid(25), gid(26), gid(30), gid(40) })
    check(A.PGM:SameRaidNight(older, sameRaid), "...and records sharing someone are one night")
end

print("-- which team a raid night belongs to")
do
    local P, g = A.PGM, A.g
    for n = 300, 325 do
        g.members[gid(n)] = { guid = gid(n), name = ("Teamer%02d-%s"):format(n, REALM), short = ("Teamer%02d"):format(n),
            realm = REALM, rank = "Raider", rankIndex = 4, level = 90, class = "WARRIOR", note = "", onote = "" }
    end
    local big = P:CreateTeam("Night Big")
    for n = 300, 311 do P:AddToTeam(big.id, gid(n)) end            -- 12 members
    P:CycleStatus(big.id, gid(311)) P:CycleStatus(big.id, gid(311)) -- one on the bench
    local other = P:CreateTeam("Night Other")
    for n = 312, 325 do P:AddToTeam(other.id, gid(n)) end          -- 14 members
    local small = P:CreateTeam("Night Small")
    for _, n in ipairs({ 1, 13, 30, 40 }) do P:AddToTeam(small.id, gid(n)) end -- 4 members
    local function guess(list)
        local s = { present = {} }
        for _, n in ipairs(list) do s.present[gid(n)] = true end
        return P:GuessTeam(s)
    end
    local function range(a, b, extra)
        local out = {}
        for n = a, b do out[#out + 1] = n end
        for _, n in ipairs(extra or {}) do out[#out + 1] = n end
        return out
    end
    check(guess(range(300, 309)) == big.id, "10 of a team's members make it their night")
    check(guess(range(300, 308)) == nil, "9 isn't enough")
    check(guess(range(302, 311)) == big.id, "a benched member who shows up counts")
    check(guess(range(300, 310, range(312, 323))) == other.id, "with two teams there, the one with more members wins")
    check(guess(range(300, 310, range(312, 322))) == big.id, "...and a tie goes to the team with more of its roster there")
    check(guess({ 1, 13, 30, 40 }) == small.id, "a team under 10 needs all of its members")
    check(guess({ 1, 13, 30 }) == nil, "...not just most of them")
    for _, t in ipairs({ big, other, small }) do P:DeleteTeam(t.id) end
    for n = 300, 325 do g.members[gid(n)] = nil end
    run(10)
end

print("-- loot tracking")
do
    -- Items: 268256 a helm, 268300 a trinket, 268400 a tier token, 999 a reagent.
    local ITEMS = {
        [268256] = { 4, 4, "INVTYPE_HEAD" }, [268300] = { 4, 0, "INVTYPE_TRINKET" }, [268400] = { 15, 0, "" },
        [270000] = { 2, 7, "INVTYPE_WEAPON" }, [270001] = { 4, 1, "INVTYPE_FINGER" }, [271875] = { 4, 2, "INVTYPE_CHEST" },
        [251115] = { 4, 1, "INVTYPE_FINGER" }, [272000] = { 4, 3, "INVTYPE_LEGS" }, [999] = { 7, 0, "" },
        [268650] = { 15, 0, "" },   -- "junk" that isn't a tier token (an upgrade shard)
    }
    local function link(id, q) return ("|cnIQ%d:|Hitem:%d::::::::90:102::::::::|h[Item %d]|h|r"):format(q or 4, id, id) end
    local function setup(cl)
        local e = cl.env
        e.C_Item = { GetItemInfoInstant = function(id)
            local it = ITEMS[tonumber(id)]
            if not it then return nil end
            return id, "", "", it[3], 0, it[1], it[2]
        end }
        e.GetClassInfo = function(n) local f = { [5] = "PRIEST", [11] = "DRUID" } return "x", f[n], n end
        -- Tooltips: a tier token says which classes may use it.
        e.ITEM_CLASSES_ALLOWED = "Classes: %s"
        e.C_TooltipInfo = { GetItemByID = function(id)
            if id == 268400 then return { lines = { { leftText = "Token" }, { leftText = "Classes: Druid, Priest" } } } end
            return { lines = { { leftText = "Item" }, { leftText = "Use: something" } } }
        end }
        e.LOOT_ITEM_BONUS_ROLL = "%s receives bonus loot: %s."
        e.LOOT_ITEM_BONUS_ROLL_MULTIPLE = "%s receives bonus loot: %sx%d."
        e.C_LootHistory = {
            GetSortedDropsForEncounter = function() return LOOT_DROPS end,
            GetSortedInfoForDrop = function(_, id) return LOOT_INFO and LOOT_INFO[id] end,
        }
        local fn, err = load(FILES["Loot.lua"], "@Loot.lua", "t", e)
        if not fn then error(err) end
        fn("PandyGuildManagement", cl.NS)
    end
    setup(A)
    setup(B)
    local P = A.PGM
    local function count(cl) return #cl.PGM:LootItems() end
    local function find(cl, who, id, how)
        for _, r in ipairs(cl.PGM:LootItems()) do
            if r.who == who and r.id == id and (not how or r.how == how) then return r end
        end
    end
    local function town() return "Town", "none", 0, "" end

    A.env.GetInstanceInfo = function() return "Voidspire", "raid", 15, "Heroic", 20, 0, false, 3004 end
    A.fire("ENCOUNTER_END", 3429, "Boss A", 15, 20, 1)
    LOOT_DROPS = {
        { itemHyperlink = link(268256), winner = { playerName = "Funkyshade", playerClass = "PRIEST", state = 0 } },
        { itemHyperlink = link(268300), winner = { playerName = "Selwyne-MalGanis", playerClass = "DRUID", state = 3 } },
        { itemHyperlink = link(272000) },   -- still being rolled for
        -- The summary doesn't say how Vdovdr rolled; the full list does.
        { itemHyperlink = link(271875), lootListID = 7, winner = { playerName = "Vdovdr", playerClass = "PRIEST" } },
    }
    LOOT_INFO = { [7] = { rollInfos = {
        { playerName = "Anvar", state = 0, roll = 40, isWinner = false },
        { playerName = "Vdovdr", state = 2, roll = 77, isWinner = true },
    } } }
    A.fire("LOOT_HISTORY_UPDATE_ENCOUNTER", 3429)
    check(count(A) == 3, "group loot: the three decided drops are kept (got " .. count(A) .. ")")
    local vd = find(A, "Vdovdr-MalGanis", 271875)
    check(vd and vd.how == "tmog" and vd.roll == 77, "how the winner rolled, from the full roll list, with the roll")
    local fh = find(A, "Funkyshade-MalGanis", 268256)
    check(fh and fh.how == "need" and fh.boss == "Boss A" and fh.diff == 15 and fh.kind == "raid", "a Need win, with boss and difficulty")
    check(find(A, "Selwyne-MalGanis", 268300, "greed") ~= nil, "a Greed win")
    A.fire("LOOT_HISTORY_UPDATE_DROP", 3429, 1)
    A.fire("ENCOUNTER_LOOT_RECEIVED", 3429, 268256, link(268256), 1, "Funkyshade", "PRIEST")
    check(count(A) == 3 and fh.how == "need", "the same drop reported again is one record, still a Need")
    A.fire("ENCOUNTER_LOOT_RECEIVED", 3429, 268400, link(268400), 1, "Tiferis", "PALADIN")
    check(find(A, "Tiferis-MalGanis", 268400, "personal") ~= nil, "personal loot is kept")
    A.fire("ENCOUNTER_LOOT_RECEIVED", 3429, 999, link(999, 4), 3, "Tiferis", "PALADIN")
    A.fire("ENCOUNTER_LOOT_RECEIVED", 3429, 272000, link(272000, 3), 1, "Tiferis", "PALADIN")
    check(count(A) == 4, "reagents and blue items aren't kept (got " .. count(A) .. ")")

    -- Bonus rolls: ours from the game, everyone else's from loot chat.
    A.fire("BONUS_ROLL_RESULT", "item", link(270000), 1, 102)
    local mine = find(A, "Nattypandy-MalGanis", 270000, "bonus")
    check(mine and mine.boss == "Boss A" and mine.kind == "raid", "my bonus roll, for the boss just killed")
    A.fire("CHAT_MSG_LOOT", "Anvar receives bonus loot: " .. link(270001) .. ".")
    A.fire("CHAT_MSG_LOOT", "Atlasqt-Stormrage receives bonus loot: " .. link(268256) .. "x2.")
    A.fire("CHAT_MSG_LOOT", "Anvar receives loot: " .. link(268300) .. ".")
    check(find(A, "Anvar-MalGanis", 270001, "bonus") ~= nil, "someone else's bonus roll from chat")
    check(find(A, "Atlasqt-Stormrage", 268256, "bonus") ~= nil, "...and the several-of-it line, cross-realm")
    check(count(A) == 7, "ordinary loot lines aren't bonus rolls (got " .. count(A) .. ")")

    A.env.GetInstanceInfo = town
    A.fire("ENCOUNTER_LOOT_RECEIVED", 0, 268300, link(268300), 1, "Codiex", "DEMONHUNTER")
    check(count(A) == 7, "outside a raid, drops aren't recorded")

    -- Back in the raid: junk, stacks and a winner from another realm.
    A.env.GetInstanceInfo = function() return "Voidspire", "raid", 15, "Heroic", 20, 0, false, 3004 end
    A.fire("ENCOUNTER_LOOT_RECEIVED", 3429, 268650, link(268650), 1, "Tiferis", "PALADIN")
    A.fire("ENCOUNTER_LOOT_RECEIVED", 3429, 268400, link(268400), 2, "Anvar", "HUNTER")
    check(count(A) == 7, "miscellany that isn't a tier token, and stacks, aren't kept")
    A.env.GetNumGroupMembers = function() return 2 end
    A.env.GetRaidRosterInfo = function(i) return ({ "Speedyjosh-Hyjal", "Nattypandy" })[i] end
    LOOT_DROPS = { { itemHyperlink = link(272000), lootListID = 9,
        winner = { playerName = "Speedyjosh", playerClass = "MAGE", state = 3 } } }
    A.fire("ENCOUNTER_END", 3445, "Entombed Sentinels", 15, 20, 1)
    A.fire("LOOT_HISTORY_UPDATE_ENCOUNTER", 3445)
    A.fire("LOOT_HISTORY_UPDATE_ENCOUNTER", 3445)
    check(find(A, "Speedyjosh-Hyjal", 272000, "greed") ~= nil, "a winner from another realm gets their own realm, from the raid group")
    check(count(A) == 8, "...and reading the drop again doesn't add it twice")
    -- A drop first read before the game says how it was won, then again
    -- once it does: the record learns it, and the page hears so.
    LOOT_DROPS = { { itemHyperlink = link(271900), lootListID = 11, winner = { playerName = "Nattypandy", playerClass = "DRUID" } } }
    A.fire("LOOT_HISTORY_UPDATE_ENCOUNTER", 3445)
    local late = find(A, "Nattypandy-MalGanis", 271900)
    local heard = 0
    A.PGM:On("LOOT", function() heard = heard + 1 end)
    run(2)
    heard = 0
    LOOT_DROPS[1].winner.state = 0
    A.fire("LOOT_HISTORY_UPDATE_DROP", 3445, 11)
    run(2)
    check(late and late.how == "need" and heard > 0, "how a drop was won, learned later, shows on the page")
    A.env.GetNumGroupMembers = function() return 0 end
    A.env.GetInstanceInfo = town

    -- Pulled in from MRT and VoidcoreAdvisor.
    local now = BASE + math.floor(T)
    A.env.VMRT = { LootHistory = { bossNames = { [3430] = "Boss B", [2000] = "Dungeon Boss" },
        instanceNames = { [2813] = "Ruby Life Pools" }, list = {
        ("%d#3429#3004#15#Funkyshade#5#1#item:268256::::::::90:102:::::::::#1"):format(now - 60),   -- already here
        ("%d#3430#3004#16#Codiex#12#1#item:272000::::::::90:102:::::::::"):format(now - 86400),      -- new
        ("%d#2000#2813#8#Codiex#12#1#item:268300::::::::90:102:::::::::"):format(now - 3600),        -- M+
        ("%d#3430#3004#16#Codiex#12#3#item:999::::::::90:102:::::::::"):format(now - 3600),          -- reagent
        -- MRT's roll type is how this account rolled: right for our own win,
        -- not for someone else's.
        ("%d#3429#3004#15#Nattypandy#11#1#item:268300::::::::90:102:::::::::#2"):format(now - 200000),
        ("%d#3429#3004#15#Codiex#12#1#item:270000::::::::90:102:::::::::#1"):format(now - 300000),
        -- No realm in MRT's line; the records say Speedyjosh is from Hyjal.
        ("%d#3429#3004#15#Speedyjosh#8#1#item:268256::::::::90:102:::::::::#1"):format(now - 500000),
        -- Stacks aren't kept.
        ("%d#3429#3004#15#Codiex#12#3#item:268400::::::::90:102:::::::::"):format(now - 600000),
    } } }
    A.env.VoidcoreAdvisorCharDB = { bonusRollLog = {
        { itemID = 270000, itemLink = link(270000), timestamp = now + 2, difficultyID = 15, raidInstanceID = 1314 },
        { itemID = 271875, itemLink = link(271875), timestamp = now - 7 * 86400, difficultyID = 15, raidInstanceID = 1314 },
        -- Rolled just after Boss B's drops (MRT's line above): which boss is filled in.
        { itemID = 270001, itemLink = link(270001), timestamp = now - 86400 + 40, difficultyID = 16, raidInstanceID = 1314 },
        { itemID = 251115, itemLink = link(251115), timestamp = now - 2 * 86400, difficultyID = 23, sourceType = "MYTHIC_PLUS" },
    } }
    local fromMRT, fromVCA = P:PullLoot()
    check(fromMRT == 5, "MRT: four raid items and an M+ item new; the repeat, reagent and stack skipped (got " .. tostring(fromMRT) .. ")")
    check(find(A, "Speedyjosh-Hyjal", 268256) ~= nil and find(A, "Speedyjosh-MalGanis", 268256) == nil,
        "MRT: a name without a realm gets the one the other records say")
    check((find(A, "Nattypandy-MalGanis", 268300) or {}).how == "greed", "MRT: our own win shows how we rolled")
    check((find(A, "Codiex-MalGanis", 270000) or {}).how == "roll", "MRT: someone else's win stays just a won roll")
    check(fromVCA == 3, "VoidcoreAdvisor: three new bonus rolls, the live one not counted twice (got " .. tostring(fromVCA) .. ")")
    check((find(A, "Nattypandy-MalGanis", 251115, "bonus") or {}).diff == 8, "an M+ bonus roll is Mythic Keystone, as MRT says it")
    local mp = find(A, "Codiex-MalGanis", 268300)
    check(mp and mp.kind == "mplus" and mp.where == "Ruby Life Pools", "MRT's M+ loot is kept as M+, with the dungeon")
    local filled = find(A, "Nattypandy-MalGanis", 270001, "bonus")
    check(filled and filled.boss == "Boss B" and filled.enc == 3430, "a bonus roll without a boss gets the kill it came after")
    check((find(A, "Nattypandy-MalGanis", 271875, "bonus") or {}).boss == nil, "...and one with no kill near it stays unknown")
    local cb = find(A, "Codiex-MalGanis", 272000)
    check(cb and cb.boss == "Boss B" and cb.diff == 16 and cb.src == "mrt", "MRT's record keeps boss and difficulty")
    check((find(A, "Nattypandy-MalGanis", 251115, "bonus") or {}).kind == "mplus", "an M+ bonus roll is marked M+")
    local again1, again2 = P:PullLoot()
    check(again1 == 0 and again2 == 0, "pulling again brings nothing new")

    -- What kind of item.
    check(P.LootType(268400) == "token", "a tier token")
    check(P.LootType(268300) == "trinket" and P.LootType(270000) == "weapon"
        and P.LootType(270001) == "jewelry" and P.LootType(268256) == "armor", "trinket, weapon, ring, armor")

    -- Export, and import on another copy.
    local all = P:LootItems()
    local text = P:LootExportText(all)
    check(text:sub(1, 8) == "PGMLOOT1", "export without the game's packer is plain text")
    local parsed = B.PGM:ParseLootExport(text)
    check(parsed and #parsed == #all, "the export reads back whole (" .. tostring(parsed and #parsed) .. " of " .. #all .. ")")
    check(B.PGM:LootWouldAdd(parsed[1]) ~= "known", "before importing, B doesn't have it")
    local added = B.PGM:ImportLoot(parsed)
    check(added == #all and count(B) == #all, "B imports every record")
    local fb = find(B, "Funkyshade-MalGanis", 268256)
    check(fb and fb.how == "need" and fb.boss == "Boss A" and fb.diff == 15, "...with how, boss and difficulty")
    check(B.PGM:ImportLoot(B.PGM:ParseLootExport(text)) == 0, "importing it twice adds nothing")
    check(B.PGM:ParseLootExport("hello") == nil, "random text isn't an export")
    check(P:LootCSV(all):match("^Date,Player,Item") ~= nil, "CSV has a header row")

    -- Which raid night, and so which team.
    A.g.raids = A.g.raids or { sessions = {} }
    local mercy = { id = "loot-night-1", start = now - 3600, stop = now + 3600, instance = 3004, diffID = 15,
        present = { [gid(22)] = true }, bosses = {}, team = "team-mercy" }
    local honor = { id = "loot-night-2", start = now - 3600, stop = now + 3600, instance = 3004, diffID = 15,
        present = { [gid(23)] = true }, bosses = {}, team = "team-honor" }
    table.insert(A.g.raids.sessions, mercy)
    table.insert(A.g.raids.sessions, honor)
    P:Fire("RAIDS")
    check(P:LootNight(fh) == mercy, "Funkyshade's drop is on the night Funkyshade attended")
    check(P:LootNight(find(A, "Selwyne-MalGanis", 268300)) == honor, "...and Selwyne's on the other team's night")
    check(P:LootNight(cb) == nil, "an item from a night not recorded has no night")
    local sj = find(A, "Speedyjosh-Hyjal", 272000)
    sj.t = now
    P:Fire("RAIDS")
    check(P:LootNight(sj) == nil, "a non-guildie's drop when two teams raid at once is on neither night")
    for i = #A.g.raids.sessions, 1, -1 do
        local s = A.g.raids.sessions[i]
        if s == mercy or s == honor then table.remove(A.g.raids.sessions, i) end
    end
    -- The Loot page draws, under every filter choice and in both views. The
    -- window is stand-ins that take any call (as in simgroups.lua), so the
    -- page's own code runs: building, filtering, every row and its tooltip.
    -- Buttons keep their click handlers and menus their entries, so the
    -- test can click through them.
    do
        local MockMT = {}
        local function Mock() return setmetatable({}, MockMT) end
        MockMT.__index = function() return Mock() end
        MockMT.__call = function() return Mock() end
        MockMT.__concat = function(a, b) return (type(a) == "string" and a or "") .. (type(b) == "string" and b or "") end
        MockMT.__len = function() return 0 end
        local function clickable()
            local b = Mock()
            rawset(b, "SetScript", function(self, k, f) rawset(self, k, f) end)
            rawset(b, "HasFocus", function() return false end)
            rawset(b, "GetText", function() return "" end)
            return b
        end
        local W = setmetatable({}, { __index = function() return function() return Mock() end end })
        local rows, lastMenu = 0, nil
        rawset(W, "List", function(_, _, buildRow, updateRow)
            local l = Mock()
            rawset(l, "SetData", function(self, data)
                for i, d in ipairs(data or {}) do
                    local r = buildRow(self, i)
                    updateRow(r, d, i)
                    if rawget(r, "onEnter") then r.onEnter(r) end
                    rows = rows + 1
                end
            end)
            return l
        end)
        rawset(W, "Button", function() return clickable() end)
        rawset(W, "EditBox", function() return clickable() end)
        rawset(W, "Chip", function(_, _, onClick)
            local c = clickable()
            rawset(c, "OnClick", onClick)
            return c
        end)
        rawset(W, "Menu", function(_, _, entries) lastMenu = entries end)
        local UI = { W = W, tabs = {} }
        function UI:AddTab(t) self.tabs[t.id] = t end
        function UI:QueueRefresh() end
        function UI:Refresh() end
        local exported = {}
        function UI:ShowExport(title, text) exported[#exported + 1] = text end
        local realUI, realCreate = P.UI, A.env.CreateFrame
        P.UI = UI
        A.env.CreateFrame = function() return Mock() end
        A.env.GameTooltip = Mock()
        A.env.StaticPopupDialogs = A.env.StaticPopupDialogs or {}
        local fn, err = load(FILES["UI/Loot.lua"], "@UI/Loot.lua", "t", A.env)
        if not fn then error(err) end
        local ok, why = pcall(fn, "PandyGuildManagement", A.NS)
        check(ok, "the Loot page loads (" .. tostring(why) .. ")")
        local tab = UI.tabs.loot
        local page = Mock()
        local choices = 0
        ok, why = pcall(function()
            tab.build(page)
            tab.refresh(page)
            for _, chip in ipairs({ "viewItems", "viewPlayers" }) do
                rawget(page, chip).OnClick(rawget(page, chip))
                tab.refresh(page)
                for _, b in ipairs(rawget(page, "menus")) do
                    b.OnClick(b)
                    for _, e in ipairs(lastMenu or {}) do
                        if e.toggle then
                            e.toggle()
                            tab.refresh(page)
                            choices = choices + 1
                        end
                    end
                    rawget(page, "clear").OnClick(rawget(page, "clear"))
                end
                for _, name in ipairs({ "mine", "myBonus", "tokens", "alts" }) do
                    local c = rawget(page, name)
                    c.OnClick(c)
                    tab.refresh(page)
                    c.OnClick(c)
                end
                local ex = rawget(page, "export")
                ex.OnClick(ex)
                for _, e in ipairs(lastMenu or {}) do if e[2] then e[2]() end end
            end
        end)
        check(ok, "the Loot page builds and refreshes under every filter (" .. tostring(why) .. ")")
        -- The Boss menu, by tier: Boss A (3429) is in the current tier, Boss B
        -- (3430) in none, so it's under Older raids.
        ok, why = pcall(function()
            local bossButton = rawget(page, "menus")[4]
            bossButton.OnClick(bossButton)
            local labels, older = {}, nil
            for _, e in ipairs(lastMenu or {}) do
                if e[1] then labels[e[1]] = e end
                if e[1] == "Older raids" then older = e.sub end
            end
            check(labels["Midnight Season 2"] and labels["Midnight Season 2"].title, "the current tier heads the Boss menu")
            check(labels["Boss A"] ~= nil and labels["Boss B"] == nil, "...with its bosses right there, older ones not")
            local inOlder = false
            for _, e in ipairs(older or {}) do if e[1] == "Boss B" then inOlder = true end end
            check(inOlder, "a boss in no tier is under Older raids")
            labels["All of Midnight Season 2"].toggle()
            tab.refresh(page)
            local items, wrong = rawget(page, "items") or {}, 0
            for _, rec in ipairs(items) do if P.LootTierOf(rec.enc) ~= 1 then wrong = wrong + 1 end end
            check(#items > 0 and wrong == 0, "All of Midnight Season 2 shows only that tier (" .. #items .. " items)")
            rawget(page, "clear").OnClick(rawget(page, "clear"))
        end)
        check(ok, "the Boss menu works (" .. tostring(why) .. ")")
        -- Sorting by a heading, and the When menu's days. An extra drop ten
        -- days back gives the range something to leave out.
        ok, why = pcall(function()
            local all = P:LootItems()
            local newest, oldest = 0, math.huge
            for _, r in ipairs(all) do
                if r.kind == "raid" then newest, oldest = math.max(newest, r.t), math.min(oldest, r.t) end
            end
            local old = { t = oldest - 10 * 86400, who = "Anvar-MalGanis", id = 268256, link = "item:268256",
                how = "need", kind = "raid", src = "pgm", boss = "Boss A", enc = 3429, diff = 15 }
            table.insert(all, old)
            local function items()
                tab.refresh(page)
                return rawget(page, "items") or {}
            end
            local list = items()
            check(list[1].t >= list[#list].t and list[#list] == old, "the items start newest first")
            local cols = {}
            for _, b in ipairs(rawget(page, "itemHeader").cols) do cols[b.key] = b end
            cols.date.onClick()
            list = items()
            check(list[1] == old, "clicking Date again puts the oldest first")
            cols.who.onClick()
            list = items()
            local sorted = true
            for i = 2, #list do
                if P.SortKey(list[i - 1].who) > P.SortKey(list[i].who) then sorted = false end
            end
            check(sorted, "clicking Player sorts by player, A to Z")
            for _, b in ipairs(rawget(page, "playerHeader").cols) do b.onClick() items() end
            cols.date.onClick()
            check(items()[1].t == newest, "back to Date: newest first again")

            local when = rawget(page, "menus")[1]
            local function whenSub(label)
                when.OnClick(when)
                for _, e in ipairs(lastMenu or {}) do
                    if e[1] == label then return e.sub end
                end
            end
            local months = whenSub("One day") or {}
            check(#months >= 1 and months[1].sub and #months[1].sub >= 1, "One day lists months, then days with loot")
            months[1].sub[1].toggle()
            list = items()
            local day, others = os.date("%Y-%m-%d", newest), 0
            for _, r in ipairs(list) do if os.date("%Y-%m-%d", r.t) ~= day then others = others + 1 end end
            check(#list > 0 and others == 0, "One day shows only that day (" .. #list .. " items)")
            -- To the oldest day, which is before From: From goes, leaving
            -- everything up to that day.
            local to = whenSub("To") or {}
            local lastMonth = to[#to].sub
            lastMonth[#lastMonth].toggle()
            list = items()
            check(#list == 1 and list[1] == old, "To a day before From drops From: just the oldest day's loot")
            -- From the newest day, after To: To goes the same way.
            local from = whenSub("From") or {}
            from[1].sub[1].toggle()
            list = items()
            others = 0
            for _, r in ipairs(list) do if os.date("%Y-%m-%d", r.t) ~= day then others = others + 1 end end
            check(#list > 0 and others == 0, "From a day after To drops To")
            -- A quick choice ends the range.
            when.OnClick(when)
            lastMenu[1].toggle()
            check(#items() > #list, "All time shows everything again")
            rawget(page, "clear").OnClick(rawget(page, "clear"))
            for i = #all, 1, -1 do if all[i] == old then table.remove(all, i) end end
        end)
        check(ok, "sorting and date ranges work (" .. tostring(why) .. ")")
        check(#exported == 4 and exported[1]:sub(1, 7) == "PGMLOOT", "export from the page gives PGM text and CSV")
        check(A.env.StaticPopupDialogs.PANDYGUILD_DELETE_LOOT ~= nil, "deleting an entry asks first")
        check(choices >= 20 and rows > 0, "...through " .. choices .. " menu choices, drawing " .. rows .. " rows")
        P.UI, A.env.CreateFrame, A.env.GameTooltip = realUI, realCreate, nil
    end

    -- Old records under a realm we added: fixed, and repeats merged.
    local before = #P:LootItems()
    table.insert(P:LootItems(), { t = sj.t + 30, who = "Speedyjosh-MalGanis", id = 272000, link = "item:272000",
        how = "greed", kind = "raid", src = "pgm" })
    check(P:FixLootNames() >= 1 and #P:LootItems() == before, "a name we gave the wrong realm is fixed, and the repeat merged")
    -- Deleting sticks: pulling MRT again doesn't bring it back.
    P:DeleteLoot(cb)
    P:PullLoot(true)
    check(find(A, "Codiex-MalGanis", 272000) == nil, "a deleted entry stays deleted when MRT is read again")
    P:DeleteLoot(fh)
    check(find(A, "Funkyshade-MalGanis", 268256) == nil, "a record can be deleted")
end

print("-- raid teams: no duplicates from a copy still catching up, and who made each")
do
    local E = newClient(gid(24), "Triclops")   -- raid leadership, just installed
    check(E.PGM:CanEdit(), "the new copy can edit teams")
    check(E.PGM:FindTeamsInNotes() == nil, "before catching up, Find teams in notes doesn't run")
    run(100)
    check(E.PGM:FindTeamsInNotes() ~= nil, "after catching up, it does")
    local made = A.PGM:CreateTeam("Made By Test")
    run(10)
    local bt = teamNamed(B, "Made By Test")
    check(made.by == "Nattypandy" and bt and bt.by == "Nattypandy", "a team says who made it, on every copy")
    A.PGM:DeleteTeam(made.id)
    run(10)
end

print("-- review fixes: purges, alt ranks, rank names with spaces, the closest event")
do
    -- A purge while we were away: the first read that's missing a third of
    -- the guild is held back; a read a minute later missing the same people
    -- is believed.
    local F = newClient(gid(23), "Selwyne")
    local g = F.g
    local purged = {}
    for n = 500, 539 do
        local guid = gid(n)
        purged[guid] = true
        g.members[guid] = { guid = guid, name = ("Purged%03d-%s"):format(n, REALM), short = ("Purged%03d"):format(n),
            realm = REALM, rank = "Member", rankIndex = 5, level = 90, class = "MAGE", note = "", onote = "" }
    end
    local function read(withPurged)
        local snap = {}
        for guid, rec in pairs(g.members) do
            if withPurged or not purged[guid] then
                local c = {}
                for k, v in pairs(rec) do c[k] = v end
                snap[guid] = c
            end
        end
        F.PGM:ApplyRoster(snap, true)
    end
    local function members() local n = 0 for _ in pairs(g.members) do n = n + 1 end return n end
    local before = members()
    read(false)
    check(members() == before, "a read missing a third of the guild is held back")
    read(true)
    check(members() == before, "...and a full read after it is fine")
    read(false)
    run(30)
    read(false)
    check(members() == before, "...still held half a minute later")
    run(40)
    read(false)
    check(members() == before - 40, "the same people still missing a minute later: they're gone (" .. members() .. ")")
    local leaves = 0
    for _, e in ipairs(g.log) do if e.kind == "leave" and (e.name or ""):find("^Purged") then leaves = leaves + 1 end end
    check(leaves == 40, "...and History has their leaves (" .. leaves .. ")")

    -- Alt ranks are whole words.
    check(not F.PGM.IsAltRank({ rank = "Exalted" }), "a rank called Exalted isn't an alt rank")
    check(F.PGM.IsAltRank({ rank = "Raider Alts" }) and F.PGM.IsAltRank({ rank = "Alt" })
        and F.PGM.IsAltRank({ rank = "Officer Alt" }), "...but Alt, Officer Alt and Raider Alts are")

    -- A rank name with spaces doesn't swallow the member's name.
    local P, ag = A.PGM, A.g
    A.fire("CHAT_MSG_SYSTEM", "Magicpayne has promoted Codiex to Ready to Raid.")
    local e = P:AddLog(ag, "promote", ag.members[gid(13)], { from = "Trial", to = "Ready to Raid" })
    check(e.by == "Magicpayne", "a promotion to a rank with spaces is credited")

    -- Kicked three days ago, re-invited, quit now: the quit explains today's leave.
    GUILD_EVENTS = {
        -- ("" not nil: a nil would end the row early when unpacked)
        { "remove", "Magicpayne-MalGanis", "Bouncer-MalGanis", "", 0, 0, 3, 0 },
        { "quit", "Bouncer-MalGanis", "", "", 0, 0, 0, 0 },
    }
    local leave = P:AddLog(ag, "leave", { guid = gid(44), short = "Bouncer", class = "ROGUE" })
    A.fire("GUILD_EVENT_LOG_UPDATE")
    check(leave.credited and not leave.removed, "today's leave is today's quit, not an old kick")
end

print("-- review fixes: deleted nights stay deleted, older copies, catch-up traffic, re-tagging")
do
    local now = BASE + math.floor(T)
    local function count(cl, inst)
        local n = 0
        for _, x in ipairs(cl.g.raids and cl.g.raids.sessions or {}) do
            if x.instance == inst then n = n + 1 end
        end
        return n
    end
    local function night(id, startOff, inst, present, leaders)
        local n = { id = id, start = now + startOff, stop = now + startOff + 7200, instance = inst, diffID = 15,
                    name = "Voidspire", present = {}, bosses = {} }
        for _, gu in ipairs(present) do n.present[gu] = true end
        if leaders then
            n.leaders = {}
            for _, gu in ipairs(leaders) do n.leaders[gu] = true end
        end
        return n
    end

    -- A deletes a night; a copy that missed the delete sends it again under
    -- its own id later: it stays deleted everywhere.
    local wed = night("wed-A", -7200, 6161, { gid(10), gid(21), gid(22) }, { gid(10) })
    table.insert(A.g.raids.sessions, wed)
    A.PGM:SyncRaid(wed)
    run(10)
    check(count(C, 6161) == 1, "the night arrived")
    A.PGM:DeleteRaid(wed)
    run(10)
    check(count(A, 6161) == 0 and count(C, 6161) == 0, "...and is deleted")
    B.PGM.SyncSend(false, "1S", "wed-B", now, now - 7100, now + 300, 6161, 15, "", 0, "Voidspire", "", gid(10))
    run(5)
    check(count(A, 6161) == 0 and count(C, 6161) == 0, "the same night under another id stays deleted")

    -- Older copies send nights without leaders, and attendees after.
    local mercy = night("mercy-new", -3600, 7171, { gid(10), gid(21), gid(22), gid(25), gid(26) }, { gid(10) })
    table.insert(A.g.raids.sessions, mercy)
    A.PGM:SyncRaid(mercy)
    run(10)
    -- Another team's raid at the same time, from an older copy: two nights.
    B.PGM.SyncSend(false, "1S", "honor-old", now - 50, now - 3500, now + 3700, 7171, 15, "", 0, "Voidspire", "")
    B.PGM.SyncSend(false, "1P", "honor-old", table.concat({ gid(1), gid(11), gid(12), gid(13), gid(14) }, ","))
    run(10)
    check(count(C, 7171) == 2, "an older copy's record of another team's raid stays its own night (" .. count(C, 7171) .. ")")
    -- The same raid as Mercy's, from an older copy: one night.
    B.PGM.SyncSend(false, "1S", "mercy-old", now - 40, now - 3400, now + 3600, 7171, 15, "", 0, "Voidspire", "")
    B.PGM.SyncSend(false, "1P", "mercy-old", table.concat({ gid(10), gid(23) }, ","))
    run(10)
    check(count(C, 7171) == 2, "...and its record of Mercy's raid joins Mercy's night (" .. count(C, 7171) .. ")")
    local m
    for _, x in ipairs(C.g.raids.sessions) do if x.instance == 7171 and x.present[gid(10)] then m = x end end
    check(m and m.present[gid(23)] and m.present[gid(25)], "...with everyone from both")

    -- Overhearing someone else's catch-up counts as my own, when it started
    -- no later than I'd caught up to and I heard all of it.
    local H = C.PGM.SyncHandlers
    local cs = C.g.sync
    local officer = A.g.members[gid(10)]
    local function overhear(since, newest, zone)
        cs.caught = 1000
        H.R({ "1R", "Nattypandy-MalGanis", tostring(since) }, "Selwyne-MalGanis")
        if zone then C.fire("PLAYER_ENTERING_WORLD") end
        H.E({ "1E", "Selwyne-MalGanis", "3", tostring(newest) }, "Nattypandy-MalGanis", officer)
        return cs.caught
    end
    local edge = BASE + math.floor(T)
    check(overhear(900, edge) == edge, "overhearing a catch-up from before mine catches me up too")
    check(overhear(1100, edge) == 1000, "...not one that started after what I have")
    run(1)
    check(overhear(900, edge, true) == 1000, "...nor one I may have missed part of (a loading screen)")
    cs.caught = math.max(cs.caught, cs.newest)
    -- An officer's own edit, made while caught up, keeps them caught up.
    local as = A.g.sync
    as.caught = math.max(as.caught, as.newest)
    local t = A.PGM:CreateTeam("Traffic Test")
    check(as.caught == as.newest and as.caught >= t.u, "my own edit while caught up doesn't need a catch-up")
    A.PGM:DeleteTeam(t.id)

    -- Match past raids: not a night untagged by hand, but yes one whose team went.
    local P, g = A.PGM, A.g
    local team = P:CreateTeam("Retag Test")
    for _, n in ipairs({ 10, 21, 22 }) do P:AddToTeam(team.id, gid(n)) end
    local byHand = night("untagged-by-hand", -1800, 8181, { gid(10), gid(21), gid(22) })
    local freed = night("freed-by-delete", -900, 8282, { gid(10), gid(21), gid(22) })
    table.insert(g.raids.sessions, byHand)
    table.insert(g.raids.sessions, freed)
    P:AssignRaid(byHand, team.id)
    P:AssignRaid(byHand, nil)
    local gone = P:CreateTeam("Gone Team")
    P:AssignRaid(freed, gone.id)
    P:DeleteTeam(gone.id)
    P:AutoAssignRaids()
    check(byHand.team == nil, "Match past raids leaves a night you untagged alone")
    check(freed.team == team.id, "...but tags a night whose team was deleted")
    P:DeleteTeam(team.id)
    for i = #g.raids.sessions, 1, -1 do
        local s = g.raids.sessions[i]
        if s == byHand or s == freed then table.remove(g.raids.sessions, i) end
    end
    run(10)
end

print("-- addon users, one row per player")
do
    local P, g = A.PGM, A.g
    -- Yinsane is Tiferis's alt (linked by hand earlier); both run it.
    local savedMain, saved = g.users[gid(25)], g.users[gid(26)]
    g.users[gid(25)] = { v = "9.9.9", seen = BASE + math.floor(T) - 30 }
    g.users[gid(26)] = { v = "0.1.0", seen = BASE + math.floor(T) - 60 }
    local players, latest, chars = P:AddonUsersByMain()
    local natty
    for _, p in ipairs(players) do if p.guid == gid(25) then natty = p end end
    check(natty and #natty.chars == 2, "a player's characters are one row (" .. (natty and #natty.chars or 0) .. ")")
    check(natty and natty.chars[1].guid == gid(25), "...their main first")
    check(natty and not natty.outdated and natty.v ~= "0.1.0", "...on their newest version, not the old alt's")
    local rows = 0
    -- (Someone who has left the guild can still have a row here.)
    for guid in pairs(g.users) do if g.members[guid] then rows = rows + 1 end end
    check(chars == rows and #players == rows - 1, "players count each person once, characters every one")
    g.users[gid(25)], g.users[gid(26)] = savedMain, saved

    -- The page draws, folded and unfolded, and as every character.
    local MockMT = {}
    local function Mock() return setmetatable({}, MockMT) end
    MockMT.__index = function() return Mock() end
    MockMT.__call = function() return Mock() end
    MockMT.__concat = function(a, b) return (type(a) == "string" and a or "") .. (type(b) == "string" and b or "") end
    MockMT.__len = function() return 0 end
    local shown = 0
    local list
    local W = setmetatable({}, { __index = function() return function() return Mock() end end })
    rawset(W, "List", function(_, _, buildRow, updateRow)
        local l = Mock()
        rawset(l, "SetData", function(self, data)
            list = { build = buildRow, data = data }
            shown = #data
            for i, d in ipairs(data) do updateRow(buildRow(self, i), d, i) end
        end)
        return l
    end)
    rawset(W, "Row", function()
        local r = Mock()
        rawset(r, "SetScript", function(self, k, f) rawset(self, "_" .. k, f) end)
        return r
    end)
    rawset(W, "Chip", function(_, _, onClick)
        local c = Mock()
        rawset(c, "click", onClick)
        return c
    end)
    local UI = { W = W, tabs = {} }
    function UI:AddTab(t) self.tabs[t.id] = t end
    function UI:Refresh() end
    local realUI, realCreate = P.UI, A.env.CreateFrame
    P.UI = UI
    A.env.CreateFrame = function() return Mock() end
    g.users[gid(25)] = { v = "9.9.9", seen = BASE + math.floor(T) - 30 }
    g.users[gid(26)] = { v = "0.1.0", seen = BASE + math.floor(T) - 60 }
    local fn, err = load(FILES["UI/Users.lua"], "@UI/Users.lua", "t", A.env)
    if not fn then error(err) end
    local ok, why = pcall(function()
        fn("PandyGuildManagement", A.NS)
        local tab, page = UI.tabs.users, Mock()
        tab.build(page)
        tab.refresh(page)
        local folded = shown
        -- Click Nattypandy's row: her characters show under it.
        local row
        for i, d in ipairs(list.data) do if d.guid == gid(25) then row = list.build(nil, i) row.it = d end end
        row._OnClick(row, "LeftButton")
        tab.refresh(page)
        check(shown == folded + 2, "clicking a player shows their characters (" .. folded .. " -> " .. shown .. ")")
        rawget(page, "every").click()
        tab.refresh(page)
        check(shown == folded + 1, "Every character lists each one (" .. shown .. ")")
    end)
    check(ok, "the Addon Users page draws (" .. tostring(why) .. ")")
    g.users[gid(25)], g.users[gid(26)] = savedMain, saved
    P.UI, A.env.CreateFrame = realUI, realCreate
end

print("-- the sidebar, collapsed to icons")
do
    local P, env = A.PGM, A.env
    -- Frames that remember what they were told. Methods are capitalised and
    -- do nothing unless listed; a field nobody set is nil, as in the game.
    local noop = function() end
    local methods = {
        SetWidth = function(s, w) s.width = w end,
        SetShown = function(s, v) s.shown = not not v end,
        Show = function(s) s.shown = true end,
        Hide = function(s) s.shown = false end,
        IsShown = function(s) return s.shown end,
        SetText = function(s, t) s.text = t end,
        SetLabel = function(s, t) s.text = t end,
        SetDesaturated = function(s, v) s.grey = v end,
        -- SetPoint(point, x, y) or SetPoint(point, relativeTo, relativePoint, x, y).
        SetPoint = function(s, point, a, b, c, d)
            if type(a) == "table" then
                s.point, s.relPoint, s.x, s.y = point, b, c, d
            else
                s.point, s.relPoint, s.x, s.y = point, nil, a, b
            end
        end,
        SetScript = function(s, k, fn) s.scripts = s.scripts or {} s.scripts[k] = fn end,
        GetName = function() return "PandyGuildManagementFrame" end,
        SetSize = function(s, w, h) s.width, s.height = w, h end,
        SetHeight = function(s, h) s.height = h end,
        GetWidth = function(s) return s.width end,
        GetHeight = function(s) return s.height end,
        SetScale = function(s, v) s.scale = v end,
        GetScale = function(s) return s.scale or 1 end,
        GetEffectiveScale = function(s) return s.scale or 1 end,
        -- Placed by its top-left corner on the screen's bottom-left: where it is.
        GetLeft = function(s) return s.point == "TOPLEFT" and s.relPoint == "BOTTOMLEFT" and s.x or nil end,
        GetTop = function(s) return s.point == "TOPLEFT" and s.relPoint == "BOTTOMLEFT" and s.y or nil end,
        GetPoint = function(s) return s.point, nil, s.relPoint, s.x, s.y end,
    }
    local mt = { __index = function(_, k)
        return methods[k] or (k:match("^%u") and noop or nil)
    end }
    local function Fake() return setmetatable({}, mt) end
    methods.CreateTexture = function() return Fake() end
    methods.CreateFontString = methods.CreateTexture

    local heads, lines, buttons
    local W = setmetatable({}, { __index = function() return function() return Fake() end end })
    rawset(W, "Heading", function() local h = Fake() heads[#heads + 1] = h return h end)
    rawset(W, "Divider", function() local l = Fake() lines[#lines + 1] = l return l end)
    rawset(W, "Button", function() local b = Fake() buttons[#buttons + 1] = b return b end)

    local tip = Fake()
    local real = { UI = P.UI, CreateFrame = env.CreateFrame, GameTooltip = env.GameTooltip, UIParent = env.UIParent,
        GetFileIDFromPath = env.GetFileIDFromPath, UISpecialFrames = env.UISpecialFrames, tinsert = env.tinsert,
        RegisterEvent = P.RegisterEvent, On = P.On, InCombatLockdown = env.InCombatLockdown, C_Timer = env.C_Timer }
    env.C_Timer = { After = function(_, fn) fn() end }
    env.CreateFrame = function() return Fake() end
    env.GameTooltip = tip
    env.UIParent = Fake()
    rawset(env.UIParent, "GetWidth", function() return 1920 end)
    rawset(env.UIParent, "GetHeight", function() return 1080 end)
    env.GetFileIDFromPath = function(path) return not path:find("Missing", 1, true) and 1 or nil end
    env.UISpecialFrames = {}
    env.tinsert = table.insert
    env.InCombatLockdown = function() return false end
    P.RegisterEvent, P.On = noop, noop

    -- A fresh window, as after a /reload.
    local function open()
        heads, lines, buttons = {}, {}, {}
        local UI = { W = W }
        P.UI = UI
        local fn, err = load(FILES["UI/Main.lua"], "@UI/Main.lua", "t", env)
        if not fn then error(err) end
        fn("PandyGuildManagement", A.NS)
        UI:AddTab({ id = "overview", label = "Overview" })
        UI:AddTab({ id = "roster", label = "Roster" })
        UI:AddTab({ id = "teams", label = "Raid Teams" })
        UI:AddTab({ id = "mod", label = "Module", module = true, icon = "Interface\\Icons\\Missing" })
        UI.current = "overview"
        return UI, UI:Create()
    end

    local ok, why = pcall(function()
        check(P.opt("navCollapsed") == false, "the sidebar starts in full")
        local UI, f = open()
        local roster, teams, mod = f.navButtons.roster, f.navButtons.teams, f.navButtons.mod
        local y = { roster = roster.y, teams = teams.y, mod = mod.y }
        check(f.side.width == 210 and roster.width == 188, "full width, tabs and all")
        check(roster.fs.text == "Roster" and heads[1].shown and f.foot.shown, "...with labels, headings and footer")
        check(roster.icon.grey == true, "...and quiet icons beside the labels")
        check(#lines == 1 and lines[1] == f.footLine, "...and no lines in place of headings")
        roster.scripts.OnEnter(roster)
        check(tip.text == nil, "no tooltip while the label's there")

        local order = {}
        UI.secure = Fake()
        rawset(UI.secure, "shown", true)
        rawset(UI.secure, "Hide", function(s) s.shown = false order[#order + 1] = "hide" end)
        UI:On("MOVED", function() order[#order + 1] = "moved:" .. f.side.width end)
        UI:ToggleNav()
        check(P.opt("navCollapsed") == true, "collapsing is remembered")
        check(f.side.width == 48 and roster.width == 26, "collapsed: 48 wide")
        check(roster.fs.text == "" and roster.icon.point == "CENTER", "...icon in the middle, label gone")
        check(roster.icon.grey == false, "...in colour, to tell them apart")
        check(mod.fs.text == "M" and not mod.icon, "...and a page with no icon keeps its first letter")
        check(not f.foot.shown and not f.footLine.shown, "...no footer")
        check(not heads[1].shown and not heads[2].shown, "...no headings")
        local shownLines = 0
        for _, l in ipairs(lines) do if l.shown then shownLines = shownLines + 1 end end
        check(shownLines == #heads - 1, "...a line between sections, none over the first (" .. shownLines .. ")")
        check(roster.y == y.roster and teams.y == y.teams and mod.y == y.mod, "...and no tab moves up or down")
        check(f.navToggle.text == ">", "...and the button points back out")
        check(order[1] == "hide" and order[2] == "moved:48", "the secure buttons go, then return at the new width")
        roster.scripts.OnEnter(roster)
        check(tip.text == "Roster", "hovering an icon names the page")

        -- Selecting a page keeps working with no labels.
        roster:SetSelected(true)
        check(roster.icon.grey == false, "the selected icon stays in colour")

        UI, f = open()
        check(f.side.width == 48 and f.navButtons.roster.width == 26, "still collapsed after a reload")
        check(#buttons > 0 and f.navToggle.text == ">", "...with the button pointing out")

        UI:ToggleNav()
        roster = f.navButtons.roster
        check(P.opt("navCollapsed") == false and f.side.width == 210, "expanding puts it back")
        check(roster.fs.text == "Roster" and roster.icon.point == "LEFT" and roster.icon.grey == true, "...labels and quiet icons")
        check(f.foot.shown and f.footLine.shown and heads[1].shown, "...footer and headings")
        for _, l in ipairs(lines) do
            if l ~= f.footLine then check(not l.shown, "...and the lines go") end
        end
    end)
    check(ok, "the sidebar lays out (" .. tostring(why) .. ")")
    P.setOpt("navCollapsed", false)

    print("-- resizing the window")
    local db = A.env.PandyGuildDB
    local cx, cy, shift = 0, 0, false
    local realCursor, realShift = env.GetCursorPosition, env.IsShiftKeyDown
    env.GetCursorPosition = function() return cx, cy end
    env.IsShiftKeyDown = function() return shift end
    rawset(env.UIParent, "GetEffectiveScale", function() return 1 end)
    ok, why = pcall(function()
        db.window, db.windowSize = { "TOPLEFT", "BOTTOMLEFT", 100, 900 }, nil
        local UI, f = open()
        local grab = f.grab
        local moved = 0
        UI:On("MOVED", function() moved = moved + 1 end)
        local function drag(dx, dy, withShift)
            shift = withShift
            cx, cy = 1000, 300
            grab.scripts.OnMouseDown(grab, "LeftButton")
            cx, cy = 1000 + dx, 300 - dy   -- the screen's y goes up
            grab.scripts.OnUpdate(grab, 0.2)
            grab.scripts.OnMouseUp(grab)
        end
        check(f.width == 1020 and f.height == 660, "starts at the smallest size")

        drag(200, 150)
        check(f.width == 1220 and f.height == 810, "dragging the corner resizes (" .. f.width .. "x" .. f.height .. ")")
        check(f.x == 100 and f.y == 900 and (f.scale or 1) == 1, "...the corner and scale stay put")
        check(db.windowSize and db.windowSize[1] == 1220 and db.windowSize[2] == 810, "...and the size is kept")
        check(f.content.point == "BOTTOMRIGHT", "...and the page fills the well again")
        check(moved == 1, "...and what's placed over the page goes back")

        drag(-900, -900)
        check(f.width == 1020 and f.height == 660, "never smaller than the pages are laid out for")
        check(db.windowSize == nil, "...which isn't saved as a size")

        drag(200, 200, true)
        check(f.scale == 1.25 and P.opt("scale") == 1.25, "shift-drag scales (" .. tostring(f.scale) .. ")")
        check(f.width == 1020, "...and leaves the size alone")
        check(f.x == 80 and f.y == 720, "...with the top-left corner where it was on screen")
        drag(-200, -200, true)
        check(f.scale == 1 and f.x == 100 and f.y == 900, "...and back, to the same place")

        drag(5000, 5000)
        check(f.width == 1820 and f.height == 900, "never past the screen's edge (" .. f.width .. "x" .. f.height .. ")")
        drag(200, 200, true)
        check(f.scale < 1.04, "a window that fills the screen can't be scaled off it (" .. tostring(f.scale) .. ")")

        UI, f = open()
        check(f.width == 1820 and f.height == 900, "the size is back after a reload")
        UI:ResetWindow()
        check(f.width == 1020 and f.height == 660 and db.windowSize == nil and db.window == nil, "/pgm reset puts the size back too")
    end)
    check(ok, "the window resizes (" .. tostring(why) .. ")")
    db.window, db.windowSize = nil, nil
    P.setOpt("scale", 1)
    env.GetCursorPosition, env.IsShiftKeyDown = realCursor, realShift
    P.UI, P.RegisterEvent, P.On = real.UI, real.RegisterEvent, real.On
    env.CreateFrame, env.GameTooltip, env.UIParent = real.CreateFrame, real.GameTooltip, real.UIParent
    env.GetFileIDFromPath, env.UISpecialFrames, env.tinsert = real.GetFileIDFromPath, real.UISpecialFrames, real.tinsert
    env.InCombatLockdown, env.C_Timer = real.InCombatLockdown, real.C_Timer
end

print("-- game version: " .. (FOREVER and "WoW Forever" or "retail"))
for _, f in ipairs({ "Stats.lua", "Progress.lua" }) do
    local fn, err = load(FILES[f], "@" .. f, "t", A.env)
    if not fn then error(err) end
    fn("PandyGuildManagement", A.NS)
end
local P = A.PGM
local cap = FOREVER and 60 or 90
check(P.IS_FOREVER == (FOREVER and true or false), "detects the game version")
check(P.MaxLevel() == cap, "level cap is " .. cap .. " (got " .. tostring(P.MaxLevel()) .. ")")
local ov = P:ComputeOverview("all", false)
local labels = {}
for _, l in ipairs(ov.levels) do labels[#labels + 1] = l.label end
print("  level bands: " .. table.concat(labels, ", "))
local wantBands = FOREVER and "60 (max), 50-59, 40-49, 20-39, 10-19, 1-9" or "90 (max), 80-89, 70-79, 50-69, 10-49, 1-9"
check(table.concat(labels, ", ") == wantBands, "level bands fit the cap")
local scored = { score = 2400, short = "Someone" }
if FOREVER then
    check(P:MPlusScore(scored) == nil, "no M+ score on Forever")
    check(P:RaidProgress(scored) == nil, "no raid progress on Forever")
else
    check(P:MPlusScore(scored) == 2400, "M+ score still shows on retail")
    -- Score colours: RaiderIO's scale when it's there, else the game's.
    A.env.C_ChallengeMode = { GetDungeonScoreRarityColor = function() return { r = 1, g = 0.5, b = 0 } end }
    local game = P:ScoreColor(3900)
    check(game[1] == 1 and game[2] == 0.5, "without RaiderIO, the game's colour")
    A.env.RaiderIO = { GetScoreColor = function(score) return 0.9, 0.3, 0.6 end }
    local rio = P:ScoreColor(3900)
    check(rio[1] == 0.9 and rio[3] == 0.6, "with RaiderIO, its colour (pink at the top)")
    A.env.RaiderIO, A.env.C_ChallengeMode = nil, nil
end

-- Forever's professions are Classic ones: one skill line each, skill 1-300.
local ok, why = pcall(function()
    local g = A.g
    local now = BASE + math.floor(T)
    check(P.ProfName(129) == "First Aid", "First Aid has a name")
    check(P.ProfIcon(129) ~= 134400, "...and an icon")
    local function member(n, name, note, online, level, profs)
        local guid = gid(n)
        g.members[guid] = { guid = guid, name = name .. "-" .. REALM, short = name, realm = REALM, rank = "Member",
            rankIndex = 5, level = level, class = "MAGE", note = note, onote = "", online = online,
            lastOnline = now - 86400, prof = profs }
        return guid
    end
    -- One player: an online alt at Alchemy 40 and an offline main at 285.
    -- Another player at 120, and a third who hasn't told us. The guild
    -- roster says 1 for everyone, as Forever's does: skill comes from each
    -- player's own copy (g.skills).
    local main = member(210, "Brewmain", "", false, 60, { { id = 171, rank = 1 } })
    local alt = member(211, "Brewalt", "alt of Brewmain", true, 20, { { id = 171, rank = 1 } })
    local mid = member(212, "Brewmid", "", false, 50, { { id = 171, rank = 1 } })
    local odd = member(213, "Brewodd", "", false, 60, { { id = 171, rank = 285 } })
    g.skills = g.skills or {}
    g.skills[main], g.skills[alt], g.skills[mid] = { [171] = 285 }, { [171] = 40 }, { [171] = 120 }
    P:RebuildAlts()
    local function rowOf(main)
        for _, it in ipairs(P:ProfessionCrafters(171, true)) do if it.main == main then return it end end
    end
    if FOREVER then
        local mainRow = rowOf(main)
        check(mainRow and mainRow.guid == main, "Forever: the higher skill stands for its player, not the online alt")
        check(mainRow and mainRow.onlineAs and mainRow.onlineAs.short == "Brewalt", "...and still says who to ask now")
        local st = P:ProfessionStats()[171]
        check(st and st.skillKnown and st.artisans == 1 and st.activeArtisans == 1, "one artisan (225+), active")
        check(st and st.thin, "...so Alchemy is thin")
        check(P.ProfText(g.members[main]) == "Alchemy 285", "skill follows the name")
        check(P.ProfText(g.members[odd]) == "Alchemy", "...but not the guild roster's rank, which isn't skill")
        -- Skill told for under half the players: no artisan counts yet, so
        -- "0 artisans" never just means "nobody's said".
        local saved = g.skills
        g.skills = { [alt] = { [171] = 40 } }
        local few = P:ProfessionStats()[171]
        check(few and not few.skillKnown, "skill from too few players doesn't count artisans")
        check(P.ProfText(g.members[alt]) == "Alchemy 40", "...but still shows for those who said")
        g.skills = saved

        -- My own skill, read from the game: GetProfessions, or the Classic
        -- skill list without it.
        A.env.GetProfessions = function() return 1, nil, 3 end
        A.env.GetProfessionInfo = function(i)
            if i == 1 then return "Skinning", 0, 150, 225, 0, 0, 393 end
            if i == 3 then return "Cooking", 0, 75, 150, 0, 0, 185 end
        end
        local mine = P.ReadMySkills()
        check(mine and mine[393] == 150 and mine[185] == 75, "my skill, from GetProfessions")
        A.env.GetProfessions, A.env.GetProfessionInfo = nil, nil
        local lines = { { "Professions", true }, { "Skinning", false, false, 160 }, { "Mining", false, false, 90 },
                        { "Defense", false, false, 300 } }
        A.env.GetNumSkillLines = function() return #lines end
        A.env.GetSkillLineInfo = function(i) return (table.unpack or unpack)(lines[i]) end
        mine = P.ReadMySkills()
        local count = 0
        for _ in pairs(mine or {}) do count = count + 1 end
        check(mine and mine[393] == 160 and mine[186] == 90 and count == 2, "...or the Classic skill list, professions only")
        -- Kept, and told to the guild.
        P:SyncMySkills(true)
        run(30)
        check(g.skills[gid(10)] and g.skills[gid(10)][393] == 160, "my skill is kept")
        check(B.g.skills and B.g.skills[gid(10)] and B.g.skills[gid(10)][393] == 160, "...and the guild learns it")
        local u = g.skillU[gid(10)]
        P:SyncMySkills(true)
        check(g.skillU[gid(10)] == u, "the same skill again isn't a change")
        lines[2][4] = 161
        P:SyncMySkills()
        run(5)
        check(g.skillU[gid(10)] > u and B.g.skills[gid(10)][393] == 160, "a skill-up is kept now, sent later")
        run(300)
        check(B.g.skills[gid(10)][393] == 161, "...within five minutes")
        A.env.GetNumSkillLines, A.env.GetSkillLineInfo = nil, nil
        -- A member can only speak for their own character.
        TR.PGM.SyncSend(false, "1L", gid(40), BASE + math.floor(T), "171:300")
        TR.PGM.SyncSend(false, "1L", gid(14), BASE + math.floor(T), "171:300")
        run(10)
        check(g.skills[gid(40)] and g.skills[gid(40)][171] == 300, "a member's own skill is taken")
        check(not g.skills[gid(14)], "...but not what they say about someone else")
        g.skills[gid(10)], g.skills[gid(40)] = nil, nil
        check(P.SkillTier(285) == "Artisan" and P.SkillTier(150) == "Journeyman" and P.SkillTier(75) == "Apprentice",
            "skill tiers")

        -- The recipe index: no parent line, so the profession is the line.
        A.env.PandyGuildDB.recipes = nil
        TRADE = {
            ids = { 2330, 2332, 3170 },
            info = { [2330] = { name = "Minor Healing Potion" }, [2332] = { name = "Minor Rejuvenation Potion" },
                     [3170] = { name = "Elixir of Lion's Strength" } },
            prof = { [2330] = { professionID = 171 }, [2332] = { professionID = 171, parentProfessionID = 0 } },
            item = { [2330] = 118, [2332] = 2458, [3170] = 2454 },
            base = 171,
        }
        check(P:LearnOpenRecipes() == 3 and P:RecipeCount() == 3, "an open Classic window teaches all its recipes")
        local found = P:FindRecipes("lion")
        check(found[1] and found[1].recipe == 3170 and found[1].line == 171,
            "...even one the game won't place, from the open window")
        local byItem = P:FindRecipes("|cffffffff|Hitem:118::::::::60:::::|h[Minor Healing Potion]|h|r")
        check(#byItem == 1 and byItem[1].recipe == 2330 and byItem[1].line == 171, "...found by item link too")
        -- Forever's server says nobody knows anything, so it isn't asked:
        -- each copy shares what its own character knows.
        LAST_RECIPE_QUERY = nil
        local answered
        P:RecipeCrafters(171, 2330, function(list) answered = list end)
        check(LAST_RECIPE_QUERY == nil and answered and #answered == 0 and not P:CraftersAsking(171, 2330),
            "Forever: who knows a recipe comes from shared lists, not the server")

        -- My Alchemy window: two recipes known, one not.
        local SPELLS = { [2330] = "Minor Healing Potion", [2332] = "Minor Rejuvenation Potion",
                         [3170] = "Elixir of Lion's Strength" }
        for _, cl in ipairs({ A, B }) do
            cl.env.C_Spell = { GetSpellName = function(id) return SPELLS[id] end }
        end
        TRADE.info[2330].learned, TRADE.info[2332].learned = true, true
        A.env.GetProfessions = function() return 1 end
        A.env.GetProfessionInfo = function(i) if i == 1 then return "Alchemy", 0, 120, 150, 0, 0, 171 end end
        local bRec = B.g.members[gid(10)]
        local savedProf = bRec.prof
        bRec.prof = { { id = 171, rank = 1 } }
        B.env.PandyGuildDB.recipeSpells = true   -- B's client has shown recipe ids are spells
        B.env.PandyGuildDB.recipes = nil
        local r0 = KINDS.r or 0
        A.fire("TRADE_SKILL_SHOW")
        run(3)
        local mineK = g.known[gid(10)] and g.known[gid(10)][171]
        local ids = mineK and P.RecipeParse(mineK.ids) or {}
        check(#ids == 2 and ids[1] == 2330 and ids[2] == 2332, "my window: the recipes I know are kept, not the others")
        check(A.env.PandyGuildDB.recipeSpells == true, "...and this client's recipe ids are checked against spells")
        -- Ten seconds after the window, behind whatever catch-up is in the queue.
        do
            local waited = 0
            while (KINDS.r or 0) == r0 and waited < 150 do run(5) waited = waited + 5 end
            run(15)
        end
        check((KINDS.r or 0) - r0 == 1, "one profession's list is one message (" .. ((KINDS.r or 0) - r0) .. ")")
        local who = B.PGM:KnownCrafters(171, 2330)
        check(who and #who == 1 and who[1].guid == gid(10), "the guild learns who knows the recipe")
        check(#B.PGM:KnownCrafters(171, 3170) == 0, "...and not a recipe I don't know")
        local found = B.PGM:FindRecipes("rejuv")
        check(found[1] and found[1].recipe == 2332 and found[1].line == 171,
            "a shared list makes its recipes searchable where no window opened")
        local u1 = g.known[gid(10)][171].u
        A.fire("TRADE_SKILL_LIST_UPDATE")
        run(30)
        check(g.known[gid(10)][171].u == u1 and (KINDS.r or 0) - r0 == 1, "the same list again isn't sent again")

        -- A guildie's (linked) window isn't mine.
        A.env.C_TradeSkillUI.IsTradeSkillLinked = function() return true end
        TRADE.info[3170].learned = true
        A.fire("TRADE_SKILL_SHOW")
        run(3)
        check(#P.RecipeParse(g.known[gid(10)][171].ids) == 2, "someone else's window doesn't change my list")
        A.env.C_TradeSkillUI.IsTradeSkillLinked = nil
        TRADE.info[3170].learned = nil

        -- Dropping the profession: the roster says so, and the old list
        -- stops counting.
        bRec.prof = { { id = 186, rank = 1 } }
        check(#B.PGM:KnownCrafters(171, 2330) == 0, "a dropped profession's list doesn't count")
        bRec.prof = { { id = 171, rank = 1 } }

        -- A big profession: 300 recipes, several pieces, each readable alone.
        local big, n = {}, 1263000
        for i = 1, 300 do
            n = n + (i % 7 == 0 and 40 or 3)
            big[i] = n
        end
        local chunks = P.RecipeChunks(big, 200)
        local back, fits = {}, true
        for _, c in ipairs(chunks) do
            if #c > 200 then fits = false end
            for _, id in ipairs(P.RecipeParse(c)) do back[#back + 1] = id end
        end
        check(#chunks > 1 and fits and #back == 300 and back[300] == big[300], "a long list splits into pieces that fit")
        check(#P.RecipeText(big) < 300 * 3, "...about two characters a recipe (" .. #P.RecipeText(big) .. ")")
        check(P.RecipeParse("1.2.zz!") == nil and P.RecipeParse("1..2") == nil, "junk isn't a list")
        TRADE = { ids = {}, info = {}, prof = {}, item = {}, base = 171 }
        for _, id in ipairs(big) do
            TRADE.ids[#TRADE.ids + 1] = id
            TRADE.info[id] = { name = "Recipe " .. id, learned = true }
            TRADE.prof[id] = { professionID = 2939, parentProfessionID = 171 }
        end
        -- One piece goes missing on the way to B: the list isn't used half
        -- heard, and the next one sent is.
        local realFire, dropped = B.fire, 0
        B.fire = function(event, prefix, msg, ...)
            if event == "CHAT_MSG_ADDON" and type(msg) == "string" and msg:sub(1, 2) == "1r" and dropped == 0 then
                dropped = 1
                return
            end
            return realFire(event, prefix, msg, ...)
        end
        r0 = KINDS.r or 0
        A.fire("TRADE_SKILL_SHOW")
        run(40)
        local sent = (KINDS.r or 0) - r0
        check(sent > 1 and sent <= 4, "300 recipes take a few messages (" .. sent .. ")")
        check(#B.PGM:KnownCrafters(171, big[150]) == 0, "a list with a piece missing isn't used")
        B.fire = realFire
        TRADE.ids[#TRADE.ids + 1] = 1270000
        TRADE.info[1270000] = { name = "Recipe new", learned = true }
        TRADE.prof[1270000] = { professionID = 2939, parentProfessionID = 171 }
        A.fire("TRADE_SKILL_SHOW")
        run(150)   -- a catch-up may be ahead of it in the queue
        check(#B.PGM:KnownCrafters(171, big[150]) == 1 and #B.PGM:KnownCrafters(171, 1270000) == 1,
            "...the next whole one is")

        -- A member speaks only for their own character.
        local u = BASE + math.floor(T)
        TR.PGM.SyncSend(false, "1r", gid(40), u, 171, 1, 1, P.RecipeText({ 2330 }))
        TR.PGM.SyncSend(false, "1r", gid(14), u, 171, 1, 1, P.RecipeText({ 2330 }))
        TR.PGM.SyncSend(false, "1r", gid(40), u, 999, 1, 1, P.RecipeText({ 2330 }))
        run(10)
        check(g.known[gid(40)] and g.known[gid(40)][171], "a member's own recipes are taken")
        check(not g.known[gid(14)], "...but not what they say about someone else")
        check(not g.known[gid(40)][999], "...or about a profession that isn't one")

        -- A catch-up brings the lists too.
        local NEWR = newClient(gid(26), "Yinsane")
        for i = 1, 3 do rosterTick() run(60, 1) end
        check(NEWR.g.known and NEWR.g.known[gid(10)] and NEWR.g.known[gid(10)][171], "a catch-up brings the lists")

        bRec.prof = savedProf
        g.known[gid(10)], g.known[gid(40)] = nil, nil
        B.g.known = {}
        A.env.GetProfessions, A.env.GetProfessionInfo = nil, nil
        TRADE = nil
        A.env.PandyGuildDB.recipes = nil
    else
        check(P.ProfText(g.members[main]) == "Alchemy", "retail: names only, no skill")
        local mainRow = rowOf(main)
        check(mainRow and mainRow.guid == alt, "retail: the online character still stands for its player")
        check(not P:ProfessionStats()[171].skillKnown, "retail: no skill counts")
    end
    for _, guid in ipairs({ main, alt, mid, odd }) do g.members[guid] = nil end
    P:RebuildAlts()
end)
check(ok, "Classic professions (" .. tostring(why) .. ")")

print("-- raid difficulties")
do
    local P = A.PGM
    local function label(id) local d = P.LootDiff(id) return d and d[1] or "-" end
    if FOREVER then
        check(label(9) == "40" and label(3) == "10" and label(148) == "20", "Forever: Classic raid ids are named by size")
        check(label(15) == "30", "...and a raid id the game reports is found and named by its size")
        check(label(8) == "-", "...and a dungeon's isn't a raid's")
    else
        check(table.concat(P.LootDiffLabels(), ",") == "LFR,Normal,Heroic,Mythic", "retail: the four, in order")
        check(label(9) == "-" and label(8) == "-", "retail: nothing else is a raid difficulty")
    end
end

print("-- /pgm check")
ok, why = pcall(function()
    A.PGM:ForeverCheck()
    run(4)
    local c = A.env.PandyGuildDB.check
    check(c and c.groupFinder and not c.groupFinder.error and c.professions and not c.professions.error,
        "it records the group finder and professions, with no errors")
    check(c and c.forever == (FOREVER and true or false), "...and which game it is")
    A.env.PandyGuildDB.check = nil
end)
check(ok, "/pgm check (" .. tostring(why) .. ")")

-- The newest tests come last, so what they send and leave behind can't
-- move the timing of the ones above.
print("-- one guild filed twice (the game changed its realm name)")
do
    local P, g = A.PGM, A.g
    local db = A.env.PandyGuildDB
    local first, n = nil, 0
    local twin = { name = g.name, seeded = 900, lastScan = 5000, members = {}, former = {}, notes = {},
        raids = { sessions = {} }, activity = { hours = { [1] = { n = 3 } } } }
    local order = {}
    for guid in pairs(g.members) do order[#order + 1] = guid end
    table.sort(order)
    for _, guid in ipairs(order) do
        n = n + 1
        if n <= 6 then
            first = first or guid
            twin.members[guid] = { guid = guid, short = g.members[guid].short, joined = 1000 }
        end
    end
    twin.members["Player-1-0000F001"] = { guid = "Player-1-0000F001", short = "Gone Since" }
    twin.former["Player-1-0000F002"] = { guid = "Player-1-0000F002", short = "Gone Before", left = 950 }
    twin.log = { { t = 900, kind = "seeded", n = 6 }, { t = 1000, kind = "join", guid = first, name = "Early Bird" } }
    twin.notes[first] = "from the old record"
    -- Shared things: carried only where this record has none at all.
    twin.teams = { oldteam = { id = "oldteam", name = "Old Team" } }
    twin.guildNotes = { oldnote = { title = "Old note", u = 5 } }
    twin.raids.sessions.oldnight = { id = "oldnight", start = 4000 }
    twin.sync = { newest = 4500, teamDel = { gone = 4400 } }
    local kept = { teams = g.teams, guildNotes = g.guildNotes, raids = g.raids, sync = g.sync }
    local hadTeams = next(g.teams or {}) ~= nil
    g.guildNotes, g.raids, g.sync = {}, { sessions = {}, idsDone = true }, { newest = 0 }
    -- A guild of the same name with nobody in common isn't ours.
    local stranger = { name = g.name, seeded = 1, members = { ["Player-9-0000A001"] = { short = "Some One" } },
        former = {}, log = { { t = 5, kind = "join", name = "Some One" } }, notes = {} }
    db.guilds["Twin-Key"], db.guilds["Stranger-Key"] = twin, stranger
    local saved = { log = g.log, seeded = g.seeded, joined = g.members[first].joined, note = g.notes[first],
        hours = g.activity and g.activity.hours and g.activity.hours[1] }
    local copy = {}
    for i, e in ipairs(g.log) do copy[i] = e end
    g.log, g.notes[first] = copy, nil
    local before = #g.log
    local hadSeeded = 0
    for _, e in ipairs(g.log) do if e.kind == "seeded" then hadSeeded = hadSeeded + 1 end end
    local merged = P:MergeGuildRecords()
    if FOREVER then
        local seededNow = 0
        for _, e in ipairs(g.log) do if e.kind == "seeded" then seededNow = seededNow + 1 end end
        check(merged == 1 and db.guilds["Twin-Key"] == nil and db.mergedGuilds["Twin-Key"] == twin,
            "the twin record is folded in and set aside")
        local early = false
        for _, e in ipairs(g.log) do if e.name == "Early Bird" and e.t == 1000 then early = true end end
        check(early and #g.log == before + 2 - hadSeeded and seededNow == 1,
            "...its History is in, with one Started tracking")
        local inOrder = true
        for i = 2, #g.log do if (g.log[i].t or 0) < (g.log[i - 1].t or 0) then inOrder = false end end
        check(inOrder and g.seeded == 900, "...in date order, tracked since the older record began")
        check(g.members[first].joined == 1000 and g.notes[first] == "from the old record",
            "...with join dates and my own notes where there were none")
        check(g.former["Player-1-0000F001"] and g.former["Player-1-0000F001"].left == 5000
            and g.former["Player-1-0000F002"] and g.former["Player-1-0000F002"].left == 950,
            "...and who left, by then or since")
        check(g.guildNotes.oldnote and g.raids.sessions.oldnight and g.sync.teamDel and g.sync.teamDel.gone == 4400,
            "...and guild notes, raid nights and what was deleted, where this record had nothing")
        check(hadTeams and g.teams.oldteam == nil or not hadTeams and g.teams.oldteam ~= nil,
            "...but a table with anything in it is left as it is")
        check(db.guilds["Stranger-Key"] == stranger, "a same-named guild with nobody in common is left alone")
        check(P:MergeGuildRecords() == 0, "...and there's nothing to do a second time")
    else
        check(merged == 0 and db.guilds["Twin-Key"] == twin, "retail keeps same-named records apart (realms are real there)")
    end
    g.log, g.seeded, g.members[first].joined, g.notes[first] = saved.log, saved.seeded, saved.joined, saved.note
    g.teams, g.guildNotes, g.raids, g.sync = kept.teams, kept.guildNotes, kept.raids, kept.sync
    if g.activity and g.activity.hours then g.activity.hours[1] = saved.hours end
    g.former["Player-1-0000F001"], g.former["Player-1-0000F002"] = nil, nil
    db.guilds["Twin-Key"], db.guilds["Stranger-Key"], db.mergedGuilds = nil, nil, nil
end

print("-- away notices")
do
    local me, other = gid(13), gid(11)
    check(A.PGM:AwayOf(me) == nil, "nobody is away to begin with")
    check(C.PGM:SetAway(other, 7) == nil, "a member can't say someone else is away")
    check(C.PGM:SetAway(me, 10, "moving\thouse") == true, "...but can say so for themselves")
    local a = C.PGM:AwayOf(me)
    check(a and a.note == "moving house" and a.till > C.PGM.Now() + 9 * 86400, "with a reason, until a day")
    check(C.PGM.AwayText(a):find("^Away until %d+ %a+: moving house$") ~= nil, "...in words (" .. C.PGM.AwayText(a) .. ")")
    run(20)
    for _, c in ipairs({ A, B, D }) do
        local got = c.PGM:AwayOf(me)
        check(got and got.note == "moving house" and got.till == a.till, c.name .. " hears of it")
    end
    check(#A.PGM:AwayList() == 1 and A.PGM:AwayList()[1].guid == me, "the list of who's away has them")
    -- An officer for someone else; and back again.
    check(A.PGM:SetAway(other, 3) == true, "an officer says someone else is away")
    run(20)
    check(C.PGM:AwayOf(other) ~= nil and #C.PGM:AwayList() == 2, "...and everyone hears that too")
    check(C.PGM:SetAway(me, 0) == true and C.PGM:AwayOf(me) == nil, "back: no longer away")
    run(20)
    check(A.PGM:AwayOf(me) == nil and B.PGM:AwayOf(me) == nil, "...for everyone")
    -- One that's run out isn't away any more.
    A.g.away[other].till = A.PGM.Now() - 5
    check(A.PGM:AwayOf(other) == nil, "a notice that's run out is over")
    A.PGM:SetAway(other, 0)
    run(20)
    check(#C.PGM:AwayList() == 0, "nobody is away at the end")
end

print("-- invite a team")
do
    local P, g = A.PGM, A.g
    -- Nothing here is for the guild: no messages, and the same members every run.
    local shared = P.opt("syncEnabled")
    P.setOpt("syncEnabled", false)
    local t = P:CreateTeam("Invite Test")
    local picked, was = {}, {}
    local sorted = {}
    for guid in pairs(g.members) do sorted[#sorted + 1] = guid end
    table.sort(sorted)
    for _, guid in ipairs(sorted) do
        local rec = g.members[guid]
        if guid ~= gid(10) and #picked < 7 and #(P:GroupOf(guid) or {}) <= 1 then
            picked[#picked + 1] = guid
            was[guid] = { rec.online, rec.mobile }
            rec.online, rec.mobile = #picked <= 6, false
            P:AddToTeam(t.id, guid)
        end
    end
    P:SetSpot(t.id, picked[6], nil, "bench")
    local sent = {}
    local savedParty = A.env.C_PartyInfo
    A.env.C_PartyInfo = { InviteUnit = function(name) sent[#sent + 1] = name end,
        ConvertToRaid = function() A.env.IsInRaid = function() return true end end }
    A.env.UnitIsGroupLeader = function() return true end
    local plan = P:TeamInvitePlan(t.id)
    check(#plan.invite == 5 and #plan.missing == 1, "the plan: five online, one not, the bench left out ("
        .. #plan.invite .. ", " .. #plan.missing .. ")")
    local n, line = P:InviteTeam(t.id)
    check(n == 4 and #sent == 4 and line:find("1 more") and line:find("Not online"), "alone: four invites, and what's left (" .. line .. ")")
    n = P:InviteTeam(t.id)
    check(n == 1 and #sent == 5, "again: the fifth, not the four still deciding")
    n, line = P:InviteTeam(t.id)
    check(n == 0 and line:find("invite waiting"), "...and then nobody twice")
    -- Someone on an alt: the alt is invited.
    local spot, alt
    for _, guid in ipairs(sorted) do
        local group = P:GroupOf(guid) or {}
        if not spot and #group > 1 and not t.members[guid] then
            local mine = false
            for _, other in ipairs(group) do if other == gid(10) or t.members[other] then mine = true end end
            if not mine then
                spot = guid
                for _, other in ipairs(group) do if other ~= guid then alt = alt or other end end
            end
        end
    end
    local onAlt = false
    if spot then
        for _, other in ipairs(P:GroupOf(spot)) do
            was[other] = { g.members[other].online, g.members[other].mobile }
            g.members[other].online, g.members[other].mobile = other == alt, false
        end
        P:AddToTeam(t.id, spot)
        plan = P:TeamInvitePlan(t.id)
        for _, it in ipairs(plan.invite) do if it.rec.guid == alt and it.spot.guid == spot then onAlt = true end end
    end
    check(onAlt, "a raider who's on an alt is invited on the alt")
    for guid, w in pairs(was) do g.members[guid].online, g.members[guid].mobile = w[1], w[2] end
    A.env.C_PartyInfo, A.env.UnitIsGroupLeader = savedParty, nil
    A.env.IsInRaid = function() return false end
    -- Gone without a trace: it was never shared.
    for i, tt in ipairs(g.teams) do
        if tt.id == t.id then table.remove(g.teams, i) break end
    end
    P.setOpt("syncEnabled", shared)
end

print("-- news: what's new, and since you were last on")
do
    local P, g = A.PGM, A.g
    local db = A.env.PandyGuildDB
    db.newsSeen = nil
    check(P:WhatsNew() ~= nil and #P:WhatsNew() > 0 and P:NewsDue(), "a new version has something to say, once")
    P:NewsShown()
    check(P:WhatsNew() == nil, "...and then it's been said")
    local n = P:SinceLastOn()
    check(n ~= nil and n.since == g.lastSince, "since: from the last visit, if there was one")
    local keep = { g.lastSince, g.newsFor, #g.log }
    g.lastSince, g.newsFor = P.Now() - 3 * 86400, nil
    local n0 = P:SinceLastOn()
    table.insert(g.log, { t = P.Now() - 86400, kind = "join", name = "Newbie One", class = "MAGE" })
    table.insert(g.log, { t = P.Now() - 86400, kind = "leave", name = "Gone Two", class = "ROGUE" })
    table.insert(g.log, { t = P.Now() - 86000, kind = "maxlevel", name = "Newbie One", class = "MAGE" })
    table.insert(g.log, { t = P.Now() - 9 * 86400, kind = "join", name = "Old News", class = "MAGE" })
    n = P:SinceLastOn()
    check(#n.joined == #n0.joined + 1 and #n.left == #n0.left + 1 and #n.maxed == #n0.maxed + 1 and n.any,
        "...joins, leaves and max levels since then, not before")
    check(P:NewsDue(), "after days away with news, the window is due")
    P:NewsShown()
    check(not P:NewsDue(), "...once")
    for i = #g.log, keep[3] + 1, -1 do table.remove(g.log, i) end
    g.lastSince, g.newsFor = keep[1], keep[2]
end

print(("\n%d passed, %d failed"):format(passes, failures))
