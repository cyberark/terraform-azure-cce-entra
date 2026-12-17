variable "entra_id" {
  description = "The Microsoft Entra tenant ID."
  type        = string
}

variable "sia" {
  description = "SIA configuration."
  type = object({
    enable = optional(bool, true)
  })
  default = { enable = false }
}

variable "sca" {
  description = "SCA configuration. When enable is true, shared_resources (from commons output) is required; only the Microsoft Entra tenant consumes it and does not create SCA resources. Pass through add_permissions_to_manage_cluster and resource_k8s_custom_role_id from commons; when true, assigns the K8s custom role at the root management group."
  type = object({
    enable = optional(bool, true)
    shared_resources = optional(object({
      version                           = optional(string)
      entra_app_id                      = optional(string)
      entra_custom_role_id              = optional(string)
      entra_wif_user_id                 = optional(string)
      resource_app_id                   = optional(string)
      resource_custom_role_id           = optional(string)
      resource_wif_user_id              = optional(string)
      add_permissions_to_manage_cluster = optional(bool, false)
      resource_k8s_custom_role_id       = optional(string)
    }), null)
  })
  default = { enable = false, shared_resources = null }

  validation {
    condition = (
      !var.sca.enable ||
      (var.sca.shared_resources != null &&
        try(var.sca.shared_resources.entra_app_id, null) != null &&
        try(var.sca.shared_resources.entra_custom_role_id, null) != null &&
        try(var.sca.shared_resources.entra_wif_user_id, null) != null &&
        try(var.sca.shared_resources.resource_app_id, null) != null &&
        try(var.sca.shared_resources.resource_custom_role_id, null) != null &&
      try(var.sca.shared_resources.resource_wif_user_id, null) != null)
    )
    error_message = "When SCA is enabled (sca.enable = true), sca.shared_resources must be set and must include all fields: entra_app_id, entra_custom_role_id, entra_wif_user_id, resource_app_id, resource_custom_role_id, resource_wif_user_id (from commons output)."
  }

  validation {
    condition = (
      !var.sca.enable ||
      try(var.sca.shared_resources.add_permissions_to_manage_cluster, false) ==
      (try(var.sca.shared_resources.resource_k8s_custom_role_id, null) != null)
    )
    error_message = "add_permissions_to_manage_cluster and resource_k8s_custom_role_id must both either be set or not set. No mixed values."
  }
}


variable "secrets_hub" {
  description = "Secrets Hub configuration. When enable is true, shared_resources (the secrets_hub output of the Commons module) is required. This module does not create the Secrets Hub application or custom role; it assigns the Secrets Hub roles at the root management group and registers Secrets Hub in CCE. create_stores_enabled: Create all secret stores in an enabled state in Secrets Hub. Also affects secret stores discovered after onboarding. Private network Azure Key Vaults are always created as Disabled."
  type = object({
    enable = optional(bool, false)
    shared_resources = optional(object({
      version                   = optional(string)
      app_id                    = optional(string)
      custom_role_id            = optional(string)
      identity_trusted_username = optional(string)
    }), null)
    create_stores_enabled = optional(bool, false)
  })
  default = { enable = false, shared_resources = null, create_stores_enabled = false }

  validation {
    condition = (
      !var.secrets_hub.enable ||
      (var.secrets_hub.shared_resources != null &&
        try(var.secrets_hub.shared_resources.app_id, null) != null &&
        try(var.secrets_hub.shared_resources.custom_role_id, null) != null &&
      try(var.secrets_hub.shared_resources.identity_trusted_username, null) != null)
    )
    error_message = "When Secrets Hub is enabled (secrets_hub.enable = true), secrets_hub.shared_resources must be set and must include app_id, custom_role_id and identity_trusted_username (from the commons secrets_hub output)."
  }
}

variable "cds" {
  description = "CDS configuration. When enable is true, shared_resources (from commons output) is required. The Microsoft Entra tenant only consumes it, assigns the resource app at the root management group and reports both CDS apps to CCE. The Entra app's root management group assignment is owned by commons."
  type = object({
    enable = optional(bool, false)
    shared_resources = optional(object({
      version                 = optional(string)
      entra_app_id            = optional(string)
      entra_wif_user_id       = optional(string)
      resource_app_id         = optional(string)
      resource_custom_role_id = optional(string)
      resource_wif_user_id    = optional(string)
    }), null)
  })
  default = { enable = false, shared_resources = null }

  validation {
    condition = (
      !var.cds.enable ||
      (var.cds.shared_resources != null &&
        try(length(var.cds.shared_resources.entra_app_id), 0) > 0 &&
        try(length(var.cds.shared_resources.entra_wif_user_id), 0) > 0 &&
        try(length(var.cds.shared_resources.resource_app_id), 0) > 0 &&
        try(length(var.cds.shared_resources.resource_custom_role_id), 0) > 0 &&
      try(length(var.cds.shared_resources.resource_wif_user_id), 0) > 0)
    )
    error_message = "When CDS is enabled (cds.enable = true), cds.shared_resources must be set with the entra_app_id, entra_wif_user_id, resource_app_id, resource_custom_role_id, and resource_wif_user_id (from commons output). Enable CDS in commons before enabling it here, and disable it here before disabling it in commons."
  }
}
