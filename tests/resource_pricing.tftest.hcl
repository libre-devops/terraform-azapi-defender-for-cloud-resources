# Plan-time tests. The azapi provider is mocked, so nothing reaches Azure, but azapi's embedded
# schema still validates every type and body at plan. Needs Terraform 1.11 or later
# (override_during). Subscriptions: 1111 holds the machines with resource-level pricing, 2222 the
# JIT virtual machines, 3333 API Management and 4444 SQL. Every subscription plan read returns
# Defender for Servers Plan 2 (Standard, P2) unless a run overrides it.

mock_provider "azapi" {
  override_during = plan

  mock_resource "azapi_resource" {
    defaults = {
      id = "/subscriptions/11111111-1111-1111-1111-111111111111/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Compute/virtualMachines/vm-ldo-euw-tst-01/providers/Microsoft.Security/pricings/VirtualMachines"
      output = {
        inherited          = "False"
        provisioning_state = "Succeeded"
        display_name       = "Echo API"
        base_url           = "https://apim-ldo-euw-tst-01.azure-api.net/echo"
        state              = "Enabled"
      }
    }
  }

  mock_resource "azapi_update_resource" {
    defaults = {
      id     = "/subscriptions/11111111-1111-1111-1111-111111111111/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Compute/virtualMachines/vm-ldo-euw-tst-01/providers/Microsoft.Security/pricings/VirtualMachines"
      output = { inherited = "False", inherited_from = null }
    }
  }

  mock_data "azapi_resource" {
    defaults = {
      output = { tier = "Standard", sub_plan = "P2", enforce = "False" }
    }
  }
}

run "plan_1_on_a_virtual_machine" {
  command = plan

  variables {
    resource_pricings = {
      vm = { resource_id = "/subscriptions/11111111-1111-1111-1111-111111111111/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Compute/virtualMachines/vm-ldo-euw-tst-01" }
    }
  }

  # The subscription has no Defender for Servers, so Plan 1 on this machine is a real change.
  override_data {
    target = data.azapi_resource.subscription_pricing["11111111-1111-1111-1111-111111111111|VirtualMachines"]
    values = { output = { tier = "Free", sub_plan = null, enforce = "False" } }
  }

  assert {
    condition     = azapi_update_resource.resource_pricing["vm"].type == "Microsoft.Security/pricings@2024-01-01"
    error_message = "Resource-level pricing should use Microsoft.Security/pricings at pricing_api_version."
  }

  assert {
    condition     = azapi_update_resource.resource_pricing["vm"].name == "VirtualMachines"
    error_message = "Resource-level pricing is always the VirtualMachines plan."
  }

  assert {
    condition     = azapi_update_resource.resource_pricing["vm"].parent_id == "/subscriptions/11111111-1111-1111-1111-111111111111/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Compute/virtualMachines/vm-ldo-euw-tst-01"
    error_message = "The pricing should be an extension of the machine itself."
  }

  assert {
    condition     = azapi_update_resource.resource_pricing["vm"].body.properties.pricingTier == "Standard" && azapi_update_resource.resource_pricing["vm"].body.properties.subPlan == "P1"
    error_message = "Standard should send pricingTier Standard with subPlan P1, the only plan Microsoft allows per resource."
  }

  assert {
    condition     = azapi_resource_action.resource_pricing_removed["vm"].method == "DELETE" && azapi_resource_action.resource_pricing_removed["vm"].when == "destroy" && endswith(azapi_resource_action.resource_pricing_removed["vm"].resource_id, "/pricings/VirtualMachines")
    error_message = "Destroying an entry should delete the machine's own setting, which hands it back to its subscription."
  }

  assert {
    condition     = output.resource_pricings["vm"].tier == "Standard"
    error_message = "The resource_pricings output should show the tier for review."
  }

  assert {
    condition     = length(data.azapi_resource.subscription_pricing) == 1
    error_message = "One subscription plan read should be made for the machine's subscription."
  }
}

run "free_excludes_a_machine_and_sends_no_sub_plan" {
  command = plan

  variables {
    resource_pricings = {
      vm = {
        resource_id = "/subscriptions/11111111-1111-1111-1111-111111111111/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Compute/virtualMachines/vm-ldo-euw-tst-01"
        tier        = "Free"
      }
    }
  }

  assert {
    condition     = azapi_update_resource.resource_pricing["vm"].body.properties.pricingTier == "Free"
    error_message = "Free should send pricingTier Free."
  }

  assert {
    condition     = !can(azapi_update_resource.resource_pricing["vm"].body.properties.subPlan)
    error_message = "Free should send no subPlan, as Microsoft's disable example does."
  }
}

