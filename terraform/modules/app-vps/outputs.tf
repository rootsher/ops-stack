output "vps_ip" {
  description = "Public IPv4 address of the app VPS."
  value       = hcloud_server.this.ipv4_address
}

output "vps_id" {
  description = "Resource id of the app VPS."
  value       = hcloud_server.this.id
}
