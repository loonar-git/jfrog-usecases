resource "project_project" "pyapp" {
  key                             = var.project_key
  display_name                    = var.project_key == "pyapp" ? "pyapp" : "pyapp-${var.project_key}"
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

# DEV e PROD já vêm na plataforma. Ambientes custom recebem a chave do projeto como prefixo (pyapp-QA).
resource "project_environment" "custom" {
  for_each    = toset(["QA", "DEPS", "CACHE", "FROGBOT"])
  name        = each.key
  project_key = project_project.pyapp.key
}

locals {
  env = {
    dev     = "DEV"
    qa      = "${var.project_key}-QA"
    prod    = "PROD"
    deps    = "${var.project_key}-DEPS"    # remotes, virtuals e o chart Helm: entradas só de leitura
    cache   = "${var.project_key}-CACHE"   # cache do BuildKit: o único repositório que aceita sobrescrita
    frogbot = "${var.project_key}-FROGBOT" # resultados das varreduras do Frogbot (CycloneDX), gravados pelas identidades do PR
  }
}

# Stages & Lifecycle: registro de DEV -> QA -> PROD. A promoção em si é feita por build promotion.
# Na plataforma, todo ambiente também é um estágio: project_environment.custom["QA"] já
# cria o estágio pyapp-QA (um platform_lifecycle_stage separado com esse nome é recusado como
# duplicado). DEV e PROD são estágios globais; PROD é o estágio de release e fica fora da lista.
resource "platform_lifecycle" "pyapp" {
  project_key    = project_project.pyapp.key
  promote_stages = ["DEV", local.env.qa]
  depends_on     = [project_environment.custom]
}
