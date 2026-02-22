provider "azurerm" {
  features {
  }
  subscription_id                 = "cebb11dd-3700-4d30-9098-d93c1e727b9c"
  environment                     = "public"
  use_msi                         = false
  use_cli                         = true
  use_oidc                        = false
  resource_provider_registrations = "none"
}
