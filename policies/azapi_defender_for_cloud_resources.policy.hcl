# Whether Defender for Cloud scans SQL databases for weaknesses. In an HCP Terraform or Terraform Enterprise policy
# set it is checked for every Microsoft.Security/sqlVulnerabilityAssessments written with azapi_resource, whichever
# module or resource block it comes from.
policy {
  required_providers {
    azapi = {
      source  = "Azure/azapi"
      version = ">= 2.14.0, < 3.0.0"
    }
  }
}

resource_policy "azapi_resource" "defender_sql_vulnerability_assessment_on" {
  enforcement_level = "advisory"

  # Azure compares resource types without case.
  filter = core::startswith(core::lower(attrs.type), "microsoft.security/sqlvulnerabilityassessments@")

  enforce {
    condition     = core::try(attrs.body.properties.state, null) == "Enabled"
    error_message = "Set state to Enabled (enabled = true in the Libre DevOps module), so that the databases are scanned for misconfigurations and excessive permissions. Ignore this if you turn scanning off here on purpose."
  }
}
