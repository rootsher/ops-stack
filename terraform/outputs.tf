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
