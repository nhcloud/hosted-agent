# Knowledge check — From Container to Conversation

Ten questions on Microsoft Foundry Hosted Agents. One correct answer each. Answer key with explanations starts on the last page.

---

### 1. Your team has an existing service that receives webhooks from a third-party ticketing system in a bespoke JSON format. You want a Hosted agent to process them. Which protocol should you expose?

- **A.** Responses — it's the default, and you can map the webhook payload into an OpenAI-compatible request first
- **B.** Invocations — it accepts arbitrary JSON on a schema you define
- **C.** Invocations over WebSocket — webhooks are long-lived connections
- **D.** The Activity protocol — it's designed for inbound events from external systems

---

### 2. A colleague says: "The session ID and the conversation ID are the same thing with two names." What's wrong with that?

- **A.** Nothing — they're aliases, and the API accepts either one
- **B.** A session is the durable record of messages; a conversation is the compute that processes them
- **C.** A session is compute plus a filesystem; a conversation is durable history stored independently of compute
- **D.** Conversations only exist for the Responses protocol, so the terms apply to different agents

---

### 3. What is the configurable idle-timeout range for a Hosted agent session, and what is the default?

- **A.** 5 to 60 minutes, default 15 minutes
- **B.** 2 minutes to 4 hours, default 15 minutes
- **C.** 1 to 30 minutes, default 5 minutes
- **D.** It isn't configurable — the platform always uses 20 minutes

---

### 4. Your agent is allocated 2 vCPU and 4 GiB. During a quiet hour it handles two short requests and then sits idle until it suspends. What are you billed for?

- **A.** Only the CPU and memory actually consumed while the two requests were executing
- **B.** Nothing — scale-to-zero means an idle session is free
- **C.** The full 2 vCPU / 4 GiB allocation for the whole time compute ran, including the idle period before suspension
- **D.** A flat per-session fee, independent of the size you allocated

---

### 5. You've run a representative load test. Application Insights shows CPU peaking at a sustained 85% of what you allocated. What does the guidance say to do?

- **A.** Nothing — anything below 100% is healthy headroom
- **B.** Raise CPU or memory in the next agent version, then retest
- **C.** Add replicas until the per-replica peak drops below 70%
- **D.** Edit the running version's CPU allocation in place

---

### 6. You want to roll out a new agent version to 10% of traffic before committing. How do you do it?

- **A.** Set two FixedRatio rules, 10% and 90%, on the version selector
- **B.** Use a draft version, which automatically receives a 10% traffic share
- **C.** You can't do it inside one endpoint — route a share of traffic to a second agent, or split in front of the endpoint
- **D.** Set `traffic_percentage: 10` and the platform sends the rest to the previously active version

---

### 7. An agent has been working fine in development, reading from a storage account. You publish it as an agent application and it immediately starts failing with authorization errors. What is the most likely cause?

- **A.** Published agents can't reach storage accounts — you need a private endpoint
- **B.** Publishing created a new agent identity, and the role assignments didn't carry over
- **C.** The project managed identity lost its Container Registry Repository Reader role
- **D.** Published agents require API keys instead of RBAC

---

### 8. Which of these is **not** part of the Hosted agent container contract?

- **A.** The image must be built for linux/amd64 (x86_64)
- **B.** The container serves traffic on port 8088
- **C.** The container must expose a `/healthz` endpoint that you implement yourself
- **D.** The protocol libraries expose `/readiness` for platform health checks

---

### 9. A session is holding a large working set in `$HOME` and you want to free the compute but keep that state so the user can pick up tomorrow. Which call?

- **A.** `DELETE` the session — the filesystem is retained for 30 days either way
- **B.** `:stop` the session — it releases compute, keeps the filesystem, and the session can resume
- **C.** Let it idle out — there is no explicit call to release compute early
- **D.** Reduce the version's CPU allocation, which resizes the running session

---

### 10. Six months into production, your security team mandates that the agent must reach a database over a private network with no public egress. The Foundry account was created without VNet injection. What do you tell them?

- **A.** Add the VNet configuration to the Foundry account, then redeploy the agent version
- **B.** Enable private networking on the agent version — it's a per-version setting
- **C.** VNet injection has to be configured when the Foundry account is created; this needs a new account
- **D.** Private networking isn't supported for Hosted agents at all

---

<div style="page-break-after: always;"></div>

## Answer key

**1 — B. Invocations.**
Invocations accepts arbitrary JSON on `/invocations` with a schema you define, which is exactly the webhook-receiver case. Responses would mean writing a translation layer for no benefit. The WebSocket variant is for real-time bidirectional streaming, mainly voice. Activity is for Teams and Microsoft 365 channels, not arbitrary third-party systems.

**2 — C.**
A session is compute plus a persistent filesystem (`$HOME`, `/files`). A conversation is the durable record of messages, tool calls and outputs, stored in Foundry independently of any compute. One session can span many turns of a conversation, and a conversation stays readable long after its compute is gone. Conflating them is the single most common early mistake.

**3 — B. 2 minutes to 4 hours, default 15 minutes.**
Set as `idle_timeout_seconds` (120–14,400) on the agent version. *A was correct until recently — the range widened, so check this one if you're working from older notes.*

**4 — C.**
Billing is on **allocation, not utilization**: you pay for the CPU and memory the version declares, for as long as its compute runs — and idle time before suspension is billed. This is why the idle timeout is the real cost dial rather than a convenience setting. Once suspended, you're not billed until the session resumes.

**5 — B.**
Sustained peaks above roughly 70% of allocation mean size up in the next version, then retest. C is wrong because scaling is per session, not per replica — there is no replica count to configure. D is wrong because versions are immutable: a resource change means a new version.

**6 — C.**
Traffic splitting between versions isn't supported. An endpoint serves one version and routes 100% of its traffic to it, via a single FixedRatio rule. Canary rollouts have to be arranged with a second agent name or in front of the endpoint. Draft versions are excluded from routing entirely, so they're for experiments, not canaries.

**7 — B.**
Publishing mints a **new, distinct** Entra agent identity bound to the agent application resource. Permissions assigned to the project's shared identity do not transfer — every role has to be reassigned to the new principal. This is a genuine production incident pattern, not a trick question.

**8 — C.**
There's no `/healthz` requirement. The protocol libraries automatically expose `/readiness` for platform health checks, so you don't implement a health endpoint at all. A, B and D are all part of the contract.

**9 — B.**
`:stop` releases compute while keeping the filesystem, and the session can be resumed later; billing ends when compute stops. `DELETE` terminates the sandbox and releases its resources. Letting it idle out would also work eventually, but `:stop` is the explicit call — and note the .NET `StopSession` is broken in `Azure.AI.Projects.Agents` 2.1.0-beta.4, so use Python or REST.

**10 — C.**
VNet injection for Hosted agents must be configured at Foundry **account creation time** and cannot be added afterwards. This is the single least reversible decision in the whole service, which is why it's worth raising early with anyone who might end up with a compliance requirement later. (Related: projects created after 25 June 2026 support a private Azure Container Registry; earlier ones require the registry's public endpoint.)

---

### Scoring

| Score | Read |
|---|---|
| 9–10 | You could deploy this on Monday |
| 7–8 | Solid — re-read sessions vs conversations, and the identity model |
| 5–6 | You've got the shape; the operational details are where it bites |
| under 5 | Worth a second pass on the responsibility split and the cost model |

*All answers verified against Microsoft Learn, November 2026.*
