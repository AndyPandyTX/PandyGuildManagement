# Pandy Guild & Groups

Formerly Pandy Guild Management: same addon, same folder, same saved data.

Bugs, ideas or questions? Join the [Discord](https://discord.gg/tDtNKncGRT)
(or type `/pgm discord` in game).

A guild manager and group finder for Midnight and WoW Forever, built for big
raiding guilds:

- **Guild overview:** class, race, level and activity breakdowns, professions,
  Mythic+ spread and a vitality score for the whole guild
- **Raid teams:** built automatically from the tags in your guild notes, with
  roles, Core/Trial/Bench, raid-buff coverage and per-team attendance
- **Guild sync:** teams, raid nights and alt links shared with everyone running
  the addon, editable only by officers and raid leaders
- **Guild notes:** notes officers write and everyone can read, such as who
  brings which raid mats
- **Alts:** detected from alt ranks, guild-note formats and your own account
- **Raid attendance:** recorded automatically, no setup
- **Play-time activity:** average and peak online, the guild's busiest times,
  and when each member usually plays
- **Away notices:** say you're away until a date (right-click yourself on the
  Roster, or `/pgm away 10 moving house`); officers can set one for anybody.
  It shows on the roster, raid teams and profiles for everyone running the
  addon, and Bulk Actions won't kick or demote someone who's away.
  `/pgm back` clears it.
- **News:** a small window with what's new in this version (once), and what
  happened since you were last on: who joined, left or reached max level,
  rank changes, guild notes you haven't read, who's away, and who your
  promotion rules pick. It opens with the main window after eight hours or
  more away, and `/pgm news` opens it any time.
- **Roster, professions and history:** searchable, sortable, with safe
  promote/demote buttons

Type `/pgm` (or `/pandy`) to open it, click the panda button on the minimap,
or click it in Blizzard's AddOns button there. If the window ever ends up
somewhere you can't drag it back from, `/pgm reset` puts it back in the
middle at normal size.

Drag the grabber in the bottom-right corner to make the window bigger:
longer lists, wider charts. Shift-drag it to scale everything instead (or
use Scale in Settings). Either way the top-left corner stays where it is.

The arrow at the top of the sidebar collapses it to icons, with each page's
name on hover, and gives the page about 160 pixels more width. It stays that
way until you expand it again.

The minimap button can be dragged around the minimap's edge, and minimap
button collectors pick it up. Right-click it for Settings, where it can be
turned off (or `/pgm minimap`). It's also a LibDataBroker launcher, so
Titan Panel, ChocolateBar, ElvUI data texts and other broker displays can
show it, with how many guildies are online.

![Overview](screenshots/01-overview.png)

## Install

