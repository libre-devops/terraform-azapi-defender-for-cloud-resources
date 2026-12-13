# Managed identity only, as on an agent running in Azure: no az login and no client secret. Leave
# managed_identity_client_id null for a system-assigned identity.
provider "azurerm" {
  features {}

  # azurerm 5 registers no resource providers by default, and the data sources need none.
  resource_providers_to_register = []

  use_msi   = true
  use_cli   = false
  client_id = var.managed_identity_client_id
}

# azapi writes the resource-level Defender for Servers setting and reads the subscription's plan for
# the module's checks.
provider "azapi" {
  use_msi   = true
  use_cli   = false
  client_id = var.managed_identity_client_id
}
