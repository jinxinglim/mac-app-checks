on run argv
	set procName to item 1 of argv
	tell application "System Events"
		set frontmost of (first process whose name is procName) to true
	end tell
end run
