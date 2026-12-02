# `MouseBehaviorInterface.m` — Developer Guide

## Overview

`MouseBehaviorInterface` is the MATLAB GUI front-end used in the Hamilos lab to run
Arduino-controlled mouse behavioral experiments (operant conditioning tasks involving
licking/pressing, with optional optogenetic stimulation and photometry). It is a
`handle`-class MATLAB object, built with hand-written `dialog`/`uicontrol`/`uitable`/`axes`
calls — **not** GUIDE or App Designer.

Crucially, this file contains **no serial-port or trial-state-machine code of its own**.
All of that lives in a companion class, **`ArduinoConnection.m`** (same directory), which:

- owns the actual serial connection to the Arduino,
- implements the byte/message protocol,
- tracks trial data, event markers, and parameters as `SetObservable` properties,
- and exposes hardware actions (`Start`, `Stop`, `Reset`, `Close`, `Reconnect`, plus
  optogenetics/photometry helpers `TogglePhotometry`, `ChR2`, `Optotag`).

`MouseBehaviorInterface` is the **reactive GUI layer** on top of that: it builds dialogs,
wires their buttons/menus to `ArduinoConnection` methods, listens for property changes on
`obj.Arduino` (e.g. a new trial completing), and redraws plots / updates text / runs a
"task scheduler" in response. If you need the wire protocol, trial states
(IDLE/TRIAL/ITI/etc.), or the on-disk experiment data format, go read `ArduinoConnection.m`
— it's out of scope here.

---

## Architecture at a Glance

```matlab
classdef MouseBehaviorInterface < handle
    properties
        Arduino     % handle to an ArduinoConnection object (serial I/O, trial data, params)
        Nidaq       % declared but unused placeholder — no NIDAQ integration is active
        UserData    % ad-hoc struct: GUI-level state (NOT hardware state)
    end
    properties (Transient)
        Rsc         % ad-hoc struct: all UI figure/dialog handles ("Resources")
    end
```

**Important quirk:** these four properties are the *only* ones formally declared. Nearly
everything else — window handles, control handles, plotting config, task-scheduler
state — is stashed as a **dynamically created field** of `obj.Rsc` or `obj.UserData`
(checked defensively with `isfield`/`isvalid` throughout). There is no single place that
enumerates "everything this object can hold" — you have to read the `Create*` methods to
learn the actual shape of `Rsc`/`UserData`. Fields you'll see used:

| Struct | Field | Holds |
|---|---|---|
| `obj.Rsc` | `.ExperimentControl` | Experiment Control dialog handle |
| `obj.Rsc` | `.Monitor` | Monitor dialog handle |
| `obj.Rsc` | `.TaskScheduler` | Task Scheduler dialog handle |
| `obj.Rsc` | `.Nidaq` | NIDAQ dialog handle (dead code, see Quirks) |
| `obj.Rsc` | `.Splash`, `.SplashTimer` | Splash-screen Java window + its timer |
| `obj.Rsc` | `.LooseFigures(figId).Ax` | Axes handles for user-spawned Raster/Hist/CDF plots |
| `obj.UserData` | `.UpdatePlot` | Global bool — pause/resume all plot redraws |
| `obj.UserData` | `.TaskSchedulerEnabled` | Bool — is the task scheduler currently active |
| `obj.UserData` | `.TaskSchedule` | Cached copy of the task-scheduler table |
| each dialog's own `UserData.Ctrl.*` | (per dialog) | That dialog's own child control handles |

Each dialog stores its own child controls under `dlg.UserData.Ctrl.<Name>` (e.g.
`Rsc.Monitor.UserData.Ctrl.Table_Params`) — this pattern replaces named class properties
everywhere in the file.

---

## Startup Sequence

Constructing `MouseBehaviorInterface()` runs, in order:

1. **`QueryPort()`** (static) — lists serial ports via `instrhwinfo('serial')`, prompts the
   user with a `listdlg`, returns a port name or `'/offline'`.
2. If not offline: **`CreateDialog_Splash()`** — shows `logo.png` in a raw Java
   `JWindow` (not a MATLAB figure) for 10 seconds via a `timer`.
