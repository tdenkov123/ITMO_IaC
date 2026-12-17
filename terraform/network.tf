resource "yandex_vpc_network" "lab" {
  name = local.name
}

resource "yandex_vpc_subnet" "lab" {
  name           = local.name
  network_id     = yandex_vpc_network.lab.id
  zone           = var.zone
  v4_cidr_blocks = ["192.168.77.0/24"]
}

resource "yandex_vpc_subnet" "worker" {
  name           = "${local.name}-worker"
  network_id     = yandex_vpc_network.lab.id
  zone           = var.worker_zone
  v4_cidr_blocks = ["192.168.78.0/24"]
}

resource "yandex_vpc_security_group" "nodes" {
  name       = "${local.name}-nodes"
  network_id = yandex_vpc_network.lab.id

  ingress {
    description       = "Kubernetes and Flannel between the two nodes"
    protocol          = "ANY"
    from_port         = 0
    to_port           = 65535
    predefined_target = "self_security_group"
  }

  ingress {
    description    = "SSH from lab operator"
    protocol       = "TCP"
    port           = 22
    v4_cidr_blocks = [var.client_cidr]
  }

  egress {
    protocol       = "ANY"
    from_port      = 0
    to_port        = 65535
    v4_cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "yandex_vpc_security_group" "web" {
  name       = "${local.name}-web"
  network_id = yandex_vpc_network.lab.id

  ingress {
    description    = "Worker NodePort from lab operator"
    protocol       = "TCP"
    port           = 30080
    v4_cidr_blocks = [var.client_cidr]
  }
}
