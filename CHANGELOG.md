# Changelog

## 1.5.0-beta2
- Beta testing notice: this build has the same off-spec upgrade behavior as beta1. No gameplay code has changed.
- All 96 offline Lua 5.1 tests passed. Live WoW: Forever testing remains outstanding: settings-page layout,
  `/far item <link>` gains versus the Forever Leveling BiS tooltip, and group-loot handling (manual decision
  by default with the off-spec name shown in chat). Please use dry run first and report issues.
- This is a beta, not a stable release.

## 1.5.0-beta1
- New: upgrades for the off specs you set up in Forever Leveling BiS have their own setting,
  *Off-spec upgrades* (or `/far offspec`), and are left to you by default. Before, they were
  rolled on as gear that's no upgrade. Main-spec upgrades still come first.

## 1.4.0
- New: *Wait before rolling* (default 10 seconds, 0 to 30). Chat says what's coming, and if
  you roll yourself first the addon leaves that item alone.
- New: a countdown window lists the waiting rolls, each with *Leave it* and *Roll now*.
  `/far cancel` stops them all. `/far window` shows a sample so you can move it.
- New: with EllesmereUI's loot roll list, a *Leave it* button sits beside its Pass button
  instead of the countdown window.
- New: bags and other non-gear (recipes, mounts...) have their own settings, and are left to
  you by default. Before, they were rolled on as if they were gear you can't use.
- New: gear that will be an upgrade at a higher level has its own setting, and is left to
  you by default. Before, it was rolled on as gear you can't use.
- New: an always/never list, editable in the settings (icon, name and roll for each item)
  or with `/far always`, `/far never` and `/far forget`. It beats every other rule.
- Changed: crafting materials are now two choices, how to roll and which materials.
  *My professions* follows this character's professions by itself. Existing settings carry
  over; the item type ticks are gone.

## 1.3.2
- Fixed: the "separate settings for this character" toggle wouldn't tick and chat said
  "Character info isn't available yet". WoW: Forever returns an empty realm name, so the
  character key now uses the realm from `UnitFullName`, falling back to the realm ID in the
  player's GUID. Existing per-character settings are kept.
