
terraform {
  required_version = ">= 1.5.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 3.0"
    }
  }
}

provider "azurerm" {
  features {}
}

locals {
  prefix = "${var.project_name}-${var.environment}"
}

# -------------------------
# Resource Group
# -------------------------

resource "azurerm_resource_group" "main" {
  name     = "rg-${local.prefix}"
  location = var.primary_region
  tags     = var.common_tags
}

# -------------------------
# Application Insights
# -------------------------

resource "azurerm_application_insights" "primary" {
  name                = "appi-${local.prefix}-primary"
  location            = var.primary_region
  resource_group_name = azurerm_resource_group.main.name
  application_type    = "web"
  tags                = var.common_tags
}

resource "azurerm_application_insights" "secondary" {
  name                = "appi-${local.prefix}-secondary"
  location            = var.secondary_region
  resource_group_name = azurerm_resource_group.main.name
  application_type    = "web"
  tags                = var.common_tags
}

# -------------------------
# SQL Servers + DB
# -------------------------

resource "azurerm_mssql_server" "primary" {
  name                         = "sql-${local.prefix}-primary"
  resource_group_name          = azurerm_resource_group.main.name
  location                     = var.primary_region
  version                      = "12.0"
  administrator_login          = var.sql_admin_login
  administrator_login_password = var.sql_admin_password
  tags                         = var.common_tags
}

resource "azurerm_mssql_database" "primary" {
  name      = "sqldb-${local.prefix}"
  server_id = azurerm_mssql_server.primary.id
  sku_name  = var.sql_sku
  tags      = var.common_tags
}

resource "azurerm_mssql_server" "secondary" {
  name                         = "sql-${local.prefix}-secondary"
  resource_group_name          = azurerm_resource_group.main.name
  location                     = var.secondary_region
  version                      = "12.0"
  administrator_login          = var.sql_admin_login
  administrator_login_password = var.sql_admin_password
  tags                         = var.common_tags
}

resource "azurerm_mssql_failover_group" "failover" {
  name      = "fg-${local.prefix}"
  server_id = azurerm_mssql_server.primary.id

  databases = [
    azurerm_mssql_database.primary.id
  ]

  partner_server {
    id = azurerm_mssql_server.secondary.id
  }

  read_write_endpoint_failover_policy {
    mode          = "Automatic"
    grace_minutes = 60
  }

  tags = var.common_tags
}

# -------------------------
# App Service Plans
# -------------------------

resource "azurerm_service_plan" "primary" {
  name                = "asp-${local.prefix}-primary"
  location            = var.primary_region
  resource_group_name = azurerm_resource_group.main.name
  os_type             = "Linux"
  sku_name            = var.web_sku
  tags                = var.common_tags
}

resource "azurerm_service_plan" "secondary" {
  name                = "asp-${local.prefix}-secondary"
  location            = var.secondary_region
  resource_group_name = azurerm_resource_group.main.name
  os_type             = "Linux"
  sku_name            = var.web_sku
  tags                = var.common_tags
}

# -------------------------
# Web Apps
# -------------------------

resource "azurerm_linux_web_app" "primary" {
  name                = "app-${local.prefix}-primary"
  location            = var.primary_region
  resource_group_name = azurerm_resource_group.main.name
  service_plan_id     = azurerm_service_plan.primary.id

  site_config {}

  app_settings = {
    ASPNETCORE_ENVIRONMENT = var.aspnet_environment
    APPLICATIONINSIGHTS_CONNECTION_STRING = azurerm_application_insights.primary.connection_string
    ConnectionStrings__DefaultConnection = "Server=tcp:${azurerm_mssql_failover_group.failover.read_write_endpoint[0].fqdn},1433;Initial Catalog=${azurerm_mssql_database.primary.name};User ID=${var.sql_admin_login};Password=${var.sql_admin_password};"
  }

  tags = var.common_tags
}

resource "azurerm_linux_web_app" "secondary" {
  name                = "app-${local.prefix}-secondary"
  location            = var.secondary_region
  resource_group_name = azurerm_resource_group.main.name
  service_plan_id     = azurerm_service_plan.secondary.id

  site_config {}

  app_settings = {
    ASPNETCORE_ENVIRONMENT = var.aspnet_environment
    APPLICATIONINSIGHTS_CONNECTION_STRING = azurerm_application_insights.secondary.connection_string
    ConnectionStrings__DefaultConnection = "Server=tcp:${azurerm_mssql_failover_group.failover.read_write_endpoint[0].fqdn},1433;Initial Catalog=${azurerm_mssql_database.primary.name};User ID=${var.sql_admin_login};Password=${var.sql_admin_password};"
  }

  tags = var.common_tags
}

# -------------------------
# Azure Front Door (Standard)
# -------------------------

resource "azurerm_cdn_frontdoor_profile" "fd" {
  name                = "fd-${local.prefix}"
  resource_group_name = azurerm_resource_group.main.name
  sku_name            = var.frontdoor_sku
  tags                = var.common_tags
}

resource "azurerm_cdn_frontdoor_endpoint" "fd_endpoint" {
  name                     = "fd-endpoint-${local.prefix}"
  cdn_frontdoor_profile_id = azurerm_cdn_frontdoor_profile.fd.id
}

resource "azurerm_cdn_frontdoor_origin_group" "fd_origin_group" {
  name                     = "fd-og-${local.prefix}"
  cdn_frontdoor_profile_id = azurerm_cdn_frontdoor_profile.fd.id

  load_balancing {
    sample_size                = 4
    successful_samples_required = 3
  }

  health_probe {
    protocol            = "Https"
    path                = "/"
    interval_in_seconds = 30
  }
}

resource "azurerm_cdn_frontdoor_origin" "primary" {
  name                          = "primary-origin"
  cdn_frontdoor_origin_group_id = azurerm_cdn_frontdoor_origin_group.fd_origin_group.id
  host_name                     = azurerm_linux_web_app.primary.default_hostname
  http_port                     = 80
  https_port                    = 443
  priority                      = 1
  weight                        = 1000
  certificate_name_check_enabled = true
}

resource "azurerm_cdn_frontdoor_origin" "secondary" {
  name                          = "secondary-origin"
  cdn_frontdoor_origin_group_id = azurerm_cdn_frontdoor_origin_group.fd_origin_group.id
  host_name                     = azurerm_linux_web_app.secondary.default_hostname
  http_port                     = 80
  https_port                    = 443
  priority                      = 2
  weight                        = 1000
  certificate_name_check_enabled = true
}

resource "azurerm_cdn_frontdoor_route" "fd_route" {
  name                          = "route-${local.prefix}"
  cdn_frontdoor_endpoint_id     = azurerm_cdn_frontdoor_endpoint.fd_endpoint.id
  cdn_frontdoor_origin_group_id = azurerm_cdn_frontdoor_origin_group.fd_origin_group.id
  cdn_frontdoor_origin_ids = azure

  supported_protocols    = ["Http", "Https"]
  patterns_to_match      = ["/*"]
  forwarding_protocol    = "HttpsOnly"
  https_redirect_enabled = true
}
