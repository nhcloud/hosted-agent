# Hands-on lab (.NET) — From Container to Conversation

The .NET track for the Foundry Hosted Agents labs. The Python developer track is in [Hands-On-Lab-Python.md](Hands-On-Lab-Python.md).

Seven labs: about 2 hours the first time, about 25 minutes once you know them. Labs 1–4 are the core; 5–7 are optional depth.

| | |
|---|---|
| Your agent | [dotnet/HostedAgent/Program.cs](../dotnet/HostedAgent/Program.cs) |
| Your lab CLI | [dotnet/Client/Program.cs](../dotnet/Client/Program.cs) |
| Your azd project | [dotnet/azure.yaml](../dotnet/azure.yaml) |
| Solution | `dotnet/HostedAgent.slnx` |
| Agent name | `hosted-agent-dotnet` |
| Runtime | .NET 10 (`dotnet_10`); builds with the .NET 10 or 11 SDK |
| Framework | Microsoft Agent Framework: `Microsoft.Agents.AI.Foundry`, `.Foundry.Hosting` and `.Foundry.Hosting.Responses`, all `1.29.0-preview.261207.1` |
| Management SDK | Client: `Azure.AI.Projects 3.1.0`, `Azure.AI.Extensions.OpenAI 3.1.0`. The agent uses the `Azure.AI.Projects` that `Microsoft.Agents.AI.Foundry` brings; don't pin it (see Known traps) |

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
dotnet --version   # 10.x or 11.x SDK
```

> The agent targets `net10.0` because Foundry's hosted code runtime is `dotnet_10`. A .NET 11 SDK builds it fine; you need the .NET 10 runtime to run it locally.

**Authenticate both CLIs.** Skipping one is the #1 cause of a confusing failure later:

```bash
azd auth login
az login
```

**Azure prerequisites**

- An existing Foundry project → you need **Foundry Project Manager** at project scope.
- Creating a new project → you need **Owner** at resource group scope.
- A deployed chat model in that project. `dotnet/azure.yaml` deploys `gpt-5.4-mini`.
- Application Insights connected to the project.
- For local runs, your own identity needs **Foundry User** on the project so `DefaultAzureCredential` can call the model.

> **No credentials in `.env` by default.** `DefaultAzureCredential` signs in as you via `az login` / `azd auth login` locally. Hosted, the agent signs in as its own Entra agent identity. For CI or headless use, set `AZURE_TENANT_ID` / `AZURE_CLIENT_ID` / `AZURE_CLIENT_SECRET` (a service principal) in the **client's** `.env`. Never put them in `azure.yaml`.

> **Role rename:** Foundry User / Owner / Account Owner / Project Manager were formerly Azure AI User / Owner / Account Owner / Project Manager. Role IDs didn't change.

**Build once**

```bash
cd dotnet
dotnet build HostedAgent.slnx      # restores Agent Framework 1.29 (agent) + Azure.AI.Projects 3.1.0 (client)
```

**Region.** Concurrent-session quota is 2,000 in Canada Central, East US 2, Japan East, North Central US, South Africa North, Southeast Asia and Sweden Central, and 1,000 everywhere else.

---

## Lab 1 — Run an agent locally (10 min)

The goal: prove the container contract before any cloud is involved.

### 1a. Create the project (optional — the repo already has it)

To show scaffolding from scratch, run this in an empty folder:

```bash
mkdir foundry-lab-dotnet && cd foundry-lab-dotnet

azd ai agent init \
  --template "https://github.com/microsoft-foundry/foundry-samples/blob/main/samples/csharp/hosted-agents/agent-framework/hello-world/azure.yaml" \
  --deploy-mode code \
  --src .
```

Note that the template URL is a **blob link to `azure.yaml`**, not the repo root. For code deploy, the `*.csproj` must sit at the root of the agent's source folder.

### 1b. Configure

```bash
cd dotnet/HostedAgent
cp .env.example .env     # set FOUNDRY_PROJECT_ENDPOINT and AZURE_AI_MODEL_DEPLOYMENT_NAME
```

Also set `AZURE_SUBSCRIPTION_ID` and `AZURE_RESOURCE_GROUP` (where that project lives) if you'll deploy to this existing project in Lab 2. The agent ignores them; `start.cmd azd-env` uses them so `azd deploy` works without `azd provision`.

`DotNetEnv` loads `.env` at startup; real environment variables win.

### 1c. Run

Quickest: use the start script (`start.cmd` on Windows, `./start.sh` on macOS/Linux/Git Bash). On first run it creates `.env` from `.env.example` and stops so you can fill it in.

```bash
cd dotnet
start.cmd              # agent + client: starts the agent in a new window, waits for /readiness,
                       # then opens an interactive chat against http://localhost:8088.
                       # Type 'exit' to quit; the agent is stopped for you.
