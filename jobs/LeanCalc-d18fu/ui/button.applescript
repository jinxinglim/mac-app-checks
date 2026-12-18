on run argv
	set buttonName to item 1 of argv
	tell application "System Events"
		tell (first process whose name is "LeanCalc")
			set windowCount to count of windows
			repeat with i from 1 to windowCount
				if exists (button buttonName of window i) then
					click button buttonName of window i
					return "pressed " & buttonName & " in window " & i
				end if
				repeat with j from 1 to (count of sheets of window i)
					if exists (button buttonName of sheet j of window i) then
						click button buttonName of sheet j of window i
						return "pressed " & buttonName & " in a sheet of window " & i
					end if
				end repeat
			end repeat
		end tell
	end tell
	return "no button " & buttonName
end run
