<!--
  Header for the minimal example README. Edit this file, then run `just docs`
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


# Minimal example

Turns Defender for Servers off for one existing virtual machine (`tier = "Free"`), for example a
build agent that should not carry the subscription's Plan 1 or Plan 2 charge. Nothing here bills:
Free removes the plan from the machine. The machine is found by the Libre DevOps naming convention
(`vm-<short>-<loc>-<workspace>-001` in `rg-<short>-<loc>-<workspace>-001`).

If the subscription has no Defender for Servers plan, the module warns that the setting changes
nothing. `just e2e minimal` applies then always destroys, and needs `DEFENDER_ACCEPT_BILLING=yes`
like every apply in this repository.

[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)

<!-- BEGIN_TF_DOCS -->
## Example configuration

```hcl
# Minimal call: turn Defender for Servers off for one existing machine (tier Free), for example a
# build agent that should not carry the subscription's Plan 1 or Plan 2 charge. Nothing here bills:
# Free removes the plan from the machine.
locals {
  rg_name = "rg-${var.short}-${var.loc}-${terraform.workspace}-001"
  vm_name = "vm-${var.short}-${var.loc}-${terraform.workspace}-001"
}

data "azurerm_virtual_machine" "build_agent" {
  name                = local.vm_name
  resource_group_name = local.rg_name
}

module "defender_for_cloud_resources" {
  source = "../../"

  resource_pricings = {
    build-agent = {
      resource_id = data.azurerm_virtual_machine.build_agent.id
      tier        = "Free"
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
| [azurerm_virtual_machine.build_agent](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/data-sources/virtual_machine) | data source |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_loc"></a> [loc](#input\_loc) | Outfix: short Azure region code used in the target resources' names. | `string` | `"eun"` | no |
| <a name="input_managed_identity_client_id"></a> [managed\_identity\_client\_id](#input\_managed\_identity\_client\_id) | Client id of the user-assigned managed identity Terraform signs in as. Null for a system-assigned identity. | `string` | `null` | no |
| <a name="input_short"></a> [short](#input\_short) | Infix: short product code used in the target resources' names. | `string` | `"ldo"` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_resource_pricing_ids"></a> [resource\_pricing\_ids](#output\_resource\_pricing\_ids) | Map of resource\_pricings key to the resource-level pricing id. |
| <a name="output_subscription_plans"></a> [subscription\_plans](#output\_subscription\_plans) | The subscription plans the module read for its checks. |
<!-- END_TF_DOCS -->
