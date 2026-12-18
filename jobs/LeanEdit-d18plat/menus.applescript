on run argv
	set thePid to (item 1 of argv) as integer
	set out to ""
	with timeout of 50 seconds
		tell application "System Events"
			set p to first process whose unix id is thePid
			set mb to menu bar 1 of p
			set n to count of menu bar items of mb
			repeat with i from 1 to n
				set mbi to menu bar item i of mb
				set out to out & "menu " & i & " '" & (name of mbi as text) & "'" & linefeed
				try
					set theItems to every menu item of menu 1 of mbi
					repeat with mi in theItems
						try
							set nm to name of mi
							if nm is missing value then set nm to "-"
							set out to out & "   item '" & (nm as text) & "' enabled=" & ((enabled of mi) as text) & linefeed
						end try
					end repeat
				end try
			end repeat
		end tell
	end timeout
	return out
end run
