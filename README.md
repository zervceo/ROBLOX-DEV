# Mogging Simulator

A satirical Gen Z "self-improvement" idle/tycoon for Roblox. Grind Clout, level five
exaggerated stat tracks (Physique, IQ, Aura/Rizz, Drip, Confidence), flex cosmetic
unlocks, climb a global leaderboard, and hit the **Halo Effect** endgame prestige.

**Long-term balance:** maxing all five tracks once takes **~21 h for a hyper-active
tapper, ~35 h for an engaged player, ~62 h idle**, then the prestige loop begins.
See `DESIGN.md` for the strategy and `tools/economy_sim.py` for the proof.

**Five shops:** Stat Shop (Clout → levels), Boost Vending (Clout → timed multipliers),
Wardrobe (Clout → cosmetics gated by level), Prestige Altar (Prestige Points → permanent
perks), Robux Shop (accelerators only). Plus a daily streak.

**Models:** `blender/build_models.py` generates every station, kiosk, the Halo ring
and a Clout coin as FBX/OBJ in `assets/models/` (previews in `assets/models/previews/`).

**Visual pass (Phase 3):** a shared `Theme` module drives a restyled, animated UI (glass
panels, neon strokes, count-up counters, slide-in toasts, podium leaderboard); a client
`EffectsController` adds sounds, floating "+N" text, level-up bursts, milestone fanfares,
camera shake and the Halo cinematic; `PropBuilder` builds the stations and kiosks from Parts
(mirroring the Blender meshes) and `LightingSetup` applies a golden-hour atmosphere with
bloom. Nothing needs an asset upload. The remaining `VISUAL POLISH TODO (optional)` markers
are the spots where uploaded meshes/textures would replace a primitive.

---

## File map (paste order)

Paste into Studio in this order so every `require` resolves on first run.

| # | File (repo) | Studio instance | Class |
|---|---|---|---|
| 1 | `src/ReplicatedStorage/Modules/Config.lua` | `ReplicatedStorage/Modules/Config` | ModuleScript |
| 2 | `src/ReplicatedStorage/Modules/Signal.lua` | `ReplicatedStorage/Modules/Signal` | ModuleScript |
| 3 | `src/ReplicatedStorage/Modules/Remotes.lua` | `ReplicatedStorage/Modules/Remotes` | ModuleScript |
| 4 | `src/ReplicatedStorage/Modules/StatManager.lua` | `ReplicatedStorage/Modules/StatManager` | ModuleScript |
| 4b | `src/ReplicatedStorage/Modules/Theme.lua` | `ReplicatedStorage/Modules/Theme` | ModuleScript |
| 5 | `src/ServerScriptService/MoggingServer/DataService.lua` | `ServerScriptService/MoggingServer/DataService` | ModuleScript |
| 5b | `src/ServerScriptService/MoggingServer/PropBuilder.lua` | `ServerScriptService/MoggingServer/PropBuilder` | ModuleScript |
| 5c | `src/ServerScriptService/MoggingServer/LightingSetup.lua` | `ServerScriptService/MoggingServer/LightingSetup` | ModuleScript |
| 6 | `src/ServerScriptService/MoggingServer/AvatarVisuals.lua` | `ServerScriptService/MoggingServer/AvatarVisuals` | ModuleScript |
| 7 | `src/ServerScriptService/MoggingServer/HaloService.lua` | `ServerScriptService/MoggingServer/HaloService` | ModuleScript |
| 8 | `src/ServerScriptService/MoggingServer/MonetizationService.lua` | `ServerScriptService/MoggingServer/MonetizationService` | ModuleScript |
| 9 | `src/ServerScriptService/MoggingServer/StationService.lua` | `ServerScriptService/MoggingServer/StationService` | ModuleScript |
| 10 | `src/ServerScriptService/MoggingServer/LeaderboardService.lua` | `ServerScriptService/MoggingServer/LeaderboardService` | ModuleScript |
| 11 | `src/ServerScriptService/MoggingServer/NPCReactionService.lua` | `ServerScriptService/MoggingServer/NPCReactionService` | ModuleScript |
| 12 | `src/ServerScriptService/MoggingServer/ShopService.lua` | `ServerScriptService/MoggingServer/ShopService` | ModuleScript |
| 13 | `src/ServerScriptService/MoggingServer/PlayerService.lua` | `ServerScriptService/MoggingServer/PlayerService` | ModuleScript |
| 14 | `src/ServerScriptService/MoggingServer/Main.server.lua` | `ServerScriptService/MoggingServer/Main` | **Script** |
| 15 | `src/StarterGui/MoggingUI/UIController.client.lua` | `StarterGui/MoggingUI/UIController` | **LocalScript** (inside a ScreenGui) |
| 16 | `src/StarterPlayer/StarterPlayerScripts/ChatTags.client.lua` | `StarterPlayer/StarterPlayerScripts/ChatTags` | **LocalScript** |
| 17 | `src/StarterPlayer/StarterPlayerScripts/EffectsController.client.lua` | `StarterPlayer/StarterPlayerScripts/EffectsController` | **LocalScript** |

