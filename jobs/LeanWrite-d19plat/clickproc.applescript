-- Clicks the first button with the given name in a window of a process given by name.
on run argv
	set pname to item 1 of argv
	set bname to item 2 of argv
	tell application "System Events"
		if not (exists process pname) then return "no process " & pname
		repeat with w in (every window of process pname)
			try
				if exists button bname of w then
					click button bname of w
					return "clicked " & bname
				end if
			end try
		end repeat
	end tell
	return "no button named " & bname
end run
