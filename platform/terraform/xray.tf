# Indexing, policies, watches and the rebuild webhook (spec sections 5 and 7).

# Repository indexing comes from xray_index on each repository (repositories.tf). There is no
# xray_binary_manager_repos here: its list is global and replaces the whole index list, so in an
# instance shared by several projects each apply would unindex the repositories of the others.

resource "xray_binary_manager_builds" "pyapp" {
  id             = "default"
  project_key    = project_project.pyapp.key
  indexed_builds = ["pyapp", "pyapp-image-rebuild", "pyapp-check"]
}

resource "xray_binary_manager_release_bundles_v2" "pyapp" {
  id                        = "default"
  project_key               = project_project.pyapp.key
  indexed_release_bundle_v2 = ["pyapp"]
}

# --- Webhook to the relay (created only when relay_url is set) ----------------------------

resource "xray_webhook" "relay" {
  count       = var.relay_url == "" ? 0 : 1
  name        = "${local.p}RebuildRelay"
  description = "Xray violation -> tools/xray-webhook-relay -> repository_dispatch xray-violation"
  url         = var.relay_url
  headers     = { "X-Relay-Secret" = var.relay_secret }
}

# --- Policies --------------------------------------------------------------------------------

locals {
  security_rules = {
    # Builds, PR and release bundles: block when xray_block is on
    gate = { name = "${local.p}-security", webhooks = [] }
    # PROD repositories: never block downloads, only trigger the rebuild webhook
    prod = { name = "${local.p}-security-prod", webhooks = xray_webhook.relay[*].name }
  }
}

resource "xray_security_policy" "cve" {
  for_each    = local.security_rules
  name        = each.value.name
  description = "CVE High or above with a fix version available"
  type        = "security"
  project_key = project_project.pyapp.key

  rule {
    name     = "high-with-fix"
    priority = 1

    criteria {
      min_severity          = "High"
      fix_version_dependant = true
    }

    actions {
      fail_build                         = each.key == "gate" ? var.xray_block : false
      fail_pull_request                  = each.key == "gate" ? var.xray_block : false
      block_release_bundle_distribution  = false
      block_release_bundle_promotion     = false
      notify_deployer                    = false
      notify_watch_recipients            = false
      create_ticket_enabled              = false
      build_failure_grace_period_in_days = 0
      # The provider rejects an empty set: null when there is no webhook (gate, or relay_url empty)
      webhooks = length(each.value.webhooks) > 0 ? each.value.webhooks : null

      block_download {
        active    = false
        unscanned = false
      }
    }
  }
}

resource "xray_security_policy" "malicious" {
  name        = "${local.p}-malicious"
  description = "Malicious packages always fail the build"
  type        = "security"
  project_key = project_project.pyapp.key

  rule {
    name     = "malicious"
    priority = 1

    criteria {
      malicious_package = true
    }

    actions {
      fail_build                         = true
      fail_pull_request                  = true
      block_release_bundle_distribution  = false
      block_release_bundle_promotion     = false
      notify_deployer                    = false
      notify_watch_recipients            = false
      create_ticket_enabled              = false
      build_failure_grace_period_in_days = 0

      block_download {
        active    = false
        unscanned = false
      }
    }
  }
}

resource "xray_license_policy" "banned" {
  name        = "${local.p}-licenses"
  description = "EXAMPLE banned license list for the demo; the customer's legal team defines the real one"
  type        = "license"
  project_key = project_project.pyapp.key

  rule {
    name     = "banned-licenses"
    priority = 1

    criteria {
      banned_licenses = var.banned_licenses
      allow_unknown   = true
    }

    actions {
      fail_build                         = true
      fail_pull_request                  = true
      block_release_bundle_distribution  = false
      block_release_bundle_promotion     = false
      notify_deployer                    = false
      notify_watch_recipients            = false
      create_ticket_enabled              = false
      custom_severity                    = "High"
      build_failure_grace_period_in_days = 0

      block_download {
        active    = false
        unscanned = false
      }
    }
  }
}

resource "xray_operational_risk_policy" "eol" {
  name        = "${local.p}-operational-risk"
  description = "End-of-life components create a violation without blocking"
  type        = "operational_risk"
  project_key = project_project.pyapp.key

  rule {
    name     = "end-of-life"
    priority = 1

    criteria {
      op_risk_custom {
        use_and_condition = false
        is_eol            = true
      }
    }

    actions {
      fail_build                         = false
      fail_pull_request                  = false
      block_release_bundle_distribution  = false
      block_release_bundle_promotion     = false
      notify_deployer                    = false
      notify_watch_recipients            = false
      create_ticket_enabled              = false
      build_failure_grace_period_in_days = 0

      block_download {
        active    = false
        unscanned = false
      }
    }
  }
}

# --- Watches -------------------------------------------------------------------------------

locals {
  common_policies = {
    (xray_security_policy.malicious.name)   = "security"
    (xray_license_policy.banned.name)       = "license"
    (xray_operational_risk_policy.eol.name) = "operational_risk"
  }
}

resource "xray_watch" "builds" {
  name        = "${local.p}-builds"
  description = "Builds pyapp and pyapp-image-rebuild: build-scan gate on release, rebuild and promotion"
  active      = true
  project_key = project_project.pyapp.key

  # pyapp-check (platform/check-trial.sh) is indexed but stays out of the gate
  dynamic "watch_resource" {
    for_each = toset(["pyapp", "pyapp-image-rebuild"])
    content {
      type       = "build"
      bin_mgr_id = "default"
      name       = watch_resource.value
    }
  }

  dynamic "assigned_policy" {
    for_each = merge(local.common_policies, { (xray_security_policy.cve["gate"].name) = "security" })
    content {
      name = assigned_policy.key
      type = assigned_policy.value
    }
  }
}

resource "xray_watch" "prod" {
  name        = "${local.p}-prod"
  description = "PROD repositories; violations trigger the rebuild webhook"
  active      = var.prod_watch_active
  project_key = project_project.pyapp.key

  dynamic "watch_resource" {
    for_each = {
      (artifactory_local_docker_v2_repository.stage["prod"].key) = "local"
      (artifactory_local_pypi_repository.stage["prod"].key)      = "local"
    }
    content {
      type       = "repository"
      bin_mgr_id = "default"
      name       = watch_resource.key
      repo_type  = watch_resource.value

      filter {
        type  = "regex"
        value = ".*"
      }
    }
  }

  dynamic "assigned_policy" {
    for_each = merge(local.common_policies, { (xray_security_policy.cve["prod"].name) = "security" })
    content {
      name = assigned_policy.key
      type = assigned_policy.value
    }
  }

  # The watched repositories must exist and be indexed (xray_index) first
  depends_on = [artifactory_local_docker_v2_repository.stage, artifactory_local_pypi_repository.stage]
}

resource "xray_watch" "release_bundles" {
  name        = "${local.p}-release-bundles"
  description = "Release Bundles v2 of project ${local.p}"
  active      = true
  project_key = project_project.pyapp.key

  # All Release Bundles v2 of the project: a watch on the bundle "pyapp" by name is refused
  # until the first release creates it
  watch_resource {
    type       = "all-releaseBundlesV2"
    bin_mgr_id = "default"
  }

  dynamic "assigned_policy" {
    for_each = merge(local.common_policies, { (xray_security_policy.cve["gate"].name) = "security" })
    content {
      name = assigned_policy.key
      type = assigned_policy.value
    }
  }

  depends_on = [xray_binary_manager_release_bundles_v2.pyapp]
}
