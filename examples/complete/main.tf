# Complete call: every section, against existing resources found by the Libre DevOps naming
# convention. Plan 1 is not used here: the build agent is excluded (Free), the jump box gets
# just-in-time SSH (which needs Defender for Servers Plan 2 on the subscription), an API Management
# API is onboarded to Defender for APIs (billed through the Api plan), and SQL vulnerability
# assessment is pinned on with a baseline (Defender for Azure SQL). See the README's Cost section.
locals {
  rg_name          = "rg-${var.short}-${var.loc}-${terraform.workspace}-001"
  jump_box_name    = "vm-${var.short}-${var.loc}-${terraform.workspace}-001"
  build_agent_name = "vm-${var.short}-${var.loc}-${terraform.workspace}-002"
  apim_name        = "apim-${var.short}-${var.loc}-${terraform.workspace}-001"
  sql_server_name  = "sql-${var.short}-${var.loc}-${terraform.workspace}-001"
  sql_db_name      = "sqldb-${var.short}-${var.loc}-${terraform.workspace}-001"
}

data "azurerm_resource_group" "workload" {
  name = local.rg_name
}

data "azurerm_virtual_machine" "jump_box" {
  name                = local.jump_box_name
  resource_group_name = data.azurerm_resource_group.workload.name
}

data "azurerm_virtual_machine" "build_agent" {
  name                = local.build_agent_name
  resource_group_name = data.azurerm_resource_group.workload.name
}

data "azurerm_api_management_api" "echo" {
  name                = var.api_name
  api_management_name = local.apim_name
  resource_group_name = data.azurerm_resource_group.workload.name
  revision            = "1"
}

data "azurerm_mssql_server" "this" {
  name                = local.sql_server_name
  resource_group_name = data.azurerm_resource_group.workload.name
}

data "azurerm_mssql_database" "this" {
  name      = local.sql_db_name
  server_id = data.azurerm_mssql_server.this.id
}

module "defender_for_cloud_resources" {
  source = "../../"

  # Exclude the build agent from the subscription's Defender for Servers plan.
  resource_pricings = {
    build-agent = {
      resource_id = data.azurerm_virtual_machine.build_agent.id
      tier        = "Free"
    }
  }

  # SSH to the jump box only on request, from the admin range, for at most three hours.
  jit_network_access_policies = {
    workload = {
      resource_group_id = data.azurerm_resource_group.workload.id
      location          = data.azurerm_virtual_machine.jump_box.location
      virtual_machines = [
        {
          id = data.azurerm_virtual_machine.jump_box.id
          ports = [
            {
              number                          = 22
              protocol                        = "TCP"
              allowed_source_address_prefixes = var.admin_source_prefixes
              max_request_access_duration     = "PT3H"
            },
          ]
        },
      ]
    }
  }

  api_collections = {
    echo = { api_management_api_id = data.azurerm_api_management_api.echo.id }
  }

  sql_vulnerability_assessments = {
    workload = { resource_id = data.azurerm_mssql_server.this.id }
  }

  # Accept what the latest scan found for VA2108 on the application database, at apply time.
  sql_vulnerability_assessment_baseline_rules = {
    app-va2108 = {
      resource_id = data.azurerm_mssql_database.this.id
      rule_id     = "VA2108"
      latest_scan = true
    }
  }
}
