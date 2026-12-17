terraform {
  required_version = ">= 1.8.5"
  required_providers {
    idsec = {
      source  = "cyberark/idsec"
      version = "0.12.1"
    }
  }
}

data "idsec_cce_azure_identity_params" "get_wif_data" {}

locals {
  cce_wif_data               = data.idsec_cce_azure_identity_params.get_wif_data.identity_params["cloud_onboarding"]
  sia_wif_data               = try(data.idsec_cce_azure_identity_params.get_wif_data.identity_params["dpa"], null)
  at_least_1_service_enabled = var.sia.enable == true || var.sca.enable == true || var.secrets_hub.enable == true || var.cds.enable == true
}
# Service versions this module registers in CCE. The commons module exposes the version of the resources it
# created in the `version` field of each service output, and the two must match: otherwise this module would
# register a service version whose resources (roles, apps, permissions) are not the ones commons created.
# Update the commons module to the release that matches this module before applying.
locals {
  sca_service_version         = "0.0.4"
  secrets_hub_service_version = "0.0.4"
  cds_service_version         = "2.1.1"
}

resource "terraform_data" "service_version_check" {
  lifecycle {
    precondition {
      condition     = !(var.sca.enable && var.sca.shared_resources != null) || try(var.sca.shared_resources.version, null) == local.sca_service_version
      error_message = "SCA version mismatch: this module registers SCA version ${local.sca_service_version}, but sca.shared_resources.version is '${coalesce(try(var.sca.shared_resources.version, null), "not set")}'. Update the commons module to the release that provides SCA version ${local.sca_service_version} and pass its sca output."
    }
    precondition {
      condition     = !(var.secrets_hub.enable && var.secrets_hub.shared_resources != null) || try(var.secrets_hub.shared_resources.version, null) == local.secrets_hub_service_version
      error_message = "Secrets Hub version mismatch: this module registers Secrets Hub version ${local.secrets_hub_service_version}, but secrets_hub.shared_resources.version is '${coalesce(try(var.secrets_hub.shared_resources.version, null), "not set")}'. Update the commons module to the release that provides Secrets Hub version ${local.secrets_hub_service_version} and pass its secrets_hub output."
    }
    precondition {
      condition     = !(var.cds.enable && var.cds.shared_resources != null) || try(var.cds.shared_resources.version, null) == local.cds_service_version
      error_message = "CDS version mismatch: this module registers CDS version ${local.cds_service_version}, but cds.shared_resources.version is '${coalesce(try(var.cds.shared_resources.version, null), "not set")}'. Update the commons module to the release that provides CDS version ${local.cds_service_version} and pass its cds output."
    }
  }
}

module "cce" {
  source            = "./modules/cce"
  entra_id          = var.entra_id
  identity_issuer   = local.cce_wif_data["identity_app_issuer"]
  identity_user_id  = local.cce_wif_data["identity_user_id"]
  identity_audience = local.cce_wif_data["identity_app_audience"]
  count             = local.at_least_1_service_enabled ? 1 : 0
}


module "sia" {
  source            = "./modules/sia"
  entra_id          = var.entra_id
  identity_issuer   = local.sia_wif_data["identity_app_issuer"]
  identity_user_id  = local.sia_wif_data["identity_user_id"]
  identity_audience = local.sia_wif_data["identity_app_audience"]
  count             = var.sia.enable ? 1 : 0
}

module "sca" {
  source           = "./modules/sca"
  count            = var.sca.enable && var.sca.shared_resources != null ? 1 : 0
  entra_id         = var.entra_id
  shared_resources = var.sca.shared_resources

  depends_on = [terraform_data.service_version_check]
}

module "secrets_hub" {
  source           = "./modules/secrets_hub"
  count            = var.secrets_hub.enable ? 1 : 0
  entra_id         = var.entra_id
  shared_resources = var.secrets_hub.shared_resources

  depends_on = [terraform_data.service_version_check]
}

module "cds" {
  source   = "./modules/cds"
  count    = var.cds.enable && var.cds.shared_resources != null ? 1 : 0
  entra_id = var.entra_id
  shared_resources = {
    resource_app_id         = var.cds.shared_resources.resource_app_id
    resource_custom_role_id = var.cds.shared_resources.resource_custom_role_id
  }

  depends_on = [terraform_data.service_version_check]
}

resource "idsec_cce_azure_entra" "create_entra" {
  entra_id    = var.entra_id
  cce_version = "0.0.1"
  count       = local.at_least_1_service_enabled ? 1 : 0
  cce_resources = {
    appId = module.cce[0].cce_app_id
  }

  # Ensure CCE, SIA (if used), SCA (if used), Secrets Hub (if used), and CDS (if used) are ready before idsec adds the Microsoft Entra tenant
  depends_on = [module.cce, module.sia, module.sca, module.secrets_hub, module.cds]

  # flatten, not concat: the services' resources have different types
  services = flatten([
    # Add SIA if enabled and idsec provides dpa WIF data
    var.sia.enable ? [
      {
        service_name = "dpa"
        version      = "0.0.1"
        resources = {
          application_ids = [module.sia[0].sia_app_id]
        }
      }
    ] : [],
    var.sca.enable && var.sca.shared_resources != null ? [
      {
        service_name = "sca"
        version      = local.sca_service_version
        resources = {
          applications = [
            {
              application_id            = var.sca.shared_resources.entra_app_id
              identity_trusted_username = var.sca.shared_resources.entra_wif_user_id
            },
            {
              application_id            = var.sca.shared_resources.resource_app_id
              identity_trusted_username = var.sca.shared_resources.resource_wif_user_id
            }
          ]
          addPermissionsToManageCluster     = try(var.sca.shared_resources.add_permissions_to_manage_cluster, false) # new camelCase key
          add_permissions_to_manage_cluster = try(var.sca.shared_resources.add_permissions_to_manage_cluster, false) # legacy key
        }
      }
    ] : [],
    var.secrets_hub.enable ? [
      {
        service_name = "secrets_hub"
        version      = local.secrets_hub_service_version
        resources = {
          applications = [
            {
              application_id            = var.secrets_hub.shared_resources.app_id
              identity_trusted_username = var.secrets_hub.shared_resources.identity_trusted_username
            }
          ]
          createStoresEnabled = var.secrets_hub.create_stores_enabled
        }
      }
    ] : [],
    var.cds.enable && var.cds.shared_resources != null ? [
      {
        service_name = "cds"
        version      = local.cds_service_version
        resources = {
          application_ids = [
            var.cds.shared_resources.entra_app_id,
            var.cds.shared_resources.resource_app_id,
          ]
          applications = [
            {
              application_id            = var.cds.shared_resources.entra_app_id
              identity_trusted_username = var.cds.shared_resources.entra_wif_user_id
            },
            {
              application_id            = var.cds.shared_resources.resource_app_id
              identity_trusted_username = var.cds.shared_resources.resource_wif_user_id
            }
          ]
        }
      }
    ] : []
  ])
}