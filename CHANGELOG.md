# Changelog

## v0.29.0 (2027-01-01)

### New

- An item can take no reserves, so everyone rolls when it drops

## v0.28.3 (2027-01-01)

### New

- Reserves has seven tabs that stay in place: Raid, Pick items, Players, Rules, History, Sheets and Options
- Each type you hard reserve has its own reason, like "repair bots" for greens and blues. So does each single item, in one list under **Rules**. Anything left empty uses the general reason.
- **Start loot** and **End raid** are in the same corner on every Reserves tab. A raid you ended says **Ended**.

### Fixed

- Drops are no longer called out in chat after the raid or its loot run has ended, or outside the sheet's raid
- The last 5 seconds of a roll are always counted down in chat
- Closing a roll when its time is up no longer depends on the server clock either.
- **Assign…**, **Disenchanter**, **Greens and blues**, **DE mats** and the **Options** button open a list of our own. The game's shared menu could fail with a Lua error during a raid.
- Shift-clicking an item links it when chat is already open, and no longer opens the chat box for you. That could leave the chat box with Lua errors.
- A drop called out as hard reserved from PUG Loot gives that item's own reason.
- Names aren't listed as missing from the raid when you aren't in a group.

## v0.28.2 (2026-12-30)

### Fixed

- The Hyjal Summit loot list has Mossmane Groverunner, Valiant's Waistguard and Tome of Tranquilizing Shot, and Chaps of Faded Reverie is under Nythus the Dreambound
- Searching raid loot finds items whose names the game hadn't loaded yet

## v0.28.1 (2026-12-30)

### Fixed

- Loot from a run with no reserve sheet for its raid now reaches the website's Ledger
- A reserve sheet made without the website, or picked in LootReserve, is added to the Ledger once its raid drops something and you leave the group

## v0.28.0 (2026-12-28)

### New

- Hover any button that posts or whispers to read its exact message, and where it goes, before you click.
- The drop list is rebuilt. Rolls show under the item, best first, and names have the full width.
- **Assign…** gives a drop to anyone without a roll. Click a player in the rolls to give it to them instead. Both ask you to confirm.
- **Post loot** links everything that dropped in group chat.
- Save a Discord invite once, and **Discord** posts it in one click for every loot method. **Post rules** and **Post to raid** include it.
- Set the **Disenchanter** and who gets the greens and blues on the PUG Loot page too. **Post rules** names them.
- **DE mats** says what happens to the shards and crystals, and **Post rules** tells the group.

### Fixed

- Closing and reopening a corpse picks its roll back up, instead of leaving the drop on Waiting.
- A drop held up by another roll says which one, and **See roll** takes you there.
- Lists that fit no longer show a scrollbar.

## v0.27.0 (2026-12-27)

### New

- **Give** on the drop list hands an item straight to the only player who reserved it, without a roll.
- **Give**, **Give all** and **Give & record** now ask you to confirm before they hand anything out.
- Limit how many players may reserve an item, for the whole sheet or one item.
- Choose how often one player may reserve the same item, not just whether doubles are allowed.
- Reserve an item for certain classes. Items that name a class are limited to it by themselves.
- Give a class or role extra reserves.
- Put a note on any item, like who a hard reserve is for. It's posted with the item.
- These limits sync with the website, both ways.
- Your rolls open a popup for players using LootReserve, and a LootReserve leader's rolls open one in SideQuest.
- A roll between reservers ends once they've all rolled or passed.
- **History** shows the items you still have to hand over and how long you can trade them. A trade ticks them off.
- Choose a **Disenchanter** on the drop list, then send them items nobody wants or that are marked for disenchant.
- Optional: roll for you when an item you reserved comes up. It's off until you turn it on.
- Optional: whisper players who reserve in chat when someone else reserves their item. It's off until you turn it on.

## v0.26.0 (2026-12-27)

### New