3. **`obj.Arduino = ArduinoConnection(arduinoPortName)`** — opens/loads the Arduino
   connection. If offline and no experiment file was loaded, `ArduinoConnection` sets
   `ExperimentFileName = 'kill'` and the constructor `return`s early with a warning
   (nothing else gets built).
4. **`CreateDialog_Monitor()`** — trial results/plots window.
5. **`CreateDialog_TaskScheduler()`** — auto parameter/stop scheduler window.
6. **`CreateDialog_ExperimentControl()`** — main control window (Start/Stop/Reset,
   parameter table, menus).
7. **`CloseDialog_Splash()`** — stops the splash timer and disposes the splash window.

```
QueryPort ──► [online?] ──► CreateDialog_Splash
                                   │
                                   ▼
                    Arduino = ArduinoConnection(port)
                                   │
                    (offline + no file loaded ⇒ abort here)
                                   │
                                   ▼
                    CreateDialog_Monitor
                                   │
                                   ▼
                    CreateDialog_TaskScheduler
                                   │
                                   ▼
                    CreateDialog_ExperimentControl
                                   │
                                   ▼
                    CloseDialog_Splash
```

---

## Core Workflows

These are the flows you actually need to hold in your head to work on this file day to
day.

### Starting an experiment

`ArduinoStart` (static callback wired to the Start button/menu):
1. If autosave is disabled or no experiment filename is set, prompts via `questdlg`
   (Save / Start Anyway / Cancel).
2. Calls `arduino.Start()` — per its tooltip, "breaks out of IDLE state" on the Arduino
   side (implemented in `ArduinoConnection.m`).

### Every completed trial — the main reactive loop

This is the most important recurring loop in the app. `obj.Arduino.TrialsCompleted` is a
`SetObservable` property; a `PostSet` listener fires **`OnTrialRegistered`** every time a
trial finishes:

```
Arduino reports trial complete (TrialsCompleted PostSet fires)
            │
            ▼
   OnTrialRegistered(obj)
            │
   ┌────────┼─────────────────────┬───────────────────────────┐
   ▼        ▼                     ▼                           ▼
Autosave   TaskSchedulerExecute   Update Monitor UI      drawnow
(if        (check if this trial   (trial counter, last
enabled)   number matches a       result text, stacked
           scheduled rule ⇒       bar of result codes)
           SetParam or STOP)
                                          │
                                          ▼
                          Any open Raster/Hist/CDF figures redraw
                          themselves via their own PostSet listeners
                          (skipped globally if UserData.UpdatePlot==false)
```

### Live parameter edits

- **Via the GUI table**: editing a cell calls `OnParamChangedViaGUI`, which pushes the new
  value through `arduino.UpdateParams_AddToQueue` then `arduino.UpdateParams_Execute`
  immediately.
- **Programmatic changes** (e.g. from the task scheduler, or any non-GUI code path):
  caught by a `PostSet` listener on `obj.Arduino.ParamValues` → **`OnParamChanged`**, which
  refreshes the uitable's `Data` so the display stays in sync. `GetParam`/`SetParam` are
  the internal helpers used to look up/push a parameter by name or index (task scheduler
  uses these).

### Task Scheduler

Lets you queue up automatic parameter changes or an automatic stop, keyed off trial count.

- **Table format**: rows of `{TrialSpec, Action, Value}`.
- **Trial-spec syntax**, parsed by `TaskSchedulerIsItTimeYet`:
  - `"50:end"` — from trial 50 onward
  - `"50:5:end"` — from trial 50, every 5th trial
  - an arbitrary expression, `eval`'d and matched via `ismember` (e.g. `"[10 20 30]"`)
- **Actions**: `'STOP'` → calls `obj.ArduinoStop()` and stops iterating; `'NONE'` → skipped;
  anything else is treated as a parameter name and pushed via `obj.SetParam`.
- **Buttons**: `Apply` (commit table → `UserData.TaskSchedule`, offers to enable if
  disabled) / `Enable` / `Disable` / `Revert` (restore from `UserData.TaskSchedule`) /
  `Clear` (blank 24 rows).
