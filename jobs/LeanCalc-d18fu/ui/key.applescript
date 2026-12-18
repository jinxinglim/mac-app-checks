on run argv
	set keyText to item 1 of argv
	set modText to ""
	if (count of argv) > 1 then set modText to item 2 of argv
	set isCode to (keyText starts with "#")
	if isCode then set keyNumber to (text 2 thru -1 of keyText) as integer
	tell application "System Events"
		set modList to {}
		if modText contains "cmd" then set end of modList to command down
		if modText contains "shift" then set end of modList to shift down
		if modText contains "ctrl" then set end of modList to control down
		if modText contains "opt" then set end of modList to option down
		if isCode then
			if (count of modList) is 0 then
				key code keyNumber
			else
				key code keyNumber using modList
			end if
		else
			if (count of modList) is 0 then
				keystroke keyText
			else
				keystroke keyText using modList
			end if
		end if
	end tell
end run
