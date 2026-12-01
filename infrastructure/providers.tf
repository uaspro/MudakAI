terraform {
  required_version = ">= 1.7"

  backend "azurerm" {
    resource_group_name  = "ay-dev-001"
    storage_account_name = "aydevsa"
    container_name       = "tfstate"
    key                  = "mudakai/terraform.tfstate"
  }

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 2.23"
    }
    helm = {
      source  = "hashicorp/helm"
      version = "~> 2.11"
    }
  }
}

provider "kubernetes" {
  config_path    = "~/.kube/config"
  config_context = var.kubernetes_context
}

provider "helm" {
  kubernetes {
    config_path    = "~/.kube/config"
    config_context = var.kubernetes_context
  }
}

# Deployment secrets come from the shared Key Vault in this subscription.
provider "azurerm" {
  features {}
  subscription_id = "357ed98e-86a8-4d71-8297-cddb346f5aeb"
}
