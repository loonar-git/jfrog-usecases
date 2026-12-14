resource "project_project" "pyapp" {
  key                             = var.project_key
  display_name                    = "pyapp"
  description                     = "JFrog Platform demo: Python app, wheel, lock and Docker image"
  block_deployments_on_limit      = false
  email_notification              = false
  use_project_repository_resource = true
  use_project_role_resource       = true
  use_project_user_resource       = true
  use_project_group_resource      = true

  admin_privileges {
    manage_members   = true
    manage_resources = true
    index_resources  = true
  }
}

# DEV and PROD are built in. Custom environments get the project key as prefix (pyapp-QA).
resource "project_environment" "custom" {
  for_each    = toset(["QA", "DEPS", "CACHE"])
  name        = each.key
  project_key = project_project.pyapp.key
}

locals {
  env = {
    dev   = "DEV"
    qa    = "${var.project_key}-QA"
    prod  = "PROD"
    deps  = "${var.project_key}-DEPS"  # remotes, virtuals and the Helm chart: read-only inputs
    cache = "${var.project_key}-CACHE" # BuildKit cache: the only overwritable repository
  }
}

# Stages & Lifecycle: record of DEV -> QA -> PROD. Promotion itself is done by build promotion.
resource "platform_lifecycle_stage" "stage" {
  for_each    = toset(["DEV", "QA"])
  name        = "${var.project_key}-${each.key}"
  project_key = project_project.pyapp.key
  category    = "promote"
}

resource "platform_lifecycle" "pyapp" {
  project_key    = project_project.pyapp.key
  promote_stages = [for s in ["DEV", "QA"] : platform_lifecycle_stage.stage[s].name]
}
