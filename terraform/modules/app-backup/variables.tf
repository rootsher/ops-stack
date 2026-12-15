variable "app_name" {
  type        = string
  description = "App name; the bucket is called <bucket_prefix>-app-<app_name>."
}

variable "bucket_prefix" {
  description = "Start of every bucket name of this installation (B2 bucket names are global)."
  type        = string
}
