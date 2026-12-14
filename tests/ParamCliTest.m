classdef ParamCliTest < matlab.unittest.TestCase
    % Offline tests for GUI-free parameter control (no Arduino, no dialogs).
    % Run from the repo root:  results = runtests('tests'); assertSuccess(results)

    properties
        ExperimentFile
    end

    methods (TestClassSetup)
        function addPaths(tc)
            here = fileparts(mfilename('fullpath'));
            tc.applyFixture(matlab.unittest.fixtures.PathFixture(fullfile(here, '..')));
            tc.applyFixture(matlab.unittest.fixtures.PathFixture(fullfile(here, 'stubs'))); % shadows uigetfile
        end

        function makeExperimentFile(tc)
            tmp = tc.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
            obj = ArduinoConnection('/offline'); % stubbed uigetfile "cancels", leaving an empty object
            obj.ParamNames = {'ITI', 'RewardSize'};
            obj.ParamValues = [10, 5];
            obj.StateNames = {'IDLE', 'RUN'};
            obj.StateCanUpdateParams = [true, false];
            tc.ExperimentFile = fullfile(tmp.Folder, 'exp.mat');
            save(tc.ExperimentFile, 'obj');
        end
    end

    methods (TestMethodSetup)
        function noLeftoverFigures(tc)
            tc.addTeardown(@() close(findall(groot, 'Type', 'figure')))
        end
    end

    methods (Test)
        function offlineLoadsFileWithoutDialog(tc)
            a = ArduinoConnection('/offline', tc.ExperimentFile);
            tc.verifyEqual(a.ParamNames, {'ITI', 'RewardSize'})
            tc.verifyEqual(a.ExperimentFileName, tc.ExperimentFile)
        end

        function badExperimentFileErrors(tc)
            bad = fullfile(fileparts(tc.ExperimentFile), 'bad.mat');
            x = 1; save(bad, 'x');
            tc.verifyError(@() ArduinoConnection('/offline', bad), 'ArduinoConnection:InvalidExperimentFile')
        end

        function listAndGet(tc)
            a = ArduinoConnection('/offline', tc.ExperimentFile);
            T = a.ListParams();
            tc.verifyEqual(T.Name, {'ITI'; 'RewardSize'})
            tc.verifyEqual(T.Value, [10; 5])
            tc.verifyEqual(a.GetParamValue('iti'), 10) % case-insensitive
            tc.verifyEqual(a.GetParamValue(2), 5)
        end

        function unknownParamAndBadValuesRejected(tc)
            a = ArduinoConnection('/offline', tc.ExperimentFile);
            tc.verifyError(@() a.GetParamValue('nope'), 'ArduinoConnection:UnknownParam')
            tc.verifyError(@() a.GetParamValue(3), 'ArduinoConnection:UnknownParam')
            tc.verifyError(@() a.SetParamValue('ITI', NaN), 'MATLAB:expectedFinite')
            tc.verifyError(@() a.SetParamValue('ITI', [1 2]), 'MATLAB:expectedScalar')
            tc.verifyError(@() a.SetParamValue('ITI', 'x'), 'MATLAB:invalidType')
            tc.verifyEqual(a.GetParamValue('ITI'), 10)
        end

        function setAppliesWhenStateAllows(tc)
            a = ArduinoConnection('/offline', tc.ExperimentFile);
            a.State = 1; % IDLE: updates allowed
            a.SetParamValue('ITI', 20);
            tc.verifyEqual(a.GetParamValue('ITI'), 20)
            tc.verifyEmpty(a.ParamUpdateQueue)
        end

        function setQueuesWhenStateForbids(tc)
            a = ArduinoConnection('/offline', tc.ExperimentFile);
            a.State = 2; % RUN: updates not allowed
            a.SetParamValue('ITI', 20);
            tc.verifyEqual(a.GetParamValue('ITI'), 10)
            % loading the file already queued every param, so check ITI's row only
            tc.verifyEqual(a.ParamUpdateQueue(a.ParamUpdateQueue(:, 1) == 1, 2), 20)
            a.State = 1;
            a.UpdateParams_Execute();
            tc.verifyEqual(a.GetParamValue('ITI'), 20)
        end

        function mbiHeadlessCreatesNoWindowsAndHandlesTrials(tc)
            m = MouseBehaviorInterface('GUI', false, 'Port', '/offline', 'ExperimentFile', tc.ExperimentFile);
            tc.verifyEmpty(findall(groot, 'Type', 'figure'))
            m.Arduino.State = 1;
            m.Arduino.SetParamValue('RewardSize', 7);
            tc.verifyEqual(m.GetParam('RewardSize'), 7)
            m.Arduino.TrialsCompleted = 1; % fires OnTrialRegistered; must not touch missing Monitor
        end

        function optoHeadlessCreatesNoWindows(tc)
            o = OptogeneticsController('GUI', false, 'Port', '/offline', 'ExperimentFile', tc.ExperimentFile);
            tc.verifyEmpty(findall(groot, 'Type', 'figure'))
            tc.verifyEqual(o.Arduino.GetParamValue('ITI'), 10)
            tc.verifyEqual(o.Arduino.OptogeneticsController, o)
            o.Arduino.TrialsCompleted = 1;
        end

        function headlessRequiresPort(tc)
            tc.verifyError(@() MouseBehaviorInterface('GUI', false), 'MouseBehaviorInterface:PortRequired')
            tc.verifyError(@() OptogeneticsController('GUI', false), 'OptogeneticsController:PortRequired')
        end
    end
end
