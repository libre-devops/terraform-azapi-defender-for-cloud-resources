# Microsoft Defender for Cloud settings that attach to individual resources, through azapi. Every
# resource here is an extension or proxy resource of the target it configures, passed in by id:
#
# - Microsoft.Security/pricings on a virtual machine, scale set or Arc machine (resource-level
#   Defender for Servers, Plan 1 or off).
# - Microsoft.Security/locations/jitNetworkAccessPolicies in a resource group (just-in-time VM access).
# - Microsoft.Security/apiCollections on an API Management service (Defender for APIs onboarding).
# - Microsoft.Security/sqlVulnerabilityAssessments on a SQL server, managed instance or Synapse
#   workspace, and its baselineRules on a database (preview API).
#
# Subscription-wide plans, contacts, integrations, continuous export and per storage account
# Defender for Storage are terraform-azurerm-defender-for-cloud's job, not this module's.
locals {
  retry = var.retry_error_message_regex == null ? null : { error_message_regex = var.retry_error_message_regex }

  # Subscription id (lower case) of every target, for the plan reads below.
  resource_pricing_subscriptions = { for k, r in var.resource_pricings : k => lower(regex("(?i)^/subscriptions/([^/]+)/", r.resource_id)[0]) }
  api_collection_subscriptions   = { for k, c in var.api_collections : k => lower(regex("(?i)^/subscriptions/([^/]+)/", c.api_management_api_id)[0]) }
  sql_subscriptions              = { for k, s in var.sql_vulnerability_assessments : k => lower(regex("(?i)^/subscriptions/([^/]+)/", s.resource_id)[0]) }

  # Every virtual machine in a JIT policy, flattened, with what the checks need to know about it.
  jit_virtual_machines = flatten([
    for k, p in var.jit_network_access_policies : [
      for vm in p.virtual_machines : {
        policy                = k
        id                    = lower(vm.id)
        subscription_id       = lower(regex("(?i)^/subscriptions/([^/]+)/", vm.id)[0])
        resource_group_id     = lower(regex("(?i)^(/subscriptions/[^/]+/resourceGroups/[^/]+)/", vm.id)[0])
        policy_resource_group = lower(p.resource_group_id)
      }
    ]
  ])

  # One read per subscription and plan the entries depend on. Off when the checks are switched off.
  plan_reads = var.subscription_plan_checks_enabled ? toset(concat(
    [for k, s in local.resource_pricing_subscriptions : "${s}|VirtualMachines"],
    [for vm in local.jit_virtual_machines : "${vm.subscription_id}|VirtualMachines"],
    [for k, s in local.api_collection_subscriptions : "${s}|Api"],
    [for k, s in local.sql_subscriptions : "${s}|SqlServers" if var.sql_vulnerability_assessments[k].enabled],
  )) : toset([])

  # The subscription's plan, keyed "<subscription id>|<plan>". sub_plan null on a Standard plan means
  # the full plan (Plan 2 for VirtualMachines).
  subscription_plans = {
    for k, d in data.azapi_resource.subscription_pricing : k => {
      tier     = try(d.output.tier, null)
      sub_plan = try(d.output.sub_plan, null)
      enforce  = try(d.output.enforce, null)
    }
  }

  # API collections: the parent is the API Management service and the name is the API. A ;rev=N
  # suffix is dropped, because Defender for APIs onboards the API rather than one revision of it.
  api_collections = {
    for k, c in var.api_collections : k => {
      service_id = regex("(?i)^(.+)/apis/[^/]+$", c.api_management_api_id)[0]
      api_name   = replace(regex("(?i)/apis/([^/]+)$", c.api_management_api_id)[0], "/;rev=[0-9]+$/", "")
    }
  }

  # JIT policies. A single source prefix goes in allowedSourceAddressPrefix and several in
  # allowedSourceAddressPrefixes: the API treats the two as mutually exclusive, and Microsoft's own
  # examples send the single form.
  jit_policies = {
    for k, p in var.jit_network_access_policies : k => {
      name      = (p.name == null ? k : p.name)
      parent_id = "${p.resource_group_id}/providers/Microsoft.Security/locations/${lower(replace(p.location, " ", ""))}"
      body = {
        kind = p.kind
        properties = {
          virtualMachines = [
            for vm in p.virtual_machines : merge(
              {
                id = vm.id
                ports = [
                  for port in vm.ports : merge(
                    {
                      number                   = port.number
                      protocol                 = port.protocol
                      maxRequestAccessDuration = port.max_request_access_duration
                    },
                    length(port.allowed_source_address_prefixes) == 1 ? { allowedSourceAddressPrefix = port.allowed_source_address_prefixes[0] } : {},
                    length(port.allowed_source_address_prefixes) > 1 ? { allowedSourceAddressPrefixes = port.allowed_source_address_prefixes } : {},
                  )
                ]
              },
              vm.public_ip_address == null ? {} : { publicIpAddress = vm.public_ip_address },
            )
          ]
        }
      }
    }
  }
}

# Read-only: the subscription plans the checks compare against (see checks.tf). Needs read access to
# Microsoft.Security/pricings on each subscription; subscription_plan_checks_enabled = false skips it.
data "azapi_resource" "subscription_pricing" {
  for_each = local.plan_reads

  type      = "Microsoft.Security/pricings@${var.pricing_api_version}"
  parent_id = "/subscriptions/${split("|", each.key)[0]}"
  name      = split("|", each.key)[1]

  response_export_values = {
    tier     = "properties.pricingTier"
    sub_plan = "properties.subPlan"
    enforce  = "properties.enforce"
  }
}

