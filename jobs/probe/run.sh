echo "session: $(launchctl managername)"; whoami
screencapture -x "$OUT/screen.png"; ls -l "$OUT/screen.png"
cat > /tmp/c.applescript <<'A'
tell application "System Events" to get name of every process whose visible is true
A
osascript /tmp/c.applescript; echo "osascript exit $?"
open -a TextEdit; sleep 5
osascript -e 'tell application "System Events" to keystroke "hello"'; echo "keystroke exit $?"
osascript -e 'tell application "System Events" to tell process "TextEdit" to get name of every window'; echo "windows exit $?"
screencapture -x "$OUT/screen2.png"
which python3 swift brew; python3 -c 'import Quartz; print("Quartz ok")'
csrutil status; spctl --status
