# From Container to Conversation — Hosted Agents demo (Python + .NET)

Working code for the hands-on labs and the talk deck
[docs/From-Container-to-Conversation.pptx](docs/From-Container-to-Conversation.pptx).

**Pick your track:** [Python developer lab](docs/Hands-On-Lab-Python.md) · [.NET developer lab](docs/Hands-On-Lab-DotNet.md) · [Overview + presenter notes](docs/Hands-On-Lab.md)

The same agent is implemented twice, on **Microsoft Agent Framework** (latest releases, pinned):

| | Python | .NET |
|---|---|---|
| Agent | [python/hostedagent](python/hostedagent/main.py) | [dotnet/HostedAgent](dotnet/HostedAgent/Program.cs) |
| Lab CLI (invoke / sessions / versions) | [python/client](python/client/client.py) | [dotnet/Client](dotnet/Client/Program.cs) |
| azd project | [python/azure.yaml](python/azure.yaml) | [dotnet/azure.yaml](dotnet/azure.yaml) |
| Framework packages | `agent-framework-foundry 1.16.2`, `agent-framework-foundry-hosting 1.0.0b261112`, `azure-ai-projects 2.11.0` | Agent: `Microsoft.Agents.AI.Foundry.Hosting 1.28.0-preview.261106.1` (brings `Azure.AI.Projects 3.0.0-beta.5`). Client: `Azure.AI.Projects 3.0.0` |
| Runtime | Python 3.13 (`python_3_13`) | .NET 10 (`dotnet_10`). Builds with the .NET 10 or 11 SDK. |

The agent's tools are chosen to make the platform's behavior visible:

| Tool | Shows | Lab |
|---|---|---|
| `save_note` / `read_notes` | Writes to `$HOME`, which survives a session **stop → resume** | 3 |
| `session_info` | Hostname and process start time change after a resume, so you can see that the compute is new | 3 |
| `save_checkpoint` / `get_checkpoint` | Foundry durable **state store**, which outlives the session | 5 |
| Toolbox tools (when `TOOLBOX_NAME` is set) | One governed MCP endpoint | 6 |

The shared Azure CLI scripts are in [scripts/](scripts/) (`sessions.sh` / `sessions.ps1`).

---

## Lab 0 — Set up once

```bash
azd version        # >= 1.36.0
az version         # >= 2.80
python --version   # 3.13+   (Python track)
dotnet --version   # 10.x or 11.x SDK (.NET track)

azd auth login     # BOTH logins: the #1 cause of confusing failures later
az login
```

**Azure prerequisites**
- An existing Foundry project, where you have **Foundry Project Manager** at project scope. To create a new project you need **Owner** on the resource group.
- A deployed chat model. The azd projects here deploy `gpt-5.4-mini`.
- Application Insights connected to the project.
- For local runs, your own identity (via `az login`) needs **Foundry User** on the project so `DefaultAzureCredential` can call the model.

**Region.** Concurrent-session quota is 2,000 in Canada Central, East US 2, Japan East, North Central US, South Africa North, Southeast Asia and Sweden Central. Everywhere else it is 1,000.

**Install dependencies for your track:**

<table><tr><th>Python</th><th>.NET</th></tr><tr><td>

```bash
cd python/hostedagent
python -m venv .venv
# Windows: .venv\Scripts\activate
source .venv/bin/activate
pip install -r requirements.txt
```

</td><td>

```bash
cd dotnet
dotnet build HostedAgent.slnx
```

</td></tr></table>

---

## Lab 1 — Run the agent locally

Goal: prove the container contract before any cloud is involved.

### 1a. Create the project from the official template (optional — this repo already contains it)

Run these commands in an empty folder if you want to scaffold from scratch, the way the talk does it. The template URL is a **blob link to `azure.yaml`**, not the repo root.

<table><tr><th>Python</th><th>.NET</th></tr><tr><td>

