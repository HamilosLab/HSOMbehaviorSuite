function out = profileTrials(nTrials, eventsPerTrial)
% Simulates a session offline (no Arduino, no GUI): feeds ProcessMessage() the lines the Arduino
% would send, through the real MouseBehaviorInterface trial handler with autosave on, and reports
% per-trial cost early vs late in the session.
%   out = profileTrials(2000, 20)
% Needs the repo and tests/stubs on the path (stubs/uigetfile stops dialogs blocking).
if nargin < 1, nTrials = 2000; end
if nargin < 2, eventsPerTrial = 20; end
tmp = tempname; mkdir(tmp); cleaner = onCleanup(@() rmdir(tmp, 's'));

% Experiment file the interface loads (offline, so autosave is off until we enable it)
a = ArduinoConnection('/offline');
a.ParamNames = {'ITI', 'RewardSize', 'P', 'Q'}; a.ParamValues = [10 5 1 2];
a.StateNames = {'IDLE', 'RUN'}; a.StateCanUpdateParams = [true false];
a.ResultCodeNames = {'HIT', 'MISS', 'EARLY'};
a.EventMarkerNames = arrayfun(@(i) sprintf('E%d', i), 1:eventsPerTrial, 'UniformOutput', false);
file = fullfile(tmp, 'exp.mat'); obj = a; save(file, 'obj'); %#ok<NASGU>

m = MouseBehaviorInterface('GUI', false, 'Port', '/offline', 'ExperimentFile', file);
a = m.Arduino; a.State = 2; a.AutosaveEnabled = true;

tTrial = zeros(nTrials, 1);
for i = 1:nTrials
    t0 = tic;
    for e = 0:eventsPerTrial-1
        a.ProcessMessage(sprintf('& %d %d', e, i*1000 + e));
    end
    a.ProcessMessage(sprintf('` %d', mod(i, 3)));   % result code -> TrialsCompleted -> autosave
    tTrial(i) = toc(t0);
end

k = max(1, round(nTrials / 10));
out.nTrials = nTrials;
out.msPerTrialFirst = 1000 * mean(tTrial(1:k));
out.msPerTrialLast = 1000 * mean(tTrial(end-k+1:end));
out.totalSec = sum(tTrial);
out.fileMB = dir(file).bytes / 1e6;

% Per-trial plot-data cost: the original handler rebuilds [Trials.Code] every trial
tc = tic; for r = 1:20, codes = reshape([a.Trials.Code], [], 1); histcounts(codes, 1:4); end %#ok<NASGU>
out.msRebuildCodesAtEnd = 1000 * toc(tc) / 20;
fprintf('%d trials x %d events: first %.1f ms/trial, last %.1f ms/trial, total %.1f s, file %.1f MB, rebuild codes %.2f ms\n', ...
    out.nTrials, eventsPerTrial, out.msPerTrialFirst, out.msPerTrialLast, out.totalSec, out.fileMB, out.msRebuildCodesAtEnd);
end
