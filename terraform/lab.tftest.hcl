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
    condition = (
      yandex_vpc_network.lab.name == "${var.prefix}-v1" &&
      yandex_vpc_subnet.lab.name == "${var.prefix}-v1" &&
      yandex_vpc_subnet.worker.name == "${var.prefix}-v1-worker" &&
      yandex_vpc_security_group.nodes.name == "${var.prefix}-v1-nodes" &&
      yandex_vpc_security_group.web.name == "${var.prefix}-v1-web" &&
      alltrue([for key, vm in yandex_compute_instance.node :
        vm.name == "${var.prefix}-v1-${key}" && vm.allow_stopping_for_update == (key == "worker")
      ])
    )
    error_message = "При смене профиля имена ресурсов должны сохраниться. Остановка разрешена только для worker."
  }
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
      vm.boot_disk[0].initialize_params[0].type == "network-hdd"
    ])
    error_message = "Проверь число vCPU, долю CPU, память и HDD обеих ВМ."
  }
  assert {
    condition = (
      yandex_compute_instance.node["cp"].zone == var.zone &&
      yandex_compute_instance.node["worker"].zone == var.worker_zone &&
      var.zone != var.worker_zone &&
      yandex_compute_instance.node["cp"].network_interface[0].ip_address == cidrhost(one(yandex_vpc_subnet.lab.v4_cidr_blocks), 10) &&
      yandex_compute_instance.node["worker"].network_interface[0].ip_address == cidrhost(one(yandex_vpc_subnet.worker.v4_cidr_blocks), 20)
    )
    error_message = "ВМ должны находиться в разных зонах со своими подсетями."
  }
  assert {
    condition     = contains(local.profile.users, "admin") && contains(local.profile.users, "developer") && contains(local.profile.users, "tester") == (local.release == "v2")
    error_message = "Проверь пользователей."
  }
}

run "access_and_inventory" {
  command = apply
  assert {
    condition = (
      yandex_vpc_subnet.lab.network_id == yandex_vpc_network.lab.id &&
      yandex_vpc_subnet.worker.network_id == yandex_vpc_network.lab.id &&
      yandex_compute_instance.node["cp"].network_interface[0].subnet_id == yandex_vpc_subnet.lab.id &&
      yandex_compute_instance.node["worker"].network_interface[0].subnet_id == yandex_vpc_subnet.worker.id &&
      yamldecode(output.inventory).all.hosts.worker.private_ip == "192.168.78.20"
    )
    error_message = "Проверь привязку подсетей к сети, интерфейсы ВМ и адрес worker в Ansible."
  }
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

run "reject_same_zone" {
  command = plan
  variables {
    zone        = "ru-central1-a"
    worker_zone = "ru-central1-a"
  }
  expect_failures = [var.worker_zone]
}
