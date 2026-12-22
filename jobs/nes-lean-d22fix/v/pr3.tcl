# The window of LeanNES: menus, the start screen and the keyboard. No emulator logic: window.c runs the
# emulator by the clock and draws its picture into the photo image `screen`. The commands from
# window.c: nes_load, nes_key, nes_release_all, nes_pause, nes_reset, nes_sound, nes_size.
# Set by window.c: ::version, ::resources (this script's folder), ::first_game (a file to open, or "").

set system [tk windowingsystem]
wm withdraw .
wm title . "LeanNES"
wm resizable . 0 0
. configure -background black

set mod [expr {$system eq "aqua" ? "Command" : "Control"}]
set mod_text [expr {$system eq "aqua" ? "Cmd" : "Ctrl"}]

# The largest whole size that fits the screen, at most 3 (View > Size has 4).
set size [expr {max(1, min(3, ([winfo screenheight .] - 140) / 240))}]

image create photo screen -width [expr {256 * $size}] -height [expr {240 * $size}]
canvas .c -width [expr {256 * $size}] -height [expr {240 * $size}] -highlightthickness 0 -borderwidth 0 \
    -background black
.c create image 0 0 -anchor nw -image screen
pack .c

set free_games {
    {"nes15 by Mathew Brenaman (the Fifteen Puzzle, BSD-style licence)"
     "https://github.com/christopherpow/nes-test-roms/tree/95d8f621ae55cee0d09b91519a8989ae0e64753b/nes15-1.0.0"}
    {"Thwaite by Damian Yerrick (missile defence, GNU GPL)" "https://github.com/pinobatch/thwaite-nes/releases"}
    {"Concentration Room by Damian Yerrick (cards, GNU GPL)" "https://github.com/pinobatch/croom-nes/releases"}
}

proc open_link {url} {
    switch $::system {
        aqua { exec /usr/bin/open $url & }
        win32 { exec {*}[auto_execok rundll32] url.dll,FileProtocolHandler $url & }
        default { catch { exec xdg-open $url & } }
    }
}

# The start screen, over the black picture, until a game runs.
proc start_screen {} {
    .c delete start
    # The canvas item is gone, but not the button in it: without this a change of size stops here.
    destroy .c.open
    set w [expr {256 * $::size}]
    set h [expr {240 * $::size}]
    set big [expr {max(14, 9 * $::size)}]
    set small [expr {max(9, 4 * $::size)}]
    set x [expr {$w / 2}]
    set y [expr {$h * 0.16}]
    .c create text $x $y -text "LeanNES" -fill white -font [list Helvetica $big bold] -tags start
    set y [expr {$y + $big * 2}]
    .c create text $x $y -width [expr {$w * 0.85}] -justify center -fill #cccccc -font [list Helvetica $small] \
        -text "A NES emulator written in Lean 4, with proofs about the console it emulates.\nNo game is included: open a game file that you have the right to use." \
        -tags start
    set y [expr {$y + $small * 4}]
    ttk::button .c.open -text "Open a Game File…" -command open_game
    .c create window $x $y -window .c.open -tags start
    set y [expr {$y + $small * 4}]
    .c create text $x $y -fill #cccccc -font [list Helvetica $small] -text "Free games to download, with their source code:" \
        -tags start
    foreach game $::free_games {
        lassign $game words url
        set y [expr {$y + $small * 2.2}]
        set item [.c create text $x $y -fill #8fc8ff -font [list Helvetica $small underline] -text $words \
            -tags [list start link]]
        .c bind $item <ButtonRelease-1> [list open_link $url]
    }
    set y [expr {$y + $small * 3.5}]
    .c create text $x $y -width [expr {$w * 0.9}] -justify center -fill #999999 -font [list Helvetica $small] \
        -text "Keys: arrow keys = control pad, X = A, Z = B, Enter = Start, Tab = Select, P = pause, R = reset" \
        -tags start
    .c bind link <Enter> {.c configure -cursor hand2}
    .c bind link <Leave> {.c configure -cursor {}}
}

proc open_game {} {
    set path [tk_getOpenFile -parent . -title "Open a NES Game" \
        -filetypes {{"NES games" {.nes .NES}} {"All files" *}}]
    if {$path ne ""} { load_game $path }
}

proc load_game {path} {
    if {[catch {
        set f [open $path rb]
        try { set bytes [read $f] } finally { close $f }
        nes_load $bytes
    } message]} {
        tk_messageBox -parent . -icon error -title "LeanNES" -message "This file cannot be played." \
            -detail "[file tail $path]: $message"
        return
    }
    .c delete start
    catch {destroy .c.open}
    .c delete paused
    wm title . "LeanNES – [file rootname [file tail $path]]"
    .menu.game entryconfigure "Pause" -state normal
    .menu.game entryconfigure "Reset" -state normal
}

proc toggle_pause {} {
    set on [nes_pause [expr {![nes_pause]}]]
    .c delete paused
    if {$on} {
        set item [.c create text [expr {128 * $::size}] [expr {120 * $::size}] -text "Paused" -fill white \
            -font [list Helvetica [expr {max(14, 9 * $::size)}] bold] -tags paused]
        lassign [.c bbox $item] x1 y1 x2 y2
        set pad [expr {4 * $::size}]
        .c lower [.c create rectangle [expr {$x1 - 2 * $pad}] [expr {$y1 - $pad}] [expr {$x2 + 2 * $pad}] \
            [expr {$y2 + $pad}] -fill black -outline white -tags paused] $item
    }
    set ::paused_check $on
}

