# Pandy Guild & Groups

A guild manager and group finder for Midnight and WoW Forever, built for big raiding guilds. See your whole guild at a glance, find a group with guildies first, run as many raid teams as you like, track attendance and loot with no setup, and find out when your guild actually plays. Officers' work is shared automatically with everyone running the addon.

Formerly Pandy Guild Management: same addon, and updating keeps all your data.

Type **/pgm** to open it (or **/pgg** for the group finder), click the panda button on the minimap, or use the buttons under the Guild & Communities window. The arrow at the top of the menu collapses it to icons, for a wider page. Drag the corner to resize the window, or shift-drag to scale it.

Bugs, ideas or questions? Join the [Discord](https://discord.gg/tDtNKncGRT).

## Features

**Guild overview**
- Members, active this week, at max level, and a vitality score out of 100
- Class mix, race overview, level spread, activity, ranks, professions and Mythic+ spread
- Joins and leaves per week, where online members are, and CSV export

**Roster**
- Search by name, rank, zone, notes, class, race or profession
- Sortable columns, plus filters for online, max level, mains only, away 30d+ and "has the addon"
- Right-click anyone to whisper or invite, or click to open their profile
- Export what's showing as CSV, in the order shown, or the whole guild
- Away notices: say you're away until a date, or an officer sets it for you; it shows on the roster, teams and profiles

**Group finder**
- Post a Mythic+ key, raid, delve or anything else; guildies ask to join in one click
- See each asker's role, item level, M+ score and whose alt they are, then invite
- Your Group Finder listing goes on the guild board too, and guild groups stand out in Blizzard's windows
- Region tags on Group Finder groups and applicants (NA, OCE, BRZL, MEX), with filters to hide OCE or Latin American groups
- Schedule a group for later, and tell guild chat about it in one click
- Who's Free and everyone's Keystones, at a glance
- /pgg, and it can be switched off in Settings

**Raid teams**
- As many teams as you like, each with a schedule, roles and Core / Trial / Bench status
- Built from the tags in your guild notes, and can be kept in sync with them. Members you remove by hand stay removed.
- Add by name, with guildies' names suggested as you type
- Paste a roster from a spreadsheet (like wowaudit) or CSV, with roles and Core / Trial / Bench
- Invite team: one button invites everyone on the team who's online, on whichever character they're on
- Shows which Midnight raid buffs and utility each team is missing
- Attendance per team, counted only at that team's raids

**Raid attendance**
- Recorded automatically when you're in a raid with enough guildies. Nothing to set up.
- Each night is tagged to the team that showed up
- Alts count for their main

**Loot**
- Raid drops and bonus rolls, recorded as they happen; pulls in MRT's loot history and VoidcoreAdvisor's bonus rolls
- Filter by team, player, boss, difficulty, tier tokens, bonus rolls and more; export and import
- Pick a date range, and sort by any column

**Play-time activity**
- Average and peak online, and the guild's busiest hour of the week
- Average online by hour of day, and a weekday × hour heat map
- For each member: hours played, usual play time and most active day
- Every copy of the addon fills in the hours the others missed

**Alts**
- Found from alt ranks and common guild-note formats ("alt of Natty", "VA/Alt/.../Natty")
- Players link their own characters just by logging into each one, and the whole guild sees it
- Officers can link, unlink or pick a main by hand, and that always wins
- An alt's main shows in front of what they say in chat, and you can keep it out of Trade and General

**Professions**
- Pick a profession and see everyone who has it, counted by player with alts folded in
- See how many crafters were active this week, with thin professions flagged
- Online first, including players who are on another character right now
- Click a name to open the game's recipe view for that person
- **Who can craft...:** search a recipe or shift-click an item to see every guildie who knows it, online first
- A **Guild crafters** panel on Blizzard's profession window lists who in the guild knows the recipe you're looking at

**Guild notes**
- Notes for the whole guild, such as who brings which flasks, food and raid mats
- Everyone with the addon can read them; officers add, change and delete them
- Shows who last changed each note, and when
- Tells you in your own chat when a note is added or changed, also at login, and marks it unread until you open it
- Officers can save a small fix without notifying anyone

**Member profiles**
- Join date, M+ score, raid progress (with RaiderIO installed), professions, teams, notes and their characters
- Last 10 raids, history, and a private note only you can see
- Pick any rank below yours and move them there a rank per click, or remove them, if your rank allows it

**Bulk actions** (officers)
- Kick, promote or demote by rules: time away, rank, level, time in the guild, note text
- Review everyone it picks and untick anyone to spare
- Then press one button or hotkey per batch, several people at a time
- Leaves raid team members alone, and anyone whose alt or main was on recently, unless you say otherwise
- Never kicks or demotes someone who's marked away
- Tells you at login when your promotion rules pick someone

**History**
- Every join, rejoin, leave, promotion, demotion, rename and max-level ding, with filters
- Shows who did it: "demoted by Natty", "removed from the guild by Natty", "invited by Natty", even for changes made while you were offline
- When someone leaves or is removed, lists their characters still in the guild
- Export what's showing, or all of it, as CSV
- A News window: what happened since you were last on, and what's new in each version

## Guild sync

Everyone running the addon shares one set of data, over hidden guild addon messages:

- **Shared:** raid teams, raid nights, alt links, join dates and play-time activity
- **Never shared:** private notes and your settings
- **Only officers can edit** teams, raid nights and alt links. Players can only link their own characters. By default that's the Guild Master and any rank named Officer or Leader, including officer alts and Raid Leadership. The Guild Master can choose a different cut-off rank instead.
- **Checked by every copy:** each copy checks the sender's guild rank before accepting a change, so an edited copy can't push changes.
- **Catches up:** anyone who logs in late gets caught up by an officer who's online, and play-time hours fill in from any copy
- **Light on traffic:** about one message a second, and nothing is sent inside instances

Open **Addon Users** to see who's running it and who needs to update.

## WoW Forever

The same download runs on WoW Forever. Everything above works there too, with a few differences:

- The level cap is 60, so "max level" and the level bands follow that
- There's no Mythic+, so M+ scores, keystones and RaiderIO raid progress are hidden
- The raid-buff checklist is hidden, since it lists Midnight's buffs
- Professions show each character's skill for players running the addon, and the best crafter is the one with the most
- Thin professions are the ones with few active Artisans
- Who can craft and Guild crafters list guildies running the addon, from the recipes they share when they open their profession window
- The group finder posts dungeons, quest groups, and raids of 10, 20 or 40 with roles to match
- Apply opens a whisper to the group's leader with your own message typed in
- While your group is listed, whispers gather in their own window by person, with class and level, and Invite and Reply on each
- Two-word names work everywhere: alt notes, whispers, invites and pasted team lists
- Raid loot is labelled by raid size
- Clicking a crafter opens their profile, since Forever can't show another player's recipes

**LFG Chat** (Forever only)
- Reads LookingForGroup, Trade, World, General and guild chat for LFM, LFG, WTS and WTB
- Sorted under every Forever dungeon and raid, lowest level first, then quests and trade
- Knows the short names people type: "strat ud", "dm e", "sm cath", "krol'dok", "ony"
- Each person's newest line, for 15 minutes; filter by type or your level, or search
- Click a line to whisper, shift-click for /who, ctrl-click to invite
- Keep your own LFM or LFG line and send it to the channel you pick in one click

## Coming from Guild Roster Manager?

With GRM still enabled, click **Import from GRM** in Settings. It brings over alt groups, join dates, rank history and custom notes. Anything you set by hand is kept, and running it again is safe.

## Feedback

Bugs, ideas and questions are welcome on the [Discord](https://discord.gg/tDtNKncGRT) (or type **/pgm discord** in game), or on [GitHub](https://github.com/AndyPandyTX/PandyGuildManagement/issues).