start.cmd agent        # agent only (then use curl, below)
start.cmd agent azd    # agent only, via `azd ai agent run` (Agent Inspector); syncs .env into azd first
start.cmd azd-env      # copy .env settings into an azd environment (no provisioning)
start.cmd client       # client only: chat with the DEPLOYED agent (after Lab 2)
```

In the chat, try "Remember that my favourite colour is teal." then "Where are you running?".

With azd:

```bash
cd dotnet
start.cmd azd-env    # once: copies FOUNDRY_PROJECT_ENDPOINT + AZURE_AI_MODEL_DEPLOYMENT_NAME from HostedAgent/.env into azd
azd ai agent run
```

`azd ai agent run` passes the `env:` block in `azure.yaml` to the agent, and those values come from the **azd environment**, not `.env`. `start.cmd azd-env` creates that environment (named after the agent) if there isn't one and fills it from your `.env`, so there's one source of truth and no `azd provision` needed. It never overwrites a value already in the azd environment (for example one written by `azd provision`); if the two disagree it prints a warning, and azd uses the azd value. (If you skip it, the agent still falls back to `.env`.)

This builds the project, starts the app and opens the **Agent Inspector**.

Or directly:

```bash
cd dotnet/HostedAgent
dotnet run
```

Either way the agent listens on `http://localhost:8088/`. The lines that make it a hosted agent are:

```csharp
var builder = AgentHost.CreateBuilder(args);          // Kestrel on 8088, GET /readiness, OpenTelemetry
builder.WebApplicationBuilder.AddFoundryResponses(agent);   // agent = AIProjectClient.AsAIAgent(...)
builder.RegisterProtocol("responses", e => e.MapFoundryResponses());   // POST /responses
builder.Build().Run();
```

### 1d. Prove the contract by hand

In a second terminal:

```bash
curl -sS -H "Content-Type: application/json" -X POST http://localhost:8088/responses \
  -d '{"input": "Write a haiku about deploying cloud applications.", "stream": false}'

curl -sS http://localhost:8088/readiness
```

PowerShell users: use `curl.exe` (not the `curl` alias), or use `Invoke-RestMethod`.

**Key takeaway:** this is the whole container contract: port 8088, a `/responses` route, and a `/readiness` route the protocol library gives you for free. There's nothing Foundry-specific in the code yet.

**If it fails:** "Connection refused" means something else owns 8088. Check with `netstat -ano | findstr 8088`, or on macOS/Linux `lsof -i :8088`.

---

## Lab 2 — Deploy and invoke (10 min)

Deploy into the Foundry project and model already in your `HostedAgent/.env`:

```bash
cd dotnet
start.cmd azd-env       # skip if you already ran it in Lab 1
azd deploy
azd ai agent invoke "Write a haiku about deploying cloud applications."
```

`azd deploy` zips the source (`HostedAgent.csproj`, `Program.cs`), uploads it, and Foundry builds the image remotely with `remoteBuild: true`. There's no local Docker and no ACR push.

Watch it come up:

```bash
azd ai agent show --output table
azd ai agent monitor --follow
```

**Call it from code:**

```bash
cd dotnet/Client
cp .env.example .env     # set FOUNDRY_PROJECT_ENDPOINT; AGENT_NAME is already hosted-agent-dotnet
dotnet run -- invoke "Hello from .NET"
```

Or from `dotnet/` with the start script (creates `.env` on first run). Every client command in Labs 3 and 7 works the same way:

```bash
cd dotnet
start.cmd client                                 # interactive chat; prints its session id
start.cmd client invoke "Hello from .NET"        # macOS/Linux/Git Bash: ./start.sh client ...
start.cmd client sessions
```

Under the hood:

