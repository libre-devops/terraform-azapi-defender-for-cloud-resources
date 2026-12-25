<!--
  Keep the title and badges OUTSIDE the centered <div>: the Terraform Registry's markdown renderer
  does not parse markdown inside an HTML block, so a # heading or [![badge]] in the div renders as
  literal text on the registry. Only the logo (HTML) goes in the div.
-->
<div align="center">
  <a href="https://libredevops.org">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://libredevops.org/assets/libre-devops-white.png">
      <img alt="Libre DevOps" src="https://libredevops.org/assets/libre-devops-black.png" width="300">
    </picture>
  </a>
</div>


# Terraform AzAPI Defender for Cloud Resources

Microsoft Defender for Cloud settings that attach to individual resources, through the
[Azure/azapi](https://registry.terraform.io/providers/Azure/azapi/latest) provider: Defender for
Servers on single machines, just-in-time VM access, Defender for APIs onboarding, and SQL
vulnerability assessment with baselines.

[![CI](https://github.com/libre-devops/terraform-azapi-defender-for-cloud-resources/actions/workflows/ci.yml/badge.svg)](https://github.com/libre-devops/terraform-azapi-defender-for-cloud-resources/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/libre-devops/terraform-azapi-defender-for-cloud-resources?sort=semver&label=release)](https://github.com/libre-devops/terraform-azapi-defender-for-cloud-resources/releases/latest)
[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)
[![License](https://img.shields.io/github/license/libre-devops/terraform-azapi-defender-for-cloud-resources)](./LICENSE)

---

## What it manages

azurerm has no resource for any of these, so the module writes them with azapi. Each section is an
optional map keyed by a stable name, and each entry names the resource it configures by id.

| Section | ARM type | Target | Needs (on the subscription) |
|---|---|---|---|
| `resource_pricings` | `Microsoft.Security/pricings` (extension) | A virtual machine, scale set or Azure Arc-enabled server | Nothing to turn a machine off; Plan 1 bills the machine |
| `jit_network_access_policies` | `Microsoft.Security/locations/jitNetworkAccessPolicies` | A resource group and region, listing virtual machines | Defender for Servers Plan 2 |
| `api_collections` | `Microsoft.Security/apiCollections` (extension) | An API Management API | Defender for APIs (pricing `Api`) |
| `sql_vulnerability_assessments` | `Microsoft.Security/sqlVulnerabilityAssessments` (extension, **preview**) | An Azure SQL server, SQL managed instance or Synapse workspace | Defender for Azure SQL (pricing `SqlServers`) |
| `sql_vulnerability_assessment_baseline_rules` | `Microsoft.Security/sqlVulnerabilityAssessments/baselineRules` (**preview**) | A database (or a server plus `database_name`) | Defender for Azure SQL, or Defender for SQL servers on machines for SQL Server on VMs and Arc |

### What it does not manage

- **Subscription-wide Defender for Cloud**: plans, security contacts, integrations, the Log
  Analytics workspace, continuous export and custom assessments. Those are
  [terraform-azurerm-defender-for-cloud](https://github.com/libre-devops/terraform-azurerm-defender-for-cloud).
- **Defender for Storage per storage account** (`defenderForStorageSettings`) and **Advanced Threat
  Protection settings** (`advancedThreatProtectionSettings`). azurerm covers both
  (`azurerm_security_center_storage_defender`, `azurerm_advanced_threat_protection`), and the
  subscription module wraps the first.
- **Classic SQL vulnerability assessment** (results in your own storage account). That is
  `azurerm_mssql_server_vulnerability_assessment`. This module uses the express configuration, which
  needs no storage account.
- **JIT access requests.** Requesting access (the policy's initiate action) is an operational step
  for the person who needs the port, not configuration.

## Cost

Everything in this module either bills directly or only does something on a paid plan, so read this
before applying:

- **`resource_pricings`** with `tier = "Standard"` turns on Defender for Servers Plan 1 for that
  machine, which is billed per machine. `tier = "Free"` turns the plan off for the machine and
  removes its charge.
- **`api_collections`**: Defender for APIs bills per subscription for the API traffic of onboarded
  APIs, against the entitlement of the plan chosen (Plan 1 by default, with overage charges past one
  million calls a month). Each onboarded API adds to that traffic.
- **`jit_network_access_policies`** cost nothing on top of Defender for Servers Plan 2, which they
  need. **SQL vulnerability assessment** in the express configuration is included in Defender for
  Azure SQL "at no extra cost", in Microsoft's words, and needs that plan.
- Nothing in this repository applies the module. CI runs offline gates only (there is no live
  self-test job and no deploy workflow), and `just apply` and `just e2e` refuse to run unless
  `DEFENDER_ACCEPT_BILLING=yes` is set.

## Usage

```hcl
module "defender_for_cloud_resources" {
  source  = "libre-devops/defender-for-cloud-resources/azapi"
  version = "~> 4.0"

  resource_pricings = {
    build-agent = { resource_id = azurerm_linux_virtual_machine.build_agent.id, tier = "Free" }
  }

  jit_network_access_policies = {
    workload = {
      resource_group_id = module.rg.ids[local.rg_name]
      location          = azurerm_linux_virtual_machine.jump_box.location
      virtual_machines = [{
        id    = azurerm_linux_virtual_machine.jump_box.id
        ports = [{
          number                          = 22
          protocol                        = "TCP"
          allowed_source_address_prefixes = var.admin_source_prefixes
        }]
      }]
    }
  }

  api_collections = {
    orders = { api_management_api_id = azurerm_api_management_api.orders.id }
  }

  sql_vulnerability_assessments = {
    workload = { resource_id = azurerm_mssql_server.this.id }
  }
}
```

See [`examples/minimal`](./examples/minimal) (one machine excluded, nothing billed) and
[`examples/complete`](./examples/complete) (every section).

## Defender for Servers on individual machines

The `VirtualMachines` plan can be set on a single virtual machine, scale set or Azure Arc-enabled
server, overriding the subscription. Microsoft allows two things per resource:

- **Plan 1 on** (`tier = "Standard"`, sent as `pricingTier = Standard`, `subPlan = P1`). Plan 2 cannot
  be turned on for one resource, only for a subscription.
- **The plan off** (`tier = "Free"`), for Plan 1 and Plan 2 alike. This is how to exclude a machine,
  such as a build agent, from a subscription's plan.

A subscription plan with `enforce = True` stops resources overriding it; the module warns when it
finds one. **Destroying an entry** sends DELETE, which removes the resource-level setting: the
machine then follows its subscription again (the API reports it as inherited). Changing the tier does
the same first, so for a moment the machine is on its subscription's plan.

The API has an entry for every machine, the inherited one included, so an entry here is written over it
and never imported. Before 4.1.1 the module tried to create it, and every apply stopped with "Resource
already exists".

Resource-level pricing arrived in api-version 2024-01-01, the version Microsoft's own instructions
use and this module's default.

## Just-in-time VM access

A JIT policy lists virtual machines and, for each, the ports a user may ask to open, the protocol,
the sources a request may open them to, and the longest time a request may last.

- **What Defender for Cloud does with it.** When the policy is created, Defender for Cloud makes
  sure deny-all inbound rules exist for the listed ports in the machines' network security groups
  and Azure Firewall rules, and opens a port only for an approved request, for its duration. Rules
  that already exist for a port take priority over the new deny rule.
- **Network security groups managed by Terraform.** Defender for Cloud adds and changes NSG rules
  on its own. A Terraform configuration that owns an NSG's whole rule list, for example with inline
  `security_rule` blocks, sees those rules as drift and removes them on the next apply. Manage NSG
  rules as separate resources (as `terraform-azurerm-nsg-rules` does) so the two do not fight.
- **Azure Firewall.** JIT works through an Azure Firewall on the machine's virtual network only with
  Rules (Classic), not Firewall policies, and not with a firewall managed by Azure Firewall Manager.
  Set `public_ip_address` to the firewall's public IP for a machine behind one.
- **Defaults.** Each port defaults to Microsoft's own defaults: protocol `*`, any source (`["*"]`,
  which lets the requester choose the source address) and three hours (`PT3H`). Durations run from
  `PT5M` to `PT24H`.
- **The policy name and the portal.** The portal keeps one policy named `default` per resource
  group and region and adds every machine enabled there to it. A policy named `default` here is
  that same object, and Terraform owns its machine list: a machine added in the portal is removed on
  the next apply. Use another name to keep the two apart. The request history the service writes
  into a policy is not part of the module's body and is left alone.
- **Location** is the region of the policy's machines, and Microsoft's examples keep the policy in
  its machines' resource group. The module warns when a machine is in another resource group, or in
  more than one policy.

**Destroying an entry** deletes the policy, which ends just-in-time access for its machines.
Microsoft does not document what happens to the deny rules it added to the network security groups
when a policy is deleted.

## Defender for APIs

An entry onboards one API Management API. The module takes the API's resource id
(`azurerm_api_management_api.id`), derives the API Management service (the parent of the collection
in ARM) and the API name from it, and drops a `;rev=N` revision suffix, since Defender for APIs
onboards the API. The collection has no settable properties: the PUT is the onboarding, and
**destroying an entry offboards the API**.

Microsoft's requirements: API Management in the Premium, Standard, Basic or Developer tier; REST
APIs only; not APIs exposed through the self-hosted gateway or managed in API Management workspaces;
and one of the regions Defender for APIs runs in. Onboarded APIs take up to 50 minutes to appear in
the portal.

## SQL vulnerability assessment (preview API)

These use the unified SQL vulnerability assessment API, `2026-04-01-preview`, which Microsoft
documents as managing vulnerability assessment across Azure SQL Database, SQL Managed Instance,
Synapse and SQL Server on machines. It is a preview API: its shape can change before it is stable.

- **Settings** (`sql_vulnerability_assessments`) turn the express configuration on (`Enabled`) or
  off (`Disabled`) for an Azure SQL server, managed instance or Synapse workspace. With Defender for
  Azure SQL on, Defender for Cloud already enables the express configuration for the subscription's
  Azure SQL databases, so an entry mainly pins the setting or turns it off for one server. Switching
  a server from the classic to the express configuration does not carry baselines or scan history
  across. **Destroying an entry** deletes the settings; Microsoft does not say whether that turns
  assessment off or leaves the plan's automatic enablement in charge, so set `enabled = false`
  first if the aim is to switch it off.
- **Baselines** (`sql_vulnerability_assessment_baseline_rules`) record the results you accept for
  one rule on one database, so the rule passes while the results match. `latest_scan = true` takes
  the latest scan's results at the time of the apply; `results` lists accepted rows explicitly.
  Writing a baseline replaces any earlier one for that rule, and **destroying an entry** deletes the
  rule from the baseline. For a database without a resource id of its own, such as `master`, give
  the server and set `database_name`; the module then sends `databaseName` on every call.

For Azure SQL Database alone, Microsoft.Sql has its own stable API for the express configuration
(`Microsoft.Sql/servers/sqlVulnerabilityAssessments`). This module uses the unified Microsoft.Security
API because it is the one that covers every SQL service the same way.

## Plan checks

With `subscription_plan_checks_enabled` (the default), the module reads the Defender plans of the
subscriptions its entries touch, a read-only call at plan, and `check` blocks warn without blocking
when:

- a JIT machine's subscription lacks Defender for Servers Plan 2, or the machine also has a
  resource-level setting (which is Plan 1 or off, neither of which includes JIT);
- an API collection's subscription lacks Defender for APIs;
- SQL vulnerability assessment is turned on in a subscription without Defender for Azure SQL;
- a resource-level setting matches its subscription and so changes nothing, the subscription
  enforces its plan, or Plan 1 is set on a machine in a Plan 2 subscription (Microsoft documents
  Plan 1 per resource, and turning plans off per resource, but not that mix).

The reads need Reader or Security Reader on those subscriptions. Set
`subscription_plan_checks_enabled = false` to skip them and the plan warnings.

## Permissions

| Section | Role Microsoft documents |
|---|---|
| `resource_pricings` | Security Admin, or Contributor or Owner at subscription level, for turning Defender plans on and off. Contributor at resource group level is not enough. |
| `jit_network_access_policies` | `Microsoft.Security/locations/jitNetworkAccessPolicies/write` and `Microsoft.Compute/virtualMachines/write`, on the subscription or (through the API) the resource group of the machines. |
| `api_collections` | API Management Service Contributor, plus the permissions for enabling Defender plans. |
| SQL settings and baselines | SQL Security Manager or Security Admin. |
| Plan checks | Reader or Security Reader on the subscriptions. |

## API versions

Every api-version is a variable, so a root module can move one without a module release.

| Variable | Default | Used for |
|---|---|---|
| `pricing_api_version` | `2024-01-01` | Resource-level pricing and the plan reads |
| `jit_network_access_policy_api_version` | `2020-01-01` | JIT policies (newest stable) |
| `api_collection_api_version` | `2023-11-15` | API collections (stable) |
| `sql_vulnerability_assessment_api_version` | `2026-04-01-preview` | SQL settings and baselines (preview) |

azapi validates bodies at plan against a schema embedded in the provider, which only knows the
api-versions its release shipped with, and refuses any other. When you move to a version your azapi
does not know, upgrade azapi or set `schema_validation_enabled = false`, and ARM validates the body
on the PUT instead. azapi 2.14 knows pricings up to `2026-07-01`, JIT `2015-06-01-preview` and
`2020-01-01`, API collections `2022-11-20-preview` and `2023-11-15`, and only `2026-04-01-preview` for
the SQL settings and baselines.

## What the module enforces

At plan: target ids of the right resource type for every section; Standard or Free for a machine;
one setting per machine and per SQL server; JIT policies with at least one machine and port, whole
port numbers from 0 to 65535 listed once per machine, `TCP`, `UDP` or `*`, source prefixes that are
`*` (alone), IP addresses or CIDR blocks, durations from `PT5M` to `PT24H`, a valid Azure Firewall
IP, and no two policies with one name in one resource group and region; one onboarding per API
(revisions included); `database_name` exactly when a baseline targets a server, no results with
`latest_scan`, and one baseline per rule and database; and api-version shapes.

## Terraform policy

[`policies`](./policies) holds [Terraform policies](https://developer.hashicorp.com/terraform/policy) for
the resources this module manages. In an HCP Terraform or Terraform Enterprise policy set they check
every plan, whichever module or resource block a resource comes from.

| Policy | Resource | What it asks for |
|--------|----------|------------------|
| `defender_sql_vulnerability_assessment_on` | `azapi_resource` | Set state to Enabled (enabled = true in the Libre DevOps module), so that the databases are scanned for misconfigurations and excessive permissions. Ignore this if you turn scanning off here on purpose. |

They warn and never stop a run, and the module works the same without them. To use them, copy the
folder at a release tag into the repository behind your policy set, and raise `enforcement_level` on
the ones that should stop a run. They need Terraform 1.17 or later. `just policy` checks them with
[`tfpolicy`](https://developer.hashicorp.com/terraform/policy/install), and the
[Terraform policy standards](https://libredevops.org/docs/documents/terraform-policy-standards) say how
they are written.

## Developing

Local work needs **PowerShell 7+** and **[`just`](https://github.com/casey/just)**, because the recipes
wrap the [LibreDevOpsHelpers](https://www.powershellgallery.com/packages/LibreDevOpsHelpers)
PowerShell module, and **[uv](https://docs.astral.sh/uv/)** for the schema coverage check. Run `just`
to list recipes. The ones that need no cloud access:

- `just validate`: format check, validate, tflint and Trivy over the module and both examples.
- `just test`: the Terraform tests, against a mocked azapi provider whose embedded schema still
  validates every type and body.
- `just schema-coverage`: every azapi argument is set or excluded with a reason in
  `.schema-coverage.yaml`.
- `just docs`: regenerate this README from `HEADER.md`.

`just plan`, `just apply`, `just destroy` and `just e2e` mirror the `libre-devops/terraform-azure`
action against the remote state; the two that apply need `DEFENDER_ACCEPT_BILLING=yes` (see Cost).
Releasing is `just increment-release [patch|minor|major]`, and the Terraform Registry picks up the
tag.

## Security scan exceptions

This module is scanned with [Trivy](https://github.com/aquasecurity/trivy); HIGH and CRITICAL
findings fail the build. Any waiver is a deliberate, reviewed decision, never a way to quiet a
finding that should be fixed. Waivers live in [`.trivyignore.yaml`](./.trivyignore.yaml) (the
machine-applied source of truth, passed to Trivy with `--ignorefile`) and are mirrored in the table
below so the reason is auditable.

| Trivy ID | Resource | Finding | Justification |
|----------|----------|---------|---------------|
| _None_   |          |         |               |

## Reference

The Requirements, Providers, Inputs, Outputs, and Resources below are generated by `terraform-docs`.
