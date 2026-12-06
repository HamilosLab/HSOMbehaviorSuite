classdef MBIParamVisibilityTest < matlab.unittest.TestCase
	% Tests for HiddenParams.txt (show/hide parameters in Experiment Control). Headless/offline.
	% Run from any folder:  matlab -batch "r = runtests('<repo>/tests'); disp(table(r)); exit(any([r.Failed]))"
	% tests/shims stand in for Instrument Control Toolbox / modal dialogs (never used outside tests).
	% Tests run on a sandbox copy of the repo, so nothing is written into the checkout.
	properties
		Sandbox
		Fixture
		Mbi
	end
	properties (Constant)
		Names = {'_DEBUG','HYBRID','OPERANT','ITI','TARGET'};
	end
	methods (TestClassSetup)
		function setup(tc)
			here = fileparts(mfilename('fullpath'));
			root = fileparts(here);
			tc.Sandbox = tempname; mkdir(tc.Sandbox);
			for pat = {'*.m','*.png','DefaultPlotParams.mat'}, copyfile(fullfile(root, pat{1}), tc.Sandbox); end
			% Constructor errors if this file is missing (pre-existing behaviour, unrelated to this feature)
			taskSchedulerSettings = repmat({'', 'NONE', []}, [24, 1]); %#ok<NASGU>
			save(fullfile(tc.Sandbox, 'DefaultTaskSchedulerParams.mat'), 'taskSchedulerSettings');
			addpath(fullfile(here, 'shims'), tc.Sandbox);
			% Fake "experiment" file with param names/values like the firmware sends (how offline mode gets params)
			setappdata(0, 'MBI_TestFile', []);
			obj = ArduinoConnection('/offline');
			obj.ParamNames = tc.Names;
			obj.ParamValues = [0 1 0 3000 5000];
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
			% delete() bypasses CloseRequestFcn (ArduinoClose); do not rely on ArduinoClose in tests
			if isa(tc.Mbi, 'MouseBehaviorInterface')
				for f = {'ExperimentControl','Monitor','TaskScheduler'}
					if isfield(tc.Mbi.Rsc, f{1}) && isvalid(tc.Mbi.Rsc.(f{1})), delete(tc.Mbi.Rsc.(f{1})); end
				end
			end
			tc.Mbi = [];
			close all force
			cfg = fullfile(tc.Sandbox, 'HiddenParams.txt');
			if isfile(cfg), delete(cfg); end
		end
	end
	methods
		function cfg = writeConfig(tc, text)
			cfg = fullfile(tc.Sandbox, 'HiddenParams.txt');
			fid = fopen(cfg, 'w'); fwrite(fid, text); fclose(fid);
		end
		function t = construct(tc)
			tc.Mbi = MouseBehaviorInterface();   % offline via shims
			t = tc.Mbi.Rsc.ExperimentControl.UserData.Ctrl.Table_Params;
		end
	end
	methods (Test)
		function noConfigAllVisible(tc)
			tc.verifyEqual(MouseBehaviorInterface.GetVisibleParamIdx(tc.Names, fullfile(tc.Sandbox, 'nope.txt')), 1:5);
			t = tc.construct();   % no HiddenParams.txt in sandbox
			tc.verifyEqual(t.RowName, tc.Names');
			tc.verifyEqual(t.Data, [0 1 0 3000 5000]');
		end
		function configHidesExactlyThoseParams(tc)
			% mixed case, surrounding spaces, CRLF, blank and comment lines
			cfg = tc.writeConfig(sprintf('# comment\r\n  hybrid  \r\n\r\nITI\r\n# TARGET\r\n'));

			tc.verifyEqual(MouseBehaviorInterface.GetVisibleParamIdx(tc.Names, cfg), [1 3 5]);
			t = tc.construct();
			tc.verifyEqual(t.RowName, {'_DEBUG','OPERANT','TARGET'}');
			tc.verifyEqual(t.Data, [0 0 5000]');
		end
		function guiEditMapsRowToParamId(tc)
			tc.writeConfig(sprintf('HYBRID\nITI\n'));   % visible rows: _DEBUG(1) OPERANT(3) TARGET(5)
			t = tc.construct();
			tc.Mbi.Arduino.ParamUpdateQueue = zeros(0, 2);
			% t.CellEditCallback = {fcn, arduino, visIdx}: invoke it exactly as the uitable would
			cb = t.CellEditCallback;
			cb{1}(t, struct('Indices', [2 1], 'NewData', 7), cb{2:end});
			cb{1}(t, struct('Indices', [3 1], 'NewData', 8), cb{2:end});
			tc.verifyEqual(sortrows(tc.Mbi.Arduino.ParamUpdateQueue), [3 7; 5 8]);
			% without a visIdx (old call signature) rows are param ids
			tc.Mbi.Arduino.ParamUpdateQueue = zeros(0, 2);
			MouseBehaviorInterface.OnParamChangedViaGUI([], struct('Indices', [4 1], 'NewData', 9), tc.Mbi.Arduino);
			tc.verifyEqual(tc.Mbi.Arduino.ParamUpdateQueue, [4 9]);
		end
	end
end
