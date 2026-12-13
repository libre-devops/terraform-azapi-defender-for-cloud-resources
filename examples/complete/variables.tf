variable "admin_source_prefixes" {
  description = "Source addresses a just-in-time request may open SSH to. The default is a documentation range (RFC 5737): replace it with your admin network."
  type        = list(string)
  default     = ["203.0.113.0/24"]
}

variable "api_name" {
  description = "Name of the API Management API to onboard to Defender for APIs."
  type        = string
  default     = "echo-api"
}

variable "loc" {
  description = "Outfix: short Azure region code used in the target resources' names."
  type        = string
  default     = "eun"
}

variable "managed_identity_client_id" {
  description = "Client id of the user-assigned managed identity Terraform signs in as. Null for a system-assigned identity."
  type        = string
  default     = null
}

variable "short" {
  description = "Infix: short product code used in the target resources' names."
  type        = string
  default     = "ldo"
}
