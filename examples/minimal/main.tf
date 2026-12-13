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
