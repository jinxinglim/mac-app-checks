on run argv
	set menuName to item 1 of argv
	set entryName to item 2 of argv
	set otherName to entryName
	if entryName ends with "..." then set otherName to (text 1 thru -4 of entryName) & (character id 8230)
	tell application "System Events"
		tell (first process whose name is "LeanCalc")
			set frontmost to true
			delay 0.4
			set theMenu to menu 1 of menu bar item menuName of menu bar 1
			if exists (menu item entryName of theMenu) then
				click menu item entryName of theMenu
			else
				click menu item otherName of theMenu
			end if
		end tell
	end tell
end run
