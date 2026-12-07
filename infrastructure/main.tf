locals {
  registry_host = "registry-docker-registry.container-registry.svc.cluster.local:5000"
}

resource "kubernetes_namespace" "this" {
  metadata {
    name = var.namespace
  }
}

resource "kubernetes_secret" "registry_credentials" {
  metadata {
    name      = "registry-credentials"
    namespace = kubernetes_namespace.this.metadata[0].name
  }

  type = "kubernetes.io/dockerconfigjson"
  data = {
    ".dockerconfigjson" = jsonencode({
      auths = {
        (local.registry_host) = {
          username = "admin"
          password = local.registry_password
          auth     = base64encode("admin:${local.registry_password}")
        }
      }
    })
  }
}

resource "helm_release" "dapr" {
  name             = "dapr"
  namespace        = "dapr-system"
  create_namespace = true
  repository       = "https://dapr.github.io/helm-charts/"
  chart            = "dapr"
  version          = var.dapr_version
  wait             = true
  timeout          = 300

  set {
    name  = "global.ha.enabled"
    value = "false"
  }
}

module "tts_api" {
  source = "../../pi-shared-infrastructure/library/modules/k8s-helm-deployment"

  namespace        = kubernetes_namespace.this.metadata[0].name
  app_name         = "tts-api"
  helm_chart_path  = "${path.module}/helm/tts-api"
  create_namespace = false

  force_update = false

  helm_set_values = {
    "app.image.tag" = var.tts_api_image_tag
  }

  helm_set_sensitive_values = {
    "app.secret.data.ServiceBusConnectionString" = local.azure_service_bus_connection_string
  }
  depends_on = [helm_release.dapr, kubernetes_secret.registry_credentials]
}

module "tts_functions" {
  source = "../../pi-shared-infrastructure/library/modules/k8s-helm-deployment"

  namespace        = kubernetes_namespace.this.metadata[0].name
  app_name         = "tts-functions"
  helm_chart_path  = "${path.module}/helm/tts-functions"
  create_namespace = false

  force_update = false

  helm_set_values = {
    "app.image.tag" = var.tts_functions_image_tag
  }

  helm_set_sensitive_values = {
    "app.secret.data.AzureWebJobsStorage" = local.azure_storage_connection_string
    "app.secret.data.BlobStorage"         = local.azure_storage_connection_string
    "app.secret.data.ServiceBusListen"    = local.azure_service_bus_connection_string
    "app.secret.data.ServiceBusSend"      = local.azure_service_bus_connection_string
    "app.secret.data.OpenAIApiKey"        = local.openai_api_key
  }
  depends_on = [helm_release.dapr, kubernetes_secret.registry_credentials]
}

module "voice_functions" {
  source = "../../pi-shared-infrastructure/library/modules/k8s-helm-deployment"

  namespace        = kubernetes_namespace.this.metadata[0].name
  app_name         = "voice-functions"
  helm_chart_path  = "${path.module}/helm/voice-functions"
  create_namespace = false

  force_update = false

  helm_set_values = {
    "app.image.tag" = var.voice_functions_image_tag
  }

  helm_set_sensitive_values = {
    "app.secret.data.AzureWebJobsStorage" = local.azure_storage_connection_string
    "app.secret.data.BlobStorage"         = local.azure_storage_connection_string
    "app.secret.data.ServiceBus"          = local.azure_service_bus_connection_string
    "app.secret.data.DiscordBotToken"     = local.discord_bot_token
  }
  depends_on = [helm_release.dapr, kubernetes_secret.registry_credentials]
}

module "chat_webservice" {
  source = "../../pi-shared-infrastructure/library/modules/k8s-helm-deployment"

  namespace        = kubernetes_namespace.this.metadata[0].name
  app_name         = "chat-webservice"
  helm_chart_path  = "${path.module}/helm/chat-webservice"
  create_namespace = false

  force_update = false

  helm_set_values = {
    "app.image.tag" = var.chat_image_tag
  }

  helm_set_sensitive_values = {
    "app.secret.data.DiscordBotToken"              = local.discord_bot_token
    "app.secret.data.OpenAIApiKey"                 = local.openai_api_key
    "app.secret.data.TableStorageConnectionString" = local.azure_storage_connection_string
  }
  depends_on = [helm_release.dapr, kubernetes_secret.registry_credentials, module.tts_api, module.tts_functions, module.voice_functions]
}