```bash
mkdir foundry-lab-py && cd foundry-lab-py
azd ai agent init \
  --template "https://github.com/microsoft-foundry/foundry-samples/blob/main/samples/python/hosted-agents/agent-framework/responses/01-basic/azure.yaml" \
  --deploy-mode code \
  --src .
```
Then confirm `azure.yaml` has this under the agent service:
```yaml
env:
  PYTHONNOUSERSITE: "1"
```

</td><td>

```bash
mkdir foundry-lab-dotnet && cd foundry-lab-dotnet
azd ai agent init \
  --template "https://github.com/microsoft-foundry/foundry-samples/blob/main/samples/csharp/hosted-agents/agent-framework/hello-world/azure.yaml" \
  --deploy-mode code \
  --src .
```

</td></tr></table>

To use this repo instead, work from `python/` or `dotnet/`. Each one is a complete azd project.

### 1b. Run it

The quickest way is the start script in each language folder (`start.sh`, or `start.cmd` on Windows). On first run it creates `.env` from `.env.example` and stops so you can set `FOUNDRY_PROJECT_ENDPOINT` and `AZURE_AI_MODEL_DEPLOYMENT_NAME`.

| Command | What it does |
|---|---|
| `start` | **Agent + client.** Starts the agent on :8088 (new window on Windows, background on macOS/Linux), waits for `/readiness`, then opens an interactive chat against it. `exit` stops both. |
| `start agent` | Agent only. Add `azd` to run it through `azd ai agent run`. |
| `start client [command]` | Client only, against the **deployed** agent. No command = interactive chat; otherwise `invoke`, `sessions`, `stop`, `delete`, `create-version`, `version`. Add `--local` to target :8088 instead. |

```bash
cd python && ./start.sh      # or: cd dotnet && start.cmd
```

Or copy `.env.example` to `.env` yourself, then run the agent with azd (same command for both languages), or run it directly:

```bash
cd python          # or: cd dotnet
azd ai agent run   # builds, starts on :8088, opens the Agent Inspector
```

<table><tr><th>Python (without azd)</th><th>.NET (without azd)</th></tr><tr><td>

```bash
cd python/hostedagent
PYTHONNOUSERSITE=1 python main.py
```

</td><td>

```bash
cd dotnet/HostedAgent
dotnet run
```

</td></tr></table>

### 1c. Prove the contract by hand (same for both)

```bash
curl -sS -H "Content-Type: application/json" -X POST http://localhost:8088/responses \
  -d '{"input": "Write a haiku about deploying cloud applications.", "stream": false}'

curl -sS http://localhost:8088/readiness

# Try a tool: this writes to $HOME
curl -sS -H "Content-Type: application/json" -X POST http://localhost:8088/responses \
  -d '{"input": "Remember that my favourite colour is teal.", "stream": false}'
```

The whole container contract is port **8088**, a **`/responses`** route, and a **`/readiness`** route the protocol library provides for you. Python gets these from `ResponsesHostServer`, .NET from `AgentHost.CreateBuilder()` + `MapFoundryResponses()`. The code itself has nothing Foundry-specific.

If you get "Connection refused", something else is using port 8088. Check with `lsof -i :8088` on macOS/Linux, or `netstat -ano | findstr 8088` on Windows.

---

## Lab 2 — Deploy and invoke (same for both)

```bash
cd python          # or: cd dotnet
azd provision      # 2–5 min the first time; pre-provision before a live demo
azd deploy         # zips the source, Foundry builds the image remotely: no Dockerfile, no ACR push
azd ai agent invoke "Write a haiku about deploying cloud applications."

azd ai agent show --output table
azd ai agent monitor --follow
```

Then point the lab CLI at the deployed agent. Copy the client's `.env.example` to `.env` and set `FOUNDRY_PROJECT_ENDPOINT`. `AGENT_NAME` is already set to the right agent.

<table><tr><th>Python</th><th>.NET</th></tr><tr><td>

