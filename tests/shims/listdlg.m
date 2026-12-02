function [selection, ok] = listdlg(varargin)
% TEST SHIM: never block on a modal dialog; behave like the user pressed 'Offline'.
selection = []; ok = 0;
end
