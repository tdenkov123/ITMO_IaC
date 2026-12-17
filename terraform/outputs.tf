output "release" { value = local.release }
output "app_url" { value = "http://${yandex_compute_instance.node["worker"].network_interface[0].nat_ip_address}:30080" }
output "machines" {
  value = { for key, node in local.nodes : key => {
    public_ip  = yandex_compute_instance.node[key].network_interface[0].nat_ip_address
    private_ip = node.ip
    vcpus      = node.vcpus
    ram_mib    = node.ram
    zone       = yandex_compute_instance.node[key].zone
  } }
}

output "inventory" {
  sensitive = true
  value = yamlencode({
    all = {
      vars = {
        ansible_user                 = "ubuntu"
        ansible_ssh_private_key_file = ".local/id_ed25519"
        ansible_ssh_common_args      = "-o IdentitiesOnly=yes -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile=.local/known_hosts_${local.stack_id}"
        ansible_python_interpreter   = "/usr/bin/python3"
        lab_users                    = local.profile.users
        lab_version                  = local.release
      }
      hosts = { for key, node in local.nodes : key => {
        ansible_host  = yandex_compute_instance.node[key].network_interface[0].nat_ip_address
        private_ip    = node.ip
        expected_cpus = node.vcpus
        expected_ram  = node.ram
      } }
    }
  })
}