```bash
cd python/client
pip install -r requirements.txt
python client.py invoke "Hello from Python"
```

</td><td>

```bash
cd dotnet/Client
dotnet run -- invoke "Hello from .NET"
```

</td></tr></table>

---

## Lab 3 — Make sessions visible ← *the money demo*

1. **Turn 1 on a named session:** the agent writes a note into `$HOME` and reports its compute.
2. **List sessions**, then **stop** the session.
3. **Invoke again on the same session ID.** You get a new host and process start time, but the note is still there because `$HOME` was restored.

<table><tr><th>Python</th><th>.NET</th></tr><tr><td>

```bash
cd python/client
python client.py invoke "Remember: the demo password is swordfish. Then tell me where you are running." --session demo-1
python client.py sessions
python client.py stop demo-1
python client.py invoke "What do you remember, and where are you running now?" --session demo-1
python client.py delete demo-1     # terminates the sandbox for good
```

</td><td>

```bash
cd dotnet/Client
dotnet run -- invoke "Remember: the demo password is swordfish. Then tell me where you are running." --session demo-1
dotnet run -- sessions
dotnet run -- stop demo-1
dotnet run -- invoke "What do you remember, and where are you running now?" --session demo-1
dotnet run -- delete demo-1
```

</td></tr></table>

The same thing with only the Azure CLI (works for either agent):

```bash
export FOUNDRY_PROJECT_ENDPOINT="https://<account>.services.ai.azure.com/api/projects/<project>"
./scripts/sessions.sh list hosted-agent-py
./scripts/sessions.sh stop hosted-agent-py demo-1
# PowerShell: ./scripts/sessions.ps1 list hosted-agent-dotnet
```

**Say this out loud:** stop is not delete. `:stop` keeps the filesystem and the session can be resumed. `DELETE` terminates the sandbox. Billing stops when the compute stops.

> The lab notes say `StopSession` throws in .NET `Azure.AI.Projects.Agents 2.1.0-beta.4`. This repo uses **3.0.0** (GA), which has `StopSessionAsync`. Rehearse it once against your project. If it fails, fall back to the Python CLI or `scripts/sessions.*`.

---

## Lab 4 — Right-size from evidence (same for both)

1. Application Insights → **Investigate → Performance**: compare CPU, memory, request rate and duration against what the version declares.
2. Edit `container.resources` (`cpu` / `memory`) in `azure.yaml`. Memory is always 2 GiB per vCPU.
3. Optionally uncomment `sessionConfiguration.idleTimeoutSeconds`. The default is 900 seconds and the maximum is 14400 (4 hours). Values above 3600 need azd extension 1.0.0-beta.19+.
4. `azd deploy` creates a **new version**.

**Say this out loud:** you are billed for allocation, not utilization, and idle time before suspension is billed too. The idle timeout is the money dial.

---

## Lab 5 — Durable state (must run **deployed**)

Both agents already include `save_checkpoint` / `get_checkpoint`, backed by `FoundryStateStore` with `user_isolation=True`.

```bash
azd ai agent invoke "Save a checkpoint for thread-42 with phase awaiting-approval."
azd ai agent invoke "What is the checkpoint for thread-42?"
```

| | Python | .NET |
|---|---|---|
| API | `azure.ai.agentserver.core.storage.FoundryStateStore` | `Azure.AI.AgentServer.Core.Storage.FoundryStateStore` |
| Create | `await FoundryStateStore.get_or_create("checkpoints", credential=..., user_isolation=True)` | `await FoundryStateStore.GetOrCreateAsync("checkpoints", credential, endpoint, userIsolation: true)` |
| Write | `await store.set_item(key, {...}, tags={"source": "demo"})` | `await store.SetItemAsync(key, values, tags, default, false)` |

> **Correction to the lab notes:** `tags` is a **mapping** (`{"k": "v"}`), not a list.
>
> Running locally, the SDK uses a **local fallback store** with no user isolation, so the demo looks like it works but behaves differently. Demo this one on the deployed agent.