- **Persistence**: `SaveTaskSchedulerSettings` / `LoadTaskSchedulerSettings` read/write a
  `.mat` file (default `DefaultTaskSchedulerParams.mat`, variable `taskSchedulerSettings`);
  auto-loaded at dialog creation.

### Plotting subsystem (Raster / Histogram / CDF / Bootstrap)

All three plot types follow the same pattern: a `*_GUI` callback reads popup/table
selections from the Monitor window, calls the corresponding non-GUI method to open a new
figure and draw it once, then attaches an `addlistener` on `obj.Arduino.TrialsCompleted` so
the figure **redraws itself automatically on every new trial** for as long as it stays
open. Closing a plot figure (`OnLooseFigureClosed`) deletes that listener.

- **Raster tab**: `Raster_GUI` → `Raster` → `Raster_Execute` (skipped entirely if
  `obj.UserData.UpdatePlot == false`) → `Raster_Execute_Events` (primary + any
  user-selected extra events) → `Raster_Execute_Single` (bins events into trials via
  `histcounts`, filters orphan events, plots relative times as `'.'` markers) and
  `Raster_Execute_Params` (overlays selected parameter traces as lines).
- **Histogram tab**: `Hist_GUI` → `Hist` → `Hist_Execute`, which splits event times
  (relative to a reference event) into "stim" vs. "no-stim" subsets (using a secondary
  event code), plots histograms via the external `prettyHxg`, overlays medians, and
  stashes ECDFs into `obj.Rsc.Monitor.UserData.cdf_stim` / `cdf_nostim` for later CDF plots.
  **Note:** uses a hard-coded `>700` ms cutoff to exclude short/invalid reaction times.
