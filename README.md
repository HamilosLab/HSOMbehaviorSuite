# HSOMbehaviorSuite v2.0 (9-23-23 release)
## The Harvard School of Mouse Behavioral Control Suite

As used in Hamilos et al., _eLife_, 2021 (https://doi.org/10.7554/eLife.62583) and Hamilos and Assad, 2020 (https://doi.org/10.1101/2020.06.03.128272)

Contains behavioral control files for use with MATLAB 2021B+ and Arduino

The Harvard School of Mouse (HSOM) Behavioral Control Suite consists of an Arduino State System controller and MATLAB serial interface for setting parameters and collecting/viewing behavioral events on-line.

>Authors:
  >
  >Matlab Serial Interface:       Ofer Mazor
  >
  >Original Arduino State System Backbone:      Lingfeng Hou
  >
  >Matlab HSOM GUI Interface:       Lingfeng Hou and Allison Hamilos
  >
  >Harvard School of Mouse Arduino Controllers:       Allison Hamilos

Last updated by Allison Hamilos on September 27, 2023. Please contact ahamilos{at}wi.mit.edu if you have questions or encounter issues.

## New to version 2.0

  - Added TaskScheduler to run automated paramter changes (adapted from original version by Lingfeng Hou)
  - Fixed bugs in histogram function
  - Improved look and feel of plotting functions (e.g., now using makeStandardFigure and prettyHxg)
  - Default plot parameters can now be saved as DefaultPlotParams.mat to the folder with MouseBehaviorInterface
  - Parameters can be hidden from the Experiment Control table: copy HiddenParams.example.txt to HiddenParams.txt (same folder as MouseBehaviorInterface.m) and list one parameter name per line. Hidden parameters are still saved, loaded and sent as usual. No file = all parameters shown.
  - Mode presets: File > Load Mode Preset > Hyb500 / Op500 / Op0 writes the mode-defining parameters (HYBRID, PAVLOVIAN, OPERANT, ENFORCE_NO_LICK, EARLY_LICK_ABORT, ABORT_MIN, ABORT_MAX) and leaves all other parameters unchanged. Note: the Task Scheduler (enabled by default) re-applies its rows after every trial and overrides the preset on matching trials (e.g. the lab's DefaultTaskSchedulerParams.mat sets HYBRID/OPERANT/ENFORCE_NO_LICK for trials 0:10 and 10:1000); a warning is printed when this applies. Disable or edit the Task Scheduler to keep the preset. Definitions live in ModePresets.m.

## Equipment Needed

  - MATLAB2021B+
  - Arduino 1.8.12+   NB: If using Teensy controllers, you will also need to install Teensy add ons to Arduino from PRJC: https://www.pjrc.com/teensy/
  - 2 Arduino controllers (code comments target Teensy 3.6 by default, also 3.2; the current sketches also compile for Teensy 4.1, compile-tested only, not run on hardware)
    - One controller is for behavior, the other is for optogenetics
  - LEDs and speakers

## Toolboxes

  - Instrument Control Toolbox
  - Statistics and Machine Learning Toolbox

## Instructions

0. Clone or download the repo. Add the folders to your MATLAB 2021B+ path.
1. You will need to configure each Arduino to match the pinouts annotated in the .ino files
2. Upload the current MBI_vWI_003/MBI_vWI_003.ino Arduino sketch to the Behavior Controller Arduino
3. Upload the current OptoController_WI_v003/OptoController_WI_v003.ino Arduino sketch to the Optogenetics Controller Arduino
    - The pin assignments in these sketches are those of the lab "WI" rig boxes (see the version comments in each file); edit the `#define PIN_*` lines to match your wiring
    - The original sketches used in Hamilos et al., _eLife_, 2021 are kept unchanged in Photometry_and_Optogenetics_Controller_2019/ and Optogenetics_Controller4/ (to reproduce the paper). Note that Optogenetics_Controller4.ino does not compile as-is (missing `+` at line 544); use OptoController_WI_v003 instead
4. Open MATLAB2021B+ and run MouseBehaviorInterface
    - Select the COM port for the Behavior Controller Arduino
      - You can now edit parameters of the behavior controller, start and save files, and track behavior with the plotting window
5. For best results, open a new instance of Matlab to run the Optogenetics Controller, run: OptogeneticsController
    - Select the COM port of the Optogenetics Controller Arduino
      - You can now set stimulation parameters

