on run argv
	set allText to item 1 of argv
	set charList to characters of allText
	tell application "System Events"
		repeat with oneChar in charList
			keystroke (contents of oneChar)
			delay 0.04
		end repeat
	end tell
end run
