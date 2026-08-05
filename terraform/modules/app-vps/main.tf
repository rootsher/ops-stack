# HTTP(S) only from Cloudflare, so its proxy cannot be bypassed by connecting to the server IP.
# Source: https://www.cloudflare.com/ips/
locals {
  cloudflare_ips = [
    "173.245.48.0/20",
    "103.21.244.0/22",
    "103.22.200.0/22",
    "103.31.4.0/22",
    "141.101.64.0/18",
    "108.162.192.0/18",
    "190.93.240.0/20",
    "188.114.96.0/20",
    "197.234.240.0/22",
    "198.41.128.0/17",
    "162.158.0.0/15",
    "104.16.0.0/13",
    "104.24.0.0/14",
    "172.64.0.0/13",
    "131.0.72.0/22",
    "2400:cb00::/32",
    "2606:4700::/32",
    "2803:f800::/32",
    "2405:b500::/32",
    "2405:8100::/32",
    "2a06:98c0::/29",
    "2c0f:f248::/32",
  ]
}

resource "hcloud_firewall" "this" {
  name = "${var.app_name}-firewall"

  rule {
    direction  = "in"
    protocol   = "tcp"
    port       = "22"
    source_ips = var.ssh_allowed_ips
  }

  rule {
    direction  = "in"
    protocol   = "tcp"
    port       = "80"
    source_ips = local.cloudflare_ips
  }

  rule {
    direction  = "in"
    protocol   = "tcp"
    port       = "443"
    source_ips = local.cloudflare_ips
  }
}

resource "hcloud_server" "this" {
  name         = var.app_name
  server_type  = var.server_type
  location     = var.location
  image        = "ubuntu-24.04"
  firewall_ids = [hcloud_firewall.this.id]
  ssh_keys     = var.ssh_key_ids

  # Hetzner only injects keys at creation; changing this on a live server would replace it.
  lifecycle {
    ignore_changes = [ssh_keys]
  }
}
