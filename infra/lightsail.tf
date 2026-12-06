resource "aws_lightsail_instance" "node" {
  name              = "overprovisioned"
  availability_zone = "${var.region}a"
  blueprint_id      = "ubuntu_24_04"
  bundle_id         = "medium_3_0" # 2 vCPU, 4 GB, 80 GB SSD, IPv4 included: $24/month
  key_pair_name     = aws_lightsail_key_pair.admin.name
  user_data         = file("cloud-init.sh")

  # user_data only runs on first boot, yet changing it would replace the node. Upgrade k3s in place.
  lifecycle {
    ignore_changes = [user_data]
  }
}

# Lightsail names share one namespace per region, so the key and the IP can't reuse the instance's name.
resource "aws_lightsail_key_pair" "admin" {
  name       = "overprovisioned-admin"
  public_key = file(pathexpand(var.ssh_public_key))
}

resource "aws_lightsail_static_ip" "node" {
  name = "overprovisioned-ip"
}

resource "aws_lightsail_static_ip_attachment" "node" {
  static_ip_name = aws_lightsail_static_ip.node.name
  instance_name  = aws_lightsail_instance.node.name
}

# This replaces the instance's whole firewall, so every port that should be open is listed here.
# The Kubernetes API (6443) is deliberately absent: reach it through an SSH tunnel.
resource "aws_lightsail_instance_public_ports" "node" {
  instance_name = aws_lightsail_instance.node.name

  dynamic "port_info" {
    for_each = { ssh = 22, http = 80, https = 443 }
    content {
      protocol  = "tcp"
      from_port = port_info.value
      to_port   = port_info.value

      # Spelled out to match what Lightsail reports back; left implicit, every plan replaces the rules.
      cidrs             = ["0.0.0.0/0"]
      ipv6_cidrs        = ["::/0"]
      cidr_list_aliases = []
    }
  }
}

output "ip" {
  value = aws_lightsail_static_ip.node.ip_address
}
