-- Lists the windows and buttons of a process by name (for system prompts).
on run argv
	set pname to item 1 of argv
	set out to ""
	tell application "System Events"
		if not (exists process pname) then return "no process " & pname
		set p to process pname
		repeat with w in (every window of p)
			set out to out & "window: " & (name of w as text) & linefeed
			try
				repeat with t in (every static text of w)
					set out to out & "  text: " & (value of t as text) & linefeed
				end repeat
			end try
			try
				repeat with b in (every button of w)
					set out to out & "  button: " & (name of b as text) & linefeed
				end repeat
			end try
		end repeat
	end tell
	return out
end run
