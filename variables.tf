variable "api_collection_api_version" {
  description = "api-version for Microsoft.Security/apiCollections (Defender for APIs onboarding). 2023-11-15 is the stable version."
  type        = string
  default     = "2023-11-15"
  nullable    = false

  validation {
    condition     = can(regex("^[0-9]{4}-[0-9]{2}-[0-9]{2}(-preview)?$", var.api_collection_api_version))
    error_message = "api_collection_api_version must look like 2023-11-15 or 2024-01-01-preview."
  }
}

variable "api_collections" {
  description = <<DESC
Azure API Management APIs to onboard to Microsoft Defender for APIs, keyed by a stable name. Each
entry takes the API's resource id (azurerm_api_management_api.id): the module derives the API
Management service (the parent of the collection) and the API name from it, and drops a ;rev=N
revision suffix because Defender for APIs onboards the API, not a revision.

Needs the Defender for APIs plan (pricing Api) on the subscription. Onboarding is what Defender for
APIs bills for: the plan charges per subscription for the API traffic of onboarded APIs, so every
entry here can add cost. Destroying an entry offboards the API.
DESC
  type = map(object({
    api_management_api_id = string
  }))
  default  = {}
  nullable = false

  validation {
    condition = alltrue([
      for c in values(var.api_collections) :
      can(regex("(?i)^/subscriptions/[0-9a-f-]{36}/resourceGroups/[^/]+/providers/Microsoft\\.ApiManagement/service/[a-zA-Z](?:[a-zA-Z0-9-]*[a-zA-Z0-9])?/apis/[^/*#&+:<>?]+$", c.api_management_api_id))
    ])
    error_message = "Each api_collections entry needs api_management_api_id: an API Management API resource id, /subscriptions/<id>/resourceGroups/<rg>/providers/Microsoft.ApiManagement/service/<service>/apis/<api>."
  }

  validation {
    condition = length(distinct([
      for c in values(var.api_collections) : lower(replace(c.api_management_api_id, "/;rev=[0-9]+$/", ""))
    ])) == length(var.api_collections)
    error_message = "Each API Management API can be onboarded once: two api_collections entries name the same API."
  }
}

