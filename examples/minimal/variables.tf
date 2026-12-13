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
