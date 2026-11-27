#!/usr/bin/env bash
# .NET track launcher.
#   ./start.sh                          agent + client: starts the agent in the background on :8088,
#                                       waits for /readiness, then opens an interactive chat against it
#   ./start.sh agent [azd]              agent only (Lab 1); "azd" uses `azd ai agent run` (Agent Inspector)
#   ./start.sh client [command] [args]  client only, against the DEPLOYED agent (Labs 2, 3, 7), e.g.
#       ./start.sh client                                   interactive chat with the deployed agent
#       ./start.sh client invoke "Remember that my favourite colour is teal." --session demo-1
#       ./start.sh client sessions | stop <id> | delete <id> | create-version <image> | version <n>
#       ./start.sh client --local                           chat with an agent already running on :8088
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AGENT_DIR="$ROOT/HostedAgent"
CLIENT_DIR="$ROOT/Client"
AGENT_LOG="${TMPDIR:-/tmp}/hosted-agent-dotnet.log"
AGENT_PID=""

usage() {
  echo "usage: ./start.sh [agent [azd] | client [command] [args] | help]"
  echo "  ./start.sh                     agent (background) + interactive chat against it"
  echo "  ./start.sh agent               agent only, on :8088"
  echo "  ./start.sh agent azd           agent only, via azd ai agent run"
  echo "  ./start.sh client              client only: chat with the deployed agent"
  echo "  ./start.sh client sessions     client only: any client command (see Client/Program.cs)"
}

ensure_env() {
  [[ -f "$1/.env" ]] && return 0
  cp "$1/.env.example" "$1/.env"
  echo "Created $1/.env from .env.example."
  echo "Fill it in (at least FOUNDRY_PROJECT_ENDPOINT), then run this again."
  return 1
}

ensure_runtime() {
  if ! dotnet --list-runtimes | grep -q "Microsoft.AspNetCore.App 10\."; then
    echo "This targets net10.0 (Foundry runtime dotnet_10). Install the ASP.NET Core 10 runtime." >&2
    return 1
  fi
}

ready() {
  [[ "$(curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:8088/readiness 2>/dev/null || true)" == "200" ]]
}

# Stops whatever we started, including the app `dotnet run` spawned (it owns port 8088).
stop_agent() {
  [[ -z "$AGENT_PID" ]] && return 0
  echo "Stopping the agent ..."
  kill "$AGENT_PID" 2>/dev/null || true
  if command -v lsof >/dev/null; then
    lsof -ti tcp:8088 -sTCP:LISTEN | xargs -r kill 2>/dev/null || true
  elif command -v taskkill >/dev/null; then   # Git Bash on Windows
    netstat -ano | awk '/:8088 .*LISTENING/ {print $5}' | sort -u | xargs -r -I{} taskkill //PID {} //T //F >/dev/null 2>&1 || true
  fi
  AGENT_PID=""
}

run_agent() {
  if [[ "${1:-}" == "azd" ]]; then
    cd "$ROOT"
    exec azd ai agent run
  fi
  ensure_env "$AGENT_DIR" || exit 1
  ensure_runtime || exit 1
  echo "Starting hosted-agent-dotnet on http://localhost:8088  (Ctrl+C to stop)"
  cd "$AGENT_DIR"
  exec dotnet run --project HostedAgent.csproj
}

run_client() {
  ensure_env "$CLIENT_DIR" || exit 1
  ensure_runtime || exit 1
  # DotNetEnv loads .env from the working directory, so run from the client folder.
  cd "$CLIENT_DIR"
  exec dotnet run --project HostedAgent.Client.csproj -- "$@"
}

run_both() {
  ensure_env "$AGENT_DIR" || exit 1
  ensure_runtime || exit 1
  echo "Building ..."
  dotnet build "$ROOT/HostedAgent.slnx" --nologo -v q

  if ready; then
    echo "An agent is already answering on :8088 - using it."
  else
    echo "Starting the agent in the background (log: $AGENT_LOG) ..."
    "$ROOT/start.sh" agent >"$AGENT_LOG" 2>&1 &
    AGENT_PID=$!
    trap stop_agent EXIT INT TERM
    local i
    for i in $(seq 1 90); do
      ready && break
      if ! kill -0 "$AGENT_PID" 2>/dev/null; then
        echo "The agent exited during startup. Last lines of $AGENT_LOG:" >&2
        tail -n 20 "$AGENT_LOG" >&2
        AGENT_PID=""
        exit 1
      fi
      sleep 2
    done
    ready || { echo "The agent did not become ready within 3 minutes. See $AGENT_LOG" >&2; exit 1; }
  fi

  echo "Agent is ready on http://localhost:8088"
  cd "$CLIENT_DIR"
  dotnet run --no-build --project HostedAgent.Client.csproj -- --local chat
}

mode="${1:-}"
if [[ $# -gt 0 ]]; then shift; fi
case "$mode" in
  "")     run_both ;;
  agent)  run_agent "$@" ;;
  azd)    run_agent azd ;;
  client) run_client "$@" ;;
  help|-h|--help) usage ;;
  *) echo "Unknown command \"$mode\"." >&2; usage; exit 1 ;;
esac
