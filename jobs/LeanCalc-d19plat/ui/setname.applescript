on run argv
	set newName to item 1 of argv
	tell application "System Events"
		tell (first process whose name is "LeanCalc")
			set frontmost to true
			repeat with w in windows
				set wn to ""
				try
					set wn to name of w
				end try
				if wn does not contain "LeanCalc" then
					try
						set value of text field 1 of w to newName
						return "name set in window [" & wn & "]: " & (value of text field 1 of w)
					end try
				end if
				try
					set value of text field 1 of sheet 1 of w to newName
					return "name set in a sheet of [" & wn & "]"
				end try
			end repeat
		end tell
	end tell
	return "no name field found"
end run