`Main` is the only server `Script`; everything else is a `ModuleScript` so boot order is explicit.

**Using Rojo instead?** `default.project.json` maps `src/` onto the tree above. `rojo serve` and connect from Studio.

---

## Studio setup checklist

### 1. Instance hierarchy
```
ReplicatedStorage
└─ Modules (Folder)
   ├─ Config, Signal, Remotes, StatManager, Theme   (ModuleScripts)
└─ Remotes (Folder)        <- created automatically by Remotes.Init(); do not hand-make

ServerScriptService
└─ MoggingServer (Folder)
   ├─ Main (Script)
   └─ DataService, AvatarVisuals, HaloService, MonetizationService, StationService,
      LeaderboardService, NPCReactionService, ShopService, PlayerService,
      PropBuilder, LightingSetup  (ModuleScripts)

StarterGui
└─ MoggingUI (ScreenGui)   ResetOnSpawn = false, ZIndexBehavior = Sibling
   └─ UIController (LocalScript)   <- builds the whole placeholder UI at runtime

StarterPlayer
└─ StarterPlayerScripts
   ├─ ChatTags (LocalScript)
   └─ EffectsController (LocalScript)   <- sounds, floating text, bursts, shake, halo spin

Workspace
├─ Stations (Folder)       <- optional; auto-built from Parts by PropBuilder if missing
│  ├─ PhysiqueStation, IQStation, AuraStation, DripStation, ConfidenceStation (Part or Model)
├─ Shops (Folder)          <- optional; auto-built from Parts by PropBuilder if missing
│  ├─ BoostShop, CosmeticShop, PrestigeShop (Part or Model with a ProximityPrompt)
└─ NPCs (Folder)           <- drop R15 rigs here (Rig Builder → R15 Block Rig). Each needs Humanoid + HumanoidRootPart.
```
Names must match exactly (`Config.Stats[*].StationName`, `Config.NPC.FolderName`).

### 2. Game Settings
- **Security → Enable Studio Access to API Services: ON** (DataStoreService + OrderedDataStoreService + MarketplaceService ownership checks).
- **Avatar → Avatar Type: R15** (Physique scaling uses `BodyWidthScale`/`BodyHeightScale`/`BodyDepthScale` under the Humanoid; R6 silently no-ops).
- **Options → Enable HTTP Requests**: not required.
- TextChatService must be the active chat system (default) for `[VIP]`/title chat tags.

### 3. Monetization IDs (Creator Dashboard → Monetization)
Fill these in `Config.lua`. Anything left at `0` is disabled (never prompted, never granted):
- `Config.GamePasses.<Key>.Id` — DoubleClout, AutoFarm, HaloColors, VIP
- `Config.DeveloperProducts[*].Id` — 4 Clout bundles, 5 per-stat "+10 levels" bundles, RebirthSkip
- `Config.PRESTIGE_BADGE_ID` — badge awarded on each prestige

### 4. Importing the Blender models
1. Avatar tab → **3D Importer** → pick a file from `assets/models/*.fbx`.
2. Scale Unit **Studs**, Rig Type **None**, keep materials. Insert.
3. Rename and parent: `Station_Mirror` → `Workspace/Stations/PhysiqueStation`, `Station_Library` →
   `IQStation`, `Station_RingLight` → `AuraStation`, `Station_FitCheck` → `DripStation`,
   `Station_Podium` → `ConfidenceStation`; `Shop_BoostVending` → `Workspace/Shops/BoostShop`,
   `Shop_Wardrobe` → `CosmeticShop`, `Shop_PrestigeAltar` → `PrestigeShop`.
4. Set the model's PrimaryPart (any part); the services add the ProximityPrompt at runtime.
5. `Halo_Ring.fbx` and `Pickup_CloutCoin.fbx` are for the visual pass (swap into `AvatarVisuals.ApplyHaloVisual`).

Regenerate after editing `blender/build_models.py`:
```
pip install bpy            # Blender 4.x/5.x as a Python module (Python 3.11)
python3 blender/build_models.py --out assets/models
```

