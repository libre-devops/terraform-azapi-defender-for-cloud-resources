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

  mock_data "azapi_resource" {
    defaults = {
      output = { tier = "Standard", sub_plan = "P2", enforce = "False" }
    }
  }
}

variables {
  jit_network_access_policies = {
    web = {
      resource_group_id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01"
      location          = "West Europe"
      virtual_machines = [
        {
          id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Compute/virtualMachines/vm-ldo-euw-tst-01"
          ports = [
            { number = 22, protocol = "TCP", allowed_source_address_prefixes = ["203.0.113.0/24"] },
            { number = 3389, allowed_source_address_prefixes = ["203.0.113.10", "198.51.100.0/24"], max_request_access_duration = "PT1H30M" },
          ]
        },
        {
          id                = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Compute/virtualMachines/vm-ldo-euw-tst-02"
          public_ip_address = "192.0.2.10"
          ports             = [{ number = 22 }]
        },
      ]
    }
  }
}

run "builds_the_policy_body" {
  command = plan

  assert {
    condition     = azapi_resource.jit_network_access_policy["web"].type == "Microsoft.Security/locations/jitNetworkAccessPolicies@2020-01-01"
    error_message = "JIT policies should use Microsoft.Security/locations/jitNetworkAccessPolicies at its api-version variable."
  }

  assert {
    condition     = azapi_resource.jit_network_access_policy["web"].parent_id == "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Security/locations/westeurope"
    error_message = "The parent should be the resource group's Microsoft.Security location, with the region normalised."
  }

  assert {
    condition     = azapi_resource.jit_network_access_policy["web"].name == "web"
    error_message = "The policy name should default to the key."
  }

  assert {
    condition     = azapi_resource.jit_network_access_policy["web"].body.kind == "Basic"
    error_message = "kind should default to Basic."
  }

  assert {
    condition     = azapi_resource.jit_network_access_policy["web"].body.properties.virtualMachines[0].ports[0].allowedSourceAddressPrefix == "203.0.113.0/24" && !can(azapi_resource.jit_network_access_policy["web"].body.properties.virtualMachines[0].ports[0].allowedSourceAddressPrefixes)
    error_message = "A single source prefix should be sent as allowedSourceAddressPrefix only."
  }

  assert {
    condition     = length(azapi_resource.jit_network_access_policy["web"].body.properties.virtualMachines[0].ports[1].allowedSourceAddressPrefixes) == 2 && !can(azapi_resource.jit_network_access_policy["web"].body.properties.virtualMachines[0].ports[1].allowedSourceAddressPrefix)
    error_message = "Several source prefixes should be sent as allowedSourceAddressPrefixes only."
  }

  assert {
    condition     = azapi_resource.jit_network_access_policy["web"].body.properties.virtualMachines[0].ports[1].protocol == "*" && azapi_resource.jit_network_access_policy["web"].body.properties.virtualMachines[0].ports[1].maxRequestAccessDuration == "PT1H30M"
    error_message = "protocol should default to * and the duration should pass through."
  }

  assert {
    condition     = azapi_resource.jit_network_access_policy["web"].body.properties.virtualMachines[1].ports[0].allowedSourceAddressPrefix == "*" && azapi_resource.jit_network_access_policy["web"].body.properties.virtualMachines[1].ports[0].maxRequestAccessDuration == "PT3H"
    error_message = "Unset prefixes and duration should default to Microsoft's own defaults, * and PT3H."
  }

  assert {
    condition     = azapi_resource.jit_network_access_policy["web"].body.properties.virtualMachines[1].publicIpAddress == "192.0.2.10" && !can(azapi_resource.jit_network_access_policy["web"].body.properties.virtualMachines[0].publicIpAddress)
    error_message = "publicIpAddress should be sent only for a machine behind an Azure Firewall."
  }

  assert {
    condition     = length(data.azapi_resource.subscription_pricing) == 1
    error_message = "Two JIT machines in one subscription should share one plan read."
  }
}

