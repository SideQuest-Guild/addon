# SideQuest Guild

A World of Warcraft: Forever addon for the SideQuest guild. Members use it to see the roster, find crafters, sign up
for events and check their loot points. Officers use it to run raid nights, hand out loot and send the night's record
to [sidequest-guild.com](https://sidequest-guild.com).

![The You tab: your points, your next event, who's online and guild news](docs/screenshots/you.jpg)

These pictures are drawn outside the game from the addon's own code and art, with WoW: Forever's own window frame,
tabs and icons, and made-up guild members. Lighting and a few small details differ in game.

## Install

Install **SideQuest Guild** from [CurseForge](https://www.curseforge.com/projects/1773662) with the CurseForge app, or
download the zip from [GitHub releases](https://github.com/SideQuest-Guild/addon/releases) and unzip it into
`_forever_/Interface/AddOns/`. You should end up with `Interface/AddOns/SideQuest/SideQuest.toc`.

CurseForge and GitHub get the same zip, built by GitHub Actions and signed. [SECURITY.md](SECURITY.md) shows how to
check that a zip you downloaded came from this repo.

[SideQuest Companion](https://github.com/SideQuest-Guild/companion/releases) also installs and updates the addon, and
by default does so on its own, even while WoW is running. The game keeps the old version until you `/reload`; when
Companion has installed an update, SideQuest says so in game with a **Reload now** button.

In game, click the crest on the minimap or type `/sq` to open the window. Drag the crest round the minimap to move it.
If you aren't in the SideQuest guild yet, this opens a single join window instead, with the website and Discord
links and how to ask for an invite; the full window opens automatically once you're a member.
Settings such as the minimap button, window scale and directory sharing are also in the game menu, under
**Options > AddOns > SideQuest Guild** (or type `/sq options`).

## Loot points

Raid loot goes by points. You earn EP (effort points) for raiding: 10 for each boss kill, 10 for the first night the
guild wipes on a boss it hasn't killed, 5 for being there at the start and 5 for staying to the end. Standby earns the
same. You spend GP (gear points) when you win an item, and everyone starts at 100 GP.

Your PR (priority) is your EP divided by your GP. When several people want an item for their main spec, the highest PR
wins it. Both EP and GP shrink by 15% each week, so recent raids count for more than old ones.

The full rules and prices are on the [Ledger page](https://sidequest-guild.com/ledger/).

## For members

<img src="docs/screenshots/guild.jpg" alt="Guild roster with search and filters" width="49%"> <img src="docs/screenshots/ledger.jpg" alt="Points and loot: everyone's EP, GP and PR" width="49%">

| Tab | What it shows |
|---|---|
| You | Your PR and where it ranks, your last four weeks of points, your next event with Going, Maybe and Can't buttons, and who's online. |
| Guild | **Members** lets you search, filter, whisper and invite guildmates. **News** shows announcements and activity. **Events** has signups, roles and past attendance. **Recruiting** opens on drive standings, followed by activity and lifetime totals. |
| Raids | **Reserves** opens the leader's soft reserve sheet. **PUG Loot** runs pickup loot. **Points & Loot** shows standings and recent awards. **Pulls** shows the latest boss recap. Officers also see **Raid Night** and **Loot Council**. |
| Crafters | **Professions** lists skills, recipes and online status, including offline crafters from the site. **Cooldowns** shows who's ready to craft. **Search** finds recipes and professions. |
| Market | **Browse** guild offers and requests, or look up an item to find who has it. **Post & manage** lets you list items, offer to buy them or ask for materials. |

Guild membership and character links are separate. If your character is missing from your points record, open
[Account → Characters](https://sidequest-guild.com/account/#characters). Enter your character's **First name**
and **Last name** as they appear in WoW Forever, then click **Add**. Refresh the guild data in Companion and `/reload`.

Click someone on the Guild tab to see their level, spec, item level, professions, Onyxia attunement, tracked
reputations and cooldowns; whichever of item level, spec, professions and reputations the addon hasn't scanned live
comes from the site's last sync instead, marked "(from Battle.net)" since it can be a few hours stale. Hover any item
to see which guildmates craft, sell, buy or hold it, how many have it on their wishlist, and the guild's lowest
auction-house price if a sync has priced it.

Your event sign-ups are saved to your own export every time you log out, reload, or quit the game. SideQuest
Companion uploads them straight away. Without it, your sign-ups still reach the website the next time an officer
syncs.

During a recruitment drive, invite new players to the guild as usual. Whoever brings in the most recruits who stay 7
days and reach level 10 wins 10g, and ties each win 10g. Who invited whom comes straight from the guild's own event
log, so you don't need the addon to win. Payouts go out a week after the drive ends. **Guild → Events** shows the drive's
leaderboard as of the last site data; "potential" recruits joined and are still inside their 7 days.

When you post a recruiting message in Say, Yell or a numbered channel such as General or Trade (any message of yours
that names the guild or says "recruit"), SideQuest watches your whispers for the next 5 minutes. Each whisper from
someone outside the guild shows in a small popup with what they said and a `/ginvite Name` command.
Click the command to select it, copy it, then press Esc. Open chat yourself with Enter, paste and press Enter to send.
**Done** dismisses that player for the session. **Skip** hides them permanently on all your characters.
Closing the popup just clears it: anyone in it who whispers again shows up again. You only get the popup if your
guild rank can invite.

If you can come to a raid but the group is full, type `/sq standby`. An officer approves it and you earn EP as if you
were there.

SideQuest turns on combat logging for you the moment you enter a raid, so a pull review (replay, deaths, avoidable
damage, boss timeline and coaching notes) is ready seconds after a wipe or kill -- nothing to type. It only switches
the client's own log writer, the same thing typing `/combatlog` does, and never touches a session you started
yourself. Turn it off, or also turn it on for 5-player dungeons, in Options > AddOns > SideQuest Guild, or see its
status with `/sq log`.

Once SideQuest Companion has finished reviewing a pull, it leaves a recap for your next `/reload`: type `/sq recap`
(or open **Raids → Pulls**) to see the boss, the wipe or kill, and a tickable list of what
happened -- deaths, stood-in-fire and similar calls, and anyone falling short on DPS or healing. Tick the ones worth
raising, then **Post to raid** sends them to raid chat (party chat outside a raid, or just prints them locally
solo). Logging back in with a new recap waiting prints a reminder with the `/sq recap` command.

## Soft reserves

Before a PUG raid, its leader builds a soft reserve sheet on the website and shares the link so people can pick which
drops they want. Open **Raids → Reserves → Sheets**, paste the leader's `SQS1:` text there and click **Import**
(or type `/sq sr <the pasted text>`) -- no officer rank needed, since a PUG leader is just a member.

Every page of a sheet has its own tab, and the tabs stay where they are:

| Tab | What's there |
|---|---|
| **Raid** | The bosses in order, who reserved what, and what to post before a pull. |
| **Pick items** | The raid's loot. Reserve items, or hard reserve one. |
| **Players** | Everyone's picks, swaps, extra reserves and whispered requests. |
| **Rules** | How many reserves each, late players, and what's hard reserved and why. |
| **History** | Who got what, and every change to the sheet. |
| **Sheets** | Start, import, share or switch sheets, and the website sync. |
| **Options** | What the addon does on your own screen and in chat. |

**Players** and **Rules** are for whoever runs the loot. **Start loot** and **End raid** stay in the corner on every tab.

**Raid** shows picks by boss, with double reserves marked `x2`. The right column scrolls separately. Under **Check names**,
click **Use** to confirm a suggested match for a sheet entry. Under **No reserve**, whisper one player or
click **Whisper all** to remind everyone who still needs a pick.

**Change order** lets you reorder bosses or skip one with **Not this run** without deleting picks. Use **Hide all**, then
**Include** the bosses you want. Click **Change order** again for the list. A boss folds when you mark it down,
win the encounter or open loot with a known boss drop in that raid. Click its name to see picks again,
or **Undo down** to correct it. Import **Copy for addon** to pick up a changed website plan.

**Start loot** begins a SoftRes run on the open sheet and takes you to PUG Loot. The **Reserves** page brings you back.
A SoftRes run always uses the sheet open in Reserves.

With Companion running, your own sheets stay in step. Raid loot goes to the website on every `/reload` or logout. An officer's website sheets, and the picks players make on them, arrive in game on `/reload`. Kills
and boss order you changed in game are kept. If picks changed in both places, **Sheets** asks you to choose
**Keep mine** or **Use website's**.

Sync is on for every sheet you run. Type `/reload` or log out to send players, SRs, HRs, boss kills, order and
skips. The sheet creator or a guild officer must be signed in to Companion. **Sheets → Pause sync** stops it for
that sheet. Raiders who only hold a copy of the leader's sheet send nothing.
Without Companion, copy the `SQR1:` text under **Sheets** and paste it into **From addon** on the same website sheet.
If the site has newer edits, save your local text, compare both copies and reconcile the changes on the site
before you re-import. A sheet made without the website gets a page there once you've
used it in a raid the website knows and left the group.

**History** has two views. **Loot** shows who got each raid drop and how: the winning roll, a hand trade, or
looted with no roll recorded. It includes awards made in Gargul for the same softres.it raid. Opening a boss's
corpse lists every raid drop on it, so nothing goes missing if nobody awards it. A drop you disenchant is marked
for you if Berkshire is installed. Otherwise click **Mark DE**. **Disenchants** shows only those. **Post all** sends
the list to group chat; tick drops to post only some. **Changes** lists
every edit with its time and character, plus approved whispers, name matches, sync changes, kills SideQuest
detected, and when a loot run starts or ends. Your other saved sheets are under **Sheets**: click **Open** to return
to one. The change log stays on your computer. The loot goes to the website on your next `/reload`, where the sheet
shows it by boss. A loot run with no sheet for its raid gets one of its own for the website's Ledger. **End raid** closes the run and locks the website sheet. Type `/reload` to send it. **Reopen raid** undoes it. The website keeps its own change log under
**Leader tools → History**. Click **Go back** to restore the sheet as it was just before a change. The current version stays in History, so you can reverse that too. The website gets the restored
copy on your next `/reload`. SideQuest keeps the last 300 changes, and up to 20 copies of each sheet.

Before a pull, the leader or master looter can click **Post next** (`/sq sr next`) or **Post SRs**
beside a boss (`/sq sr boss Ancient of Decay`). This posts the boss's soft and hard reserves to the
group without starting a roll. The next boss follows your route and skips hidden or defeated bosses.
If nobody reserved a drop, the call says so. Posting does not advance the route.

Under **Rules**, set what someone gets if they join after the first kill: full reserves, half (rounded up), 1 or
none. With none, they roll MS > OS on items nobody reserved. Players already on the sheet keep their picks. You can also
hard reserve or disenchant every drop of a type there: patterns, crystals and mats, mounts, BoE epics, or greens and blues,
even ones the raid's loot table doesn't list. An item someone already reserved still goes to a roll. **Post rules** tells the group.

Say why in a few words, like "repair bot and flasks". Each type has its own reason, and so does each item you hard
reserved on its own, like "main tank". Anything left empty uses the general reason. Reasons are posted with your
instructions, before each boss and when the item drops.

**Lock picks** stops players from taking back a pick they made in game. You still can.

Everything hard reserved is called out by name. **Post instructions**, **Post to raid** and **Post rules** send a
`HARD RESERVED`, a `FOR DISENCHANT` and a `NO RESERVES, EVERYONE ROLLS` line for the rest of the run, and **Post next** and
**Post SRs** start with that boss's own.

Hover a reserve to inspect it, click to open the item or Shift-click to link it in chat. **Options**
controls tooltip details, group filtering, names in roll calls, the roll window and personal `!sr` replies.

After edits, click **Copy for addon** again on the same SideQuest sheet. Paste into **Raids → Reserves → Sheets**
and click **Import / Update**. This replaces the saved picks for that sheet. A roll already in progress keeps
its original rules. The next roll uses the new picks.

### Pick in game

**Leader:** open **Raids → Reserves → Pick items** (`/sq sr pick`) and choose the raid at the top. Set up the run there
and under **Rules**:

- **SRs each** sets the picks per player. **Per item** is how often one player may reserve the same item: 1 is no
  doubles. A sheet that's already on the website takes its SR limit, and whether doubles are allowed, from there.
- Click **Reservable** beside an item once for **Hard reserved**, twice for **Disenchant**, three times for **No
  reserve**: nobody can reserve it and everyone rolls when it drops. The list on the left jumps to a boss and counts its
  HRs.
- **Players who may reserve the same item**, under **Rules**, stops an item once that many have it. **Extra reserves** gives a role
  or a class 1 to 3 more each. A player's role is the one set in the group, or else what their spec is for.
- The dots beside an item hold its own note, number of players and classes. A note like "main tank first" shows in the
  list and is posted when the item is hard reserved. Items that name a class are limited to it by themselves.
- **Usable only** stops players from reserving armor and weapons their class can't use.
- **Lock picks** stops players from taking a pick back. **Hide names** shows players only their own picks in game.
- The timer closes picks by itself after 3 to 15 minutes.

Then click **Open picks to raid**. That starts a sheet if there isn't one, and tells the raid the limits, how to
reserve and what's hard reserved. Each pick goes straight onto your sheet if it fits. **Close picks** stops changes. Picks
stay open through a `/reload`, and close when you switch sheets, leave the group or hand over the lead.

**In chat:** while picks are open, players without either addon can whisper the leader or the master looter, or type in
party or raid chat. Whoever gets the whisper passes it to the one with the sheet, and the player gets an answer.

| Type | What it does |
|---|---|
| `!reserve [item]`, `!res`, `!sr` | Reserves it. Link it, type part of its name, or add `x2` for two. |
| `!cancel [item]`, `!cancel 2` | Takes back that pick, or your last two. |
| `!myreserves`, `!myres`, `!sr` | Lists your picks and how many you have left. |
| `!reserves [item]` | Says who reserved it. |
| `!opt out`, `!opt in` | You don't want a reserve, or you do after all. |

After a pick, the reply says who else wants the item. To also whisper them when someone reserves it later, turn that on
under **Reserves → Options**. It never happens with **Hide names** on. If the leader runs LootReserve and you whisper a SideQuest master looter, it tells you to whisper the leader instead.

**Winning uses a reserve up.** In a SoftRes run, someone who wins an item isn't called for a second copy unless they
reserved it twice. The sheet still shows every pick. When only one player reserved a drop, the award says `only reserver`.

You can add a pick for anyone under **Players**, whatever these limits say.

**Extra reserves for one player:** under **Players**, click their name or type it under **Player for SR**, then
**Extra SR**. With **Lock picks** on, **Unlock** there lets that one player change their picks.

**Raid loot:** the raid button at the top of **Pick items** shows any raid's drops by boss, even with no sheet and
nobody picking. **Loot** beside the raid of a new sheet opens the same list.

**Players:** the window opens by itself when your leader opens picks. Click **Reserve** or **Remove**, or **No
reserves for me** so the leader stops waiting. To stop it opening by itself, use **Reserves → Options**. You can also
have SideQuest roll for you there when an item you reserved comes up.

**[LootReserve](https://www.curseforge.com/wow/addons/lootreserve) works too, both ways.** Players who have that addon
instead of SideQuest get your open picks in LootReserve's own window. You don't need it yourself: if it's collecting
picks on your computer, the first thing you change, post or open in SideQuest moves them over, with the limits and the
time left, and its players keep picking. If another leader runs LootReserve, you can still
pick in SideQuest, and the raid's picks are saved as a sheet, so tooltips, drop calls and PUG Loot use them. Those
picks are changed in LootReserve until its session ends.

Rolls work across both too. Players with LootReserve get its roll popup when you start a roll, and you get SideQuest's
when their leader starts one. A pass reaches the leader either way.

**No website needed:** use the active sheet, or open `/sq sr` → **Sheets** as leader or master looter,
set a limit of 1–4 SRs per player, pick the raid and click **New sheet**. For a raid the website knows, the sheet gets
its link right away and goes online on your next `/reload`. **Other group** keeps it in the addon,
unless you use it in one of those raids. Under **Players**, click **Post instructions** to turn
on whispers and tell the group how to reserve. A group member can whisper `!sr Dreampiercer`, `!sr 278202`
or an item link. Click **Approve** or **Deny**. The player hears that you got it, then your answer, and a denial can include your reason.
If they typed a name, click **Find item** and choose the match first. Until you open
picks to the raid, nobody can change a pick by whisper alone. If Gargul is loaded, it answers `!sr` too until you turn that off in its settings. **Whispers off** stops new requests. Leaving the group or switching sheets clears the inbox.

You can also Shift-click an item, enter its ID or search by name. Click **Find**, then **Add HR** for
the raid or **Add SR** for the player you named. Filter by player to see all their picks together. Click
**Swap** beside one pick, find the new item and click **Replace**. The old pick stays until the swap succeeds.
Use **Remove** to undo one pick. Importing the same sheet again asks before replacing local edits.

Already using Softres.it? Paste a public raid link on **Reserves** and click **Import**, or type
`/sq sr https://softres.it/raid/…`. Copy the selected guild URL into a browser. Sign in as a member, import
the sheet, then click **Copy for addon** and paste the result back into **Reserves**. WoW cannot fetch the
link itself. The copy does not update when someone changes a pick on Softres.it.

With master loot, only the master looter announces drops. Otherwise the group leader does.
With "Announce reservers when loot drops" checked (on by default), SideQuest posts who
reserved each dropped item to raid chat as it drops, and tells you locally when an epic has no reservers so you know
to open it up for rolls. It only does this inside the sheet's raid, and stops when you end the raid or its loot run.
Hovering a reserved item anywhere also shows who reserved it.

Click **Sheet** to find the sheet link and, if the leader opened a Discord group from the website, its
invite: click it and press Ctrl+C to copy. **Post to raid** puts both in raid chat, and every Whisper button sends them
too.

## Run a pickup group

As group leader or master looter, open **Raids > PUG Loot** (`/sq pug`) and choose a method.
Only the master looter can give out a drop through the loot window. Raiders need only the game.
Guild Loot Council and its points stay separate.

The page has the same tabs for every method, always in the same place:

- **Method**: how the group shares loot. Start here.
- **Roll**: call a roll, see the scores and award the drop. On AH Split this is **Sales**.
- **Rules**: the timer, who gets greens and disenchants, points or priority lists, and your Discord invite.
- **History**: who won what, and what's still to hand over.
- **Options**: where rolls are called, the countdown, the drop list, and answers to your own loot pop-ups.
- **Pot split**: what everyone gets, on AH Split and GDKP.

**Post rules** and **End run** stay in the top right corner. A dimmed tab says why it can't be opened yet.

Select a method, then click **Post rules** to explain it in raid or party chat. Choosing a method alone sends nothing.
Hover any button that posts or whispers to read its exact message and where it goes before you click.
Save a Discord invite under **Rules** and **Post link** there posts it, for every method and every run. **Post rules**
and **Post to raid** include it too. A sheet that has its own invite uses that one.
On a SoftRes run it also tells players they can whisper you `!sr [item link]`, and turns whispers on unless the sheet is locked.

- **Open roll**: highest `/roll` wins.
- **MS > OS**: `/roll` for main spec, `/roll 99` for off spec. Main spec wins first, then highest roll.
  **MS +1** also favors players with fewer main-spec wins before comparing main-spec rolls.
- **AH Split**: start with everyone present. Enter each tradeable drop or check **DE mats** for a drop
  you disenchanted. Sell on the auction house yourself. Leave the amount blank until paid, then **Edit**
  the entry and enter the total after fees. **Pot split** divides receipts among the starting roster.
  Pay players manually. Late sales can still be entered under **Sales** until you start another run. No player bids.
- **SoftRes**: import the guild site's SQS1 export on **Reserves**, match names, then click **Start SoftRes**
  with your sheet's name on PUG Loot. Each reserve gives one roll. Hard reserves stay out. Unreserved drops use **MS > OS**.
  **Call HR** tells the group a drop is hard reserved. If nobody rolls, **Mark for DE** records the decision.
  Hand the item to your enchanter manually.
- **TMB / DFT**: under **Rules**, paste a That's My BIS wishlist JSON export, a DFT sheet export, or one
  `itemID,character,rank,priority` or `itemID,character,rank,wishlist` per line. Priority beats wishlist.
  Lower rank numbers win within each list. Listed players must roll. Rolls break ties at the same rank.
- **Boosted** adds the bonus you set under **Rules** to `/roll`. Winners spend up to 10 bonus points.
- **DKP** starts each player at 100 points. Adjust balances under **Rules**. Bid in group chat with `!bid 25`.
  **GDKP** uses whole gold instead and shows an equal split. Settle trades yourself. Gold bids are disabled
  in North America, Europe and unknown regions.

If you open raid loot before starting a run, click **Use sheet** beside an epic drop to roll by your active
sheet, or **Set up** if you have none. After a reload, click **Resume run** to continue your saved run. This
restores the drop list without starting a roll. The list names your sheet and says when a run is not using
it. **Use sheet** moves an Open roll, MS > OS or MS +1 run onto it and keeps the awards.

During a PUG roll or bid run, open loot to see the drop list. Drag it to move it. **Post loot** links everything that
dropped in group chat. Click a row's button or **Alt-click** its item to start a roll. Rolls list under the item, best
first. As master looter, click a player there to give it to them instead, or use **Assign…** to give any drop to anyone
without a roll. Both ask you to **Confirm**, and chat says it was your choice. After the roll closes, **Alt-Shift-click** gives the
winner the item if master loot allows it. **Ctrl-Shift-click** marks an unclaimed MS > OS drop for DE.
It does not cast a spell or transfer the item. Choose **Rolls** to review a tie or late roll. **Hide**
or right-click an item to dismiss this list. Turn **Drop list** off under **Options** to hide it for the run.

You can also click **Pick drop** to cycle through drops. For manual distribution, enter an
item ID (not the icon ID) or Shift-click a bag item. If you're typing in chat or another field, finish
there first. You don't need to focus the item field. **Alt-click** a bag item to open PUG Loot with it ready to roll.

As master looter, click **Greens & blues to** under **Rules** or on the drop list and pick a player, for repair costs or disenchanting.
**Give all** hands them every green and blue in the window. Reserved items and the one being rolled stay put.

On a SoftRes run, a drop only one player reserved shows **Only reserver** and a **Give** button, so nobody has to roll.
You need to be the master looter and they need to be in range. **Alt-click** the drop to roll it anyway.

**Disenchanter**, in the same two places, picks who gets what nobody wants. Then an item marked for
disenchant, or a roll that closed with nobody on it, shows **Give to DE**. Without one, **Mark DE** sets it aside and you
hand it over yourself. **DE mats** under **Rules** says what happens to the shards and crystals: rolled off, split, kept or
sent to the guild bank. It's kept for the next run. **Post rules** names both players and says where the mats go.

Every button that hands out loot asks first: it changes to **Confirm**, and the second click sends the item.

**Timer**, under **Rules**, cycles through 15, 30, 45 and 60 seconds.
**Start roll** waits for the item link, then posts the rules and time left. Raid leaders and assistants
can switch between raid warning and raid chat under **Options**. Other master looters use group chat.
A roll between reservers, or a tiebreak, ends by itself once everyone in it has rolled or passed.
**Warn again** repeats the call without resetting the timer. The last five seconds count down in chat
unless you turn off **Countdown** under **Options**. **Stop roll** closes early and keeps the results. Check the winner,
class, spec and eligibility. An unknown spec means SideQuest could not confirm it. It does not block a win.

During a run, server rolls up to 10 seconds early or late appear above the scores. Click **Add roll**
to count one and notify the group. The usual eligibility and roll limits apply. A late roll stays with
the closed item until you award it, cancel it, mark it for DE or start a tiebreak. Bids do not qualify.

Identical drops roll together: the row says **Start roll x2** and the two best rolls each win one. For items in
your bags, set the number with the **x1** button. Award the copies one after the other. Nobody wins two from the same roll.

Raiders with the addon get a window when you call the roll. **Need** makes a real `/roll`, **Off spec** a
`/roll 99`, and the window lists everyone's rolls and then the winner. It reads your call in group chat, so
raiders without the addon can still type `/roll`. A pass shows on your board but may not arrive inside a raid.
Bids don't open the window. Turn it off under **Raids → Reserves → Options**.

Use **Roll off tie** for tied winners. **Record win** logs a manual handoff. **Give & record** also requests
a master-loot transfer when the game offers one. Check that the item arrived.

Anything you didn't master loot has to be traded within two hours. **History** counts those down in the Result column. A
trade with the winner ticks the item off, and opening the trade window says what you owe them. If you handed it over
another way, click its row twice.

To overrule the rolls, click any player in the list, then **Award**. **Back** returns to the roll. **Disenchant** sets
the item aside instead and asks you to confirm. Both work before or after the roll closes, tell the group, and
charge no points or bids.

**Options** also controls optional auto loot and can answer your own Group Loot pop-ups: enter an item and choose
Need, Greed or Pass. Choose **Ask** to get the pop-up back. Leaving the group, reloading or opening a guild bid pauses the run. Resume it to keep the same rules
and history. **End run** clears automation. **Reopen run** continues a run you ended by mistake. Starting a new
run replaces this character's last run.

## What the addon shares

SideQuest keeps a record of your character and shares it with the guild automatically: your professions and skill,
your level, class, spec and item level, your craft cooldowns, your Onyxia attunement and the few reputations the guild
tracks, what you sell and want to buy, and the crafting materials in your bags and bank (never gold or gear). That's
how the Crafters and Market tabs work for guildmates who are offline but have run the addon recently; a site sync
fills in the rest -- crafters, item level, spec, professions, tracked reputations and wishlist counts -- for guildies
who are offline or have never installed it, and officers' syncs carry it to the website, where only signed-in guild
members see it.

Turn any part off on the You tab, or with `/sq share <prof|char|cd|market|stock> on|off`. `/sq dir` shows what you
share and how many guildmates the addon has heard from. Open each profession window once so the guild knows your
recipes; skill levels update by themselves.

<img src="docs/screenshots/crafters.jpg" alt="The Crafters tab: every Tailor in the guild with their skill" width="49%"> <img src="docs/screenshots/market.jpg" alt="The Market tab: who sells, holds and asks for an item" width="49%">

### Selling, buying and asking for materials

**Market → Browse** shows offers, requests and a separate list of materials in shared bags and banks.
Stock isn't an offer. Click **View** or search by name, link or ID to see who has the item, who can craft it
and the last known auction price. If nobody shares stock, Browse shows guild wishlist demand when available.
For a partial name, pick the right item from the matches. SideQuest remembers item names and can search
Polestar's Codex when Lookup is enabled. If an item is unknown, shift-click its link or enter its ID.
**Request item** opens a draft in **Post & manage**. Check the quantity and click **Request** to publish it.
Whisper the other player to arrange the trade in game.
Use **Market → Post & manage** or the commands below. Shift-click an item link, enter an item ID or put a name
in quotes in a command.

| Command | What it does |
|---|---|
| `/sq sell <item> <price> [qty] [crafted]` | List something you sell, for example `/sq sell "Bolt of Runecloth" 1g20s 20`. |
| `/sq buy <item> <price>` | Put up a standing offer to buy a material. |
| `/sq request <item> <qty> [price] [note]` | Ask the guild for materials you need. |
| `/sq unrequest <item>` | Take a request down. |

Prices are gold, silver and copper (`1g20s`, `35s`, `80c`) or a plain number of gold (`1.5`). Leave the price off and
buyers whisper you instead. With Auctionator or TradeSkillMaster installed, **Post & manage** suggests a price.

## Battleground scoreboards

When you finish a battleground, SideQuest records the final scoreboard: the map, who won, and every player's kills,
deaths, honor, damage and healing. An officer's next sync carries it to the website, where signed-in guild members
can see match history and guild PvP leaderboards.

## For officers

<img src="docs/screenshots/console-raid-night.jpg" alt="The Raid Night tab: tonight's steps, who's present and standby" width="49%"> <img src="docs/screenshots/console-loot.jpg" alt="The Loot tab: bids ranked by PR with Award buttons" width="49%">

Officers get raid controls under **Raids** and guild administration under **Officers**.
The addon treats you as an officer if your guild rank can edit officer notes. If
your officer ranks can't, pick the lowest rank that should count (the Guild Master is 0, the rank below is 1, and so on)
and run this once:

```
/run SideQuestDB.settings.officerRankIndex = 1
```

### Rank reminders in officer chat

SideQuest posts in `/o` when it sees a New Arrival or Adventurer reach 60. A first roster
scan doesn't announce everyone already at 60. A promotion reminder names the character,
current rank and recommended rank:

- **Adventurer:** New Arrival with First Steps and 14 days in the guild. If the join has
  fallen out of the guild log, the addon counts from the first roster sighting.
- **Seasoned Adventurer:** level 60 with Raid Regular (10 guild raids).

Badges come from the site sync. Officers still promote by hand. The addon checks on
roster sweeps and syncs, waits until combat ends, and limits posts to one per ten minutes.
Online officers coordinate to avoid repeats. `/sq recognition off` stops this account
from posting; `/sq recognition on` turns it back on.

### Running a raid night

Zone into the raid and click **Start recording** under **Raids → Raid Night** (only officers in a
raid instance can; the button says why if you can't). The **Who can record** list below it shows every officer
SideQuest has heard from recently and whether they're already recording, so two officers don't record the same
night by accident -- clicking Start again when someone else is already recording asks you to confirm first.

Then follow the steps:

1. **Check prep** asks the raid to report food, flasks and repairs.
2. **Invite** invites everyone who signed up on the website.
3. **Start raid** gives everyone present 5 EP for being on time. It only unlocks once you're recording.
4. Boss kills and wipes are recorded on their own. A kill gives 10 EP. The first wipe of the night on a boss the guild
   hasn't killed gives 10 EP, once per boss per night.
5. **Loot Council → Open drops** starts one bid and queues the other drops. Use **Queue** to add a bag item by link or ID,
   remove an item or clear the waiting list. Awarding or skipping a drop opens the next one.
   Raiders choose Main, Off, Alt, DE or Pass. Their response shares the equipped item IDs and an optional note
   with the raid. Update the whole raid before using the new bidding format.
   Select a bidder to compare their gear, note and last award. **Vote** is advisory: it doesn't change SQL priority
   or spend GP. Click again to retract. When the timer runs out, responses close but officers can still vote.
   Only the opener records the award. Awarding records GP; it doesn't trade the item.
   For chase items, legendaries/specials/rares and crafted tier, choose **Council award**, check the winner,
   pick the kind (and slot for tier), then write the reason for #loot-log. The winner still pays full GP.
6. **End raid** gives 5 EP to everyone still there. It unlocks once you're recording, and doesn't stop recording by
   itself -- click **Stop recording** (or type `/sq record`) when the night is over.

Every award prints a chat line with an undo command, and the Raid Night tab has an **Undo** button next to each one.

**Loot history** (`/sq loothistory`) shows pending awards and the last ten wins per member from the latest officer
import. Filter by character, item or response, group by raider or copy CSV. For older awards use **Ledger → Loot
history** on the guild site.

In the guild window, click **Options** to change the minimap button or reduce motion. If SideQuestPlane is
loaded, **Use the Plane theme** switches the window between Plane and the guild theme immediately.
Choose **All settings** for window scale, logging and sharing.

If you aren't master looter, `/sq bid <item link>` opens bidding on any item.

Under **Officers**:

| Tab | What it does |
|---|---|
| Roster tools | Reads the guild roster for the website and lists inactive members. |
| Recruits | An Add recruit form that fills in your target, plus applicants and trials with yes/no votes from officers. |
| Payouts | Recruitment drive winners and their prize, settled a week after each drive ends. Stand at a mailbox and click Mail to send it; nothing sends until then, and a row disappears once it's paid. |
| Bank | Lists everyone who has used the guild bank, biggest giver first: gold and items put in (items valued at the guild's auction prices) and gold, repairs and items taken out. It also saves the open tab's log for the website. These totals only count what your own copy of the addon has read from the bank log; the website's Guild page adds up every officer's reads, counts each member's characters together, and shows the totals to all members. The game keeps only each tab's latest entries, so open every tab now and then. |
| Announce | Posts a message to guild chat and **Guild → News**, and to Discord if you tick the box. |
| Sync | Shows what hasn't been sent to the website yet, with Export and Import buttons. **Update calendar** puts the site's upcoming events on the in-game guild calendar. |
| Debug | Guild Master only. Lists what the game blocked SideQuest from doing and errors the addon caught, with a box to copy them. **View as** shows the windows as a non-member, member or officer sees them; **Back to my view**, closing the window or `/sq viewas off` ends it. |

### The guild calendar

After an import, the Sync tab says how many of the site's upcoming events aren't on the in-game calendar yet. Click
**Update calendar** (or type `/sq calendar`) once for each: the game only lets an addon add a calendar event when you
click, so it's one event per click. Each goes on as a guild event at the realm's time, with a link to its sign-up
page (WoW: Forever has no guild announcements). Sign-ups still happen on the site and in the addon; signing up on the
calendar itself doesn't reach the site. A recruitment drive gets two locked "Other" events, since it takes no
sign-ups: its title when it starts, and "Ends: <title>" when it ends. When the site moves an event, or a drive event
is there unlocked or as another type, it takes two clicks: one opens the event, the next saves it. WoW: Forever
doesn't let an addon delete a guild event, so a cancelled one is named in chat for you to delete by hand (right-click
it, Delete). Your guild rank needs the right to add guild events.

### Commands

| Command | Who | What it does |
|---|---|---|
| `/sq` | everyone | Opens or closes the window. |
| `/sq standby` | everyone | Asks to be on standby tonight. Officers in the raid add themselves. |
| `/sq sr` | everyone | Opens **Raids → Reserves**. |
| `/sq sr pick` | everyone | Opens **Pick items**, or a raid's loot when nobody has picks open. |
| `/sq sr <SQS1: string>` | everyone | Imports a pasted soft reserve sheet and opens Reserves. |
| `/sq record` | officers | Starts or stops recording the raid you're in, same as the Raid Night tab's button. |
| `/sq recap` | everyone | Opens the pull recap window from SideQuest Companion, with lines you can tick and post to raid chat. |
| `/sq help` | everyone | Lists every command. |
| `/sq minimap` | everyone | Hides or shows the minimap button. |
| `/sq options` | everyone | Opens the SideQuest settings panel (Options > AddOns > SideQuest Guild). |
| `/sq log` | everyone | Combat logging status: on/off, Advanced Combat Logging on/off, who started it. |
| `/sq scale <0.75-2>` | everyone | Makes the window bigger or smaller (1.25 by default); `/sq scale reset` goes back. |
| `/sq export` | officers | Makes the text to paste into the website. |
| `/sq export clear` | officers | Clears what was sent, once the website has accepted it. |
| `/sq import` | officers | Loads points and events from the website. |
| `/sq calendar` | officers | Makes the next change that puts the site's events on the in-game guild calendar. |
| `/sq roster` | officers | Reads the guild roster now. |
| `/sq share <prof\|char\|cd\|market\|stock> on\|off` | everyone | Turns a part of your shared directory record on or off. |
| `/sq dir` | everyone | Shows directory sharing status and how many characters are known. |
| `/sq bid <item link>` | officers | Opens bidding on an item that isn't in the loot window. |
| `/sq undo <id>` | officers | Cancels a points award or loot record. |

## Sending a raid night to the website

After the raid, the record has to reach the website. Pick whichever is easiest:

1. Run [SideQuest Companion](https://github.com/SideQuest-Guild/companion/releases), a tray app for Windows, macOS
   and Linux. It watches the save file and uploads a new export the moment WoW writes it, so there's nothing to copy
   or paste. It also keeps the website's newest import ready in its own small `SideQuest_Inbox` addon, so an
   officer's next `/reload` or login picks up the new points and events on its own. The first time, restart WoW once
   so the game notices `SideQuest_Inbox`.
2. Type `/sq export`, copy the text and paste it on the [sync page](https://sidequest-guild.com/officers/sync/).
3. Upload the addon's save file on the same page. It is at
   `_forever_/WTF/Account/<your account>/SavedVariables/SideQuest.lua`, and WoW writes it when you log out or type
   `/reload`.
4. Let `sidequest-sync` upload it for you, as below.

When the website confirms the import, type `/sq export clear` so the next night starts empty. SideQuest Companion
stages the new import on its own, so an officer running it just needs to log in; everyone else clicks **Import** on
the sync page's text and pastes it with `/sq import`. Once one officer imports, the addon shares the new points and
events with every member online, and members who log in later get them from any officer online.

### sidequest-sync

`sidequest-sync` is a small program that finds the save file and uploads it whenever it changes. It needs
[uv](https://docs.astral.sh/uv/). Get a sync token from the [sync page](https://sidequest-guild.com/officers/sync/)
first; the site shows it only once.

```sh
uvx --from "git+https://github.com/SideQuest-Guild/addon#subdirectory=uploader" sidequest-sync login
uvx --from "git+https://github.com/SideQuest-Guild/addon#subdirectory=uploader" sidequest-sync watch
```

When the website confirms the import, type `/sq export clear` so the next night starts empty. Then click **Copy game
import string** on the sync page and paste it into `/sq import` in game. Once one officer imports, the addon shares the
new points and events with every member online.

## Not yet tested on Forever

Nobody has run the addon on a live Forever server yet. These parts may not work there, and the addon tells you when one
fails:

- Addon messages inside a raid. If the bidding popup can't reach raiders, award loot by hand from the Loot tab and read
  points out in voice chat.
- Master loot, which arrives with the raids on December 9. You can always record who got an item from the Loot tab.
- The guild bank log and recipe lists. If the game doesn't offer them, the Bank and Crafters tabs say so.
- The save file was unreliable during the beta. Export a few times during a long night instead of only at the end.
- Adding guild calendar events. If the game refuses, the addon prints its reason; add the event from the calendar by
  hand.

## Development

The addon is in `SideQuest/`, `sidequest-sync` is in `uploader/`, and the tests are in `tests/`. The tests run outside
the game against a fake copy of the WoW functions the addon uses.

```sh
luajit tests/run_tests.lua           # addon tests
luacheck SideQuest tests             # lint
uv run --directory uploader pytest   # uploader tests
```

The tests also write `tests/fixtures/export_v1.txt`, `export_v2.txt`, `export_v2_directory.txt` and
`export_v2_guild_log.txt`, sample raid, directory and recruitment records that the website's tests import. Copy
them to the website repo when they change.

The minimap button is drawn by LibDBIcon-1.0 (Ace3-style BSD licence), which needs LibStub (public domain),
CallbackHandler-1.0 (BSD) and LibDataBroker-1.1 (public domain). They're copied unchanged into `SideQuest/Libs/` from
LibDBIcon's trunk on CurseForge, and luacheck skips them. To update them, copy the new files over.

`CombatLogging.lua`'s start/retry schedule and state tracking are adapted from
[FangYuanWoW/forever-logs-companion](https://github.com/FangYuanWoW/forever-logs-companion) (MIT).

`tests/preview/` draws every tab and popup as an image so you can check the layout without the game. See
[tests/preview/README.md](tests/preview/README.md).

### Releasing

Commit subjects follow [Conventional Commits](https://www.conventionalcommits.org/). [git-cliff](https://git-cliff.org/)
builds `CHANGELOG.md` from them; `feat`, `fix` and `perf` commits are listed and the rest are left out.

```sh
git cliff --tag v0.2.0 -o CHANGELOG.md
git commit -am "docs: changelog for v0.2.0"
git tag -s v0.2.0 -m "SideQuest v0.2.0"
git push origin main v0.2.0
```

Pushing the tag starts the release workflow. It writes that version's notes with git-cliff, builds the zip and uploads
it to CurseForge, signs build provenance and an SBOM for it, and publishes it as a GitHub release. A published
release's files can't be changed, and `v*` tags can't be moved or deleted, so a bad release is fixed with a new version.

To test the workflow without releasing, run it by hand from the Actions tab with the tag left blank. It builds and
signs the zip, uploads nothing to CurseForge, and leaves a draft release named `dry-run-<run id>` that you can delete.
Running it by hand with an existing tag, such as `v0.1.0`, publishes that tag as a GitHub release without uploading it
to CurseForge again.

`main` takes signed commits only, and force pushes and deleting it are blocked.

## License

MIT. See `LICENSE`.
