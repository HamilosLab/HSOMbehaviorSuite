function [filename, pathname] = uigetfile(varargin)
% TEST SHIM: return the experiment fixture named in setappdata(0,'MBI_TestFile'), else behave as Cancel.
setappdata(0, 'MBI_LastDialogArg', varargin{1});   % where the dialog was asked to open
f = getappdata(0, 'MBI_TestFile');
if isempty(f)
	filename = 0; pathname = 0;
else
	[pathname, n, e] = fileparts(f);
	filename = [n e]; pathname = [pathname filesep];
end
end
