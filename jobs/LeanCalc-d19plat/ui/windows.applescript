on listParts(theItem, indentText)
	set report to ""
	tell application "System Events"
		try
			repeat with oneText in (value of every static text of theItem)
				try
					set report to report & linefeed & indentText & "text: " & ((contents of oneText) as text)
				end try
			end repeat
		end try
		try
			repeat with oneButton in (name of every button of theItem)
				try
					set report to report & linefeed & indentText & "button: " & ((contents of oneButton) as text)
				end try
			end repeat
		end try
		try
			repeat with oneField in (value of every text field of theItem)
				try
					set report to report & linefeed & indentText & "field: " & ((contents of oneField) as text)
				end try
			end repeat
		end try
		try
			repeat with oneText in (value of every static text of scroll area 1 of theItem)
				try
					set report to report & linefeed & indentText & "text in scroll area: " & ((contents of oneText) as text)
				end try
			end repeat
		end try
		try
			repeat with oneText in (value of every text area of scroll area 1 of theItem)
				try
					set report to report & linefeed & indentText & "text area: " & ((contents of oneText) as text)
				end try
			end repeat
		end try
	end tell
	return report
end listParts

on run argv
	set procName to item 1 of argv
	set report to ""
	tell application "System Events"
		if not (exists (first process whose name is procName)) then return "process not running"
		set windowCount to count of windows of (first process whose name is procName)
	end tell
	set report to "windows: " & windowCount
	repeat with i from 1 to windowCount
		tell application "System Events"
			set oneWindow to window i of (first process whose name is procName)
			set lineText to "  [" & i & "]"
			try
				set lineText to lineText & " name=" & (name of oneWindow)
			end try
			try
				set lineText to lineText & " kind=" & (subrole of oneWindow)
			end try
			try
				set thePlace to position of oneWindow
				set theExtent to size of oneWindow
				set lineText to lineText & " at " & (item 1 of thePlace) & "," & (item 2 of thePlace) & " size " & (item 1 of theExtent) & "x" & (item 2 of theExtent)
			end try
		end tell
		set report to report & linefeed & lineText & my listParts(oneWindow, "      ")
		tell application "System Events"
			set sheetCount to 0
			try
				set sheetCount to count of sheets of oneWindow
			end try
		end tell
		repeat with j from 1 to sheetCount
			tell application "System Events" to set oneSheet to sheet j of oneWindow
			set report to report & linefeed & "      sheet " & j & ":" & my listParts(oneSheet, "        ")
		end repeat
	end repeat
	return report
end run
