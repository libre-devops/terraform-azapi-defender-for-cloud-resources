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

run "turns_vulnerability_assessment_on_and_off" {
  command = plan

  variables {
    sql_vulnerability_assessments = {
      sql = { resource_id = "/subscriptions/44444444-4444-4444-4444-444444444444/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Sql/servers/sql-ldo-euw-tst-01" }
      mi  = { resource_id = "/subscriptions/44444444-4444-4444-4444-444444444444/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Sql/managedInstances/sqlmi-ldo-euw-tst-01", enabled = false }
      syn = { resource_id = "/subscriptions/44444444-4444-4444-4444-444444444444/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Synapse/workspaces/synw-ldo-euw-tst-01" }
    }
  }

  assert {
    condition     = azapi_resource.sql_vulnerability_assessment["sql"].type == "Microsoft.Security/sqlVulnerabilityAssessments@2026-04-01-preview"
    error_message = "SQL vulnerability assessment should use Microsoft.Security/sqlVulnerabilityAssessments at its api-version variable."
  }

  assert {
    condition     = azapi_resource.sql_vulnerability_assessment["sql"].name == "default" && azapi_resource.sql_vulnerability_assessment["sql"].parent_id == "/subscriptions/44444444-4444-4444-4444-444444444444/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Sql/servers/sql-ldo-euw-tst-01"
    error_message = "The settings should be the default extension of the server."
  }

  assert {
    condition     = azapi_resource.sql_vulnerability_assessment["sql"].body.properties.state == "Enabled" && azapi_resource.sql_vulnerability_assessment["mi"].body.properties.state == "Disabled"
    error_message = "enabled should map to state Enabled or Disabled."
  }

  assert {
    condition     = length(azapi_resource.sql_vulnerability_assessment) == 3
    error_message = "Servers, managed instances and Synapse workspaces are all supported."
  }
}

run "refuses_a_database_as_a_settings_target" {
  command = plan

  variables {
    sql_vulnerability_assessments = {
      db = { resource_id = "/subscriptions/44444444-4444-4444-4444-444444444444/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Sql/servers/sql-ldo-euw-tst-01/databases/sqldb-ldo-euw-tst-01" }
    }
  }

  expect_failures = [var.sql_vulnerability_assessments]
}

run "refuses_two_settings_for_one_server" {
  command = plan

  variables {
    sql_vulnerability_assessments = {
      a = { resource_id = "/subscriptions/44444444-4444-4444-4444-444444444444/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Sql/servers/sql-ldo-euw-tst-01" }
      b = { resource_id = "/subscriptions/44444444-4444-4444-4444-444444444444/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Sql/servers/SQL-LDO-EUW-TST-01", enabled = false }
    }
  }

  expect_failures = [var.sql_vulnerability_assessments]
}

run "warns_without_defender_for_azure_sql" {
  command = plan

  variables {
    sql_vulnerability_assessments = {
      sql = { resource_id = "/subscriptions/44444444-4444-4444-4444-444444444444/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Sql/servers/sql-ldo-euw-tst-01" }
    }
  }

  override_data {
    target = data.azapi_resource.subscription_pricing["44444444-4444-4444-4444-444444444444|SqlServers"]
    values = { output = { tier = "Free", sub_plan = null, enforce = "False" } }
  }

  expect_failures = [check.sql_vulnerability_assessment_has_plan]
}

run "turning_assessment_off_needs_no_plan_read" {
  command = plan

  variables {
    sql_vulnerability_assessments = {
      sql = { resource_id = "/subscriptions/44444444-4444-4444-4444-444444444444/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Sql/servers/sql-ldo-euw-tst-01", enabled = false }
    }
  }

  assert {
    condition     = length(data.azapi_resource.subscription_pricing) == 0
    error_message = "Disabling vulnerability assessment does not depend on the plan, so nothing should be read."
  }
}

