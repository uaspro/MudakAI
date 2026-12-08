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
- `./infrastructure/deploy.ps1 -AutoApprove` (single consolidated Terraform root; supports `-SkipBuild`, `-Version`, and `-Force`, which restarts every application after the apply). Images are tagged with the version `<commit date, UTC>.0-<short commit>`, so the checkout must have no uncommitted changes.
- Local Compose (from `src/MudakAI.Net/`): `docker compose up` (needs `SERVICE_BUS_CONNECTION_STRING`).

## Architecture & Dependencies
- **Pipeline**: Discord -> `Chat.WebService` (Table Storage + OpenAI `gpt-4.1-mini`) -> Dapr (`mudakaitexttospeech-api`) -> `TextToSpeech.API` -> Service Bus `text-to-speech` -> `TextToSpeech.Functions` (OpenAI `gpt-4o-mini-tts` WAV) -> Blob `audio` + Service Bus `playback` -> `Voice.Functions` (Blob lease `locks`, `ffmpeg` PCM -> Discord Voice).
- **Infra & Secrets**: Namespace `mudakai`, owns `dapr` Helm release (`dapr-system`). Consumes `../../pi-shared-infrastructure/library/` and `kv-pi-homelab` (`registry-password`, `discord-bot-token`, `openai-api-key`, `azure-storage-connection-string`, `azure-service-bus-connection-string`).

## Gotchas & Docs
- Always pass `--project` to `dotnet test` (MTP runner in `global.json`).
- Both Functions apps are `linux/amd64`-only (`tts-functions` disables Dapr); `chat-webservice` and `tts-api` build `amd64/arm64`.
- `MediatR` is intentionally pinned to `12.5.0` (Apache license).
- Ignore legacy unused folders (`infrastructure/{dapr,tts-python-api}/`, `docs/superpowers/`); see `infrastructure/README.md` and `docs/2026-10-31-dotnet10-upgrade.md`.
