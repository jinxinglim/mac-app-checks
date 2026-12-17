#!/usr/bin/env bash
# AgentGuard from source on macOS: clone main, install uv with Homebrew, build the
# Lean worker with scripts/check_proofs.sh (elan), uv sync --locked, then run the
# command checks in suite.sh (helper files beside this script). No token is used:
# the gateway checks use the repository's own echo test server.
JOBDIR="${JOBDIR:-$(cd "$(dirname "$0")" && pwd)}"
OUT="${OUT:-$JOBDIR/out}"
mkdir -p "$OUT"
START=$(date +%s)
W="$(mktemp -d /tmp/agentguard-check.XXXXXX)"
R="$W/agent-guard"
S="$W/scratch"
mkdir -p "$S"

echo "=== setup system"
sw_vers; uname -m; date -u; echo "bash $BASH_VERSION"

echo "=== setup git clone (main)"
git clone --depth 1 --branch main https://github.com/Beneficial-AI-Foundation/agent-guard "$R"; echo "exit=$?"
git -C "$R" log -1 --format='%H %cd %s'

echo "=== setup uv with Homebrew"
if ! command -v brew >/dev/null 2>&1; then
  for b in /opt/homebrew/bin/brew /usr/local/bin/brew; do
    [ -x "$b" ] && eval "$("$b" shellenv)" && break
  done
fi
command -v brew; brew --version | head -1
if brew list uv >/dev/null 2>&1; then echo "uv already installed with Homebrew"; else brew install uv; echo "exit=$?"; fi
uv --version; echo "exit=$?"

echo "=== setup elan (Lean)"
export PATH="$HOME/.elan/bin:$PATH"
if ! command -v lake >/dev/null 2>&1; then
  brew install elan-init; echo "brew install elan-init exit=$?"
fi
if ! command -v lake >/dev/null 2>&1; then
  curl -sSfL https://raw.githubusercontent.com/leanprover/elan/master/elan-init.sh -o "$W/elan-init.sh"
  sh "$W/elan-init.sh" -y --default-toolchain none; echo "elan-init.sh exit=$?"
  export PATH="$HOME/.elan/bin:$PATH"
fi
command -v lake; command -v elan
(cd "$R/lean" && lake --version); echo "exit=$?"

echo "=== setup scripts/check_proofs.sh"
T0=$(date +%s)
(cd "$R" && bash scripts/check_proofs.sh) > "$OUT/check_proofs.log" 2>&1; echo "exit=$? ($(( $(date +%s) - T0 )) s)"
tail -20 "$OUT/check_proofs.log"
ls -la "$R/lean/.lake/build/bin/guard-worker"

echo "=== setup uv sync --locked"
(cd "$R" && uv sync --locked) > "$OUT/uv_sync.log" 2>&1; echo "exit=$?"
tail -5 "$OUT/uv_sync.log"

echo "=== setup checks begin"
bash "$JOBDIR/suite.sh" MAC "$R" "$S" "$JOBDIR/agent_run.py" > "$OUT/suite.txt" 2>&1; echo "suite exit=$?"
cat "$OUT/suite.txt"

echo "=== setup collect files"
mkdir -p "$OUT/files"
cp -R "$S/gw" "$OUT/files/gw" 2>/dev/null
for c in vscode cursor claude-code; do cp -R "$S/ws-$c" "$OUT/files/ws-$c" 2>/dev/null; done
ls -R "$OUT/files" | head -40
echo "=== setup elapsed $(( $(date +%s) - START )) s"
