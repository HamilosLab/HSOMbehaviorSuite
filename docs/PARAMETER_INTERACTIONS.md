# Parameter interactions in the behavior firmware (`MBI_vWI_003`)

How the parameters of the behavior Teensy firmware [`MBI_vWI_003.ino`](../MBI_vWI_003/MBI_vWI_003.ino) (version string [ino:13](../MBI_vWI_003/MBI_vWI_003.ino#L13)) act on each other: mode flags, `ENFORCE_NO_LICK`, abort/quinine, timing, reward, opto-stim, and when the host may change them. Answers issue #4 ("how does `ENFORCE_NO_LICK` interact with `HYBRID` or `OPERANT`?").

Conventions: every claim links to `file:line` on this branch (`ino` = `MBI_vWI_003.ino`). **[T]** marks a behavior that was also executed, not only read: the firmware's own logic was compiled on a PC with stubbed Arduino I/O and driven with scripted licks (see [section 12](#12-how-this-was-verified)). All times are ms; "rel. cue" means relative to cue onset (`_cue_on_time` [ino:1010](../MBI_vWI_003/MBI_vWI_003.ino#L1010)).

Contents: [1 Short answer](#1-short-answer-enforce_no_lick-x-hybridoperant) | [2 Trial flow](#2-trial-flow) | [3 Modes](#3-mode-flags-hybrid-pavlovian-operant) | [4 Pre-window licks](#4-pre-window-licks-enforce_no_lick-abort-quinine) | [5 Timing](#5-timing-parameters) | [6 Reward](#6-reward-parameters) | [7 Opto-stim](#7-opto-stimulation-parameters) | [8 Inert parameters](#8-which-parameters-are-inert-when) | [9 Changing parameters](#9-when-parameters-can-change) | [10 Index table](#10-parameter-index-table) | [11 Gotchas](#11-gotchas) | [12 Verification](#12-how-this-was-verified) | [13 Common configurations](#13-common-configurations)

---

## 1. Short answer: `ENFORCE_NO_LICK` x `HYBRID`/`OPERANT`

`ENFORCE_NO_LICK` and the mode flags are **orthogonal**. They act in different states and never read each other:

- `ENFORCE_NO_LICK` is read in exactly one place, `rxnWindowLickActions` [ino:1766](../MBI_vWI_003/MBI_vWI_003.ino#L1766), which `checkLick` calls only for licks while the state is `PRE_WINDOW` [ino:1730](../MBI_vWI_003/MBI_vWI_003.ino#L1730) (cue on until `INTERVAL_MIN`). Test is `== 1`, so `2` behaves like `0` **[T]**.
- `HYBRID`/`PAVLOVIAN`/`OPERANT` are read only once the response window has opened: for what a lick does [ino:1731-1737](../MBI_vWI_003/MBI_vWI_003.ino#L1731-L1737) and for the target/close logic in `response_window` [ino:1053](../MBI_vWI_003/MBI_vWI_003.ino#L1053), plus the reward result code [ino:1443](../MBI_vWI_003/MBI_vWI_003.ino#L1443) and trial-type markers at `INIT_TRIAL` [ino:895-915](../MBI_vWI_003/MBI_vWI_003.ino#L895-L915).
- The only interaction is ordering: an enforced early lick inside the abort window sends the trial to `ABORT_TRIAL` [ino:1783](../MBI_vWI_003/MBI_vWI_003.ino#L1783) **before** the mode logic ever runs, so no reward is possible in any mode (including the Pavlovian reward at `TARGET`). A lick that is not enforced/aborting is logged and nothing else happens; the mode then decides what the response window does.

Worked example, executed on the real state machine **[T]** (defaults: `ABORT_MIN=0`, `ABORT_MAX=3333`, `INTERVAL_MIN=3333`, `TARGET=5000`, `INTERVAL_MAX=TRIAL_DURATION=7000`, `EARLY_LICK_ABORT=1`; licks are 100 ms long unless noted, times rel. cue):

| Mouse behavior | HYBRID=1, ENFORCE=1 | HYBRID=1, ENFORCE=0 | OPERANT=1, ENFORCE=1 | OPERANT=1, ENFORCE=0 |
|---|---|---|---|---|
| No lick at all | reward @5000, `PAVLOV_HYBRID` | reward @5000, `PAVLOV_HYBRID` | no reward, `NO_LICK` | no reward, `NO_LICK` |
| Lick @1000 (pre-window) | **abort**, `EARLY_LICK`, no reward | ignored (logged); reward @5000, `PAVLOV_HYBRID` | **abort**, `EARLY_LICK`, no reward | ignored (logged); no reward, `NO_LICK` |
| Lick @4000 (response window) | reward @4000, `CORRECT_OP_HYBRID` | same | reward @4000, `CORRECT` | same |
| Lick held 3000-3600 (spans window opening at 3333) | **abort** (edge counted at 3000) | held lick is not a new edge: reward @5000, `PAVLOV_HYBRID` | **abort** | `NO_LICK` |

(`OPERANT=1` rows assume `HYBRID=0`, `PAVLOVIAN=0`. With `HYBRID=1`, `OPERANT` and `PAVLOVIAN` are ignored **[T]**.)

Reading the table: the **columns differ only by what happens to a pre-window lick**; the **rows with window licks do not depend on ENFORCE_NO_LICK at all**; the no-lick row does not depend on it either. What `ENFORCE_NO_LICK=1` adds is: abort of the trial, quinine, and the first-lick bookkeeping, exactly as in [section 4](#4-pre-window-licks-enforce_no_lick-abort-quinine).

---

## 2. Trial flow

```mermaid
flowchart TD
  IDLE["IDLE_STATE<br/>P applied, G starts a run"] -->|"G"| INIT
  INIT["INIT_TRIAL<br/>house lamp off, random delay<br/>mode dice (mixed), stim dice"] -->|"delay elapsed"| PRE
  PRE["PRE_WINDOW<br/>cue on, lasts INTERVAL_MIN"] -->|"lick in abort window<br/>(ENFORCE_NO_LICK=1)"| ABORT
  PRE -->|"t ≥ INTERVAL_MIN"| RESP
  RESP["RESPONSE_WINDOW<br/>logic depends on mode flags"] -->|"HYBRID/OPERANT lick<br/>or TARGET (HYBRID/PAVLOVIAN)"| REWARD
  RESP -->|"t ≥ INTERVAL_MAX<br/>OPERANT"| POST
  RESP -->|"no valid mode flags:<br/>immediately on window open"| IDLE
  RESP -->|"t ≥ INTERVAL_MAX,<br/>TARGET missed (HYBRID/PAVLOVIAN)"| IDLE
  POST["POST_WINDOW<br/>late-lick check"] -->|"lick"| ABORT
  POST -->|"t ≥ TRIAL_DURATION"| ITI
  REWARD["REWARD<br/>valve, tone"] -->|"TRIAL_DURATION elapsed"| ITI
  ABORT["ABORT_TRIAL<br/>house lamp on, error tone"] -->|"TRIAL_DURATION elapsed"| ITI
  ITI["INTERTRIAL<br/>result code sent<br/>P and O accepted"] -->|"ITI elapsed and<br/>param update finished"| INIT
```

Not drawn: `Q#` from the host returns any trial state to `IDLE_STATE` [ino:1712-1720](../MBI_vWI_003/MBI_vWI_003.ino#L1712-L1720), and `R#` breaks out of the main loop and re-runs `mySetup()` [ino:665-667](../MBI_vWI_003/MBI_vWI_003.ino#L665-L667).

| State | Entered when | Parameters it reads | Exits |
|---|---|---|---|
| `IDLE_STATE` [ino:800](../MBI_vWI_003/MBI_vWI_003.ino#L800) | boot, `Q`, error paths | `ANALOG_LICK` (lick source, read here only) [ino:847-851](../MBI_vWI_003/MBI_vWI_003.ino#L847-L851); accepts `P` [ino:866-875](../MBI_vWI_003/MBI_vWI_003.ino#L866-L875) | `G` [ino:856-863](../MBI_vWI_003/MBI_vWI_003.ino#L856-L863) |
| `INIT_TRIAL` [ino:885](../MBI_vWI_003/MBI_vWI_003.ino#L885) | `G`, end of ITI | `OPERANT`,`PAVLOVIAN`,`HYBRID`,`PERCENT_PAVLOVIAN` [ino:895-915](../MBI_vWI_003/MBI_vWI_003.ino#L895-L915); `P_STIM_UNCONDITIONAL`,`CHR2_STIM_TIME`,`P_STIM_I_NOLICK` [ino:917-947](../MBI_vWI_003/MBI_vWI_003.ino#L917-L947); `RANDOM_DELAY_MIN/MAX` [ino:960](../MBI_vWI_003/MBI_vWI_003.ino#L960) | random delay elapsed [ino:987-991](../MBI_vWI_003/MBI_vWI_003.ino#L987-L991) |
| `PRE_WINDOW` [ino:1003](../MBI_vWI_003/MBI_vWI_003.ino#L1003) | after delay | `CUE_DURATION` [ino:1026](../MBI_vWI_003/MBI_vWI_003.ino#L1026), `INTERVAL_MIN` [ino:1030](../MBI_vWI_003/MBI_vWI_003.ino#L1030); lick handling reads `ENFORCE_NO_LICK`,`EARLY_LICK_ABORT`,`ABORT_MIN/MAX`,`QUININE_*` [ino:1764-1813](../MBI_vWI_003/MBI_vWI_003.ino#L1764-L1813) | `INTERVAL_MIN`, or abort |
| `RESPONSE_WINDOW` [ino:1051](../MBI_vWI_003/MBI_vWI_003.ino#L1051) | after pre-window | mode flags, `TARGET`, `INTERVAL_MAX` | see [section 3](#3-mode-flags-hybrid-pavlovian-operant) |
| `POST_WINDOW` [ino:1365](../MBI_vWI_003/MBI_vWI_003.ino#L1365) | OPERANT window closed | `TRIAL_DURATION` [ino:1389](../MBI_vWI_003/MBI_vWI_003.ino#L1389), `STIM_CANCEL_EOT` [ino:1402](../MBI_vWI_003/MBI_vWI_003.ino#L1402) | late lick -> abort; `TRIAL_DURATION` -> ITI |
| `REWARD` [ino:1417](../MBI_vWI_003/MBI_vWI_003.ino#L1417) | reward lick or target | `REWARD_DURATION`,`REWARD_DELAY`,`P_JUICE_HI_OR_LOW`,`STIM_CANCEL_ON_REW` | `TRIAL_DURATION` [ino:1508](../MBI_vWI_003/MBI_vWI_003.ino#L1508) |
| `ABORT_TRIAL` [ino:1523](../MBI_vWI_003/MBI_vWI_003.ino#L1523) | early or late lick | `TRIAL_DURATION` [ino:1558](../MBI_vWI_003/MBI_vWI_003.ino#L1558) | `TRIAL_DURATION` |
| `INTERTRIAL` [ino:1613](../MBI_vWI_003/MBI_vWI_003.ino#L1613) | trial over | `ITI` [ino:1676](../MBI_vWI_003/MBI_vWI_003.ino#L1676); accepts `P`,`O` [ino:1660-1674](../MBI_vWI_003/MBI_vWI_003.ino#L1660-L1674) | ITI elapsed and (no update started or `O` received) |

Per-loop helpers run in most states: `checkShock` [ino:1965](../MBI_vWI_003/MBI_vWI_003.ino#L1965) and `checkChR2Stim` [ino:1978](../MBI_vWI_003/MBI_vWI_003.ino#L1978). A result code is sent **only on ITI entry** [ino:1641-1644](../MBI_vWI_003/MBI_vWI_003.ino#L1641-L1644); trials that end in `IDLE_STATE` (error branches, `Q`) send none.

---

## 3. Mode flags: `HYBRID`, `PAVLOVIAN`, `OPERANT`

```mermaid
flowchart TD
  A{"HYBRID == 1 ?"} -->|yes| H["HYBRID<br/>PAVLOVIAN and OPERANT ignored"]
  A -->|no| B{"PAVLOVIAN == 1<br/>and OPERANT == 0 ?"}
  B -->|yes| P["PAVLOVIAN"]
  B -->|no| C{"OPERANT == 1<br/>and PAVLOVIAN == 0 ?"}
  C -->|yes| O["OPERANT"]
  C -->|no| D{"OPERANT == 1<br/>and PAVLOVIAN == 1 ?"}
  D -->|yes| M["MIXED: pavlovian or operant<br/>decided per trial at INIT_TRIAL<br/>dice ≤ PERCENT_PAVLOVIAN"]
  D -->|no| E["ERROR: all zero<br/>abort tone, message, IDLE_STATE"]
```

Evaluated in this order [ino:1053](../MBI_vWI_003/MBI_vWI_003.ino#L1053) [ino:1114](../MBI_vWI_003/MBI_vWI_003.ino#L1114) [ino:1171](../MBI_vWI_003/MBI_vWI_003.ino#L1171) [ino:1230](../MBI_vWI_003/MBI_vWI_003.ino#L1230) [ino:1350-1355](../MBI_vWI_003/MBI_vWI_003.ino#L1350-L1355); the lick handler uses the same chain [ino:1731-1737](../MBI_vWI_003/MBI_vWI_003.ino#L1731-L1737). Defaults: `HYBRID=1`, `PAVLOVIAN=0`, `OPERANT=0` [ino:510-512](../MBI_vWI_003/MBI_vWI_003.ino#L510-L512).

| Mode | Lick in window | At `TARGET` | At `INTERVAL_MAX` | Result codes |
|---|---|---|---|---|
| **HYBRID** [T] | -> `REWARD` [ino:1817-1837](../MBI_vWI_003/MBI_vWI_003.ino#L1817-L1837) | no lick yet -> `REWARD` [ino:1081-1092](../MBI_vWI_003/MBI_vWI_003.ino#L1081-L1092) | only if `TARGET > INTERVAL_MAX`: lamp on, alert tone, **`IDLE_STATE`**, no result [ino:1095-1106](../MBI_vWI_003/MBI_vWI_003.ino#L1095-L1106) | lick `CORRECT_OP_HYBRID` [ino:1836](../MBI_vWI_003/MBI_vWI_003.ino#L1836); target `PAVLOV_HYBRID` [ino:1091](../MBI_vWI_003/MBI_vWI_003.ino#L1091) |
| **PAVLOVIAN** [T] | logged only, no state change [ino:1842-1862](../MBI_vWI_003/MBI_vWI_003.ino#L1842-L1862) | -> `REWARD` [ino:1141-1152](../MBI_vWI_003/MBI_vWI_003.ino#L1141-L1152) | `TARGET > INTERVAL_MAX`: -> `IDLE_STATE` [ino:1154-1164](../MBI_vWI_003/MBI_vWI_003.ino#L1154-L1164) | `CORRECT` [ino:1443-1445](../MBI_vWI_003/MBI_vWI_003.ino#L1443-L1445) |
| **OPERANT** [T] | -> `REWARD` [ino:1866-1886](../MBI_vWI_003/MBI_vWI_003.ino#L1866-L1886) | marker `TARGET_TIME` only, stays [ino:1200-1209](../MBI_vWI_003/MBI_vWI_003.ino#L1200-L1209) | -> `POST_WINDOW` [ino:1211-1223](../MBI_vWI_003/MBI_vWI_003.ino#L1211-L1223) | lick `CORRECT` [ino:1443-1445](../MBI_vWI_003/MBI_vWI_003.ino#L1443-L1445); none `NO_LICK` [ino:1394-1396](../MBI_vWI_003/MBI_vWI_003.ino#L1394-L1396); late lick `LATE_LICK` [ino:1912](../MBI_vWI_003/MBI_vWI_003.ino#L1912) |
| **MIXED** (dice [T]) | pavlovian or operant row, per trial [ino:1232](../MBI_vWI_003/MBI_vWI_003.ino#L1232) [ino:1292](../MBI_vWI_003/MBI_vWI_003.ino#L1292) | as chosen | as chosen | `CORRECT` / `NO_LICK` / `LATE_LICK` |
| **none set** [T] | n/a | n/a | n/a | error branch [ino:1351-1355](../MBI_vWI_003/MBI_vWI_003.ino#L1351-L1355): no `$4`, no `WINDOW_OPEN`, no result; trial dumped to `IDLE_STATE` |

Result codes (sent as `` `n `` on ITI entry only, [ino:378-383](../MBI_vWI_003/MBI_vWI_003.ino#L378-L383)). The host stores the number **+1** [ArduinoConnection.m:391](../ArduinoConnection.m#L391) (`Trials(i).Code`, 1-based, e.g. for the stacked bar) and the name comes from the firmware's list [ino:388-395](../MBI_vWI_003/MBI_vWI_003.ino#L388-L395):

| Code | MATLAB `Code` (+1) | Name | Produced by |
|---|---|---|---|
| 0 | 1 | `CORRECT` | PAVLOVIAN/OPERANT/mixed trial that reached `REWARD` [ino:1443-1445](../MBI_vWI_003/MBI_vWI_003.ino#L1443-L1445) |
| 1 | 2 | `EARLY_LICK` | enforced pre-window lick inside the abort window [ino:1782](../MBI_vWI_003/MBI_vWI_003.ino#L1782) |
| 2 | 3 | `LATE_LICK` | OPERANT late-window lick [ino:1912](../MBI_vWI_003/MBI_vWI_003.ino#L1912) |
| 3 | 4 | `NO_LICK` | OPERANT window closed without a lick [ino:1395](../MBI_vWI_003/MBI_vWI_003.ino#L1395) |
| 4 | 5 | `CORRECT_OP_HYBRID` | HYBRID lick before target [ino:1836](../MBI_vWI_003/MBI_vWI_003.ino#L1836) |
| 5 | 6 | `PAVLOV_HYBRID` | HYBRID target reached with no lick [ino:1091](../MBI_vWI_003/MBI_vWI_003.ino#L1091) |

Event markers (`&n t`, `n` = position in the enum [ino:321-344](../MBI_vWI_003/MBI_vWI_003.ino#L321-L344), MATLAB `EventMarkers` use `n`+1; names as sent by the firmware [ino:347-370](../MBI_vWI_003/MBI_vWI_003.ino#L347-L370)): 0 `TRIAL_INIT`, 1 `HOUSE_LAMP_OFF`, 2 `CUE_ON`, 3 `WINDOW_OPEN`, 4 `TARGET_TIME`, 5 `WINDOW_CLOSED`, 6 `TRIAL_END`, 7 `ITI`, 8 `LICK`, 9 `REWARD`, 10 `QUININE` (never sent, [section 11](#11-gotchas) item 7), 11 `ABORT`, 12 `CORRECT_LICK`, 13 `PAVLOVIAN`, 14 `OPERANT`, 15 `HYBRID`, 16 `FIRST_LICK`, 17 `CHR2_STIM_REQ`, 18 `CH2R_STIM_END` (receipt from opto), 19 `JUICE_HIGH`, 20 `JUICE_LOW`, 21 `EVENT_LATE_WINDOW` (never sent).

Details that matter for interactions:

- Mixed trial type is rolled **only** when `OPERANT==1 && PAVLOVIAN==1 && HYBRID==0` [ino:895-897](../MBI_vWI_003/MBI_vWI_003.ino#L895-L897); `dice <= PERCENT_PAVLOVIAN` [ino:897](../MBI_vWI_003/MBI_vWI_003.ino#L897) -> pavlovian, with `random(1,100)` giving 1..99 (Arduino excludes the upper bound). `PERCENT_PAVLOVIAN=0` is always operant **[T]**, `100` always pavlovian **[T]**. `PERCENT_PAVLOVIAN` is inert in every other mode.
- Trial-type markers: `HYBRID` and mixed `PAVLOVIAN`/`OPERANT` are sent at `INIT_TRIAL` [ino:900](../MBI_vWI_003/MBI_vWI_003.ino#L900) [ino:913](../MBI_vWI_003/MBI_vWI_003.ino#L913); pure PAVLOVIAN/OPERANT send theirs when the window opens [ino:1120](../MBI_vWI_003/MBI_vWI_003.ino#L1120) [ino:1177](../MBI_vWI_003/MBI_vWI_003.ino#L1177).
- `reward()` sets `CODE_CORRECT` only if `HYBRID == 0` [ino:1443-1445](../MBI_vWI_003/MBI_vWI_003.ino#L1443-L1445); in HYBRID the code was already set by the lick or the target.
- The window-close error path for HYBRID/PAVLOVIAN ends the whole run in `IDLE_STATE`; the operant path deliberately has the lamp/alert commented out [ino:1212-1213](../MBI_vWI_003/MBI_vWI_003.ino#L1212-L1213).
- Mode and the rest of the trial are independent otherwise: `ENFORCE_NO_LICK`, quinine, shock, stim and reward parameters behave identically in every mode (matrix in [section 8](#8-which-parameters-are-inert-when)).

---

## 4. Pre-window licks: `ENFORCE_NO_LICK`, abort, quinine

```mermaid
flowchart TD
  L["lick edge while state = PRE_WINDOW"] --> E{"ENFORCE_NO_LICK == 1 ?"}
  E -->|no| N["log LICK marker only<br/>stay in PRE_WINDOW<br/>no quinine, no abort, no first-lick"]
  E -->|yes| Q{"QUININE_MIN < t < QUININE_MAX<br/>and QUININE_TIMEOUT elapsed ?"}
  Q -->|yes| QT["quinine tone<br/>QUININE_DURATION"]
  Q -->|no| W
  QT --> W{"EARLY_LICK_ABORT == 1<br/>and ABORT_MIN < t < ABORT_MAX ?"}
  W -->|yes| AB["CODE_EARLY_LICK, state = ABORT_TRIAL<br/>first-lick marker, pin, first-lick stim"]
  W -->|no| T["tolerated: logged, trial continues<br/>first-lick NOT set"]
```

(`t` = ms since cue.) Code: [ino:1766](../MBI_vWI_003/MBI_vWI_003.ino#L1766) enforced branch, quinine [ino:1772](../MBI_vWI_003/MBI_vWI_003.ino#L1772), abort test [ino:1781](../MBI_vWI_003/MBI_vWI_003.ino#L1781), abort actions [ino:1782-1793](../MBI_vWI_003/MBI_vWI_003.ino#L1782-L1793), non-enforced branch [ino:1802-1812](../MBI_vWI_003/MBI_vWI_003.ino#L1802-L1812). Each outcome below was executed in both HYBRID and OPERANT **[T]**; the mode never changes the pre-window outcome, only what follows it.

| `ENFORCE_NO_LICK` | `EARLY_LICK_ABORT` | `ABORT_MIN` / `ABORT_MAX` | Lick at t (pre-window) | Outcome |
|---|---|---|---|---|
| 1 | 1 | `0` / `3333` (defaults) | 1000 | abort, `EARLY_LICK` |
| 1 | 1 | `500` / `3333` | 200 | **tolerated** (lick marker, quinine if configured), trial continues |
| 1 | 1 | `500` / `3333` | 600 | abort |
| 1 | 1 | `0` / `800` | 500 | abort |
| 1 | 1 | `0` / `800` | 1000 | tolerated (past `ABORT_MAX`) |
| 1 | 0 | any | any | tolerated: `EARLY_LICK_ABORT` is the abort switch |
| 0 or 2 | any | any | any | logged only; `EARLY_LICK_ABORT`, `ABORT_*`, `QUININE_*` are **inert** |

Consequences:

- **Effective abort window = (`ABORT_MIN`, min(`ABORT_MAX`, `INTERVAL_MIN`))**, both ends exclusive [ino:1781](../MBI_vWI_003/MBI_vWI_003.ino#L1781). After `INTERVAL_MIN` the state is `RESPONSE_WINDOW`, which never calls `rxnWindowLickActions` [ino:1730-1731](../MBI_vWI_003/MBI_vWI_003.ino#L1730-L1731), so `ABORT_MAX > INTERVAL_MIN` has no extra effect **[T]**. Default `ABORT_MIN=0` means "no reaction licks tolerated"; the source comment says to use 500 for the beginner task [ino:531](../MBI_vWI_003/MBI_vWI_003.ino#L531).
- **Quinine is tied to enforcement**, not to abort: a tolerated lick (`ABORT_MIN` not yet passed, or `EARLY_LICK_ABORT=0`) still fires quinine if `QUININE_MIN < t < QUININE_MAX` **[T]**. Defaults `QUININE_MAX=0` [ino:526](../MBI_vWI_003/MBI_vWI_003.ino#L526) make quinine never fire **[T]**. `EVENT_QUININE` is never sent [ino:332](../MBI_vWI_003/MBI_vWI_003.ino#L332), so quinine deliveries leave no marker.
- **"First lick" bookkeeping happens only on an aborting lick** in this state [ino:1785-1793](../MBI_vWI_003/MBI_vWI_003.ino#L1785-L1793). A tolerated or non-enforced pre-window lick does not set `_first_lick_received`, does not raise `PIN_FIRST_LICK`, does not trigger `P_STIM_ON_FLICK`, and does not count for `STIM_CANCEL_FLICK` or `P_STIM_I_NOLICK` (**[T]** for the `ENFORCE_NO_LICK=0` case; the tolerated case takes the same code path); the first lick in the response window will be reported as the "first lick" (see [section 7](#7-opto-stimulation-parameters)).
- A lick is **edge-triggered**: `checkLick` acts only when `_lick_state` is false [ino:1727](../MBI_vWI_003/MBI_vWI_003.ino#L1727) and clears it when the lick ends [ino:1744-1748](../MBI_vWI_003/MBI_vWI_003.ino#L1744-L1748). A lick that starts in `PRE_WINDOW` and continues into the response window is not re-counted as a window lick **[T]** (last row of the [section 1](#1-short-answer-enforce_no_lick-x-hybridoperant) table).
- Licks before the cue (`INIT_TRIAL`) are only logged, never aborting [ino:1729](../MBI_vWI_003/MBI_vWI_003.ino#L1729) [ino:1754-1760](../MBI_vWI_003/MBI_vWI_003.ino#L1754-L1760).
- An aborted trial is not shortened: `ABORT_TRIAL` waits until `TRIAL_DURATION` after trial start before the ITI begins [ino:1558](../MBI_vWI_003/MBI_vWI_003.ino#L1558) **[T]**.

---

## 5. Timing parameters

Intended ordering: `INTERVAL_MIN` < `TARGET` <= `INTERVAL_MAX` <= `TRIAL_DURATION` (defaults 3333 < 5000 <= 7000 <= 7000). Nothing validates it [ino:866-875](../MBI_vWI_003/MBI_vWI_003.ino#L866-L875); what happens when violated:

| Setting | Effect | |
|---|---|---|
| `TARGET < INTERVAL_MIN` | `TARGET` is only tested inside `RESPONSE_WINDOW` [ino:1081](../MBI_vWI_003/MBI_vWI_003.ino#L1081), so the HYBRID/PAVLOVIAN reward fires the moment the window opens (~`INTERVAL_MIN`) | [T] |
| `TARGET > INTERVAL_MAX` | HYBRID/PAVLOVIAN never reach the target: window closes -> `IDLE_STATE`, no reward, no result code. `TARGET == INTERVAL_MAX` still rewards (target is tested before the close, [ino:1081](../MBI_vWI_003/MBI_vWI_003.ino#L1081) then [ino:1095](../MBI_vWI_003/MBI_vWI_003.ino#L1095)) | [T] both |
| `TARGET` in OPERANT | marker `TARGET_TIME` only [ino:1200-1209](../MBI_vWI_003/MBI_vWI_003.ino#L1200-L1209); no behavioral effect | [T] |
| `TRIAL_DURATION <= INTERVAL_MAX` | OPERANT `POST_WINDOW` lasts zero time: a "late lick" cannot be detected. **True for the defaults** (both 7000) | [T] |
| `TRIAL_DURATION > INTERVAL_MAX` | late window = `TRIAL_DURATION - INTERVAL_MAX`; a lick in it -> `ABORT_TRIAL`, `LATE_LICK`, 132 Hz 500 ms tone [ino:1906](../MBI_vWI_003/MBI_vWI_003.ino#L1906) [ino:1543](../MBI_vWI_003/MBI_vWI_003.ino#L1543) [ino:2198-2201](../MBI_vWI_003/MBI_vWI_003.ino#L2198-L2201) | [T] |
| `CUE_DURATION > INTERVAL_MIN` | cue LED is switched off only in `PRE_WINDOW` [ino:1026-1028](../MBI_vWI_003/MBI_vWI_003.ino#L1026-L1028) and at ITI entry [ino:1622](../MBI_vWI_003/MBI_vWI_003.ino#L1622), so it stays on until the ITI | [T] |

Clocks: `INTERVAL_MIN/MAX`, `TARGET`, `ABORT_*`, `QUININE_*`, `SHOCK_*`, `CHR2_STIM_TIME` and the `POST_WINDOW` end are relative to **cue onset**. `REWARD`/`ABORT_TRIAL` end relative to **trial start + random pre-cue delay** [ino:1508](../MBI_vWI_003/MBI_vWI_003.ino#L1508) [ino:1558](../MBI_vWI_003/MBI_vWI_003.ino#L1558) (equal to cue time to within a loop pass). `ITI` counts from ITI entry [ino:1676](../MBI_vWI_003/MBI_vWI_003.ino#L1676). Period per trial ~ `RANDOM_DELAY` + `TRIAL_DURATION` + `ITI`. `RANDOM_DELAY_MIN/MAX` feed `random(min,max)` [ino:960](../MBI_vWI_003/MBI_vWI_003.ino#L960) whose upper bound is exclusive (Arduino semantics).

---

## 6. Reward parameters

```mermaid
flowchart TD
  R["enter REWARD"] --> D{"REWARD_DURATION != 0 ?"}
  D -->|no| M0["no valve, no tone"]
  D -->|yes| W{"REWARD_DELAY == 0 ?"}
  W -->|yes| V["valve ON now + reward tone"]
  W -->|no| T["start delay timer + reward tone<br/>valve opens when delay elapsed"]
  M0 --> EV
  EV -->|no| Z["delay timer never armed: 0 ms pulse and EVENT_REWARD at once<br/>only if no delayed reward since the last IDLE_STATE;<br/>otherwise neither (stale flag, see section 11 item 13)"]
  V --> EV
  T --> EV2["EVENT_REWARD sent when valve opens"]
  EV{"REWARD_DELAY == 0 ?"} -->|yes| S["EVENT_REWARD sent now"]
  J["P_JUICE_HI_OR_LOW != 0:<br/>dice ≤ P: duration x4 and JUICE_HIGH<br/>dice ≤ 2P: duration /4 and JUICE_LOW<br/>else normal"] -.-> V
```

Code: entry block [ino:1421-1471](../MBI_vWI_003/MBI_vWI_003.ino#L1421-L1471); delay/valve logic [ino:1482-1497](../MBI_vWI_003/MBI_vWI_003.ino#L1482-L1497); valve off [ino:1500-1506](../MBI_vWI_003/MBI_vWI_003.ino#L1500-L1506).

- Default: 100 ms pulse [T]. `REWARD_DELAY=500`: valve opens 500 ms later and `EVENT_REWARD` is stamped then [ino:1490](../MBI_vWI_003/MBI_vWI_003.ino#L1490) [T]; with no delay it is stamped at entry [ino:1439-1442](../MBI_vWI_003/MBI_vWI_003.ino#L1439-L1442).
- `REWARD_DURATION=0`: **no valve and no tone, but `EVENT_REWARD` is still sent** (delay 0) [ino:1423](../MBI_vWI_003/MBI_vWI_003.ino#L1423) [ino:1439-1442](../MBI_vWI_003/MBI_vWI_003.ino#L1439-L1442) [T]. With `REWARD_DELAY != 0` as well, the delay timer is never armed [ino:1432](../MBI_vWI_003/MBI_vWI_003.ino#L1432), and what happens depends on `_reward_delay_complete`, which is cleared only at `IDLE_STATE` entry [ino:833](../MBI_vWI_003/MBI_vWI_003.ino#L833) and when a nonzero delay is armed [ino:1431](../MBI_vWI_003/MBI_vWI_003.ino#L1431), never at `INIT_TRIAL` or ITI. Only if no delayed reward has happened since the last `IDLE_STATE` is the flag still false, and then a **zero-length** valve pulse and `EVENT_REWARD` fire immediately [T]. After any earlier delayed reward the flag is stale-true, the delay block [ino:1482](../MBI_vWI_003/MBI_vWI_003.ino#L1482) is skipped, and **neither `EVENT_REWARD` nor any valve pulse occurs** [T] (e.g. `REWARD_DELAY=500`, trial 1 rewarded, then `REWARD_DURATION=0` sent in the ITI).
- `P_JUICE_HI_OR_LOW` (percent): `dice <= P` -> **4x** duration [ino:1459](../MBI_vWI_003/MBI_vWI_003.ino#L1459); `dice <= 2P` -> **1/4x** [ino:1463](../MBI_vWI_003/MBI_vWI_003.ino#L1463); otherwise normal; with `P=20`: dice 10 -> 400 ms, dice 30 -> 25 ms, dice 70 -> 100 ms [T]. The comments in the file say 2x and 0.5x [ino:341-342](../MBI_vWI_003/MBI_vWI_003.ino#L341-L342); the code is 4x and 1/4x. By the code (not executed) `P >= 50` leaves no normal trials and `P=100` is always high, since the dice is `random(1,100)` = 1..99.
- The same duration/dice apply in every mode; `REWARD` is reached from HYBRID (lick or target), PAVLOVIAN (target), OPERANT (lick).
- A stimulated trial can be cancelled at reward entry by `STIM_CANCEL_ON_REW` [ino:1450-1453](../MBI_vWI_003/MBI_vWI_003.ino#L1450-L1453).

---

## 7. Opto-stimulation parameters

Three independent ways to request a stim (digital trigger to the opto controller on `PIN_CHR2` [ino:248](../MBI_vWI_003/MBI_vWI_003.ino#L248); receipt back on `PIN_RECEIPT` [ino:258](../MBI_vWI_003/MBI_vWI_003.ino#L258); cancel line `PIN_CANCEL_CHR2` [ino:250](../MBI_vWI_003/MBI_vWI_003.ino#L250)):

```mermaid
flowchart TD
  I["INIT_TRIAL"] --> U{"P_STIM_UNCONDITIONAL > 0 ?"}
  U -->|yes| UD["dice ≤ P_STIM_UNCONDITIONAL<br/>sets trial_is_stimulated"]
  UD --> BL{"CHR2_STIM_TIME ><br/>TRIAL_DURATION + ITI ?"}
  BL -->|yes| BS["trigger raised at lights-off<br/>no STIM_REQ marker"]
  BL -->|no| LP
  U -->|no| NL{"P_STIM_I_NOLICK > 0 ?"}
  NL -->|yes| ARM["arm conditional check"]
  NL -->|no| NONE["no per-trial stim flag set"]
  ARM --> LP
  LP["each loop: checkChR2Stim"] --> C1{"I_NOLICK == 1, armed,<br/>t > CHR2_STIM_TIME, no first lick ?"}
  C1 -->|yes| C1D["dice ≤ P_STIM_I_NOLICK<br/>sets trial_is_stimulated"]
  C1 --> C2
  C1D --> C2{"t > CHR2_STIM_TIME and<br/>trial_is_stimulated and not yet requested ?"}
  C2 -->|yes| REQ["trigger raised, STIM_REQ marker"]
  FL["first lick of the trial<br/>(not a tolerated or non-enforced pre-window lick)"] --> F1{"P_STIM_ON_FLICK > 0 ?"}
  F1 -->|yes| F2["dice ≤ P_STIM_ON_FLICK and<br/>IF_FLICKSTIM filter passes<br/>-> trigger raised, STIM_REQ marker"]
```

| Mechanism | Parameters | Code | Gotchas |
|---|---|---|---|
| Unconditional | `P_STIM_UNCONDITIONAL` (percent), `CHR2_STIM_TIME` (ms rel. cue; **strictly greater than** t) | [ino:917-939](../MBI_vWI_003/MBI_vWI_003.ino#L917-L939) [ino:1991-1998](../MBI_vWI_003/MBI_vWI_003.ino#L1991-L1998) | `CHR2_STIM_TIME > TRIAL_DURATION + ITI` (e.g. 17001) = baseline stim at lights-off, **no `STIM_REQ` marker** [T]. Header's "negative time for lights-off" is stale (host/firmware cannot send negatives). |
| Conditional on no lick | `P_STIM_I_NOLICK`, `CHR2_STIM_TIME` | [ino:941-947](../MBI_vWI_003/MBI_vWI_003.ino#L941-L947) [ino:1979-1989](../MBI_vWI_003/MBI_vWI_003.ino#L1979-L1989) | Armed when `> 0` but the dice is rolled only when `== 1` [ino:1979](../MBI_vWI_003/MBI_vWI_003.ino#L1979): values 2..100 never stimulate [T]; `1` stimulates ~1/99 of trials. Ignored if `P_STIM_UNCONDITIONAL > 0` (`else if`) [T]. "No lick" means no *first lick*, so pre-window licks that are tolerated or non-enforced do not block it [T]; an aborting early lick does [T]. |
| On first lick | `P_STIM_ON_FLICK`, `IF_FLICKSTIM_EARLY1_REW2_ALL0` (0 all, 1 early `lick < INTERVAL_MIN`, 2 rewarded `INTERVAL_MIN < lick < INTERVAL_MAX`) | [ino:2017-2051](../MBI_vWI_003/MBI_vWI_003.ino#L2017-L2051) [ino:2026](../MBI_vWI_003/MBI_vWI_003.ino#L2026) | Independent of the other two (4/1/25 change [ino:19](../MBI_vWI_003/MBI_vWI_003.ino#L19)). Does **not** set `_trial_is_stimulated` [ino:2029](../MBI_vWI_003/MBI_vWI_003.ino#L2029), so `STIM_CANCEL_*` never cancel it [T]. Called from every lick-action function on the first lick, including ITI licks [T]. |

Cancel conditions (all need `_trial_is_stimulated`, i.e. mechanisms 1-2 only): `STIM_CANCEL_FLICK` on first lick [ino:2007-2009](../MBI_vWI_003/MBI_vWI_003.ino#L2007-L2009); `STIM_CANCEL_LICK_WIN_STIM` on first lick after the request [ino:2011-2013](../MBI_vWI_003/MBI_vWI_003.ino#L2011-L2013); `STIM_CANCEL_ON_REW` at reward entry [ino:1450-1453](../MBI_vWI_003/MBI_vWI_003.ino#L1450-L1453) [T]; `STIM_CANCEL_EOT` at end of `POST_WINDOW` only, i.e. OPERANT trials that time out [ino:1402-1404](../MBI_vWI_003/MBI_vWI_003.ino#L1402-L1404): a rewarded HYBRID trial is never cancelled at EOT [T] (OPERANT no-lick is [T]).

Interaction with the lick/mode logic:

- The "first lick" is the first lick processed by an action function that sets `_first_lick_received`: abort-window lick, response-window lick (any mode), late lick, reward-state lick, abort-state lick, ITI lick [ino:1785](../MBI_vWI_003/MBI_vWI_003.ino#L1785) [ino:1822](../MBI_vWI_003/MBI_vWI_003.ino#L1822) [ino:1872](../MBI_vWI_003/MBI_vWI_003.ino#L1872) [ino:1894](../MBI_vWI_003/MBI_vWI_003.ino#L1894) [ino:1924](../MBI_vWI_003/MBI_vWI_003.ino#L1924) [ino:1945](../MBI_vWI_003/MBI_vWI_003.ino#L1945). So with `ENFORCE_NO_LICK=0` a lick at 1000 does not raise the cancel line, but a lick at 4000 does [T].
- **HYBRID passes a stale lick time**: `hybridLickActions` never assigns `_lick_time` [ino:1817-1838](../MBI_vWI_003/MBI_vWI_003.ino#L1817-L1838) but passes it to `considerFirstLickStim` [ino:1828](../MBI_vWI_003/MBI_vWI_003.ino#L1828). With `HYBRID=1` the first-lick filter (`IF_FLICKSTIM_EARLY1_REW2_ALL0` 1 or 2) therefore sees the previous lick's time (0 on a fresh run): filter 1 ("early only") stimulates a lick at 4000, filter 2 ("rewarded only") does not [T]. In OPERANT/PAVLOVIAN the time is set correctly [ino:1867](../MBI_vWI_003/MBI_vWI_003.ino#L1867) [ino:1843](../MBI_vWI_003/MBI_vWI_003.ino#L1843) and the filters behave as documented [T].
- `ENFORCE_NO_LICK=1` + `ABORT_MIN`: an aborting early lick is a first lick, so it can trigger `P_STIM_ON_FLICK` (executed with filter 1) [T] and cancel via `STIM_CANCEL_FLICK` [T].
- Stale flags: `_trial_is_stimulated`/`_stimulation_requested` are only (re)set inside the two stim branches of `INIT_TRIAL` or at `IDLE_STATE` entry [ino:828](../MBI_vWI_003/MBI_vWI_003.ino#L828). Setting `P_STIM_UNCONDITIONAL` back to 0 mid-run leaves the previous trial's flag, so cancel rules can still fire (no new stim is requested) [T].

---

## 8. Which parameters are inert when

"Live" means the parameter can change behavior in that configuration; "inert" means it is never read there.

| Parameter(s) | Live when | Inert when |
|---|---|---|
| `HYBRID` | always | -- (when `1` it overrides `PAVLOVIAN`/`OPERANT`) |
| `PAVLOVIAN`, `OPERANT` | `HYBRID != 1` | `HYBRID == 1` [T] |
| `PERCENT_PAVLOVIAN` | `OPERANT==1 && PAVLOVIAN==1 && HYBRID==0` [ino:895-897](../MBI_vWI_003/MBI_vWI_003.ino#L895-L897) | every other mode |
| `ENFORCE_NO_LICK` | always, but only for licks in `PRE_WINDOW` | never inert in any mode [T] |
| `EARLY_LICK_ABORT`, `ABORT_MIN`, `ABORT_MAX` | `ENFORCE_NO_LICK == 1` [ino:1766-1781](../MBI_vWI_003/MBI_vWI_003.ino#L1766-L1781) | `ENFORCE_NO_LICK != 1` [T]; `ABORT_MAX` beyond `INTERVAL_MIN` [T] |
| `QUININE_DURATION/TIMEOUT/MIN/MAX` | `ENFORCE_NO_LICK == 1` [ino:1772](../MBI_vWI_003/MBI_vWI_003.ino#L1772) | `ENFORCE_NO_LICK != 1` [T]; default `QUININE_MAX=0` |
| `TARGET` | HYBRID, PAVLOVIAN, mixed-pavlovian (reward time) | OPERANT: marker only [T] |
| `INTERVAL_MIN` | always (pre-window length); also `IF_FLICKSTIM` filters | -- |
| `INTERVAL_MAX` | always (window close); HYBRID/PAVLOVIAN: only as an error limit | -- |
| `TRIAL_DURATION` | always (end of trial); late window only OPERANT with `TRIAL_DURATION > INTERVAL_MAX` | late window inert for HYBRID/PAVLOVIAN [T] |
| `REWARD_DURATION`, `REWARD_DELAY`, `P_JUICE_HI_OR_LOW` | any trial that reaches `REWARD` | aborted / no-lick OPERANT trials |
| `CUE_DURATION` | always | -- |
| `SHOCK_ON/MIN/MAX` | `SHOCK_ON != 0`; same in every mode, in `PRE_WINDOW` through `INTERTRIAL` [ino:1024](../MBI_vWI_003/MBI_vWI_003.ino#L1024) [ino:1658](../MBI_vWI_003/MBI_vWI_003.ino#L1658) | `SHOCK_ON == 0`; not evaluated in `INIT_TRIAL` or `IDLE_STATE` |
| `ANALOG_LICK` | latched into `_analog_lick_mode` only in `IDLE_STATE` [ino:847-851](../MBI_vWI_003/MBI_vWI_003.ino#L847-L851): a change made in the ITI takes effect after the next IDLE | -- |
| `A_LICK_THRESH` | read on every `getLickState()` call [ino:2156](../MBI_vWI_003/MBI_vWI_003.ino#L2156), i.e. every loop pass, and only while `_analog_lick_mode` is true: a change applied in the ITI takes effect at once | `_analog_lick_mode` false (needs `ANALOG_LICK` latched at the last IDLE) |
| `P_STIM_UNCONDITIONAL`, `CHR2_STIM_TIME` | mechanism 1 | -- |
| `P_STIM_I_NOLICK` | mechanism 2, value exactly `1`, and `P_STIM_UNCONDITIONAL == 0` | values `>1`; if unconditional is on |
| `P_STIM_ON_FLICK`, `IF_FLICKSTIM_...` | mechanism 3 (independent of the other two) | `P_STIM_ON_FLICK == 0` |
| `STIM_CANCEL_*` | mechanisms 1-2 (`_trial_is_stimulated`) | mechanism 3 [T]; `STIM_CANCEL_EOT` also inert outside OPERANT `POST_WINDOW` [T] |
| `_DEBUG` | verbose text only | -- |

Derived per-trial values (computed from parameters, never set by the host): `_preCueDelay` [ino:960](../MBI_vWI_003/MBI_vWI_003.ino#L960); `_mixed_is_pavlovian` [ino:895-908](../MBI_vWI_003/MBI_vWI_003.ino#L895-L908); `_trial_is_stimulated` [ino:923-929](../MBI_vWI_003/MBI_vWI_003.ino#L923-L929); `_reward_duration_this_trial` [ino:1456-1468](../MBI_vWI_003/MBI_vWI_003.ino#L1456-L1468); `_first_lick_received` [ino:890](../MBI_vWI_003/MBI_vWI_003.ino#L890); `_resultCode` (last writer wins: abort, late, no-lick, correct, hybrid).

---

## 9. When parameters can change

Firmware side:

- `P a0 a1#` is applied **only** in `IDLE_STATE` [ino:866-875](../MBI_vWI_003/MBI_vWI_003.ino#L866-L875) and `INTERTRIAL` [ino:1660-1668](../MBI_vWI_003/MBI_vWI_003.ino#L1660-L1668); in any other state it is silently dropped **[T]**. `_stateCanUpdateParams` advertises exactly these two states to the host [ino:309](../MBI_vWI_003/MBI_vWI_003.ino#L309) [ino:2368](../MBI_vWI_003/MBI_vWI_003.ino#L2368).
- A new value therefore takes effect from the **next** `INIT_TRIAL` (mode flags are read at `INIT_TRIAL` and in the response window; nothing re-reads them mid-trial) **[T]** (executed: `HYBRID` 1->0 sent in the ITI, the following trial carries no `HYBRID` marker).
- After the first `P` of an ITI, the ITI does not end until the host sends `O#` [ino:1670-1679](../MBI_vWI_003/MBI_vWI_003.ino#L1670-L1679) **[T]**. Without any `P` it ends on the timer alone.
- `getArguments` parses **non-negative decimal digits only** [ino:2340-2356](../MBI_vWI_003/MBI_vWI_003.ino#L2340-L2356): `P 11 -5` stores 0 **[T]**, and `_params[_arguments[0]]` is not bounds-checked [ino:872](../MBI_vWI_003/MBI_vWI_003.ino#L872).
- `R#` re-runs `mySetup()` [ino:665-667](../MBI_vWI_003/MBI_vWI_003.ino#L665-L667), which does **not** reset `_params` (not in its reset list [ino:740-775](../MBI_vWI_003/MBI_vWI_003.ino#L740-L775)) and re-sends current values [ino:2381](../MBI_vWI_003/MBI_vWI_003.ino#L2381); only a power cycle restores the defaults.

Host (MATLAB) side:

- The parameter table is an editable `uitable` with no range/consistency check [MouseBehaviorInterface.m:109-116](../MouseBehaviorInterface.m#L109-L116); edits go through `OnParamChangedViaGUI` -> `UpdateParams_AddToQueue` -> `UpdateParams_Execute` [MouseBehaviorInterface.m:2080-2089](../MouseBehaviorInterface.m#L2080-L2089). The queue is flushed only while `StateCanUpdateParams(State)` [ArduinoConnection.m:458](../ArduinoConnection.m#L458), learned from the `@` messages [ArduinoConnection.m:324-331](../ArduinoConnection.m#L324-L331), and again on every state change into such a state [ArduinoConnection.m:421-426](../ArduinoConnection.m#L421-L426). It sends one `P` per queued item then `O` [ArduinoConnection.m:456-470](../ArduinoConnection.m#L456-L470) using `%d` [ArduinoConnection.m:435](../ArduinoConnection.m#L435).
- Nothing in the GUI enforces mutual exclusion of `HYBRID`/`OPERANT`/`PAVLOVIAN` or `ABORT_MIN < ABORT_MAX`: any combination reaches the firmware.
- Each completed trial stores a snapshot of `ParamValues` when the result code arrives [ArduinoConnection.m:394](../ArduinoConnection.m#L394), but that is **not** always the values in force during the trial. The firmware sends `$8` (ITI entry; the source comment saying `$7` is stale) [ino:1625](../MBI_vWI_003/MBI_vWI_003.ino#L1625) before the result code [ino:1642](../MBI_vWI_003/MBI_vWI_003.ino#L1642); the host's `$` handler notifies `StateChanged` [ArduinoConnection.m:315-318](../ArduinoConnection.m#L315-L318), which flushes the queue through `SetParam`, and `SetParam` writes `ParamValues` [ArduinoConnection.m:421-431](../ArduinoConnection.m#L421-L431). So a GUI edit queued during a trial is already in that trial's saved `Parameters`, although the firmware applies it only after the trial. Only changes made after the result code arrives (e.g. Task Scheduler, which runs after the trial is registered) are recorded with the next trial.
- Task Scheduler: `OnTrialRegistered` [MouseBehaviorInterface.m:1061](../MouseBehaviorInterface.m#L1061) calls `TaskSchedulerExecute` [MouseBehaviorInterface.m:1070](../MouseBehaviorInterface.m#L1070) after each registered trial; rows are matched by `TrialsCompleted` and applied by parameter **name** via `SetParam` [MouseBehaviorInterface.m:1025-1028](../MouseBehaviorInterface.m#L1025-L1028) (name lookup is case-insensitive [MouseBehaviorInterface.m:2032](../MouseBehaviorInterface.m#L2032)). Because a result code is only sent at ITI entry, trials that end in `IDLE_STATE` (mode error, window-closed error, `Q`) do not advance the trial counter, so scheduled changes also stall.
- `LoadParameters` accepts a saved set only if its name list matches the firmware's exactly, same length and order [ArduinoConnection.m:156-166](../ArduinoConnection.m#L156-L166); files saved with an earlier parameter count are rejected.

---

## 10. Parameter index table

Index = position in `enum ParamID` [ino:417](../MBI_vWI_003/MBI_vWI_003.ino#L417) = argument of `P`/`#`. Generated from the sketch (38 parameters, `_NUM_PARAMS`).

| Idx | Name | Default | Unit | Gating / note |
|---|---|---|---|---|
| 0 | [`_DEBUG`](../MBI_vWI_003/MBI_vWI_003.ino#L419) | [ino:507](../MBI_vWI_003/MBI_vWI_003.ino#L507) → `0` | 0/1 | verbose text messages only |
| 1 | [`ANALOG_LICK`](../MBI_vWI_003/MBI_vWI_003.ino#L420) | [ino:508](../MBI_vWI_003/MBI_vWI_003.ino#L508) → `0` | 0/1 | accelerometer lick source; latched at `IDLE_STATE` only |
| 2 | [`A_LICK_THRESH`](../MBI_vWI_003/MBI_vWI_003.ino#L421) | [ino:509](../MBI_vWI_003/MBI_vWI_003.ino#L509) → `512` | counts | threshold on the filtered accumulator (~20x raw analogRead, [ino:2155](../MBI_vWI_003/MBI_vWI_003.ino#L2155)); read live each loop pass; only if `ANALOG_LICK` was latched at IDLE |
| 3 | [`HYBRID`](../MBI_vWI_003/MBI_vWI_003.ino#L422) | [ino:510](../MBI_vWI_003/MBI_vWI_003.ino#L510) → `1` | 0/1 | overrides `PAVLOVIAN`/`OPERANT` when `== 1` |
| 4 | [`PAVLOVIAN`](../MBI_vWI_003/MBI_vWI_003.ino#L423) | [ino:511](../MBI_vWI_003/MBI_vWI_003.ino#L511) → `0` | 0/1 | ignored if `HYBRID == 1` |
| 5 | [`OPERANT`](../MBI_vWI_003/MBI_vWI_003.ino#L424) | [ino:512](../MBI_vWI_003/MBI_vWI_003.ino#L512) → `0` | 0/1 | ignored if `HYBRID == 1`; both flags 1 = mixed |
| 6 | [`ENFORCE_NO_LICK`](../MBI_vWI_003/MBI_vWI_003.ino#L425) | [ino:513](../MBI_vWI_003/MBI_vWI_003.ino#L513) → `1` | 0/1 (`== 1`) | gates abort/quinine for `PRE_WINDOW` licks |
| 7 | [`INTERVAL_MIN`](../MBI_vWI_003/MBI_vWI_003.ino#L426) | [ino:514](../MBI_vWI_003/MBI_vWI_003.ino#L514) → `3333` | ms after cue | pre-window length; window opens |
| 8 | [`INTERVAL_MAX`](../MBI_vWI_003/MBI_vWI_003.ino#L427) | [ino:515](../MBI_vWI_003/MBI_vWI_003.ino#L515) → `7000` | ms after cue | window closes |
| 9 | [`TARGET`](../MBI_vWI_003/MBI_vWI_003.ino#L428) | [ino:516](../MBI_vWI_003/MBI_vWI_003.ino#L516) → `5000` | ms after cue | pavlovian/hybrid reward time; operant: marker only |
| 10 | [`TRIAL_DURATION`](../MBI_vWI_003/MBI_vWI_003.ino#L429) | [ino:517](../MBI_vWI_003/MBI_vWI_003.ino#L517) → `7000` | ms | end of trial (cue-relative in `POST_WINDOW`) |
| 11 | [`ITI`](../MBI_vWI_003/MBI_vWI_003.ino#L430) | [ino:518](../MBI_vWI_003/MBI_vWI_003.ino#L518) → `10000` | ms | from ITI entry; also baseline-stim threshold with `TRIAL_DURATION` |
| 12 | [`RANDOM_DELAY_MIN`](../MBI_vWI_003/MBI_vWI_003.ino#L431) | [ino:519](../MBI_vWI_003/MBI_vWI_003.ino#L519) → `400` | ms | pre-cue delay lower bound |
| 13 | [`RANDOM_DELAY_MAX`](../MBI_vWI_003/MBI_vWI_003.ino#L432) | [ino:520](../MBI_vWI_003/MBI_vWI_003.ino#L520) → `1500` | ms | pre-cue delay upper bound (exclusive) |
| 14 | [`CUE_DURATION`](../MBI_vWI_003/MBI_vWI_003.ino#L433) | [ino:521](../MBI_vWI_003/MBI_vWI_003.ino#L521) → `100` | ms | cue tone and LED; LED off only checked in `PRE_WINDOW` |
| 15 | [`REWARD_DURATION`](../MBI_vWI_003/MBI_vWI_003.ino#L434) | [ino:522](../MBI_vWI_003/MBI_vWI_003.ino#L522) → `100` | ms | valve open time; `0` = no valve/tone; event still sent only if `REWARD_DELAY == 0` (see [section 6](#6-reward-parameters)) |
| 16 | [`QUININE_DURATION`](../MBI_vWI_003/MBI_vWI_003.ino#L435) | [ino:523](../MBI_vWI_003/MBI_vWI_003.ino#L523) → `0` | ms | quinine tone length; `ENFORCE_NO_LICK == 1` only |
| 17 | [`QUININE_TIMEOUT`](../MBI_vWI_003/MBI_vWI_003.ino#L436) | [ino:524](../MBI_vWI_003/MBI_vWI_003.ino#L524) → `0` | ms | min gap between quinine; `ENFORCE_NO_LICK == 1` only |
| 18 | [`QUININE_MIN`](../MBI_vWI_003/MBI_vWI_003.ino#L437) | [ino:525](../MBI_vWI_003/MBI_vWI_003.ino#L525) → `0` | ms after cue | quinine window start; `ENFORCE_NO_LICK == 1` only |
| 19 | [`QUININE_MAX`](../MBI_vWI_003/MBI_vWI_003.ino#L438) | [ino:526](../MBI_vWI_003/MBI_vWI_003.ino#L526) → `0` | ms after cue | quinine window end; default 0 = never |
| 20 | [`SHOCK_ON`](../MBI_vWI_003/MBI_vWI_003.ino#L439) | [ino:527](../MBI_vWI_003/MBI_vWI_003.ino#L527) → `0` | 0/1 | enable shock window logic (all modes) |
| 21 | [`SHOCK_MIN`](../MBI_vWI_003/MBI_vWI_003.ino#L440) | [ino:528](../MBI_vWI_003/MBI_vWI_003.ino#L528) → `0` | ms after cue | shock window start |
| 22 | [`SHOCK_MAX`](../MBI_vWI_003/MBI_vWI_003.ino#L441) | [ino:529](../MBI_vWI_003/MBI_vWI_003.ino#L529) → `0` | ms after cue | shock window end |
| 23 | [`EARLY_LICK_ABORT`](../MBI_vWI_003/MBI_vWI_003.ino#L442) | [ino:530](../MBI_vWI_003/MBI_vWI_003.ino#L530) → `1` | 0/1 (`== 1`) | abort switch; `ENFORCE_NO_LICK == 1` only |
| 24 | [`ABORT_MIN`](../MBI_vWI_003/MBI_vWI_003.ino#L443) | [ino:531](../MBI_vWI_003/MBI_vWI_003.ino#L531) → `0` | ms after cue | abort window start (exclusive); source comment: 500 for beginner task |
| 25 | [`ABORT_MAX`](../MBI_vWI_003/MBI_vWI_003.ino#L444) | [ino:532](../MBI_vWI_003/MBI_vWI_003.ino#L532) → `3333` | ms after cue | abort window end (exclusive); capped by `INTERVAL_MIN` |
| 26 | [`PERCENT_PAVLOVIAN`](../MBI_vWI_003/MBI_vWI_003.ino#L445) | [ino:533](../MBI_vWI_003/MBI_vWI_003.ino#L533) → `0` | percent | mixed mode only (`OPERANT==1 && PAVLOVIAN==1 && HYBRID==0`) |
| 27 | [`P_STIM_UNCONDITIONAL`](../MBI_vWI_003/MBI_vWI_003.ino#L446) | [ino:534](../MBI_vWI_003/MBI_vWI_003.ino#L534) → `0` | percent | mechanism 1 dice at `INIT_TRIAL` |
| 28 | [`CHR2_STIM_TIME`](../MBI_vWI_003/MBI_vWI_003.ino#L447) | [ino:535](../MBI_vWI_003/MBI_vWI_003.ino#L535) → `0` | ms after cue | stim request time; `> TRIAL_DURATION + ITI` = baseline stim |
| 29 | [`P_STIM_I_NOLICK`](../MBI_vWI_003/MBI_vWI_003.ino#L448) | [ino:536](../MBI_vWI_003/MBI_vWI_003.ino#L536) → `0` | percent (only `1` works) | mechanism 2; ignored if `P_STIM_UNCONDITIONAL > 0` |
| 30 | [`STIM_CANCEL_ON_REW`](../MBI_vWI_003/MBI_vWI_003.ino#L449) | [ino:537](../MBI_vWI_003/MBI_vWI_003.ino#L537) → `0` | 0/1 | cancel at reward entry (mechanisms 1-2) |
| 31 | [`STIM_CANCEL_EOT`](../MBI_vWI_003/MBI_vWI_003.ino#L450) | [ino:538](../MBI_vWI_003/MBI_vWI_003.ino#L538) → `0` | 0/1 | cancel at end of OPERANT `POST_WINDOW` only |
| 32 | [`STIM_CANCEL_FLICK`](../MBI_vWI_003/MBI_vWI_003.ino#L451) | [ino:539](../MBI_vWI_003/MBI_vWI_003.ino#L539) → `0` | 0/1 | cancel on first lick (mechanisms 1-2) |
| 33 | [`STIM_CANCEL_LICK_WIN_STIM`](../MBI_vWI_003/MBI_vWI_003.ino#L452) | [ino:540](../MBI_vWI_003/MBI_vWI_003.ino#L540) → `0` | 0/1 | cancel on first lick after request (mechanisms 1-2) |
| 34 | [`P_STIM_ON_FLICK`](../MBI_vWI_003/MBI_vWI_003.ino#L453) | [ino:541](../MBI_vWI_003/MBI_vWI_003.ino#L541) → `0` | percent | mechanism 3, on first lick |
| 35 | [`IF_FLICKSTIM_EARLY1_REW2_ALL0`](../MBI_vWI_003/MBI_vWI_003.ino#L454) | [ino:542](../MBI_vWI_003/MBI_vWI_003.ino#L542) → `0` | 0/1/2 | first-lick stim filter; stale `_lick_time` under `HYBRID` |
| 36 | [`P_JUICE_HI_OR_LOW`](../MBI_vWI_003/MBI_vWI_003.ino#L455) | [ino:543](../MBI_vWI_003/MBI_vWI_003.ino#L543) → `0` | percent | `dice <= P` x4, `<= 2P` x1/4; header says 2x/0.5x |
| 37 | [`REWARD_DELAY`](../MBI_vWI_003/MBI_vWI_003.ino#L456) | [ino:544](../MBI_vWI_003/MBI_vWI_003.ino#L544) → `0` | ms | correct response to valve opening |

---

## 11. Gotchas

1. **Exact-value tests.** Mode and enforcement flags are compared with `== 1` / `== 0`, never truthiness. `ENFORCE_NO_LICK=2` is "not enforced" [T]. `HYBRID=2` + `OPERANT=1` runs the operant window logic but `reward()` (which tests `HYBRID == 0`) sets no result code, so the trial is never registered by the host [T].
2. **All-zero modes dump the run to `IDLE_STATE`** with no result code [T]; the Task Scheduler's trial counter stops advancing.
3. **Default late window is empty** (`TRIAL_DURATION == INTERVAL_MAX`), so the late-lick abort added in v003 [ino:1906](../MBI_vWI_003/MBI_vWI_003.ino#L1906) is dormant until `TRIAL_DURATION` is raised [T].
4. **HYBRID first-lick filter uses a stale `_lick_time`** ([section 7](#7-opto-stimulation-parameters)) [T].
5. **`P_STIM_I_NOLICK` only works as exactly `1`** [T]. "No lick" ignores tolerated/non-enforced pre-window licks [T].
6. **Header comments are stale**: parameter list 0-26 [ino:159-186](../MBI_vWI_003/MBI_vWI_003.ino#L159-L186), "Event Markers 0-16 / Result Codes 0-3 / Parameters 0-24" [ino:104-109](../MBI_vWI_003/MBI_vWI_003.ino#L104-L109), `CHR2_STIM_TIME` "-time for lights-off" [ino:186](../MBI_vWI_003/MBI_vWI_003.ino#L186), `P_STIM_UNCONDITIONAL` "(0-1)" [ino:185](../MBI_vWI_003/MBI_vWI_003.ino#L185) (actually percent 0-100 [ino:446](../MBI_vWI_003/MBI_vWI_003.ino#L446)), juice "2x/0.5x" [ino:341-342](../MBI_vWI_003/MBI_vWI_003.ino#L341-L342). The enum, name list and defaults ([ino:417-545](../MBI_vWI_003/MBI_vWI_003.ino#L417-L545)) are the truth. The state list in the header numbers `INTERTRIAL` as 9 [ino:151](../MBI_vWI_003/MBI_vWI_003.ino#L151) while the enum has 8 [ino:289](../MBI_vWI_003/MBI_vWI_003.ino#L289); the host learns indices from `@` messages [ino:2368](../MBI_vWI_003/MBI_vWI_003.ino#L2368), so this is harmless.
7. **Markers never sent**: `EVENT_QUININE` [ino:332](../MBI_vWI_003/MBI_vWI_003.ino#L332), `EVENT_LATE_WINDOW` (only in commented-out `abort_late`) [ino:1583](../MBI_vWI_003/MBI_vWI_003.ino#L1583). `CH2R_STIM_END` is stamped on opto *receipt*, not stim end [ino:2004](../MBI_vWI_003/MBI_vWI_003.ino#L2004). `EVENT_WINDOW_CLOSED` is sent twice in OPERANT (window close and `POST_WINDOW` entry) [ino:1215](../MBI_vWI_003/MBI_vWI_003.ino#L1215) [ino:1373](../MBI_vWI_003/MBI_vWI_003.ino#L1373).
8. **IR trigger LED follows the house lamp** in this version [ino:2102](../MBI_vWI_003/MBI_vWI_003.ino#L2102), so the camera's "falling edge" appears at every `INIT_TRIAL`, not only at `G` [ino:859](../MBI_vWI_003/MBI_vWI_003.ino#L859).
9. **Shock chatters**: inside the window `PIN_SHOCK` toggles every loop pass [ino:1967-1972](../MBI_vWI_003/MBI_vWI_003.ino#L1967-L1972) [T]. Inert at the default `SHOCK_ON=0`.
10. **Stale stim flags** after turning stim parameters to 0 ([section 7](#7-opto-stimulation-parameters)) [T]; an ITI lick can be the "first lick" and trigger `P_STIM_ON_FLICK` for a trial that had no earlier lick [T].
11. **`PIN_LICK` and `PIN_LICK_BOX` are both pin 26** [ino:242](../MBI_vWI_003/MBI_vWI_003.ino#L242) [ino:257](../MBI_vWI_003/MBI_vWI_003.ino#L257); only `PIN_LICK` is read.
12. **`random(1,100)` is 1..99**, so "P percent" is really P/99 and 99 and 100 behave the same for every dice parameter ([ino:896](../MBI_vWI_003/MBI_vWI_003.ino#L896) [ino:922](../MBI_vWI_003/MBI_vWI_003.ino#L922) [ino:1457](../MBI_vWI_003/MBI_vWI_003.ino#L1457) [ino:1985](../MBI_vWI_003/MBI_vWI_003.ino#L1985)); `PERCENT_PAVLOVIAN`, `P_STIM_UNCONDITIONAL`, `P_STIM_ON_FLICK`, `P_STIM_I_NOLICK`, `P_JUICE_HI_OR_LOW`.

13. **`_reward_delay_complete` is never reset between trials** (only at `IDLE_STATE` [ino:833](../MBI_vWI_003/MBI_vWI_003.ino#L833) and when a nonzero delay is armed [ino:1431](../MBI_vWI_003/MBI_vWI_003.ino#L1431)). With `REWARD_DURATION=0` and `REWARD_DELAY != 0`, the zero-length pulse and `EVENT_REWARD` happen only if no delayed reward has occurred since the last `IDLE_STATE`; afterwards a rewarded trial sends no `EVENT_REWARD` and no valve pulse [T] ([section 6](#6-reward-parameters)).

---

## 12. How this was verified

- **Citations**: a script checked that every `file:line` link in this document points at an existing line range and that the line contains the identifier the claim is about (277 links).
- **Mermaid**: each diagram was rendered with `@mermaid-js/mermaid-cli` 11.12.0; all parsed and rendered.
- **Behavior [T]**: the unmodified `.ino` text (plus auto-generated function prototypes, as the Arduino IDE does) was compiled with `g++` against a stub `Arduino.h` (`millis`, `digitalRead/Write`, `tone`, `random`, `Serial`, a `String` class), with one loop pass = 1 ms, scripted lick times, scripted `P`/`G`/`O` messages and a loop-back opto receipt. 87 scenarios run (mode x `ENFORCE_NO_LICK` x lick time, abort/quinine, timing violations, reward, stim, parameter gating); all matched the statements marked [T]. A mutation check (`ENFORCE_NO_LICK == 1` flipped to `== 0`) made 24 of them fail, so the checks are sensitive.
- **Not verified**: real hardware, real loop timing, `tone()` behavior, the opto controller's own firmware, the MATLAB GUI (no MATLAB available; section 9 host statements are from reading the code). The numeric claim about Arduino `random(min,max)` excluding `max` is Arduino documented behavior, not executed (the stub returns scripted values).

---

## 13. Common configurations

Named presets (the lab's Hyb500, Op500, Op0) are **not** defined in the firmware and are out of scope here; they are tracked in issue #3. What the parameters above give you, relative to the defaults (`HYBRID=1`, `ENFORCE_NO_LICK=1`, `ABORT_MIN=0`, `ABORT_MAX=3333`):

| Goal | Set | Effect |
|---|---|---|
| Default hybrid task | nothing | lick in window or `TARGET` rewards; any pre-window lick aborts [T] |
| Operant task | `HYBRID=0`, `OPERANT=1`, `PAVLOVIAN=0` | only a window lick rewards; no lick = `NO_LICK`; `TRIAL_DURATION > INTERVAL_MAX` enables late-lick abort [T] |
| Tolerate early licks ("beginner task") | `ABORT_MIN=500` (the source comment [ino:531](../MBI_vWI_003/MBI_vWI_003.ino#L531) suggests 500) | pre-window licks in the first 500 ms after cue are tolerated, later ones abort [T] |
| Free licking before the window | `ENFORCE_NO_LICK=0` | pre-window licks only logged; abort/quinine parameters inert [T] |
| Stim "LOI" | `CHR2_STIM_TIME=17001`, cue wired to the cancel pin (per the source comment [ino:535](../MBI_vWI_003/MBI_vWI_003.ino#L535)) | with `P_STIM_UNCONDITIONAL > 0` and default `TRIAL_DURATION + ITI = 17000` this is the baseline-stim case of [section 7](#7-opto-stimulation-parameters); the cue-to-cancel wiring is not tested here |
| "Protocol A" | `STIM_CANCEL_ON_REW`, `STIM_CANCEL_EOT`, `STIM_CANCEL_FLICK` (comments say "for protocol A", [ino:537-539](../MBI_vWI_003/MBI_vWI_003.ino#L537-L539)) | see the cancel rows of [section 7](#7-opto-stimulation-parameters); what "protocol A" means is not stated in the sketch |

Which of these correspond to Hyb500/Op500/Op0 (presumably HYBRID or OPERANT with `ABORT_MIN=500` or `0`) is for the lab to confirm in issue #3.
