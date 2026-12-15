# Retention (spec section 9): Cleanup Policies only on the DEV repositories and on the BuildKit cache.
# Never on QA, PROD or <project>-pypi-release-local: they keep the rollback versions.
# Deleting a DEV copy does not break the rebuild, which numbers images across the three stages.
#
# The provider allows time conditions OR keep_last_n_versions, never both, so the policies use
# age only. The API creates every policy inactive: apply once with cleanup_enabled=false (default),
# then turn the policies on with -var cleanup_enabled=true or in the UI (docs/preparacao.md).

locals {
  cleanup_policies = {
    docker-dev  = { repo = artifactory_local_docker_v2_repository.stage["dev"].key, type = "docker", days = var.cleanup_dev_days }
    pypi-dev    = { repo = artifactory_local_pypi_repository.stage["dev"].key, type = "pypi", days = var.cleanup_dev_days }
    generic-dev = { repo = artifactory_local_generic_repository.stage["dev"].key, type = "generic", days = var.cleanup_dev_days }
    cache       = { repo = artifactory_local_docker_v2_repository.cache.key, type = "docker", days = var.cleanup_cache_days }
  }
}

resource "artifactory_package_cleanup_policy" "pyapp" {
  for_each        = local.cleanup_policies
  key             = "${var.project_key}-cleanup-${each.key}"
  description     = "Delete packages of ${each.value.repo} created more than ${each.value.days} days ago"
  project_key     = project_project.pyapp.key
  cron_expression = "0 30 6 ? * SUN" # Sunday 06:30 (server time zone)
  enabled         = var.cleanup_enabled
  skip_trashcan   = false # deleted items go to the Trash Can, if it is on

  search_criteria = {
    package_types          = [each.value.type]
    repos                  = [each.value.repo]
    included_packages      = ["**"]
    included_projects      = [] # project-level policy (project_key): the provider requires it empty
    created_before_in_days = each.value.days
  }
}
