-- Clicks a menu item of one process (by unix pid): menu bar item name, then menu item name.
on run argv
	set pid to (item 1 of argv) as integer
	set barName to item 2 of argv
	set itemName to item 3 of argv
	tell application "System Events"
		set p to first process whose unix id is pid
		set frontmost of p to true
		delay 0.5
		try
			click menu item itemName of menu 1 of menu bar item barName of menu bar 1 of p
			return "clicked " & barName & " > " & itemName
		on error e
			return "menu click failed: " & e
		end try
	end tell
end run
