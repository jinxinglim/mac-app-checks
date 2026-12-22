import CODE.Shell.Native.Driver
import CODE.Checker.CurlArgs
import CODE.Checker.Sha256Stream
import Std.Time.DateTime.Timestamp

open Checker

namespace Shell

/-- The program's version. This is the only place it is written: change it here for a release. -/
def version : String := "1.0.0"

/-- What `--version` and `-V` print: the program's name, its version and the version of Lean
whose runtime is built into it. -/
def versionLine : String :=
  "baif-verify-lean " ++ version ++ " (Lean " ++ Lean.versionString ++ ")\n"

/-- Fixed curl flags. The URL and request body go through standard input. -/
def curlFlags : Array String :=
  #["-q", "-sS", "--noproxy", "*", "--max-time", "20", "--max-filesize", "33554432",
    "--proto", "=http,https", "--max-redirs", "0", "--globoff", "-i", "--http1.1",
    -- No braces in string literals under the source scan. The curl variable is %{size_download}.
    "--write-out", "\n%" ++ String.singleton '{' ++ "size_download" ++ String.singleton '}',
    "-H", "Expect:", "--connect-timeout", "12", "--speed-time", "12", "--speed-limit", "1",
    "-H", "Accept-Encoding: identity", "-H", "Content-Type: application/json", "-K", "-"]

def unsetVars : Array (String × Option String) :=
  #["CURL_CA_BUNDLE", "SSL_CERT_FILE", "SSL_CERT_DIR", "CURL_SSL_BACKEND", "SSLKEYLOGFILE",
    "OPENSSL_CONF", "OPENSSL_MODULES", "OPENSSL_ENGINES",
    "http_proxy", "HTTP_PROXY", "https_proxy", "HTTPS_PROXY", "all_proxy", "ALL_PROXY",
    "no_proxy", "NO_PROXY", "CURL_HOME", "XDG_CONFIG_HOME", "HOME", "NETRC"].map fun n => (n, none)

/-- Bytes as a path, when they are UTF-8 text. -/
def pathOf (path : List UInt8) : Option String :=
  String.fromUTF8? (ByteArray.mk path.toArray)

/-- Connect the command loop to the system clock, local files, curl and output streams. -/
def main (args : List String) : IO UInt32 := do
  /- `--version` or `-V` as the only argument: print the version line and exit 0 before the
  checker runs. Any other arguments go to the checker unchanged; it has neither option. -/
  if args == ["--version"] || args == ["-V"] then
    let out ← IO.getStdout
    out.putStr versionLine
    out.flush
    return 0

  /- The moment now, in microseconds since 1970 (UTC), truncated. -/
  let nowMicros : IO Nat := do
    let t ← Std.Time.Timestamp.now
    return (t.toNanosecondsSinceUnixEpoch.val / 1000).toNat

  /- The bytes of a file, or `failed` for any error. -/
  let readFileEvent (path : List UInt8) : IO FileRead := do
    match pathOf path with
    | none => return .failed
    | some p =>
      try
        return .bytes (← IO.FS.readBinFile p)
      catch _ =>
        return .failed

  /- The SHA-256 of a file read in chunks of 65,536 bytes, or `failed` for any error. -/
  let hashFileEvent (path : List UInt8) : IO DigestRead := do
    match pathOf path with
    | none => return .failed
    | some p =>
      try
        let h ← IO.FS.Handle.mk p .read
        let mut s := Sha256Stream.init
        repeat
          let chunk ← h.read 65536
          if chunk.isEmpty then break
          s := s.update chunk
        return .digest s.final
      catch _ =>
        return .failed

  /- The child's standard output, up to `limit` bytes; `none` past it. Every read that is not the
  end adds at least one byte, so `limit + 2` reads are enough whatever size each read returns. -/
  let readCapped (h : IO.FS.Handle) (limit : Nat) : IO (Option ByteArray) := do
    let mut acc := ByteArray.empty
    for _ in [0:limit + 2] do
      let chunk ← h.read 65536
      if chunk.isEmpty then return some acc
      acc := acc ++ chunk
      if acc.size > limit then return none
    return none

  /- Write the config text to curl's standard input; the handle is dropped (and so closed) when
  this returns. -/
  let sendConfig (stdin : IO.FS.Handle) (text : List UInt8) : IO Unit := do
    stdin.write (ByteArray.mk text.toArray)
    stdin.flush

  /- One POST through curl: its exit code and output made into a reply, or `failed`. -/
  let request (url : List UInt8) (q : Question) : IO HttpReply := do
    let body := requestBody q
    if !CurlArgs.carriable url body then return .failed  -- refused before curl runs
    try
      let child ← IO.Process.spawn {
        cmd := "curl", args := curlFlags, stdin := .piped, stdout := .piped, stderr := .null,
        env := unsetVars }
      let (stdin, child) ← child.takeStdin
      sendConfig stdin (CurlArgs.config url body)
      match ← readCapped child.stdout (CurlArgs.readLimit + 9) with
      | some out =>
        let code ← child.wait
        return CurlArgs.liveReply code.toNat out
      | none =>
        child.kill
        let _ ← child.wait
        return .failed
    catch _ =>
      return .failed

  let write (stdout stderr : List UInt8) : IO Unit := do
    let out ← IO.getStdout
    out.write (ByteArray.mk stdout.toArray)
    out.flush
    let err ← IO.getStderr
    err.write (ByteArray.mk stderr.toArray)
    err.flush

  drive { now := nowMicros, readFile := readFileEvent, hashFile := hashFileEvent,
          request, write } args

end Shell