- Reserve in chat while picks are open: `!reserve`, `!cancel`, `!myreserves`, `!reserves` and `!opt out`, in group chat or by whisper to the leader or master looter.
- Give one player extra reserves in Manage picks.
- **Lock picks** under Plan run stops players from taking back a pick. You can unlock one player.
- Set up a run on one page: SR limit, doubles, locked picks, hidden names and a timer, then **Open picks to raid**.
- Mark any item **Hard reserved** or **Disenchant** from the raid's loot list, sorted by boss. It works before there's a sheet.
- Hard reserve or disenchant whole types, now including greens and blues, and give a reason that's posted with them.
- **Usable only** stops players from reserving gear their class can't use.
- Opening and closing picks tells the raid the limits and how to reserve.
- After a pick by whisper, the reply says who else reserved the item.
- See any raid's loot by boss, with or without a sheet.
- Hard reserves get their own line in the instructions, the rules and each boss post, including the ones reserved by type.

### Fixed

- Someone who already won a reserved item is no longer called for the next copy.
- Players using LootReserve can now pick on an Onyxia sheet.
- Whispers, Post instructions, Swap and Remove work when LootReserve collected the picks on your computer. SideQuest takes them over.

## v0.25.0 (2026-12-27)

### New

- **Pick items** under Reserves: click to soft reserve from the raid's loot list. Leaders open and close picks for the whole raid and set hard reserves in the same window.
- Works with the LootReserve addon. Its users can pick on a SideQuest leader's sheet, and SideQuest users can pick when the leader runs LootReserve.

## v0.24.0 (2026-12-24)

### New

- Add PUG Loot for pickup raids, soft-reserve sheets that sync with the website, Loot Council and a searchable Market.
- Guild includes Members, News, Events and Recruiting. Recruiting opens on the selected drive's standings, with activity and lifetime totals below.
- Raids now has a Pulls tab for the latest boss recap. Members can select and post lines without opening Raid Night.
- PUG Loot adds MS > OS, AH Split for auction house receipts, and a Post rules button for raid or party chat.
- Run pickup groups with `/sq pug`. Check rolls, reserves, priorities, bids and eligibility before awarding a drop. PUG awards never spend guild points.
- The PUG drop list names your active sheet and says when a run is not using it. **Use sheet** starts a SoftRes run, or moves an Open roll, MS > OS or MS +1 run onto the sheet and keeps its awards.
- PUG Loot has a **Start SoftRes** button with your sheet's name. If you can't start a run, the page says why at the top.
- Reserves > History shows who got each raid drop, including Gargul awards, hand trades, disenchants and items nobody rolled for.
- Alt-click a bag item to open PUG Loot with it ready to roll.
- During a PUG roll, click any player to give them the item, or choose **Disenchant**, whatever the rolls say. The group is told.
- When your group's leader calls a PUG roll, a window lets you roll **Need** or **Off spec**, or **Pass**. It shows everyone's rolls and who won. Turn it off under **Reserves → Options**.
- Give out several copies of a drop in one PUG roll. The best rolls each win one.
- **Plan run** sets how many reserves late joiners get after the first kill: full, half, 1 or none. The website sheet has the same setting.
- Hard reserve every pattern, crystal, mount or BoE epic with one click, on the sheet or under **Plan run**.
- **Greens & blues to** on the drop list picks one player. **Give all** hands them every unclaimed green and blue.
- **Call HR** tells the group a drop is hard reserved.
- **Post rules** on a SoftRes run also tells players they can whisper `!sr [item link]`, and turns whispers on.
- Players who whisper a reserve get a reply that you have it and will review it.
- **Approve** or **Deny** whispered reserves in one click. The player gets a whisper, with your reason if you add one.
- Post loot history to group chat, in full or only the drops you tick. **Disenchants** shows only those drops.
- Start a soft-reserve sheet in game and it goes on the website with your next `/reload`, link included.
- Officers' website sheets, and the picks players make on them, arrive in game on `/reload`. If picks changed in both places, you choose which to keep.
- **Start loot** on Reserves runs PUG Loot from the open sheet, and PUG Loot links back. Both always use the same sheet.
- Sheets you run sync with the website on their own. That includes raid loot, without **End raid**. **Sheet → Pause sync** stops a sheet.
- **Plan run → Post order** posts the planned bosses and the ones you're skipping.
- **End raid** under Reserves > History closes the run and sends the loot to your website sheet, which shows it by boss.
- Raids > Loot Council queues drops, compares equipped gear, notes and past wins, and lets officers cast advisory votes. Update the whole raid before bidding.
- Crafters opens on Professions, followed by Cooldowns and Search.
- Market shows shared inventory even when nobody has posted an offer. Search by full or partial name, check holders, crafters and auction prices, or open a request draft for the selected item.
- Officers can search and copy loot history with `/sq loothistory`.
- Officers' addons post a short reminder in officer chat when a member hits 60 or is ready for a promotion. `/sq recognition off` stops yours.
- With SideQuestPlane installed, turn on the Plane theme in `/sq options` for a compact header, tabs inside the window and Plane Sans throughout the roster.

