# From Container to Conversation — Hosted Agents demo (Python + .NET)

Working code for the hands-on labs of the talk *From Container to Conversation* on Microsoft Foundry Hosted Agents.

## Start here

| Step | Material |
|---|---|
| 1. Watch or read the talk | [Slide deck (PDF)](docs/From-Container-to-Conversation.pdf) |
| 2. Do the labs for your language | [Python lab](docs/Hands-On-Lab-Python.md) · [.NET lab](docs/Hands-On-Lab-DotNet.md) |
| 3. Check what you learned | [Knowledge check](docs/Knowledge-Check.md): 10 multiple-choice questions, answer key at the end |

[docs/Hands-On-Lab.md](docs/Hands-On-Lab.md) gives an overview of all seven labs, with timings and source links.

## What's here

The same agent is implemented twice, on **Microsoft Agent Framework** (latest releases, pinned):

| | Python | .NET |
|---|---|---|
| Agent | [python/hostedagent](python/hostedagent/main.py) | [dotnet/HostedAgent](dotnet/HostedAgent/Program.cs) |
| Lab CLI (chat / invoke / sessions / versions) | [python/client](python/client/client.py) | [dotnet/Client](dotnet/Client/Program.cs) |
| azd project | [python/azure.yaml](python/azure.yaml) | [dotnet/azure.yaml](dotnet/azure.yaml) |
| Framework packages | Agent: `agent-framework-foundry 2.1.0`, `agent-framework-foundry-hosting-responses 1.0.0rc2`. Client: `azure-ai-projects 2.12.1` | Agent: `Microsoft.Agents.AI.Foundry`, `.Foundry.Hosting` and `.Foundry.Hosting.Responses`, all `1.29.0-preview.261207.1`. Client: `Azure.AI.Projects 3.1.0` |
| Runtime | Python 3.13 (`python_3_13`) | .NET 10 (`dotnet_10`). Builds with the .NET 10 or 11 SDK. |

The agent's tools are chosen to make the platform's behavior visible:

| Tool | Shows |
|---|---|
| `save_note` / `read_notes` | Writes to `$HOME`, which survives a session **stop → resume** |
| `session_info` | The process start time changes after a resume, so you can see that the compute is new |
| `save_checkpoint` / `get_checkpoint` | Foundry durable **state store**, which outlives the session |
| Toolbox tools (when `TOOLBOX_NAME` is set) | One governed MCP endpoint |

## Quick start

Prerequisites, Azure roles and the full walkthrough are in your track's Lab 0 and Lab 1. The short version:

```bash
az login && azd auth login
cd python && ./start.sh        # or: cd dotnet && start.cmd   (Windows: start.cmd in either folder)
```

On first run the script creates `.env` from `.env.example` and stops so you can set `FOUNDRY_PROJECT_ENDPOINT` and `AZURE_AI_MODEL_DEPLOYMENT_NAME`.

| Command | What it does |
|---|---|
| `start` | **Agent + client.** Starts the agent on :8088, waits for `/readiness`, then opens an interactive chat against it. `exit` stops both. |
| `start agent [azd]` | Agent only. Add `azd` to run it through `azd ai agent run`. |
| `start azd-env` | Copies the endpoint and model from the agent's `.env` into an azd environment, so `azd ai agent run` / `azd deploy` use the same settings. No `azd provision` needed for an existing project. |
| `start client [command]` | Client only, against the **deployed** agent. Add `--local` to target :8088 instead. |

## Repo layout

```
docs/
  From-Container-to-Conversation.pdf   talk deck
  Hands-On-Lab.md                      lab overview: lab list, timings, sources
  Hands-On-Lab-Python.md               Python track
  Hands-On-Lab-DotNet.md               .NET track
  Knowledge-Check.md                   10-question quiz with answer key
python/
  start.sh / start.cmd        start | start agent [azd] | start client [command] [args]
  azure.yaml                  azd project (code deploy, python_3_13)
  hostedagent/                agent: main.py, pyproject.toml, requirements.txt, uv.lock, Dockerfile
  client/client.py            lab CLI: chat / invoke / sessions / stop / delete / create-version / version
dotnet/
  start.sh / start.cmd        start | start agent [azd] | start client [command] [args]
  azure.yaml                  azd project (code deploy, dotnet_10)
  HostedAgent.slnx
  HostedAgent/                agent: Program.cs, HostedAgent.csproj, Dockerfile
  Client/                     lab CLI (HostedAgent.Client.csproj): same commands as the Python one
scripts/sessions.{sh,ps1}     session list / stop / delete with az rest only
```

## Stay connected

**Udaiappa Ramachandran (Udai)**. Questions or feedback? Say hi on [LinkedIn](https://www.linkedin.com/in/udair), or find me at [udai.io](https://udai.io) and [uvons.com](https://uvons.com). For more talks like this one, join the [Nashua User Group on Meetup](https://www.meetup.com/nashuaug).
