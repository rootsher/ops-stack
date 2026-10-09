provider "hcloud" {
  token = var.hcloud_token
}

provider "b2" {
  application_key_id = var.b2_key_id
  application_key    = var.b2_key
}

resource "hcloud_ssh_key" "coolify" {
  name       = "coolify-app-servers"
  public_key = var.coolify_ssh_public_key
}

resource "hcloud_ssh_key" "operator" {
  name       = "operator"
  public_key = var.operator_ssh_public_key
}

module "app" {
  source   = "./modules/app-vps"
  for_each = var.apps

  app_name        = each.key
  server_type     = coalesce(each.value.server_type, "cx23")
  location        = coalesce(each.value.location, "fsn1")
  ssh_allowed_ips = each.value.ssh_allowed_ips
  ssh_key_ids     = [hcloud_ssh_key.coolify.id, hcloud_ssh_key.operator.id]
}

module "backup" {
  source   = "./modules/app-backup"
  for_each = var.apps

  app_name = each.key
}