run "scale_sets_and_arc_machines_are_accepted" {
  command = plan

  variables {
    resource_pricings = {
      vmss = { resource_id = "/subscriptions/11111111-1111-1111-1111-111111111111/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Compute/virtualMachineScaleSets/vmss-ldo-euw-tst-01", tier = "Free" }
      arc  = { resource_id = "/subscriptions/11111111-1111-1111-1111-111111111111/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.HybridCompute/machines/arc-ldo-euw-tst-01", tier = "Free" }
    }
  }

  assert {
    condition     = length(azapi_update_resource.resource_pricing) == 2
    error_message = "Scale sets and Arc machines support resource-level pricing too."
  }

  assert {
    condition     = length(data.azapi_resource.subscription_pricing) == 1
    error_message = "Two machines in one subscription should share one plan read."
  }
}

run "other_resource_types_are_refused" {
  command = plan

  variables {
    resource_pricings = {
      storage = { resource_id = "/subscriptions/11111111-1111-1111-1111-111111111111/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Storage/storageAccounts/stldoeuwtst01" }
    }
  }

  expect_failures = [var.resource_pricings]
}

run "only_standard_or_free" {
  command = plan

  variables {
    resource_pricings = {
      vm = {
        resource_id = "/subscriptions/11111111-1111-1111-1111-111111111111/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Compute/virtualMachines/vm-ldo-euw-tst-01"
        tier        = "P2"
      }
    }
  }

  expect_failures = [var.resource_pricings]
}

run "one_setting_per_resource" {
  command = plan

  variables {
    resource_pricings = {
      a = { resource_id = "/subscriptions/11111111-1111-1111-1111-111111111111/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Compute/virtualMachines/vm-ldo-euw-tst-01", tier = "Free" }
      b = { resource_id = "/subscriptions/11111111-1111-1111-1111-111111111111/resourceGroups/RG-LDO-EUW-TST-01/providers/Microsoft.Compute/virtualMachines/VM-LDO-EUW-TST-01", tier = "Free" }
    }
  }

  expect_failures = [var.resource_pricings]
}

run "warns_when_the_setting_matches_the_subscription" {
  command = plan

  variables {
    resource_pricings = {
      vm = {
        resource_id = "/subscriptions/11111111-1111-1111-1111-111111111111/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Compute/virtualMachines/vm-ldo-euw-tst-01"
        tier        = "Free"
      }
    }
  }

  override_data {
    target = data.azapi_resource.subscription_pricing["11111111-1111-1111-1111-111111111111|VirtualMachines"]
    values = { output = { tier = "Free", sub_plan = null, enforce = "False" } }
  }

  expect_failures = [check.resource_pricing_differs_from_subscription]
}

run "warns_when_plan_1_matches_a_plan_1_subscription" {
  command = plan

  variables {
    resource_pricings = {
      vm = { resource_id = "/subscriptions/11111111-1111-1111-1111-111111111111/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Compute/virtualMachines/vm-ldo-euw-tst-01" }
    }
  }

  override_data {
    target = data.azapi_resource.subscription_pricing["11111111-1111-1111-1111-111111111111|VirtualMachines"]
    values = { output = { tier = "Standard", sub_plan = "P1", enforce = "False" } }
  }

  expect_failures = [check.resource_pricing_differs_from_subscription]
}

run "warns_when_the_subscription_enforces_its_plan" {
  command = plan

  variables {
    resource_pricings = {
      vm = {
        resource_id = "/subscriptions/11111111-1111-1111-1111-111111111111/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Compute/virtualMachines/vm-ldo-euw-tst-01"
        tier        = "Free"
      }
    }
  }

  override_data {
    target = data.azapi_resource.subscription_pricing["11111111-1111-1111-1111-111111111111|VirtualMachines"]
    values = { output = { tier = "Standard", sub_plan = "P2", enforce = "True" } }
  }

  expect_failures = [check.resource_pricing_not_enforced]
}

run "warns_about_plan_1_inside_a_plan_2_subscription" {
  command = plan

  variables {
    resource_pricings = {
      vm = { resource_id = "/subscriptions/11111111-1111-1111-1111-111111111111/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Compute/virtualMachines/vm-ldo-euw-tst-01" }
    }
  }

  expect_failures = [check.resource_pricing_plan_1_under_plan_2]
}

run "a_standard_plan_without_sub_plan_counts_as_plan_2" {
  command = plan

  variables {
    resource_pricings = {
      vm = { resource_id = "/subscriptions/11111111-1111-1111-1111-111111111111/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Compute/virtualMachines/vm-ldo-euw-tst-01" }
    }
  }

  override_data {
    target = data.azapi_resource.subscription_pricing["11111111-1111-1111-1111-111111111111|VirtualMachines"]
    values = { output = { tier = "Standard", sub_plan = null, enforce = "False" } }
  }

  expect_failures = [check.resource_pricing_plan_1_under_plan_2]
}
