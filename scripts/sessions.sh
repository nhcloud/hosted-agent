#!/usr/bin/env bash
# Lab 3 with nothing but the Azure CLI. Works for either agent (Python or .NET).
#
#   export FOUNDRY_PROJECT_ENDPOINT="https://<account>.services.ai.azure.com/api/projects/<project>"
#   ./scripts/sessions.sh list   hosted-agent-py
#   ./scripts/sessions.sh stop   hosted-agent-py <session-id>   # keeps $HOME, resumable
#   ./scripts/sessions.sh delete hosted-agent-py <session-id>   # terminates the sandbox
set -euo pipefail

: "${FOUNDRY_PROJECT_ENDPOINT:?Set FOUNDRY_PROJECT_ENDPOINT to your Foundry project endpoint}"
cmd="${1:?usage: sessions.sh list|show|stop|delete <agent-name> [session-id]}"
agent="${2:?agent name required}"
base="${FOUNDRY_PROJECT_ENDPOINT%/}/agents/${agent}/endpoint/sessions"

case "$cmd" in
  list)   az rest --method GET    --url "${base}?api-version=v1"         --resource "https://ai.azure.com" ;;
  show)   az rest --method GET    --url "${base}/${3:?session id}?api-version=v1"      --resource "https://ai.azure.com" ;;
  stop)   az rest --method POST   --url "${base}/${3:?session id}:stop?api-version=v1" --resource "https://ai.azure.com" ;;
  delete) az rest --method DELETE --url "${base}/${3:?session id}?api-version=v1"      --resource "https://ai.azure.com" ;;
  *) echo "unknown command: $cmd" >&2; exit 1 ;;
esac