### Fixed

- Reserves marks Anara Chillwind, Sylvestris Dusksong, Elder Minderel and Deepscar Matriarch down when the game names the fight differently.
- Shift-clicking a bag item fills the visible PUG Loot item field without a click in the box first.
- Post rules and Post instructions link to the reserve sheet instead of showing its code.
- PUG Loot keeps showing a player's spec after two minutes instead of switching to Unknown.
- PUG Loot waits for the item link before opening a roll. Invalid IDs no longer go to group chat.
- Guild keeps names and classes in separate columns. The class and rank filters cycle back to All.
- Market keeps labels above their fields so prices, quantities and notes no longer overlap.
- The You tab separates guild membership from character links, explains how to link your Forever character by first and last name, and recognizes linked names regardless of capitalization.
- Recruiting shows a selectable `/ginvite` command instead of filling chat, which could block guild invites. Whispers have their own line and stay available for retries until you choose Done or Skip.
- After a recruiting post, whispers get an invite command for 5 minutes instead of 15.

## v0.23.0 (2026-12-22)

### New

- Read the SideQuest Herald from a sealed scroll at login, the minimap envelope or `/sq herald`.

## v0.22.0 (2026-12-15)

### New

- /sq recap shows the last boss pull's recap from SideQuest Companion, so you can tick lines like who stood in what and post them to raid chat

## v0.21.0 (2026-12-11)

### New

- A new Recruiting tab shows all-time recruiting stats, a drive picker, each selected drive's funnel, its daily invites and joins, and a recruiter leaderboard, plus all-time top recruiters
- SideQuest turns on combat logging the moment you enter a raid, so a pull review is ready seconds after a wipe or kill; `/sq log` shows its status, and Options > AddOns > SideQuest Guild can turn it off or extend it to 5-player dungeons

### Fixed

- Officers and the Guild Master can't win a recruitment drive or appear on its leaderboard, matching the site; a recruit they invite says "invited by an officer"
- Console > Payouts' Mail button no longer clips its top edge

## v0.20.1 (2026-11-27)

### Fixed

- The recruiting popup's Invite button sends the guild invite instead of a "protected function" error

## v0.20.0 (2026-11-27)

### New

- Someone you skip in the recruiting popup never pops up again, on any of your characters

## v0.19.1 (2026-11-27)

### New

- Recruitment drive rules say the winner gets 10g, matching the site

## v0.19.0 (2026-11-27)

### New

- After you post a recruiting message, whispers from people outside the guild pop up with an Invite button, and nobody is invited until you click it

### Fixed

- The guild calendar prompt no longer calls an event missing because the holidays loaded before the guild's events

## v0.18.0 (2026-11-16)

### New

- The Bank tab shows how much gold and how many items each player has put into and taken out of the guild bank

### Fixed

- The guild calendar prompt stops asking after every reload for a recruitment drive event SideQuest already saved, and says when a change is an update rather than a missing event

## v0.17.4 (2026-11-13)

### Fixed

