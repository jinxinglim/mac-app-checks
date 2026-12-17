#!/usr/bin/env bash
# Command checks for AgentGuard, shared by the macOS and Linux runs.
# usage: bash suite.sh PLATFORM(MAC|LIN) APP_DIR SCRATCH_DIR DRIVER_PY
# APP_DIR is a checkout with .venv (uv sync --locked) and a built Lean worker
# (or AGENTGUARD_WORKER set). Every agentguard command runs with HOME in SCRATCH_DIR.
P="$1"; APP="$2"; S="$3"; DRIVER="$4"
case "$P" in
  MAC) I_TRY=MAC-1; I_CHECK=MAC-2; I_REPORT=MAC-3; I_CONNECT=MAC-4; I_TIMEOUT=MAC-5 ;;
  *)   I_TRY=LIN-4; I_CHECK=LIN-5; I_REPORT=LIN-6; I_CONNECT=LIN-7; I_TIMEOUT=LIN-8 ;;
esac
AG="$APP/.venv/bin/agentguard"
PY="$APP/.venv/bin/python"
mkdir -p "$S/home"
ag() { env HOME="$S/home" AGENTGUARD_HOME="$S/home/.agentguard" "$AG" "$@"; }

echo "=== setup agentguard version"
ag version; echo "exit=$?"

echo "=== setup agentguard init (default github profile)"
ag init; echo "exit=$?"

echo "=== $I_TRY agentguard try --level secret get_me"
ag try --level secret get_me; echo "exit=$?"

echo "=== $I_TRY agentguard try --level Private get_me"
ag try --level Private get_me; echo "exit=$?"

echo "=== $I_TRY agentguard try --level private get_me (known label)"
ag try --level private get_me; echo "exit=$?"

echo "=== $I_CHECK agentguard check --rules on an empty file"
: > "$S/zero.yaml"
ag check --rules "$S/zero.yaml"; echo "exit=$?"

echo "=== $I_CHECK agentguard check --rules on a file holding a list"
printf '%s\n' '- a' '- b' > "$S/list.yaml"
ag check --rules "$S/list.yaml"; echo "exit=$?"

echo "=== $I_CHECK agentguard check --rules on a file with the keys labels, repos, rules"
printf 'labels: [public, private]\nrepos: []\nrules: []\n' > "$S/repos.yaml"
ag check --rules "$S/repos.yaml"; echo "exit=$?"

echo "=== $I_CHECK agentguard check (default profile)"
ag check; echo "exit=$?"

for c in vscode cursor claude-code; do
  W="$S/ws-$c"; mkdir -p "$W"
  case "$c" in
    vscode) mkdir -p "$W/.vscode"; F="$W/.vscode/mcp.json"; K=servers ;;
    cursor) mkdir -p "$W/.cursor"; F="$W/.cursor/mcp.json"; K=mcpServers ;;
    claude-code) F="$W/.mcp.json"; K=mcpServers ;;
  esac
  printf '{"%s": {"github": {"type": "http", "url": "https://api.githubcopilot.com/mcp/"}}}\n' "$K" > "$F"
  echo "=== $I_CONNECT agentguard connect $c --workspace --dry-run"
  ag connect "$c" --workspace "$W" --dry-run; echo "exit=$?"
  echo "=== $I_CONNECT agentguard connect $c --workspace"
  ag connect "$c" --workspace "$W"; echo "exit=$?"
  echo "--- $F after connect"
  cat "$F"
done

echo "=== $I_REPORT agentguard report --audit on a fixed audit file (4 calls, 2 of them waited for a person)"
cat > "$S/fixed-audit.jsonl" <<'JSONL'
{"kind": "start", "outcome": "started"}
{"tool": "merge", "session": "s", "outcome": "denied", "cause": "rule", "rule": 7, "theorem": "deny_rule_always_denies"}
{"tool": "write_doc", "session": "s", "outcome": "waiting", "cause": "rule", "rule": 4}
{"tool": "write_doc", "session": "s", "outcome": "approved", "cause": "rule", "rule": 4}
{"tool": "write_doc", "session": "s", "outcome": "waiting", "cause": "rule", "rule": 4}
{"tool": "write_doc", "session": "s", "outcome": "rejected", "cause": "rule", "rule": 4}
{"tool": "read_doc", "session": "s", "outcome": "allowed", "cause": "allowed", "rule": 1}
JSONL
ag report --audit "$S/fixed-audit.jsonl"; echo "exit=$?"

echo "=== $I_REPORT $I_TIMEOUT gateway run: 13 calls through agentguard serve, approval timeout 20 s"
"$PY" "$DRIVER" "$AG" "$APP/tests/fixtures/echo_server.py" "$S/gw" 20; echo "exit=$?"

echo "=== $I_REPORT agentguard report --profile (after the gateway run)"
ag report --profile "$S/gw/echo-profile"; echo "exit=$?"

echo "=== $I_REPORT agentguard report --profile --last"
ag report --profile "$S/gw/echo-profile" --last; echo "exit=$?"
echo "=== suite done"
