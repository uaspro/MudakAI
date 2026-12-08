<#
.SYNOPSIS
    Deploys MudakAI: four images, Dapr, and the application releases in namespace mudakai on t3-k3s.
.DESCRIPTION
    Builds each image tagged with one version (never latest) and pushes it once, unless the registry
    already has that version, plans and applies this folder (asks before applying unless
    -AutoApprove), and waits for the application and Dapr rollouts. A new version tag rolls each
    application out by itself.
.PARAMETER Force
    Restart every application after the apply even when its version did not change (for example to
    read a rotated secret). A version is built once, so it rebuilds nothing.
.PARAMETER SkipBuild
    Deploy a version the registry already has for every image (-Version, or this checkout's) without
    building.
.PARAMETER AutoApprove
    Apply the plan without asking.
.PARAMETER Version
    Version (YYYYMMDD.N-sha7) a Pi Ops pipeline built. By default "<commit date, UTC>.0-<commit>" of
    this checkout, which must have no uncommitted changes.
.PARAMETER Stage
    Run one entry point of the Pi Ops pipeline (.pi-ops/mudak-ai.yml) instead of the whole
    deployment; the pipeline's terraform step then plans this folder, waits for approval, and applies.
    Build    Build and push the images tagged with the version, unless the registry has them (with
             PI_OPS_DRY_RUN=true: build only), and report each with ##pi-ops[image ...].
    Prepare  Check the Key Vault secrets, select the kube context, and fetch the chart dependencies.
             Changes nothing and never prompts.
.PARAMETER Image
    Only with -Stage Build: the one service whose image is built (all four without it).
#>
param(
    [switch]$Force,
    [switch]$SkipBuild,
    [switch]$AutoApprove,
    [string]$Version,
    [ValidateSet("Build", "Prepare")]
    [string]$Stage,
    [ValidateSet("tts-api", "tts-functions", "voice-functions", "chat-webservice")]
    [string]$Image
)

$ErrorActionPreference = "Stop"

Import-Module "$PSScriptRoot/../../pi-shared-infrastructure/library/scripts/Deploy-Common.psm1" -Force
Import-Module "$PSScriptRoot/../../pi-shared-infrastructure/library/scripts/Build-DockerImage.psm1" -Force

$root = (Resolve-Path "$PSScriptRoot/..").Path
# TerraformVariable is the image tag variable of the service's release in main.tf.
$services = @(
    @{ Name = "tts-api"; Image = "mudakai-tts-api"; Project = "MudakAI.TextToSpeech.API"; Platforms = "linux/amd64,linux/arm64"; TerraformVariable = "tts_api_image_tag" },
    @{ Name = "tts-functions"; Image = "mudakai-tts-functions"; Project = "MudakAI.TextToSpeech.Functions"; Platforms = "linux/amd64"; TerraformVariable = "tts_functions_image_tag" },
    @{ Name = "voice-functions"; Image = "mudakai-voice-functions"; Project = "MudakAI.Voice.Functions"; Platforms = "linux/amd64"; TerraformVariable = "voice_functions_image_tag" },
    @{ Name = "chat-webservice"; Image = "mudakai-chat"; Project = "MudakAI.Chat.WebService"; Platforms = "linux/amd64,linux/arm64"; TerraformVariable = "chat_image_tag" }
)
$requiredSecrets = @("azure-service-bus-connection-string", "azure-storage-connection-string", "discord-bot-token", "openai-api-key", "registry-password")

function Initialize-MudakAIDeployment {
    Initialize-PiDeployment -KubeContext "t3-k3s" -Secrets $requiredSecrets `
        -HelmCharts @($services | ForEach-Object { "$PSScriptRoot/helm/$($_.Name)" })
}

function Publish-MudakAIImage {
    param([hashtable]$Service, [string]$Tag, [switch]$DryRun, [switch]$Report)
    Publish-PiImage -ImageName $Service.Image -Version $Tag -SourcePath "$root/src/MudakAI.Net" `
        -DockerfilePath "$($Service.Project)/Dockerfile" -Platforms $Service.Platforms -DryRun:$DryRun -Report:$Report
}

# Pipeline stage entry points share the functions of the hand deployment below.
if ($Stage -eq "Build") {
    $tag = Get-PiDeployVersion -RepositoryRoot $root -Version $Version
    foreach ($service in @($services | Where-Object { -not $Image -or $_.Name -eq $Image })) {
        Publish-MudakAIImage -Service $service -Tag $tag -DryRun:($env:PI_OPS_DRY_RUN -eq "true") -Report
    }
    return
}
if ($Image) {
    throw "-Image selects the image of -Stage Build only."
}
if ($Stage -eq "Prepare") {
    Initialize-MudakAIDeployment
    return
}

$previousTags = @{}
Push-Location $PSScriptRoot
try {
    $tag = Get-PiDeployVersion -RepositoryRoot $root -Version $Version
    Write-Host "MudakAI version $tag" -ForegroundColor Cyan
    Initialize-MudakAIDeployment

    foreach ($service in $services) {
        if ($SkipBuild) {
            if (-not (Test-RegistryImageTag -ImageName $service.Image -ImageTag $tag -KubeContext "t3-k3s")) {
                throw "The registry has no $($service.Image):$tag to deploy; run without -SkipBuild."
            }
        }
        else {
            Publish-MudakAIImage -Service $service -Tag $tag
        }
    }

    foreach ($service in $services) {
        $name = "TF_VAR_$($service.TerraformVariable)"
        $previousTags[$name] = [Environment]::GetEnvironmentVariable($name)
        [Environment]::SetEnvironmentVariable($name, $tag)
    }
    Invoke-TerraformDeploy -Namespace "mudakai" -AutoApprove:$AutoApprove

    # A new version tag rolls an application out by itself; -Force restarts it anyway.
    foreach ($service in $services) {
        if ($Force) {
            kubectl rollout restart "deployment/$($service.Name)" -n mudakai
            if ($LASTEXITCODE -ne 0) { throw "Failed to restart $($service.Name)" }
        }
        kubectl rollout status "deployment/$($service.Name)" -n mudakai --timeout=300s
        if ($LASTEXITCODE -ne 0) { throw "Rollout failed for $($service.Name)" }
    }

    kubectl rollout status deployment -n dapr-system --timeout=300s
    if ($LASTEXITCODE -ne 0) { throw "Dapr rollout failed" }
}
finally {
    foreach ($name in $previousTags.Keys) {
        [Environment]::SetEnvironmentVariable($name, $previousTags[$name])
    }
    Pop-Location
}
