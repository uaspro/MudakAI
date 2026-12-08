# mudak-ai

Discord AI chat and text-to-speech voice bot with an event-driven serverless audio pipeline.

## Stack & Toolchain
- **.NET 10** (`net10.0` services/connectors/tests; `netstandard2.1` for Azure/OpenAI connectors). `global.json` pins SDK `10.0.403` and `"test": { "runner": "Microsoft.Testing.Platform" }`.
- **Key packages**: `Discord.Net` 3.20, `MediatR` `12.5.0`, `Dapr.AspNetCore`, `FluentValidation`, `Microsoft.SemanticKernel.Connectors.OpenAI`, `OpenAI`, `Azure.Messaging.ServiceBus`, `Azure.Data.Tables`, `Azure.Storage.Blobs`, Azure Functions isolated worker v4, `xunit.v3` + `Moq`.
- **Infra tests**: Python `unittest` + `PyYAML`.

## Layout
- **Solution & Compose**: `src/MudakAI.Net/MudakAI.sln`, `src/MudakAI.Net/docker-compose.yml` (Azurite + Dapr sidecars).
- **Deployable services (`src/MudakAI.Net/`)**:
  - `MudakAI.Chat.WebService/` (`Program.cs`, `CQRS/`, `Repositories/`, `Services/TextToSpeechApiService.cs`, `Resources/` `uk-UA`/`en-US`)
  - `MudakAI.TextToSpeech.API/` (`Program.cs`, `POST /text-to-speech` -> Service Bus `text-to-speech`)
  - `MudakAI.TextToSpeech.Functions/` (`TextToSpeechProcessingFunction.cs`, `Services/SpeechGenerationApiService.cs`)
  - `MudakAI.Voice.Functions/` (`DiscordConnectorFunction.cs`, `PlaybackListenerFunction.cs`)
- **Connectors**: `src/MudakAI.Net/MudakAI.Connectors.{Discord,OpenAI,Azure.Blob,Azure.Table}/`.
- **Tests**: `tests/MudakAI.Tests/` (`OpenAIContractTests.cs`, `TextToSpeechApiTests.cs`), `infrastructure/tests/test_infrastructure.py`.
- **Infra**: `infrastructure/{deploy.ps1,main.tf,secrets.tf,README.md,helm/{chat-webservice,tts-api,tts-functions,voice-functions}/}`.
- **Pipeline (Pi Ops)**: `.pi-ops/mudak-ai.yml` (tests, four images pushed once with the run version, Terraform plan/approval/apply, health gate on the four Deployments, rollback to the previous version); it calls the `deploy.ps1 -Stage Build|Prepare` entry points.

## Commands
Run from **repo root (`C:\Dev\Pi\mudak-ai`)**:
- `dotnet test --project tests/MudakAI.Tests/MudakAI.Tests.csproj -c Release` (`--project` required by `global.json` MTP runner; uses fakes).
- `python -m unittest discover -s infrastructure/tests -v` (requires `PyYAML`).
- `terraform -chdir=infrastructure fmt -check && terraform -chdir=infrastructure validate` (after `init`).
- Deploy through Pi Ops (see Deployment). Hand path, for bootstrap, recovery, and a restart without a new version: `./infrastructure/deploy.ps1 -AutoApprove` (single consolidated Terraform root; supports `-SkipBuild`, `-Version`, and `-Force`, which restarts every application after the apply). Images are tagged with the version `<commit date, UTC>.0-<short commit>`, so the checkout must have no uncommitted changes.
- Local Compose (from `src/MudakAI.Net/`): `docker compose up` (needs `SERVICE_BUS_CONNECTION_STRING`).

## Architecture & Dependencies
- **Pipeline**: Discord -> `Chat.WebService` (Table Storage + OpenAI `gpt-4.1-mini`) -> Dapr (`mudakaitexttospeech-api`) -> `TextToSpeech.API` -> Service Bus `text-to-speech` -> `TextToSpeech.Functions` (OpenAI `gpt-4o-mini-tts` WAV) -> Blob `audio` + Service Bus `playback` -> `Voice.Functions` (Blob lease `locks`, `ffmpeg` PCM -> Discord Voice).
- **Infra & Secrets**: Namespace `mudakai`, owns `dapr` Helm release (`dapr-system`). Consumes `../../pi-shared-infrastructure/library/` and `kv-pi-homelab` (`registry-password`, `discord-bot-token`, `openai-api-key`, `azure-storage-connection-string`, `azure-service-bus-connection-string`).

## Deployment
- **Pipeline**: Pi Ops `mudak-ai` (`.pi-ops/mudak-ai.yml`, read from `master`): build (the .NET tests in the pinned SDK image, the chart tests, images `mudakai-chat`, `mudakai-tts-api`, `mudakai-tts-functions`, `mudakai-voice-functions` pushed once under the run version), no test stage, deploy to `prod` (Prepare, Terraform `infrastructure/`, state key `mudakai/terraform.tfstate`, health gate), rollback to the previous version.
- **Deploy**: `C:\Dev\Pi\pi-ops\scripts\pi-ops.ps1 run mudak-ai -Wait` (exit code 4: a plan waits), `plan mudak-ai#<n>`, read every line, then `approve mudak-ai#<n> -PlanSha256 <hash> -Reason "<why>" -Wait`; or the MCP tools `start_run`, `wait`, `plan`, `decide`. Dry-run first (`-DryRun`) when the change touches `infrastructure/` or `.pi-ops/`. The loop and the plan rules: `pi-ops/docs/agents.md`.
- **Plan**: normally 0 to add, 4 to change, 0 to destroy: each of the four Helm releases gains the run version as `app.image.tag`; the `dapr` release does not change. Stop on any destroy or replace, on a change to the `dapr` release or `dapr-system` that the change does not explain, and on Secret changes nobody asked for.
- **Healthy**: there is no public URL; `pi-ops.ps1 health mudak-ai` shows the four application Deployments (`chat`, `tts-api`, `tts-functions`, `voice-functions`) rolled out on the run version and the Dapr control plane (`dapr-operator`, `dapr-sentry`, `dapr-sidecar-injector`) ready. Nothing checks the bots themselves.
- **Hand-only**: restarting the applications without a new version (after a secret rotation): `./infrastructure/deploy.ps1 -SkipBuild -Force -AutoApprove`; a pipeline run of the same version changes nothing. Otherwise `infrastructure/deploy.ps1` (and its alias `deploy-all.ps1`) is the recovery path (`homelab/RECOVERY.md`) and needs a clean checkout.

## Gotchas & Docs
- Always pass `--project` to `dotnet test` (MTP runner in `global.json`).
- Both Functions apps are `linux/amd64`-only (`tts-functions` disables Dapr); `chat-webservice` and `tts-api` build `amd64/arm64`.
- `MediatR` is intentionally pinned to `12.5.0` (Apache license).
- Ignore legacy unused folders (`infrastructure/{dapr,tts-python-api}/`, `docs/superpowers/`); see `infrastructure/README.md` and `docs/2026-10-31-dotnet10-upgrade.md`.
