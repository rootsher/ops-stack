variable "app_name" {
  type        = string
  description = "Nazwa apki; używana jako nazwa serwera Hetznera."

  validation {
    condition     = length(trimspace(var.app_name)) > 0
    error_message = "app_name nie może być pustym stringiem."
  }
}

variable "server_type" {
  type        = string
  default     = "cx23"
  description = "Typ/rozmiar VPS na Hetznerze."
}

variable "location" {
  type        = string
  default     = "fsn1"
  description = "Region Hetznera, w którym powstaje VPS."
}

variable "ssh_allowed_ips" {
  type        = list(string)
  description = "CIDR ranges allowed to reach this VPS on port 22. Required, no default - an empty list is a configuration error, never silently permissive."

  validation {
    condition     = length(var.ssh_allowed_ips) > 0
    error_message = "ssh_allowed_ips must contain at least one CIDR range; SSH must never be left open to the entire internet."
  }
}

variable "ssh_key_ids" {
  description = "Hetzner SSH key IDs authorized for root when the server is created."
  type        = list(string)
}
