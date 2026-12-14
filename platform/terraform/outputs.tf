output "oidc_provider_name" {
  description = "Value for the GitHub repository variable JF_OIDC_PROVIDER."
  value       = platform_oidc_configuration.github.name
}

output "repositories" {
  description = "Repository keys created for the project."
  value = sort(concat(
    keys(local.local_repos),
    keys(local.remote_repos),
    [
      artifactory_local_docker_v2_repository.cache.key,
      artifactory_local_helmoci_repository.helm.key,
      artifactory_virtual_pypi_repository.pypi.key,
      artifactory_virtual_docker_repository.docker.key,
    ],
  ))
}

output "oidc_identity_mappings" {
  description = "Identity mapping per workflow."
  value       = { for k, m in platform_oidc_identity_mapping.workflow : k => m.description }
}

output "cleanup_policies" {
  description = "Cleanup Policy per repository (DEV and BuildKit cache only)."
  value       = { for k, c in artifactory_package_cleanup_policy.pyapp : c.key => c.search_criteria.repos }
}
