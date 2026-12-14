# GitHub Actions without fixed secrets: OIDC integration plus one identity mapping per
# workflow group, each one with the minimum project roles (spec section 3).
# Check the claims of a real GitHub token before relying on the mappings (docs/preparacao.md).

resource "platform_oidc_configuration" "github" {
  name          = var.oidc_provider_name
  description   = "GitHub Actions of ${var.github_repository}"
  issuer_url    = "https://token.actions.githubusercontent.com"
  provider_type = "GitHub"
  organization  = split("/", var.github_repository)[0]
}

locals {
  role_actions = {
    # Resolution through remotes and virtuals, including the first download that fills the cache
    ci-deps = { envs = [local.env.deps], actions = ["READ_REPOSITORY", "DEPLOY_CACHE_REPOSITORY"] }
    # Read every stage, builds and bundles; trigger Xray scans (jf audit, docker scan, build-scan)
    ci-read = {
      envs    = [local.env.dev, local.env.qa, local.env.prod]
      actions = ["READ_REPOSITORY", "READ_BUILD", "READ_RELEASE_BUNDLE", "TRIGGER_SECURITY"]
    }
    # Publish in DEV: wheel, lock, reports, image, build info and Release Bundle
    ci-publish = {
      envs = [local.env.dev]
      actions = [
        "READ_REPOSITORY", "ANNOTATE_REPOSITORY", "DEPLOY_CACHE_REPOSITORY",
        "READ_BUILD", "ANNOTATE_BUILD", "DEPLOY_BUILD",
        "READ_RELEASE_BUNDLE", "ANNOTATE_RELEASE_BUNDLE", "CREATE_RELEASE_BUNDLE",
        "TRIGGER_SECURITY",
      ]
    }
    # BuildKit cache, read only: the PR candidate image uses it without exporting (CACHE_EXPORT=0)
    ci-cache-read = { envs = [local.env.cache], actions = ["READ_REPOSITORY"] }
    # BuildKit cache: the only place where overwrite is allowed
    ci-cache = {
      envs    = [local.env.cache]
      actions = ["READ_REPOSITORY", "DEPLOY_CACHE_REPOSITORY", "DELETE_OVERWRITE_REPOSITORY"]
    }
    # Promotion: the only identity that writes to QA, PROD and pyapp-pypi-release-local
    ci-promote = {
      envs = [local.env.qa, local.env.prod]
      actions = [
        "READ_REPOSITORY", "ANNOTATE_REPOSITORY", "DEPLOY_CACHE_REPOSITORY",
        "READ_BUILD", "ANNOTATE_BUILD", "TRIGGER_SECURITY",
      ]
    }
    # Manual deploy and rollback (deploy.yml): read images of QA and PROD; the chart is in DEPS
    ci-deploy = { envs = [local.env.qa, local.env.prod], actions = ["READ_REPOSITORY"] }
  }

  # workflow file => roles
  identities = {
    reader = {
      workflows = ["pr.yml", "frogbot-scan.yml"]
      roles     = ["ci-deps", "ci-read", "ci-cache-read"]
    }
    publisher = {
      workflows = ["release.yml", "rebuild.yml"]
      roles     = ["ci-deps", "ci-read", "ci-publish", "ci-cache"]
    }
    promoter = {
      workflows = ["promote.yml"]
      roles     = ["ci-deps", "ci-read", "ci-promote"]
    }
    deployer = {
      workflows = ["deploy.yml"]
      roles     = ["ci-deps", "ci-deploy"]
    }
  }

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

  # job_workflow_ref names the workflow file that runs the job, also inside a reusable call
  claims_json = jsonencode({
    repository       = var.github_repository
    job_workflow_ref = "${var.github_repository}/.github/workflows/${each.value.workflow}@*"
  })

  token_spec = {
    username   = "gha-${var.project_key}-${each.value.identity}"
    scope      = "applied-permissions/roles:${var.project_key}:${join(",", [for r in each.value.roles : "\"${r}\""])}"
    audience   = "*@*"
    expires_in = 3600
  }

  depends_on = [project_role.ci]
}
