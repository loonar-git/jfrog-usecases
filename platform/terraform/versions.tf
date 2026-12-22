terraform {
  required_version = ">= 1.9"

  required_providers {
    artifactory = {
      source  = "jfrog/artifactory"
      version = "~> 12.11"
    }
    project = {
      source  = "jfrog/project"
      version = "~> 1.9"
    }
    xray = {
      source  = "jfrog/xray"
      version = "~> 3.1"
    }
    platform = {
      source  = "jfrog/platform"
      version = "~> 2.2"
    }
  }
}

# Todos os providers leem JFROG_URL e JFROG_ACCESS_TOKEN do ambiente.
# O state fica local e fora do Git porque pode guardar dados sensíveis.
provider "artifactory" {}
provider "project" {}
provider "xray" {}
provider "platform" {}
