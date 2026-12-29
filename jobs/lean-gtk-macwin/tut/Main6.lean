import LeanGtk
import Notebook
open LeanGtk

def main : IO UInt32 := App.run Notebook.program {size := ⟨420,480⟩}
