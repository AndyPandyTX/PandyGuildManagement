-- Core.lua: namespace, saved data, the "G" sync record, and the small
-- helpers every other file uses.
--
-- The group finder, part of Pandy Guild & Groups (PGM) since 0.9.0 and
-- loaded after all of PGM's files. It was written as a module and still uses
-- only the functions PGM's README lists as stable: roster, alts, teams,
-- scores, window and guild sync. All guild traffic is one PGM record letter, "G",
-- with a sub-type in the second field (see DESIGN.md for the table).
--
-- Everything the game hands us goes through PGM.Plain first, as in PGM: a
-- Secret Value becomes nil, and nothing secret is compared or saved.

local ADDON, NS = ...
local PGM = PandyGuildManagement

local G = {}
NS.G = G
PandyGuildGroups = G

G.NAME = "Guild group finder"
G.VERSION = (C_AddOns and C_AddOns.GetAddOnMetadata(ADDON, "Version")) or "dev"
G.PGM = PGM

-- Built into Pandy Guild & Groups (loaded after all of its files), so the
-- module hooks are always there and the API always matches. Registering only
-- lists /pgg under /pgm help.
PGM.RegisterModule({ name = G.NAME, version = G.VERSION, api = 1, slash = "/pgg" })

local P = PGM.Plain
local SEP = "\031"

-- Roles, as one letter on the wire and PGM's role names on screen.
G.ROLES = { "T", "H", "D" }
G.ROLE_KEY = { T = "TANK", H = "HEALER", D = "DPS" }
G.ROLE_OF = { TANK = "T", HEALER = "H", DAMAGER = "D", DPS = "D" }

-- What a post can be, with the size and roles it starts from.
G.KINDS = { "M", "R", "D", "O" }
G.KIND_LABEL = { M = "Mythic+", R = "Raid", D = "Delve", O = "Other" }
G.KIND_ICON = {
    M = "Interface\\Icons\\INV_Relics_Hourglass",
    R = "Interface\\Icons\\Achievement_Boss_Ragnaros",
    D = "Interface\\Icons\\INV_Misc_Map_01",
    O = "Interface\\Icons\\INV_Misc_GroupNeedMore",
}
G.KIND_SIZE = { M = 5, R = 20, D = 5, O = 5 }
G.KIND_NEED = { M = { T = 1, H = 1, D = 3 }, R = { T = 2, H = 4, D = 14 }, D = { T = 1, H = 1, D = 3 },
                O = { T = 1, H = 1, D = 3 } }

-- The sizes a raid can be picked at on Post a group (Forever only).
G.RAID_SIZES = nil