- **CDF tab**: `CDF_Hist_GUI` → `CDF` (auto-runs `Hist_GUI` first if the stim/no-stim ECDFs
  haven't been computed yet) → `CDF_Execute`, which plots the stashed ECDFs via the
  external `makeStandardFigure`.
- **Analysis tab (bootstrap)**: `Bootstrap_CDF_Analysis_GUI` runs a 100,000-iteration
  (hard-coded `nboot`) bootstrap/permutation test comparing median reaction times between
  stim and no-stim trials (same 700ms exclusion), plots the bootstrap distributions, and
  computes an empirical p-value — **see Quirks: this p-value is never shown in the UI.**
- **Global pause switch**: `EnablePlotUpdate` / `DisablePlotUpdate` (Monitor's
  File > Plot Update menu) toggle `obj.UserData.UpdatePlot`, which every `*_Execute` method
  checks before redrawing. If you add a new plot type, you must add this same check
  yourself — it is not automatic.
- **Plot settings persistence**: `SavePlotSettings` / `LoadPlotSettings` read/write a
  `.mat` file (default `DefaultPlotParams.mat`, variable `plotSettings`) capturing the
  Raster/Hist tab popup and table selections; auto-loaded when the Monitor dialog is built.

### Stopping, resetting, closing

- **Stop** (`ArduinoStop`) — calls `arduino.Stop()`, puts the Arduino into IDLE state.
  Resume with Start. No file save happens here (autosave only runs on trial completion).
- **Reset** (`ArduinoReset`) — calls `arduino.Reset()`, a software reset; parameters are
  unchanged.
- **Close** (`ArduinoClose`, wired to the Experiment Control window's close button and
  File > Quit) — confirms via `questdlg`, then calls `obj.Arduino.Close()` and deletes the
  Monitor, Experiment Control, and Task Scheduler dialogs. **Loose Raster/Hist/CDF plot
  figures are not closed by this** — they persist until manually closed.

### Data saving

All raw trial/event data lives in `obj.Arduino` (`ArduinoConnection`), never in this class.
This file only *triggers* saves:
- Autosave after every trial, if `obj.Arduino.AutosaveEnabled` and
  `obj.Arduino.ExperimentFileName` is set (fired from inside `OnTrialRegistered`).
- Manual "Save Experiment" / "Save Experiment As" / "Load Experiment" and "Save/Load
  Parameters" menu items — thin static wrappers (`ArduinoSaveExperiment`, etc.) delegating
  straight to `ArduinoConnection` methods.
- GUI-only settings (plot popup selections, task-scheduler table) are saved separately as
  their own `.mat` files, independent of the experiment data file.

---

## Method Reference

### Initialization / window construction

| Method | Trigger | What it does | State touched |
|---|---|---|---|
| `MouseBehaviorInterface()` | Object construction | Full startup sequence (see above) | `obj.Arduino`, `obj.Rsc.*` |
| `CreateDialog_ExperimentControl(obj)` | Constructor; Window menu (**broken**, see Quirks) | Builds parameter uitable, Start/Stop/Reset buttons, File/Arduino/Window menus | `obj.Rsc.ExperimentControl`; adds `ParamChanged` listener |
| `CreateDialog_Monitor(obj)` | Constructor; Window menu | Trial-count/result text, Raster/Histogram/Analysis tab group, stacked-bar summary, File/Window menus | `obj.Rsc.Monitor`; adds `TrialRegistered` listener; calls `LoadPlotSettings('',true)` |
| `CreateDialog_Nidaq(obj)` | **Never called** (dead code) | Duplicate-of-Monitor NIDAQ dialog | `obj.Rsc.Nidaq` |
| `CreateDialog_Splash(obj)` | Constructor | Java `JWindow` splash with `logo.png`, auto-disposes after 10s | `obj.Rsc.Splash`, `obj.Rsc.SplashTimer` |
| `CloseDialog_Splash(obj)` | Constructor (end) | Stops splash timer, disposes splash window | reads `obj.Rsc.SplashTimer/.Splash` |
| `CreateDialog_TaskScheduler(obj, position)` | Constructor; Window menu | Task table + Apply/Enable/Disable/Revert/Clear buttons | `obj.Rsc.TaskScheduler`; calls `LoadTaskSchedulerSettings('',true)` |

### Task Scheduler

| Method | Trigger | What it does | State touched |
|---|---|---|---|
| `TaskSchedulerApply(obj,~,~)` | "Apply" button | Commits table → `UserData.TaskSchedule`; offers to enable if disabled | `UserData.TaskSchedule`, `.TaskSchedulerEnabled` |
| `TaskSchedulerEnable(obj,hButton,~)` | "Enable"/"Disable" button | Toggles `TaskSchedulerEnabled`, updates label | `UserData.TaskSchedulerEnabled` |
| `TaskSchedulerRevert(obj,~,~)` | "Revert" button | Restores table from `UserData.TaskSchedule` | reads `UserData.TaskSchedule` |
| `TaskSchedulerClear(obj,~,~)` | "Clear" button | Blanks table to 24 empty rows | Task Scheduler table data |
| `TaskSchedulerExecute(obj)` | Called from `OnTrialRegistered` on every trial | Runs matching rows: `'STOP'` → `ArduinoStop` + break; else → `SetParam` | reads `Arduino.TrialsCompleted`, `UserData.TaskSchedule` |
| `TaskSchedulerIsItTimeYet(obj,str,iTrial)` | Called by `TaskSchedulerExecute` | Parses trial-spec string/expression, returns match bool | pure function |
| `SaveTaskSchedulerSettings(obj)` | File menu | `uiputfile` → save table as `taskSchedulerSettings` | reads table |
| `LoadTaskSchedulerSettings(obj,errorMessage,LoadFromFile)` | File menu; auto at dialog creation | Loads table from `.mat`; retries on failure | table data, `UserData.TaskSchedule` |

### Hardware control / Arduino I/O callbacks (`Static`)

| Method | Trigger | What it does |
|---|---|---|
| `QueryPort()` | Constructor | Lists serial ports, prompts user, returns port name or `'/offline'` |
| `OnParamChangedViaGUI(~,evnt,arduino)` | Param table `CellEditCallback` | Queues + executes the edited parameter on the Arduino |
| `ArduinoStart(~,~,arduino)` | Start button/menu | Autosave nag (if needed) → `arduino.Start()` |
| `ArduinoStop(~,~,arduino)` | Stop button/menu; task scheduler `'STOP'` | `arduino.Stop()` |
| `ArduinoReset(~,~,arduino)` | Reset button/menu | `arduino.Reset()` |
| `ArduinoClose(~,~,obj)` | Experiment Control close button; Quit menu | Confirm → `Arduino.Close()` → delete Monitor/ExperimentControl/TaskScheduler dialogs |
| `ArduinoReconnect(~,~,arduino)` | Reconnect menu | `arduino.Reconnect()` |
| `ArduinoSaveParameters` / `ArduinoLoadParameters` / `ArduinoSaveExperiment` / `ArduinoSaveAsExperiment` / `ArduinoLoadExperiment` | File menu items | Thin wrappers to like-named `ArduinoConnection` methods |
| `NidaqStart` / `NidaqStop` | **Not wired to any visible control** | Wrappers for a `nidaq` object's Start/Stop |
| `OnParamChanged(obj,~,~)` | `PostSet` on `Arduino.ParamValues` | Refreshes parameter uitable to match current values |
| `GetParam(obj,index)` | Called internally | Looks up a parameter value by name or index |
| `SetParam(obj,index,value,varargin)` | Called internally (e.g. task scheduler) | Resolves index by name if needed, queues + executes on Arduino |

### Trial-completion handling

| Method | Trigger | What it does |
|---|---|---|
| `OnTrialRegistered(obj,~,~)` | `PostSet` on `Arduino.TrialsCompleted` | Autosave → `TaskSchedulerExecute` → update Monitor trial count/result text/stacked bar → `drawnow` |

### Plotting — Raster tab

| Method | Trigger | What it does |
|---|---|---|
| `Raster_GUI(obj,~,~)` | "Plot" button, Raster tab | Reads UI selections, calls `Raster(...)` |
| `Raster(obj, eventCodeTrialStart, eventCodeZero, eventCodeOfInterest, figName, paramPlotOptions, eventPlotOptions)` | Called by `Raster_GUI` | Opens figure, stores config in `ax.UserData`, calls `Raster_Execute`, attaches auto-refresh listener |
| `Raster_Execute(obj, figId)` | Initial + every trial | Redraws events + param traces; no-op if `UserData.UpdatePlot==false` |
| `Raster_Execute_Events(obj, ax, data, ...)` | Called by `Raster_Execute` | Plots primary + user-selected extra events |
| `Raster_Execute_Single(obj, ax, data, eventCodeTrialStart, eventCodeOfInterest, eventCodeZero, markerColor, markerSize)` | Called by `Raster_Execute_Events` | Bins events into trials (`histcounts`), filters orphans, plots relative times |
| `Raster_Execute_Params(obj, ax, paramPlotOptions)` | Called by `Raster_Execute` | Plots selected parameter values as lines across trials |

### Plotting — Histogram tab

| Method | Trigger | What it does |
|---|---|---|
| `Hist_GUI(obj,~,~)` | "Plot" button, Histogram tab | Reads UI selections (incl. numBins, trial min/max), calls `Hist(...)` |
| `Hist(obj, eventCodeTrialStart, eventCodeZero, eventCodeOfInterest, eventCodeSecondaryType, figName, numBins, trialMin, trialMax)` | Called by `Hist_GUI` | Opens figure, calls `Hist_Execute`, attaches auto-refresh listener |
| `Hist_Execute(obj, figId, numBins, trialMin, trialMax)` | Initial + every trial | Splits stim/no-stim, plots via `prettyHxg`, overlays medians, stashes ECDFs (hard-coded 700ms cutoff) |
| `CDF_Hist_GUI(obj,~,~)` | "Plot CDF" button | Reads UI selections, calls `CDF(...)` |
| `CDF(obj, figName, eventCodeTrialStart, eventCodeZero, eventCodeOfInterest, eventCodeSecondaryType)` | Called by `CDF_Hist_GUI` | Runs `Hist_GUI` first if needed, opens figure via `makeStandardFigure`, calls `CDF_Execute` |
| `CDF_Execute(obj, figId)` | Initial + every trial | Plots stashed stim/no-stim ECDFs |

### Plotting — Analysis tab

| Method | Trigger | What it does |
|---|---|---|
| `Bootstrap_CDF_Analysis_GUI(obj,~,~)` | "Bootstrap CDF" button | 100,000-iteration bootstrap comparing stim vs. no-stim median RTs (>700ms only); plots distributions; computes p-value (**console only, see Quirks**) |

### Plot settings persistence & misc UI state

| Method | Trigger | What it does |
|---|---|---|
| `EnablePlotUpdate(obj, menu_plot)` / `DisablePlotUpdate(obj, menu_plot)` | Monitor File > Plot Update menu | Toggles `UserData.UpdatePlot` (global redraw pause) |
| `SavePlotSettings(obj)` | Monitor "Save Plot Settings" menu | Saves popup/table selections as `plotSettings` |
| `LoadPlotSettings(obj, errorMessage, LoadFromFile)` | Monitor "Load Plot Settings" menu; auto at dialog creation | Loads/restores `plotSettings` |

### Static UI/plot-rendering helpers

| Method | Trigger | What it does |
|---|---|---|
| `OnMonitorDialogResized(~,~)` | `SizeChangedFcn`, Monitor dialog | Manually recomputes `.Position` of ~30 controls (fully hand-coded layout) |
| `OnPlotOptionsTabResized(table)` | `SizeChangedFcn`, param/events tabs | Resizes uitable + column widths |
| `OnLooseFigureClosed(src,~,lh)` | `CloseRequestFcn`, any plot figure | Deletes the auto-refresh listener `lh` and the figure |
| `StackedBar(ax, data, names, colors)` | Called by `OnTrialRegistered` | Draws horizontal stacked-bar summary of trial result codes |
| `OnStackedBarSingleClick(h,~)` | `ButtonDownFcn` on a bar segment | Toggles a "force shown" label/tooltip |

---

## External Dependencies

- **`ArduinoConnection.m`** (same directory) — owns the serial port object, byte/message
  protocol, and all trial/event/parameter data. Key surface this file calls into:
  `Start`, `Stop`, `Reset`, `Close`, `Reconnect`, `SendMessage`, `SendString`,
  `UpdateParams_AddToQueue`, `UpdateParams_Execute`, `SaveExperiment`, `SaveAsExperiment`,
  `LoadExperiment`, `SaveParameters`, `LoadParameters`, plus observable properties
  `ParamNames`, `ParamValues`, `EventMarkerNames`, `EventMarkers`, `Trials`,
  `TrialsCompleted`, `ResultCodeNames`, `AutosaveEnabled`, `ExperimentFileName`. Read that
  file separately for the serial protocol and trial state machine.
- **`prettyHxg`** — external histogram-plotting helper (used by `Hist_Execute`,
  `Bootstrap_CDF_Analysis_GUI`). Not defined in this file, and not present anywhere in
  this folder — it must be on the MATLAB path (e.g. a shared lab utilities folder). A
  fresh checkout of just this directory will fail on the Histogram/CDF/Analysis tabs
  until it's added to the path.
- **`makeStandardFigure`** — external styled-figure helper (used by `CDF`,
  `Bootstrap_CDF_Analysis_GUI`). Same situation as `prettyHxg`: not in this folder, must
  be on the MATLAB path.
- **`logo.png`** — splash-screen image, loaded relative to `which('MouseBehaviorInterface')`.
- **Toolboxes**: Instrument Control Toolbox (legacy `serial()`/`instrhwinfo` API, not the
  newer `serialport`), Java interop (`javax.swing.JWindow`, `im2java`) for the splash
  screen, MATLAB R2021b+ for the task scheduler.
- **File formats**: `.mat` for experiment data (via `ArduinoConnection`), plot settings
  (`DefaultPlotParams.mat`, variable `plotSettings`), task scheduler settings
  (`DefaultTaskSchedulerParams.mat`, variable `taskSchedulerSettings`).
- **`HiddenParams.txt`** (optional, next to `MouseBehaviorInterface.m`; template:
  `HiddenParams.example.txt`): plain text, one parameter name per line (case-insensitive),
  blank lines and `#` comments ignored. Listed parameters are left out of the Experiment
  Control table only; they are still stored in `Arduino.ParamValues`, saved/loaded with
  experiments and parameter files, and remain available to `GetParam`/`SetParam`, the Task
  Scheduler and the raster param overlay. Unknown names (or an unreadable file) give a
  warning and are ignored. Read once when Experiment Control is created (restart to apply).
  `GetVisibleParamIdx` returns the visible indices; the table stores them in
  `ExperimentControl.UserData.VisibleParams`, and `OnParamChangedViaGUI` maps table row ->
  param index through it (**row k is not param id k when params are hidden**).
- **`ModePresets.m`**: data-only function returning named parameter presets (`Hyb500`, `Op500`,
  `Op0`; mode = HYBRID|OPERANT x `ABORT_MIN` 500|0 ms). File > Load Mode Preset > <name> calls
  `MouseBehaviorInterface.ApplyModePreset(arduino, name)`, which resolves names to ids (hidden
  params included), queues them and runs `UpdateParams_Execute` (same path as Load Parameters).
  Only params listed in the preset change. **The Task Scheduler overrides presets:**
  `TaskSchedulerExecute` runs after every completed trial and `SetParam`s every matching row, so
  rows targeting preset params win on those trials; `ArduinoApplyPreset` warns
  (`MBI:Preset:schedulerOverrides`) if the scheduler is enabled and has such rows. Edit/add presets in `ModePresets.m`; names must match
  the firmware `ParamID` names (checked by `tests/MBIPresetsTest.m`).

---

## Known Quirks / Gotchas

- **Dead "Window > Experiment Control" menu item** (3 call sites) — wired as
  `@(~,~) @obj.CreateDialog_ExperimentControl` (note the stray `@` and missing `()`), so it
  builds a function handle but never calls it. Clicking this menu entry silently does
  nothing. Compare to correctly-wired siblings like `@(~,~) obj.CreateDialog_Monitor`.
- **`CreateDialog_CameraControl` is referenced but never defined** — the Task Scheduler's
  Window > Camera menu item calls a nonexistent method; clicking it throws an error.
- **`CreateDialog_Nidaq` and the `Nidaq` property are dead code** — fully built dialog,
  never invoked from the constructor or any menu.
- **Hard-coded magic numbers**: `700` ms reaction-time cutoff (histogram/bootstrap median
  and ECDF calculations), `nboot = 100000` bootstrap iterations, default `numBins = 17`,
  and a hard-coded 17-second plotting window (`linspace(0,17000,...)`).
- **Bootstrap p-value is computed but never displayed** — `p = num_above/(num_above +
  num_below)` has no semicolon, so it only prints to the MATLAB console; there's no dialog
  or figure text showing it.
- **Splash logo path is Windows-only**: built as `[fncpath, '\logo.png']` — breaks on
  Linux/Mac.
- **Legacy `serial()` API** (deprecated in newer MATLAB) is used via `ArduinoConnection` —
  relevant for any future compatibility work.
- **Global plot-pause switch is opt-in per method** — `obj.UserData.UpdatePlot` is checked
  manually at the top of every `*_Execute` method. A new plot type that forgets this check
  will ignore the "Disable" menu option.
- **Fully manual, pixel-based resize logic** for the Monitor dialog
  (`OnMonitorDialogResized` recomputes ~30 control positions by hand) — fragile; adding or
  removing a control means updating this arithmetic.
- **No declared properties for UI/plot state** — you must trace the `Create*` methods to
  learn the real shape of `Rsc`/`UserData`; `isfield`/`isvalid` guards are used everywhere
  instead of a fixed schema.
- **Event codes are just popup indices** into `obj.Arduino.EventMarkerNames` — there's no
  symbolic/named-constant mapping in this file; the meaning of each code is defined
  entirely by the Arduino firmware / `ArduinoConnection`.
- **Autosave nag only gates Start**, not Stop/Reset — there's no equivalent safety check on
  those paths (Close has its own separate confirmation dialog).
- **Splash screen uses raw Java interop** (`javax.swing.JWindow`), unlike every other
  window in the app — no menu bar, no resize, and it's disposed via a `timer` rather than
  a `CloseRequestFcn`.

---

## Where to Look Next

- **Serial protocol, byte-level messages, trial state machine (IDLE/TRIAL/ITI/etc.), and
  the experiment data model** all live in `ArduinoConnection.m` — start there for anything
  hardware- or data-format-related.
- **Arduino firmware** defines what each event code / parameter actually means at runtime —
  not visible from either MATLAB file.
