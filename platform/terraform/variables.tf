variable "project_key" {
  description = "JFrog project key of this fork; every repository, policy, watch and OIDC name starts with it. One key per participant in a shared instance (docs/preparacao.md, section 0)."
  type        = string
  default     = "pyapp"

  validation {
    condition     = can(regex("^[a-z][a-z0-9]{1,31}$", var.project_key))
    error_message = "Lowercase letters and digits, starting with a letter, 2 to 32 characters."
  }
}

variable "github_repository" {
  description = "GitHub repository in owner/name form, used by the OIDC identity mappings."
  type        = string

  validation {
    condition     = can(regex("^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$", var.github_repository))
    error_message = "Use the owner/name form."
  }
}

variable "oidc_provider_name" {
  description = "Name of the OIDC integration that GitHub Actions uses (repository variable JF_OIDC_PROVIDER). Empty: github-<project_key>."
  type        = string
  default     = ""
}

variable "xray_block" {
  description = "Turns on the blocking actions (Fail Build and Fail Pull Request) of the security policies. false only while preparing the demo data (spec section 10)."
  type        = bool
  default     = true
}

variable "prod_watch_active" {
  description = "Activates the <project>-prod watch, whose violations trigger the rebuild webhook."
  type        = bool
  default     = true
}

variable "relay_url" {
  description = "Public HTTPS URL of tools/xray-webhook-relay. Empty: the Xray webhook is not created."
  type        = string
  default     = ""
}

variable "relay_secret" {
  description = "Shared secret sent by Xray in the X-Relay-Secret header. Pass it with TF_VAR_relay_secret, never in a versioned file."
  type        = string
  default     = ""
  sensitive   = true
}

variable "banned_licenses" {
  description = "EXAMPLE list of forbidden licenses for the demo. The customer's legal team defines the real list."
  type        = list(string)
  default     = ["AGPL-1.0", "AGPL-3.0", "SSPL-1.0", "BUSL-1.1"]
}

variable "cleanup_enabled" {
  description = "Turns on the Cleanup Policies. The API creates them inactive: the first apply must use false."
  type        = bool
  default     = false
}

variable "cleanup_dev_days" {
  description = "Age in days after which packages in the DEV repositories are deleted."
  type        = number
  default     = 30
}

variable "cleanup_cache_days" {
  description = "Age in days after which BuildKit cache entries in <project>-docker-cache-local are deleted."
  type        = number
  default     = 14
}
