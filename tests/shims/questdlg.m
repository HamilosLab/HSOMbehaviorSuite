function answer = questdlg(~, ~, varargin)
% TEST SHIM: auto-answer with the default button (last arg) so callbacks never block.
answer = varargin{end};
end
