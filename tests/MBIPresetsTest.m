classdef MBIPresetsTest < matlab.unittest.TestCase
	% Tests for mode presets (issue #3). Headless: Instrument Control Toolbox and dialogs are stubbed by tests/shims.
	% Run:  matlab -batch "addpath('tests/shims'); r = runtests('tests'); disp(table(r)); exit(any([r.Failed]))"
	properties
		Names = {'HYBRID','PAVLOVIAN','OPERANT','ENFORCE_NO_LICK','EARLY_LICK_ABORT','ABORT_MIN','ABORT_MAX','ITI'}
		Defaults = [0 0 0 0 0 100 100 10000]
		Sandbox
		Mbi
	end
	methods (TestClassSetup)
		function makeSandbox(tc)
			% Sandbox copy of the repo + fake "experiment" file carrying the param names/defaults
			here = fileparts(mfilename('fullpath'));
			root = fileparts(here);
			tc.Sandbox = tempname; mkdir(tc.Sandbox);
			for pat = {'*.m','*.png','DefaultPlotParams.mat'}, copyfile(fullfile(root, pat{1}), tc.Sandbox); end
			taskSchedulerSettings = repmat({'', 'NONE', []}, [24, 1]); %#ok<NASGU>
			save(fullfile(tc.Sandbox, 'DefaultTaskSchedulerParams.mat'), 'taskSchedulerSettings');
			addpath(fullfile(here, 'shims'), tc.Sandbox);
			setappdata(0, 'MBI_TestFile', []);
			obj = ArduinoConnection('/offline');
			obj.ParamNames = tc.Names;
			obj.ParamValues = tc.Defaults;
			obj.StateNames = {'IDLE','TRIAL'};
			obj.StateCanUpdateParams = [true false];
			obj.ResultCodeNames = {'a','b'};
			obj.EventMarkerNames = {'e1','e2'};
			fixture = fullfile(tc.Sandbox, 'fixture.mat');
			save(fixture, 'obj');
			setappdata(0, 'MBI_TestFile', fixture);
		end
	end
	methods (TestClassTeardown)
		function cleanup(tc)
			rmpath(fullfile(fileparts(mfilename('fullpath')), 'shims'), tc.Sandbox);
			rmdir(tc.Sandbox, 's'); rmappdata(0, 'MBI_TestFile');
		end
	end
	methods (TestMethodTeardown)
		function teardown(tc)
			if isa(tc.Mbi, 'MouseBehaviorInterface')
				for f = {'ExperimentControl','Monitor','TaskScheduler'}
					if isfield(tc.Mbi.Rsc, f{1}) && isvalid(tc.Mbi.Rsc.(f{1})), delete(tc.Mbi.Rsc.(f{1})); end
				end
			end
			tc.Mbi = []; close all force
		end
	end
	methods (Test)
		function presetValuesMatchLiteralTable(tc)
			%        HYBRID PAVLOVIAN OPERANT ENFORCE_NO_LICK EARLY_LICK_ABORT ABORT_MIN ABORT_MAX
			T.Hyb500 = [1 0 0 1 1 500 3333];
			T.Op500  = [0 0 1 1 1 500 3333];
			T.Op0    = [0 0 1 1 1 0   3333];
			P = ModePresets();
			tc.verifyEqual(fieldnames(P)', fieldnames(T)');
			for pn = fieldnames(T)'
				tc.verifyEqual(cellfun(@(c) P.(pn{1}).(c), tc.Names(1:7)), T.(pn{1}), pn{1});
			end
		end
		function applyChangesOnlyPresetParams(tc)
			a = ArduinoConnection('/offline');   % loads the fixture via the uigetfile shim
			a.State = 1; a.ParamUpdateQueue = [];   % 1 = IDLE: params may change
			MouseBehaviorInterface.ApplyModePreset(a, 'Hyb500');
			tc.verifyEqual(a.ParamValues, [1 0 0 1 1 500 3333 10000]);   % ITI untouched
			tc.verifyEmpty(a.ParamUpdateQueue);   % sent, not left queued
		end
		function schedulerDisabledByDefault(tc)
			tc.Mbi = MouseBehaviorInterface();
			tc.verifyFalse(tc.Mbi.UserData.TaskSchedulerEnabled);
		end
		function paramsWindowShowsExperimentFilePath(tc)
			tc.Mbi = MouseBehaviorInterface();
			label = tc.Mbi.Rsc.ExperimentControl.UserData.Ctrl.Label_File;
			p = fullfile(filesep, 'tmp', 'my_exp.mat');
			tc.Mbi.Arduino.ExperimentFileName = p;
			tc.verifyEqual(label.String, ['File: ', p]);
			tc.Mbi.Arduino.ExperimentFileName = fullfile(tc.Sandbox, repmat('d', 1, 300), 'tail_name.mat');   % too long: file name must stay visible
			tc.verifyTrue(endsWith(label.String, 'tail_name.mat') && label.Extent(3) <= label.Position(3));
		end
		function loadDialogOpensInLastDirAndRemembersChoice(tc)
			g = 'HSOMbehaviorSuite';
			if ispref(g, 'LastDir'), tc.addTeardown(@setpref, g, 'LastDir', getpref(g, 'LastDir')); else, tc.addTeardown(@rmpref, g, 'LastDir'); end
			other = tempname; mkdir(other); tc.addTeardown(@rmdir, other, 's');
			LastDir(other);
			tc.Mbi = MouseBehaviorInterface();   % offline start loads the fixture through the uigetfile shim
			tc.verifyEqual(getappdata(0, 'MBI_LastDialogArg'), fullfile(other, '*.mat'));
			tc.verifyEqual(strip(LastDir(), 'right', filesep), tc.Sandbox);
		end
		function menuAppliesPreset(tc)
			tc.Mbi = MouseBehaviorInterface();
			a = tc.Mbi.Arduino; a.State = 1;
			menu = findall(tc.Mbi.Rsc.ExperimentControl, 'Type', 'uimenu', 'Label', 'Load Mode Preset');
			items = findall(menu, 'Type', 'uimenu', 'Parent', menu);
			tc.verifyEqual(sort({items.Label}), sort({'Hyb500','Op500','Op0'}));
			item = items(strcmp({items.Label}, 'Op0'));
			cb = item.MenuSelectedFcn; if isempty(cb), cb = item.Callback; end
			feval(cb{1}, item, [], cb{2:end});
			tc.verifyEqual(a.ParamValues(1:7), [0 0 1 1 1 0 3333]);
		end
	end
end
