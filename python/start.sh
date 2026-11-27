#!/usr/bin/env bash
# Python track launcher.
#   ./start.sh                          agent + client: starts the agent in the background on :8088,
#                                       waits for /readiness, then opens an interactive chat against it
#   ./start.sh agent [azd]              agent only (Lab 1); "azd" uses `azd ai agent run` (Agent Inspector)
#   ./start.sh azd-env                  copy the agent .env settings into an azd environment (no provisioning)
#   ./start.sh client [command] [args]  client only, against the DEPLOYED agent (Labs 2, 3, 7), e.g.
#       ./start.sh client                                   interactive chat with the deployed agent
#       ./start.sh client invoke "Remember that my favourite colour is teal." --session demo-session
#       ./start.sh client sessions | stop <id> | delete <id> | create-version <image> | version <n>
#       ./start.sh client --local                           chat with an agent already running on :8088
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AGENT_DIR="$ROOT/hostedagent"
CLIENT_DIR="$ROOT/client"
AGENT_LOG="${TMPDIR:-/tmp}/hosted-agent-py.log"
AGENT_PID=""

usage() {
  echo "usage: ./start.sh [agent [azd] | azd-env | client [command] [args] | help]"
  echo "  ./start.sh                     agent (background) + interactive chat against it"
  echo "  ./start.sh agent               agent only, on :8088"
  echo "  ./start.sh agent azd           agent only, via azd ai agent run (syncs .env into azd first)"
  echo "  ./start.sh azd-env             copy .env settings into an azd environment, no provisioning"
  echo "  ./start.sh client              client only: chat with the deployed agent"
  echo "  ./start.sh client sessions     client only: any client.py command (see client/client.py)"
}

ensure_env() {
  [[ -f "$1/.env" ]] && return 0
  cp "$1/.env.example" "$1/.env"
  echo "Created $1/.env from .env.example."
  echo "Fill it in (at least FOUNDRY_PROJECT_ENDPOINT), then run this again."
  return 1
}

# Creates the venv if needed, installs requirements, and prints the venv's python path.
ensure_venv() {
  local dir="$1" py
  if [[ ! -d "$dir/.venv" ]]; then
    echo "Creating virtual environment in $dir/.venv ..." >&2
    "$(command -v python3 || command -v python)" -m venv "$dir/.venv"
  fi
  # Linux/macOS layout, or Git Bash on Windows
  if [[ -x "$dir/.venv/bin/python" ]]; then py="$dir/.venv/bin/python"; else py="$dir/.venv/Scripts/python.exe"; fi
  "$py" -m pip install --quiet --disable-pip-version-check -r "$dir/requirements.txt" >&2
  echo "$py"
}

# Copies FOUNDRY_PROJECT_ENDPOINT, AZURE_AI_MODEL_DEPLOYMENT_NAME and TOOLBOX_NAME from the
# agent's .env into an azd environment (created if missing), so azd uses the same project and
# model as local runs. Values already in the azd environment are kept. `azd provision` stays optional.
sync_azd_env() {
  ensure_env "$AGENT_DIR" || return 1
  cd "$ROOT"
  if [[ ! -f .azure/config.json ]]; then
    echo "Creating azd environment \"hosted-agent-py\" ..."
    azd env new hosted-agent-py --no-prompt
  fi
  local key value cur
  while IFS='=' read -r key value || [[ -n "$key" ]]; do
    key="${key//[$'\r\t ']/}"
    value="${value%$'\r'}"; value="${value%\"}"; value="${value#\"}"
    case "$key" in
      FOUNDRY_PROJECT_ENDPOINT|AZURE_AI_MODEL_DEPLOYMENT_NAME|TOOLBOX_NAME)
        [[ -z "$value" || "$value" == *"<"* ]] && continue
        # Fill, don't override: an existing azd value (e.g. from `azd provision`) wins.
        cur="$(azd env get-value "$key" 2>/dev/null)" || cur=""
        if [[ -z "$cur" ]]; then
          azd env set "$key" "$value" >/dev/null
          echo "azd env: $key = $value"
        elif [[ "$cur" == "$value" ]]; then
          echo "azd env: $key already $cur"
        else
          echo "WARNING: azd env keeps $key=$cur" >&2
          echo "         but .env has $key=$value" >&2
          echo "         azd commands will use the azd value. To use the .env value instead, start a fresh" >&2
          echo "         azd environment and run this again:  azd env new <name>  then  ./start.sh azd-env" >&2
        fi ;;
    esac
  done < "$AGENT_DIR/.env"
  bind_project
}