### 5. Quick smoke test (Play Solo)
1. Output should print `[MoggingServer] all systems mogging ✅` and each `[Service] ready`.
2. HUD shows Clout counting up at `+1/s passive`. Five built stations (mirror, bookshelf, ring light, clothing rack, podium) stand along X=-30..30; walk up and press E → floating "+N 💸" text and a tap sound.
3. Open **🛒 Stats** (bottom dock) → Level Up Physique: avatar grows, particle burst, toast slides in, tab punches. Lv.10 triggers the milestone fanfare + screen pulse.
4. Push a stat past Lv.10 → HUD "Diversification" count increments (x1.1 … x1.5).
5. Set `Config.HALO_TOTAL_LEVEL_THRESHOLD = 5` temporarily → gold flash, camera shake, choir sound, halo with light beam above the head, **😇 Halo** button appears with Prestige + colour picker. NPCs in `Workspace/NPCs` turn, sparkle and cheer with a pop-in speech bubble.
6. Walk to a kiosk (vending machine / wardrobe / altar at X = -20 / 0 / 20, Z = 20) and press E → the panel pops open. Buy Grind Juice; HUD shows the timer and x2 boost.
7. Press **🎁 Daily** in the HUD → streak reward.
8. Stop → rejoin: Clout/levels persist (DataStores need API access ON, and a published place for real saves).

---

## Architecture notes

**Dependency DAG (no cycles):**
```
Config ─┬─ StatManager ─┐
Signal ─┤               ├─ DataService ─┬─ AvatarVisuals ─ HaloService ─ MonetizationService ─┐
Remotes ┘               │               ├─ StationService                                     ├─ PlayerService ─ Main
                        │               ├─ LeaderboardService                                 │
                        │               ├─ ShopService                                        │
                        └───────────────┴─ NPCReactionService ────────────────────────────────┘
```
- **StatManager** is pure logic (no Instances) shared by server and client: cost curve
  `BaseCost * 1.112^level * (1 - discount)`, compounding income `1.01^totalLevel`, Diversification
  `1 + 0.1 * (#stats with level > 10)` (caps x1.5), boosts/perks/cosmetics/daily pricing and
  validation, prestige/title/score, and `BuildSnapshot()` which is exactly what the UI receives.
- **ShopService** wires the Boost/Cosmetic/Prestige shops + daily streak remotes, rate-limits,
  saves after purchases and spawns the physical kiosks in `Workspace/Shops`.
- **Theme** (shared) owns palette, fonts and the styling/animation helpers; **EffectsController**
  (client) owns every sound and world effect; **PropBuilder** + **LightingSetup** (server) make the
  map look finished with primitives only. Replace `Config.Sounds` entries and the optional markers
  with uploaded assets when you have them.
- **DataService** owns persistence: exponential-backoff retries, template reconciliation,
  `UpdateAsync` writes that refuse to clobber newer saves, pcall-wrapped autosave loop,
  `BindToClose` flush, and a hard rule to never save a profile that failed to load.
- **MonetizationService**: `ProcessReceipt` is idempotent via `profile.ProcessedReceipts`
  (persisted PurchaseIds), grants before saving, and only returns `PurchaseGranted` after a
  successful save. Game pass ownership is refreshed on join and on `PromptGamePassPurchaseFinished`.
- **AvatarVisuals**: one `Apply<Stat>Visual(player, level)` per track + `ApplyHaloVisual` +
  `ApplyTitleBillboard`. All instances are named `Mog_*` and rebuilt idempotently on respawn.
  Phase 2 swaps bodies/tier tables; signatures stay.
- **Player attributes** consumed by clients/NPCs: `Title`, `Prestige`, `HasHalo`, `IsVIP`,
  `UnlockedEmotes`; character attributes: `HasHalo`, `HighConfidence`, `<Stat>Tier`.
- **Policy**: all Robux items are accelerative, no randomized paid rewards, and "dominance" is
  purely cosmetic (titles, halo, NPC reactions) — nothing debuffs another player.

## Local verification
```
python3 tools/economy_sim.py                               # hours-to-max per player archetype
pip install lupa && python3 tools/tests/run_lupa.py . tools/tests/statmanager_test.luau   # 86 logic assertions
npx @johnnymorganz/stylua-bin --syntax Luau --check src    # parse every file
```
The test harness runs `Config` + `StatManager` under Lua 5.4+ with Roblox globals stubbed
and a tiny Luau→Lua preprocessor (compound assignment). Runtime behaviour against live
Roblox services still needs the Studio smoke test above.
