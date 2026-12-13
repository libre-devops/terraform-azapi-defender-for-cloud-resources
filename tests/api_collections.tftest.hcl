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

run "onboards_an_api_under_its_service" {
  command = plan

  variables {
    api_collections = {
      echo   = { api_management_api_id = "/subscriptions/33333333-3333-3333-3333-333333333333/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.ApiManagement/service/apim-ldo-euw-tst-01/apis/echo-api" }
      orders = { api_management_api_id = "/subscriptions/33333333-3333-3333-3333-333333333333/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.ApiManagement/service/apim-ldo-euw-tst-01/apis/orders;rev=3" }
    }
  }

  assert {
    condition     = azapi_resource.api_collection["echo"].type == "Microsoft.Security/apiCollections@2023-11-15"
    error_message = "API collections should use Microsoft.Security/apiCollections at its api-version variable."
  }

  assert {
    condition     = azapi_resource.api_collection["echo"].parent_id == "/subscriptions/33333333-3333-3333-3333-333333333333/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.ApiManagement/service/apim-ldo-euw-tst-01"
    error_message = "The collection's parent should be the API Management service."
  }

  assert {
    condition     = azapi_resource.api_collection["echo"].name == "echo-api"
    error_message = "The collection should be named after the API."
  }

  assert {
    condition     = azapi_resource.api_collection["orders"].name == "orders"
    error_message = "A ;rev=N suffix should be dropped: Defender for APIs onboards the API, not a revision."
  }

  assert {
    condition     = output.api_collections["echo"].display_name == "Echo API"
    error_message = "The api_collections output should carry what the service reports."
  }

  assert {
    condition     = length(data.azapi_resource.subscription_pricing) == 1 && contains(keys(data.azapi_resource.subscription_pricing), "33333333-3333-3333-3333-333333333333|Api")
    error_message = "The Defender for APIs plan (Api) of the service's subscription should be read once."
  }
}

run "refuses_an_id_that_is_not_an_api" {
  command = plan

  variables {
    api_collections = {
      echo = { api_management_api_id = "/subscriptions/33333333-3333-3333-3333-333333333333/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.ApiManagement/service/apim-ldo-euw-tst-01" }
    }
  }

  expect_failures = [var.api_collections]
}

run "refuses_the_same_api_twice_even_by_revision" {
  command = plan

  variables {
    api_collections = {
      a = { api_management_api_id = "/subscriptions/33333333-3333-3333-3333-333333333333/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.ApiManagement/service/apim-ldo-euw-tst-01/apis/echo-api" }
      b = { api_management_api_id = "/subscriptions/33333333-3333-3333-3333-333333333333/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.ApiManagement/service/apim-ldo-euw-tst-01/apis/echo-api;rev=2" }
    }
  }

  expect_failures = [var.api_collections]
}

run "warns_without_the_defender_for_apis_plan" {
  command = plan

  variables {
    api_collections = {
      echo = { api_management_api_id = "/subscriptions/33333333-3333-3333-3333-333333333333/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.ApiManagement/service/apim-ldo-euw-tst-01/apis/echo-api" }
    }
  }

  override_data {
    target = data.azapi_resource.subscription_pricing["33333333-3333-3333-3333-333333333333|Api"]
    values = { output = { tier = "Free", sub_plan = null, enforce = "False" } }
  }

  expect_failures = [check.api_collections_have_plan]
}