- Update calendar edits a moved or wrong-type event in place over two clicks, since WoW: Forever doesn't let an addon delete a guild event, and names a cancelled one for you to delete by hand

## v0.17.3 (2026-11-13)

### Fixed

- Recruitment drives go on the guild calendar as locked Other events, and a drive event already there as Meeting or unlocked is put back right

## v0.17.2 (2026-11-13)

### Fixed

- Update calendar puts site events on the guild calendar as guild events, since WoW: Forever has no guild announcements and refused every one

## v0.17.1 (2026-11-13)

### Fixed

- Update calendar says Added only once the game confirms it, a refusal shows as one line naming the event, and each add starts from a clean slate like the game's own calendar

## v0.17.0 (2026-11-13)

### New

- Every member's save file carries their own export, so SideQuest Companion uploads their sign-ups and directory entry on each /reload or logout, with no officer online

## v0.16.0 (2026-11-13)

### New

- Officers get the site's newest data with a /reload: the addon reads it from SideQuest Companion's own SideQuest_Inbox addon instead of waiting for WoW to close

## v0.15.2 (2026-11-13)

### New

- The Events tab shows a recruitment drive's leaderboard with each inviter's potential recruits and every recruit's status, and keeps the drive listed until it ends

### Fixed

- The Events tab words a recruit with no recorded reason as having left during the week, like the site

## v0.15.1 (2026-11-13)

### Fixed

- The Console's tabs narrow to fit the window, so Debug no longer falls off the end
- Recruitment drives are a contest: whoever brings in the most recruits who stay 7 days wins 1g, and ties each win 1g

## v0.15.0 (2026-11-13)

### New

