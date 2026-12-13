# check blocks warn after plan and apply without blocking. They catch configurations that deploy
# cleanly and then do nothing, or that depend on a subscription plan that is off. The plan checks
# compare against the subscription plans read in main.tf, and pass silently when
# subscription_plan_checks_enabled is false.

# A resource-level setting that matches its subscription changes nothing.
check "resource_pricing_differs_from_subscription" {
  assert {
    condition = alltrue([
      for k, r in var.resource_pricings : (
        try(local.subscription_plans["${local.resource_pricing_subscriptions[k]}|VirtualMachines"], null) == null ? true : !(
          (r.tier == "Free" && local.subscription_plans["${local.resource_pricing_subscriptions[k]}|VirtualMachines"].tier == "Free") ||
          (r.tier == "Standard" && local.subscription_plans["${local.resource_pricing_subscriptions[k]}|VirtualMachines"].tier == "Standard" && local.subscription_plans["${local.resource_pricing_subscriptions[k]}|VirtualMachines"].sub_plan == "P1")
        )
      )
    ])
    error_message = "A resource_pricings entry sets what its subscription already has (Free on a Free subscription, or Plan 1 on a Plan 1 subscription), so it changes nothing. Remove it, or keep it only to pin the resource if the subscription changes."
  }
}

# enforce = True on the subscription's plan stops resources overriding it.
check "resource_pricing_not_enforced" {
  assert {
    condition = alltrue([
      for k, r in var.resource_pricings :
      try(local.subscription_plans["${local.resource_pricing_subscriptions[k]}|VirtualMachines"].enforce, null) != "True"
    ])
    error_message = "A resource_pricings entry is in a subscription whose Defender for Servers plan has enforce = True, which prevents resource-level overrides. Set enforce to False on the subscription first."
  }
}

# Microsoft documents Plan 1 per resource and turning plans off per resource, but not what Plan 1
# on one resource does inside a Plan 2 subscription.
check "resource_pricing_plan_1_under_plan_2" {
  assert {
    condition = alltrue([
      for k, r in var.resource_pricings : !(
        r.tier == "Standard" &&
        try(local.subscription_plans["${local.resource_pricing_subscriptions[k]}|VirtualMachines"].tier, null) == "Standard" &&
        contains(["P2", "none"], try(coalesce(local.subscription_plans["${local.resource_pricing_subscriptions[k]}|VirtualMachines"].sub_plan, "none"), "none"))
      )
    ])
    error_message = "A resource_pricings entry sets Plan 1 (Standard) on a resource in a Plan 2 subscription. Microsoft documents enabling Plan 1 per resource and turning plans off per resource, but not what Plan 1 on one machine does under Plan 2; if the aim is to exclude the machine, use tier = \"Free\"."
  }
}

# JIT is a Plan 2 feature.
check "jit_has_plan_2" {
  assert {
    condition = alltrue([
      for vm in local.jit_virtual_machines :
      try(local.subscription_plans["${vm.subscription_id}|VirtualMachines"], null) == null ? true : (
        local.subscription_plans["${vm.subscription_id}|VirtualMachines"].tier == "Standard" &&
        contains(["P2", "none"], coalesce(local.subscription_plans["${vm.subscription_id}|VirtualMachines"].sub_plan, "none"))
      )
    ])
    error_message = "A JIT policy lists a virtual machine whose subscription does not have Defender for Servers Plan 2, which just-in-time VM access needs."
  }
}

# A resource-level setting gives a machine Plan 1 or nothing, neither of which includes JIT.
check "jit_vm_keeps_plan_2" {
  assert {
    condition = length(setintersection(
      toset([for vm in local.jit_virtual_machines : vm.id]),
      toset([for r in var.resource_pricings : lower(r.resource_id)]),
    )) == 0
    error_message = "A virtual machine is in a JIT policy and also has a resource_pricings entry. A resource-level setting is Plan 1 or off, and just-in-time access needs Plan 2."
  }
}

check "jit_policy_alongside_its_vms" {
  assert {
    condition     = alltrue([for vm in local.jit_virtual_machines : vm.resource_group_id == vm.policy_resource_group])
    error_message = "A JIT policy lists a virtual machine from another resource group. The portal and Microsoft's examples keep each policy in its virtual machines' resource group; a policy elsewhere is not a documented layout."
  }
}

check "jit_vm_in_one_policy" {
  assert {
    condition     = length(distinct([for vm in local.jit_virtual_machines : vm.id])) == length(local.jit_virtual_machines)
    error_message = "A virtual machine appears in more than one JIT policy. Microsoft does not document how overlapping policies combine; keep each machine in one policy."
  }
}

check "api_collections_have_plan" {
  assert {
    condition = alltrue([
      for k, s in local.api_collection_subscriptions :
      try(local.subscription_plans["${s}|Api"].tier, "Standard") == "Standard"
    ])
    error_message = "An api_collections entry is in a subscription without the Defender for APIs plan (pricing Api). Defender for APIs only protects onboarded APIs on subscriptions with the plan on."
  }
}

check "sql_vulnerability_assessment_has_plan" {
  assert {
    condition = alltrue([
      for k, s in local.sql_subscriptions :
      !var.sql_vulnerability_assessments[k].enabled || try(local.subscription_plans["${s}|SqlServers"].tier, "Standard") == "Standard"
    ])
    error_message = "A sql_vulnerability_assessments entry turns vulnerability assessment on in a subscription without Microsoft Defender for Azure SQL (pricing SqlServers), which Microsoft lists as a prerequisite for the scans."
  }
}
