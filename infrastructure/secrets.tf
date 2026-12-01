# Deployment secrets come only from the shared Key Vault (pi-shared-infrastructure/deployments/key-vault).
module "secrets" {
  source = "../../pi-shared-infrastructure/library/modules/key-vault-secrets"
  names  = ["azure-service-bus-connection-string", "azure-storage-connection-string", "discord-bot-token", "openai-api-key", "registry-password"]
}

locals {
  registry_password                   = module.secrets.values["registry-password"]
  discord_bot_token                   = module.secrets.values["discord-bot-token"]
  openai_api_key                      = module.secrets.values["openai-api-key"]
  azure_storage_connection_string     = module.secrets.values["azure-storage-connection-string"]
  azure_service_bus_connection_string = module.secrets.values["azure-service-bus-connection-string"]
}
