-- Brings one process (by unix pid) to the front, raises its window whose name contains the given text,
-- and returns the name of its front window.
on run argv
	set pid to (item 1 of argv) as integer
	set part to item 2 of argv
	tell application "System Events"
		set p to first process whose unix id is pid
		set frontmost of p to true
		delay 0.5
		repeat with w in (every window of p)
			try
				if (name of w as text) contains part then
					perform action "AXRaise" of w
					exit repeat
				end if
			end try
		end repeat
		delay 0.5
		try
			return "front window: " & (name of front window of p as text)
		on error
			return "front window: (none)"
		end try
	end tell
end run
