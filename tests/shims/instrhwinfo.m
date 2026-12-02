function info = instrhwinfo(~)
% TEST SHIM: Instrument Control Toolbox absent; pretend no serial ports so QueryPort returns '/offline'.
info = struct('AvailableSerialPorts', {{}});
end