run "baselines_on_databases_and_servers" {
  command = plan

  variables {
    sql_vulnerability_assessment_baseline_rules = {
      db = {
        resource_id = "/subscriptions/44444444-4444-4444-4444-444444444444/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Sql/servers/sql-ldo-euw-tst-01/databases/sqldb-ldo-euw-tst-01"
        rule_id     = "VA2108"
        results     = [["userA", "SELECT"], ["userB", "SELECT"]]
      }
      master = {
        resource_id   = "/subscriptions/44444444-4444-4444-4444-444444444444/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Sql/servers/sql-ldo-euw-tst-01"
        database_name = "master"
        rule_id       = "VA1143"
        latest_scan   = true
      }
      vm = {
        resource_id = "/subscriptions/44444444-4444-4444-4444-444444444444/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Compute/virtualMachines/vm-ldo-euw-tst-01/sqlServers/MSSQLSERVER/databases/app"
        rule_id     = "VA1020"
      }
    }
  }

  assert {
    condition     = azapi_resource.sql_vulnerability_assessment_baseline_rule["db"].type == "Microsoft.Security/sqlVulnerabilityAssessments/baselineRules@2026-04-01-preview"
    error_message = "Baselines should use the baselineRules child type at the SQL api-version variable."
  }

  assert {
    condition     = azapi_resource.sql_vulnerability_assessment_baseline_rule["db"].parent_id == "/subscriptions/44444444-4444-4444-4444-444444444444/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Sql/servers/sql-ldo-euw-tst-01/databases/sqldb-ldo-euw-tst-01/providers/Microsoft.Security/sqlVulnerabilityAssessments/default"
    error_message = "A database baseline belongs to the database's default vulnerability assessment extension."
  }

  assert {
    condition     = azapi_resource.sql_vulnerability_assessment_baseline_rule["db"].name == "VA2108" && azapi_resource.sql_vulnerability_assessment_baseline_rule["db"].body.latestScan == false && length(azapi_resource.sql_vulnerability_assessment_baseline_rule["db"].body.results) == 2
    error_message = "The baseline body should carry latestScan and the results, unwrapped."
  }

  assert {
    condition     = azapi_resource.sql_vulnerability_assessment_baseline_rule["db"].create_query_parameters == null
    error_message = "A database id needs no databaseName query parameter."
  }

  assert {
    condition     = azapi_resource.sql_vulnerability_assessment_baseline_rule["master"].read_query_parameters["databaseName"][0] == "master" && azapi_resource.sql_vulnerability_assessment_baseline_rule["master"].delete_query_parameters["databaseName"][0] == "master"
    error_message = "A server-level baseline should send databaseName on every call."
  }

  assert {
    condition     = azapi_resource.sql_vulnerability_assessment_baseline_rule["master"].body.latestScan == true && !can(azapi_resource.sql_vulnerability_assessment_baseline_rule["master"].body.results)
    error_message = "latest_scan should send latestScan true and no results."
  }

  assert {
    condition     = length(azapi_resource.sql_vulnerability_assessment_baseline_rule["vm"].body.results) == 0
    error_message = "Unset results should send an empty list, accepting an empty result."
  }
}

run "refuses_server_without_database_name" {
  command = plan

  variables {
    sql_vulnerability_assessment_baseline_rules = {
      b = {
        resource_id = "/subscriptions/44444444-4444-4444-4444-444444444444/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Sql/servers/sql1"
        rule_id     = "VA1143"
      }
    }
  }

  expect_failures = [var.sql_vulnerability_assessment_baseline_rules]
}

run "refuses_database_with_database_name" {
  command = plan

  variables {
    sql_vulnerability_assessment_baseline_rules = {
      b = {
        resource_id   = "/subscriptions/44444444-4444-4444-4444-444444444444/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Sql/servers/sql1/databases/db1"
        rule_id       = "VA1143"
        database_name = "master"
      }
    }
  }

  expect_failures = [var.sql_vulnerability_assessment_baseline_rules]
}

run "refuses_unsupported_target" {
  command = plan

  variables {
    sql_vulnerability_assessment_baseline_rules = {
      b = {
        resource_id = "/subscriptions/44444444-4444-4444-4444-444444444444/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.DBforPostgreSQL/flexibleServers/pg1"
        rule_id     = "VA1143"
      }
    }
  }

  expect_failures = [var.sql_vulnerability_assessment_baseline_rules]
}

run "refuses_latest_scan_with_results" {
  command = plan

  variables {
    sql_vulnerability_assessment_baseline_rules = {
      b = {
        resource_id = "/subscriptions/44444444-4444-4444-4444-444444444444/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Sql/servers/sql1/databases/db1"
        rule_id     = "VA1143"
        latest_scan = true
        results     = [["a"]]
      }
    }
  }

  expect_failures = [var.sql_vulnerability_assessment_baseline_rules]
}

run "refuses_bad_rule_id" {
  command = plan

  variables {
    sql_vulnerability_assessment_baseline_rules = {
      b = {
        resource_id = "/subscriptions/44444444-4444-4444-4444-444444444444/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Sql/servers/sql1/databases/db1"
        rule_id     = "VA 1143"
      }
    }
  }

  expect_failures = [var.sql_vulnerability_assessment_baseline_rules]
}

run "refuses_empty_database_name" {
  command = plan

  variables {
    sql_vulnerability_assessment_baseline_rules = {
      b = {
        resource_id   = "/subscriptions/44444444-4444-4444-4444-444444444444/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Sql/servers/sql1"
        rule_id       = "VA1143"
        database_name = " "
      }
    }
  }

  expect_failures = [var.sql_vulnerability_assessment_baseline_rules]
}

run "refuses_the_same_rule_twice_on_one_database" {
  command = plan

  variables {
    sql_vulnerability_assessment_baseline_rules = {
      a = { resource_id = "/subscriptions/44444444-4444-4444-4444-444444444444/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Sql/servers/sql1/databases/db1", rule_id = "VA1143" }
      b = { resource_id = "/subscriptions/44444444-4444-4444-4444-444444444444/resourceGroups/rg-ldo-euw-tst-01/providers/Microsoft.Sql/servers/sql1/databases/DB1", rule_id = "va1143" }
    }
  }

  expect_failures = [var.sql_vulnerability_assessment_baseline_rules]
}
