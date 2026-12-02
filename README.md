# Mogging Simulator — Functional Skeleton (Phase 1)

A satirical Gen Z "self-improvement" idle/tycoon for Roblox. Grind Clout, level five
exaggerated stat tracks (Physique, IQ, Aura/Rizz, Drip, Confidence), flex cosmetic
unlocks, climb a global leaderboard, and hit the **Halo Effect** endgame prestige.

This pass is **architecture + working systems**. All UI, particles and accessories are
placeholder-simple. Every spot the Phase-2 visual pass should touch is marked with
`-- VISUAL POLISH TODO:` in the source (`grep -rn "VISUAL POLISH TODO" src`).

---

## File map (paste order)

Paste into Studio in this order so every `require` resolves on first run.

| # | File (repo) | Studio instance | Class |
|---|---|---|---|
| 1 | `src/ReplicatedStorage/Modules/Config.lua` | `ReplicatedStorage/Modules/Config` | ModuleScript |
| 2 | `src/ReplicatedStorage/Modules/Signal.lua` | `ReplicatedStorage/Modules/Signal` | ModuleScript |
| 3 | `src/ReplicatedStorage/Modules/Remotes.lua` | `ReplicatedStorage/Modules/Remotes` | ModuleScript |
| 4 | `src/ReplicatedStorage/Modules/StatManager.lua` | `ReplicatedStorage/Modules/StatManager` | ModuleScript |
| 5 | `src/ServerScriptService/MoggingServer/DataService.lua` | `ServerScriptService/MoggingServer/DataService` | ModuleScript |
| 6 | `src/ServerScriptService/MoggingServer/AvatarVisuals.lua` | `ServerScriptService/MoggingServer/AvatarVisuals` | ModuleScript |
| 7 | `src/ServerScriptService/MoggingServer/HaloService.lua` | `ServerScriptService/MoggingServer/HaloService` | ModuleScript |
| 8 | `src/ServerScriptService/MoggingServer/MonetizationService.lua` | `ServerScriptService/MoggingServer/MonetizationService` | ModuleScript |
| 9 | `src/ServerScriptService/MoggingServer/StationService.lua` | `ServerScriptService/MoggingServer/StationService` | ModuleScript |
| 10 | `src/ServerScriptService/MoggingServer/LeaderboardService.lua` | `ServerScriptService/MoggingServer/LeaderboardService` | ModuleScript |
| 11 | `src/ServerScriptService/MoggingServer/NPCReactionService.lua` | `ServerScriptService/MoggingServer/NPCReactionService` | ModuleScript |
| 12 | `src/ServerScriptService/MoggingServer/PlayerService.lua` | `ServerScriptService/MoggingServer/PlayerService` | ModuleScript |
| 13 | `src/ServerScriptService/MoggingServer/Main.server.lua` | `ServerScriptService/MoggingServer/Main` | **Script** |
| 14 | `src/StarterGui/MoggingUI/UIController.client.lua` | `StarterGui/MoggingUI/UIController` | **LocalScript** (inside a ScreenGui) |
| 15 | `src/StarterPlayer/StarterPlayerScripts/ChatTags.client.lua` | `StarterPlayer/StarterPlayerScripts/ChatTags` | **LocalScript** |

`Main` is the only server `Script`; everything else is a `ModuleScript` so boot order is explicit.

**Using Rojo instead?** `default.project.json` maps `src/` onto the tree above. `rojo serve` and connect from Studio.

---

## Studio setup checklist

### 1. Instance hierarchy
```
ReplicatedStorage
└─ Modules (Folder)
   ├─ Config, Signal, Remotes, StatManager   (ModuleScripts)
└─ Remotes (Folder)        <- created automatically by Remotes.Init(); do not hand-make

ServerScriptService
└─ MoggingServer (Folder)
   ├─ Main (Script)
   └─ DataService, AvatarVisuals, HaloService, MonetizationService,
      StationService, LeaderboardService, NPCReactionService, PlayerService  (ModuleScripts)

StarterGui
└─ MoggingUI (ScreenGui)   ResetOnSpawn = false, ZIndexBehavior = Sibling
   └─ UIController (LocalScript)   <- builds the whole placeholder UI at runtime

StarterPlayer
└─ StarterPlayerScripts
   └─ ChatTags (LocalScript)

Workspace
├─ Stations (Folder)       <- optional; auto-created with placeholder Parts if missing
│  ├─ PhysiqueStation, IQStation, AuraStation, DripStation, ConfidenceStation (Part or Model)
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

### 4. Quick smoke test (Play Solo)
1. Output should print `[MoggingServer] all systems mogging ✅` and each `[Service] ready`.
2. HUD shows Clout ticking up at `+1.0/s`. Five grey placeholder stations appear along X=-30..30; walk up and press E.
3. Open **🛒 Stats** → Level Up Physique: avatar grows, toast fires, tab flashes.
4. Push a stat past Lv.10 → HUD "Diversification" count increments (x1.1 … x1.5).
5. Set `Config.HALO_TOTAL_LEVEL_THRESHOLD = 5` temporarily → Halo appears above head, screen flash, **😇 Halo** button appears with Prestige + color picker. NPCs in `Workspace/NPCs` turn and cheer.
6. Stop → rejoin: Clout/levels persist (DataStores need API access ON, and a published place for real saves).

---

## Architecture notes

**Dependency DAG (no cycles):**
```
Config ─┬─ StatManager ─┐
Signal ─┤               ├─ DataService ─┬─ AvatarVisuals ─ HaloService ─ MonetizationService ─┐
Remotes ┘               │               ├─ StationService                                     ├─ PlayerService ─ Main
                        │               ├─ LeaderboardService                                 │
                        └───────────────┴─ NPCReactionService ────────────────────────────────┘
```
- **StatManager** is pure logic (no Instances) shared by server and client: cost curve
  `BaseCost * 1.15^level`, Diversification `1 + 0.1 * (#stats with level > 10)` (caps x1.5),
  prestige/title/score, and `BuildSnapshot()` which is exactly what the UI receives.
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
Every file compiles with `luau-compile`, lints clean under `luau-analyze --mode=nonstrict`
(Roblox globals aside), and `StatManager` has a 42-assertion logic test (cost curve,
diversification cap, multiplier stacking, halo/prestige/score, snapshot shape). Runtime
behaviour against live Roblox services still needs the Studio smoke test above.
