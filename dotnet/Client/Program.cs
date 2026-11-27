// Companion CLI for the hosted agent labs (.NET).
//
//   dotnet run                                       interactive chat with the DEPLOYED agent
//   dotnet run -- --local                            interactive chat with the LOCAL agent (:8088)
//   dotnet run -- chat [--session demo-session]            same as the first line, with a fixed session id
//   dotnet run -- invoke "Remember that my favourite colour is teal." --session demo-session   (Lab 2/3)
//   dotnet run -- sessions                                                              (Lab 3)
//   dotnet run -- stop   <session-id>                                                   (Lab 3)
//   dotnet run -- delete <session-id>                                                   (Lab 3)
//   dotnet run -- create-version <registry>.azurecr.io/hosted-agent-dotnet:v1           (Lab 7)
//   dotnet run -- version <version>                                                     (Lab 7)
//
// --local talks straight to http://localhost:8088 (override with LOCAL_AGENT_URL); no Azure login needed.
// Environment (or .env): FOUNDRY_PROJECT_ENDPOINT, AGENT_NAME, AZURE_AI_MODEL_DEPLOYMENT_NAME

#pragma warning disable OPENAI001 // Responses API surface is experimental in the OpenAI .NET SDK
#pragma warning disable AAIP002   // Agent-endpoint Responses client is preview in Azure.AI.Extensions.OpenAI
#pragma warning disable SCME0001  // CreateResponseOptions.SessionId is preview

using System.ClientModel;
using Azure.AI.Extensions.OpenAI;
using Azure.AI.Projects;
using Azure.AI.Projects.Agents;
using Azure.Identity;
using DotNetEnv;
using OpenAI;
using OpenAI.Responses;

Env.NoClobber().TraversePath().Load();

var agentName = Environment.GetEnvironmentVariable("AGENT_NAME") ?? "hosted-agent-dotnet";
var localUrl = Environment.GetEnvironmentVariable("LOCAL_AGENT_URL") ?? "http://localhost:8088";

// Global options can appear anywhere; strip them before reading the command.
var rest = args.ToList();
bool local = TakeFlag(rest, "--local");
string? session = TakeOption(rest, "--session");
string command = rest.Count > 0 ? rest[0] : "chat";

// Created only when needed, so --local works without FOUNDRY_PROJECT_ENDPOINT or az login.
AIProjectClient? project = null;
AIProjectClient Project() => project ??= new AIProjectClient(new Uri(Require("FOUNDRY_PROJECT_ENDPOINT")), new DefaultAzureCredential());
AgentAdministrationClient Admin() => Project().AgentAdministrationClient;

// Foundry rejects session ids shorter than 8 characters with "invalid_session_id".
if (session is { Length: < 8 })
{
    Console.Error.WriteLine($"Session id '{session}' is too short: use at least 8 characters, e.g. demo-session.");
    return 1;
}

if (local && command is not ("chat" or "invoke"))
{
    Console.Error.WriteLine($"'{command}' manages the deployed agent; drop --local.");
    return 1;
}

switch (command)
{
    case "chat":
        // Deployed: pin a session id so you can list/stop it from another terminal (Lab 3).
        if (!local && session is null)
        {
            session = $"chat-{Guid.NewGuid().ToString("N")[..8]}";
        }
        await ChatAsync(CreateResponsesClient(), local ? localUrl : $"deployed agent '{agentName}'", session);
        break;

    case "invoke" when rest.Count > 1:
        try
        {
            ResponseResult response = await AskAsync(CreateResponsesClient(), rest[1], session, previousResponseId: null);
            Console.WriteLine(Describe(response));
            Console.WriteLine($"\n[response id: {response.Id}{(session is null ? "" : $", session: {session}")}]");
        }
        catch (Exception ex) when (ex is ClientResultException or HttpRequestException)
        {
            Console.Error.WriteLine($"[error] {ex.Message}");
            return 1;
        }
        break;

    case "sessions":
        // The service answers has_more=false even when more pages exist, and the .NET SDK stops there.
        // Page explicitly with `after` until a page adds nothing (what the Python SDK does).
        var seen = new Dictionary<string, ProjectAgentSession>();
        string? after = null;
        while (true)
        {
            int added = 0;
            string? last = null;
            await foreach (ProjectAgentSession s in Admin().GetSessionsAsync(agentName, after: after))
            {
                if (seen.TryAdd(s.AgentSessionId, s))
                {
                    added++;
                }
                last = s.AgentSessionId;
            }
            if (added == 0 || last is null)
            {
                break;
            }
            after = last;
        }
        Console.WriteLine($"{"SESSION ID",-66} {"STATUS",-8} {"VERSION",-8} {"LAST ACCESSED (UTC)",-21} STOPPED (UTC)");
        foreach (ProjectAgentSession s in seen.Values.OrderByDescending(s => s.LastAccessedOn))
        {
            var version = (s.VersionIndicator as VersionReferenceIndicator)?.AgentVersion ?? "-";
            Console.WriteLine($"{s.AgentSessionId,-66} {s.Status,-8} {version,-8} {s.LastAccessedOn,-21:u} {s.StoppedOn:u}");
        }
        break;

    case "stop" when rest.Count > 1:
        // :stop keeps the filesystem ($HOME) and is resumable — billing stops when compute stops.
        await Admin().StopSessionAsync(agentName, rest[1]);
        Console.WriteLine($"Stopped {rest[1]}. Invoke again with --session {rest[1]} to resume on new compute.");
        break;

    case "delete" when rest.Count > 1:
        // DELETE terminates the sandbox and its filesystem for good.
        await Admin().DeleteSessionAsync(agentName, rest[1]);
        Console.WriteLine($"Deleted {rest[1]}.");
        break;

    case "create-version" when rest.Count > 1:
        await CreateVersionAsync(rest[1]);
        break;

    case "version" when rest.Count > 1:
        ProjectsAgentVersion v = await Admin().GetAgentVersionAsync(agentName, rest[1]);
        Console.WriteLine($"{v.Name}:{v.Version}  status={v.Status}");
        break;

    default:
        Console.WriteLine("usage: [--local] [chat [--session <id>] | invoke <text> [--session <id>]]");
        Console.WriteLine("       sessions | stop <id> | delete <id> | create-version <image> | version <v>");
        return 1;
}

