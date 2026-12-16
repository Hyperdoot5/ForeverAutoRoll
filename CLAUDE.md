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
- Slash handler is wrapped in xpcall so errors print to chat; `/far debug` shows client support.

## Licensing
- FLB is All Rights Reserved: only call its API, never copy its code or data.
- `MaterialsData.lua` derives from UsedIn / SkillUp Forever (GPL-3.0), so this addon is GPL-3.0. Keep LICENSE and CREDITS.md. Regenerate with `python3 -I tools/gen_materials.py <path to UsedIn/Data.lua>`.

## Testing
Nothing has been run in the real game yet; only a mock-WoW harness (Python + `lupa`) was used. Real testing is in-game: `/reload`, then `/far debug`, `/far scan` with a profession window open, `/far item <link>`, `/far dry on`. When something fails, copy the chat error text.

## Open items
- Verify `/far scan` and `/far item` in the real client (reported broken in v1.2).
- Settings panel layout is untested visually (canvas panels with UIDropDownMenu).