# Defender for Servers on one resource. Standard is Plan 1, the only plan Microsoft allows per
# resource; Free turns the plan off for the resource. DELETE (destroy) removes the override, and the
# resource follows its subscription again.
# Defender for Cloud answers for every machine, with the subscription's plan while the machine has none
# of its own. So there is never anything to create, and azapi_resource stops with "Resource already
# exists". This writes over what is there.
resource "azapi_update_resource" "resource_pricing" {
  for_each = var.resource_pricings

  type      = "Microsoft.Security/pricings@${var.pricing_api_version}"
  name      = "VirtualMachines"
  parent_id = each.value.resource_id

  body = {
    properties = merge(
      { pricingTier = each.value.tier },
      each.value.tier == "Standard" ? { subPlan = "P1" } : {},
    )
  }

  response_export_values = {
    inherited      = "properties.inherited"
    inherited_from = "properties.inheritedFrom"
  }

  # A machine that changes tier goes back to its subscription's plan first, so nothing of the old one
  # is sent along with the new.
  replace_triggers_external_values = [each.value.tier]

  retry = local.retry

  timeouts {
    create = var.timeouts.create
    read   = var.timeouts.read
    update = var.timeouts.update
    delete = var.timeouts.delete
  }
}

# Destroying an update resource leaves the setting where it is. This sends the DELETE that gives the
# machine back to its subscription.
resource "azapi_resource_action" "resource_pricing_removed" {
  for_each = var.resource_pricings

  type             = "Microsoft.Security/pricings@${var.pricing_api_version}"
  resource_id      = azapi_update_resource.resource_pricing[each.key].id
  method           = "DELETE"
  when             = "destroy"
  ignore_not_found = true
  retry            = local.retry

  timeouts {
    create = var.timeouts.create
    read   = var.timeouts.read
    update = var.timeouts.update
    delete = var.timeouts.delete
  }
}

# Up to 4.1.0 this was an azapi_resource, which only an import could get into state. Such an entry is
# forgotten and not deleted: the two resources above take over from it.
removed {
  from = azapi_resource.resource_pricing

  lifecycle {
    destroy = false
  }
}

resource "azapi_resource" "jit_network_access_policy" {
  for_each = local.jit_policies

  type      = "Microsoft.Security/locations/jitNetworkAccessPolicies@${var.jit_network_access_policy_api_version}"
  name      = each.value.name
  parent_id = each.value.parent_id
  body      = each.value.body

  response_export_values = {
    provisioning_state = "properties.provisioningState"
  }

  schema_validation_enabled = var.schema_validation_enabled
  retry                     = local.retry

  timeouts {
    create = var.timeouts.create
    read   = var.timeouts.read
    update = var.timeouts.update
    delete = var.timeouts.delete
  }
}

# Onboarding has no settable properties: the PUT itself is the onboarding, and DELETE offboards.
resource "azapi_resource" "api_collection" {
  for_each = local.api_collections

  type      = "Microsoft.Security/apiCollections@${var.api_collection_api_version}"
  name      = each.value.api_name
  parent_id = each.value.service_id
  body      = {}

  response_export_values = {
    display_name       = "properties.displayName"
    base_url           = "properties.baseUrl"
    provisioning_state = "properties.provisioningState"
  }

  schema_validation_enabled = var.schema_validation_enabled
  retry                     = local.retry

  timeouts {
    create = var.timeouts.create
    read   = var.timeouts.read
    update = var.timeouts.update
    delete = var.timeouts.delete
  }
}

resource "azapi_resource" "sql_vulnerability_assessment" {
  for_each = var.sql_vulnerability_assessments

  type      = "Microsoft.Security/sqlVulnerabilityAssessments@${var.sql_vulnerability_assessment_api_version}"
  name      = "default"
  parent_id = each.value.resource_id

  body = {
    properties = {
      state = each.value.enabled ? "Enabled" : "Disabled"
    }
  }

  response_export_values = {
    state = "properties.state"
  }

  schema_validation_enabled = var.schema_validation_enabled
  retry                     = local.retry

  timeouts {
    create = var.timeouts.create
    read   = var.timeouts.read
    update = var.timeouts.update
    delete = var.timeouts.delete
  }
}

# A baseline is written to the database's extension (or the server's, with databaseName on every
# call). The body is not wrapped in properties: the API takes latestScan and results at the top.
resource "azapi_resource" "sql_vulnerability_assessment_baseline_rule" {
  for_each = var.sql_vulnerability_assessment_baseline_rules

  type      = "Microsoft.Security/sqlVulnerabilityAssessments/baselineRules@${var.sql_vulnerability_assessment_api_version}"
  name      = each.value.rule_id
  parent_id = "${each.value.resource_id}/providers/Microsoft.Security/sqlVulnerabilityAssessments/default"

  body = merge(
    { latestScan = each.value.latest_scan },
    each.value.latest_scan ? {} : { results = each.value.results },
  )

  create_query_parameters = each.value.database_name == null ? null : { databaseName = [each.value.database_name] }
  read_query_parameters   = each.value.database_name == null ? null : { databaseName = [each.value.database_name] }
  update_query_parameters = each.value.database_name == null ? null : { databaseName = [each.value.database_name] }
  delete_query_parameters = each.value.database_name == null ? null : { databaseName = [each.value.database_name] }

  schema_validation_enabled = var.schema_validation_enabled
  retry                     = local.retry

  timeouts {
    create = var.timeouts.create
    read   = var.timeouts.read
    update = var.timeouts.update
    delete = var.timeouts.delete
  }

  # When the same apply turns vulnerability assessment on for the server, write baselines after it.
  depends_on = [azapi_resource.sql_vulnerability_assessment]
}
