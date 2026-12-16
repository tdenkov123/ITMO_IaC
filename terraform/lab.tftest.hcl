mock_provider "yandex" {}

variables {
  ssh_public_key = "ssh-ed25519 mock"
  cloud_id       = "mock-cloud"
  folder_id      = "mock-folder"
  client_cidr    = "198.51.100.15/32"
}

run "topology" {
  command = plan
  assert {
    condition = length(yandex_compute_instance.node) == 2 && alltrue([
      for key, vm in yandex_compute_instance.node :
      vm.network_interface[0].nat && vm.network_interface[0].ip_address == local.nodes[key].ip &&
      vm.metadata["enable-oslogin"] == "false" && vm.metadata["ssh-keys"] == "ubuntu:${var.ssh_public_key}" && vm.boot_disk[0].auto_delete
    ])
    error_message = "Проверь NAT, адреса, SSH и удаление дисков на обеих ВМ."
  }
  assert {
    condition = alltrue([
      for key, vm in yandex_compute_instance.node :
      vm.resources[0].cores == (key == "worker" && local.release == "v2" ? 4 : 2) &&
      vm.resources[0].memory == (key == "worker" && local.release == "v1" ? 2 : 4) &&
      vm.resources[0].core_fraction == 50 &&
      vm.boot_disk[0].initialize_params[0].size == 20 &&
      vm.boot_disk[0].initialize_params[0].type == "network-ssd"
    ])
    error_message = "Проверь число vCPU, долю CPU, память и SSD обеих ВМ."
  }
  assert {
    condition     = contains(local.profile.users, "admin") && contains(local.profile.users, "developer") && contains(local.profile.users, "tester") == (local.release == "v2")
    error_message = "Проверь пользователей."
  }
}

run "access_and_inventory" {
  command = apply
  assert {
    condition = alltrue([
      for key, vm in yandex_compute_instance.node :
      contains(vm.network_interface[0].security_group_ids, yandex_vpc_security_group.nodes.id) &&
      contains(vm.network_interface[0].security_group_ids, yandex_vpc_security_group.web.id) == (key == "worker") &&
      yamldecode(output.inventory).all.hosts[key].ansible_host == vm.network_interface[0].nat_ip_address
    ])
    error_message = "Проверь группы безопасности и адреса Ansible."
  }
  assert {
    condition = length(yandex_vpc_security_group.nodes.ingress) == 2 && anytrue([
      for rule in yandex_vpc_security_group.nodes.ingress :
      rule.predefined_target == "self_security_group"
      ]) && anytrue([
      for rule in yandex_vpc_security_group.nodes.ingress :
      rule.port == 22 && toset(rule.v4_cidr_blocks) == toset([var.client_cidr])
      ]) && length(yandex_vpc_security_group.web.ingress) == 1 && alltrue([
      for rule in yandex_vpc_security_group.web.ingress :
      rule.port == 30080 && toset(rule.v4_cidr_blocks) == toset([var.client_cidr])
    ])
    error_message = "SSH и NodePort должны быть ограничены IP клиента."
  }
}

run "reject_open_network" {
  command = plan
  variables { client_cidr = "0.0.0.0/0" }
  expect_failures = [var.client_cidr]
}
