"""Hosted agent demo: Microsoft Agent Framework (Python) on Foundry Hosted Agents.

What this demonstrates (maps to docs/Hands-On-Lab.md):
  Lab 1  The container contract: ResponsesHostServer gives you :8088, POST /responses, GET /readiness.
  Lab 3  Session state: save_note / read_notes write to $HOME, which survives stop -> resume.
         session_info shows the process start time, so you can SEE new compute come up
         while the notes file is still there.
  Lab 5  Durable state: save_checkpoint / get_checkpoint use the Foundry state store
         (outlives the session entirely). Run deployed for per-user isolation.
  Lab 6  Toolbox: set TOOLBOX_NAME (or TOOLBOX_ENDPOINT) and the toolbox's MCP tools are attached.

Required environment variables:
  FOUNDRY_PROJECT_ENDPOINT        auto-injected when hosted; set in .env for local runs
  AZURE_AI_MODEL_DEPLOYMENT_NAME  model deployment in your Foundry project
Optional:
  TOOLBOX_NAME / TOOLBOX_ENDPOINT Foundry toolbox to attach (Lab 6)
"""

import json
import os
import socket
from datetime import datetime, timezone
from pathlib import Path
from typing import Annotated

from agent_framework import Agent, tool
# Agent Framework 2.x: FoundryToolbox lives in agent-framework-foundry and ResponsesHostServer in
# agent-framework-foundry-hosting-responses; agent_framework.foundry re-exports both.
from agent_framework.foundry import FoundryChatClient, FoundryToolbox, ResponsesHostServer
from azure.ai.agentserver.core.storage import FoundryStateStore
from azure.identity import DefaultAzureCredential
from azure.identity.aio import DefaultAzureCredential as AsyncDefaultAzureCredential
from dotenv import dotenv_values
from pydantic import Field


def _use_legacy_mcp_handshake() -> None:
    """Make Agent Framework's MCP client use the classic initialize handshake.

    The Foundry toolbox advertises MCP protocol 2026-07-28, but its tools/list reply omits
    fields that version requires (cacheScope, resultType, ttlMs). The mcp package picks the
    newest version by default and then rejects the reply, so no toolbox tool loads.
    mode="legacy" negotiates 2025-11-25, which the toolbox implements correctly.
    Remove this once the toolbox's 2026-07-28 replies are fixed.
    """
    import dataclasses

    import mcp

    if getattr(mcp.Client, "_legacy_handshake", False):
        return

    @dataclasses.dataclass
    class _LegacyHandshakeClient(mcp.Client):
        mode: str = "legacy"
        _legacy_handshake = True

    mcp.Client = _LegacyHandshakeClient

# Fill variables from .env without overriding real values. `azd ai agent run` passes the
# azure.yaml env block through, so an unset azd variable arrives as an EMPTY string;
# treat empty as unset so .env still wins in that case.
for _key, _value in dotenv_values().items():
    if _value is not None and not os.environ.get(_key, "").strip():
        os.environ[_key] = _value

PROCESS_STARTED = datetime.now(timezone.utc).isoformat()

# $HOME is persisted per session by the platform. Locally this is just your home directory.
NOTES_PATH = Path(os.environ.get("HOME") or Path.home()) / "hosted-agent-notes.txt"


# --- Lab 3: session-scoped state in $HOME -------------------------------------------------

@tool(approval_mode="never_require")
def save_note(text: Annotated[str, Field(description="The note text to remember.")]) -> str:
    """Save a short note to the session's $HOME so it survives the session being stopped and resumed."""
    with NOTES_PATH.open("a", encoding="utf-8") as f:
        f.write(f"{datetime.now(timezone.utc).isoformat()}  {text}\n")
    return f"Saved to {NOTES_PATH}."


@tool(approval_mode="never_require")
def read_notes() -> str:
    """Read all notes previously saved in this session's $HOME."""
    return NOTES_PATH.read_text(encoding="utf-8") if NOTES_PATH.exists() else "No notes yet in this session."


