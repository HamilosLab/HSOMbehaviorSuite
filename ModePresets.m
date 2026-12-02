function presets = ModePresets()
% MODEPRESETS  Named parameter presets for the behavior modes (issue #3). Data only, applied by
% MouseBehaviorInterface.ApplyModePreset (by parameter NAME, so order/count of firmware params does not matter).
%
% presets.<PresetName>.<PARAM_NAME> = value. A preset overrides ONLY the params it lists; everything
% else (REWARD_DURATION, quinine, shock, opto/stim params, timing ...) is left as the user has it.
% Names must match the firmware ParamID enum (MBI_vWI_003.ino) exactly (tests/MBIPresetsTest.m checks this).
%
% Mode = (HYBRID | OPERANT) x ABORT_MIN (ms after cue before an early lick aborts the trial):
%   Hyb500: hybrid, reaction licks <500 ms tolerated   (paper: beginner stage)
%   Op500 : operant, reaction licks <500 ms tolerated  (paper: intermediate stage)
%   Op0   : operant, no reaction licks tolerated       (paper: mature stage)
% Evidence: lab session-note templates (Template hyb500/op500/op0 stimulation/templatenote), Hamilos et
% al. 2021 eLife Methods, firmware semantics. ABORT_MAX=3333 equals INTERVAL_MIN (end of early window).
%
% PROVISIONAL (needs maintainer confirmation, see PR notes):
%   - Op0: the lab file 'Template op0.txt' has HYBRID=1/OPERANT=0, but 'Template op0 stimulation.txt' and
%     'templatenote.txt' have HYBRID=0/OPERANT=1. Operant is assumed.
%   - Which other params belong in a preset (timing block, REWARD_DURATION, P_STIM_ON_FLICK) is open; none
%     are included because the evidence is inconsistent (40/50/100, 30/0) or rig-specific.
common = struct('PAVLOVIAN', 0, 'ENFORCE_NO_LICK', 1, 'EARLY_LICK_ABORT', 1, 'ABORT_MAX', 3333);
presets.Hyb500 = orderfields(setfields_(common, 'HYBRID', 1, 'OPERANT', 0, 'ABORT_MIN', 500)); %#ok<*SFLD>
presets.Op500  = orderfields(setfields_(common, 'HYBRID', 0, 'OPERANT', 1, 'ABORT_MIN', 500));
presets.Op0    = orderfields(setfields_(common, 'HYBRID', 0, 'OPERANT', 1, 'ABORT_MIN', 0));
end

function s = setfields_(s, varargin)
for i = 1:2:numel(varargin), s.(varargin{i}) = varargin{i+1}; end
end