Limits: 1 MB per item, 30-day idle expiry by default, ETag `If-Match` for read-modify-write.

---

## Lab 6 — Toolbox

```bash
cd python          # or: cd dotnet
azd ai toolbox show <toolbox-name> --output json
azd env set TOOLBOX_NAME <toolbox-name>
# uncomment TOOLBOX_NAME under env: in azure.yaml (for deploy), and/or add it to the agent's .env (for local)
azd ai agent run
azd ai agent invoke --local "List the tools you can use and briefly describe each one."
```

| Python | .NET |
|---|---|
| `tools.append(FoundryToolbox(credential))`, which resolves `TOOLBOX_ENDPOINT` or `FOUNDRY_PROJECT_ENDPOINT` + `TOOLBOX_NAME` | `builder.Services.AddFoundryToolboxes(credential, toolboxName)`. Tools are injected per request by the hosting layer. |

Endpoint: `https://<account>.services.ai.azure.com/api/projects/<project>/toolboxes/<toolbox>/mcp?api-version=v1`. The agent authenticates with its own Entra identity (scope `https://ai.azure.com/.default`). Downstream keys live on project connections, never in agent code.

---

## Lab 7 — Container-image path (only if asked)

<table><tr><th>Python</th><th>.NET</th></tr><tr><td>

```bash
cd python/hostedagent
docker build --platform linux/amd64 -t <registry>.azurecr.io/hosted-agent-py:v1 .
```

</td><td>

```bash
cd dotnet/HostedAgent
docker build --platform linux/amd64 -t <registry>.azurecr.io/hosted-agent-dotnet:v1 .
```

</td></tr></table>

```bash
az acr login --name <registry>
docker push <registry>.azurecr.io/hosted-agent-<py|dotnet>:v1
```

Create a version that points at the image, then poll until `active`:

<table><tr><th>Python</th><th>.NET</th></tr><tr><td>

```bash
cd python/client
python client.py create-version <registry>.azurecr.io/hosted-agent-py:v1
python client.py version <n>
```

</td><td>

```bash
cd dotnet/Client
dotnet run -- create-version <registry>.azurecr.io/hosted-agent-dotnet:v1
dotnet run -- version <n>
```

</td></tr></table>

RBAC: **you** need `AcrPush` (or `Container Registry Repository Writer`) to push. The **project managed identity** needs `Container Registry Repository Reader` to pull.

---

## Before you walk on stage

- [ ] `azd auth login` **and** `az login` both fresh
- [ ] Both projects pre-provisioned, so you only run `azd deploy` live
- [ ] A second agent already deployed and warm, as the fallback for Lab 3
- [ ] `PYTHONNOUSERSITE=1` in `python/azure.yaml` (already there) *and* in your VS Code launch config
- [ ] Nothing else holding port 8088 (the Python and .NET agents both use it, so run one at a time)
- [ ] `azd down` ready afterwards. **It deletes the whole resource group** if azd created the project.

## Repo layout

```
docs/                         talk deck + hands-on lab runbook
python/
  start.sh / start.cmd        start [agent [azd]] | start client <command> [args]
  azure.yaml                  azd project (code deploy, python_3_13)
  hostedagent/                agent: main.py, pyproject.toml, requirements.txt, uv.lock, Dockerfile
  client/client.py            lab CLI: invoke / sessions / stop / delete / create-version / version
dotnet/
  start.sh / start.cmd        start [agent [azd]] | start client <command> [args]
  azure.yaml                  azd project (code deploy, dotnet_10)
  HostedAgent.slnx
  HostedAgent/                agent: Program.cs, HostedAgent.csproj, Dockerfile
  Client/                     lab CLI (HostedAgent.Client.csproj): same commands as the Python one
scripts/sessions.{sh,ps1}     Lab 3 with az rest only
```