```csharp
var project = new AIProjectClient(endpoint, new DefaultAzureCredential());
ResponsesClient responses = project.ProjectOpenAIClient
    .GetProjectResponsesClientForAgentEndpoint("hosted-agent-dotnet");   // preview: AAIP002
var options = new CreateResponseOptions { InputItems = { ResponseItem.CreateUserMessageItem("Hello from .NET") } };
ResponseResult result = await responses.CreateResponseAsync(options);
Console.WriteLine(result.GetOutputText());
```

**Key takeaway:** the same code that ran on 8088 locally is now behind a dedicated endpoint with its own Entra identity. You didn't write a Dockerfile, a Bicep template, or an auth handler.

**`azd provision` is optional.** `azd deploy` only needs the azd environment bound to a Foundry project. `start.cmd azd-env` does that for the existing project in your `.env` (from `AZURE_SUBSCRIPTION_ID`, `AZURE_RESOURCE_GROUP` and `FOUNDRY_PROJECT_ENDPOINT`, via `azd ai project add`; `azure.yaml` is left untouched). Use `azd provision` instead only if you want azd to create a new project and the `gpt-5.4-mini` deployment for you (2–5 minutes, and a new resource group).

---

## Lab 3 — Make sessions visible (8 min)

The agent has three tools that make the session visible:

- `save_note` writes to `$HOME`.
- `read_notes` reads it back.
- `session_info` reports the process start time (plus hostname and session id). The start time is the tell: it changes when a resumed session lands on new compute. The hostname is a fixed sandbox name, so don't rely on it.

```bash
cd dotnet/Client

# 1. Turn 1 on a named session: saves a note, reports its compute
dotnet run -- invoke "Remember: the demo password is swordfish. Then tell me where you are running." --session demo-session

# 2. List sessions, then stop this one
dotnet run -- sessions
dotnet run -- stop demo-session

# 3. Same session ID again: new process start time, but the note is still there
dotnet run -- invoke "What do you remember, and where are you running now?" --session demo-session

# 4. Clean up: terminates the sandbox for good
dotnet run -- delete demo-session
```

| CLI command | SDK call |
|---|---|
| `invoke --session` | `options.SessionId = "demo-session"` on `CreateResponseOptions` (preview: `SCME0001`) |
| `sessions` | `project.AgentAdministrationClient.GetSessionsAsync(agentName)` |
| `stop` | `project.AgentAdministrationClient.StopSessionAsync(agentName, sessionId)` |
| `delete` | `project.AgentAdministrationClient.DeleteSessionAsync(agentName, sessionId)` |

> ⚠ `StopSession` was seen to throw at runtime in `Azure.AI.Projects.Agents 2.1.0-beta.4`. This repo uses **3.0.0**. If the stop misbehaves against your project, use the Azure CLI fallback below.

**Fallback with only the Azure CLI (PowerShell):**

```powershell
$env:FOUNDRY_PROJECT_ENDPOINT = "https://<account>.services.ai.azure.com/api/projects/<project>"
./scripts/sessions.ps1 list hosted-agent-dotnet
./scripts/sessions.ps1 stop hosted-agent-dotnet demo-session
```

(bash: `./scripts/sessions.sh list hosted-agent-dotnet`)

**Key takeaway:** stop ≠ delete. `:stop` keeps the filesystem and the session can be resumed; `DELETE` terminates the sandbox. Billing stops when compute stops. Lab 4 builds on that.

---

## Lab 4 — Right-size from evidence (7 min)

1. Open the linked Application Insights → **Investigate → Performance**.
2. Show CPU, available memory, request rate, and average duration.
3. Compare them against `container.resources` in `dotnet/azure.yaml`.
4. Change `cpu` / `memory` → `azd deploy` → **new version**. Memory is always 2 GiB per vCPU.

The idle timeout is commented out in `dotnet/azure.yaml`, under the agent service:

```yaml
sessionConfiguration:
  idleTimeoutSeconds: 14400   # 4 hours, the maximum. Default is 900 (15 min)
```

> Values above 3,600 need azd extension 1.0.0-beta.19+ (already required in `azure.yaml`).

If you create versions from code instead (Lab 7), the same setting is `HostedAgentDefinition.SessionConfiguration`.

**Key takeaway:** you're billed for allocation, not utilization, and idle time before suspension is billed too. So the idle timeout is a real money dial: 2 minutes minimises paid idle compute, 4 hours minimises cold starts.

---

## Lab 5 — Durable state (10 min, optional depth)

The answer to "where does my framework checkpoint live when the container dies?" The agent's `save_checkpoint` / `get_checkpoint` tools use the Foundry state store:

