variable "hcloud_token" {
  description = "Hetzner Cloud API token; normally supplied via the TF_VAR_hcloud_token environment variable, never committed."
  type        = string
  sensitive   = true
}

variable "b2_key_id" {
  description = "ID of the B2 key that creates app buckets and their keys. Never put this key on a VPS."
  type        = string
}

variable "b2_key" {
  description = "Secret of the B2 key that creates app buckets and their keys."
  type        = string
  sensitive   = true
}

variable "apps" {
  description = "Map of apps to provision; each key is an app name, each value configures that app's VPS/firewall."
  type = map(object({
    server_type     = optional(string)
    location        = optional(string)
    ssh_allowed_ips = list(string)
  }))
  default = {}
}

variable "coolify_ssh_public_key" {
  description = "Public key of Coolify's \"coolify-app-servers\" key pair; lets Coolify deploy to new servers."
  type        = string
}

variable "operator_ssh_public_key" {
  description = "Public key of the operator's SSH key pair (~/.ssh/id_ed25519_vps); lets Ansible log in as root on new servers."
  type        = string
}
