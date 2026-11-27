@echo off
rem .NET track launcher.
rem   start.cmd                          agent + client: starts the agent in its own window on :8088,
rem                                      waits for /readiness, then opens an interactive chat against it
rem   start.cmd agent [azd]              agent only (Lab 1); "azd" uses azd ai agent run (Agent Inspector)
rem   start.cmd azd-env                  copy the agent .env settings into an azd environment (no provisioning)
rem   start.cmd client [command] [args]  client only, against the DEPLOYED agent (Labs 2, 3, 7), e.g.
rem       start.cmd client                                   interactive chat with the deployed agent
rem       start.cmd client invoke "Remember that my favourite colour is teal." --session demo-session
rem       start.cmd client sessions ^| stop ^<id^> ^| delete ^<id^> ^| create-version ^<image^> ^| version ^<n^>
rem       start.cmd client --local                           chat with an agent already running on :8088
setlocal

set "ROOT=%~dp0"
set "AGENT_DIR=%ROOT%HostedAgent"
set "CLIENT_DIR=%ROOT%Client"
set "AGENT_TITLE=hosted-agent-dotnet"

set "MODE=%~1"
if "%MODE%"=="" goto :both
if /i "%MODE%"=="agent"  goto :agent
if /i "%MODE%"=="azd"    goto :agent_azd
if /i "%MODE%"=="client" goto :client
if /i "%MODE%"=="azd-env" goto :azd_env_only
if /i "%MODE%"=="help"   goto :usage
echo Unknown command "%MODE%".
goto :usage

rem ---------------------------------------------------------------- agent + client
:both
call :ensure_env "%AGENT_DIR%"
if errorlevel 1 exit /b 1
call :ensure_runtime
if errorlevel 1 exit /b 1
echo Building ...
dotnet build "%ROOT%HostedAgent.slnx" --nologo -v q
if errorlevel 1 exit /b 1

set "STARTED="
call :probe
if "%CODE%"=="200" (
  echo An agent is already answering on :8088 - using it.
  goto :chat_local
)

echo Starting the agent in a new window "%AGENT_TITLE%" ...
start "%AGENT_TITLE%" cmd /c ""%~f0" agent"
set "STARTED=1"
set /a TRIES=0
:wait
call :probe
if "%CODE%"=="200" goto :chat_local
set /a TRIES+=1
if %TRIES% geq 90 (
  echo The agent did not become ready within 3 minutes. Check the "%AGENT_TITLE%" window.
  goto :stop_agent
)
ping -n 3 127.0.0.1 >nul
goto :wait

:chat_local
echo Agent is ready on http://localhost:8088
rem DotNetEnv loads .env from the working directory, so run from the client folder.
pushd "%CLIENT_DIR%"
dotnet run --no-build --project HostedAgent.Client.csproj -- --local chat
popd

:stop_agent
if not defined STARTED exit /b 0
echo Stopping the agent ...
for /f "tokens=5" %%p in ('netstat -ano ^| findstr /r /c:":8088 .*LISTENING"') do taskkill /PID %%p /T /F >nul 2>&1
exit /b 0

rem ---------------------------------------------------------------- agent only
:agent
if /i "%~2"=="azd" goto :agent_azd
call :ensure_env "%AGENT_DIR%"
if errorlevel 1 exit /b 1
call :ensure_runtime
if errorlevel 1 exit /b 1
echo Starting hosted-agent-dotnet on http://localhost:8088  (Ctrl+C to stop)
pushd "%AGENT_DIR%"
dotnet run --project HostedAgent.csproj
set "RC=%ERRORLEVEL%"
popd
exit /b %RC%

:agent_azd
call :sync_azd_env
if errorlevel 1 exit /b 1
pushd "%ROOT%"
azd ai agent run
set "RC=%ERRORLEVEL%"
popd
exit /b %RC%

rem ---------------------------------------------------------------- client only
:client
shift
set "ARGS="
:collect
if "%~1"=="" goto :run_client
set ARGS=%ARGS% "%~1"
shift
goto :collect

:run_client
call :ensure_env "%CLIENT_DIR%"
if errorlevel 1 exit /b 1
call :ensure_runtime
if errorlevel 1 exit /b 1
rem DotNetEnv loads .env from the working directory, so run from the client folder.
pushd "%CLIENT_DIR%"
dotnet run --project HostedAgent.Client.csproj -- %ARGS%
set "RC=%ERRORLEVEL%"
popd
exit /b %RC%

rem ---------------------------------------------------------------- azd environment
:azd_env_only
call :sync_azd_env
exit /b %ERRORLEVEL%

:sync_azd_env
rem Copies FOUNDRY_PROJECT_ENDPOINT, AZURE_AI_MODEL_DEPLOYMENT_NAME and TOOLBOX_NAME from the
rem agent's .env into an azd environment (created if missing), so azd uses the same project and
rem model as local runs. Values already in the azd environment are kept. `azd provision` stays optional.
call :ensure_env "%AGENT_DIR%"
if errorlevel 1 exit /b 1
pushd "%ROOT%"
if not exist ".azure\config.json" (
  echo Creating azd environment "%AGENT_TITLE%" ...
  azd env new %AGENT_TITLE% --no-prompt
)
if not exist ".azure\config.json" (
  popd
  exit /b 1
)
for /f "usebackq eol=# tokens=1,* delims==" %%a in ("%AGENT_DIR%\.env") do call :azd_env_set "%%a" "%%b"
call :bind_project
set "RC=%ERRORLEVEL%"
popd
exit /b %RC%

