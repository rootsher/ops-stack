provider "hcloud" {
  token = var.hcloud_token
}

module "app" {
  source   = "./modules/app-vps"
  for_each = var.apps

  app_name        = each.key
  server_type     = coalesce(each.value.server_type, "cx23")
  location        = coalesce(each.value.location, "fsn1")
  ssh_allowed_ips = each.value.ssh_allowed_ips
}
