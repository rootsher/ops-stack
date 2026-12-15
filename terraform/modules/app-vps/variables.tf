variable "app_name" {
  type        = string
  description = "App name; also the name of the Hetzner server."

  validation {
    condition     = length(trimspace(var.app_name)) > 0
    error_message = "app_name must not be empty."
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
  description = "Hetzner location the VPS is created in."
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
