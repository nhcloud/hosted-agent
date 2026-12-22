// Hosted agent demo — Microsoft Agent Framework (.NET) on Foundry Hosted Agents.
//
// What this demonstrates (maps to docs/Hands-On-Lab.md):
//   Lab 1  The container contract: AgentHost gives you :8088, POST /responses and GET /readiness.
//   Lab 3  Session state: save_note / read_notes write to $HOME, which survives stop -> resume.
//          session_info shows the process start time, so you can SEE new compute
//          come up while the notes file is still there.
//   Lab 5  Durable state: save_checkpoint / get_checkpoint use the Foundry state store
//          (outlives the session entirely). Run deployed for per-user isolation.
//   Lab 6  Toolbox: set TOOLBOX_NAME and the hosting layer injects the toolbox's MCP tools.
//
// Required environment variables:
//   FOUNDRY_PROJECT_ENDPOINT        auto-injected when hosted; set in .env for local runs
//   AZURE_AI_MODEL_DEPLOYMENT_NAME  model deployment in your Foundry project
// Optional:
//   TOOLBOX_NAME                    name of a Foundry toolbox to attach (Lab 6)

#pragma warning disable OPENAI001 // Foundry Toolbox hosting APIs are experimental

using System.ComponentModel;
using System.Diagnostics;
using System.Text.Json;
using Azure.AI.AgentServer.Core;
using Azure.AI.AgentServer.Core.Storage;
using Azure.AI.Projects;
using Azure.Identity;
using DotNetEnv;
using Microsoft.Agents.AI;
using Microsoft.Agents.AI.Foundry.Hosting;
using Microsoft.Extensions.AI;

// Fill variables from .env without overriding real values. `azd ai agent run` passes the
// azure.yaml env block through, so an unset azd variable arrives as an EMPTY string;
// treat empty as unset so .env still wins in that case.
foreach (var (key, value) in Env.NoEnvVars().TraversePath().Load())
{
    if (string.IsNullOrWhiteSpace(Environment.GetEnvironmentVariable(key)))
    {
        Environment.SetEnvironmentVariable(key, value);
    }
}

var projectEndpoint = new Uri(Environment.GetEnvironmentVariable("FOUNDRY_PROJECT_ENDPOINT")
    ?? throw new InvalidOperationException("FOUNDRY_PROJECT_ENDPOINT environment variable is not set."));
var deployment = Environment.GetEnvironmentVariable("AZURE_AI_MODEL_DEPLOYMENT_NAME")
    ?? throw new InvalidOperationException("AZURE_AI_MODEL_DEPLOYMENT_NAME environment variable is not set.");
var toolboxName = Environment.GetEnvironmentVariable("TOOLBOX_NAME");

var credential = new DefaultAzureCredential();
var stateTools = new DemoTools(credential, projectEndpoint);

AIAgent agent = new AIProjectClient(projectEndpoint, credential)
    .AsAIAgent(
        model: deployment,
        instructions: """
            You are a demo assistant running as a Microsoft Foundry Hosted Agent.
            Keep answers brief.
            - When the user asks you to remember or note something, call save_note.
            - When asked what you remember, call read_notes.
            - Questions about the user (their preferences, name, things they told you): if the answer is
              in this conversation, use it; otherwise ALWAYS call read_notes before answering. Never say
              you don't know without calling read_notes first.
            - When asked where/how you are running, call session_info and always include the process start time.
            - For workflow checkpoints (phase/progress of a job), use save_checkpoint / get_checkpoint.
            If toolbox tools are available, list and use them when relevant.
            """,
        name: "hosted-agent-dotnet",
        description: "Hosted agent demo: sessions, $HOME persistence, state store and toolbox.",
        tools:
        [
            AIFunctionFactory.Create(DemoTools.SaveNote, "save_note"),
            AIFunctionFactory.Create(DemoTools.ReadNotes, "read_notes"),
            AIFunctionFactory.Create(DemoTools.SessionInfo, "session_info"),
            AIFunctionFactory.Create(stateTools.SaveCheckpointAsync, "save_checkpoint"),
            AIFunctionFactory.Create(stateTools.GetCheckpointAsync, "get_checkpoint"),
        ]);

// AgentHost.CreateBuilder() wires Kestrel on :8088 (or PORT), GET /readiness and OpenTelemetry.
var builder = AgentHost.CreateBuilder(args);
// Register on the host builder, not builder.Services: when hosted, Foundry binds response storage
// and resilient-task storage from one configuration section, and the IServiceCollection overload
// throws at startup ("cannot be used in a hosted Foundry environment").
builder.WebApplicationBuilder.AddFoundryResponses(agent);

