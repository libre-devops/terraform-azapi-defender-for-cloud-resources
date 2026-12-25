output "api_collection_ids" {
  description = "Map of api_collections key to the Defender for APIs collection id (the onboarded API)."
  value       = { for k, v in azapi_resource.api_collection : k => v.id }
}

output "api_collections" {
  description = "Map of api_collections key to what Defender for APIs reports for the onboarded API: display_name, base_url and provisioning_state."
  value = {
    for k, v in azapi_resource.api_collection : k => {
      display_name       = try(v.output.display_name, null)
      base_url           = try(v.output.base_url, null)
      provisioning_state = try(v.output.provisioning_state, null)
    }
  }
}

output "jit_network_access_policy_ids" {
  description = "Map of jit_network_access_policies key to the JIT policy id."
  value       = { for k, v in azapi_resource.jit_network_access_policy : k => v.id }
}

output "resource_pricing_ids" {
  description = "Map of resource_pricings key to the resource-level pricing id."
  value       = { for k, v in azapi_update_resource.resource_pricing : k => v.id }
}

output "resource_pricings" {
  description = "Map of resource_pricings key to the resource it targets and its tier, for review: Standard is Plan 1 on the resource, Free is the plan off."
  value = {
    for k, r in var.resource_pricings : k => {
      resource_id = r.resource_id
      tier        = r.tier
    }
  }
}

output "sql_vulnerability_assessment_baseline_rule_ids" {
  description = "Map of sql_vulnerability_assessment_baseline_rules key to the baseline rule id."
  value       = { for k, v in azapi_resource.sql_vulnerability_assessment_baseline_rule : k => v.id }
}

output "sql_vulnerability_assessment_ids" {
  description = "Map of sql_vulnerability_assessments key to the settings id."
  value       = { for k, v in azapi_resource.sql_vulnerability_assessment : k => v.id }
}

output "subscription_plans" {
  description = "The subscription plans read for the checks, keyed \"<subscription id>|<plan>\", each with tier, sub_plan and enforce. Empty when subscription_plan_checks_enabled is false."
  value       = local.subscription_plans
}
