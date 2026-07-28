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
  default     = "cx22"
  description = "Typ/rozmiar VPS na Hetznerze."
}

variable "location" {
  type        = string
  default     = "fsn1"
  description = "Region Hetznera, w którym powstaje VPS."
}
