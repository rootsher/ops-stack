terraform {
  required_version = ">= 1.7"

  required_providers {
    b2 = {
      source  = "Backblaze/b2"
      version = "~> 0.15.0"
    }
  }
}