if (!string.IsNullOrWhiteSpace(toolboxName))
{
    // Lab 6: tools come from the toolbox MCP endpoint, not the agent definition,
    // so adding/reconfiguring a tool needs no redeploy.
    builder.Services.AddFoundryToolboxService(credential, toolboxName);
}

builder.RegisterProtocol("responses", endpoints => endpoints.MapFoundryResponses());

var app = builder.Build();
app.Run();

/// <summary>Tools the model can call. Static ones only touch the local sandbox.</summary>
internal sealed class DemoTools(DefaultAzureCredential credential, Uri projectEndpoint)
{
    private static readonly DateTimeOffset ProcessStarted = Process.GetCurrentProcess().StartTime.ToUniversalTime();
    private FoundryStateStore? _store;

    // $HOME is persisted per session by the platform. Locally we fall back to the user profile.
    private static string NotesPath => Path.Combine(
        Environment.GetEnvironmentVariable("HOME") ?? Environment.GetFolderPath(Environment.SpecialFolder.UserProfile),
        "hosted-agent-notes.txt");

    [Description("Save a short note to the session's $HOME so it survives the session being stopped and resumed.")]
    public static string SaveNote([Description("The note text to remember.")] string text)
    {
        File.AppendAllText(NotesPath, $"{DateTimeOffset.UtcNow:O}  {text}{Environment.NewLine}");
        return $"Saved to {NotesPath}.";
    }

    [Description("Read all notes previously saved in this session's $HOME.")]
    public static string ReadNotes() =>
        File.Exists(NotesPath) ? File.ReadAllText(NotesPath) : "No notes yet in this session.";

    [Description("Describe the compute this session is running on: host, process start time and Foundry identifiers.")]
    public static string SessionInfo() => JsonSerializer.Serialize(new
    {
        hostname = Environment.MachineName,
        processStartedUtc = ProcessStarted,
        home = Environment.GetEnvironmentVariable("HOME"),
        agentName = Environment.GetEnvironmentVariable("FOUNDRY_AGENT_NAME"),
        agentVersion = Environment.GetEnvironmentVariable("FOUNDRY_AGENT_VERSION"),
        sessionId = Environment.GetEnvironmentVariable("FOUNDRY_AGENT_SESSION_ID"),
        notesFileExists = File.Exists(NotesPath),
    });

    [Description("Save a workflow checkpoint (e.g. phase name) in the durable Foundry state store.")]
    public async Task<string> SaveCheckpointAsync(
        [Description("Checkpoint key, e.g. a thread or job id.")] string key,
        [Description("Current workflow phase, e.g. 'awaiting-approval'.")] string phase)
    {
        var store = await GetStoreAsync();
        var value = new Dictionary<string, BinaryData>
        {
            ["phase"] = BinaryData.FromObjectAsJson(phase),
            ["savedAtUtc"] = BinaryData.FromObjectAsJson(DateTimeOffset.UtcNow),
        };
        var tags = new Dictionary<string, string> { ["source"] = "hosted-agent-demo" };
        var written = await store.SetItemAsync(key, value, tags, default, false);
        return $"Checkpoint '{written.Key}' saved (etag {written.Etag}).";
    }

    [Description("Read a workflow checkpoint from the durable Foundry state store.")]
    public async Task<string> GetCheckpointAsync([Description("Checkpoint key to read.")] string key)
    {
        var store = await GetStoreAsync();
        var item = await store.GetItemAsync(key);
        if (item is null)
        {
            return $"No checkpoint named '{key}'.";
        }

        var value = item.Value.ToDictionary(kv => kv.Key, kv => kv.Value.ToString());
        return JsonSerializer.Serialize(new { item.Key, value, etag = item.Etag.ToString() });
    }

    // Limits to know: 1 MB per item, 30-day idle expiry by default, ETag If-Match for
    // read-modify-write. Per-user isolation only exists when hosted: locally the SDK uses a
    // fallback store that throws NotSupportedException if you ask for it.
    private async Task<FoundryStateStore> GetStoreAsync() =>
        _store ??= await FoundryStateStore.GetOrCreateAsync(
            "checkpoints",
            credential,
            projectEndpoint,
            userIsolation: FoundryEnvironment.IsHosted);
}
