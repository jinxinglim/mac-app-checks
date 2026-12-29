import LeanGtk
import LeanGtk.Driver.Mac
open LeanGtk

/-! A board with one control of each kind. Every message that reaches the program is written to a file, one line each. -/

structure Model where
  line : String := ""
  note : String := ""
  secret : String := ""
  volume : Rat := 20
  big : Bool := false
  dark : Bool := false
  drops : Nat := 0
  presses : Nat := 0
  last : String := "nothing yet"

inductive Msg where
  | line (s : String)
  | note (s : String)
  | secret (s : String)
  | volume (v : Rat)
  | big (on : Bool)
  | heardBig (on : Bool)
  | press
  | key (e : KeyEvent)
  | ask (mode : DialogMode) (act : UserActivation)
  | plain (what : String)
  | ended (c : Mac.Panels.Completion)
  | dropped (d : DroppedFiles)
  | copy (act : UserActivation)
  | paste
  | pasted (s : String)
  | look (a : Appearance)
  | opened (path : String)
  | about

def isMac : Bool := System.Platform.isOSX

/-- The platform's chord: Command on a Mac, Control elsewhere. -/
def chord (c : Char) (shift : Bool := false) : Option Shortcut.Chord :=
  some {key := .character c, shift, control := !isMac, «meta» := isMac}

def commands (m : Model) : MenuCommands.Table Msg :=
  MenuCommands.build m [
    {group := "File", key := "open", title := "Open…", message := .plain "open without token",
      shortcut := chord 'o', activated := some (.ask .openFile)},
    {group := "File", key := "save", title := "Save as…", message := .plain "save without token",
      shortcut := chord 's', activated := some (.ask .saveFile)},
    {group := "File", key := "folder", title := "Choose folder…", message := .plain "folder without token",
      shortcut := chord 'd', activated := some (.ask .directory)},
    {group := "Edit", key := "copyline", title := "Copy the line", message := .plain "copy without token",
      shortcut := chord 'c' true, activated := some .copy},
    {group := "Edit", key := "pasteline", title := "Read the clipboard", message := .paste, shortcut := chord 'v' true},
    {group := "Edit", key := "off", title := "Not available", message := .plain "chosen though disabled",
      enabled := fun _ => false},
    {group := "View", key := "big", title := "Full screen on or off", message := .big (!m.big),
      shortcut := chord 'b'}]

def say (m : Model) (s : String) (more : List (Cmd Msg String) := []) : Model × List (Cmd Msg String) :=
  ({m with last := s}, .app s :: more)

def update : Msg → Model → Model × List (Cmd Msg String)
  | .line s, m => say {m with line := s} s!"line {repr s}"
  | .note s, m => say {m with note := s} s!"note {repr s}"
  | .secret s, m => say {m with secret := s} s!"secret {repr s}"
  | .volume v, m => say {m with volume := v} s!"volume {v}"
  | .big on, m => say {m with big := on} s!"wants full screen {on}"
  | .heardBig on, m => say {m with big := on} s!"is in full screen {on}"
  | .press, m => say {m with presses := m.presses + 1} s!"button {m.presses + 1}"
  | .key e, m => match e.logical with
    | .function n => if e.down then say m s!"key F{n} repeat={e.repeat}" else (m, [])
    | _ => (m, [])
  | .ask mode act, m =>
    let types := match mode with | .openFile => ["txt", "png"] | .saveFile => ["txt"] | .directory => []
    say m s!"asks for a dialog" [.openDialog act {id := 1, mode, title := "Board", types}]
  | .plain what, m => say m what
  | .ended (.selected g), m => say m s!"dialog chose {repr g.path}"
  | .ended (.cancelled _), m => say m "dialog cancelled"
  | .ended (.failed _), m => say m "dialog failed"
  | .dropped d, m =>
    say {m with drops := m.drops + 1} s!"dropped {repr (d.files.map (·.path)).toList}"
  | .copy act, m => say m s!"copies {repr m.line}" [.clipboardWrite act m.line]
  | .paste, m => say m "asks for the clipboard" [.clipboardRead .pasted]
  | .pasted s, m => say m s!"clipboard has {repr s}"
  | .look a, m =>
    say {m with dark := a.dark} s!"look dark={a.dark} contrast={a.highContrast} still={a.reduceMotion} text={a.textScale}"
  | .opened p, m => say m s!"opened {repr p}"
  | .about, m => say m "about"

/-- A label column and a column with the rest of the width. -/
def rows : Grid where
  columns := #[.auto, .fraction 1]
  rows := #[.auto, .auto, .auto]
  cells := #[⟨0,0,1,1⟩, ⟨1,0,1,1⟩, ⟨0,1,1,1⟩, ⟨1,1,1,1⟩, ⟨0,2,1,1⟩, ⟨1,2,1,1⟩]
  columnGap := 12
  rowGap := 8
  valid := by decide
  apart := by decide

def view (m : Model) : View Msg :=
  (VStack (alignment := .leading) (spacing := 12) do
    Text "Board" |>.font .title
    View.Grid (grid := some rows) do
      (Text "Line").frame (alignment := {horizontal := .leading})
      TextField.singleLine "Line" ⟨m.line, .line⟩
      (Text "Note").frame (alignment := {horizontal := .leading})
      TextField "Note" ⟨m.note, .note⟩
      (Text "Secret").frame (alignment := {horizontal := .leading})
      SecureField "Secret" ⟨m.secret, .secret⟩
    HStack (spacing := 12) do
      Text "Volume"
      Slider "Volume" ⟨m.volume, .volume⟩ 0 100 5 180
      Text s!"{m.volume}"
      Button "Press" Msg.press
    (Text s!"Drop files here ({m.drops})").frame (width := some 380) (height := some 70)
      |>.background .surface |>.onFileDrop .dropped
    Text m.last |>.font .caption |>.foreground .secondary)
  |>.padding 20
  |>.frame (maxWidth := .infinity) (maxHeight := .infinity)
    (alignment := {horizontal := .leading, vertical := .top})
  |>.background .canvas
  |>.theme (if m.dark then .dark else .light)

def program : Program Model Msg String Unit where
  init := ({}, [.app "start"])
  update := update
  scene m := {Window "Board" (view m) with options := {fullScreen := m.big, minimum := some ⟨300,260⟩}}
  subscriptions m := [.appearance .look, .fullScreen .heardBig, .rawKeys .key, (commands m).subscription]

/-- Append a line to the file named by BOARD_LOG, or board.log beside the program. -/
def record (s : String) : IO Unit := do
  let beside := ((← IO.appPath).parent.getD ".") / "board.log"
  let path : System.FilePath := match ← IO.getEnv "BOARD_LOG" with
    | some p => ⟨p⟩
    | none => beside
  IO.FS.withFile path .append fun h => h.putStrLn s

def main : IO UInt32 := do
  let fonts ← Driver.startupFonts none
  try
    let stats ← Driver.Mac.run program {backend := {fonts}, size := ⟨440,420⟩}
      (fun s => do record s; return none)
      (services := {
        menu := some commands, appearance := true, accessibility := true, pasteboard := true
        panel := some .ended, about := some .about, opened := some fun g => .opened g.path})
    record s!"end code={stats.code} frames={stats.frames} refused={stats.refused} merged={stats.merged} refusal={repr stats.refusal}"
    return stats.code
  catch e =>
    record s!"error {e}"
    return 1
