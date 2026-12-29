import LeanGtk
import LeanGtk.App.SoundBoard
import LeanGtk.Driver.Mac
import LeanGtk.Driver.MacAudio

/-! The sound board of the library in a macOS window: the root of apps/DemoSound.lean with the two macOS drivers. -/
open LeanGtk LeanGtk.SoundBoard

def main : IO UInt32 := do
  let p ← match program false with
    | .ok p => pure p
    | .error e => throw (.userError (toString e))
  let fonts ← Driver.startupFonts none
  Driver.MacAudio.withSession {applicationName := "Sound board", streamName := "pads", log := IO.eprintln} fun sound => do
    let opened ← IO.mkRef 0
    let stats ← Driver.Mac.run p {backend := {fonts, host.interval := interval}, size} fun | .audio r => do
      if let .start id .. := r then opened.set (id+1)
      return (← sound.handle r).map (r.id,·)
    IO.println s!"end code={stats.code} frames={stats.frames} refused={stats.refused} streams={← opened.get}"
    for id in [:← opened.get] do
      if let some s ← sound.handle (.query id) then
        IO.println s!"stream {id} accepted={s.accepted} delivered={s.delivered} queued={s.queued} dropped={s.dropped} underruns={s.underruns} failure={s.failure?}"
    return stats.code
