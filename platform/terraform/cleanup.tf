# Retenção (seção 9 da especificação): Cleanup Policies só nos repositórios de DEV e no cache do BuildKit.
# Nunca em QA, PROD ou <project>-pypi-release-local: eles guardam as versões de rollback.
# Apagar uma cópia de DEV não quebra o rebuild, que numera as imagens considerando os três estágios.
#
# O provider aceita condições de tempo OU keep_last_n_versions, nunca os dois; por isso as policies
# usam só a idade. A API cria toda policy inativa: rode o apply uma vez com cleanup_enabled=false (padrão)
# e depois ative as policies com -var cleanup_enabled=true ou pela UI (docs/preparacao.md).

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
  cron_expression = "0 30 6 ? * SUN" # domingo, 06:30 (fuso do servidor)
  enabled         = var.cleanup_enabled
  skip_trashcan   = false # itens apagados vão para a Trash Can, se ela estiver ativa

  search_criteria = {
    package_types          = [each.value.type]
    repos                  = [each.value.repo]
    included_packages      = ["**"]
    included_projects      = [] # policy no nível do projeto (project_key): o provider exige a lista vazia
    created_before_in_days = each.value.days
  }
}
