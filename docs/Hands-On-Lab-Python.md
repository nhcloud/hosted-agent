# Hands-on lab (Python) — From Container to Conversation

The Python track for the Foundry Hosted Agents labs. The .NET developer track is in [Hands-On-Lab-DotNet.md](Hands-On-Lab-DotNet.md).

Seven labs: about 2 hours the first time, about 25 minutes once you know them. Labs 1–4 are the core; 5–7 are optional depth.

| | |
|---|---|
| Your agent | [python/hostedagent/main.py](../python/hostedagent/main.py) |
| Your lab CLI | [python/client/client.py](../python/client/client.py) |
| Your azd project | [python/azure.yaml](../python/azure.yaml) |
| Agent name | `hosted-agent-py` |
| Runtime | Python 3.13 (`python_3_13`) |
| Framework | Microsoft Agent Framework: `agent-framework-foundry 2.1.0`, `agent-framework-foundry-hosting-responses 1.0.0rc2` |
| Management SDK | `azure-ai-projects 2.12.1`, `azure-ai-agentserver-core 2.4.0` (state store) |

All paths below are relative to the repo root. Commands were checked against Microsoft Learn on 26 Nov 2026; package versions were updated and the code retested on 22 Dec 2026.

---

## Lab 0 — Set up once (30 min, do this before the other labs)

**Tools**

