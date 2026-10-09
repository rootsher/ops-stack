terraform {
  required_version = ">= 1.7"

  required_providers {
    hcloud = {
      source  = "hetznercloud/hcloud"
      version = "~> 1.0"
    }
    b2 = {
      source  = "Backblaze/b2"
      version = "~> 0.15.0"
    }
  }
}
