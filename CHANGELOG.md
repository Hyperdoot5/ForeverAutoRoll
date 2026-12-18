# Changelog

## 1.3.2
- Fixed: the "separate settings for this character" toggle wouldn't tick and chat said
  "Character info isn't available yet". WoW: Forever returns an empty realm name, so the
  character key now uses the realm from `UnitFullName`, falling back to the realm ID in the
  player's GUID. Existing per-character settings are kept.
