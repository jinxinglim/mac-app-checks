import LeanGtk
import Notebook
open LeanGtk

def main : IO UInt32 := do
  let code ← App.run Notebook.program {size := ⟨420,480⟩}
  IO.Process.exit code.toUInt8
