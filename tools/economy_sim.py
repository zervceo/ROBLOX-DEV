#!/usr/bin/env python3
"""
Economy simulator for Mogging Simulator.

Replays the progression loop with the same formulas as StatManager.lua and
reports hours-to-max for several player archetypes. Run it after every balance
change to Config.lua:

    python3 tools/economy_sim.py            # uses the constants below (keep in sync with Config.lua)
    python3 tools/economy_sim.py --search   # scan COST_GROWTH values and print hours for each

Archetypes
  hyper   taps a station every TAP_INTERVAL s for the whole session (upper bound on speed)
  active  taps 40% of the time (realistic engaged player)
  idle    passive income only (AFK / mobile backgrounder)
  whale   active + 2x pass + continuous Grind Juice boost
"""
import argparse, math

# ---- keep in sync with Config.lua ---------------------------------------
STATS = {"Physique": 10, "IQ": 12, "Aura": 15, "Drip": 15, "Confidence": 20}  # BaseCost
MAX_LEVEL = 100
COST_GROWTH = 1.112
BASE_CLOUT_PER_SECOND = 1.0
INCOME_GROWTH_PER_LEVEL = 1.010    # every stat level compounds income by +1%
TAP_WORTH_SECONDS = 3.0            # one station tap pays this many seconds of passive income
TAP_INTERVAL = 1.5                 # seconds between taps for an engaged human
DIVERSIFICATION_THRESHOLD = 10
DIVERSIFICATION_BONUS = 0.10
BOOST_MULT = 2.0                   # Grind Juice
BOOST_PRICE_SECONDS = 180          # costs 3 min of current income, lasts BOOST_DURATION
BOOST_DURATION = 600
# -------------------------------------------------------------------------

def cost(base, level, g):
    return math.floor(base * g ** level + 0.5)

def diversification(levels):
    n = sum(1 for v in levels.values() if v > DIVERSIFICATION_THRESHOLD)
    return 1 + DIVERSIFICATION_BONUS * n

def income_per_second(levels, mult, growth=None):
    total = sum(levels.values())
    return BASE_CLOUT_PER_SECOND * ((growth or INCOME_GROWTH_PER_LEVEL) ** total) * mult

def tap_reward(levels, mult, growth=None):
    return math.floor(income_per_second(levels, mult, growth) * TAP_WORTH_SECONDS + 0.5)

def simulate(g, tap_fraction=0.0, pass_mult=1.0, boost=False, max_hours=2000, growth=None):
    levels = {k: 0 for k in STATS}
    clout = 25.0
    t = 0.0
    boost_spend = 0.0
    while any(v < MAX_LEVEL for v in levels.values()):
        mult = diversification(levels) * pass_mult * (BOOST_MULT if boost else 1.0)
        inc = income_per_second(levels, mult, growth)
        if tap_fraction > 0:
            inc += tap_fraction * tap_reward(levels, mult, growth) / TAP_INTERVAL
        if boost:
            # boost price = BOOST_PRICE_SECONDS of unboosted income, paid every BOOST_DURATION
            unboosted = income_per_second(levels, diversification(levels) * pass_mult, growth)
            inc -= unboosted * BOOST_PRICE_SECONDS / BOOST_DURATION
        # cheapest available purchase (greedy; also maximises diversification early)
        key, c = min(((k, cost(STATS[k], lv, g)) for k, lv in levels.items() if lv < MAX_LEVEL), key=lambda x: x[1])
        if clout >= c:
            clout -= c
            levels[key] += 1
            continue
        wait = (c - clout) / inc
        t += wait
        clout = c
        if t > max_hours * 3600:
            return float("inf")
    return t / 3600

def report(g, growth=None):
    growth = growth or INCOME_GROWTH_PER_LEVEL
    rows = [
        ("hyper (tap 100%)", simulate(g, tap_fraction=1.0, growth=growth)),
        ("active (tap 40%)", simulate(g, tap_fraction=0.4, growth=growth)),
        ("idle (passive)",   simulate(g, tap_fraction=0.0, growth=growth)),
        ("whale (2x+boost)", simulate(g, tap_fraction=0.4, pass_mult=2.0, boost=True, growth=growth)),
    ]
    print(f"COST_GROWTH={g:.3f}  INCOME_GROWTH={growth:.3f}")
    for name, h in rows:
        print(f"  {name:<18} {h:8.1f} h")
    return rows

if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--search", action="store_true")
    ap.add_argument("--growth", type=float, default=COST_GROWTH)
    a = ap.parse_args()
    if a.search:
        for growth in [1.008, 1.010, 1.012]:
            for g in [1.09, 1.10, 1.11, 1.12, 1.13]:
                report(g, growth)
    else:
        report(a.growth)
