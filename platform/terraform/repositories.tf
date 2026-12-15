# Naming: <project>-<technology>-<maturity>-<locator>.
# Every repository is indexed by Xray (xray_index) and assigned to the project and to one environment.

locals {
  p      = var.project_key
  stages = ["dev", "qa", "prod"]
}

# --- Remotes: the only way in for public packages -------------------------------------------

resource "artifactory_remote_pypi_repository" "pypi" {
  key                  = "${local.p}-pypi-remote"
  url                  = "https://files.pythonhosted.org"
  pypi_registry_url    = "https://pypi.org"
  description          = "Cache of pypi.org"
  project_key          = project_project.pyapp.key
  project_environments = [local.env.deps]
  xray_index           = true
  depends_on           = [project_environment.custom]
}

resource "artifactory_remote_debian_repository" "debian" {
  for_each = {
    "debian"          = "https://deb.debian.org/debian"
    "debian-security" = "https://deb.debian.org/debian-security"
  }
  key                  = "${local.p}-${each.key}-remote"
  url                  = each.value
  description          = "Cache of ${each.value}"
  project_key          = project_project.pyapp.key
  project_environments = [local.env.deps]
  xray_index           = true
  depends_on           = [project_environment.custom]
}

resource "artifactory_remote_docker_repository" "dockerhub" {
  key                           = "${local.p}-docker-remote"
  url                           = "https://registry-1.docker.io/"
  description                   = "Cache of Docker Hub (base image python:3.13-slim)"
  enable_token_authentication   = true
  block_pushing_schema1         = true
  external_dependencies_enabled = false
  project_key                   = project_project.pyapp.key
  project_environments          = [local.env.deps]
  xray_index                    = true
  depends_on                    = [project_environment.custom]
}

# --- Locals per stage ----------------------------------------------------------------------

resource "artifactory_local_pypi_repository" "stage" {
  for_each             = { dev = "dev", qa = "qa", prod = "release" }
  key                  = "${local.p}-pypi-${each.value}-local"
  description          = "Wheels, stage ${upper(each.key)}"
  project_key          = project_project.pyapp.key
  project_environments = [local.env[each.key]]
  xray_index           = true
  depends_on           = [project_environment.custom]
}

resource "artifactory_local_docker_v2_repository" "stage" {
  for_each              = toset(local.stages)
  key                   = "${local.p}-docker-${each.key}-local"
  description           = "Images, stage ${upper(each.key)}. QA and PROD only receive by promotion."
  max_unique_tags       = 0
  block_pushing_schema1 = true
  project_key           = project_project.pyapp.key
  project_environments  = [local.env[each.key]]
  xray_index            = true
  depends_on            = [project_environment.custom]
}

resource "artifactory_local_docker_v2_repository" "cache" {
  key                   = "${local.p}-docker-cache-local"
  description           = "BuildKit cache (tag buildcache, rewritten on every build)"
  block_pushing_schema1 = true
  project_key           = project_project.pyapp.key
  project_environments  = [local.env.cache]
  xray_index            = false
  depends_on            = [project_environment.custom]
}

# Frogbot uploads each scan (CycloneDX) to <project>-frogbot and needs Deploy there. Created here
# so the pipeline needs no admin to create it, and indexed: without it the scans fail
# (docs: Frogbot V3, "JFrog Platform").
resource "artifactory_local_generic_repository" "frogbot" {
  key                  = "${local.p}-frogbot"
  description          = "Frogbot scan results (CycloneDX), uploaded by pr.yml and frogbot-scan.yml"
  project_key          = project_project.pyapp.key
  project_environments = [local.env.frogbot]
  xray_index           = true
  depends_on           = [project_environment.custom]
}

resource "artifactory_local_generic_repository" "stage" {
  for_each             = toset(local.stages)
  key                  = "${local.p}-generic-${each.key}-local"
  description          = "Lock, reports, SBOM and change list, stage ${upper(each.key)}"
  project_key          = project_project.pyapp.key
  project_environments = [local.env[each.key]]
  xray_index           = true
  depends_on           = [project_environment.custom]
}

# DEPS environment: read-only for every CI identity, so the deploy identity does not need to read DEV
resource "artifactory_local_helmoci_repository" "helm" {
  key                  = "${local.p}-helm-local"
  description          = "Helm chart (OCI), published by hand during preparation (ci/publish-chart.sh)"
  project_key          = project_project.pyapp.key
  project_environments = [local.env.deps]
  # Not indexed: the xray provider has no HelmOCI type for xray_binary_manager_repos, and an
  # indexed repository outside that list flips at every apply
  xray_index = false
  depends_on = [project_environment.custom]
}

# --- Virtuals: single resolution address --------------------------------------------------

resource "artifactory_virtual_pypi_repository" "pypi" {
  key                  = "${local.p}-pypi"
  description          = "Resolution for pip and pip-tools"
  repositories         = [artifactory_local_pypi_repository.stage["dev"].key, artifactory_remote_pypi_repository.pypi.key]
  project_key          = project_project.pyapp.key
  project_environments = [local.env.deps]
  depends_on           = [project_environment.custom]
}

resource "artifactory_virtual_docker_repository" "docker" {
  key                  = "${local.p}-docker"
  description          = "Base image resolution for docker build"
  repositories         = [artifactory_local_docker_v2_repository.stage["dev"].key, artifactory_remote_docker_repository.dockerhub.key]
  project_key          = project_project.pyapp.key
  project_environments = [local.env.deps]
  depends_on           = [project_environment.custom]
}

locals {
  local_repos = merge(
    { for k, r in artifactory_local_pypi_repository.stage : r.key => "Pypi" },
    { for k, r in artifactory_local_docker_v2_repository.stage : r.key => "Docker" },
    { for k, r in artifactory_local_generic_repository.stage : r.key => "Generic" },
    { (artifactory_local_generic_repository.frogbot.key) = "Generic" },
  )
  remote_repos = merge(
    { (artifactory_remote_pypi_repository.pypi.key) = "Pypi" },
    { (artifactory_remote_docker_repository.dockerhub.key) = "Docker" },
    { for k, r in artifactory_remote_debian_repository.debian : r.key => "Debian" },
  )
}
