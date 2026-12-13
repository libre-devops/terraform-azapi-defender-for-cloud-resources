terraform {
  required_version = ">= 1.9.0, < 2.0.0"

  required_providers {
    azapi = {
      source = "Azure/azapi"
      # 2.14.0 is the first release whose embedded schema knows every default api-version here
      # (sqlVulnerabilityAssessments 2026-04-01-preview needs 2.11.0) and every version the tests use.
      version = ">= 2.14.0, < 3.0.0"
    }
  }
}
