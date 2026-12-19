on run argv
	set thePid to (item 1 of argv) as integer
	set label to item 2 of argv
	with timeout of 20 seconds
	tell application "System Events"
		set p to first process whose unix id is thePid
		repeat with w in (every window of p)
			try
				repeat with s in (every sheet of w)
					repeat with b in (every button of s)
						if (name of b) is label then
							click b
							return "clicked '" & label & "' in a sheet of '" & (name of w) & "'"
						end if
					end repeat
				end repeat
			end try
			try
				repeat with b in (every button of w)
					if (name of b) is label then
						click b
						return "clicked '" & label & "' in window '" & (name of w) & "'"
					end if
				end repeat
			end try
		end repeat
	end tell
	end timeout
	return "button '" & label & "' not found"
end run
