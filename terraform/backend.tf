# State lives in B2: private bucket, every version kept, its own key (terraform/NOTES.md).
# The bucket name is per installation: terraform/backend.hcl (outside Git, see backend.hcl.example), passed with
#   terraform init -backend-config=backend.hcl
terraform {
  backend "s3" {
    key    = "ops-stack/terraform.tfstate"
    region = "eu-central-003"
    endpoints = {
      s3 = "https://s3.eu-central-003.backblazeb2.com"
    }

    shared_credentials_files = ["~/.config/ops-stack/b2-credentials"]
    profile                  = "terraform-state"

    # B2 has no conditional writes, so there is no state locking: never run two applies at once.
    use_lockfile = false

    # B2 is not AWS.
    skip_credentials_validation = true
    skip_region_validation      = true
    skip_requesting_account_id  = true
    skip_metadata_api_check     = true
    skip_s3_checksum            = true
  }
}