-- WoW Forever has no Mythic+ or delves: "M" posts are plain dungeons there
-- (the wire letter stays, as Forever never talks to retail). Raids go up to
-- 40 (what a listing with no size is taken for) and are posted at 10, 20
-- or 40, and quest groups get a kind of their own ("Q"; a copy
-- that doesn't know it reads it as Other). In browsing, quests sit with
-- Other, under Custom.
if PGM.IS_FOREVER then
    G.KINDS = { "M", "R", "Q", "O" }
    G.KIND_LABEL.M = "Dungeon"
    G.KIND_ICON.M = "Interface\\Icons\\INV_Misc_Key_14"
    G.KIND_LABEL.Q = "Quest"
    G.KIND_ICON.Q = "Interface\\Icons\\INV_Scroll_03"
    G.KIND_SIZE.Q = 5
    G.KIND_NEED.Q = { T = 1, H = 1, D = 3 }
    G.KIND_SIZE.R = 40
    G.RAID_SIZES = { 10, 20, 40 }
end

-- The size Post a group starts a kind at: the first raid size where there's
-- a choice, the kind's usual size otherwise.
function G.FormSize(kind)
    return kind == "R" and G.RAID_SIZES and G.RAID_SIZES[1] or G.KIND_SIZE[kind]
end

-- The browse category a kind shows under: its own, or Other's.
function G.BrowseKind(kind)
    return kind == "Q" and "O" or kind
end

-- The roles a group of this kind and size starts from. On Forever a raid's
-- scale with its size (a 40 wants 4 tanks and 8 healers); retail keeps the
-- table above.
function G.KindNeed(kind, size)
    local base = G.KIND_NEED[kind] or G.KIND_NEED.O
    size = tonumber(size)
    if kind ~= "R" or not PGM.IS_FOREVER or not size or size <= 5 then return base end
    local t = math.max(1, math.floor(size / 10 + 0.5))
    local h = math.max(1, math.floor(size / 5 + 0.5))
    return { T = t, H = h, D = math.max(0, size - t - h) }
end

-- When the window opens on Groups by itself, each one a choice: listing a
-- group (on My group), applying to one, and opening Blizzard's Group Finder
-- to browse (both on Browse).
G.OPEN_ON = {
    { "list", "Listing", "Listing a group in the Group Finder opens Groups on My group, to watch who applies." },
    { "apply", "Applying", "Applying to a group (here, in the Group Finder or in OAK) opens Groups on Browse." },
    { "browse", "Browsing", "Opening Blizzard's Group Finder opens Groups on Browse beside it." },
}
-- Forever's vanilla-style window has no browse list to open beside.
if PGM.IS_FOREVER then table.remove(G.OPEN_ON, 3) end

local DEFAULTS = {
    ping = true,
    pingKinds = { M = true, R = true, D = true, Q = true, O = true },
    roles = {},             -- roles I'll play; empty means "my spec's"
    guildFirst = 5,         -- minutes before Find PuGs lights up
    shareListing = true,    -- post my Group Finder listing to the guild
    openOn = { list = true, apply = true, browse = true },   -- see G.OPEN_ON
    looking = false,        -- "I'm up for a group"
    lookingKinds = { M = true, R = false, D = not PGM.IS_FOREVER, Q = false, O = false },
    freeMaxOnly = not PGM.IS_FOREVER,   -- Forever: most of the guild is still levelling
    freeAddonOnly = false,
    keysSort = "level",
    keysReverse = false,
    keysOnline = true,
    keysPinMine = false,    -- Mine first (was keysMineFirst, on by default)
    -- Tell the guild: {key} is the keystone link (or what the group is),
    -- {needs} the roles still open, {name} your character.
    announce = "{key} - needs {needs}. Whisper me to join!",
    -- What Apply whispers to a group's leader (WoW Forever, which has no
    -- applications). Empty means G.APPLY_WHISPER.
    applyWhisper = "Hi! {level} {class} {role} here for {what}. Invite please!",
    -- The Whispers window (WoW Forever): open it by itself when someone
    -- new whispers while my group is listed. whisperPos is where it was
    -- dragged to.
    whisperOpen = true,
    -- LFG chat's filters (WoW Forever only).
    -- post and channel: the saved line to send, and the channel's name.
    chat = { dungeons = true, raids = true, other = true, trade = true, lfg = true, fits = false,
             post = "", channel = "" },
    -- The Groups page's Browse filters (playstyle unset means any).
    board = {
        guildFirst = true, guildOnly = false, scheduled = true, sort = "newest",
        minRating = 0, skip = {},   -- skip: dungeons unticked in the list
        fitsMe = false, hideDeclined = true, brez = false, lust = false,
        needTank = false, needHealer = false, needDps = false, hasTank = false, hasHealer = false,
        hideOce = false, hideLatam = false,
    },
}

local function fillDefaults(dst, src)
    for k, v in pairs(src) do
        if type(v) == "table" then
            if type(dst[k]) ~= "table" then dst[k] = {} end
            fillDefaults(dst[k], v)
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
end

-- ============================================================
-- SAVED DATA
-- ============================================================

function G.opt(key)
    return PandyGuildGroupsDB and PandyGuildGroupsDB.settings[key]
end

function G.setOpt(key, value)
    PandyGuildGroupsDB.settings[key] = value
end

-- On or off. PGM's Settings can switch the group finder off; this is read
-- wherever work happens (sending, receiving, events, timers, Blizzard
-- hooks, the pages), because it can change while the game is running.
function G.IsOn()
    return not (PandyGuildGroupsDB and PandyGuildGroupsDB.off)