# `azd deploy` refuses to run until the azd environment is bound to a Foundry project, which
# `azd provision` normally does. For an EXISTING project, bind it with azd's own
# `azd ai project add --project-id`, built from AZURE_SUBSCRIPTION_ID + AZURE_RESOURCE_GROUP in
# .env plus the account/project names in FOUNDRY_PROJECT_ENDPOINT. That command also rewrites
# azure.yaml (adds your endpoint, drops comments), so azure.yaml is restored afterwards.
bind_project() {
  azd env get-value AZURE_AI_PROJECT_ID >/dev/null 2>&1 && return 0
  local sub rg ep acct proj project_id backup rc=0
  sub="$(env_value AZURE_SUBSCRIPTION_ID)"; rg="$(env_value AZURE_RESOURCE_GROUP)"; ep="$(env_value FOUNDRY_PROJECT_ENDPOINT)"
  acct="${ep#*://}"; acct="${acct%%.*}"
  proj="${ep%/}"; proj="${proj##*/projects/}"
  if [[ -z "$sub" || -z "$rg" || "$sub$rg" == *"<"* || -z "$acct" || -z "$proj" || "$proj" == "$ep" ]]; then
    echo "Note: \`azd deploy\` needs the project bound first. Set AZURE_SUBSCRIPTION_ID and"
    echo "      AZURE_RESOURCE_GROUP in $AGENT_DIR/.env and run this again (or run \`azd provision\`)."
    return 0
  fi
  project_id="/subscriptions/$sub/resourceGroups/$rg/providers/Microsoft.CognitiveServices/accounts/$acct/projects/$proj"
  echo "Binding the azd environment to $project_id"
  backup="$(mktemp)"; cp azure.yaml "$backup"
  # MSYS_NO_PATHCONV: stop Git Bash on Windows rewriting "/subscriptions/..." into a file path.
  MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL="*" azd ai project add --project-id "$project_id" --no-prompt || rc=$?
  cp "$backup" azure.yaml; rm -f "$backup"
  return $rc
}

# Prints KEY's value from the agent .env (without quotes / CR), or nothing.
env_value() {
  local key value
  while IFS='=' read -r key value || [[ -n "$key" ]]; do
    key="${key//[$'\r\t ']/}"
    if [[ "$key" == "$1" ]]; then
      value="${value%$'\r'}"; value="${value%\"}"; value="${value#\"}"
      printf '%s' "$value"; return 0
    fi
  done < "$AGENT_DIR/.env"
}

ready() {
  [[ "$(curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:8088/readiness 2>/dev/null || true)" == "200" ]]
}

# Stops whatever we started, including anything left listening on 8088.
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
    sync_azd_env || exit 1
    cd "$ROOT"
    exec azd ai agent run
  fi
  ensure_env "$AGENT_DIR" || exit 1
  local py
  py="$(ensure_venv "$AGENT_DIR")"
  # Python hosted agents fail without this (also set in azure.yaml and the Dockerfile).
  export PYTHONNOUSERSITE=1
  echo "Starting hosted-agent-py on http://localhost:8088  (Ctrl+C to stop)"
  cd "$AGENT_DIR"
  exec "$py" main.py
}

run_client() {
  ensure_env "$CLIENT_DIR" || exit 1
  local py
  py="$(ensure_venv "$CLIENT_DIR")"
  cd "$CLIENT_DIR"
  exec "$py" client.py "$@"
}

run_both() {
  ensure_env "$AGENT_DIR" || exit 1
  ensure_venv "$AGENT_DIR" >/dev/null
  local client_py
  client_py="$(ensure_venv "$CLIENT_DIR")"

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
  "$client_py" client.py --local chat
}

mode="${1:-}"
if [[ $# -gt 0 ]]; then shift; fi
case "$mode" in
  "")     run_both ;;
  agent)  run_agent "$@" ;;
  azd)    run_agent azd ;;
  azd-env) sync_azd_env ;;
  client) run_client "$@" ;;
  help|-h|--help) usage ;;
  *) echo "Unknown command \"$mode\"." >&2; usage; exit 1 ;;
esac
