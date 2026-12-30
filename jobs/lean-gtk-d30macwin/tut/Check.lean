import LeanGtk
import Notebook

namespace Check
open LeanGtk Notebook
/-- The same program, with every background task finished at once. -/
def immediate {σ μ ε ρ : Type} (p : Program σ μ ε ρ) : Program σ μ ε ρ :=
  {p with update := fun msg s =>
    let (s, cmds) := p.update msg s
    cmds.foldl (init := (s, [])) fun (s, rest) cmd =>
      match cmd with
      | .task job =>
        let (s, more) := p.update (job.run ()) s
        (s, rest ++ more)
      | cmd => (s, rest ++ [cmd])}
/-- Let the fade of a new row end. One clock step moves an animation by at most 100 ms, and a
row that is still transparent cannot be found. -/
def settle (app : UITest.App) : UITest Unit := do
  for _ in [:5] do app.advance 100000000

def script : UITest ByteArray := do
  let app ← launch (immediate program)
  app.type (.textField "Number") "91"
  app.tap (.button "Add")
  app.expect (.text "7 × 13")
  app.type (.textField "Number") "97"
  app.tap (.button "Add")
  settle app
  app.expect (.text "prime")
  app.tap (.button "Remove 91")
  settle app
  app.expect (.text "97")
  app.snapshot

/-- Without `immediate` the task never finishes, and the timer counts. -/
def waiting : UITest Unit := do
  let app ← launch program
  app.type (.textField "Number") "91"
  app.tap (.button "Add")
  app.expect (.text "working, 0 s")
  app.advance second
  app.expect (.text "working, 1 s")
def test : IO UInt32 := do
  let fonts ← Driver.startupFonts none
  let cfg : UITest.Config := {fonts, width := 420, height := 480}
  match UITest.run cfg script, UITest.run cfg waiting with
  | .ok (png, _), .ok _ =>
    IO.FS.writeBinFile "notebook.png" png
    IO.println "ok"
    return 0
  | .error e, _ | _, .error e =>
    IO.eprintln s!"failed: {e}"
    return 1
example (id : Nat) (m : Model) : ∀ e ∈ (update (.remove id) m).1.entries, e.id ≠ id := by
  simp [update]
end Check

def main : IO UInt32 := Check.test
