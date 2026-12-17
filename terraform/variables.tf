variable "cloud_id" { type = string }
variable "folder_id" { type = string }
variable "zone" {
  type    = string
  default = "ru-central1-a"
}

variable "worker_zone" {
  type        = string
  default     = "ru-central1-d"
  description = "Зона worker с отдельной квотой HDD."
  validation {
    condition     = var.worker_zone != var.zone
    error_message = "Укажи разные зоны для control plane и worker, чтобы использовать отдельные квоты HDD."
  }
}

variable "client_cidr" {
  type = string
  validation {
    condition     = can(cidrnetmask(var.client_cidr)) && endswith(var.client_cidr, "/32") && var.client_cidr != "203.0.113.10/32"
    error_message = "Укажите свой внешний IPv4 с маской /32."
  }
}
variable "prefix" {
  type    = string
  default = "itmo-iac"
  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,23}$", var.prefix))
    error_message = "Используйте 2–24 символа a-z, 0-9 и дефис, начните с буквы."
  }
}

variable "ssh_public_key" {
  type        = string
  default     = null
  description = "В тестах заменяет локальный публичный ключ."
}
