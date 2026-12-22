# GitHub Actions sem secrets fixos: integração OIDC mais um identity mapping por
# grupo de workflows, cada um com o mínimo de roles do projeto (seção 3 da especificação).
# Confira os claims de um token real do GitHub antes de confiar nos mappings (docs/preparacao.md).

resource "platform_oidc_configuration" "github" {
  name          = coalesce(var.oidc_provider_name, "github-${var.project_key}")
  description   = "GitHub Actions of ${var.github_repository}"
  issuer_url    = "https://token.actions.githubusercontent.com"
  provider_type = "GitHub"
  organization  = split("/", var.github_repository)[0]
}

locals {
  role_actions = {
    # Resolução por remotes e virtuals, inclusive o primeiro download, que enche o cache
    ci-deps = { envs = [local.env.deps], actions = ["READ_REPOSITORY", "DEPLOY_CACHE_REPOSITORY"] }
    # Lê todos os estágios, builds e bundles (jf audit e jf docker scan não precisam de outra ação).
    # TRIGGER_SECURITY é ação de admin: a plataforma a recusa numa role CUSTOM.
    ci-read = {
      envs    = [local.env.dev, local.env.qa, local.env.prod]
      actions = ["READ_REPOSITORY", "READ_BUILD", "READ_RELEASE_BUNDLE"]
    }
    # jf build-scan (release, rebuild e promoção): o build info fica em pyapp-build-info (DEV)
    ci-scan-build = { envs = [local.env.dev], actions = ["READ_BUILD", "MANAGE_XRAY_MD_BUILD"] }
    # Publica em DEV: wheel, lock, relatórios, imagem, build info e Release Bundle
    ci-publish = {
      envs = [local.env.dev]
      actions = [
        "READ_REPOSITORY", "ANNOTATE_REPOSITORY", "DEPLOY_CACHE_REPOSITORY",
        "READ_BUILD", "ANNOTATE_BUILD", "DEPLOY_BUILD",
        "READ_RELEASE_BUNDLE", "ANNOTATE_RELEASE_BUNDLE", "CREATE_RELEASE_BUNDLE",
      ]
    }
    # Cache do BuildKit, só leitura: a imagem candidata do PR usa o cache sem exportar (CACHE_EXPORT=0)
    ci-cache-read = { envs = [local.env.cache], actions = ["READ_REPOSITORY"] }
    # Só o repositório de resultados do Frogbot (pyapp-frogbot, ambiente FROGBOT)
    ci-frogbot = { envs = [local.env.frogbot], actions = ["READ_REPOSITORY", "ANNOTATE_REPOSITORY", "DEPLOY_CACHE_REPOSITORY"] }
    # Cache do BuildKit: o único lugar que aceita sobrescrita
    ci-cache = {
      envs    = [local.env.cache]
      actions = ["READ_REPOSITORY", "DEPLOY_CACHE_REPOSITORY", "DELETE_OVERWRITE_REPOSITORY"]
    }
    # Promoção: a única identidade que grava em QA, PROD e <project>-pypi-release-local
    # (docker-promote e jf rt copy dos arquivos do build; ci/promote.sh)
    ci-promote = {
      envs    = [local.env.qa, local.env.prod]
      actions = ["READ_REPOSITORY", "ANNOTATE_REPOSITORY", "DEPLOY_CACHE_REPOSITORY"]
    }
    # Deploy manual e rollback (deploy.yml): lê imagens de QA e PROD; o chart fica em DEPS
    ci-deploy = { envs = [local.env.qa, local.env.prod], actions = ["READ_REPOSITORY"] }
  }

  # arquivo do workflow => roles
  identities = {
    reader = {
      workflows = ["pr.yml", "frogbot-scan.yml"]
      roles     = ["ci-deps", "ci-read", "ci-cache-read", "ci-frogbot"]
    }
    publisher = {
      workflows = ["release.yml", "rebuild.yml"]
      roles     = ["ci-deps", "ci-read", "ci-publish", "ci-cache", "ci-scan-build"]
    }
    promoter = {
      workflows = ["promote.yml"]
      roles     = ["ci-deps", "ci-read", "ci-promote", "ci-scan-build"]
    }
    deployer = {
      workflows = ["deploy.yml"]
      roles     = ["ci-deps", "ci-deploy"]
    }
  }

  # Workflows cuja identidade varre builds (jf build-scan): também usam o mapping build_scan
  scan_workflows = sort(distinct(flatten([
    for id, cfg in local.identities : cfg.workflows if contains(cfg.roles, "ci-scan-build")
  ])))
  mappings = merge([
    for id, cfg in local.identities : {
      for wf in cfg.workflows : "${id}-${trimsuffix(wf, ".yml")}" => { identity = id, workflow = wf, roles = cfg.roles }
    }
  ]...)
}

