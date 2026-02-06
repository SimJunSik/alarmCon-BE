#!/bin/bash
set -euo pipefail
exec > >(tee /var/log/user-data.log) 2>&1

echo "=== EC2 User Data Setup Started ==="

# System updates
dnf update -y

# Install Docker
dnf install -y docker
systemctl enable docker
systemctl start docker
usermod -aG docker ec2-user

# Install Docker Compose plugin
mkdir -p /usr/local/lib/docker/cli-plugins
curl -SL "https://github.com/docker/compose/releases/latest/download/docker-compose-linux-aarch64" \
  -o /usr/local/lib/docker/cli-plugins/docker-compose
chmod +x /usr/local/lib/docker/cli-plugins/docker-compose

# Install Nginx
dnf install -y nginx
systemctl enable nginx

# Install Certbot
dnf install -y certbot python3-certbot-nginx

# Install Git
dnf install -y git

# Create swap (1GB)
dd if=/dev/zero of=/swapfile bs=1M count=1024
chmod 600 /swapfile
mkswap /swapfile
swapon /swapfile
echo '/swapfile none swap sw 0 0' >> /etc/fstab

# Create app directory
mkdir -p /opt/alarmcon
chown ec2-user:ec2-user /opt/alarmcon

# Clone repository
cd /opt/alarmcon
sudo -u ec2-user git clone https://github.com/SimJunSik/alarmCon-BE.git app

# Create .env file template (OPENAI_API_KEY must be set manually or via SSM)
cat > /opt/alarmcon/app/.env << 'ENVEOF'
APP_NAME=alarmcon-be
ENV=production
LOG_LEVEL=INFO
OPENAI_API_KEY=__REPLACE_WITH_API_KEY__
OPENAI_BASE_URL=https://api.openai.com/v1
OPENAI_MODEL=gpt-5-mini
REQUEST_TIMEOUT_SECONDS=300
CORS_ALLOW_ORIGINS=["https://alarmcon.xyz"]
ENVEOF
chown ec2-user:ec2-user /opt/alarmcon/app/.env

# Build and start Docker container
cd /opt/alarmcon/app
sudo -u ec2-user docker compose build
sudo -u ec2-user docker compose up -d

# Setup Nginx
cp /opt/alarmcon/app/nginx/alarmcon.conf /etc/nginx/conf.d/
nginx -t
systemctl restart nginx

echo "=== EC2 User Data Setup Completed ==="
echo "SSL setup will be done manually after DNS propagation"