variable "jit_network_access_policies" {
  description = <<DESC
Just-in-time (JIT) VM access policies, keyed by a stable name. A policy lives in a resource group and
region (Microsoft.Security/locations/{location}/jitNetworkAccessPolicies/{name}) and lists virtual
machines with the ports a user may ask to open.

- name: the policy name. Defaults to the key. The portal keeps one policy called default per resource
  group and region, and adds every VM enabled there to it, so a policy named default here and the
  portal edit the same object.
- resource_group_id: the resource group the policy lives in. Microsoft's examples keep it in the
  resource group of its virtual machines.
- location: the region of the policy's virtual machines, for example westeurope.
- kind: the resource kind. Basic, as the portal and Microsoft's examples set it.
- virtual_machines: each { id, ports, public_ip_address }. id is a virtual machine resource id.
  public_ip_address is the public IP of the Azure Firewall that fronts the VM, when JIT works through
  a firewall.
- ports: each { number, protocol, allowed_source_address_prefixes, max_request_access_duration }.
  protocol is TCP, UDP or * (default *). allowed_source_address_prefixes is the set of sources a
  request may open the port to: ["*"] (the default, Microsoft's own) lets the requester choose, and
  a list of IP addresses or CIDR blocks restricts it. max_request_access_duration is an ISO 8601
  duration from PT5M to PT24H (default PT3H, Microsoft's default).

Needs Defender for Servers Plan 2 on the subscription. When the policy is created, Defender for Cloud
adds deny-all inbound rules for the listed ports to the VMs' network security groups (and Azure
Firewall classic rules), and opens them for approved requests only.
DESC
  type = map(object({
    name              = optional(string)
    resource_group_id = string
    location          = string
    kind              = optional(string, "Basic")
    virtual_machines = list(object({
      id                = string
      public_ip_address = optional(string)
      ports = list(object({
        number                          = number
        protocol                        = optional(string, "*")
        allowed_source_address_prefixes = optional(list(string), ["*"])
        max_request_access_duration     = optional(string, "PT3H")
      }))
    }))
  }))
  default  = {}
  nullable = false

  validation {
    condition = alltrue([
      for k, p in var.jit_network_access_policies :
      length(trimspace((p.name == null ? k : p.name))) > 0 && !can(regex("[/\\\\?#%]", (p.name == null ? k : p.name)))
    ])
    error_message = "Each JIT policy name (name, or the key when name is unset) must be non-empty and free of /, \\, ?, # and %."
  }

  validation {
    condition = alltrue([
      for p in values(var.jit_network_access_policies) : can(regex("(?i)^/subscriptions/[0-9a-f-]{36}/resourceGroups/[^/]+$", p.resource_group_id))
    ])
    error_message = "Each JIT policy needs resource_group_id: a resource group id, /subscriptions/<id>/resourceGroups/<name>."
  }

  validation {
    condition = alltrue([
      for p in values(var.jit_network_access_policies) : can(regex("^[a-z0-9]+$", lower(replace(p.location, " ", ""))))
    ])
    error_message = "Each JIT policy location must be an Azure region name, such as westeurope or \"West Europe\"."
  }

  validation {
    condition     = alltrue([for p in values(var.jit_network_access_policies) : length(trimspace(p.kind)) > 0])
    error_message = "A JIT policy kind cannot be empty. Leave it unset for Basic."
  }

  validation {
    condition = alltrue([
      for p in values(var.jit_network_access_policies) : length(p.virtual_machines) > 0 && alltrue([for vm in p.virtual_machines : length(vm.ports) > 0])
    ])
    error_message = "Each JIT policy needs at least one virtual machine, and each virtual machine at least one port (the API requires both)."
  }

  validation {
    condition = alltrue(flatten([
      for p in values(var.jit_network_access_policies) : [
        for vm in p.virtual_machines : can(regex("(?i)^/subscriptions/[0-9a-f-]{36}/resourceGroups/[^/]+/providers/Microsoft\\.Compute/virtualMachines/[^/]+$", vm.id))
      ]
    ]))
    error_message = "Each JIT virtual machine id must be a virtual machine resource id, /subscriptions/<id>/resourceGroups/<rg>/providers/Microsoft.Compute/virtualMachines/<name>."
  }

  validation {
    condition = alltrue([
      for p in values(var.jit_network_access_policies) : length(distinct([for vm in p.virtual_machines : lower(vm.id)])) == length(p.virtual_machines)
    ])
    error_message = "A virtual machine can appear once per JIT policy: list all of its ports under one entry."
  }

  validation {
    condition = alltrue(flatten([
      for p in values(var.jit_network_access_policies) : [
        for vm in p.virtual_machines : vm.public_ip_address == null || can(cidrhost("${coalesce(vm.public_ip_address, "0.0.0.0")}/32", 0))
      ]
    ]))
    error_message = "public_ip_address must be an IPv4 address (the Azure Firewall's public IP), or unset."
  }

  validation {
    condition = alltrue(flatten([
      for p in values(var.jit_network_access_policies) : [
        for vm in p.virtual_machines : [
          for port in vm.ports : port.number >= 0 && port.number <= 65535 && floor(port.number) == port.number
        ]
      ]
    ]))
    error_message = "Each JIT port number must be a whole number from 0 to 65535."
  }

  validation {
    condition = alltrue(flatten([
      for p in values(var.jit_network_access_policies) : [
        for vm in p.virtual_machines : length(distinct([for port in vm.ports : port.number])) == length(vm.ports)
      ]
    ]))
    error_message = "A port number can appear once per virtual machine. Use protocol \"*\" to cover both TCP and UDP."
  }

  validation {
    condition = alltrue(flatten([
      for p in values(var.jit_network_access_policies) : [
        for vm in p.virtual_machines : [for port in vm.ports : contains(["TCP", "UDP", "*"], port.protocol)]
      ]
    ]))
    error_message = "Each JIT port protocol must be TCP, UDP or * (as the API spells them)."
  }

  validation {
    condition = alltrue(flatten([
      for p in values(var.jit_network_access_policies) : [
        for vm in p.virtual_machines : [
          for port in vm.ports : length(port.allowed_source_address_prefixes) > 0 && alltrue([
            for prefix in port.allowed_source_address_prefixes :
            prefix == "*" || can(cidrhost(prefix, 0)) || can(cidrhost("${prefix}/32", 0)) || can(cidrhost("${prefix}/128", 0))
          ])
        ]
      ]
    ]))
    error_message = "allowed_source_address_prefixes needs at least one entry, each \"*\", an IP address or a CIDR block."
  }

  validation {
    condition = alltrue(flatten([
      for p in values(var.jit_network_access_policies) : [
        for vm in p.virtual_machines : [
          for port in vm.ports : length(port.allowed_source_address_prefixes) == 1 || !contains(port.allowed_source_address_prefixes, "*")
        ]
      ]
    ]))
    error_message = "\"*\" already allows any source: use it on its own, not alongside addresses."
  }

  validation {
    condition = alltrue(flatten([
      for p in values(var.jit_network_access_policies) : [
        for vm in p.virtual_machines : [
          for port in vm.ports : try(
            port.max_request_access_duration == "P1D" || (
              sum([for i, g in regex("^PT(?:([0-9]+)H)?(?:([0-9]+)M)?$", port.max_request_access_duration) : g == null ? 0 : tonumber(g) * (i == 0 ? 60 : 1)]) >= 5 &&
              sum([for i, g in regex("^PT(?:([0-9]+)H)?(?:([0-9]+)M)?$", port.max_request_access_duration) : g == null ? 0 : tonumber(g) * (i == 0 ? 60 : 1)]) <= 1440
            ),
            false
          )
        ]
      ]
    ]))
    error_message = "max_request_access_duration must be an ISO 8601 duration from PT5M to PT24H (P1D also accepted), such as PT3H or PT1H30M."
  }

  validation {
    condition = length(distinct([
      for k, p in var.jit_network_access_policies : lower("${p.resource_group_id}|${replace(p.location, " ", "")}|${(p.name == null ? k : p.name)}")
    ])) == length(var.jit_network_access_policies)
    error_message = "Two JIT policies have the same name in the same resource group and region; they would overwrite each other."
  }
}

variable "jit_network_access_policy_api_version" {
  description = "api-version for Microsoft.Security/locations/jitNetworkAccessPolicies. 2020-01-01 is the newest stable version."
  type        = string
  default     = "2020-01-01"
  nullable    = false

  validation {
    condition     = can(regex("^[0-9]{4}-[0-9]{2}-[0-9]{2}(-preview)?$", var.jit_network_access_policy_api_version))
    error_message = "jit_network_access_policy_api_version must look like 2020-01-01 or 2024-01-01-preview."
  }
}

variable "pricing_api_version" {
  description = <<DESC
api-version for Microsoft.Security/pricings: the resource-level Defender for Servers settings, and
the subscription plan reads behind the plan checks. Resource-level pricing arrived in 2024-01-01,
the version Microsoft's own resource-level instructions use; 2023-01-01 and older are subscription
only.
DESC
  type        = string
  default     = "2024-01-01"
  nullable    = false

  validation {
    condition     = can(regex("^[0-9]{4}-[0-9]{2}-[0-9]{2}(-preview)?$", var.pricing_api_version))
    error_message = "pricing_api_version must look like 2024-01-01 or 2025-10-01-preview."
  }
}

variable "resource_pricings" {
  description = <<DESC
Defender for Servers on individual machines, keyed by a stable name. Each entry sets the
VirtualMachines plan on one resource, overriding the subscription's setting for it:

- resource_id: a virtual machine, virtual machine scale set or Azure Arc-enabled server. These are
  the only resource types Microsoft supports for resource-level pricing.
- tier: Standard turns on Defender for Servers Plan 1 for the resource (the only plan Microsoft
  allows on a single resource; Plan 2 can only be turned on for a whole subscription). Free turns
  the plan off for the resource, which is how to exclude a machine from a subscription's Plan 1 or
  Plan 2.

Standard bills the resource for Plan 1. Destroying an entry deletes the resource-level setting, and
the resource follows its subscription's plan again.
DESC
  type = map(object({
    resource_id = string
    tier        = optional(string, "Standard")
  }))
  default  = {}
  nullable = false

  validation {
    condition = alltrue([
      for r in values(var.resource_pricings) :
      can(regex("(?i)^/subscriptions/[0-9a-f-]{36}/resourceGroups/[^/]+/providers/(Microsoft\\.Compute/virtualMachines|Microsoft\\.Compute/virtualMachineScaleSets|Microsoft\\.HybridCompute/machines)/[^/]+$", r.resource_id))
    ])
    error_message = "Each resource_pricings resource_id must be a virtual machine, virtual machine scale set or Azure Arc-enabled server id (Microsoft.Compute/virtualMachines, Microsoft.Compute/virtualMachineScaleSets or Microsoft.HybridCompute/machines)."
  }

  validation {
    condition     = alltrue([for r in values(var.resource_pricings) : contains(["Standard", "Free"], r.tier)])
    error_message = "Each resource_pricings tier must be Standard (Plan 1 on the resource) or Free (the plan off for the resource)."
  }

  validation {
    condition     = length(distinct([for r in values(var.resource_pricings) : lower(r.resource_id)])) == length(var.resource_pricings)
    error_message = "A resource can have one Defender for Servers setting: two resource_pricings entries name the same resource."
  }
}

variable "retry_error_message_regex" {
  description = <<DESC
Regular expressions azapi retries on when a write fails, on top of its own default retries. The
default retries throttling only. Set null to add none.
DESC
  type        = list(string)
  default     = ["(?i)too many requests"]
}

variable "schema_validation_enabled" {
  description = <<DESC
Validate request bodies against the schema embedded in the azapi provider at plan. That schema only
knows the api-versions the installed azapi release shipped with, and azapi refuses any other. When
you move an api-version variable to a version newer than your azapi knows, either upgrade azapi or
set this to false, and ARM validates the body on the PUT instead. resource_pricings
is not checked either way: azapi has no such check for a setting that already exists.
DESC
  type        = bool
  default     = true
  nullable    = false
}

variable "sql_vulnerability_assessment_api_version" {
  description = <<DESC
api-version for Microsoft.Security/sqlVulnerabilityAssessments and its baselineRules. 2026-04-01-preview
is the unified API Microsoft documents for SQL vulnerability assessment across Azure SQL Database,
SQL Managed Instance, Synapse and SQL on machines, and the only version of these settings azapi 2.14
knows. It is a preview API.
DESC
  type        = string
  default     = "2026-04-01-preview"
  nullable    = false

  validation {
    condition     = can(regex("^[0-9]{4}-[0-9]{2}-[0-9]{2}(-preview)?$", var.sql_vulnerability_assessment_api_version))
    error_message = "sql_vulnerability_assessment_api_version must look like 2026-04-01-preview or 2027-01-01."
  }
}

variable "sql_vulnerability_assessment_baseline_rules" {
  description = <<DESC
SQL vulnerability assessment baselines, keyed by a stable name (preview API). A baseline records the
results you accept for one rule on one database, so the rule passes while results match.

- resource_id: the database. An Azure SQL database (Microsoft.Sql/servers/{s}/databases/{d}), a
  managed instance database, a Synapse SQL pool, or a database of SQL Server on an Azure VM or Azure
  Arc machine (.../sqlServers/{s}/databases/{d}). For a database that has no resource id of its own,
  such as master, give the server (Microsoft.Sql/servers, Microsoft.Sql/managedInstances or
  Microsoft.Synapse/workspaces) and set database_name.
- database_name: only with a server-level resource_id, for example master.
- rule_id: the vulnerability assessment rule, for example VA2108.
- latest_scan: true takes the baseline from the latest scan's results, at the time of the apply.
  results must then be empty.
- results: the accepted result rows, each a list of column values, for example
  [["userA", "SELECT"], ["userB", "SELECT"]]. An empty list with latest_scan false accepts an empty
  result.

Writing a baseline replaces any earlier baseline for that rule. Destroying an entry deletes the rule
from the database's baseline.
DESC
  type = map(object({
    resource_id   = string
    database_name = optional(string)
    rule_id       = string
    latest_scan   = optional(bool, false)
    results       = optional(list(list(string)), [])
  }))
  default  = {}
  nullable = false

  validation {
    condition = alltrue([
      for b in values(var.sql_vulnerability_assessment_baseline_rules) :
      can(regex("(?i)^/subscriptions/[0-9a-f-]{36}/resourceGroups/[^/]+/providers/(Microsoft\\.Sql/servers/[^/]+/databases|Microsoft\\.Sql/managedInstances/[^/]+/databases|Microsoft\\.Synapse/workspaces/[^/]+/sqlPools|Microsoft\\.Compute/virtualMachines/[^/]+/sqlServers/[^/]+/databases|Microsoft\\.HybridCompute/machines/[^/]+/sqlServers/[^/]+/databases)/[^/]+$", b.resource_id)) ||
      can(regex("(?i)^/subscriptions/[0-9a-f-]{36}/resourceGroups/[^/]+/providers/(Microsoft\\.Sql/servers|Microsoft\\.Sql/managedInstances|Microsoft\\.Synapse/workspaces)/[^/]+$", b.resource_id))
    ])
    error_message = "Each baseline rule resource_id must be a database (Azure SQL, managed instance, Synapse SQL pool, or SQL Server on an Azure VM or Arc machine), or a server or workspace together with database_name."
  }

  validation {
    condition = alltrue([
      for b in values(var.sql_vulnerability_assessment_baseline_rules) :
      can(regex("(?i)^/subscriptions/[0-9a-f-]{36}/resourceGroups/[^/]+/providers/(Microsoft\\.Sql/servers|Microsoft\\.Sql/managedInstances|Microsoft\\.Synapse/workspaces)/[^/]+$", b.resource_id)) == (b.database_name != null)
    ])
    error_message = "Set database_name exactly when resource_id is a server or workspace (a database id already names the database)."
  }

  validation {
    condition = alltrue([
      for b in values(var.sql_vulnerability_assessment_baseline_rules) : b.database_name == null || length(trimspace(coalesce(b.database_name, "x"))) > 0
    ])
    error_message = "database_name cannot be empty."
  }

  validation {
    condition = alltrue([
      for b in values(var.sql_vulnerability_assessment_baseline_rules) : length(trimspace(b.rule_id)) > 0 && !can(regex("[/\\\\?#%\\s]", b.rule_id))
    ])
    error_message = "Each rule_id must be a non-empty rule id, such as VA2108, without spaces, /, \\, ?, # or %."
  }

  validation {
    condition = alltrue([
      for b in values(var.sql_vulnerability_assessment_baseline_rules) : !(b.latest_scan && length(b.results) > 0)
    ])
    error_message = "results must be empty when latest_scan is true: the baseline then comes from the latest scan."
  }

  validation {
    condition = length(distinct([
      for b in values(var.sql_vulnerability_assessment_baseline_rules) : lower("${b.resource_id}|${(b.database_name == null ? "" : b.database_name)}|${b.rule_id}")
    ])) == length(var.sql_vulnerability_assessment_baseline_rules)
    error_message = "Two baseline entries name the same rule on the same database; the second would overwrite the first."
  }
}

variable "sql_vulnerability_assessments" {
  description = <<DESC
SQL vulnerability assessment (express configuration) settings, keyed by a stable name (preview API).
Each entry turns vulnerability assessment on or off for one Azure SQL logical server
(Microsoft.Sql/servers), SQL managed instance (Microsoft.Sql/managedInstances) or Synapse workspace
(Microsoft.Synapse/workspaces). The express configuration needs no storage account.

- resource_id: the server, managed instance or workspace.
- enabled: true sets state Enabled, false sets Disabled.

Needs Microsoft Defender for Azure SQL (pricing SqlServers) on the subscription. With that plan on,
Defender for Cloud already enables the express configuration for the subscription's Azure SQL
databases, so an entry here mainly pins the setting or turns it off for one server.
DESC
  type = map(object({
    resource_id = string
    enabled     = optional(bool, true)
  }))
  default  = {}
  nullable = false

  validation {
    condition = alltrue([
      for s in values(var.sql_vulnerability_assessments) :
      can(regex("(?i)^/subscriptions/[0-9a-f-]{36}/resourceGroups/[^/]+/providers/(Microsoft\\.Sql/servers|Microsoft\\.Sql/managedInstances|Microsoft\\.Synapse/workspaces)/[^/]+$", s.resource_id))
    ])
    error_message = "Each sql_vulnerability_assessments resource_id must be an Azure SQL server, SQL managed instance or Synapse workspace id."
  }

  validation {
    condition     = length(distinct([for s in values(var.sql_vulnerability_assessments) : lower(s.resource_id)])) == length(var.sql_vulnerability_assessments)
    error_message = "A server can have one vulnerability assessment setting: two sql_vulnerability_assessments entries name the same resource."
  }
}

variable "subscription_plan_checks_enabled" {
  description = <<DESC
Read the Defender plans of the subscriptions the entries touch (Microsoft.Security/pricings, a
read-only call at plan) so the check blocks can warn when a section's plan is off: Defender for
Servers Plan 2 for JIT, Defender for APIs for API collections, Defender for Azure SQL for SQL
vulnerability assessment, and redundant or blocked resource-level pricing. The deploying identity
then needs read access to those subscriptions' pricings (Reader or Security Reader). Set false to
skip the reads and the warnings.
DESC
  type        = bool
  default     = true
  nullable    = false
}

variable "timeouts" {
  description = "azapi operation timeouts for every resource the module writes, as durations such as \"30m\". Any left unset keep the provider's default."
  type = object({
    create = optional(string)
    read   = optional(string)
    update = optional(string)
    delete = optional(string)
  })
  default  = {}
  nullable = false
}