end

-- This guild's saved table, filed under PGM's guild key.
function G.DB()
    local key = PGM.GuildKey()
    if not (key and PandyGuildGroupsDB) then return nil end
    local d = PandyGuildGroupsDB.guilds[key]
    if not d then
        d = { keys = {}, sched = {}, closed = {} }
        PandyGuildGroupsDB.guilds[key] = d
    end
    return d
end

-- ============================================================
-- HELPERS
-- ============================================================

-- Text from another player, safe to show and to send: no separators, no
-- escape codes (a "|T" in a note would draw a texture), trimmed to fit.
function G.Clean(text, max)
    text = tostring(text or ""):gsub("[%z\031|]", ""):gsub("^%s+", ""):gsub("%s+$", "")
    if max and #text > max then text = text:sub(1, max) end
    return text
end

-- A stamp from another player, as a number, pulled back to at most five
-- minutes ahead of ours (our clock is the server's), so a bad or hostile
-- clock can't win "newest" for ever. Nil when it isn't a stamp. The same
-- rule as PGM's own sync, whose copy is private to Sync.lua.
G.SKEW = 300
function G.ClampStamp(u)
    u = tonumber(u)
    if not u or u <= 0 then return nil end
    return math.floor(math.min(u, PGM.Now() + G.SKEW))
end

-- "Player-1234-0ABCDEF0" -> "1234-0ABCDEF0": post ids start with it.
function G.GuidTail(guid)
    return guid and guid:match("^Player%-(.+)$")
end

function G.MyName()
    local name, realm = UnitFullName("player")
    name, realm = P(name), P(realm)
    if not name then return nil end
    return name .. "-" .. (realm or (GetNormalizedRealmName and GetNormalizedRealmName()) or "")
end

-- The roster record for "Name-Realm" (or a bare name on our realm): PGM's
-- own lookup, the one sync uses for senders.
function G.RecByName(name)
    return PGM.RecByName(name)
end

-- A member's name, and "alt of Main" when we know it.
function G.WhoText(rec)
    if not rec then return "?" end
    local text = PGM.ColorName(rec)
    local main = PGM:KnownMain(rec.guid)
    local g = PGM.GuildDB()
    local m = main and g and g.members[main]
    if m then text = text .. PGM.Hex(PGM.C.text3) .. "  alt of |r" .. PGM.ColorName(m) end
    return text
end

-- ============================================================
-- REALM REGIONS
-- ============================================================

-- The Americas' realms outside North America (retail). Any other realm in
-- the region is NA, so a new or merged one needs no change here.
local REGION_REALMS = {
    OCE = { "Aman'Thul", "Barthilas", "Caelestrasz", "Dath'Remar", "Dreadmaul", "Frostmourne", "Gundrak",
            "Jubei'Thos", "Khaz'goroth", "Nagrand", "Saurfang", "Thaurissan" },
    BRZL = { "Azralon", "Gallywix", "Goldrinn", "Nemesis", "Tol Barad" },
    MEX = { "Drakkari", "Quel'Thalas", "Ragnaros" },
}
local REGION_OF = {}

-- Names can come with or without their spaces ("TolBarad").
local function realmKey(realm)
    return (realm:gsub("[%s'%-]", "")):lower()
end

for region, realms in pairs(REGION_REALMS) do
    for _, realm in ipairs(realms) do REGION_OF[realmKey(realm)] = region end
end

G.REGION_NAME = { NA = "North American", OCE = "Oceanic", BRZL = "Brazilian", MEX = "Latin American" }
G.REGION_HIDE = { OCE = "hideOce", BRZL = "hideLatam", MEX = "hideLatam" }   -- the board filter for each
local REGION_COLOR = { NA = PGM.C.text3, OCE = PGM.C.blue, BRZL = PGM.C.amber, MEX = PGM.C.amber }

-- Retail's Americas region only: 1 is its number in the game.
function G.ShowsRegions()
    return not PGM.IS_FOREVER and GetCurrentRegion ~= nil and GetCurrentRegion() == 1
end

-- "OCE", "BRZL", "MEX" or "NA" for a realm (nil: ours), or nil where
-- regions don't show.
function G.RealmRegion(realm)
    if not G.ShowsRegions() then return nil end
    realm = realm or (GetNormalizedRealmName and GetNormalizedRealmName())
    return realm and (REGION_OF[realmKey(realm)] or "NA") or nil
end

-- The same for a "Name-Realm" (or a bare name on our realm).
function G.NameRegion(name)
    return G.RealmRegion(name:match("%-(.+)$"))
end

function G.RegionTag(region)
    return region and (PGM.Hex(REGION_COLOR[region]) .. region .. "|r  ") or ""
end

-- ============================================================
-- M+ SCORES
-- ============================================================

-- Each role's square on the game's 64x64 role sheet, in pixels: left,
-- right, top, bottom. Text icons and the pages' role textures both use it.
G.ROLE_SHEET = "Interface\\LFGFrame\\UI-LFG-ICON-PORTRAITROLES"
G.ROLE_COORDS = { T = { 0, 19, 22, 41 }, H = { 20, 39, 1, 20 }, D = { 20, 39, 22, 41 } }

-- Role icons from the role sheet, dimmed for a role that only partly
-- earned a score (RaiderIO's "partial").
function G.RoleIcon(r, dim)
    local coords = G.ROLE_COORDS[r]
    if not coords then return "" end
    return "|T" .. G.ROLE_SHEET .. ":13:13:0:0:64:64:" .. table.concat(coords, ":")
        .. (dim and ":110:110:110" or "") .. "|t"
end

local RIO_ROLE = { tank = "T", healer = "H", dps = "D" }

-- RaiderIO's roles list ({ {"dps","full"}, {"healer","partial"} }) as icons.
local function rioRoles(list)
    local out = ""
    for _, it in ipairs(type(list) == "table" and list or {}) do
        local r = type(it) == "table" and RIO_ROLE[it[1]]
        if r then out = out .. G.RoleIcon(r, it[2] ~= "full") end
    end
    return out
end

local function rioProfile(name, realm)
    if PGM.IS_FOREVER or not (name and RaiderIO and RaiderIO.GetProfile) then return nil end
    realm = ((realm and realm ~= "") and realm or (GetNormalizedRealmName and GetNormalizedRealmName()) or ""):gsub("%s+", "")
    local ok, profile = pcall(RaiderIO.GetProfile, name, realm)
    local mp = ok and type(profile) == "table" and profile.mythicKeystoneProfile
    return type(mp) == "table" and mp or nil
end

-- A character's M+ scores, like RaiderIO shows them: their own, their
-- main's and their warband's, each with the roles it was earned on.
-- live: the score the game itself gives (roster, applicant), preferred.
-- { char = { score, roles }, main = {...}, warband = {...} }; parts may be nil.
function G.Scores(name, realm, live)
    local mp = rioProfile(name, realm)
    local function part(t, fallback)
        local score = tonumber(fallback) or (type(t) == "table" and tonumber(t.score)) or 0
        if score <= 0 then return nil end
        return { score = math.floor(score + 0.5), roles = type(t) == "table" and rioRoles(t.roles) or "" }
    end
    live = tonumber(live)
    return {
        char = part(mp and mp.mplusCurrent, (live and live > 0) and live or nil),
        main = part(mp and mp.mplusMainCurrent),
        warband = part(mp and mp.mplusWarbandCurrent),
    }
end

-- "2650 [D][h]   Main 2900 [T]   Warband 3146 [D]". Main and warband show
-- only when they're higher than the character's own.
-- Empty on Forever, which has no scores.
function G.ScoreLine(s)
    if PGM.IS_FOREVER then return "" end
    local own = s.char and s.char.score or 0
    local function piece(label, p)
        return (label and (PGM.Hex(PGM.C.text3) .. label .. "|r ") or "")
            .. PGM.Hex(PGM:ScoreColor(p.score)) .. p.score .. "|r" .. (p.roles ~= "" and (" " .. p.roles) or "")
    end
    local parts = {}
    parts[#parts + 1] = s.char and piece(nil, s.char) or (PGM.Hex(PGM.C.text3) .. "No M+ score|r")
    if s.main and s.main.score > own then parts[#parts + 1] = piece("Main", s.main) end
    if s.warband and s.warband.score > own then parts[#parts + 1] = piece("Warband", s.warband) end
    return table.concat(parts, "   ")
end

-- The score line for a guild member.
function G.ScoreText(rec)
    if not rec or PGM.IS_FOREVER then return nil end
    return G.ScoreLine(G.Scores(rec.short, rec.realm, PGM:MPlusScore(rec)))
end

-- Score lines in a tooltip, one per kind, for hovering.
function G.AddScoreLines(tooltip, s)
    local function line(label, p)
        if p then
            tooltip:AddDoubleLine(label, PGM.Hex(PGM:ScoreColor(p.score)) .. p.score .. "|r " .. p.roles,
                0.7, 0.73, 0.77, 1, 1, 1)
        end
    end
    line("M+ score", s.char)
    line("Main's", s.main)
    line("Warband's", s.warband)
end

-- A spec's name and icon, by spec id, or nil.
function G.SpecInfo(id)
    id = tonumber(id)
    if not (id and id > 0 and GetSpecializationInfoByID) then return nil end
    local ok, _, name, _, icon = pcall(GetSpecializationInfoByID, id)
    if not ok then return nil end
    return P(name), P(icon)
end

-- "|Ticon|t Balance": a spec as an inline icon and its name.
function G.SpecText(id, name)
    local sname, icon = G.SpecInfo(id)
    sname = sname or name
    if not sname then return nil end
    return (icon and ("|T" .. icon .. ":14:14:0:0:64:64:5:59:5:59|t ") or "") .. sname
end

-- My group as comp slots want it: me first, then everyone else, each
-- { class, role }. Someone with no role yet counts as DPS.
function G.MyComp()
    local _, myClass = UnitClass("player")
    local out = { { class = P(myClass), role = G.MyRole(), spec = G.SpecID(), me = true } }
    for _, m in ipairs(G.GroupNames()) do
        out[#out + 1] = { class = m.class, role = m.role or "D", name = m.name }
    end
    return out
end

-- My spec's role letter (T, H or D), or nil when the game won't say: no
-- spec yet, as on a low-level Forever character.
local function knownSpecRole()
    if not (GetSpecialization and GetSpecializationRole) then return nil end
    local ok, spec = pcall(GetSpecialization)
    spec = ok and P(spec) or nil
    if not spec then return nil end
    local ok2, role = pcall(GetSpecializationRole, spec)
    return G.ROLE_OF[ok2 and P(role) or ""]
end

-- My spec's role letter, or D when the game won't say.
function G.SpecRole()
    return knownSpecRole() or "D"
end

function G.SpecID()
    if not (GetSpecialization and GetSpecializationInfo) then return 0 end
    local ok, spec = pcall(GetSpecialization)
    spec = ok and P(spec) or nil
    if not spec then return 0 end
    local ok2, id = pcall(GetSpecializationInfo, spec)
    return (ok2 and P(id)) or 0
end

-- The roles ticked on Blizzard's Group Finder (its role buttons), as a set,
-- or nil when none are or the game won't say.
function G.FinderRoles()
    local get = C_LFGList and C_LFGList.GetRoles
    if not get then return nil end
    local ok, set = pcall(function()
        local t, out, any = get(), {}, false
        if type(t) ~= "table" then return nil end
        for key, r in pairs({ tank = "T", healer = "H", dps = "D" }) do
            if P(t[key]) == true then out[r] = true any = true end
        end
        return any and out or nil
    end)
    return ok and set or nil
end

-- The roles I'll play: ticked in settings, else on Blizzard's Group Finder,
-- else my spec's.
function G.MyRoles()
    local set, any = {}, false
    for _, r in ipairs(G.ROLES) do
        if G.opt("roles")[r] then set[r] = true any = true end
    end
    if not any then set = G.FinderRoles() or { [G.SpecRole()] = true } end
    return set
end

-- The one role I'm playing now, for my own group's needs: the group's pick
-- for me; else the one role ticked on Blizzard's Group Finder (a level 12
-- druid listed as a tank, with no spec yet to say so); else my spec's; else
-- the scarcest of the roles I'll play.
function G.MyRole()
    local r = G.ROLE_OF[P(UnitGroupRolesAssigned("player")) or ""]
    if r then return r end
    local listed, one = G.FinderRoles(), nil
    for _, x in ipairs(G.ROLES) do
        if listed and listed[x] then
            if one then one = nil break end
            one = x
        end
    end
    if one then return one end
    r = knownSpecRole()
    if r then return r end
    local set = G.MyRoles()
    for _, x in ipairs(G.ROLES) do
        if set[x] then return x end
    end
    return "D"
end

function G.MyIlvl()
    if not GetAverageItemLevel then return 0 end
    local ok, _, equipped = pcall(GetAverageItemLevel)
    equipped = ok and P(equipped) or nil
    return equipped and math.floor(equipped) or 0
end

function G.InGroup()
    return P(IsInGroup()) and true or false
end

function G.GroupSize()
    if not G.InGroup() then return 1 end
    return P(GetNumGroupMembers()) or 1
end

function G.IsLeader()
    if not G.InGroup() then return true end
    return P(UnitIsGroupLeader("player")) and true or false
end

-- "Name-Realm" for each other member of my group.
function G.GroupNames()
    local out = {}
    if not G.InGroup() then return out end
    local raid = P(IsInRaid())
    local n = G.GroupSize()
    local myRealm = (GetNormalizedRealmName and GetNormalizedRealmName()) or ""
    for i = 1, raid and n or (n - 1) do
        local unit = (raid and "raid" or "party") .. i
        local name, realm = UnitName(unit)
        name, realm = P(name), P(realm)
        if name and not P(UnitIsUnit(unit, "player")) then
            local role = P(UnitGroupRolesAssigned(unit))
            local _, class = UnitClass(unit)
            out[#out + 1] = { name = name .. "-" .. ((realm and realm ~= "") and realm or myRealm),
                              role = G.ROLE_OF[role or ""], class = P(class) }
        end
    end
    return out
end

-- Role icons inline in text, when the client has them.
local ROLE_ICON = {
    T = INLINE_TANK_ICON, H = INLINE_HEALER_ICON, D = INLINE_DAMAGER_ICON,
}
function G.RoleText(r, withLabel)
    local key = G.ROLE_KEY[r]
    local col = PGM.ROLE_COLOR[key] or PGM.C.text
    local label = PGM.Hex(col) .. (PGM.ROLE_LABEL[key] or r) .. "|r"
    if ROLE_ICON[r] then return withLabel and (ROLE_ICON[r] .. " " .. label) or ROLE_ICON[r] end
    return label
end

-- "1 Tank  1 Healer  2 DPS" (only what's still needed), or "Full".
function G.NeedText(need, highlight)
    local parts = {}
    for _, r in ipairs(G.ROLES) do
        local n = need and need[r] or 0
        if n > 0 then
            local key = G.ROLE_KEY[r]
            local col = (highlight and highlight[r]) and PGM.C.text or (PGM.ROLE_COLOR[key] or PGM.C.text)
            local icon = ROLE_ICON[r] and (ROLE_ICON[r] .. " ") or ""
            parts[#parts + 1] = icon .. PGM.Hex(col) .. n .. " " .. PGM.ROLE_LABEL[key] .. "|r"
        end
    end
    if #parts == 0 then return PGM.Hex(PGM.C.text3) .. "Full|r" end
    return table.concat(parts, "  ")
end

-- Can anything reach the guild right now?
function G.CanTalk()
    return IsInGuild() and PGM.opt("syncEnabled") ~= false and not PGM.SyncBlocked()
end

function G.WhyNot()
    if not IsInGuild() then return "You're not in a guild." end
    if PGM.opt("syncEnabled") == false then return "Guild sync is off (" .. PGM.NAME .. " > Settings)." end
    return "Addons can't talk to the guild from inside an instance. Try again once you're out."
end

-- Send a "G" record now, or say why it can't go. quiet: don't say.
function G.Send(quiet, sub, ...)
    if not G.IsOn() then return false end
    if not G.CanTalk() then
        if not quiet then PGM.Print(G.WhyNot()) end
        return false
    end
    PGM.SyncSend(false, "1G", sub, ...)
    return true
end

-- Many small rows of one sub-type, packed into as few messages as fit.
function G.SendPacked(bulk, sub, rows)
    if not (G.IsOn() and G.CanTalk()) then return end
    local head = "1G" .. SEP .. sub
    local parts, size = {}, #head
    local function flush()
        if #parts > 0 then PGM.SyncSend(bulk, "1G", sub, table.concat(parts, SEP)) end
        parts, size = {}, #head
    end
    for _, row in ipairs(rows) do
        local piece = table.concat(row, SEP)
        if size + #SEP + #piece > 245 then flush() end
        parts[#parts + 1] = piece
        size = size + #SEP + #piece
    end
    flush()
end

-- Seconds since the weekly reset (keystones from before it are gone).
function G.LastReset()
    local now = PGM.Now()
    local fn = C_DateAndTime and C_DateAndTime.GetSecondsUntilWeeklyReset
    local ok, left = false, nil
    if fn then ok, left = pcall(fn) end
    left = ok and P(left) or nil
    if type(left) ~= "number" then return now - 7 * 86400 end
    return now + left - 7 * 86400
end

-- ============================================================
-- MESSAGES
-- ============================================================

-- Inbound "G" records: handlers[sub](f, sender, rec), with f[3] the first
-- field after the sub-type. Only from guild members in our roster.
G.handlers = {}
PGM.SyncRegister("G", function(f, sender, rec)
    if not (rec and G.IsOn() and G.DB()) then return end
    local h = G.handlers[f[2] or ""]
    if h then h(f, sender, rec) end
end)

local listeners = {}
function G:On(msg, fn)
    listeners[msg] = listeners[msg] or {}
    table.insert(listeners[msg], fn)
end

-- Something changed: tell our files, then repaint PGM's window soon.
function G:Fire(msg, ...)
    if msg ~= "LOADED" and not G.IsOn() then return end
    for _, fn in ipairs(listeners[msg] or {}) do
        local ok, err = pcall(fn, ...)
        if not ok then geterrorhandler()(err) end
    end
    PGM.UI:QueueRefresh()
end

local frame = CreateFrame("Frame")
local events = {}
-- An event this client doesn't have (Forever lacks some retail ones) is
-- skipped, not an error that would stop the file loading.
function G:RegisterEvent(event, fn)
    if C_EventUtils and C_EventUtils.IsEventValid and not C_EventUtils.IsEventValid(event) then return end
    if not events[event] then
        events[event] = {}
        frame:RegisterEvent(event)
    end
    table.insert(events[event], fn)
end
frame:SetScript("OnEvent", function(_, event, ...)
    if event ~= "ADDON_LOADED" and not G.IsOn() then return end
    for _, fn in ipairs(events[event]) do
        local ok, err = pcall(fn, event, ...)
        if not ok then geterrorhandler()(err) end
    end
end)

G:RegisterEvent("ADDON_LOADED", function(_, name)
    if name ~= ADDON then return end
    PandyGuildGroupsDB = PandyGuildGroupsDB or {}
    local db = PandyGuildGroupsDB
    db.guilds = db.guilds or {}
    db.chars = db.chars or {}
    db.settings = db.settings or {}
    db.settings.keysMineFirst = nil   -- replaced by keysPinMine, which starts off
    -- "Open Groups when I list or apply" became a choice per reason.
    if db.settings.autoOpen == false and db.settings.openOn == nil then
        db.settings.openOn = { list = false, apply = false, browse = false }
    end
    db.settings.autoOpen = nil
    -- Group Finder titles can't be read, so the key range filter and key
    -- level sort are gone.
    if type(db.settings.board) == "table" then
        db.settings.board.keys = nil
        if db.settings.board.sort == "level" then db.settings.board.sort = "newest" end
    end
    fillDefaults(db.settings, DEFAULTS)
    G:Fire("LOADED")
end)

-- PGM's events, only while on.
function G:OnPGM(msg, fn)
    PGM:On(msg, function(...)
        if G.IsOn() then return fn(...) end
    end)
end

-- A repeating timer that does nothing while off.
function G.Every(seconds, fn)
    return C_Timer.NewTicker(seconds, function()
        if G.IsOn() then fn() end
    end)
end

-- Start once PGM has read the full roster (everyone's rank and online
-- state are known), or when switched back on after a session that began off.
local started = false
function G.Start()
    local g = PGM.GuildDB()
    if started or not (G.IsOn() and g and g.seeded and PandyGuildGroupsDB) then return end
    started = true
    G:Fire("READY")
end
G:OnPGM("ROSTER", G.Start)

-- For PGM's Settings and /pgg on | off: switch the group finder on or off,
-- at once. Going off, it first closes my guild post (while it may still say
-- so) and gives Blizzard's search box back; then it goes quiet. Coming back
-- on, it starts up as at login if it hadn't yet this session. Either way its
-- pages join or leave PGM's sidebar, so the sidebar is laid out again (if the
-- window has been built; it reads the pages' hidden() when it is).
function G:SetEnabled(on)
    if not PandyGuildGroupsDB then return end
    on = on and true or false
    if on == G.IsOn() then return end
    if on then
        PandyGuildGroupsDB.off = nil
        G.Start()
        G:Fire("POSTS")
    else
        if G.mine and G.CloseMine then G:CloseMine("c") end
        if G.UI and G.UI.ReturnSearchBox then G.UI.ReturnSearchBox() end
        PandyGuildGroupsDB.off = true
    end
    if PGM.UI.frame then PGM.UI:BuildNav() end
    PGM.UI:QueueRefresh()
end

function G:IsEnabled()
    return G.IsOn()
end

-- ============================================================
-- SLASH COMMAND
-- ============================================================

SLASH_PANDYGUILDGROUPS1 = "/pgg"
SlashCmdList.PANDYGUILDGROUPS = function(input)
    local cmd = strtrim((input or ""):lower())
    if cmd == "on" or cmd == "off" then
        G:SetEnabled(cmd == "on")
        PGM.Print("The group finder is " .. (G.IsOn() and "on." or "off. /pgg on turns it back on."))
        return
    end
    if not G.IsOn() then
        PGM.Print("The group finder is off. /pgg on turns it back on.")
        return
    end
    if cmd == "" or cmd == "groups" then
        PGM.UI:Show("groups")
    elseif cmd == "mine" or cmd == "my" or cmd == "post" then
        G.UI.ShowView(cmd == "post" and "post" or "mine")
    elseif cmd == "free" or cmd == "who" then
        PGM.UI:Show("free")
    elseif (cmd == "keys" or cmd == "key" or cmd == "list") and PGM.IS_FOREVER then
        PGM.Print("WoW Forever has no Mythic+ keystones.")
    elseif cmd == "keys" or cmd == "key" then
        PGM.UI:Show("keys")
    elseif (cmd == "whispers" or cmd == "whisper" or cmd == "w") and G.UI.ToggleWhispers then
        G.UI.ToggleWhispers()
    elseif cmd == "close" and G.CloseMine then
        G:CloseMine("c")
    elseif cmd == "tell" or cmd == "announce" then
        G:Announce()
    elseif cmd == "list" then
        G:ListMyKey()
    else
        PGM.Print("Group finder (" .. PGM.NAME .. " v" .. G.VERSION .. "):")
        PGM.Print("  /pgg - guild groups")
        PGM.Print("  /pgg on | off - switch the group finder on or off")
        PGM.Print("  /pgg mine | post - your group, or the post form")
        PGM.Print("  /pgg free - who's free")
        if not PGM.IS_FOREVER then PGM.Print("  /pgg keys - everyone's keystone") end
        if G.UI.ToggleWhispers then PGM.Print("  /pgg whispers - who's whispered about your listed group") end
        PGM.Print("  /pgg close - close your post")
        PGM.Print("  /pgg tell - tell guild chat about your group")
        if not PGM.IS_FOREVER then PGM.Print("  /pgg list - list your keystone in the Group Finder") end
    end
end
