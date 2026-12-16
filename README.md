# Forever Auto Roll

Automatically rolls on group loot in WoW: Forever, using the
[Forever Leveling BiS API](https://github.com/thunder426/ForeverLevelingBiS-API).

## Install
1. Copy the `ForeverAutoRoll` folder into `Interface/AddOns/`.
2. Make sure **Forever Leveling BiS** is installed and enabled (API v2+).
3. `## Interface:` in `ForeverAutoRoll.toc` is set to 16001.

## How it decides (in order)
1. **Profession material** (if enabled, and its category is ticked): your materials action.
2. **Upgrade** for your main spec (`GetGain` at or above Forever Leveling BiS's own upgrade line, `UPGRADE_GAIN` = 0.05, the same as its green bag arrow): **Need**. *Minimum gain* can only raise that bar.
3. **Not an upgrade / can't use it**: **Greed**.
4. **Item data doesn't load in time**: **Greed**.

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
- **Profession Materials** (sub-page): turn on separate handling, pick the action
  (Need / Greed / Pass / Leave it to me), then choose what counts as a material:
  item types (cloth, leather, metal & stone, herbs, elemental, enchanting, cooking,
  engineering, gems, other) and/or **your professions' reagents**. Works even without
  Forever Leveling BiS.
- **Profession reagent lists** are built in (all ten crafting professions, taken from
  Forever's own recipe data via UsedIn). Tick the professions you want, or press
  *Tick my professions*. Opening a profession window (or `/far scan`) reads its recipes
  and adds any reagent the built-in list lacks. Gear is never matched as a material:
  weapons and armor are judged by Forever Leveling BiS.

## Commands (`/far` or `/autoroll`)
```
/far config                  open the settings panel
/far profile character|account
/far on | off
/far upgrade need|greed
/far other greed|disenchant|pass|ignore
/far unknown greed|pass|ignore
/far materials on|off|need|greed|pass|ignore|mine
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
