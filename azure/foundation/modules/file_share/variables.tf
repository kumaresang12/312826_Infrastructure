# =============================================================================
# Foundation / File Share submodule - Variables
# =============================================================================

variable "storage_account_name" {
  type        = string
  description = "Globally-unique storage account name (3-24 chars, lowercase alphanumeric)."
}

variable "share_name" {
  type = string
}

variable "location" {
  type = string
}

variable "resource_group_name" {
  type = string
}

variable "protocol" {
  type    = string
  default = "SMB"
}

variable "quota_gb" {
  type    = number
  default = 100
}

variable "replication" {
  type    = string
  default = "LRS"
}

variable "allowed_subnet_ids" {
  type        = list(string)
  default     = []
  description = "If non-empty, restrict the storage account to these subnets (default Deny)."
}

variable "tags" {
  type    = map(string)
  default = {}
}
