locals {
  name_prefix = "${var.project_name}-${var.environment}"
}

# =============================================================================
# Host Compute: Ubuntu 22.04 LTS EC2 (t3.micro, SSM-Managed, Primary Region)
# Provides a real self-managed Linux vertical stack for ForceGuard PQC demos:
#   Ubuntu 22.04 -> OpenSSL 3.0.2 -> OpenSSH (22) -> Nginx (HTTP 80 + TLS 1.2
#   RSA-2048 on 443) -> Node.js legacy API (3006)
# Uses auto-assigned Public IPv4 (no Elastic IP, no NAT GW) so stopping the
# instance ("sleep") drops host & IPv4 compute cost to $0.00/hr.
# =============================================================================
data "aws_ami" "ubuntu_2204" {
  most_recent = true
  owners      = ["099720109477"] # Canonical

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd/ubuntu-jammy-22.04-amd64-server-*"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

resource "aws_instance" "host" {
  ami                         = data.aws_ami.ubuntu_2204.id
  instance_type               = var.instance_type
  subnet_id                   = var.public_subnet_id
  vpc_security_group_ids      = [var.ec2_security_group_id]
  iam_instance_profile        = var.ec2_instance_profile_name
  associate_public_ip_address = true

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
  }

  root_block_device {
    volume_type           = "gp3"
    volume_size           = var.root_volume_size_gb
    encrypted             = true
    delete_on_termination = true
  }

  user_data = <<-EOF
    #!/bin/bash
    set -euxo pipefail
    export DEBIAN_FRONTEND=noninteractive

    hostnamectl set-hostname ${local.name_prefix}-host

    apt-get update -y
    apt-get install -y nginx openssl nodejs

    # Ensure AWS SSM Agent is active for zero-trust ForceGuard remediation
    systemctl enable --now snap.amazon-ssm-agent.amazon-ssm-agent.service || true

    # Generate classical RSA-2048 self-signed TLS certificate for legacy HTTPS Port 443
    mkdir -p /etc/nginx/ssl
    openssl req -x509 -nodes -days 365 -newkey rsa:2048 \
      -keyout /etc/nginx/ssl/gateway.key \
      -out /etc/nginx/ssl/gateway.crt \
      -subj "/C=US/ST=Virginia/L=Ashburn/O=ForceGuardTiny/CN=${local.name_prefix}.internal"

    # Deploy lightweight Node.js legacy backend on Port 3006
    mkdir -p /opt/forceguard-tiny
    cat <<'NODEJS' > /opt/forceguard-tiny/server.js
    const http = require('http');
    const os = require('os');
    const server = http.createServer((req, res) => {
      res.writeHead(200, { 'Content-Type': 'application/json' });
      res.end(JSON.stringify({
        service: 'forceguard-tiny-host',
        hostname: os.hostname(),
        region: '${var.primary_region}',
        secondary_region: '${var.secondary_region}',
        event_bus: '${var.event_bus_name}',
        storage_bucket: '${var.storage_bucket_name}',
        status: 'ok',
        node_version: process.version,
        openssl_version: process.versions.openssl,
        path: req.url
      }));
    });
    server.listen(3006, '0.0.0.0', () => console.log('forceguard-tiny-host listening on 3006'));
    NODEJS

    cat <<'UNIT' > /etc/systemd/system/forceguard-tiny.service
    [Unit]
    Description=ForceGuard Tiny Legacy API Host (Port 3006)
    After=network.target

    [Service]
    ExecStart=/usr/bin/node /opt/forceguard-tiny/server.js
    Restart=always
    User=www-data

    [Install]
    WantedBy=multi-user.target
    UNIT

    systemctl daemon-reload
    systemctl enable --now forceguard-tiny.service

    # Configure legacy Nginx (Port 80 plaintext HTTP + Port 443 classical TLS 1.2 RSA-2048)
    cat <<'NGINX' > /etc/nginx/sites-available/default
    server {
        listen 80 default_server;
        listen [::]:80 default_server;
        server_name ${local.name_prefix}.internal _;

        location / {
            proxy_pass http://127.0.0.1:3006;
            proxy_set_header Host $host;
        }
    }

    server {
        listen 443 ssl default_server;
        listen [::]:443 ssl default_server;
        server_name ${local.name_prefix}.internal _;

        ssl_certificate /etc/nginx/ssl/gateway.crt;
        ssl_certificate_key /etc/nginx/ssl/gateway.key;
        ssl_protocols TLSv1.2;
        ssl_ciphers ECDHE-RSA-AES256-GCM-SHA384:ECDHE-RSA-AES128-GCM-SHA256;
        ssl_prefer_server_ciphers on;

        location / {
            proxy_pass http://127.0.0.1:3006;
            proxy_set_header Host $host;
        }
    }
    NGINX

    nginx -t
    systemctl enable --now nginx
    systemctl reload nginx
  EOF

  tags = {
    Name        = "${local.name_prefix}-host"
    Environment = var.environment
    Role        = "ForceGuardDemoHost"
    SSMManaged  = "true"
  }
}
