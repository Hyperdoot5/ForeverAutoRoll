# Forever Auto Roll (WoW: Forever addon)

Auto-rolls Need/Greed on group loot using the Forever Leveling BiS (FLB) API. Lua addon, no build step.
Files: `ForeverAutoRoll.toc` (load order: MaterialsData, ForeverAutoRoll, Professions, Options), `ForeverAutoRoll.lua` (settings, rolling, slash commands), `Professions.lua` (profession window scan), `Options.lua` (settings panels), `MaterialsData.lua` (GENERATED, do not hand-edit), `tools/gen_materials.py`.

## Hard facts about this client (verified, don't re-guess)
- WoW: Forever is NOT the Classic Era client. TOC Interface is 16001. Legacy trade-skill functions (GetNumTradeSkills etc.) do not exist; use `C_TradeSkillUI` (GetAllRecipeIDs, GetRecipeInfo, GetRecipeSchematic, GetBaseProfessionInfo; events TRADE_SKILL_SHOW / TRADE_SKILL_LIST_UPDATE).
- The correct UI source reference is the `forever` branch: `git clone --depth 1 --branch forever https://github.com/Gethe/wow-ui-source.git`. Do not use `classic_era`. If the game's own UI files are installed locally, prefer those.
- Roll types: Pass 0, Need 1, Greed 2, Disenchant 3, Transmog 4. Confirm popup is `StaticPopupDialogs["CONFIRM_LOOT_ROLL"]`.
- FLB API (`ForeverLevelingBiS_API`, v7): `GetGain(link)` returns gain, loading. `UPGRADE_GAIN = 0.05` is the upgrade line. gain 0 = already worn, nil = unusable.
- Skill line IDs: Alchemy 171, Blacksmithing 164, Enchanting 333, Engineering 202, Leatherworking 165, Tailoring 197, Cooking 185, First Aid 129, Mining 186, Poisons 40. Settings (`matProfs`, `learned`) are keyed by these IDs, not names.
- Settings are account-wide or per character (`root.account`, `root.chars`, `root.useChar`).
- No Blizzard UI source is exported locally (`Interface/` holds only `AddOns`). Best local references for what works on this client: `ProfessionsForever`, `UsedIn` (trade skills, Settings panel), `EllesmereUIQoL` (loot rolls), and FLB's own `ForeverLevelingBiS/API.md`.
- The client is a modern engine build: `GameEvent.UnregisterInternalEvent` exists, item/quality colours can be `|cnIQ4:` instead of `|cffRRGGBB` (don't pattern-match `|c%x+`). `GetLootRollItemInfo` returns 13 values (canTransmog 13th). EllesmereUI notes Disenchant/Transmog rolls have no button on Forever.
- EllesmereUIQoL (installed) can replace Blizzard's loot-roll frames and the `CONFIRM_LOOT_ROLL` popup with its own; then `StaticPopup_Hide("CONFIRM_LOOT_ROLL")` does nothing, and its own BoP popup may still appear after we confirm.
- FLB `GetGain` takes a link or a numeric item ID (not an `"item:123"` string).
- Slash handler is wrapped in xpcall so errors print to chat; `/far debug` shows client support.

## Licensing
- FLB is All Rights Reserved: only call its API, never copy its code or data.
- `MaterialsData.lua` derives from UsedIn / SkillUp Forever (GPL-3.0), so this addon is GPL-3.0. Keep LICENSE and CREDITS.md. Regenerate with `python3 -I tools/gen_materials.py <path to UsedIn/Data.lua>`.

## Testing
Offline tests: `tools/test/` (fake WoW API in `mock_wow.lua`, tests in `tests.lua`, Lua 5.1 via Python `lupa`). Run from the addon folder: `py -I tools/test/run_tests.py` (in Git Bash `py` may not be on PATH: use the full path to `python.exe`, e.g. under `%LOCALAPPDATA%\Programs\Python\`). Run them after every change; add a test for every bug fixed. The mock copies WoW quirks (xpcall passes extra args, `|cnIQ` links), but it proves logic only, not real-client behaviour. Don't write Lua files from Windows PowerShell 5.1 (`Set-Content -Encoding utf8` adds a BOM, which breaks loading).

Nothing has been run in the real game yet. Real testing is in-game: `/reload`, then `/far debug`, `/far scan` with a profession window open, `/far item <link>`, `/far dry on`. When something fails, copy the chat error text.

## Open items
- Verify `/far scan` and `/far item` in the real client (reported broken in v1.2).
- Settings panel layout is untested visually (canvas panels with UIDropDownMenu).
