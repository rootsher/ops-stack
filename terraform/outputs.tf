output "apps" {
  description = "Per-app VPS IP and id, for consumption by the Ansible stage."
  value = {
    for name, mod in module.app : name => {
      ip = mod.vps_ip
      id = mod.vps_id
    }
  }
}

output "backups" {
  description = "Per-app backup bucket and B2 key, for the Ansible backup role."
  sensitive   = true
  value = {
    for name, mod in module.backup : name => {
      bucket = mod.bucket
      key_id = mod.key_id
      key    = mod.key
    }
  }
}

output "backup_audit_key" {
  description = "List-only B2 key for the backup audit on GitHub Actions (secrets B2_AUDIT_KEY_ID, B2_AUDIT_KEY)."
  sensitive   = true
  value = {
    key_id = b2_application_key.audit.application_key_id
    key    = b2_application_key.audit.application_key
  }
}