**Easiest: [Pandy Guild & Groups on CurseForge](https://www.curseforge.com/wow/addons/pandy-guild-groups).**
Install it with the CurseForge app and it keeps itself up to date. It works
for Midnight and WoW Forever.

**Or by hand, from GitHub:**

1. Open the [latest release](https://github.com/AndyPandyTX/PandyGuildManagement/releases/latest)
   and download `PandyGuildManagement-vX.Y.Z.zip` from **Assets**. Use that
   zip, not GitHub's "Source code" zip (that one is missing the libraries
   the minimap button needs).
2. Unzip it into `World of Warcraft\_retail_\Interface\AddOns\` (or
   `_forever_` for WoW Forever). You should end up with
   `AddOns\PandyGuildManagement\PandyGuildManagement.toc`.
3. Restart WoW, or type `/reload` if it's already running.

To update by hand, do the same with the newer zip, replacing the old folder.
The addon tells you in chat when a guildie has a newer version than yours.
Your data isn't in this folder (it's in WoW's `WTF` folder), so updating
never loses it.

## Pages

**Overview.** The guild at a glance:
- Tiles: members, active this week, at max level, and a vitality score out of 100
- Class mix: all 13 classes, in class colours. Hover a bar to see how many are at max level.
- Race overview: coloured by faction. Hover a race for its average level and class mix.
- Level spread: bands under Midnight's level cap
- Activity: seen this week, last week, this month, away 30-59 days, away 60+ days
- Professions: how many members have each one
- Ranks: members per rank, with how many have been away 30+ days
- Mythic+ spread for max-level members
- Where online members are, by zone
- Joins and leaves per week for the last 8 weeks
- Filter to Everyone, Max level or Active 30d, and to Mains only. Export everything as CSV.

**Roster.** A searchable, sortable list. Search covers name, rank, zone,
notes (yours too), class, race, profession and raid team. `/pgm <name>` opens
a member's profile from chat. Filters for online, max level, mains only
and away 30d+. It shows alts, M+ score and raid attendance; hover a row for
professions and raid teams. Click someone to open their profile; right-click
to whisper or invite. **Export CSV** copies what the search, filters and sort
leave, in the order shown (sort by level for a levelling ladder), or the whole
guild by name for a backup.

![Roster](screenshots/02-roster.png)

**Activity.** When the guild plays, and who plays when:
- tiles for average online, peak online (and when), the busiest time of the
  week, and how many hours have been observed
- a chart of average online by hour of day, and a weekday × hour grid that
  lights up at the busiest times
- each member's hours played, usual play time and most active day
- 7, 30 or 90 days, with alts folded into their main

Every copy notes who's in game every 5 minutes; the mobile app doesn't count.
The guild roster shows everyone's online status, so one copy covers the whole
guild while its player is on. Other copies fill in the hours you're not: each
finished hour is shared once, and logging in fills in any hour of the last 90
days you're missing that another copy has. Whatever one copy can't fill, the
next one asked can, so gaps close over a few logins. Everything is shown in
your local time. Each profile also shows that member's play time.

![Activity](screenshots/04-activity.png)

**Professions.** Pick a profession and see everyone who has it:
- Counted by player (a main and their alts), with how many were active this
  week. Professions with few active crafters are flagged, which is handy for
  recruiting.
- By player, each player shows once, under the character that has the
  profession; their other crafting characters are in the tooltip.
- Online first. If the crafting character is offline but the player is on
  another character, it says "Online as ..." and right-click whispers them
  there.
- Click anyone to open the game's recipe view for them, showing every recipe
  they know and don't. Forever has no such view, so there it opens their
  profile.
- **Who can craft...:** type a recipe name, or shift-click an item into the
  box, and pick a match: everyone in the guild who knows that recipe is
  listed, online first. It's the game's own guild data, so it covers every
  member, not just addon users. Recipes become searchable as profession
  windows are opened (yours, or a guildie's recipe view); only the newest
  expansion's are kept.
- **Guild crafters on the profession window:** whenever you look at a
  recipe in Blizzard's profession window (yours or a guildie's), a panel
  beside it lists the guildies who know it. Click a name to whisper them.
  Click the panel's header to fold it away, or its x to hide it (Settings
  has a "Guild crafters panel" tick to bring it back).

![Professions](screenshots/05-professions.png)

![Guild crafters on the profession window](screenshots/11-guild-crafters.png)

**Notes.** The guild's notes, such as who brings which flasks, food and raid
mats, or the raid rules. Everyone running the addon can read them; officers
see New note, Edit and Delete. Up to 20 notes, each with a title and about
2,000 characters. Each note shows who last changed it and when. An officer's
change reaches everyone online within seconds, and anyone who was offline gets
it in their catch-up when they log in.
- **You're told when one changes:** a line in your own chat ("Guild note
  updated: Raid rules (by Pads)"), and at login for anything that changed
  while you were away. Never in guild chat. Settings turns the line off.
- **Unread notes are marked** in the list and counted on the Notes tab
  until you open them.
- **Don't notify**, beside Save, is for a small fix: it saves without the
  chat line or the unread mark.

**Raid Teams.** Run as many teams as you like:
- Each team has a name, a schedule note and a roster.
- Each member has a role (Tank, Healer or DPS) and a status (Core, Trial or Bench). Click either one to change it.
- Shows the team's makeup and which raid buffs it's missing (Arcane Intellect, Fortitude, Battle Shout and so on).
- Shows each member's attendance at that team's raids only.
- Add people by name (guildies' names pop up as you type), or use "Add my group" during a raid.
- **Invite team:** invites everyone on the team who's online and not on the
  bench, on whichever character they're on, and says who isn't online or is
  away. A party holds five, so once someone has joined, click again: it
  becomes a raid and the rest are invited.
- **Paste list:** copy the cells from a spreadsheet (a wowaudit sheet, for
  example), or paste CSV or flat JSON, one character per line. Any column can
  be the name (`Name` or `Name-Realm`); other columns can give the role
  (Tank, Healer, DPS, or a spec like Resto) and Core / Trial / Bench. You see
  who'd be added or updated, and any names not in the guild, before
  importing. It only adds and updates; nobody is taken off the team.

![Raid Teams](screenshots/06-raid-teams.png)

**Profile.** Shows:
- Race and class, status, join date, M+ score and raid progress
- Professions, and raid teams (with role and attendance)
- Guild and officer notes, plus a private note only you can see
- Escape closes the profile and goes back to the page under it; a second
  Escape closes the window
- Their characters (main and alts), with Link, Unlink and Make main buttons (the main's name fills in from the guild as you type)
- Their last 10 raids, as a strip of boxes
- Their history
- Buttons to add them to a raid team, and, if your rank allows it, a rank picker with Set rank (any rank below yours, one rank per click) and Remove

![Profile](screenshots/03-profile.png)

**History.** Every join, rejoin, leave, promotion, demotion, rename and
max-level ding, with filters.
- **Who did it:** "Zobeast demoted by Nattypandy", "Valarr was removed from
  the guild by Nattypandy", "Seefoo joined the guild (invited by Dazibanu)".
  It comes from the game's own messages while you're online, and from the
  guild event log for anything that happened while you were away.
- **Who they left behind:** when someone leaves or is removed, their
  characters still in the guild are listed ("Still here: Bobalt, Bobbank"),
  in History and in the chat announcement.
- Search finds a name whether they made the change or it happened to them.
- **Export CSV** copies what the search and filters leave, or all of it:
  date, event, name, class, who did it, the ranks, and who they left behind.

![History](screenshots/08-history.png)

**Raids.** Raid nights are recorded automatically when you're in a raid
instance with enough guildies. Each night is tagged to the raid team that
showed up (10 or more of its members). Right-click a night to
retag it, and use "Match past raids" on the Raid Teams page to tag older ones.
Filter by team; a team's view lists its whole roster, so no-shows appear too.

![Raids](screenshots/07-raids.png)

**Loot.** Raid drops and bonus rolls, recorded as they happen and kept on
your account:
- Group-loot winners (with Need, Greed or Transmog) and personal loot, for
  the whole raid, addon or not. Only epic gear, tier tokens and the like.
- Bonus rolls: your own, raid or M+, and everyone else's from the "receives
  bonus loot" line in loot chat.
- Already have MRT or VoidcoreAdvisor? Their loot history and bonus-roll log
  are pulled in at login, so the page starts full. Repeats are dropped.
- Filters that all combine: when, raids or M+, team, boss, difficulty, item
  type (tier tokens, weapons, trinkets, rings and necks, armor), drops or
  bonus rolls, and a search for a player, item or boss. Shortcuts for
  **Mine**, **My bonus rolls** and **Tier tokens**.
- **When:** this week, the last 4 weeks or 3 months, or your own dates:
  **One day**, **From** and **To** list the days that have loot, by month.
- **Sort** by any column: click its heading, and again to flip it. Newest
  first to start with.
- **By player:** items, tier tokens, bonus rolls, raids attended and items
  per raid, with alts counted as their main.
- A drop belongs to the raid night it fell in, so the team filter shows
  that team's raids, even when two teams raid at once.
- Nothing is synced. **Export** what the filters show, in the order shown
  (PGM text for another player's PGM, or CSV for a spreadsheet), and
  **Import** someone's export. Right-click an entry to delete it.

**Addon Users.** Everyone in the guild running Pandy Guild & Groups, with
their version, and who needs to update: one row per player (their main),
with how many of their characters run it. Click a player to see those
characters, or tick "Every character" for the full list. The Roster also
has a "Has addon" filter.

![Addon Users](screenshots/09-addon-users.png)

**Groups, Who's Free and Keystones.** The guild group finder:
- Post a Mythic+ key, a raid or a delve; guildies see it and ask to join in
  one click, and you see each asker's role, item level, M+ score and whose
  alt they are before inviting.
- List in Blizzard's Group Finder and it goes on the guild board too; guild
  groups and guild applicants are marked in Blizzard's own windows.
- Who's Free shows guildies up for a group; Keystones shows everyone's key.
- `/pgg` opens it. Turn it off in Settings or with `/pgg off`.
- The full guide: [Groups/README.md](Groups/README.md).

![Groups](screenshots/12-group-finder.png)

![Who's Free](screenshots/13-whos-free.png)

![Keystones](screenshots/14-keystones.png)

**Bulk Actions.** Kick, promote or demote many members at once, by rules.
Officers only (the same people who can edit raid teams), and only what the
game lets your rank do:
- Make rules for each action: away at least N days (or online within N
  days, for promotions), ranks, level range, days in the guild, text in
  their notes, and the rank to move them to.
- By default a rule leaves raid team members alone, and for kicks and
  demotions anyone whose alt or main was on recently.
- Everyone the rules pick is listed. Untick someone to leave them alone;
  that's remembered.
- Start, confirm, then press the button or its hotkey (Ctrl-Shift-K, or your
  own). Each press runs the next batch, several people at a time. The game
  only allows these from a real click or key press, one press per batch.
- After each press the roster is read again to confirm who was done. Anything
  that didn't take is tried once more, then marked failed. Removals show in
  History as "was removed from the guild".
- A run can be left and resumed. Each press checks everyone still waiting
  again: someone who no longer matches their rule (back online, promoted,
  now on a raid team) is left alone and marked "no longer matches".
- It never lists you, the guild master, or anyone at your rank or above. It
  disarms in combat, when you leave the page and when you close the window.
  Rules aren't shared with the guild.
- A kick rule needs at least one condition (time away, ranks, level, days in
  the guild or note text). One with none would pick everyone below your rank,
  so it picks nobody and says "no condition".

**Settings.** Choose which changes get announced in chat (only to you, never
to guild chat), how many guildies a raid needs to count, window scale, accent
colour, your main, and Mains in chat. Guild sync status and the officer
cut-off live here, as does the GRM import. **Sync now** asks online officers
for anything new; **Full resync** asks for everything again, for a copy that
looks wrong or behind (once every 5 minutes at most).

![Settings](screenshots/10-settings.png)

## Coming from GRM?

With Guild Roster Manager still enabled, open Settings and click **Import from
GRM**. It brings over, for this guild:

- **Alt groups** become alt links, shared with the guild. Officers only.
- **Join dates** fill in "Joined" for everyone. They're shared with the guild
  when an officer imports.
- **Rank history** goes into History as promotions and demotions from before
  this addon was installed.
- **Custom notes** become your private notes, where you don't already have one.

Anything set by hand is kept, and running it again is safe. After that, GRM can
be switched off.

## WoW Forever

The same addon runs on WoW Forever. Everything above works there, except:

- The level cap is 60, so "max level" and the level bands follow that.
- There's no Mythic+, so the M+ score, M+ column and M+ spread are hidden,
  along with RaiderIO raid progress.
- The raid-buff checklist on Raid Teams is hidden, since it lists Midnight's buffs.
- Professions show each character's skill ("Alchemy 285") for players
  running the addon: the guild roster's skill reads 1 for everyone on
  Forever, so each copy reads its own character's and shares it. The best
  crafter is the one with the most skill, and once at least half of a
  profession's players have shared theirs, it counts as thin when few active
  players have Artisan (225+).
- **Who can craft...** and the **Guild crafters** panel list guildies running
  the addon. Forever's server doesn't say who knows a recipe, so each copy
  shares what its character knows whenever one of their profession windows
  opens. Guildies without the addon, or who haven't opened that profession
  since installing it, aren't listed. Recipes others share become
  searchable by name too.
- The group finder posts dungeons instead of Mythic+ keys, quest groups, and
  raids of 10, 20 or 40 (pick one beside Size) with roles to match. There are no delves, keystones or M+ scores, and
  **Find PuGs** opens Looking for Group.
- **LFG Chat** (Forever only, under Groups) reads your chat channels and guild
  chat for LFM, LFG, WTS and WTB lines. It sorts them under each dungeon and
  raid, lowest level first, then quests and other groups, then trade. Each
  person's newest line stays for 15 minutes. Filter by dungeons, raids,
  quests, trade, players looking or your level, or search. Click to whisper,
  shift-click for /who, ctrl-click to invite, right-click for a menu. It
  knows all of Forever's dungeons and raids, the new ones included, by the
  names and short forms people type ("strat ud", "dm e", "krol'dok").
  Along the bottom, type your own LFM or LFG line once, pick a channel (it
  starts on LookingForGroup), and press Send or Enter. The line is kept, so
  you can post it again later without retyping it or making a macro.
- `/pgm check` notes what the game offers the group finder and professions
  pages, in the addon's saved data after a `/reload`. Handy for bug reports.

Guild data stays separate: a Forever guild and a retail guild never share teams,
raid nights or alts.

## Where the data comes from

- **Guild roster:** name, rank, level, class, zone, notes and last online.
- **Communities roster:** race, Blizzard's Mythic+ score and both primary
  professions. This covers every member, whether or not they run this addon.
  It's the same data the guild window's Professions column shows. Its skill
  number isn't real skill on either game, so it isn't used.
- **Each player's own copy (Forever):** their characters' profession skill.
- **RaiderIO (optional):** fills in M+ scores Blizzard didn't give, plus raid progress.

## How alts are found

1. **Your own characters:** any characters on your account in the same guild
   are linked automatically. Your main is the one on a non-alt rank with the
   best M+ score, unless you pick one in Settings. Each character tells the
   guild who its main is, so once you've logged into each of them with the
   addon, everyone sees them linked ("set by the player" on the profile).
   Each character can only speak for itself, and a link only counts once
   the main has run the addon and said who its own main is, so nobody can
   claim someone else's characters. Pick a new main and your other
   characters follow it, even before you log into them again.

   When an officer's link and a player's own disagree (an officer puts
   Aldrimord under Uncleloupy, while Uncleloupy's account says the
   opposite), the officer's wins and the rest of the group follows it.
2. **Guild notes:** all of these name the main:
   - "alt of Natty", "Natty's alt" and "main: Natty"
   - the slash format many guilds use, like "VA/Alt/258/Crafter/Anvar"
   - on an alt rank, just the main's name, like "NattyPandy"

   The name has to be a real guild member.
3. **Alt ranks:** anyone on a rank like "Raider Alts" or "Officer Alt" counts
   as an alt even when no note names the main. Link them by hand to say whose.
4. **By an officer:** link someone from their profile. An officer's link
   always wins, and "Not an alt" overrides the rank and the player's own
   link.

**Mains in chat.** When a guildie's alt talks (guild, officer, party, raid,
whispers, say, yell and channels), their main goes in front of the line in
the main's class colour: "(Natty) on my way". Only on your screen; nothing
sent changes. Turn it off with Mains in chat in Settings, or untick Trade &
General too to keep it to guild, officer, party, raid and instance chat
and whispers.

## Midnight notes

- **Chat is hidden during boss fights and Mythic+ runs.** The game keeps
  chat lines secret from addons then, so Mains in chat leaves them as they
  came. Everywhere else, raid trash and between pulls included, it works.
- **No combat log.** Raid attendance samples the raid group once a minute and at every boss kill.
- **Promote, demote and remove use secure buttons.** You click them and they
  run Blizzard's own `/gpromote`, `/gdemote` and `/gremove`. They're hidden in
  combat, and Remove takes two clicks to confirm.
- **Secret values are skipped.** If the game hides roster or unit data
  (during some instanced content), the addon skips that read and nothing
  hidden is ever saved.
- **Guild notes and the MOTD can't be written by addons.** That's why the
  private note exists.

## Guild sync

Everyone in the guild running the addon shares one set of data, over hidden
guild addon messages.

- **Shared with everyone:** raid teams (members, roles, status, note tags,
  schedule), recorded raid nights, alt links made by officers, the guild's
  notes, and which of their own characters players have linked.
- **Away notices:** a player's own, or one an officer set for them.
- **Never shared:** private notes, settings and your accent colour.
- **Who can edit:** officers only. Everyone else sees shared teams and raid
  nights read-only, with the edit buttons hidden. The one thing anyone can
  share is their own characters' main.
  - By default, "officer" means the Guild Master and any rank whose name
    contains Officer or Leader. That covers Officer, Officer Alt, Event Officer
    and Raid Leadership.
  - The guild master can instead pick a cut-off rank in Settings > Guild sync,
    and that choice is sent to everyone.
- **Enforced by every receiver:** each player's addon checks the sender's rank
  in its own guild roster before applying a change. An edited copy on a
  member's PC can't push changes.
- **Merging:** each change carries a timestamp, and the newest wins, one team
  spot or alt link at a time. If two officers record the same raid night, the
  two records merge into one. A member removed from a team by hand stays
  removed for everyone.
- **Catching up:** a player who logs in says how current they are. An officer
  who's online sends them anything newer. Everyone listening merges that same
  catch-up.
- **Inside instances:** Midnight blocks addon messages there, so changes wait
  and go out once you leave.
- **Message budget:** about one message a second. Small records like alt
  links and join dates are packed several to a message. Bulk sends, such as a
  GRM import or a catch-up, go at low priority, so live edits never wait behind
  them. A first-time catch-up can take a few minutes, and brings the 30 most
  recent raid nights.

## Modules

A module is a separate addon that builds on this one: it lists
`## Dependencies: PandyGuildManagement` in its `.toc` and adds pages to this
window, under a **Modules** heading at the bottom of the sidebar.

- **Register:** `PGM.RegisterModule({ name, version, api = 1, slash })`
  returns false if this copy is older than the API the module needs.
- **Pages:** `UI:AddTab({ id, label, build, refresh, module = true, icon })`.
  `/pgm <id>` opens it. `UI:QueueRefresh()` repaints soon after the
  module's own data changes.
- **Sync:** `PGM.SyncRegister(letter, fn)` claims a record letter and
  `PGM.SyncSend(bulk, "1" .. letter, ...)` sends one on the shared queue.
  The core uses `H V O R E T K M A S P D C J B W Y Z`. `G` is Pandy Guild
  Groups', and `F I L N Q U X` are kept for other modules. Module records
  aren't officer-only, so a module checks its own senders. `PGM.SyncBlocked()`
  says when nothing can go out (inside instances).

Within one `PGM.API` number these keep their names, arguments and results:

| Area | Functions |
|---|---|
| Values | `PGM.Plain`, `PGM.Now`, `PGM.Stamp`, `PGM.Print`, `PGM.Debug`, `PGM.GuildDB`, `PGM.GuildKey`, `PGM.opt`, `PGM.IS_FOREVER`, `PGM.MaxLevel`, `PGM.NameLess`, `PGM.SplitName` |
| Look | `PGM.C`, `PGM.Hex`, `PGM.ClassHex`, `PGM.ClassColor`, `PGM.ColorName`, `PGM.AgoText`, `PGM.Date`, `PGM.ROLE_LABEL`, `PGM.ROLE_COLOR` |
| Members | `PGM:MyGuid`, `PGM:MainOf`, `PGM:KnownMain`, `PGM:IsAlt`, `PGM:GroupOf`, `PGM:FindMember`, `PGM:MPlusScore`, `PGM:ScoreColor` |
| Teams | `PGM:Teams`, `PGM:TeamById`, `PGM:TeamsOf` |
| Officers | `PGM:CanEdit`, `PGM:IsOfficerRec` |
| Events | `PGM:On` with `LOGIN`, `ROSTER`, `TEAMS`, `SYNC` |
| Sync | `PGM.SyncSend`, `PGM.SyncRegister`, `PGM.SyncBlocked`, `PGM.SyncNorm`, `PGM.SyncIsMe`, `PGM.SyncHandlers` |
| Window | `UI:AddTab`, `UI:Show`, `UI:Refresh`, `UI:QueueRefresh`, `UI:MemberMenu`, `UI:OpenProfile`, `UI:Whisper`, `UI:Invite`, the widgets in `UI.W` |

`PGM` is the global `PandyGuildManagement`, and `UI` is `PGM.UI`.

## Not included (yet)

- **Loot tracking.** Midnight doesn't really allow it.
