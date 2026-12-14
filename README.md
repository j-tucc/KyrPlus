# Kyr Plus

Small quality-of-life tweaks for the **WoW: Forever** client (`## Interface: 16001`), in one addon, each with its own switch.

`/kyr` opens the Kyr Plus window, and `/kyr list` prints every tweak and whether it's running. **Options > AddOns > Kyr Plus** has a button that opens the window too.

## The window

It's laid out like Leatrix Plus's options panel:

- **Sections down the left:** Home, Automation, Interface, Items, Quests & Maps and Characters. Each tweak's switch is under a heading in its section.
- **Tooltips beside the window:** hover over a switch to see what the tweak does, its slash command, and the addon it needs, if any. A tweak whose addon isn't loaded has a grey label.
- **Reload button in the footer:** a switch takes effect after you reload the UI, as in Leatrix Plus. The button lights up once a switch no longer matches what's running, so you can flip several and reload once.

Drag the window to move it. It reopens where you left it, on the section you last viewed. Escape closes it.

## Tweaks

| Tweak | What it does | Commands |
|---|---|---|
| Attune Checklist | Adds a Checklist tab to Attune's dungeon pages: the quests to have in your log before you go in, and the ones you pick up inside, each ticked while it's in your log. Needs Attune. | |
| Edit Mode Bar Ghosts | Adds a "Hide action bar overlays" box under the Edit Mode window, so you can select and move the frames under your action bars without moving the bars. | `/ebg` toggles the box |
| Factoruide Step Chime | Plays a chime when you finish the Factoruide guide step you're on (a quest objective, or a grind to a level), so you know to look at its tracker and pick what's next. Accepts and turn-ins don't chime, and nothing plays while Factoruide's windows are hidden. Needs Factoruide. | `/fgchime` plays it and lists the sounds, `/fgchime 1` to `4` picks one |
| Flight Paths Known | Records which flight paths each character knows, and shows it on Questie's flight master tooltips and as green or red Leatrix Maps flight icons. Open a flight map once per continent to sync it. | `/qfp`, `/qfp questie`, `/qfp reset` |
| Group Finder Filter | Adds a Role Filter box beside the group finder with Tank, Healer and DPS ticks, so the Browse list only shows listings with the roles you want. | `/gfrf`, plus `on`, `off`, `tank`, `healer`, `dps`, `leader`, `norole`, `reset` |
| Hide Party Text | Hides the health and power numbers on the party frames, and shows a party member's numbers only while you hover them. | |
| Hide Questie Markers on Alt | While you hold Alt, Questie's kill (sword) and loot (bag) markers on the minimap disappear, so the hunter tracking blips under them (Track Beasts and the like) show. They come back when you let go. Needs Questie. | |
| Hide Sell Price | Hides the game's own "Sell Price" line on item tooltips while Auctionator shows its Vendor line. Needs Auctionator. | |
| Leatrix Turn-in Fix | Finishes quest turn-ins that Leatrix Plus's quest automation leaves waiting on Continue (a required item is a crafting reagent or account-bound). Follows Leatrix's own quest settings. Needs Leatrix Plus. | |
| Meter Toggle | Shows or hides the built-in damage meter, using the same setting as Options > Advanced > Enable Damage Meter. Waits until combat ends if used in combat. | `/dps`, `/dps on`, `/dps off`, `/dps status` |
| Quiver In Bags | Gives your quiver or ammo pouch its own labelled section at the bottom of the combined backpack. Works alongside Reagent In Bags. | `/qbag` shows which bag it treats as your quiver |
| Rested Forever | A window listing every character Alts Forever knows about, with each one's rested XP (estimated for logged-out ones) and which logged out outside an inn. Needs Alts Forever. | `/xp` (or `/restedforever`) |
| Short Status Text | With Status Text set to Numeric, health and power bars show only the current value (1,024) instead of current / max. | |

Every tweak starts switched on. A tweak that needs another addon stays idle while that addon isn't loaded.

## Adding a tweak

Add a file to `Modules\`, list it in `KyrPlus.toc`, and call `ns.RegisterModule` from it. The fields are described at the top of `Core.lua`; `category` and `group` place its switch in the window, which builds its sections from them. A module gets its own saved table (and, with `perCharacter`, one per character too), and an error while it starts goes to the error handler (BugSack) without stopping the other modules.

## History

The first eleven tweaks were separate addons: AttuneChecklist, EditModeBarGhosts, GroupFinderRoleFilter, HidePartyText, HideSellPrice, LeatrixTurnInFix, MeterToggle, QuestieFlightPaths (titled Flight Paths Known), QuiverInBags, RestedForever and ShortStatusText. Their behaviour and slash commands are unchanged, except that HideSellPrice's `/hsp` on/off command is replaced by its switch in the window.

## Install

Link or copy this folder into `World of Warcraft\_forever_\Interface\AddOns\KyrPlus`, then `/reload`. Don't keep the old separate addons enabled alongside it: their tweaks would run twice.

## License

MIT. See [LICENSE](LICENSE).
