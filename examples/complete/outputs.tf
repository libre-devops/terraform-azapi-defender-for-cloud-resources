output "api_collections" {
  description = "What Defender for APIs reports for each onboarded API."
  value       = module.defender_for_cloud_resources.api_collections
}

output "jit_network_access_policy_ids" {
  description = "Map of jit_network_access_policies key to the JIT policy id."
  value       = module.defender_for_cloud_resources.jit_network_access_policy_ids
}

output "resource_pricing_ids" {
  description = "Map of resource_pricings key to the resource-level pricing id."
  value       = module.defender_for_cloud_resources.resource_pricing_ids
}

output "sql_vulnerability_assessment_baseline_rule_ids" {
  description = "Map of baseline key to the baseline rule id."
  value       = module.defender_for_cloud_resources.sql_vulnerability_assessment_baseline_rule_ids
}

output "sql_vulnerability_assessment_ids" {
  description = "Map of sql_vulnerability_assessments key to the settings id."
  value       = module.defender_for_cloud_resources.sql_vulnerability_assessment_ids
}

output "subscription_plans" {
  description = "The subscription plans the module read for its checks."
  value       = module.defender_for_cloud_resources.subscription_plans
}