return 0;

ResponsesClient CreateResponsesClient() => local
    // The local agent serves POST /responses at the root and needs no auth.
    ? new ResponsesClient(new ApiKeyCredential("local"), new ResponsesClientOptions { Endpoint = new Uri(localUrl) })
    // Points at {project}/agents/{name}/endpoint/protocols/openai.
    : Project().ProjectOpenAIClient.GetProjectResponsesClientForAgentEndpoint(agentName);

// The reply text, or why there isn't one (e.g. the agent couldn't reach its model).
static string Describe(ResponseResult response)
{
    var text = response.GetOutputText();
    return string.IsNullOrEmpty(text) ? $"[{response.Status}] {response.Error?.Message ?? "no output"}" : text;
}

static async Task<ResponseResult> AskAsync(ResponsesClient client, string text, string? sessionId, string? previousResponseId)
{
    var options = new CreateResponseOptions { InputItems = { ResponseItem.CreateUserMessageItem(text) } };
    if (previousResponseId is not null)
    {
        options.PreviousResponseId = previousResponseId;   // keeps conversation context
    }
    if (sessionId is not null)
    {
        options.SessionId = sessionId;                      // same session => same sandbox / $HOME
    }
    return await client.CreateResponseAsync(options);
}

static async Task ChatAsync(ResponsesClient client, string target, string? sessionId)
{
    Console.WriteLine($"Chatting with {target}{(sessionId is null ? "" : $" (session {sessionId})")}");
    Console.WriteLine("Try: 'Remember that my favourite colour is teal.', 'Where are you running?'. Type 'exit' to quit.\n");
    string? previous = null;
    while (true)
    {
        Console.Write("you> ");
        var text = Console.ReadLine()?.Trim();
        if (text is null || text.Equals("exit", StringComparison.OrdinalIgnoreCase) || text.Equals("quit", StringComparison.OrdinalIgnoreCase))
        {
            break;
        }
        if (text.Length == 0)
        {
            continue;
        }
        try
        {
            ResponseResult response = await AskAsync(client, text, sessionId, previous);
            previous = response.Id;
            Console.WriteLine($"agent> {Describe(response)}\n");
        }
        catch (Exception ex) when (ex is ClientResultException or HttpRequestException)
        {
            Console.WriteLine($"[error] {ex.Message}\n");   // keep the loop alive on a transient failure
        }
    }
}

async Task CreateVersionAsync(string image)
{
    // Lab 7: container-image path. Image must be linux/amd64 and the project managed identity
    // needs 'Container Registry Repository Reader' on the registry.
    var definition = new HostedAgentDefinition(
        [new ProtocolVersionRecord(ProjectsAgentProtocol.Responses, "2.0.0")],
        cpu: "1",
        memory: "2Gi")
    {
        ContainerConfiguration = new ContainerConfiguration(image),
    };
    definition.EnvironmentVariables["AZURE_AI_MODEL_DEPLOYMENT_NAME"] = Require("AZURE_AI_MODEL_DEPLOYMENT_NAME");

    ProjectsAgentVersion created = await Admin().CreateAgentVersionAsync(
        agentName, new ProjectsAgentVersionCreationOptions(definition));
    Console.WriteLine($"Created {created.Name}:{created.Version} (status {created.Status}). Poll with: version {created.Version}");
}

static string Require(string name) =>
    Environment.GetEnvironmentVariable(name) ?? throw new InvalidOperationException($"{name} is not set.");

static bool TakeFlag(List<string> list, string name) => list.Remove(name);

static string? TakeOption(List<string> list, string name)
{
    var i = list.IndexOf(name);
    if (i < 0 || i + 1 >= list.Count)
    {
        return null;
    }
    var value = list[i + 1];
    list.RemoveRange(i, 2);
    return value;
}