Install the **Azure Developer CLI (`azd`)**. Full instructions for every platform: [Install azd](https://learn.microsoft.com/en-us/azure/developer/azure-developer-cli/install-azd).

```bash
winget install microsoft.azd                       # Windows
brew tap azure/azd && brew install azd             # macOS
curl -fsSL https://aka.ms/install-azd.sh | bash    # Linux
```

You also need the **Azure CLI (`az`)**: [Install the Azure CLI](https://learn.microsoft.com/en-us/cli/azure/install-azure-cli) (Windows: `winget install -e --id Microsoft.AzureCLI`).

> **PowerShell still says `azd` is not recognized, even after a restart?** Your terminal (often the VS Code integrated terminal) is using a stale, cached `PATH`. Reload it from the system and user settings, then try again:
>
> ```powershell
> $env:Path = [System.Environment]::GetEnvironmentVariable("Path","Machine") + ";" + [System.Environment]::GetEnvironmentVariable("Path","User")
> azd version
> ```

Then check your versions:

```bash
azd version        # must be >= 1.36.0 (the quickstart prose says 1.27.1; trust the higher number)
az version         # >= 2.80
python --version   # 3.13+
```

**Authenticate both CLIs.** Skipping one is the #1 cause of a confusing failure later:

```bash
azd auth login
az login
```

**Azure prerequisites**

- An existing Foundry project → you need **Foundry Project Manager** at project scope.
- Creating a new project → you need **Owner** at resource group scope.
- A deployed chat model in that project. `python/azure.yaml` deploys `gpt-5.4-mini`.
- Application Insights connected to the project.
- For local runs, your own identity needs **Foundry User** on the project so `DefaultAzureCredential` can call the model.

> **No credentials in `.env` by default.** `DefaultAzureCredential` signs in as you via `az login` / `azd auth login` locally. Hosted, the agent signs in as its own Entra agent identity. For CI or headless use, set `AZURE_TENANT_ID` / `AZURE_CLIENT_ID` / `AZURE_CLIENT_SECRET` (a service principal) in the **client's** `.env`. Never put them in `azure.yaml`.

> **Role rename:** Foundry User / Owner / Account Owner / Project Manager were formerly Azure AI User / Owner / Account Owner / Project Manager. Role IDs didn't change.

**Python environment**

```bash
cd python/hostedagent
python -m venv .venv
source .venv/bin/activate            # Windows: .venv\Scripts\activate
pip install -r requirements.txt      # Agent Framework + hosting + state store

cd ../../client
pip install -r requirements.txt      # azure-ai-projects for the lab CLI
```

Set `PYTHONNOUSERSITE=1` in your VS Code launch config too. It's already in `python/azure.yaml` and the Dockerfile.

**Region.** Concurrent-session quota is 2,000 in Canada Central, East US 2, Japan East, North Central US, South Africa North, Southeast Asia and Sweden Central, and 1,000 everywhere else.

---

## Lab 1 — Run an agent locally (10 min)

The goal: prove the container contract before any cloud is involved.

### 1a. Create the project (optional — the repo already has it)

To show scaffolding from scratch, run this in an empty folder:

```bash
mkdir foundry-lab-py && cd foundry-lab-py

azd ai agent init \
  --template "https://github.com/microsoft-foundry/foundry-samples/blob/main/samples/python/hosted-agents/agent-framework/responses/01-basic/azure.yaml" \
  --deploy-mode code \
  --src .
```

Note that the template URL is a **blob link to `azure.yaml`**, not the repo root.

Before running, confirm `azure.yaml` has this under the agent service. Python will fail without it:

```yaml
env:
  PYTHONNOUSERSITE: "1"
```

### 1b. Configure

```bash
cd python/hostedagent
cp .env.example .env     # set FOUNDRY_PROJECT_ENDPOINT and AZURE_AI_MODEL_DEPLOYMENT_NAME
```

Also set `AZURE_SUBSCRIPTION_ID` and `AZURE_RESOURCE_GROUP` (where that project lives) if you'll deploy to this existing project in Lab 2. The agent ignores them; `./start.sh azd-env` uses them so `azd deploy` works without `azd provision`.

### 1c. Run

Quickest: use the start script (`./start.sh`, or `start.cmd` on Windows). On first run it creates `.env` from `.env.example` and stops so you can fill it in. It builds the venvs, installs dependencies and sets `PYTHONNOUSERSITE=1` for you.

```bash
cd python
./start.sh              # agent + client: starts the agent in the background, waits for /readiness,
                        # then opens an interactive chat against http://localhost:8088.
                        # Type 'exit' to quit; the agent is stopped for you.
./start.sh agent        # agent only (then use curl, below)
./start.sh agent azd    # agent only, via `azd ai agent run` (Agent Inspector); syncs .env into azd first
./start.sh azd-env      # copy .env settings into an azd environment (no provisioning)
./start.sh client       # client only: chat with the DEPLOYED agent (after Lab 2)
```

In the chat, try "Remember that my favourite colour is teal." then "Where are you running?".

With azd:

```bash
cd python
./start.sh azd-env    # once: copies FOUNDRY_PROJECT_ENDPOINT + AZURE_AI_MODEL_DEPLOYMENT_NAME from hostedagent/.env into azd
azd ai agent run
```

`azd ai agent run` passes the `env:` block in `azure.yaml` to the agent, and those values come from the **azd environment**, not `.env`. `./start.sh azd-env` creates that environment (named after the agent) if there isn't one and fills it from your `.env`, so there's one source of truth and no `azd provision` needed. It never overwrites a value already in the azd environment (for example one written by `azd provision`); if the two disagree it prints a warning, and azd uses the azd value. (If you skip it, the agent still falls back to `.env`.)

This builds a venv, installs dependencies, starts the app and opens the **Agent Inspector**.

Or directly:

```bash
cd python/hostedagent
PYTHONNOUSERSITE=1 python main.py
```

Either way the agent listens on `http://localhost:8088/`. The line that makes it a hosted agent is:

```python
from agent_framework.foundry import ResponsesHostServer   # from agent-framework-foundry-hosting-responses

ResponsesHostServer(agent).run()   # port 8088, POST /responses, GET /readiness
```

### 1d. Prove the contract by hand

In a second terminal:

```bash
curl -sS -H "Content-Type: application/json" -X POST http://localhost:8088/responses \
  -d '{"input": "Write a haiku about deploying cloud applications.", "stream": false}'

curl -sS http://localhost:8088/readiness
```

**Key takeaway:** this is the whole container contract: port 8088, a `/responses` route, and a `/readiness` route the protocol library gives you for free. There's nothing Foundry-specific in the code yet.

**If it fails:** "Connection refused" means something else owns 8088. Check with `lsof -i :8088`, or on Windows `netstat -ano | findstr 8088`.

---

## Lab 2 — Deploy and invoke (10 min)

Deploy into the Foundry project and model already in your `hostedagent/.env`:

```bash
cd python
./start.sh azd-env       # skip if you already ran it in Lab 1
azd deploy
azd ai agent invoke "Write a haiku about deploying cloud applications."
```

`azd deploy` zips the source (`main.py`, `pyproject.toml`, `uv.lock`, `requirements.txt`), uploads it, and Foundry builds the image remotely. There's no Dockerfile and no ACR push.

Watch it come up:

```bash
azd ai agent show --output table
azd ai agent monitor --follow
```

**Call it from code:**

```bash
cd python/client
cp .env.example .env     # set FOUNDRY_PROJECT_ENDPOINT; AGENT_NAME is already hosted-agent-py
python client.py invoke "Hello from Python"
```

Or from `python/` with the start script (creates `.env` and the client venv on first run). Every client command in Labs 3 and 7 works the same way:

```bash
cd python
./start.sh client                                # interactive chat; prints its session id
./start.sh client invoke "Hello from Python"     # Windows: start.cmd client ...
./start.sh client sessions
```

Under the hood:

```python
project = AIProjectClient(endpoint=..., credential=DefaultAzureCredential(), allow_preview=True)
openai = project.get_openai_client(agent_name="hosted-agent-py")   # needs allow_preview=True
response = openai.responses.create(input="Hello from Python")
```

**Key takeaway:** the same code that ran on 8088 locally is now behind a dedicated endpoint with its own Entra identity. You didn't write a Dockerfile, a Bicep template, or an auth handler.

**`azd provision` is optional.** `azd deploy` only needs the azd environment bound to a Foundry project. `./start.sh azd-env` does that for the existing project in your `.env` (from `AZURE_SUBSCRIPTION_ID`, `AZURE_RESOURCE_GROUP` and `FOUNDRY_PROJECT_ENDPOINT`, via `azd ai project add`; `azure.yaml` is left untouched). Use `azd provision` instead only if you want azd to create a new project and the `gpt-5.4-mini` deployment for you (2–5 minutes, and a new resource group).

---

## Lab 3 — Make sessions visible (8 min)

The agent has three tools that make the session visible:

- `save_note` writes to `$HOME`.
- `read_notes` reads it back.
- `session_info` reports the process start time (plus hostname and session id). The start time is the tell: it changes when a resumed session lands on new compute. The hostname is a fixed sandbox name, so don't rely on it.

```bash
cd python/client

# 1. Turn 1 on a named session: saves a note, reports its compute
python client.py invoke "Remember: the demo password is swordfish. Then tell me where you are running." --session demo-session

# 2. List sessions, then stop this one
python client.py sessions
python client.py stop demo-session

# 3. Same session ID again: new process start time, but the note is still there
python client.py invoke "What do you remember, and where are you running now?" --session demo-session

# 4. Clean up: terminates the sandbox for good
python client.py delete demo-session
```

| CLI command | SDK call |
|---|---|
| `invoke --session` | `openai.responses.create(input=..., extra_body={"agent_session_id": "demo-session"})` |
| `sessions` | `project.agents.list_sessions(agent_name)` |
| `stop` | `project.agents.stop_session(agent_name, session_id)` |
| `delete` | `project.agents.delete_session(agent_name, session_id)` |

**Fallback with only the Azure CLI:**

```bash
export FOUNDRY_PROJECT_ENDPOINT="https://<account>.services.ai.azure.com/api/projects/<project>"
./scripts/sessions.sh list hosted-agent-py
./scripts/sessions.sh stop hosted-agent-py demo-session
```

**Key takeaway:** stop ≠ delete. `:stop` keeps the filesystem and the session can be resumed; `DELETE` terminates the sandbox. Billing stops when compute stops. Lab 4 builds on that.

---

## Lab 4 — Right-size from evidence (7 min)

1. Open the linked Application Insights → **Investigate → Performance**.
2. Show CPU, available memory, request rate, and average duration.
3. Compare them against `container.resources` in `python/azure.yaml`.
4. Change `cpu` / `memory` → `azd deploy` → **new version**. Memory is always 2 GiB per vCPU.

The idle timeout is commented out in `python/azure.yaml`, under the agent service:

```yaml
sessionConfiguration:
  idleTimeoutSeconds: 14400   # 4 hours, the maximum. Default is 900 (15 min)
```

> Values above 3,600 need azd extension 1.0.0-beta.19+ (already required in `azure.yaml`).

**Key takeaway:** you're billed for allocation, not utilization, and idle time before suspension is billed too. So the idle timeout is a real money dial: 2 minutes minimises paid idle compute, 4 hours minimises cold starts.

---

## Lab 5 — Durable state (10 min, optional depth)

The answer to "where does my framework checkpoint live when the container dies?" The agent's `save_checkpoint` / `get_checkpoint` tools use the Foundry state store:

```python
from azure.ai.agentserver.core.storage import FoundryStateStore
from azure.identity.aio import DefaultAzureCredential

store = await FoundryStateStore.get_or_create(
    "checkpoints", credential=DefaultAzureCredential(), user_isolation=True)
await store.set_item("thread-42", {"phase": "awaiting-approval"}, tags={"source": "demo"})
item = await store.get_item("thread-42")     # .key / .value / .etag
```

> **Correction:** `tags` is a **mapping** (`{"k": "v"}`), not a list like `["demo"]`.

Try it against the **deployed** agent:

```bash
cd python
azd ai agent invoke "Save a checkpoint for thread-42 with phase awaiting-approval."
azd ai agent invoke "What is the checkpoint for thread-42?"
```

Limits to know: 1 MB per item, 30-day idle expiry by default, and ETag `If-Match` for read-modify-write.

> ⚠ **Must run deployed, not local.** Locally, the SDK silently uses a local fallback store with no user isolation, so the lab will behave differently.

---

## Lab 6 — Toolbox (10 min, optional depth)

```bash
cd python
azd ai toolbox show <toolbox-name> --output json
azd env set TOOLBOX_NAME <toolbox-name>
```

Then either:

- add `TOOLBOX_NAME=<toolbox-name>` to `python/hostedagent/.env` (local), or
- uncomment `TOOLBOX_NAME: ${TOOLBOX_NAME}` under `env:` in `python/azure.yaml` (deploy).

Then run:

```bash
azd ai agent run
azd ai agent invoke --local "List the tools you can use and briefly describe each one."
azd ai agent invoke --local "Use tool_search to find every tool in the toolbox and list their names."
```

`--local` only means the agent process runs on your machine. The toolbox itself stays in Foundry: at startup the agent connects to the toolbox's MCP endpoint in your project and pulls its tools from there, so a local run already uses the real toolbox. The same code does the same thing once deployed.

What you'll see depends on the toolbox:

- **Without `toolbox_search`:** the first prompt lists each toolbox tool (for example `web_search`, `code_interpreter`) next to the agent's own tools (`save_note`, `session_info`, ...).
- **With `toolbox_search`:** the toolbox exposes two generic tools, `tool_search` and `call_tool`, instead of every tool up front. The first prompt then lists those two, and the second prompt shows the actual toolbox tools found through search.

If neither prompt shows any toolbox tools, check that `TOOLBOX_NAME` is set in the `.env` the agent reads, and restart the agent.

In `main.py` the toolbox is one more tool next to the local ones:

```python
from agent_framework.foundry import FoundryToolbox   # Agent Framework 2.x location

if os.environ.get("TOOLBOX_NAME") or os.environ.get("TOOLBOX_ENDPOINT"):
    _use_legacy_mcp_handshake()   # workaround, see below
    # resolves FOUNDRY_PROJECT_ENDPOINT + TOOLBOX_NAME
    tools.append(FoundryToolbox(credential, approval_mode="never_require"))
```

Two settings in that snippet are there for the lab:

- **`_use_legacy_mcp_handshake()`** works around a toolbox bug (Dec 2026). The toolbox advertises MCP protocol 2026-07-28 but its tool list is missing fields that version requires, so the `mcp` package rejects it and no toolbox tool loads. The helper in `main.py` makes the client use the older 2025-11-25 handshake, which the toolbox handles correctly.
- **`approval_mode="never_require"`**: without it, `FoundryToolbox` asks the caller to approve each toolbox call unless the toolbox sets `require_approval` per tool. The lab clients don't answer approval requests, so web search would stop there. Remove the setting to enforce the toolbox's approval policy.

The toolbox MCP endpoint is:

```
https://<account>.services.ai.azure.com/api/projects/<project>/toolboxes/<toolbox>/mcp?api-version=v1
```

The agent authenticates with its own Entra identity (scope `https://ai.azure.com/.default`). Downstream API keys live on the project connection, never in agent code. That's the governance point.

**LangGraph alternative** (not used in this repo):

```bash
pip install "langchain-azure-ai[hosting]>=1.2.8"
```

```python
from langchain_azure_ai.tools import AzureAIProjectToolbox

toolbox = AzureAIProjectToolbox(toolbox_name="<toolbox-name>")
tools = await toolbox.get_tools()
```

Sample: `samples/python/hosted-agents/agent-framework/responses/04-foundry-toolbox`

---

## Lab 7 — Container-image path (15 min, only if asked)

Labs 1–2 use source deploy. Use this lab if someone asks, "but what about my own base image?"

```bash
cd python/hostedagent
# the trailing . is the build context (this folder, which holds the Dockerfile)
docker build --platform linux/amd64 -t <registry>.azurecr.io/hosted-agent-py:v1 .
az acr login --name <registry>
docker push <registry>.azurecr.io/hosted-agent-py:v1
```

The Dockerfile is `python:3.13-slim`, sets `PYTHONNOUSERSITE=1`, precompiles bytecode and exposes 8088.

Create a version that points at the image, then poll until it's `active`:

```bash
cd python/client
python client.py create-version <registry>.azurecr.io/hosted-agent-py:v1
python client.py version <n>
```

What it runs:

```python
agent = project.agents.create_version(
    agent_name="hosted-agent-py",
    definition=HostedAgentDefinition(
        protocol_versions=[ProtocolVersionRecord(
            protocol=AgentEndpointProtocol.RESPONSES, version="2.0.0")],
        cpu="1",
        memory="2Gi",
        container_configuration=ContainerConfiguration(
            image="<registry>.azurecr.io/hosted-agent-py:v1"),
        environment_variables={
            "AZURE_AI_MODEL_DEPLOYMENT_NAME": "gpt-5.4-mini",
            "PYTHONNOUSERSITE": "1",
        },
    ),
)
```

Two RBAC facts that trip people up:

- **You** need `Container Registry Repository Writer` / `AcrPush` to push.
- The **project managed identity** needs `Container Registry Repository Reader` to pull.

---

## Checklist

- [ ] `azd auth login` **and** `az login` both fresh (tokens expire)
- [ ] `PYTHONNOUSERSITE=1` set in `azure.yaml` *and* your VS Code launch config
- [ ] `.venv` activated in both terminals (agent and client)
- [ ] Nothing else holding port 8088
- [ ] Clean up with `azd down` when you're finished. **It deletes the whole resource group** if `azd` created the project.

---

## Known traps (Python)

| Trap | Fix |
|---|---|
| `ImportError: cannot import name 'ResponsesHostServer'` (or `FoundryToolbox`) from `agent_framework_foundry_hosting` | Agent Framework 2.x moved them: install `agent-framework-foundry-hosting-responses` and import both from `agent_framework.foundry` |
| `azd deploy`: `infrastructure has not been provisioned` | The azd environment isn't bound to a project yet. Set `AZURE_SUBSCRIPTION_ID` and `AZURE_RESOURCE_GROUP` in `hostedagent/.env`, then `./start.sh azd-env` (or run `azd provision` to create a new project) |
| `azd-env` warns that the azd env keeps a different `FOUNDRY_PROJECT_ENDPOINT` | An earlier `azd provision` created its own project. To use the one in `.env`: `azd env new <name>`, then `./start.sh azd-env`. Remove the provisioned project with `azd down -e <old-env>` (deletes its resource group) |
| `azd ai agent run` fails with KeyError / empty model | `azure.yaml` passes `${AZURE_AI_MODEL_DEPLOYMENT_NAME}` from the azd environment, which is empty until set. Run `./start.sh azd-env` to copy your `.env` into azd (the agent also falls back to `.env` on its own) |
| PowerShell says `azd` is not recognized after installing | Stale `PATH` in that terminal: reload it with the `$env:Path = ...` line in Lab 0 |
| `403 ... does not have permissions for .../agents/write` on the first chat | Your identity needs **Foundry User** (formerly Azure AI User) on the Foundry project. Both the Responses call and `AsAIAgent` need `agents/write`, even for a local run |
| 403 names an object id that isn't your `az login` account | `DefaultAzureCredential` picked another identity first (e.g. a VM managed identity). Set `AZURE_TOKEN_CREDENTIALS=dev` in the agent's `.env` (already in `.env.example`) |
| Python app won't start | `PYTHONNOUSERSITE=1` missing |
| Quickstart Python script deletes its own version in a `finally` block | Use the `azd` path or `client.py create-version` (no `finally`) |
| `set_item(..., tags=["demo"])` fails | `tags` is a mapping: `tags={"source": "demo"}` |
| `get_openai_client(agent_name=...)` raises `ValueError` | Construct `AIProjectClient(..., allow_preview=True)` |
| State store works locally, but isolation doesn't | Local runs use a fallback store; test Lab 5 deployed |
| `409 compute_not_ready` on a lifecycle PATCH | Compute isn't running; invoke once first |
| `session_quota_exceeded` / `regional_session_quota_exceeded` (429) | You hit the 1,000/2,000 concurrent-session cap |
| `subnet_exhausted` (429) | Delegated subnet too small: `/24` recommended, `/27` minimum |
| Agent works, then loses storage access after publishing | Publishing mints a **new** identity; reassign every role |
| Memory snapshots behave oddly | It's preview, and `$HOME` doesn't survive suspend; don't rely on it |
| Toolbox: `ValidationError ... ListToolsResult` (`cacheScope`, `resultType`, `ttlMs` missing) | The toolbox's MCP 2026-07-28 replies are incomplete; keep `_use_legacy_mcp_handshake()` in `main.py` (Lab 6) |
| Toolbox call returns `mcp_approval_request` and stops | `FoundryToolbox` requires approval by default; pass `approval_mode="never_require"` or set `require_approval` on the toolbox tool |

Sources and running order: see [Hands-On-Lab.md](Hands-On-Lab.md).
