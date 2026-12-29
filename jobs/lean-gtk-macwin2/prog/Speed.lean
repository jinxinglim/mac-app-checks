/-! The factoring function of the tutorial, timed. It needs no library. -/
def factorsFrom (n d : Nat) (h : 2 ≤ d) : List Nat :=
  if small : n < d * d then [n]
  else if n % d = 0 then d :: factorsFrom (n / d) d h
  else factorsFrom n (d + 1) (by omega)
termination_by (n, n - d)
decreasing_by
  all_goals
    have : 2 * d ≤ d * d := Nat.mul_le_mul_right d h
  · exact Prod.Lex.left _ _ (Nat.div_lt_self (by omega) h)
  · exact Prod.Lex.right _ (by omega)

def main (args : List String) : IO Unit := do
  let n := (args.head?.bind (·.toNat?)).getD 99999999999999997
  let t ← IO.monoMsNow
  IO.println s!"{factorsFrom n 2 (Nat.le_refl 2)}"
  IO.println s!"{(← IO.monoMsNow) - t} ms"
