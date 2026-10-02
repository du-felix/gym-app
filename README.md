# Gym

A small, private iOS app for logging training and getting progression suggestions. No account, no server, no analytics. Everything stays on the phone (SwiftData).

## Install on your iPhone

Requirements: a Mac with Xcode 16 or newer, iPhone on iOS 17+.

1. Open `Gym.xcodeproj`.
2. Select the **Gym** target → **Signing & Capabilities** → pick your **Team** (your Apple ID works; add it under Xcode → Settings → Accounts).
3. If Xcode says the bundle identifier is taken, change `com.dufelix.gym` to anything unique.
4. On the iPhone, enable **Settings → Privacy & Security → Developer Mode** (it asks after the first install attempt).
5. Plug in the phone, select it as run destination, press **Run**. The first time, trust the developer profile under **Settings → General → VPN & Device Management**.

**Free Apple ID:** the app stops launching after 7 days, so re-run it from Xcode then. Data survives re-installs as long as you do not delete the app. A paid developer account extends that to a year. Use **Plan → Export data** now and then for a CSV backup.

## What it does

- **Today** – start the next day of your split (it rotates automatically), or resume a session in progress. Shows sessions this week, median strength change over 8 weeks, body-weight trend, and highlights (new bests, lifts ready for more weight, stalls, fatigue, weight-change rate).
- **Session** – each exercise shows the suggestion for today and what you did last time. Tap **+ Set**: the editor is prefilled (previous set, or today's suggestion), so usually you only adjust reps and tap RIR. Add exercises at any time. Finish shows a summary with new bests.
- **Progress** – estimated 1RM per exercise over time, weekly hard sets per muscle against the 10–20 range, sessions per week.
- **Weight** – weigh-ins with a smoothed trend and weekly rate.
- **Plan** – split days and their exercises (templates: PPL, Upper/Lower, Full Body), rep range (default 8–11), exercise library with a per-exercise weight step.

## How suggestions work

Code: `Gym/Engine/Progression.swift` (pure logic, no UI).

Every set is logged as weight × reps @ RIR (reps in reserve). `reps + RIR` ≈ reps to failure, which gives an **estimated 1RM** via Epley: `e1RM = load × (1 + (reps + RIR) / 30)`. This number is used both to track strength and to size weight changes.

Rules, checked against the working sets (heaviest weight) of the last session:

| Situation | Suggestion |
|---|---|
| No history | Pick a weight for ~10 reps at 2–3 RIR |
| **All sets ≥ top of range** (11) | **Add weight.** Next load = what the e1RM predicts for (bottom + 1) reps at 2 RIR (9 @ 2 for 8–11), at least one step, at most ~10 % |
| Smallest step is too big (e.g. 10 → 12 kg dumbbells = +20 %) | Keep the weight and overshoot the range until the model says you'll still get ≥ 8 reps at the heavier weight. Otherwise you'd bounce between up and down |
| First set below range at ≤ 2 RIR | **Lower the weight** to land at ~9 reps |
| First set below range but ≥ 3 RIR | You stopped early – same weight, push harder |
| reps + RIR far above range | Weight is too light – add weight straight away |
| Average RIR ≥ 4 | Same weight, take sets to 1–2 RIR |
| 3 sessions at the same weight without beating the first | **Stall.** Under 10 weekly hard sets for that muscle → add a set. Otherwise reset ~10 % and work back up |
| Otherwise | Same weight, +1 rep per set (capped at the top of the range) |

**One side at a time** (e.g. cable lateral raise, one-arm row, split squat): turn on *One side at a time* for the exercise. Each set then logs one weight plus reps and RIR for left and right, shown as `10 kg × 11|9  RIR 1|2`. Suggestions follow the weaker side (fewer reps to failure), so the stronger side does not run ahead. If one side is more than 10 % behind in reps to failure over the last 2–3 sessions, the exercise card and Today highlights say which side, and suggest starting with it and stopping the other side at the same reps. Gaps of 10–15 % are where inter-limb asymmetries usually start to be considered meaningful (Bishop et al., 2018, *J Sports Sci*).

**Warm-up sets**: each exercise card proposes a ramp based on today's working weight, for example `40×8  55×5  67,5×2 kg` before 80 kg bench, and one tap on **Log** records it. Single warm-up sets can be added or edited from the exercise menu. The ramp depends on the lift: heavy barbell and dumbbell compounds get 2 to 4 sets with falling reps (about 50 %, 70 %, 85 % of the working weight, plus a 40 % and 90 % step above 100 kg), machine compounds get 2, isolation lifts 1. A muscle already trained earlier in the session gets one feeler set for compounds and none for isolation lifts. Warm-ups are kept for the record only and never count for progression, strength, volume or set totals. Exercises are marked as compound in the exercise settings.

Across all lifts: if at least 2 lifts (and ≥ ⅓ of the ones trained in the last 3 weeks) fall more than 5 % below their recent best, the app suggests a lighter week. It is triggered by performance, not by the calendar, because the evidence for scheduled deloads is weak (Coleman et al., 2024).

### The evidence behind it

- **Double progression / adding reps vs. load** – both drive similar hypertrophy (Plotkin et al., 2022, *PeerJ*).
- **Proximity to failure** – hypertrophy improves as sets approach failure, but the difference between failure and a few RIR is small while fatigue is higher (Refalo et al., 2023, *Sports Med*; Robinson et al., 2024, *Sports Med*). Target: 1–2 RIR.
- **RIR accuracy** – people underestimate reps left, especially far from failure (Zourdos et al., 2016, *JSCR*; Halperin et al., 2022, *Sports Med*). That is why sets at RIR ≥ 4 trigger "push harder", and why jumps are capped.
- **Volume** – roughly 10–20 hard sets per muscle per week (Schoenfeld, Ogborn & Krieger, 2017, *J Sports Sci*; Pelland et al., 2024).
- **Rest** – 2–3 min beats 1 min for strength and size (Schoenfeld et al., 2016, *JSCR*); suggested when your last set drops out of range.
- **Body weight** – lose ≤ ~1 %/week to keep strength and muscle (Helms et al., 2014, *JISSN*); gain 0.25–0.5 %/week when building (Iraki et al., 2019, *Sports*).

### Known limits

- Epley gets less accurate past ~12 reps to failure; the 10 % cap and rounding down keep mistakes small.
- Weekly volume counts each exercise for its main muscle only (a row does not count for biceps).
- Bodyweight exercises (pull-ups, dips) use body weight + added weight once you log body weight; without it they fall back to plain step increments.
- Units are kg.
- Warm-up sets: don't log them, or log them lighter. Only sets at the session's heaviest weight count for progression, though every set counts toward volume.
