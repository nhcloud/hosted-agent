"""Companion CLI for the hosted agent labs (Python).

  python client.py                                    interactive chat with the DEPLOYED agent
  python client.py --local                            interactive chat with the LOCAL agent (:8088)
  python client.py chat [--session demo-session]            same as the first line, with a fixed session id
  python client.py invoke "Remember that my favourite colour is teal." --session demo-session   (Lab 2/3)
  python client.py sessions                                                            (Lab 3)
  python client.py stop   <session-id>                                                 (Lab 3)
  python client.py delete <session-id>                                                 (Lab 3)
  python client.py create-version <registry>.azurecr.io/hosted-agent-py:v1             (Lab 7)
  python client.py version <version>                                                   (Lab 7)

--local talks straight to http://localhost:8088 (override with LOCAL_AGENT_URL); no Azure login needed.
Environment (or .env): FOUNDRY_PROJECT_ENDPOINT, AGENT_NAME, AZURE_AI_MODEL_DEPLOYMENT_NAME
"""

import argparse
import os
import uuid

from azure.ai.projects import AIProjectClient
from azure.ai.projects.models import (
    AgentEndpointProtocol,
    ContainerConfiguration,
    HostedAgentDefinition,
    ProtocolVersionRecord,
)
from azure.identity import DefaultAzureCredential
from dotenv import load_dotenv
from openai import OpenAI

load_dotenv()

LOCAL_URL = os.environ.get("LOCAL_AGENT_URL", "http://localhost:8088")


def project_client() -> AIProjectClient:
    # allow_preview=True is required to point the OpenAI client at an agent endpoint.
    return AIProjectClient(
        endpoint=os.environ["FOUNDRY_PROJECT_ENDPOINT"],
        credential=DefaultAzureCredential(),
        allow_preview=True,
    )


def responses_client(agent: str, local: bool) -> OpenAI:
    if local:
        # The local agent serves POST /responses at the root and needs no auth.
        return OpenAI(base_url=LOCAL_URL, api_key="local")
    # base_url -> {project}/agents/{agent}/endpoint/protocols/openai
    return project_client().get_openai_client(agent_name=agent)


def ask(openai: OpenAI, text: str, session: str | None, previous_response_id: str | None = None):
    kwargs: dict = {"input": text}
    if previous_response_id:
        kwargs["previous_response_id"] = previous_response_id  # keeps conversation context
    if session:
        kwargs["extra_body"] = {"agent_session_id": session}  # same session => same sandbox / $HOME
    return openai.responses.create(**kwargs)


def describe(response) -> str:
    """The reply text, or why there isn't one (e.g. the agent couldn't reach its model)."""
    if response.output_text:
        return response.output_text
    error = getattr(response, "error", None)
    detail = getattr(error, "message", None) or str(error) if error else "no output"
    return f"[{response.status}] {detail}"


def invoke(openai: OpenAI, text: str, session: str | None) -> None:
    response = ask(openai, text, session)
    print(describe(response))
    print(f"\n[response id: {response.id}" + (f", session: {session}]" if session else "]"))


def chat(openai: OpenAI, target: str, session: str | None) -> None:
    print(f"Chatting with {target}" + (f" (session {session})" if session else ""))
    print("Try: 'Remember that my favourite colour is teal.', 'Where are you running?'. Type 'exit' to quit.\n")
    previous = None
    while True:
        try:
            text = input("you> ").strip()
        except (EOFError, KeyboardInterrupt):
            print()
            break
        if not text:
            continue
        if text.lower() in ("exit", "quit"):
            break
        try:
            response = ask(openai, text, session, previous)
        except Exception as err:  # keep the loop alive on a transient failure
            print(f"[error] {err}\n")
            continue
        previous = response.id
        print(f"agent> {describe(response)}\n")


