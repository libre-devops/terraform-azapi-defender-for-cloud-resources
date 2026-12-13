output "resource_pricing_ids" {
  description = "Map of resource_pricings key to the resource-level pricing id."
  value       = module.defender_for_cloud_resources.resource_pricing_ids
}

output "subscription_plans" {
  description = "The subscription plans the module read for its checks."
  value       = module.defender_for_cloud_resources.subscription_plans
}