:bind_project
rem `azd deploy` refuses to run until the azd environment is bound to a Foundry project, which
rem `azd provision` normally does. For an EXISTING project, bind it with azd's own
rem `azd ai project add --project-id`, built from AZURE_SUBSCRIPTION_ID + AZURE_RESOURCE_GROUP in
rem .env plus the account/project names in FOUNDRY_PROJECT_ENDPOINT. That command also rewrites
rem azure.yaml (adds your endpoint, drops comments), so azure.yaml is restored afterwards.
azd env get-value AZURE_AI_PROJECT_ID >nul 2>&1 && exit /b 0
set "SUB=" & set "RG=" & set "EP="
for /f "usebackq eol=# tokens=1,* delims==" %%a in ("%AGENT_DIR%\.env") do (
  if /i "%%a"=="AZURE_SUBSCRIPTION_ID"    set "SUB=%%b"
  if /i "%%a"=="AZURE_RESOURCE_GROUP"     set "RG=%%b"
  if /i "%%a"=="FOUNDRY_PROJECT_ENDPOINT" set "EP=%%b"
)
if not defined SUB goto :bind_hint
if not defined RG goto :bind_hint
echo "%SUB%%RG%" | findstr /c:"<" >nul && goto :bind_hint
set "EPHOST=" & set "PROJ=" & set "ACCT="
for /f "tokens=2,5 delims=/" %%x in ("%EP%") do (
  set "EPHOST=%%x"
  set "PROJ=%%y"
)
for /f "delims=." %%h in ("%EPHOST%") do set "ACCT=%%h"
if not defined PROJ goto :bind_hint
set "PROJECT_ID=/subscriptions/%SUB%/resourceGroups/%RG%/providers/Microsoft.CognitiveServices/accounts/%ACCT%/projects/%PROJ%"
echo Binding the azd environment to %PROJECT_ID%
copy /y azure.yaml "%TEMP%\azure.yaml.azd-env.bak" >nul
azd ai project add --project-id "%PROJECT_ID%" --no-prompt
set "RC=%ERRORLEVEL%"
copy /y "%TEMP%\azure.yaml.azd-env.bak" azure.yaml >nul
del "%TEMP%\azure.yaml.azd-env.bak" >nul 2>&1
exit /b %RC%

:bind_hint
echo Note: `azd deploy` needs the project bound first. Set AZURE_SUBSCRIPTION_ID and
echo       AZURE_RESOURCE_GROUP in %AGENT_DIR%\.env and run this again (or run `azd provision`).
exit /b 0

:azd_env_set
if /i not "%~1"=="FOUNDRY_PROJECT_ENDPOINT" if /i not "%~1"=="AZURE_AI_MODEL_DEPLOYMENT_NAME" if /i not "%~1"=="TOOLBOX_NAME" exit /b 0
if "%~2"=="" exit /b 0
echo "%~2" | findstr /c:"<" >nul && exit /b 0
rem Fill, don't override: an existing azd value (e.g. from `azd provision`) wins.
set "CUR="
azd env get-value %~1 >"%TEMP%\azd-env-value.txt" 2>nul && set /p CUR=<"%TEMP%\azd-env-value.txt"
del "%TEMP%\azd-env-value.txt" >nul 2>&1
if not defined CUR (
  azd env set %~1 "%~2" >nul && echo azd env: %~1 = %~2
  exit /b 0
)
if "%CUR%"=="%~2" (
  echo azd env: %~1 already %CUR%
  exit /b 0
)
echo WARNING: azd env keeps %~1=%CUR%
echo          but .env has %~1=%~2
echo          azd commands will use the azd value. To use the .env value instead, start a fresh
echo          azd environment and run this again:  azd env new ^<name^>  then  start.cmd azd-env
exit /b 0

rem ---------------------------------------------------------------- helpers
:probe
set "CODE=000"
for /f %%c in ('curl.exe -s -o NUL -w "%%{http_code}" http://127.0.0.1:8088/readiness 2^>nul') do set "CODE=%%c"
exit /b 0

:ensure_env
if exist "%~1\.env" exit /b 0
copy /y "%~1\.env.example" "%~1\.env" >nul
echo Created %~1\.env from .env.example.
echo Fill it in (at least FOUNDRY_PROJECT_ENDPOINT), then run this again.
exit /b 1

:ensure_runtime
dotnet --list-runtimes | findstr /c:"Microsoft.AspNetCore.App 10." >nul
if errorlevel 1 (
  echo This targets net10.0 ^(Foundry runtime dotnet_10^). Install the ASP.NET Core 10 runtime.
  exit /b 1
)
exit /b 0

:usage
echo.
echo usage: start.cmd [agent [azd] ^| azd-env ^| client [command] [args] ^| help]
echo   start.cmd                       agent (new window) + interactive chat against it
echo   start.cmd agent                 agent only, on :8088
echo   start.cmd agent azd             agent only, via azd ai agent run (syncs .env into azd first)
echo   start.cmd azd-env               copy .env settings into an azd environment, no provisioning
echo   start.cmd client                client only: chat with the deployed agent
echo   start.cmd client sessions       client only: any client command (see Client\Program.cs)
exit /b 1
