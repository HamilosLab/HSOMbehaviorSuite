function d = LastDir(newPath)
% LastDir  Folder last used in an MBI save/load dialog, remembered across sessions.
%   LastDir()      folder to open the next dialog in (pwd if none or it no longer exists)
%   LastDir(path)  remember path (a cancelled dialog returns 0, which is ignored)
	if nargin
		if ischar(newPath), setpref('HSOMbehaviorSuite', 'LastDir', newPath); end
		return
	end
	d = getpref('HSOMbehaviorSuite', 'LastDir', pwd);
	if ~isfolder(d), d = pwd; end
end
