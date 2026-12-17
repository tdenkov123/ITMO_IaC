locals {
  ssh_public_key = var.ssh_public_key != null ? var.ssh_public_key : trimspace(file("${path.module}/../.local/id_ed25519.pub"))
  release        = fileexists("${path.module}/../VERSION") ? trimspace(file("${path.module}/../VERSION")) : "v1"
  profile        = jsondecode(file("${path.module}/../versions/${local.release}.json"))
  # Сохраняем имена существующего стенда при смене профиля.
  stack_id = "v1"
  name     = "${var.prefix}-${local.stack_id}"
  nodes = {
    cp = {
      ip     = "192.168.77.10"
      vcpus  = 2
      ram    = 4096
      subnet = yandex_vpc_subnet.lab
    }
    worker = merge(local.profile.worker, {
      ip     = "192.168.78.20"
      subnet = yandex_vpc_subnet.worker
    })
  }
}

data "yandex_compute_image" "ubuntu" {
  folder_id = "standard-images"
  family    = "ubuntu-2404-lts-oslogin"
}

resource "yandex_compute_instance" "node" {
  for_each                  = local.nodes
  name                      = "${local.name}-${each.key}"
  zone                      = each.value.subnet.zone
  platform_id               = "standard-v3"
  allow_stopping_for_update = each.key == "worker"

  resources {
    cores         = each.value.vcpus
    memory        = each.value.ram / 1024
    core_fraction = 50
  }

  boot_disk {
    auto_delete = true
    initialize_params {
      image_id = data.yandex_compute_image.ubuntu.id
      type     = "network-hdd"
      size     = 20
    }
  }

  network_interface {
    subnet_id  = each.value.subnet.id
    ip_address = each.value.ip
    nat        = true
    security_group_ids = concat(
      [yandex_vpc_security_group.nodes.id],
      each.key == "worker" ? [yandex_vpc_security_group.web.id] : []
    )
  }

  metadata = {
    enable-oslogin = "false"
    ssh-keys       = "ubuntu:${local.ssh_public_key}"
  }

  # Обновление семейства Ubuntu не должно пересоздать уже настроенные ноды.
  lifecycle {
    ignore_changes = [boot_disk[0].initialize_params[0].image_id]
  }
}
