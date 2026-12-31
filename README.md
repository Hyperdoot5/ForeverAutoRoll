# Forever Auto Roll

Automatically rolls on group loot in WoW: Forever, using the
[Forever Leveling BiS API](https://github.com/thunder426/ForeverLevelingBiS-API).

## Install
1. Copy the `ForeverAutoRoll` folder into `Interface/AddOns/`.
2. Make sure **Forever Leveling BiS** is installed and enabled (API v2+).
3. `## Interface:` in `ForeverAutoRoll.toc` is set to 16001.

## How it decides
- **Upgrade** for your main spec (`GetGain` at or above Forever Leveling BiS's own upgrade line, `UPGRADE_GAIN` = 0.05, the same as its green bag arrow): **Need**. *Minimum gain* can only raise that bar.
- **Upgrades for an off spec** you set up in Forever Leveling BiS (up to three): **left to you**, with their own setting. Chat names the spec.
- **Upgrades you can't wear until a higher level**: **left to you**, with their own setting.
- **Other gear** (not an upgrade, or you can't use it): **Greed**.
- **Bags**, and **other non-gear** (recipes, mounts, quest items...): **left to you**. Each has its own setting.
- **Crafting materials**: same as other gear, unless you pick an action for them.
- **Item data doesn't load in time**: **Greed**.

Items on your **always/never list** skip all of this and get the roll you chose for them.

It waits 10 seconds before rolling (0 to 30, your choice) and says in chat what it is about
to do. Roll yourself in that time and it stays out of that item. A small countdown window lists
the waiting rolls, each with *Leave it* and *Roll now* buttons; `/far cancel` stops them all.
If EllesmereUI's loot roll list is on, a *Leave it* button sits beside its Pass button instead.

Items outside your quality range (default green to epic) are left to you.
If an action isn't allowed on an item (e.g. Need on something you can't need),
it falls back to Greed, then Pass.

Need rolls on bind-on-pickup items trigger Blizzard's confirmation popup. The
addon auto-confirms only rolls it made itself; your manual rolls still prompt.

## Settings
Game Menu > Options > AddOns > **Forever Auto Roll**, or `/far config`.

- **Per-character settings:** tick *Use separate settings for this character*.
  That character gets its own copy of every setting; other characters keep using
  the account-wide ones. *Copy account settings here* re-syncs a character.
- **Wait before rolling:** how long you have to roll yourself first.
- **Show countdown window:** turn it off if you don't want it. Press *Show sample to move it*
  (or type `/far window`), then drag it where you want it.
- **Bags & Materials** (sub-page): what to do with bags, other non-gear and crafting
  materials (Need / Greed / Pass / Leave it to me). Works even without Forever Leveling BiS.
- **Always / Never List** (sub-page): items with their own roll, shown with icon and name.
  Shift-click an item in chat or your bags while the page is open to add it, or type its
  ID. The list beats every other rule, the quality range included. *Reset to defaults* keeps it.
- **Which materials:** *My professions* (the reagents of this character's crafting
  professions, kept up to date as you learn them), *Let me choose* (tick professions
  yourself) or *All materials*. Gathering-only professions (Herbalism, Skinning) have no
  reagents: use *Let me choose* and tick, say, Alchemy for herbs, or *All materials*.
- Reagent lists are built in (ten professions, taken from Forever's own recipe data via
  UsedIn). Opening a profession window (or `/far scan`) adds any reagent the list lacks.
  Weapons and armor are always judged by Forever Leveling BiS, never as materials.

## Commands (`/far` or `/autoroll`)
```
/far config                  open the settings panel
/far profile character|account
/far on | off
/far upgrade need|greed
/far other greed|disenchant|pass|ignore
/far unknown greed|pass|ignore
/far offspec need|greed|pass|ignore             upgrades for your off specs
/far later need|greed|pass|ignore               upgrades for a higher level
/far always need|greed|pass|ignore <link or ID>
/far never|forget <link or ID>                  always pass | take off the list
/far list                                       show the always/never list
/far cancel                  stop every roll that is counting down
/far window                  show a sample countdown window, to move it
/far delay <0-30>            seconds to wait before rolling
/far bags need|greed|pass|ignore
/far nongear need|greed|pass|ignore
/far materials need|greed|pass|ignore|other     other = same as non-upgrades
/far materials mine|pick|all                    which materials
/far professions            reagent counts per profession
/far scan                   read the open profession window and say what it found
/far item <link or ID>       how an item is classified, which professions use it, BiS gain
/far debug                  what the client supports (for bug reports)
/far quality <min> [max]     e.g. /far quality green epic
/far gain <number>           raise the bar above the addon's own upgrade line
/far confirm|verbose|dry on|off
/far reset                   reset the active settings
```
Tip: run `/far dry on` first to watch the decisions it *would* make.

Profession ticks saved by v1.2 (by name) are converted automatically where possible.
Settings saved by v1.0 are migrated automatically into the account-wide settings.

Uses `ForeverLevelingBiS_API`, credit to Forever Leveling BiS by thunder426.

## License and credits
GPL-3.0 (see `LICENSE`). `MaterialsData.lua` is derived from the recipe data bundled
with [UsedIn](https://github.com/Alvyre/usedIn) by Romain (GPL-3.0), which comes from
[SkillUp Forever](https://github.com/cjber/skillup-forever) (GPL-3.0). The profession
window scan follows UsedIn's approach. Redistributions must stay GPL-3.0. See `CREDITS.md`.
