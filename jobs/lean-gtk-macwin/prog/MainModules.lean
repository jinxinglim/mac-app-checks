import LeanGtk
import LeanGtk.Driver.Mac
import Notebook
open LeanGtk

def main : IO UInt32 := do
  let fonts ← Driver.startupFonts none
  let stats ← Driver.Mac.run Notebook.program
    {backend := {fonts}, size := ⟨420,480⟩}
  return stats.code