- Tooltips and the Crafters tab show offline guild crafters, item tooltips show how many guildies want an item, and the Guild tab shows item level from the site (#12)
- The Guild tab shows spec, professions and reputations from the site when a member hasn't logged in (#13)
- Recruitment drives: officers' addons read the guild log so the site knows who invited whom, a drive's start and end go on the in-game calendar, and a new Payouts tab mails inviters their gold

## v0.14.0 (2026-11-08)

### New

- Officers record loot council picks with a one-line reason, and the site posts them in #loot-log

## v0.13.4 (2026-11-08)

### Fixed

- SideQuest no longer gets other addons' /tm macros blocked

## v0.13.3 (2026-11-08)

### Fixed

- Market request notes are cut on a whole character, so the save file stays readable for SideQuest Companion

## v0.13.2 (2026-11-07)

### Fixed

- Import imports what you pasted, Last seen shows Online in green and offline muted, and Debug entries read cleanly

## v0.13.1 (2026-11-07)

### Fixed

- Whisper buttons no longer get other addons' target buttons blocked, and View as has a Back to my view button

## v0.13.0 (2026-11-07)

### New

- Every member gets the site's events from an officer's addon, and the Events tab lists the last 30 days' past events

## v0.12.1 (2026-11-07)

### Fixed

- The Sync tab's calendar says when the site has no upcoming events, instead of waiting for an import that already came

## v0.12.0 (2026-11-07)

### New

- Players outside the guild get a join window, the roster sync reports which ranks are officers, and the guild master gets a Console Debug view with View as

## v0.11.0 (2026-11-07)

### New

- When SideQuest Companion updates the addon while you play, SideQuest says so in game with a Reload now button

### Fixed

- The guild calendar sync stops waiting forever on "Loading the calendar from the server"

## v0.10.1 (2026-11-07)

### Fixed

- Guild member names show again, and Whisper/Invite sit beside Last seen instead of on top of it

## v0.10.0 (2026-11-07)

### New

- Item tooltips and the Market show the auction house price from the guild site, with how many are listed and how fresh it is

## v0.9.1 (2026-11-07)

### Fixed

- On WoW: Forever, Whisper and Invite buttons, Invite signed, turning the party into a raid, guild announcements and shift-clicking items into SideQuest's boxes work again, and a raid leader is recognised as one

## v0.9.0 (2026-11-06)

### New

- Officers can add recruits from the Console's Recruits tab (it fills in your target) and move them through applicant, trial, accepted and declined, and the game offers to put the site's new events on the guild calendar one click at a time

### Fixed

- On WoW: Forever, SideQuest knows each guildmate by first name and surname everywhere, so your professions stay shared, roster rows match the site and whispers reach the right player; plus every guild event shows in the Events tab, Whisper and Invite stop flickering, Market's first fields aren't cut off, and the Roster tab explains Read roster now and stops calling everyone inactive

## v0.8.0 (2026-11-06)

### New

- SideQuest has its own page under Options > AddOns for the minimap button, window scale, reduced motion and what you share with the guild directory, and /sq options opens it

### Fixed

- Officers can start and stop recording from the Console's Raid Night tab or /sq record, see which officers with SideQuest are online and who is already recording, and the course shows what really happened

## v0.7.1 (2026-11-06)

### Fixed

- The Console's Bank tab records the guild bank's item and money log on WoW: Forever when an officer opens the bank, with each entry's real time and no repeats when the bank is opened again
- The minimap button is a standard LibDBIcon button named SideQuest, so minimap button collectors and broker bars list it, and it keeps its place on the rim
- The addon reads the guild roster by itself at login and on changes, so the Guild tab and the website's inactive list fill in without pressing Sweep, and a member with no login on record no longer shows as last seen 1969-12-31
- With no site data yet, the Guild and Events tabs say how to get it instead of 'No members match these filters', the header says how old the site data is, and the Sync tab and /sq export explain that SideQuest Companion uploads the export and loads the site's data by itself

## v0.7.0 (2026-11-06)

### New

- Officers can put the site's upcoming events on the in-game guild calendar with Update calendar on the Console's Sync tab or /sq calendar, and moved or cancelled events come off again

## v0.6.0 (2026-11-06)

### New

- SideQuest records each battleground's final scoreboard and sends it to the website with your next sync

## v0.5.2 (2026-11-05)

### Fixed

- The guild crest in the window's corner shows whole again instead of half hidden under the header painting

## v0.5.1 (2026-11-05)

### Fixed

- Dates show again and the Sync window opens: the addon no longer errors on login, roster updates or export, and a staged import is applied once instead of on every login

## v0.5.0 (2026-11-05)

### New

- The Raids tab is now Events, and each event shows its kind as the website names it (World Boss, PvP, Social, ...)

## v0.4.0 (2026-11-05)

### New

- The window opens 25% bigger, about the size of the game's own windows, and /sq scale makes it bigger or smaller
- Crafters > Professions lists every guildmate's professions by default, with a Profession column; the button narrows it to one and steps back to All

### Fixed

- The window's headings, tabs and title read properly in game instead of as "XE2X80X89" codes, it draws above quest arrows, and the You tab no longer leaves gaps or empty buttons
- Empty Guild, Ledger and Market views say what to do instead of overlapping text or a blank panel, and Enter runs a search

## v0.3.0 (2026-11-05)

### New

- A crest button on the minimap opens the window (drag it to move, /sq minimap to hide it), and the addon list shows the guild crest

## v0.2.0 (2026-10-31)

### New

- The window wears WoW: Forever's own frame, tabs and close button, with the guild site's chambers, ribbons and buttons inside, and a wax seal stamps each finished raid-night step
- The addon applies the import SideQuest Companion stages, at an officer's next login
- The addon keeps a guild directory of every member's professions and skill, character, craft cooldowns, market listings and materials, with Crafters and Market tabs to search it

### Fixed

- Sidequest-sync creates its token file as 0600, so the token is never readable by other users
- The Raid Night tab lists each standby player once

## v0.1.0 (2026-10-30)

### New

- SideQuest guild addon for WoW: Forever (raid recorder, EPGP loot, standings, events, site sync) and the sidequest-sync uploader
- The SideQuest window as a guild sheet for members and a console for officers; roster, crafters, sign-ups, news, raid prep, bank, recruits and announcements; v2 sync; layout-preview renderer

