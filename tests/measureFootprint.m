function measureFootprint(experimentFile, useGUI)
% Prints MATLAB resident memory and idle CPU after building MouseBehaviorInterface offline.
% Run each mode in its own MATLAB process so the numbers are comparable:
%   matlab -batch "measureFootprint('exp.mat', true)"   vs   ... false)
% Linux only (reads /proc). experimentFile: an experiment .mat saved from ArduinoConnection.
m = MouseBehaviorInterface('GUI', useGUI, 'Port', '/offline', 'ExperimentFile', experimentFile); %#ok<NASGU>
drawnow; pause(2)
t0 = cputime; w0 = tic; pause(15)
idleCpuPct = 100 * (cputime - t0) / toc(w0);
status = fileread('/proc/self/status');
rssMB = str2double(regexp(status, 'VmRSS:\s+(\d+)', 'tokens', 'once')) / 1024;
fprintf('GUI=%d  RSS=%.0f MB  idle CPU=%.2f%%  figures=%d\n', useGUI, rssMB, idleCpuPct, numel(findall(groot, 'Type', 'figure')));
end
