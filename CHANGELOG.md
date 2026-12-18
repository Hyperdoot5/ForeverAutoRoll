# Changelog

## Unreleased
- New: *Wait before rolling* (default 10 seconds, 0 to 30). Chat says what's coming, and if
  you roll yourself first the addon leaves that item alone.
- New: bags and other non-gear (recipes, mounts...) have their own settings, and are left to
  you by default. Before, they were rolled on as if they were gear you can't use.
- Changed: crafting materials are now two choices, how to roll and which materials.
  *My professions* follows this character's professions by itself. Existing settings carry
  over; the item type ticks are gone.

## 1.3.2
- Fixed: the "separate settings for this character" toggle wouldn't tick and chat said
  "Character info isn't available yet". WoW: Forever returns an empty realm name, so the
  character key now uses the realm from `UnitFullName`, falling back to the realm ID in the
  player's GUID. Existing per-character settings are kept.
