on run argv
	set report to ""
	tell application "System Events"
		tell (first process whose name is "LeanCalc")
			set barNames to name of every menu bar item of menu bar 1
			repeat with i from 1 to count of barNames
				set report to report & "[" & i & "] " & (item i of barNames) & linefeed
				try
					set entryNames to name of every menu item of menu 1 of menu bar item i of menu bar 1
					repeat with oneName in entryNames
						try
							set report to report & "      " & (contents of oneName) & linefeed
						end try
					end repeat
				end try
			end repeat
		end tell
	end tell
	return report
end run
