#########################
#  vpc/nat-instance.tf  #
#########################


data "aws_ami" "amazon_linux_nat_instance" {
  most_recent = true

  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-kernel-*-x86_64"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }

  owners = ["amazon"]
}

module "ec2_nat_instance" {
  count                   = var.nat_type == "instance" ? 1 : 0
  source                  = "git::https://github.com/TechHoldingLLC/terraform-aws-ec2.git?ref=v1.0.3"
  name                    = "${var.name}-nat-instance"
  ami_id                  = var.nat_instance_ami_id == "" ? data.aws_ami.amazon_linux_nat_instance.id : var.nat_instance_ami_id
  instance_type           = var.nat_instance_type
  subnet                  = element(aws_subnet.public_subnet.*.id, 1)
  vpc_id                  = aws_vpc.vpc.id
  eip                     = true
  enable_ipv6             = false
  source_dest_check       = false
  key_name                = var.nat_instance_key_name
  disable_api_termination = false

  # Turns the instance into a NAT. Finds the network card name (ens5 on AL2023) instead of assuming eth0.
  user_data = <<END
#!/bin/bash
set -euo pipefail
# Temporary swap: dnf runs out of memory on t3.nano (0.5 GB).
fallocate -l 512M /swapfile && chmod 600 /swapfile && mkswap /swapfile && swapon /swapfile
dnf install -y iptables-services
swapoff /swapfile && rm -f /swapfile
echo "net.ipv4.ip_forward=1" > /etc/sysctl.d/90-nat.conf
sysctl --system
IFACE=$(ip route show default | awk '{print $5; exit}')
iptables -t nat -A POSTROUTING -o "$IFACE" -j MASQUERADE
iptables -F FORWARD
iptables-save > /etc/sysconfig/iptables
systemctl enable --now iptables
END

  iam_instance_profile = try(var.nat_instance_iam_instance_profile, null)

  security_group_ids = [module.nat_instance_sg.0.id]

  providers = {
    aws = aws
  }
}

module "nat_instance_sg" {
  count  = var.nat_type == "instance" ? 1 : 0
  source = "git::https://github.com/TechHoldingLLC/terraform-aws-security-group.git?ref=v0.0.1"
  name   = "${var.name}-nat-instance"
  vpc_id = aws_vpc.vpc.id
  egress = length(var.nat_instance_sg_egress) > 0 ? var.nat_instance_sg_egress : [
    {
      protocol    = -1
      from_port   = 0
      to_port     = 0
      cidr_blocks = ["0.0.0.0/0"]
    }
  ]
  ingress = length(var.nat_instance_sg_ingress) > 0 ? var.nat_instance_sg_ingress : [
    {
      protocol    = -1
      from_port   = 0
      to_port     = 0
      cidr_blocks = [aws_vpc.vpc.cidr_block]
    }
  ]
  providers = {
    aws = aws
  }
}