def sessions(project: AIProjectClient, agent: str) -> None:
    # The SDK pages with `after` until a page is empty, so this returns every session.
    seen = {s.agent_session_id: s for s in project.agents.list_sessions(agent)}
    print(f"{'SESSION ID':<66} {'STATUS':<8} {'VERSION':<8} {'LAST ACCESSED':<26} STOPPED")
    for s in sorted(seen.values(), key=lambda s: str(s.last_accessed_at), reverse=True):
        version = getattr(s.version_indicator, "agent_version", None) or "-"
        status = str(getattr(s.status, "value", s.status))
        print(f"{s.agent_session_id:<66} {status:<8} {version:<8} "
              f"{str(s.last_accessed_at):<26} {s.stopped_at or ''}")


def create_version(project: AIProjectClient, agent: str, image: str) -> None:
    # Lab 7: container-image path. Image must be linux/amd64; the project managed identity
    # needs 'Container Registry Repository Reader' on the registry.
    created = project.agents.create_version(
        agent_name=agent,
        definition=HostedAgentDefinition(
            protocol_versions=[ProtocolVersionRecord(protocol=AgentEndpointProtocol.RESPONSES, version="2.0.0")],
            cpu="1",
            memory="2Gi",
            container_configuration=ContainerConfiguration(image=image),
            environment_variables={
                "AZURE_AI_MODEL_DEPLOYMENT_NAME": os.environ["AZURE_AI_MODEL_DEPLOYMENT_NAME"],
                "PYTHONNOUSERSITE": "1",
            },
        ),
    )
    # No `finally: delete_version(...)` here, unlike the quickstart script (a known trap).
    print(f"Created {created.name}:{created.version} (status {created.status}). "
          f"Poll with: python client.py version {created.version}")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--agent", default=os.environ.get("AGENT_NAME", "hosted-agent-py"))
    parser.add_argument("--local", action="store_true", help=f"talk to the local agent at {LOCAL_URL}")
    sub = parser.add_subparsers(dest="cmd")

    # --local / --session are also accepted after the command (SUPPRESS keeps the top-level value).
    p = sub.add_parser("chat")
    p.add_argument("--session")
    p.add_argument("--local", action="store_true", default=argparse.SUPPRESS)
    p = sub.add_parser("invoke")
    p.add_argument("text")
    p.add_argument("--session")
    p.add_argument("--local", action="store_true", default=argparse.SUPPRESS)
    sub.add_parser("sessions")
    sub.add_parser("stop").add_argument("session_id")
    sub.add_parser("delete").add_argument("session_id")
    sub.add_parser("create-version").add_argument("image")
    sub.add_parser("version").add_argument("version")

    args = parser.parse_args()
    cmd = args.cmd or "chat"
    session = getattr(args, "session", None)
    # Foundry rejects session ids shorter than 8 characters with "invalid_session_id".
    if session is not None and len(session) < 8:
        parser.error(f"session id '{session}' is too short: use at least 8 characters, e.g. demo-session.")

    if cmd in ("chat", "invoke"):
        openai = responses_client(args.agent, args.local)
        if cmd == "invoke":
            try:
                invoke(openai, args.text, session)
            except Exception as err:  # one readable line instead of a traceback
                raise SystemExit(f"[error] {err}")
        else:
            # Deployed: pin a session id so you can list/stop it from another terminal (Lab 3).
            if not args.local and not session:
                session = f"chat-{uuid.uuid4().hex[:8]}"
            chat(openai, LOCAL_URL if args.local else f"deployed agent '{args.agent}'", session)
        return

    if args.local:
        parser.error(f"'{cmd}' manages the deployed agent; drop --local.")

    project = project_client()
    match cmd:
        case "sessions":
            sessions(project, args.agent)
        case "stop":
            # :stop keeps the filesystem ($HOME) and is resumable; billing stops when compute stops.
            project.agents.stop_session(args.agent, args.session_id)
            print(f"Stopped {args.session_id}. Invoke again with --session {args.session_id} to resume.")
        case "delete":
            # DELETE terminates the sandbox and its filesystem for good.
            project.agents.delete_session(args.agent, args.session_id)
            print(f"Deleted {args.session_id}.")
        case "create-version":
            create_version(project, args.agent, args.image)
        case "version":
            v = project.agents.get_version(args.agent, args.version)
            print(f"{v.name}:{v.version}  status={v.status}")


if __name__ == "__main__":
    main()
