# Mogging Simulator — Long-Term Design (Phase 2)

This document is the strategy behind the numbers in `Config.lua`. Every claim
about hours comes from `tools/economy_sim.py`, which replays the exact formulas
in `StatManager.lua`. Re-run it after any balance change.

## 1. Goals

| Goal | Target | Measured |
|---|---|---|
| First full max (all 5 stats to 100) takes a long time even for a sweaty player | ≥ 20 h | **20.8 h** hyper-tapper |
| Engaged player (taps ~40% of the time) | 30–40 h | **34.7 h** |
| Pure idler still finishes | < 80 h | **62.5 h** |
| Paying player is faster, never gated | ~½ | **9.5 h** (2x pass + boosts) |
| Content after the first max | prestige loop | 50 prestiges × Prestige Shop perks |

## 2. The core curve

```
cost(stat, L)   = BaseCost × 1.112^L × (1 − discount)
income/s        = 1 × 1.010^totalLevel × diversification × prestige × pass × perks × boosts
tap reward      = income/s × (3 s + TapMastery rank) × tapBoost
```

Why this shape:

- **Compounding income (+1 %/level)** is what makes an idle game feel alive at
  level 300 the same way it did at level 3. The old linear income made late
  levels take days.
- **Cost growth 1.112 vs income growth 1.010 per level** (five tracks
  interleaved ⇒ cost grows ~1.0215 per *total* level) means time-per-level
  rises slowly from ~5 s early to ~5 min late. Players always feel progress; the
  hours come from the sheer number of levels, not from walls.
- **Tap reward = seconds of income** keeps stations relevant forever and keeps
  the idle/active gap bounded (idle 62 h vs hyper 21 h ≈ 3×) instead of the
  old 20× gap.
- **Diversification bonus** (`1 + 0.1 × stats above Lv.10`, cap 1.5×) makes the
  greedy "cheapest level first" strategy also the optimal one, so new players
  can't brick their run.

Hours to max by player type (from the sim):

| Archetype | Hours |
|---|---|
| Hyper-tapper (taps every 1.5 s, 100 % of the time) | 20.8 |
| Active (taps 40 % of the time) | 34.7 |
| Idle (passive income only) | 62.5 |
| Whale (active + 2x pass + continuous Grind Juice) | 9.5 |

## 3. Progression phases (what a player is doing, hour by hour)

| Phase | Total level | ~Hours (active) | What opens | Player's job |
|---|---|---|---|---|
| Onboarding | 0–25 | 0–0.3 | Stations, Stat Shop | Tap, buy, see avatar change |
| Diversify | 25–60 | 0.3–2 | Diversification ×1.5, first cosmetics (Lv 25/40/50) | Spread levels, buy Rainbow Trail |
| Build | 60–120 | 2–7 | Mid cosmetics, Boost Shop pays off, titles Mogger → Rizzler | Run boosts during sessions |
| Push to Halo | 120–200 | 7–15 | Halo unlock @200, NPC reactions, Prestige | Choose: prestige now or keep maxing? |
| Max run | 200–500 | 15–35 | Final Boss / Literally Him titles, high cosmetics | Finish all five tracks once |
| Prestige loop | resets | 35 h + | Prestige Points → perks; each run faster | Optimise perk order |

Prestige strategy depth: prestiging at 200 gives +10 % income and 1 PP but
throws away 300 levels of compounding income. Head Start and Compound Interest
make early prestiges attractive; Bulk Discount makes late ones attractive. This
is the long-term "min-max" conversation the community will have.

## 4. The five shops

| Shop | Currency | What it sells | Why it exists |
|---|---|---|---|
| **Stat Shop** | Clout | Levels in 5 tracks | Core loop |
| **Boost Vending** | Clout (priced as seconds of income) | 4 timed boosts, one per slot | Clout sink that rewards *active* sessions; price auto-scales so it's never trivial or impossible |
| **Wardrobe** | Clout, gated by total level | 13 permanent cosmetics in 4 slots | Flex + milestone markers; dynamic pricing keeps them meaningful at every stage |
| **Prestige Altar** | Prestige Points | 5 ranked perks (24 ranks total) | Post-max meta-progression; every prestige run plays differently |
| **Robux Shop** | Robux | 4 passes, 10 products | Accelerators only. Every item above is reachable free. |

