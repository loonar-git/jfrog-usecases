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

# Every provider reads JFROG_URL and JFROG_ACCESS_TOKEN from the environment.
# State stays local and git-ignored because it may hold sensitive data.
provider "artifactory" {}
provider "project" {}
provider "xray" {}
provider "platform" {}
