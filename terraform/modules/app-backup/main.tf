locals {
  # Time to bring files back after somebody with the VPS key hid or overwrote them.
  days_hidden = 14

  # pitr: 14 days of point-in-time recovery need a base backup that is older than that.
  days_visible = {
    "pitr/" = 16
    "ltr/"  = 365
  }
}

# B2 itself deletes old backups, so retention needs neither the VPS nor ops-stack.
resource "b2_bucket" "this" {
  bucket_name = "${var.bucket_prefix}-app-${var.app_name}"
  bucket_type = "allPrivate"

  dynamic "lifecycle_rules" {
    for_each = local.days_visible
    content {
      file_name_prefix                                       = lifecycle_rules.key
      days_from_uploading_to_hiding                          = lifecycle_rules.value
      days_from_hiding_to_deleting                           = local.days_hidden
      days_from_starting_to_canceling_unfinished_large_files = 7
    }
  }

  # Removing an app must not touch its backups: the plan fails here instead of half-way through the apply.
  lifecycle {
    prevent_destroy = true
  }
}

# Without listBuckets the S3 API answers 403; here it only shows this bucket.
# Never add deleteFiles: whoever takes over the VPS could then destroy the backups.
resource "b2_application_key" "vps" {
  key_name     = "app-${var.app_name}-vps"
  bucket_ids   = [b2_bucket.this.bucket_id]
  capabilities = ["listBuckets", "listFiles", "readFiles", "writeFiles"]
}
