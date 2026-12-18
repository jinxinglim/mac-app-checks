-- Lists the windows, sheets, texts and buttons of one process (by unix pid).
on run argv
	set pid to (item 1 of argv) as integer
	set out to ""
	tell application "System Events"
		set p to first process whose unix id is pid
		set out to out & "process: " & (name of p) & " frontmost=" & (frontmost of p as text) & linefeed
		repeat with w in (every window of p)
			set out to out & "window: " & my txt(name of w) & linefeed
			try
				repeat with s in (every sheet of w)
					set out to out & "  sheet" & linefeed
					try
						repeat with t in (every static text of s)
							set out to out & "    text: " & my txt(value of t) & linefeed
						end repeat
					end try
					try
						repeat with b in (every button of s)
							set out to out & "    button: " & my txt(name of b) & linefeed
						end repeat
					end try
				end repeat
			end try
			try
				repeat with t in (every static text of w)
					set out to out & "  text: " & my txt(value of t) & linefeed
				end repeat
			end try
			try
				repeat with b in (every button of w)
					set out to out & "  button: " & my txt(name of b) & linefeed
				end repeat
			end try
		end repeat
	end tell
	return out
end run

on txt(x)
	try
		if x is missing value then return "(none)"
		return x as text
	on error
		return "(?)"
	end try
end txt
