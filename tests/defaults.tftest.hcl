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
  resource_pricings = {
    vm = {
      resource_id = "/subscriptions/11111111-1111-1111-1111-111111111111/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Compute/virtualMachines/vm-ldo-euw-tst-01"
      tier        = "Free"
    }
  }
  jit_network_access_policies = {
    web = {
      resource_group_id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01"
      location          = "westeurope"
      virtual_machines  = [{ id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Compute/virtualMachines/vm-ldo-euw-tst-01", ports = [{ number = 22, protocol = "TCP" }] }]
    }
  }
  api_collections = {
    echo = { api_management_api_id = "/subscriptions/33333333-3333-3333-3333-333333333333/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.ApiManagement/service/apim-ldo-euw-tst-01/apis/echo-api" }
  }
  sql_vulnerability_assessments = {
    sql = { resource_id = "/subscriptions/44444444-4444-4444-4444-444444444444/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Sql/servers/sql-ldo-euw-tst-01" }
  }
  sql_vulnerability_assessment_baseline_rules = {
    db = {
      resource_id = "/subscriptions/44444444-4444-4444-4444-444444444444/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Sql/servers/sql-ldo-euw-tst-01/databases/sqldb-ldo-euw-tst-01"
      rule_id     = "VA2108"
    }
  }
}

run "nothing_by_default" {
  command = plan

  variables {
    resource_pricings                           = {}
    jit_network_access_policies                 = {}
    api_collections                             = {}
    sql_vulnerability_assessments               = {}
    sql_vulnerability_assessment_baseline_rules = {}
  }

  assert {
    condition = (
      length(azapi_resource.resource_pricing) + length(azapi_resource.jit_network_access_policy) + length(azapi_resource.api_collection) +
      length(azapi_resource.sql_vulnerability_assessment) + length(azapi_resource.sql_vulnerability_assessment_baseline_rule) == 0
    )
    error_message = "With no entries the module should manage nothing."
  }

  assert {
    condition     = length(data.azapi_resource.subscription_pricing) == 0 && length(output.subscription_plans) == 0
    error_message = "With no entries nothing should be read."
  }
}

run "every_section_together" {
  command = plan

  assert {
    condition     = length(data.azapi_resource.subscription_pricing) == 4
    error_message = "One plan read per subscription and plan: 1111 and 2222 VirtualMachines, 3333 Api, 4444 SqlServers."
  }

  assert {
    condition     = output.subscription_plans["22222222-2222-2222-2222-222222222222|VirtualMachines"].sub_plan == "P2"
    error_message = "subscription_plans should expose what was read."
  }

  assert {
    condition     = azapi_resource.resource_pricing["vm"].schema_validation_enabled && azapi_resource.api_collection["echo"].schema_validation_enabled
    error_message = "Schema validation should be on by default."
  }

  assert {
    condition     = azapi_resource.jit_network_access_policy["web"].retry.error_message_regex[0] == "(?i)too many requests"
    error_message = "Writes should retry throttling by default."
  }
}

run "plan_checks_can_be_switched_off" {
  command = plan

  variables {
    subscription_plan_checks_enabled = false
  }

  # Every plan read would report the plans off, so each check would warn if it ran.
  override_data {
    target = data.azapi_resource.subscription_pricing
    values = { output = { tier = "Free", sub_plan = null, enforce = "True" } }
  }

  assert {
    condition     = length(data.azapi_resource.subscription_pricing) == 0 && length(output.subscription_plans) == 0
    error_message = "With the plan checks off, no subscription plan should be read."
  }
}

run "api_versions_are_variables" {
  command = plan

  variables {
    pricing_api_version                      = "2099-01-01"
    jit_network_access_policy_api_version    = "2099-01-02"
    api_collection_api_version               = "2099-01-03"
    sql_vulnerability_assessment_api_version = "2099-01-04-preview"
    schema_validation_enabled                = false
  }

  assert {
    condition     = azapi_resource.resource_pricing["vm"].type == "Microsoft.Security/pricings@2099-01-01" && data.azapi_resource.subscription_pricing["11111111-1111-1111-1111-111111111111|VirtualMachines"].type == "Microsoft.Security/pricings@2099-01-01"
    error_message = "pricing_api_version should drive the resource-level pricing and the plan reads."
  }

  assert {
    condition     = azapi_resource.jit_network_access_policy["web"].type == "Microsoft.Security/locations/jitNetworkAccessPolicies@2099-01-02"
    error_message = "jit_network_access_policy_api_version should drive the JIT policy."
  }

  assert {
    condition     = azapi_resource.api_collection["echo"].type == "Microsoft.Security/apiCollections@2099-01-03"
    error_message = "api_collection_api_version should drive the API collection."
  }

  assert {
    condition     = azapi_resource.sql_vulnerability_assessment["sql"].type == "Microsoft.Security/sqlVulnerabilityAssessments@2099-01-04-preview" && azapi_resource.sql_vulnerability_assessment_baseline_rule["db"].type == "Microsoft.Security/sqlVulnerabilityAssessments/baselineRules@2099-01-04-preview"
    error_message = "sql_vulnerability_assessment_api_version should drive the settings and the baselines."
  }

  assert {
    condition     = !azapi_resource.resource_pricing["vm"].schema_validation_enabled && !azapi_resource.sql_vulnerability_assessment_baseline_rule["db"].schema_validation_enabled
    error_message = "schema_validation_enabled = false should reach every resource."
  }
}

# Other versions azapi 2.14 knows validate with schema validation on.
run "other_known_api_versions_validate" {
  command = plan

  variables {
    pricing_api_version        = "2026-07-01"
    api_collection_api_version = "2022-11-20-preview"
  }

  assert {
    condition     = azapi_resource.resource_pricing["vm"].type == "Microsoft.Security/pricings@2026-07-01"
    error_message = "The newest stable pricings version should validate."
  }
}

run "refuses_a_malformed_api_version" {
  command = plan

  variables {
    pricing_api_version                      = "latest"
    jit_network_access_policy_api_version    = "2020-1-1"
    api_collection_api_version               = "v2023-11-15"
    sql_vulnerability_assessment_api_version = "2026-04-01-beta"
  }

  expect_failures = [
    var.pricing_api_version,
    var.jit_network_access_policy_api_version,
    var.api_collection_api_version,
    var.sql_vulnerability_assessment_api_version,
  ]
}

run "retries_and_timeouts_pass_through" {
  command = plan

  variables {
    retry_error_message_regex = null
    timeouts                  = { create = "45m", delete = "20m" }
  }

  assert {
    condition     = azapi_resource.resource_pricing["vm"].retry == null
    error_message = "retry_error_message_regex = null should add no retries."
  }

  assert {
    condition     = azapi_resource.sql_vulnerability_assessment["sql"].timeouts.create == "45m" && azapi_resource.api_collection["echo"].timeouts.delete == "20m" && azapi_resource.jit_network_access_policy["web"].timeouts.read == null
    error_message = "timeouts should reach every resource, unset keys left to the provider."
  }
}
