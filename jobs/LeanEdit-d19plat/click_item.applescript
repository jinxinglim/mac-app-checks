on run argv
	set thePid to (item 1 of argv) as integer
	set wanted to item 2 of argv
	with timeout of 30 seconds
		tell application "System Events"
			set p to first process whose unix id is thePid
			set mb to menu bar 1 of p
			repeat with mbi in (every menu bar item of mb)
				try
					repeat with mi in (every menu item of menu 1 of mbi)
						if (name of mi) is wanted then
							click mi
							return "clicked '" & wanted & "' in menu '" & (name of mbi) & "'"
						end if
					end repeat
				end try
			end repeat
		end tell
	end timeout
	return "menu item '" & wanted & "' not found"
end run