```csharp
using Azure.AI.AgentServer.Core.Storage;

var store = await FoundryStateStore.GetOrCreateAsync(
    "checkpoints", credential, projectEndpoint, userIsolation: true);

await store.SetItemAsync("thread-42",
    new Dictionary<string, BinaryData> { ["phase"] = BinaryData.FromObjectAsJson("awaiting-approval") },
    new Dictionary<string, string> { ["source"] = "demo" },   // tags
    default,                                                   // ifMatch (ETag)
    false);                                                    // requireExists

StateStoreItem? item = await store.GetItemAsync("thread-42");  // .Key / .Value / .Etag
```

Try it against the **deployed** agent:

```bash
cd dotnet
azd ai agent invoke "Save a checkpoint for thread-42 with phase awaiting-approval."
azd ai agent invoke "What is the checkpoint for thread-42?"
```

Limits to know: 1 MB per item, 30-day idle expiry by default, and ETag `If-Match` for read-modify-write (pass the item's `Etag` as `ifMatch`).

> ⚠ **Must run deployed, not local.** Locally, the SDK silently uses a local fallback store with no user isolation, so the lab will behave differently.

---

## Lab 6 — Toolbox (10 min, optional depth)

```bash
cd dotnet
azd ai toolbox show <toolbox-name> --output json
azd env set TOOLBOX_NAME <toolbox-name>
```

Then either:

- add `TOOLBOX_NAME=<toolbox-name>` to `dotnet/HostedAgent/.env` (local), or
- uncomment `TOOLBOX_NAME: ${TOOLBOX_NAME}` under `env:` in `dotnet/azure.yaml` (deploy).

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

In `Program.cs` the hosting layer connects to the toolbox at startup and injects its tools into every request. Tool calls are brokered by Foundry; the agent doesn't execute them locally.

```csharp
#pragma warning disable OPENAI001   // Foundry Toolbox hosting APIs are experimental

if (!string.IsNullOrWhiteSpace(toolboxName))
{
    builder.Services.AddFoundryToolboxService(credential, toolboxName);   // 1.28 name: AddFoundryToolboxes
}
```

The toolbox MCP endpoint is:

```
https://<account>.services.ai.azure.com/api/projects/<project>/toolboxes/<toolbox>/mcp?api-version=v1
```

The agent authenticates with its own Entra identity (scope `https://ai.azure.com/.default`). Downstream API keys live on the project connection, never in agent code. That's the governance point.

Sample: `samples/csharp/hosted-agents/agent-framework/foundry-toolbox-server-side`

---

## Lab 7 — Container-image path (15 min, only if asked)

Labs 1–2 use source deploy. Use this lab if someone asks, "but what about my own base image?"

```bash
cd dotnet/HostedAgent
# the trailing . is the build context (this folder, which holds the Dockerfile)
docker build --platform linux/amd64 -t <registry>.azurecr.io/hosted-agent-dotnet:v1 .
az acr login --name <registry>
docker push <registry>.azurecr.io/hosted-agent-dotnet:v1
```

The Dockerfile is a multi-stage build: `sdk:10.0-alpine` → `aspnet:10.0-alpine`, published ReadyToRun for faster cold starts, exposing 8088.

Create a version that points at the image, then poll until it's `active`:

```bash
cd dotnet/Client
dotnet run -- create-version <registry>.azurecr.io/hosted-agent-dotnet:v1
dotnet run -- version <n>
```

What it runs:

```csharp
var definition = new HostedAgentDefinition(
    [new ProtocolVersionRecord(ProjectsAgentProtocol.Responses, "2.0.0")],
    cpu: "1",
    memory: "2Gi")
{
    ContainerConfiguration = new ContainerConfiguration("<registry>.azurecr.io/hosted-agent-dotnet:v1"),
};
definition.EnvironmentVariables["AZURE_AI_MODEL_DEPLOYMENT_NAME"] = "gpt-5.4-mini";

ProjectsAgentVersion created = await project.AgentAdministrationClient.CreateAgentVersionAsync(
    "hosted-agent-dotnet", new ProjectsAgentVersionCreationOptions(definition));
```

Two RBAC facts that trip people up:

- **You** need `Container Registry Repository Writer` / `AcrPush` to push.
- The **project managed identity** needs `Container Registry Repository Reader` to pull.

---

## Checklist

- [ ] `azd auth login` **and** `az login` both fresh (tokens expire)
- [ ] `dotnet build HostedAgent.slnx` done once, so the first `dotnet run` isn't slow
- [ ] Nothing else holding port 8088
- [ ] Clean up with `azd down` when you're finished. **It deletes the whole resource group** if `azd` created the project.

---

## Known traps (.NET)

| Trap | Fix |
|---|---|
| Deployed agent: `session_not_ready` (424); logs show `AddResponsesServer(IServiceCollection) cannot be used in a hosted Foundry environment` | Register on the host builder: `builder.WebApplicationBuilder.AddFoundryResponses(agent)`, not `builder.Services.AddFoundryResponses(agent)`. The services overload works locally and only fails once hosted. Find it with `azd ai agent monitor -s <session-id>` |
| `azd deploy`: `infrastructure has not been provisioned` | The azd environment isn't bound to a project yet. Set `AZURE_SUBSCRIPTION_ID` and `AZURE_RESOURCE_GROUP` in `HostedAgent/.env`, then `start.cmd azd-env` (or run `azd provision` to create a new project) |
| `azd-env` warns that the azd env keeps a different `FOUNDRY_PROJECT_ENDPOINT` | An earlier `azd provision` created its own project. To use the one in `.env`: `azd env new <name>`, then `start.cmd azd-env`. Remove the provisioned project with `azd down -e <old-env>` (deletes its resource group) |
| `azd ai agent run` fails with `Argument is whitespace (Parameter 'model')` | `azure.yaml` passes `${AZURE_AI_MODEL_DEPLOYMENT_NAME}` from the azd environment, which is empty until set. Run `start.cmd azd-env` to copy your `.env` into azd (the agent also falls back to `.env` on its own) |
| PowerShell says `azd` is not recognized after installing | Stale `PATH` in that terminal: reload it with the `$env:Path = ...` line in Lab 0 |
| `403 ... does not have permissions for .../agents/write` on the first chat | Your identity needs **Foundry User** (formerly Azure AI User) on the Foundry project. Both the Responses call and `AsAIAgent` need `agents/write`, even for a local run |
| 403 names an object id that isn't your `az login` account | `DefaultAzureCredential` picked another identity first (e.g. a VM managed identity). Set `AZURE_TOKEN_CREDENTIALS=dev` in the agent's `.env` (already in `.env.example`) |
| Agent fails with `Method not found: ... ResponsesClient.CreateResponseStreamingAsync` | Package version clash. Don't add an explicit `Azure.AI.Projects` or `OpenAI` reference to the agent project; let `Microsoft.Agents.AI.Foundry` bring the versions it was built against, and keep the three `Microsoft.Agents.AI.Foundry*` packages on the same version |
| Quickstart C# sample imports `Azure.AI.Extensions.OpenAI` but never adds the package | `dotnet add package Azure.AI.Extensions.OpenAI` (already in `HostedAgent.Client.csproj`) |
| Build errors `AAIP002` / `SCME0001` / `OPENAI001` | Preview APIs; suppress with `#pragma warning disable` (done in this repo) |
| `StopSession` throws | Seen on `2.1.0-beta.4`. The repo uses `3.0.0`; if it still fails, use `scripts/sessions.ps1` |
| Agent won't run locally: framework not found | Install the .NET 10 runtime; the agent targets `net10.0` even with an 11 SDK |
| State store works locally, but isolation doesn't | Local runs use a fallback store; test Lab 5 deployed |
| `409 compute_not_ready` on a lifecycle PATCH | Compute isn't running; invoke once first |
| `session_quota_exceeded` / `regional_session_quota_exceeded` (429) | You hit the 1,000/2,000 concurrent-session cap |
| `subnet_exhausted` (429) | Delegated subnet too small: `/24` recommended, `/27` minimum |
| Agent works, then loses storage access after publishing | Publishing mints a **new** identity; reassign every role |
| Memory snapshots behave oddly | It's preview, and `$HOME` doesn't survive suspend; don't rely on it |
| Toolbox `web_search` fails: `Cannot insert the values of 'TypeInfoResolver' or 'TypeInfoResolverChain'` | `ModelContextProtocol` 2.4.0 (from Agent Framework 1.29) can't read embedded-resource results; the agent project pins 2.5.0 |

Sources and running order: see [Hands-On-Lab.md](Hands-On-Lab.md).
