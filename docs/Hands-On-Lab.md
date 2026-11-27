# Hands-on lab — From Container to Conversation

Hands-on labs for Microsoft Foundry Hosted Agents. The labs come in two self-contained tracks. Pick yours and follow it from top to bottom:

| Track | Lab file | Code |
|---|---|---|
| **Python developer** | [Hands-On-Lab-Python.md](Hands-On-Lab-Python.md) | [python/](../python/) |
| **.NET developer** | [Hands-On-Lab-DotNet.md](Hands-On-Lab-DotNet.md) | [dotnet/](../dotnet/) |

Both tracks build the same agent on **Microsoft Agent Framework** and cover the same seven labs:

| Lab | Topic | Time | Notes |
|---|---|---|---|
| 0 | Set up once | 30 min | Do this before the other labs |
| 1 | Run an agent locally: the :8088 container contract | 10 min | Core |
| 2 | Deploy and invoke with `azd` | 10 min | Core |
| 3 | Make sessions visible: list / stop / resume | 8 min | Core: the lab that makes sessions click |
| 4 | Right-size from evidence: CPU, memory, idle timeout | 7 min | Core |
| 5 | Durable state store | 10 min | Optional; must run deployed |
| 6 | Toolbox | 10 min | Optional |
| 7 | Container-image path | 15 min | Optional |

Short on time? Do Labs 0–4 and come back to 5–7 later.

The shared Azure CLI scripts for Lab 3 are in [scripts/](../scripts/) and work for either agent.

Background for the labs is in the [slide deck](From-Container-to-Conversation.pdf). When you're done, test yourself with the [knowledge check](Knowledge-Check.md).

---

## Source material

- Quickstart: `learn.microsoft.com/azure/foundry/agents/quickstarts/quickstart-hosted-agent`
- Deploy with the SDK: `learn.microsoft.com/azure/foundry/agents/how-to/deploy-hosted-agent`
- Manage sessions: `learn.microsoft.com/azure/foundry/agents/how-to/manage-hosted-sessions`
- Session compute: `learn.microsoft.com/azure/foundry/agents/how-to/manage-hosted-agent-compute`
- State store: `learn.microsoft.com/azure/foundry/agents/concepts/agent-state-store`
- Toolbox from a hosted agent: `learn.microsoft.com/azure/foundry/agents/how-to/tools/use-toolbox-hosted-agent`
- Limits and quotas: `learn.microsoft.com/azure/foundry/agents/concepts/limits-quotas-regions`
- Python samples: `github.com/microsoft-foundry/foundry-samples/tree/main/samples/python/hosted-agents`
- C# samples: `github.com/microsoft-foundry/foundry-samples/tree/main/samples/csharp/hosted-agents`
