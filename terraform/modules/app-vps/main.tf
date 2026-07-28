resource "hcloud_server" "this" {
  name        = var.app_name
  server_type = var.server_type
  location    = var.location
  image       = "ubuntu-24.04"
}
