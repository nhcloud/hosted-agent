# Lab 3 with nothing but the Azure CLI. Works for either agent (Python or .NET).
#
#   $env:FOUNDRY_PROJECT_ENDPOINT = "https://<account>.services.ai.azure.com/api/projects/<project>"
#   ./scripts/sessions.ps1 list   hosted-agent-dotnet
#   ./scripts/sessions.ps1 stop   hosted-agent-dotnet <session-id>   # keeps $HOME, resumable
#   ./scripts/sessions.ps1 delete hosted-agent-dotnet <session-id>   # terminates the sandbox
param(
    [Parameter(Mandatory)][ValidateSet('list', 'show', 'stop', 'delete')][string]$Command,
    [Parameter(Mandatory)][string]$Agent,
    [string]$SessionId
)
$ErrorActionPreference = 'Stop'

if (-not $env:FOUNDRY_PROJECT_ENDPOINT) { throw 'Set FOUNDRY_PROJECT_ENDPOINT to your Foundry project endpoint.' }
if ($Command -ne 'list' -and -not $SessionId) { throw "$Command needs a session id." }

$base = "$($env:FOUNDRY_PROJECT_ENDPOINT.TrimEnd('/'))/agents/$Agent/endpoint/sessions"

switch ($Command) {
    'list' {
        # The service reports has_more=false even when there are more pages, so keep asking with
        # `after` until a page is empty.
        $after = $null
        while ($true) {
            $params = @('api-version=v1') + $(if ($after) { "after=$after" } else { @() })
            $page = az rest --method GET --url $base --uri-parameters @params --resource 'https://ai.azure.com' | ConvertFrom-Json
            if (-not $page.data) { break }
            $page.data | Select-Object agent_session_id, status, @{ n = 'version'; e = { $_.version_indicator.agent_version } }
            $after = $page.data[-1].agent_session_id
        }
    }
    'show'   { az rest --method GET    --url "$base/$SessionId`?api-version=v1"      --resource 'https://ai.azure.com' }
    'stop'   { az rest --method POST   --url "$base/$SessionId`:stop?api-version=v1" --resource 'https://ai.azure.com' }
    'delete' { az rest --method DELETE --url "$base/$SessionId`?api-version=v1"      --resource 'https://ai.azure.com' }
}