Dynamic pricing rule: `price = max(MinPrice, income/s × PriceSeconds)`.
Boosts and cosmetics are priced off **unboosted** income so a boost can't pay
for itself instantly.

Boost math (Grind Juice): costs 180 s of income, doubles income for 600 s ⇒
net +420 s of income per purchase. Always worth it during an active session,
never worth it AFK (you still have to be there to buy the next one).

## 5. Retention hooks

- **Daily streak**: 10 → 120 minutes of income over 7 days, resets after a 48 h
  gap. Scales with the player, so a day-7 claim at level 400 is enormous.
- **Offline Mogging perk**: free players earn offline (10–30 %, 2 h cap) once
  they've prestiged, which converts the "I'll come back" feeling into a reason
  to come back. Auto-Farm pass remains strictly better (50 %, 8 h).
- **Leaderboard**: Mog Score includes `prestige × 200`, so prestiging never
  drops rank; the top of the board is a prestige race.
- **Halo + NPC reactions**: visible status that other players see in-world.

## 6. Monetization posture

- Passes: 2x Clout, Auto-Farm, Halo Colors, VIP — convenience and status.
- Products: Clout bundles, +10 level bundles, Rebirth Skip — all accelerative.
- No loot boxes, no paid randomness, nothing that affects another player.
- Future: a **Season Pass** (Robux) that gates cosmetics only, never progression.

## 7. Models (Blender)

`blender/build_models.py` builds every world prop procedurally with `bpy`:
5 stations, 3 shop kiosks, the Halo ring and a Clout coin. Outputs in
`assets/models/` as FBX + OBJ with PNG previews. Low-poly (300–2 000 tris),
flat Principled colours so Roblox's 3D Importer creates coloured MeshParts with
no texture uploads. 1 Blender unit = 1 stud; origins at base centre.

Import: Roblox Studio → Avatar/3D Importer → pick the `.fbx` → Scale Unit =
Studs, Rig type = None → drop into `Workspace/Stations/<StationName>` or
`Workspace/Shops/<ShopKey>`; the services attach ProximityPrompts automatically.

## 8. Visual language (Phase 3 pass)

"Brainrot luxury": deep purple/black glass panels with neon purple strokes, hot-pink and
gold accents, chunky rounded buttons that punch on press, golden-hour lighting with a
pink/purple atmosphere and bloom. Every stat has its own accent colour (`Theme.StatColors`)
used by its tab, its level bar, its burst and its floating text, so players learn the
colour → stat mapping without reading. Feedback ladder, cheapest to loudest:

| Moment | Feedback |
|---|---|
| Station tap | tap sound, floating "+N 💸" at the station |
| Level up | level sound, burst on character, floating "Lv.N", tab punch, toast |
| Milestone (10/25/50/75/100) | fanfare, gold screen pulse, camera shake, big burst + flash, gold toast |
| Purchase | purchase sound, purple pulse, toast |
| Rank up | bass hit, cyan pulse, "📈 Rank #N" over the head |
| Halo unlock | full-screen gold flash, elastic title, choir, long shake, three stacked floating words, beam halo |
| Prestige | impact sound, pink pulse, shake, avatar resets with halo kept |

Sounds use Roblox's built-in `rbxasset://sounds/*` so nothing needs uploading; swap IDs in
`Config.Sounds`.

## 9. Roadmap (not in this PR)

1. **Quests / contracts**: "tap the mirror 50 times", "reach Drip 30" → Clout.
2. **Emote wheel UI** consuming the `UnlockedEmotes` attribute.
3. **Season Pass** with cosmetic-only tiers.
4. **Session locking** for DataStores (ProfileService-style) before scaling servers.
5. **Pet/companion track** as a sixth stat for players who've prestiged 5+.
6. Upload the Blender meshes and custom textures to replace primitives (the remaining
   `VISUAL POLISH TODO (optional)` markers).
