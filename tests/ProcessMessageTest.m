classdef ProcessMessageTest < matlab.unittest.TestCase
    % Parsing of lines the Arduino sends, tested offline through ArduinoConnection.ProcessMessage.

    properties
        A
    end

    methods (TestClassSetup)
        function addPaths(tc)
            here = fileparts(mfilename('fullpath'));
            tc.applyFixture(matlab.unittest.fixtures.PathFixture(fullfile(here, '..')));
            tc.applyFixture(matlab.unittest.fixtures.PathFixture(fullfile(here, 'stubs')));
        end
    end

    methods (TestMethodSetup)
        function makeConnection(tc)
            tc.A = ArduinoConnection('/offline');
        end
    end

    methods (Test)
        function stateAndStateName(tc)
            tc.A.ProcessMessage('@ 0 IDLE 1');
            tc.A.ProcessMessage('@ 1 RUN 0');
            tc.verifyEqual(tc.A.StateNames, {'IDLE', 'RUN'})
            tc.verifyEqual(tc.A.StateCanUpdateParams, [true false])
            tc.A.ProcessMessage('$ 1');
            tc.verifyEqual(tc.A.State, 2)
        end

        function paramRegistration(tc)
            tc.A.ProcessMessage('# 0 INTERVAL_MIN 1250');
            tc.A.ProcessMessage('# 1 GAIN 0.5');
            tc.verifyEqual(tc.A.ParamNames, {'INTERVAL_MIN', 'GAIN'})
            tc.verifyEqual(tc.A.ParamValues, [1250 0.5])
        end

        function eventsBufferThenMoveOnResult(tc)
            tc.A.ProcessMessage('+ 0 TRIAL_START');
            tc.A.ProcessMessage('* 0 HIT');
            tc.A.ProcessMessage('& 0 100');
            tc.A.ProcessMessage('& 0 250');
            tc.verifyEqual(tc.A.EventMarkersBuffer, [1 100; 1 250])
            tc.verifyEmpty(tc.A.EventMarkers)
            tc.A.ProcessMessage('` 0');
            tc.verifyEqual(tc.A.EventMarkers, [1 100; 1 250])
            tc.verifyEmpty(tc.A.EventMarkersBuffer)
            tc.verifyEqual(tc.A.EventMarkersUntrimmed, [1 100; 1 250])
            tc.verifyEqual(tc.A.TrialsCompleted, 1)
            tc.verifyEqual(tc.A.Trials(1).Code, 1)
            tc.verifyEqual(tc.A.Trials(1).CodeName, 'HIT')
        end

        function resultCodeIsOneBased(tc)
            tc.A.ProcessMessage('* 0 HIT');
            tc.A.ProcessMessage('* 1 MISS');
            tc.A.ProcessMessage('` 1');
            tc.verifyEqual(tc.A.Trials(1).CodeName, 'MISS')
        end
    end
end