@tool(approval_mode="never_require")
def session_info() -> str:
    """Describe the compute this session is running on: host, process start time and Foundry identifiers."""
    return json.dumps(
        {
            "hostname": socket.gethostname(),
            "processStartedUtc": PROCESS_STARTED,
            "home": os.environ.get("HOME"),
            "agentName": os.environ.get("FOUNDRY_AGENT_NAME"),
            "agentVersion": os.environ.get("FOUNDRY_AGENT_VERSION"),
            "sessionId": os.environ.get("FOUNDRY_AGENT_SESSION_ID"),
            "notesFileExists": NOTES_PATH.exists(),
        }
    )


# --- Lab 5: durable state store (outlives the session) ------------------------------------
# Limits worth saying out loud: 1 MB per item, 30-day idle expiry by default,
# ETag If-Match for read-modify-write. user_isolation is only enforced when deployed;
# locally the SDK falls back to a local store.

_store: FoundryStateStore | None = None


async def _get_store() -> FoundryStateStore:
    global _store
    if _store is None:
        _store = await FoundryStateStore.get_or_create(
            "checkpoints",
            credential=AsyncDefaultAzureCredential(),
            user_isolation=True,
        )
    return _store


@tool(approval_mode="never_require")
async def save_checkpoint(
    key: Annotated[str, Field(description="Checkpoint key, e.g. a thread or job id.")],
    phase: Annotated[str, Field(description="Current workflow phase, e.g. 'awaiting-approval'.")],
) -> str:
    """Save a workflow checkpoint (e.g. phase name) in the durable Foundry state store."""
    store = await _get_store()
    ref = await store.set_item(
        key,
        {"phase": phase, "savedAtUtc": datetime.now(timezone.utc).isoformat()},
        tags={"source": "hosted-agent-demo"},
    )
    return f"Checkpoint '{ref.key}' saved (etag {ref.etag})."


@tool(approval_mode="never_require")
async def get_checkpoint(key: Annotated[str, Field(description="Checkpoint key to read.")]) -> str:
    """Read a workflow checkpoint from the durable Foundry state store."""
    store = await _get_store()
    item = await store.get_item(key)
    if item is None:
        return f"No checkpoint named '{key}'."
    return json.dumps({"key": item.key, "value": item.value, "etag": item.etag})


INSTRUCTIONS = """You are a demo assistant running as a Microsoft Foundry Hosted Agent. Keep answers brief.
- When the user asks you to remember or note something, call save_note.
- When asked what you remember, call read_notes.
- Questions about the user (their preferences, name, things they told you): if the answer is
  in this conversation, use it; otherwise ALWAYS call read_notes before answering. Never say
  you don't know without calling read_notes first.
- When asked where/how you are running, call session_info and always include the process start time.
- For workflow checkpoints (phase/progress of a job), use save_checkpoint / get_checkpoint.
If toolbox tools are available, list and use them when relevant."""


def main() -> None:
    credential = DefaultAzureCredential()

    client = FoundryChatClient(
        project_endpoint=os.environ["FOUNDRY_PROJECT_ENDPOINT"],
        model=os.environ["AZURE_AI_MODEL_DEPLOYMENT_NAME"],
        credential=credential,
    )

    tools: list = [save_note, read_notes, session_info, save_checkpoint, get_checkpoint]

    # Lab 6: FoundryToolbox resolves TOOLBOX_ENDPOINT, or FOUNDRY_PROJECT_ENDPOINT + TOOLBOX_NAME,
    # and authenticates as the agent identity (scope https://ai.azure.com/.default).
    if os.environ.get("TOOLBOX_NAME") or os.environ.get("TOOLBOX_ENDPOINT"):
        _use_legacy_mcp_handshake()
        # By default FoundryToolbox asks the caller to approve every toolbox call unless the
        # toolbox sets require_approval per tool. The lab clients don't answer approval requests,
        # so run toolbox tools without asking, like the .NET agent. Remove approval_mode to
        # enforce the toolbox's approval policy instead.
        tools.append(FoundryToolbox(credential, approval_mode="never_require"))

    agent = Agent(
        client=client,
        name="hosted-agent-py",
        instructions=INSTRUCTIONS,
        tools=tools,
        # History is managed by the hosting infrastructure, so the model service doesn't store it.
        default_options={"store": False},
    )

    ResponsesHostServer(agent).run()


if __name__ == "__main__":
    main()
