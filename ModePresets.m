function presets = ModePresets()
% MODEPRESETS  Named parameter presets for the behavior modes (issue #3). Data only.
% presets.<PresetName>.<PARAM_NAME> = value; a preset changes only the params it lists.
% PROVISIONAL: Op500's ABORT_MIN and Op0's operant flags are inferred from lab templates; confirm with the lab.
presets.Hyb500 = struct('HYBRID', 1, 'PAVLOVIAN', 0, 'OPERANT', 0, 'ENFORCE_NO_LICK', 1, 'EARLY_LICK_ABORT', 1, 'ABORT_MIN', 500, 'ABORT_MAX', 3333);
presets.Op500  = struct('HYBRID', 0, 'PAVLOVIAN', 0, 'OPERANT', 1, 'ENFORCE_NO_LICK', 1, 'EARLY_LICK_ABORT', 1, 'ABORT_MIN', 500, 'ABORT_MAX', 3333);
presets.Op0    = struct('HYBRID', 0, 'PAVLOVIAN', 0, 'OPERANT', 1, 'ENFORCE_NO_LICK', 1, 'EARLY_LICK_ABORT', 1, 'ABORT_MIN', 0,   'ABORT_MAX', 3333);
end
