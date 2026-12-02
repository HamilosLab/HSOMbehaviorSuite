classdef MBIPresetsTest < matlab.unittest.TestCase
	% Tests for ModePresets / MouseBehaviorInterface.ApplyModePreset (issue #3). Headless, no hardware.
	% Run:  matlab -batch "addpath('tests/shims'); r = runtests('tests'); disp(table(r)); exit(any([r.Failed]))"
	% Firmware cross-check parses the ParamID enum / _paramNames / _params init of MBI_vWI_003/MBI_vWI_003.ino
	% (override the file with env var MBI_PRESET_INO).
	properties
		Names     % firmware param names, in id order
		Defaults  % firmware default values, in id order
		Ino
		Sandbox
		Fixture
		Mbi
	end
	methods (TestClassSetup)
		function parseFirmware(tc)
			here = fileparts(mfilename('fullpath'));
			root = fileparts(here);
			ino = getenv('MBI_PRESET_INO');
			if isempty(ino), ino = fullfile(root, 'MBI_vWI_003', 'MBI_vWI_003.ino'); end
			tc.Ino = ino;
			txt = fileread(ino);
			% enum block
			enumBody = regexp(txt, 'enum ParamID\s*\{(.*?)\};', 'tokens', 'once');
			ids = regexp(enumBody{1}, '^\s*(\w+)\s*,?', 'tokens', 'lineanchors');
			ids = [ids{:}]; ids(strcmp(ids, '_NUM_PARAMS')) = [];
			% names list
			namesBody = regexp(txt, '_paramNames\[\]\s*=\s*\{(.*?)\};', 'tokens', 'once');
			nm = regexp(namesBody{1}, '"(\w+)"', 'tokens'); nm = [nm{:}];
			% defaults list
			defBody = regexp(txt, 'int _params\[_NUM_PARAMS\]\s*=\s*\{(.*?)\};', 'tokens', 'once');
			vals = regexp(defBody{1}, '^\s*(-?\d+)\s*,?', 'tokens', 'lineanchors');
			vals = cellfun(@(c) str2double(c{1}), vals);
			assert(isequal(ids, nm), 'ino enum and _paramNames disagree');
			assert(numel(vals) == numel(nm), 'ino defaults count != names count');
			tc.Names = nm; tc.Defaults = vals;
		end
		function makeSandbox(tc)
			% Sandbox copy of the repo + fake "experiment" file carrying the firmware param names/defaults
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
			tc.Fixture = fullfile(tc.Sandbox, 'fixture.mat');
			save(tc.Fixture, 'obj');
			setappdata(0, 'MBI_TestFile', tc.Fixture);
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
			cfg = fullfile(tc.Sandbox, 'HiddenParams.txt'); if isfile(cfg), delete(cfg); end
		end
	end
	methods
		function a = newArduino(tc, state)
			a = ArduinoConnection('/offline');   % loads the fixture via the uigetfile shim
			a.ParamNames = tc.Names; a.ParamValues = tc.Defaults;
			a.State = state; a.ParamUpdateQueue = [];   % 1 = IDLE (params may change), 2 = TRIAL (they may not); LoadExperiment pre-queues all params
		end
	end
	methods (Test)
		function threePresetsExist(tc)
			tc.verifyEqual(fieldnames(ModePresets())', {'Hyb500','Op500','Op0'});
		end
		function namesMatchFirmwareEnum(tc)
			P = ModePresets();
			for pn = fieldnames(P)'
				for par = fieldnames(P.(pn{1}))'
					tc.verifyTrue(ismember(par{1}, tc.Names), sprintf('%s.%s is not in the firmware ParamID enum (%s)', pn{1}, par{1}, tc.Ino));
				end
			end
		end
		function valuesWithinFirmwareBounds(tc)
			% Firmware has no range checks: params are C int (parsed with String.toInt). Presets must be integers,
			% flags 0/1, times >= 0 and ABORT_MIN <= ABORT_MAX (and <= TRIAL_DURATION default).
			flags = {'HYBRID','PAVLOVIAN','OPERANT','ENFORCE_NO_LICK','EARLY_LICK_ABORT'};
			P = ModePresets();
			for pn = fieldnames(P)'
				p = P.(pn{1});
				for par = fieldnames(p)'
					v = p.(par{1});
					tc.verifyTrue(isscalar(v) && isnumeric(v) && v == fix(v) && abs(v) <= intmax('int32'), [pn{1} '.' par{1}]);
					if ismember(par{1}, flags), tc.verifyTrue(ismember(v, [0 1]), [pn{1} '.' par{1}]); else, tc.verifyGreaterThanOrEqual(v, 0); end
				end
				tc.verifyLessThanOrEqual(p.ABORT_MIN, p.ABORT_MAX);
				tc.verifyLessThanOrEqual(p.ABORT_MAX, tc.Defaults(strcmp(tc.Names, 'TRIAL_DURATION')));
				tc.verifyEqual(p.HYBRID + p.OPERANT + p.PAVLOVIAN, 1, [pn{1} ': exactly one of HYBRID/OPERANT/PAVLOVIAN']);
			end
		end
		function presetValuesMatchLiteralTable(tc)
			% Literal values (independent of ModePresets.m): all 7 params x 3 presets, as in the PR table.
			%        HYBRID PAVLOVIAN OPERANT ENFORCE_NO_LICK EARLY_LICK_ABORT ABORT_MIN ABORT_MAX
			T.Hyb500 = [1 0 0 1 1 500 3333];
			T.Op500  = [0 0 1 1 1 500 3333];
			T.Op0    = [0 0 1 1 1 0   3333];
			cols = {'HYBRID','PAVLOVIAN','OPERANT','ENFORCE_NO_LICK','EARLY_LICK_ABORT','ABORT_MIN','ABORT_MAX'};
			P = ModePresets();
			for pn = fieldnames(T)'
				tc.verifyEqual(sort(fieldnames(P.(pn{1}))), sort(cols'), pn{1});
				tc.verifyEqual(cellfun(@(c) P.(pn{1}).(c), cols), T.(pn{1}), pn{1});
			end
		end
		function applyGivesExpectedIdValueVector(tc)
			P = ModePresets();
			for pn = fieldnames(P)'
				a = tc.newArduino(1);
				MouseBehaviorInterface.ApplyModePreset(a, pn{1});
				expected = tc.Defaults;
				for par = fieldnames(P.(pn{1}))'
					expected(find(strcmp(tc.Names, par{1}))) = P.(pn{1}).(par{1}); %#ok<FNDSB>
				end
				tc.verifyEqual(a.ParamValues, expected, pn{1});
				tc.verifyEmpty(a.ParamUpdateQueue);
				% params the preset does not define are unchanged (ids)
				untouched = ~ismember(tc.Names, fieldnames(P.(pn{1})));
				tc.verifyEqual(a.ParamValues(untouched), tc.Defaults(untouched));
			end
		end
		function presetDoesNotClobberUserValues(tc)
			a = tc.newArduino(1);
			custom = {'REWARD_DURATION', 55; 'P_STIM_ON_FLICK', 30; 'ITI', 12345; 'QUININE_DURATION', 7};
			for i = 1:size(custom,1), a.ParamValues(strcmp(tc.Names, custom{i,1})) = custom{i,2}; end
			MouseBehaviorInterface.ApplyModePreset(a, 'Op0');
			for i = 1:size(custom,1), tc.verifyEqual(a.ParamValues(strcmp(tc.Names, custom{i,1})), custom{i,2}, custom{i,1}); end
		end
		function schedulerRowsOverridePresetAndWarn(tc)
			% Lab DefaultTaskSchedulerParams.mat rows (0:10 pretraining, 10:1000 operant): the enabled scheduler wins over a preset.
			tc.Mbi = MouseBehaviorInterface();
			a = tc.Mbi.Arduino; a.State = 1;
			tc.Mbi.UserData.TaskSchedulerEnabled = true;
			tc.Mbi.UserData.TaskSchedule = {'0:10','HYBRID',1; '0:10','OPERANT',0; '0:10','PAVLOVIAN',0; '0:10','ENFORCE_NO_LICK',0; '0:10','P_STIM_ON_FLICK',0; ...
				'10:1000','HYBRID',0; '10:1000','OPERANT',1; '10:1000','P_STIM_ON_FLICK',30; '10:1000','ENFORCE_NO_LICK',1};
			get = @(n) a.ParamValues(strcmp(a.ParamNames, n));
			cb = @() MouseBehaviorInterface.ArduinoApplyPreset([], [], a, 'Hyb500', tc.Mbi);
			tc.verifyWarning(cb, 'MBI:Preset:schedulerOverrides');
			tc.verifyEqual([get('HYBRID') get('OPERANT') get('ENFORCE_NO_LICK')], [1 0 1]);   % preset applied
			a.TrialsCompleted = 1; tc.Mbi.TaskSchedulerExecute();
			tc.verifyEqual([get('HYBRID') get('OPERANT') get('ENFORCE_NO_LICK')], [1 0 0]);   % scheduler cleared ENFORCE_NO_LICK
			a.TrialsCompleted = 10; tc.Mbi.TaskSchedulerExecute();
			tc.verifyEqual([get('HYBRID') get('OPERANT') get('ENFORCE_NO_LICK')], [0 1 1]);   % scheduler flipped Hyb500 to operant
			% scheduler disabled: no warning
			tc.Mbi.UserData.TaskSchedulerEnabled = false;
			tc.verifyWarningFree(@() MouseBehaviorInterface.ArduinoApplyPreset([], [], a, 'Op0', tc.Mbi));
		end
		function queuedWhenStateDisallowsThenSentOnExecute(tc)
			a = tc.newArduino(2);   % TRIAL: not allowed
			MouseBehaviorInterface.ApplyModePreset(a, 'Op500');
			tc.verifyEqual(a.ParamValues, tc.Defaults);                       % nothing applied yet
			tc.verifyEqual(size(a.ParamUpdateQueue, 1), numel(fieldnames(ModePresets().Op500)));
			a.State = 1; a.UpdateParams_Execute();
			tc.verifyEqual(a.ParamValues(strcmp(tc.Names, 'OPERANT')), 1);
			tc.verifyEmpty(a.ParamUpdateQueue);
		end
		function appliesWhenParamOrderDiffers(tc)
			% name-based: reversed firmware order still gets the right values
			a = tc.newArduino(1);
			a.ParamNames = fliplr(tc.Names); a.ParamValues = fliplr(tc.Defaults);
			MouseBehaviorInterface.ApplyModePreset(a, 'Hyb500');
			tc.verifyEqual(a.ParamValues(strcmp(a.ParamNames, 'ABORT_MIN')), 500);
			tc.verifyEqual(a.ParamValues(strcmp(a.ParamNames, 'HYBRID')), 1);
		end
		function unknownPresetErrorsCleanly(tc)
			a = tc.newArduino(1);
			tc.verifyError(@() MouseBehaviorInterface.ApplyModePreset(a, 'Nope'), 'MBI:Preset:unknown');
			tc.verifyEqual(a.ParamValues, tc.Defaults);
			tc.verifyEmpty(a.ParamUpdateQueue);
		end
		function unknownParamInPresetErrorsBeforeChangingAnything(tc)
			a = tc.newArduino(1);
			bad = struct('Bad', struct('HYBRID', 0, 'NOT_A_PARAM', 1));
			tc.verifyError(@() MouseBehaviorInterface.ApplyModePreset(a, 'Bad', bad), 'MBI:Preset:unknownParam');
			tc.verifyEqual(a.ParamValues, tc.Defaults);
			tc.verifyEmpty(a.ParamUpdateQueue);
		end
		function menuInExperimentControlAppliesPresetIncludingHiddenParams(tc)
			% Hide HYBRID and OPERANT (issue #2 config); the menu item must still set them.
			fid = fopen(fullfile(tc.Sandbox, 'HiddenParams.txt'), 'w'); fwrite(fid, sprintf('HYBRID\nOPERANT\n')); fclose(fid);
			tc.Mbi = MouseBehaviorInterface();
			a = tc.Mbi.Arduino; a.State = 1;
			dlg = tc.Mbi.Rsc.ExperimentControl;
			t = dlg.UserData.Ctrl.Table_Params;
			tc.verifyFalse(ismember('HYBRID', t.RowName));
			menu = findall(dlg, 'Type', 'uimenu', 'Label', 'Load Mode Preset');
			tc.verifyNotEmpty(menu);
			items = findall(menu, 'Type', 'uimenu', 'Parent', menu);
			tc.verifyEqual(sort({items.Label}), sort({'Hyb500','Op500','Op0'}));
			item = items(strcmp({items.Label}, 'Op0'));
			cb = item.MenuSelectedFcn; if isempty(cb), cb = item.Callback; end
			feval(cb{1}, item, [], cb{2:end});
			tc.verifyEqual(a.ParamValues(strcmp(a.ParamNames, 'OPERANT')), 1);
			tc.verifyEqual(a.ParamValues(strcmp(a.ParamNames, 'HYBRID')), 0);
			tc.verifyEqual(a.ParamValues(strcmp(a.ParamNames, 'ABORT_MIN')), 0);
			% visible table follows: ABORT_MIN row shows 0
			tc.verifyEqual(t.Data(strcmp(t.RowName, 'ABORT_MIN')), 0);
		end
	end
end
