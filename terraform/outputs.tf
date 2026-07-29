output "apps" {
  description = "Per-app VPS IP and id, for consumption by the Ansible stage."
  value = {
    for name, mod in module.app : name => {
      ip = mod.vps_ip
      id = mod.vps_id
    }
  }
}