run "name_overrides_the_key" {
  command = plan

  variables {
    jit_network_access_policies = {
      web = {
        name              = "default"
        resource_group_id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01"
        location          = "westeurope"
        virtual_machines  = [{ id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Compute/virtualMachines/vm-ldo-euw-tst-01", ports = [{ number = 22, max_request_access_duration = "P1D" }] }]
      }
    }
  }

  assert {
    condition     = azapi_resource.jit_network_access_policy["web"].name == "default"
    error_message = "name should override the key, so the portal's default policy can be adopted."
  }
}

run "warns_without_plan_2" {
  command = plan

  override_data {
    target = data.azapi_resource.subscription_pricing["22222222-2222-2222-2222-222222222222|VirtualMachines"]
    values = { output = { tier = "Standard", sub_plan = "P1", enforce = "False" } }
  }

  expect_failures = [check.jit_has_plan_2]
}

run "warns_when_a_jit_machine_is_downgraded_by_resource_pricing" {
  command = plan

  variables {
    resource_pricings = {
      vm = {
        resource_id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Compute/virtualMachines/vm-ldo-euw-tst-01"
        tier        = "Free"
      }
    }
  }

  expect_failures = [check.jit_vm_keeps_plan_2]
}

run "warns_about_a_machine_from_another_resource_group" {
  command = plan

  variables {
    jit_network_access_policies = {
      web = {
        resource_group_id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01"
        location          = "westeurope"
        virtual_machines  = [{ id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-02/providers/Microsoft.Compute/virtualMachines/vm-ldo-euw-tst-03", ports = [{ number = 22 }] }]
      }
    }
  }

  expect_failures = [check.jit_policy_alongside_its_vms]
}

run "warns_about_a_machine_in_two_policies" {
  command = plan

  variables {
    jit_network_access_policies = {
      a = {
        resource_group_id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01"
        location          = "westeurope"
        virtual_machines  = [{ id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Compute/virtualMachines/vm-ldo-euw-tst-01", ports = [{ number = 22 }] }]
      }
      b = {
        resource_group_id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01"
        location          = "westeurope"
        virtual_machines  = [{ id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Compute/virtualMachines/vm-ldo-euw-tst-01", ports = [{ number = 3389 }] }]
      }
    }
  }

  expect_failures = [check.jit_vm_in_one_policy]
}

run "refuses_bad_vm_id" {
  command = plan

  variables {
    jit_network_access_policies = {
      web = {
        resource_group_id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01"
        location          = "westeurope"
        virtual_machines  = [{ id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Compute/virtualMachineScaleSets/vmss1", ports = [{ number = 22 }] }]
      }
    }
  }

  expect_failures = [var.jit_network_access_policies]
}

run "refuses_no_virtual_machines" {
  command = plan

  variables {
    jit_network_access_policies = {
      web = {
        resource_group_id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01"
        location          = "westeurope"
        virtual_machines  = []
      }
    }
  }

  expect_failures = [var.jit_network_access_policies]
}

run "refuses_no_ports" {
  command = plan

  variables {
    jit_network_access_policies = {
      web = {
        resource_group_id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01"
        location          = "westeurope"
        virtual_machines  = [{ id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Compute/virtualMachines/vm1", ports = [] }]
      }
    }
  }

  expect_failures = [var.jit_network_access_policies]
}

run "refuses_port_out_of_range" {
  command = plan

  variables {
    jit_network_access_policies = {
      web = {
        resource_group_id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01"
        location          = "westeurope"
        virtual_machines  = [{ id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Compute/virtualMachines/vm1", ports = [{ number = 65536 }] }]
      }
    }
  }

  expect_failures = [var.jit_network_access_policies]
}

run "refuses_fractional_port" {
  command = plan

  variables {
    jit_network_access_policies = {
      web = {
        resource_group_id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01"
        location          = "westeurope"
        virtual_machines  = [{ id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Compute/virtualMachines/vm1", ports = [{ number = 22.5 }] }]
      }
    }
  }

  expect_failures = [var.jit_network_access_policies]
}

run "refuses_duplicate_port" {
  command = plan

  variables {
    jit_network_access_policies = {
      web = {
        resource_group_id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01"
        location          = "westeurope"
        virtual_machines  = [{ id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Compute/virtualMachines/vm1", ports = [{ number = 22, protocol = "TCP" }, { number = 22, protocol = "UDP" }] }]
      }
    }
  }

  expect_failures = [var.jit_network_access_policies]
}

run "refuses_bad_protocol" {
  command = plan

  variables {
    jit_network_access_policies = {
      web = {
        resource_group_id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01"
        location          = "westeurope"
        virtual_machines  = [{ id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Compute/virtualMachines/vm1", ports = [{ number = 22, protocol = "tcp" }] }]
      }
    }
  }

  expect_failures = [var.jit_network_access_policies]
}

run "refuses_bad_prefix" {
  command = plan

  variables {
    jit_network_access_policies = {
      web = {
        resource_group_id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01"
        location          = "westeurope"
        virtual_machines  = [{ id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Compute/virtualMachines/vm1", ports = [{ number = 22, allowed_source_address_prefixes = ["example.com"] }] }]
      }
    }
  }

  expect_failures = [var.jit_network_access_policies]
}

run "refuses_empty_prefixes" {
  command = plan

  variables {
    jit_network_access_policies = {
      web = {
        resource_group_id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01"
        location          = "westeurope"
        virtual_machines  = [{ id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Compute/virtualMachines/vm1", ports = [{ number = 22, allowed_source_address_prefixes = [] }] }]
      }
    }
  }

  expect_failures = [var.jit_network_access_policies]
}

run "refuses_star_with_addresses" {
  command = plan

  variables {
    jit_network_access_policies = {
      web = {
        resource_group_id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01"
        location          = "westeurope"
        virtual_machines  = [{ id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Compute/virtualMachines/vm1", ports = [{ number = 22, allowed_source_address_prefixes = ["*", "203.0.113.0/24"] }] }]
      }
    }
  }

  expect_failures = [var.jit_network_access_policies]
}

run "refuses_duration_too_short" {
  command = plan

  variables {
    jit_network_access_policies = {
      web = {
        resource_group_id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01"
        location          = "westeurope"
        virtual_machines  = [{ id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Compute/virtualMachines/vm1", ports = [{ number = 22, max_request_access_duration = "PT4M" }] }]
      }
    }
  }

  expect_failures = [var.jit_network_access_policies]
}

run "refuses_duration_too_long" {
  command = plan

  variables {
    jit_network_access_policies = {
      web = {
        resource_group_id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01"
        location          = "westeurope"
        virtual_machines  = [{ id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Compute/virtualMachines/vm1", ports = [{ number = 22, max_request_access_duration = "PT24H1M" }] }]
      }
    }
  }

  expect_failures = [var.jit_network_access_policies]
}

run "refuses_duration_not_iso" {
  command = plan

  variables {
    jit_network_access_policies = {
      web = {
        resource_group_id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01"
        location          = "westeurope"
        virtual_machines  = [{ id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Compute/virtualMachines/vm1", ports = [{ number = 22, max_request_access_duration = "3 hours" }] }]
      }
    }
  }

  expect_failures = [var.jit_network_access_policies]
}

run "refuses_duplicate_vm" {
  command = plan

  variables {
    jit_network_access_policies = {
      web = {
        resource_group_id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01"
        location          = "westeurope"
        virtual_machines  = [{ id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Compute/virtualMachines/vm1", ports = [{ number = 22 }] }, { id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Compute/virtualMachines/VM1", ports = [{ number = 3389 }] }]
      }
    }
  }

  expect_failures = [var.jit_network_access_policies]
}

run "refuses_bad_public_ip" {
  command = plan

  variables {
    jit_network_access_policies = {
      web = {
        resource_group_id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01"
        location          = "westeurope"
        virtual_machines  = [{ id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Compute/virtualMachines/vm1", public_ip_address = "fw.example.com", ports = [{ number = 22 }] }]
      }
    }
  }

  expect_failures = [var.jit_network_access_policies]
}

run "refuses_bad_resource_group_id" {
  command = plan

  variables {
    jit_network_access_policies = {
      web = {
        resource_group_id = "/subscriptions/22222222-2222-2222-2222-222222222222"
        location          = "westeurope"

        virtual_machines = [{ id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Compute/virtualMachines/vm1", ports = [{ number = 22 }] }]
      }
    }
  }

  expect_failures = [var.jit_network_access_policies]
}

run "refuses_bad_location" {
  command = plan

  variables {
    jit_network_access_policies = {
      web = {
        resource_group_id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01"
        location          = "west-europe"

        virtual_machines = [{ id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Compute/virtualMachines/vm1", ports = [{ number = 22 }] }]
      }
    }
  }

  expect_failures = [var.jit_network_access_policies]
}

run "refuses_bad_name" {
  command = plan

  variables {
    jit_network_access_policies = {
      web = {
        resource_group_id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01"
        location          = "westeurope"
        name              = "a/b"
        virtual_machines  = [{ id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Compute/virtualMachines/vm1", ports = [{ number = 22 }] }]
      }
    }
  }

  expect_failures = [var.jit_network_access_policies]
}

run "refuses_empty_kind" {
  command = plan

  variables {
    jit_network_access_policies = {
      web = {
        resource_group_id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01"
        location          = "westeurope"
        kind              = " "
        virtual_machines  = [{ id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Compute/virtualMachines/vm1", ports = [{ number = 22 }] }]
      }
    }
  }

  expect_failures = [var.jit_network_access_policies]
}

run "refuses_two_policies_with_one_name_in_one_place" {
  command = plan

  variables {
    jit_network_access_policies = {
      a = {
        name              = "default"
        resource_group_id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01"
        location          = "westeurope"
        virtual_machines  = [{ id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Compute/virtualMachines/vm1", ports = [{ number = 22 }] }]
      }
      b = {
        name              = "default"
        resource_group_id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01"
        location          = "West Europe"
        virtual_machines  = [{ id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Compute/virtualMachines/vm2", ports = [{ number = 22 }] }]
      }
    }
  }

  expect_failures = [var.jit_network_access_policies]
}
