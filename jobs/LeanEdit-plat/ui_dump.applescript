on t(x)
	if x is missing value then return "?"
	try
		return x as text
	on error
		return "?"
	end try
end t
on run argv
	set thePid to (item 1 of argv) as integer
	set out to ""
	with timeout of 20 seconds
	tell application "System Events"
		set p to first process whose unix id is thePid
		set out to out & "frontmost=" & my t(frontmost of p) & linefeed
		repeat with w in (every window of p)
			set out to out & "window '" & my t(name of w) & "'"
			try
				set pp to position of w
				set ss to size of w
				set out to out & " pos=" & my t(item 1 of pp) & "," & my t(item 2 of pp) & " size=" & my t(item 1 of ss) & "x" & my t(item 2 of ss)
			end try
			try
				set out to out & " subrole=" & my t(subrole of w)
			end try
			set out to out & linefeed
			try
				repeat with x in (every static text of w)
					set out to out & "   text: " & my t(value of x) & linefeed
				end repeat
			end try
			try
				repeat with b in (every button of w)
					set out to out & "   button: " & my t(name of b) & linefeed
				end repeat
			end try
			try
				repeat with s in (every sheet of w)
					set out to out & "   sheet" & linefeed
					repeat with x in (every static text of s)
						set out to out & "     text: " & my t(value of x) & linefeed
					end repeat
					repeat with b in (every button of s)
						set out to out & "     button: " & my t(name of b) & linefeed
					end repeat
				end repeat
			end try
		end repeat
	end tell
	end timeout
	return out
end run
