variable "hcloud_token" {
  description = "Hetzner Cloud API token; normally supplied via the TF_VAR_hcloud_token environment variable, never committed."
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
