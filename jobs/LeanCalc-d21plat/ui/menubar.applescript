on run argv
	tell application "System Events"
		tell (first process whose name is "LeanCalc")
			set barNames to name of every menu bar item of menu bar 1
		end tell
	end tell
	set oldDelims to AppleScript's text item delimiters
	set AppleScript's text item delimiters to ","
	set joined to barNames as text
	set AppleScript's text item delimiters to oldDelims
	return ((count of barNames) as text) & " items: " & joined
end run