resource "project_role" "ci" {
  for_each     = local.role_actions
  name         = each.key
  type         = "CUSTOM"
  project_key  = project_project.pyapp.key
  environments = each.value.envs
  actions      = each.value.actions
  depends_on   = [project_environment.custom]
}

resource "platform_oidc_identity_mapping" "workflow" {
  for_each      = local.mappings
  name          = "${var.project_key}-${each.key}"
  description   = "${each.value.workflow} -> ${join(", ", each.value.roles)}"
  provider_name = platform_oidc_configuration.github.name
  project_key   = project_project.pyapp.key
  priority      = index(keys(local.mappings), each.key) + 1

  # job_workflow_ref indica o arquivo do workflow que roda o job, inclusive numa chamada reutilizável.
  # O ref muda (refs/heads/main, refs/tags/vX.Y.Z, refs/pull/N/merge): "*" não atravessa "/"
  # no trial; "**" atravessa (testado em 14/12/2026; "@*" foi recusado com 403 na troca).
  claims_json = jsonencode({
    repository       = var.github_repository
    job_workflow_ref = "${var.github_repository}/.github/workflows/${each.value.workflow}@refs/**"
  })

  token_spec = {
    username   = "gha-${var.project_key}-${each.value.identity}"
    scope      = "applied-permissions/roles:${var.project_key}:${join(",", [for r in each.value.roles : "\"${r}\""])}"
    audience   = "*@*"
    expires_in = 3600
  }

  depends_on = [project_role.ci]
}

# jf build-scan (POST /xray/api/v2/ci/build) e o status do build (POST /api/build/promote)
# exigem permissões de build dadas a um usuário ou grupo: um token só com roles do projeto recebe 403
# nos dois, mesmo com MANAGE_XRAY_MD_BUILD e DEPLOY_BUILD (testado em 15/12/2026).
# O grupo não tem membros. Um identity mapping de projeto não consegue pôr um grupo no escopo do token
# ("Using project scope with admin managed scopes is not allowed"). Por isso o grupo vem de um
# segundo mapping, global, pedido pelo nome só nessas chamadas (build_ops_token em ci/lib.sh).
resource "platform_group" "ci_build_scan" {
  name             = "${var.project_key}-ci-build-scan"
  description      = "CI identities of ${var.project_key}: jf build-scan and build status (OIDC token scope only)"
  auto_join        = false
  admin_privileges = false
}

resource "platform_permission" "ci_build_scan" {
  name = "${var.project_key}-ci-build-scan"
  build = {
    targets = [{
      name             = "${var.project_key}-build-info"
      include_patterns = ["${var.project_key}/**", "${var.project_key}-image-rebuild/**"]
    }]
    actions = {
      groups = [{ name = platform_group.ci_build_scan.name, permissions = ["READ", "ANNOTATE", "WRITE", "SCAN"] }]
    }
  }
}

# Segunda troca dos workflows que varrem builds. Global, com a menor prioridade: a
# troca comum (sem nome de mapping) continua caindo nos mappings de projeto acima, cujos números
# de prioridade são menores; build_ops_token (ci/lib.sh) pede este com identity_mapping_name.
resource "platform_oidc_identity_mapping" "build_scan" {
  name          = "${var.project_key}-build-scan"
  description   = "build scan and status of ${join(", ", local.scan_workflows)} -> group ${platform_group.ci_build_scan.name}"
  provider_name = platform_oidc_configuration.github.name
  priority      = 100

  claims_json = jsonencode({
    repository       = var.github_repository
    job_workflow_ref = [for wf in local.scan_workflows : "${var.github_repository}/.github/workflows/${wf}@refs/**"]
  })

  token_spec = {
    username   = "gha-${var.project_key}-build-scan"
    scope      = "applied-permissions/groups:\"${platform_group.ci_build_scan.name}\""
    audience   = "*@*"
    expires_in = 900
  }

  depends_on = [platform_permission.ci_build_scan]
}
