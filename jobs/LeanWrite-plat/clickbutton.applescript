-- Clicks the first button with the given name in a window or sheet of one process (by unix pid).
on run argv
	set pid to (item 1 of argv) as integer
	set bname to item 2 of argv
	tell application "System Events"
		set p to first process whose unix id is pid
		repeat with w in (every window of p)
			try
				repeat with s in (every sheet of w)
					if exists button bname of s then
						click button bname of s
						return "clicked " & bname & " (sheet)"
					end if
				end repeat
			end try
			try
				if exists button bname of w then
					click button bname of w
					return "clicked " & bname
				end if
			end try
		end repeat
	end tell
	return "no button named " & bname
end run
