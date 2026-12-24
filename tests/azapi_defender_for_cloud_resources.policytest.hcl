policytest {
  targets = ["azapi_defender_for_cloud_resources.policy.hcl"]
}

locals {
  assessment = "Microsoft.Security/sqlVulnerabilityAssessments@2026-04-01-preview"
}

# What the module builds when only the required inputs are given.
resource "azapi_resource" "module_defaults" {
  attrs = {
    type = local.assessment
    body = { properties = { state = "Enabled" } }
  }
}

resource "azapi_resource" "assessment_off" {
  expect_failure = true
  attrs = {
    type = local.assessment
    body = { properties = { state = "Disabled" } }
  }
}

resource "azapi_resource" "state_left_out" {
  expect_failure = true
  attrs = {
    type = local.assessment
    body = { properties = {} }
  }
}

# Azure takes the type in any case, and so does the policy.
resource "azapi_resource" "type_in_lower_case" {
  expect_failure = true
  attrs = {
    type = "microsoft.security/sqlvulnerabilityassessments@2026-04-01-preview"
    body = { properties = { state = "Disabled" } }
  }
}

# A baseline sits under the assessment and has no state.
resource "azapi_resource" "baseline_rule" {
  attrs = {
    type = "Microsoft.Security/sqlVulnerabilityAssessments/baselineRules@2026-04-01-preview"
    body = { latestScan = true }
  }
}

# Other azapi resources are left alone, such as a machine kept out of Defender for Servers.
resource "azapi_resource" "something_else" {
  attrs = {
    type = "Microsoft.Security/pricings@2024-01-01"
    body = { properties = { pricingTier = "Free" } }
  }
}
