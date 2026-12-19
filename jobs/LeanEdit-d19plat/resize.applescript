on run argv
	set thePid to (item 1 of argv) as integer
	set part to item 2 of argv
	set w to (item 3 of argv) as integer
	set h to (item 4 of argv) as integer
	with timeout of 20 seconds
		tell application "System Events"
			set p to first process whose unix id is thePid
			repeat with win in (every window of p)
				if (name of win) contains part then
					set position of win to {0, 25}
					set size of win to {w, h}
					delay 1
					set pp to position of win
					set ss to size of win
					return "window '" & (name of win) & "' pos=" & (item 1 of pp) & "," & (item 2 of pp) & " size=" & (item 1 of ss) & "x" & (item 2 of ss)
				end if
			end repeat
		end tell
	end timeout
	return "no window containing '" & part & "'"
end run
