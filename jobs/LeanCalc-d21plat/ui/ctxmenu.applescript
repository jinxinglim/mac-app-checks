on joinList(theList)
	set oldDelims to AppleScript's text item delimiters
	set AppleScript's text item delimiters to " | "
	set t to theList as text
	set AppleScript's text item delimiters to oldDelims
	return t
end joinList
on run argv
	set report to ""
	tell application "System Events"
		tell (first process whose name is "LeanCalc")
			try
				set ms to every menu
				set report to report & "menus of the process: " & (count of ms)
				repeat with m in ms
					try
						set report to report & linefeed & "  entries: " & my joinList(name of every menu item of m)
					end try
				end repeat
			on error e
				set report to report & "menus of the process: error " & e
			end try
			try
				repeat with w in windows
					repeat with m in (every menu of w)
						try
							set report to report & linefeed & "  menu in a window: " & my joinList(name of every menu item of m)
						end try
					end repeat
				end repeat
			end try
		end tell
	end tell
	return report
end run
