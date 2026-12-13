<!--
  Header for the complete example README. Edit this file, then run `just docs`
  (or ./Sort-LdoTerraform.ps1 -IncludeExamples) to regenerate the section between the markers.
  The example's main.tf is embedded into the README automatically (see .terraform-docs.yml).
-->
<div align="center">
  <a href="https://libredevops.org">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://libredevops.org/assets/libre-devops-white.png">
      <img alt="Libre DevOps" src="https://libredevops.org/assets/libre-devops-black.png" width="200">
    </picture>
  </a>
</div>


# Complete example

Every section, against existing resources found by the Libre DevOps naming convention:

- the build agent excluded from Defender for Servers (`tier = "Free"`);
- just-in-time SSH to the jump box from the admin range, for at most three hours (needs Defender for
  Servers Plan 2 on the subscription);
- an API Management API onboarded to Defender for APIs (billed through the subscription's `Api`
  plan by API traffic);
- SQL vulnerability assessment pinned on for the SQL server, with a baseline for rule VA2108 taken
  from the latest scan (needs Defender for Azure SQL).

The default admin range is a documentation value (`203.0.113.0/24`, RFC 5737): replace it with your
own. Applying this changes billable Defender settings, so `just e2e complete` needs
`DEFENDER_ACCEPT_BILLING=yes`; read the module README's Cost section first.

[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)

<!-- BEGIN_TF_DOCS -->
## Example configuration

```hcl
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
```

## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.9.0, < 2.0.0 |
| <a name="requirement_azapi"></a> [azapi](#requirement\_azapi) | >= 2.14.0, < 3.0.0 |
| <a name="requirement_azurerm"></a> [azurerm](#requirement\_azurerm) | >= 5.0.0, < 6.0.0 |

## Providers

| Name | Version |
| ---- | ------- |
| <a name="provider_azurerm"></a> [azurerm](#provider\_azurerm) | >= 5.0.0, < 6.0.0 |

## Modules

| Name | Source | Version |
| ---- | ------ | ------- |
| <a name="module_defender_for_cloud_resources"></a> [defender\_for\_cloud\_resources](#module\_defender\_for\_cloud\_resources) | ../../ | n/a |

## Resources

| Name | Type |
| ---- | ---- |
| [azurerm_api_management_api.echo](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/data-sources/api_management_api) | data source |
| [azurerm_mssql_database.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/data-sources/mssql_database) | data source |
| [azurerm_mssql_server.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/data-sources/mssql_server) | data source |
| [azurerm_resource_group.workload](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/data-sources/resource_group) | data source |
| [azurerm_virtual_machine.build_agent](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/data-sources/virtual_machine) | data source |
| [azurerm_virtual_machine.jump_box](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/data-sources/virtual_machine) | data source |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_admin_source_prefixes"></a> [admin\_source\_prefixes](#input\_admin\_source\_prefixes) | Source addresses a just-in-time request may open SSH to. The default is a documentation range (RFC 5737): replace it with your admin network. | `list(string)` | <pre>[<br/>  "203.0.113.0/24"<br/>]</pre> | no |
| <a name="input_api_name"></a> [api\_name](#input\_api\_name) | Name of the API Management API to onboard to Defender for APIs. | `string` | `"echo-api"` | no |
| <a name="input_loc"></a> [loc](#input\_loc) | Outfix: short Azure region code used in the target resources' names. | `string` | `"eun"` | no |
| <a name="input_managed_identity_client_id"></a> [managed\_identity\_client\_id](#input\_managed\_identity\_client\_id) | Client id of the user-assigned managed identity Terraform signs in as. Null for a system-assigned identity. | `string` | `null` | no |
| <a name="input_short"></a> [short](#input\_short) | Infix: short product code used in the target resources' names. | `string` | `"ldo"` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_api_collections"></a> [api\_collections](#output\_api\_collections) | What Defender for APIs reports for each onboarded API. |
| <a name="output_jit_network_access_policy_ids"></a> [jit\_network\_access\_policy\_ids](#output\_jit\_network\_access\_policy\_ids) | Map of jit\_network\_access\_policies key to the JIT policy id. |
| <a name="output_resource_pricing_ids"></a> [resource\_pricing\_ids](#output\_resource\_pricing\_ids) | Map of resource\_pricings key to the resource-level pricing id. |
| <a name="output_sql_vulnerability_assessment_baseline_rule_ids"></a> [sql\_vulnerability\_assessment\_baseline\_rule\_ids](#output\_sql\_vulnerability\_assessment\_baseline\_rule\_ids) | Map of baseline key to the baseline rule id. |
| <a name="output_sql_vulnerability_assessment_ids"></a> [sql\_vulnerability\_assessment\_ids](#output\_sql\_vulnerability\_assessment\_ids) | Map of sql\_vulnerability\_assessments key to the settings id. |
| <a name="output_subscription_plans"></a> [subscription\_plans](#output\_subscription\_plans) | The subscription plans the module read for its checks. |
<!-- END_TF_DOCS -->
