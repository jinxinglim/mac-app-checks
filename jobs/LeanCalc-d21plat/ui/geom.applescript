on run argv
	tell application "System Events"
		tell (first process whose name is "LeanCalc")
			repeat with w in windows
				set wn to ""
				try
					set wn to name of w
				end try
				if wn contains "LeanCalc 0." then
					set p to position of w
					set s to size of w
					return ((item 1 of p) as text) & " " & ((item 2 of p) as text) & " " & ((item 1 of s) as text) & " " & ((item 2 of s) as text)
				end if
			end repeat
		end tell
	end tell
	return "none"
end run