proc set_size {n} {
    set ::size $n
    nes_size $n
    # On the Mac a window that cannot be resized by hand keeps its old size when the new one reaches past
    # the screen, and shows a corner of the picture. So it may be resized while its size changes.
    if {$::system eq "aqua"} { wm resizable . 1 1 }
    .c configure -width [expr {256 * $n}] -height [expr {240 * $n}]
    if {$::system eq "aqua"} { update idletasks; wm resizable . 0 0 }
    if {[llength [.c find withtag start]]} { start_screen }
    if {[llength [.c find withtag paused]]} {
        .c delete paused
        nes_pause 0
        toggle_pause
    }
}

proc about {} {
    tk_messageBox -parent . -title "About LeanNES" -message "LeanNES $::version" -detail \
"A NES emulator written in Lean 4. Proofs about the console it emulates are checked by Lean; the window, \
the keyboard and the sound around it are tested, not proved.

https://github.com/Beneficial-AI-Foundation/nes-lean (MIT licence)

NES is a trademark of Nintendo. LeanNES is not made, sponsored or endorsed by Nintendo. No game is included."
}

proc show_keys {} {
    tk_messageBox -parent . -title "Keys" -message "Keys" -detail \
"Arrow keys: control pad
X: A button
Z: B button
Enter: Start
Tab or right Shift: Select
P: pause or go on
R: reset the console"
}

# Menus.
menu .menu
if {$system eq "aqua"} {
    menu .menu.apple -tearoff 0
    .menu.apple add command -label "About LeanNES" -command about
    .menu add cascade -menu .menu.apple
}
menu .menu.file -tearoff 0
.menu.file add command -label "Open Game…" -accelerator "$mod_text+O" -command open_game
if {$system ne "aqua"} {
    .menu.file add separator
    .menu.file add command -label "Quit" -accelerator "$mod_text+Q" -command exit
}
.menu add cascade -label "File" -menu .menu.file
menu .menu.game -tearoff 0
set paused_check 0
.menu.game add checkbutton -label "Pause" -accelerator "P" -variable paused_check -command toggle_pause -state disabled
.menu.game add command -label "Reset" -accelerator "R" -command nes_reset -state disabled
.menu.game add separator
set sound_check [nes_sound]
.menu.game add checkbutton -label "Sound" -variable sound_check -command {set sound_check [nes_sound $sound_check]}
.menu add cascade -label "Game" -menu .menu.game
menu .menu.view -tearoff 0
foreach n {1 2 3 4} {
    .menu.view add radiobutton -label "Size ${n}×" -variable size_choice -value $n -command [list set_size $n]
}
set size_choice $size
.menu add cascade -label "View" -menu .menu.view
menu .menu.help -tearoff 0
.menu.help add command -label "Keys" -command show_keys
if {$system ne "aqua"} { .menu.help add command -label "About LeanNES" -accelerator "F1" -command about }
.menu add cascade -label "Help" -menu .menu.help
. configure -menu .menu

# Keys, on the window's own tag so that they arrive wherever the focus is inside it. The buttons of the
# pad go to the emulator; `break` keeps Tab from moving the keyboard focus.
bind . <KeyPress> {
    if {[nes_key %K 1]} break
    switch -- %K {
        p - P { if {[nes_pause] || [llength [.c find withtag start]] == 0} toggle_pause }
        r - R { nes_reset }
    }
}
bind . <KeyRelease> { if {[nes_key %K 0]} break }
# Windows reports the release of the right Shift key as the left one; without this, Select stays pressed.
if {$system eq "win32"} { bind . <KeyRelease-Shift_L> { nes_key Shift_R 0; break } }
bind . <FocusOut> { nes_release_all }
bind . <$mod-o> { open_game; break }
bind . <$mod-O> { open_game; break }
if {$system ne "aqua"} {
    bind . <$mod-q> exit
    bind . <F1> about
}

wm protocol . WM_DELETE_WINDOW exit
proc bgerror {message} { puts stderr "LeanNES: $message\n$::errorInfo" }

if {$system eq "aqua"} {
    catch {tk::unsupported::MacWindowStyle appearance . darkaqua}
    proc ::tk::mac::ShowPreferences {} {}
    proc ::tk::mac::ReopenApplication {} { wm deiconify .; raise . }
    proc ::tk::mac::Quit {} { exit }
    # A game file dropped on the app's icon or opened with "Open With".
    proc ::tk::mac::OpenDocument {args} { if {[llength $args]} { load_game [lindex $args 0] } }
} else {
    set icon [file join $::resources icon.png]
    if {[file exists $icon]} { wm iconphoto . -default [image create photo -file $icon] }
}

nes_size $size
start_screen
update idletasks
wm geometry . +[expr {max(0, ([winfo screenwidth .] - 256 * $size) / 2)}]+[expr {max(0, ([winfo screenheight .] - 240 * $size - 60) / 2)}]
wm deiconify .
raise .
focus -force .c
if {$first_game ne ""} { load_game $first_game }
