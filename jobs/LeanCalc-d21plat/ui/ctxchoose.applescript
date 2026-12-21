on run argv
	set entryName to item 1 of argv
	tell application "System Events"
		tell (first process whose name is "LeanCalc")
			try
				repeat with m in (every menu)
					if exists (menu item entryName of m) then
						set n to count of menu items of m
						click menu item entryName of m
						return "clicked " & entryName & " in a menu of " & n & " entries"
					end if
				end repeat
			end try
		end tell
	end tell
	return "not found"
end run
