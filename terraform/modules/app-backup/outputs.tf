output "bucket" {
  description = "Name of the app's backup bucket."
  value       = b2_bucket.this.bucket_name
}

output "key_id" {
  description = "ID of the B2 key used on the VPS."
  value       = b2_application_key.vps.application_key_id
}

output "key" {
  description = "Secret of the B2 key used on the VPS."
  value       = b2_application_key.vps.application_key
  sensitive   = true
}
