# Padrão de nomes: <project>-<technology>-<maturity>-<locator>.
# O Xray indexa todos os repositórios (xray_index), e cada um fica ligado ao projeto e a um ambiente.

locals {
  p      = var.project_key
  stages = ["dev", "qa", "prod"]
}

# --- Remotes: a única entrada de pacotes públicos -------------------------------------------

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

# --- Locals por estágio --------------------------------------------------------------------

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

# O Frogbot envia cada varredura (CycloneDX) para <project>-frogbot e precisa de Deploy nele. Criado aqui
# para o pipeline não precisar de admin para criá-lo, e indexado: sem isso as varreduras falham
# (documentação: Frogbot V3, "JFrog Platform").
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

# Ambiente DEPS: só leitura para todas as identidades do CI, assim a identidade de deploy não precisa ler DEV
resource "artifactory_local_helmoci_repository" "helm" {
  key                  = "${local.p}-helm-local"
  description          = "Helm chart (OCI), published by hand during preparation (ci/publish-chart.sh)"
  project_key          = project_project.pyapp.key
  project_environments = [local.env.deps]
  # Não indexado: o chart não tem dependências para o Xray varrer
  xray_index = false
  depends_on = [project_environment.custom]
}

# --- Virtuals: endereço único de resolução ------------------------------------------------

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
