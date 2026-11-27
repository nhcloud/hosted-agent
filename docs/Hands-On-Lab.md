# Hands-on lab — From Container to Conversation

A practice runbook for the Foundry Hosted Agents talk. The labs come in two self-contained tracks. Pick yours and follow it from top to bottom:

| Track | Lab file | Code |
|---|---|---|
| **Python developer** | [Hands-On-Lab-Python.md](Hands-On-Lab-Python.md) | [python/](../python/) |
| **.NET developer** | [Hands-On-Lab-DotNet.md](Hands-On-Lab-DotNet.md) | [dotnet/](../dotnet/) |

Both tracks build the same agent on **Microsoft Agent Framework** and cover the same seven labs:

| Lab | Topic | Time | Notes |
|---|---|---|---|
| 0 | Set up once | 30 min | Do this days before |
| 1 | Run an agent locally: the :8088 container contract | 10 min | Live demo |
| 2 | Deploy and invoke with `azd` | 10 min | Live demo |
| 3 | Make sessions visible: list / stop / resume | 8 min | **The money demo** |
| 4 | Right-size from evidence: CPU, memory, idle timeout | 7 min | Live demo |
| 5 | Durable state store | 10 min | Optional; must run deployed |
| 6 | Toolbox | 10 min | Optional |
| 7 | Container-image path | 15 min | Only if asked |

The shared Azure CLI scripts for Lab 3 are in [scripts/](../scripts/) and work for either agent.

---

## Demo running order for a 45-minute slot (presenter)

Pick **one** track for the live demo and mention that the other one is in the repo.

| Time | What | Slides |
|---|---|---|
| 0:00 | Open on the problem | 1–2 |
| 0:05 | Responsibility split, architecture | 3–4 |
| 0:12 | **Lab 1 live** — local run, curl 8088 | 10 |
| 0:17 | Vocabulary, protocols | 5–6 |
| 0:23 | **Lab 2 live** — `azd deploy` + invoke | 10 |
| 0:28 | Sessions & state | 7 |
| 0:31 | **Lab 3 live** — list / stop / resume | 7 |
| 0:36 | Identity, Toolbox | 8–9 |
| 0:41 | Cost + right-sizing, newer capabilities | 12, 14 |
| 0:44 | Takeaway, Q&A | 16–17 |

Drop Labs 5–7 for time. Keep Lab 3; it's the one that makes sessions click.

**Presenter extras** (on top of the checklist in your track file):

- [ ] Terminal font at 18pt+, light theme
- [ ] Screen recording of Labs 1–3 on disk, ready to play if the wifi dies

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
