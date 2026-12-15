# GitHub Actions without fixed secrets: OIDC integration plus one identity mapping per
# workflow group, each one with the minimum project roles (spec section 3).
# Check the claims of a real GitHub token before relying on the mappings (docs/preparacao.md).

resource "platform_oidc_configuration" "github" {
  name          = coalesce(var.oidc_provider_name, "github-${var.project_key}")
  description   = "GitHub Actions of ${var.github_repository}"
  issuer_url    = "https://token.actions.githubusercontent.com"
  provider_type = "GitHub"
  organization  = split("/", var.github_repository)[0]
}

locals {
  role_actions = {
    # Resolution through remotes and virtuals, including the first download that fills the cache
    ci-deps = { envs = [local.env.deps], actions = ["READ_REPOSITORY", "DEPLOY_CACHE_REPOSITORY"] }
    # Read every stage, builds and bundles (jf audit and jf docker scan need no extra action).
    # TRIGGER_SECURITY is an admin action: the platform refuses it in a CUSTOM role.
    ci-read = {
      envs    = [local.env.dev, local.env.qa, local.env.prod]
      actions = ["READ_REPOSITORY", "READ_BUILD", "READ_RELEASE_BUNDLE"]
    }
    # jf build-scan (release, rebuild and promotion): the build info lives in pyapp-build-info (DEV)
    ci-scan-build = { envs = [local.env.dev], actions = ["READ_BUILD", "MANAGE_XRAY_MD_BUILD"] }
    # Publish in DEV: wheel, lock, reports, image, build info and Release Bundle
    ci-publish = {
      envs = [local.env.dev]
      actions = [
        "READ_REPOSITORY", "ANNOTATE_REPOSITORY", "DEPLOY_CACHE_REPOSITORY",
        "READ_BUILD", "ANNOTATE_BUILD", "DEPLOY_BUILD",
        "READ_RELEASE_BUNDLE", "ANNOTATE_RELEASE_BUNDLE", "CREATE_RELEASE_BUNDLE",
      ]
    }
    # BuildKit cache, read only: the PR candidate image uses it without exporting (CACHE_EXPORT=0)
    ci-cache-read = { envs = [local.env.cache], actions = ["READ_REPOSITORY"] }
    # Frogbot results repository only (pyapp-frogbot, environment FROGBOT)
    ci-frogbot = { envs = [local.env.frogbot], actions = ["READ_REPOSITORY", "ANNOTATE_REPOSITORY", "DEPLOY_CACHE_REPOSITORY"] }
    # BuildKit cache: the only place where overwrite is allowed
    ci-cache = {
      envs    = [local.env.cache]
      actions = ["READ_REPOSITORY", "DEPLOY_CACHE_REPOSITORY", "DELETE_OVERWRITE_REPOSITORY"]
    }
    # Promotion: the only identity that writes to QA, PROD and <project>-pypi-release-local
    # (docker-promote and jf rt copy of the build files; ci/promote.sh)
    ci-promote = {
      envs    = [local.env.qa, local.env.prod]
      actions = ["READ_REPOSITORY", "ANNOTATE_REPOSITORY", "DEPLOY_CACHE_REPOSITORY"]
    }
    # Manual deploy and rollback (deploy.yml): read images of QA and PROD; the chart is in DEPS
    ci-deploy = { envs = [local.env.qa, local.env.prod], actions = ["READ_REPOSITORY"] }
  }

  # workflow file => roles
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

  # Workflows whose identity scans builds (jf build-scan): they also use the build_scan mapping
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

  # job_workflow_ref names the workflow file that runs the job, also inside a reusable call.
  # The ref varies (refs/heads/main, refs/tags/vX.Y.Z, refs/pull/N/merge): "*" does not cross "/"
  # in the trial, "**" does (tested on 2026-12-14; "@*" was refused with 403 in the exchange).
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

# jf build-scan (POST /xray/api/v2/ci/build) and the build status (POST /api/build/promote)
# need build permissions granted to a user or group: a token with only project roles gets 403
# on both, even with MANAGE_XRAY_MD_BUILD and DEPLOY_BUILD (tested on 2026-12-15).
# The group has no members. A project identity mapping cannot put a group in the token scope
# ("Using project scope with admin managed scopes is not allowed"), so the group comes from a
# second, global mapping, requested by name only for those calls (build_ops_token in ci/lib.sh).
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

# Second exchange of the workflows that scan builds. Global, with the lowest priority: the
# ordinary exchange (no mapping name) still lands on the project mappings above, whose priority
# numbers are smaller; build_ops_token (ci/lib.sh) asks for this one with identity_mapping_name.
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
