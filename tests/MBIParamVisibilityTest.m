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
			if isfile(cfg), if isunix, system(['chmod 644 ''' cfg '''']); end, delete(cfg); end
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
			tc.verifyWarningFree(@() MouseBehaviorInterface.GetVisibleParamIdx(tc.Names, fullfile(tc.Sandbox, 'nope.txt')));
			tc.verifyEqual(MouseBehaviorInterface.GetVisibleParamIdx(tc.Names, fullfile(tc.Sandbox, 'nope.txt')), 1:5);
			t = tc.construct();   % no HiddenParams.txt in sandbox
			tc.verifyEqual(t.RowName, tc.Names');
			tc.verifyEqual(t.Data, [0 1 0 3000 5000]');
		end
		function configHidesExactlyThoseParams(tc)
			% mixed case, surrounding spaces, CRLF, blank and comment lines
			cfg = tc.writeConfig(sprintf('# comment\r\n  hybrid  \r\n\r\nITI\r\n# TARGET\r\n'));
			tc.verifyWarningFree(@() MouseBehaviorInterface.GetVisibleParamIdx(tc.Names, cfg));   % '#' and blank lines are not names
			tc.verifyEqual(MouseBehaviorInterface.GetVisibleParamIdx(tc.Names, cfg), [1 3 5]);
			t = tc.construct();
			tc.verifyEqual(t.RowName, {'_DEBUG','OPERANT','TARGET'}');
			tc.verifyEqual(t.Data, [0 0 5000]');
		end
		function onlyCommentsAndBlankLinesHidesNothingSilently(tc)
			cfg = tc.writeConfig(sprintf('# TARGET\n\n   \n#ITI\r\n'));
			tc.verifyWarningFree(@() MouseBehaviorInterface.GetVisibleParamIdx(tc.Names, cfg));
			tc.verifyEqual(MouseBehaviorInterface.GetVisibleParamIdx(tc.Names, cfg), 1:5);
		end
		function allHiddenGivesEmptyTable(tc)
			cfg = tc.writeConfig(strjoin(tc.Names, newline));
			tc.verifyEmpty(MouseBehaviorInterface.GetVisibleParamIdx(tc.Names, cfg));
			tc.verifyEmpty(tc.construct().Data);
		end
		function unknownNameWarnsAndIsIgnored(tc)
			cfg = tc.writeConfig(sprintf('HYBRID\nNOT_A_PARAM\n'));
			tc.verifyWarning(@() MouseBehaviorInterface.GetVisibleParamIdx(tc.Names, cfg), 'MBI:HiddenParams:unknown');
			tc.verifyEqual(MouseBehaviorInterface.GetVisibleParamIdx(tc.Names, cfg), [1 3 4 5]);
			tc.verifyWarning(@() tc.construct(), 'MBI:HiddenParams:unknown');   % constructs fine
			tc.verifyEqual(tc.Mbi.Rsc.ExperimentControl.UserData.Ctrl.Table_Params.RowName, {'_DEBUG','OPERANT','ITI','TARGET'}');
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
		function hiddenParamsStillAvailableAndTableTracksChanges(tc)
			tc.writeConfig(sprintf('HYBRID\nITI\n'));
			t = tc.construct();
			tc.Mbi.Arduino.ParamValues = [0 1 0 111 222];   % programmatic change incl. hidden ids
			tc.verifyEqual(t.Data, [0 0 222]');
			tc.verifyEqual(tc.Mbi.GetParam('ITI'), 111);     % hidden param still readable by name
			tc.verifyEqual(tc.Mbi.GetParam('hybrid'), 1);
			tc.Mbi.Arduino.ParamUpdateQueue = zeros(0, 2);
			tc.Mbi.SetParam('ITI', 4000);                    % and settable by name -> id 4
			tc.verifyEqual(tc.Mbi.Arduino.ParamUpdateQueue, [4 4000]);
		end
		function binaryGarbageConfigDoesNotCrash(tc)
			cfg = tc.writeConfig(char([0 255 1 2 3 200 10 13 0 128]));
			tc.verifyWarning(@() MouseBehaviorInterface.GetVisibleParamIdx(tc.Names, cfg), 'MBI:HiddenParams:unknown');
			tc.verifyEqual(MouseBehaviorInterface.GetVisibleParamIdx(tc.Names, cfg), 1:5);
		end
		function unreadableConfigFallsBackToAllVisible(tc)
			tc.assumeTrue(isunix, 'uses chmod');
			cfg = tc.writeConfig('HYBRID');
			system(['chmod 000 ''' cfg '''']);
			tc.assumeFalse(isfile(cfg) && ~isempty(fileread_ok(cfg)), 'file still readable (running as root?)');
			tc.verifyWarning(@() MouseBehaviorInterface.GetVisibleParamIdx(tc.Names, cfg), 'MBI:HiddenParams:unreadable');
			tc.verifyEqual(MouseBehaviorInterface.GetVisibleParamIdx(tc.Names, cfg), 1:5);
		end
	end
end

function s = fileread_ok(f)
	try, s = fileread(f); catch, s = ''; end
end
