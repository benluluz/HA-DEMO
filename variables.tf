
variable "project_name" { type = string }
variable "environment" { type = string }
variable "primary_region" { type = string }
variable "secondary_region" { type = string }

variable "sql_admin_login" { type = string }
variable "sql_admin_password" { type = string }

variable "sql_sku" { type = string }
variable "web_sku" { type = string }

variable "frontdoor_sku" {
  type    = string
  default = "Standard_AzureFrontDoor"
}

variable "aspnet_environment" {
  type    = string
  default = "Development"
}

variable "common_tags" {
  type    = map(string)
  default = {}
}
