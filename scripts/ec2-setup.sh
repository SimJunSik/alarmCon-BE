#!/bin/bash
set -euo pipefail

echo "=== EC2 Initial Setup for alarmcon-be ==="

# System updates
sudo dnf update -y

# Install Docker
sudo dnf install -y docker
sudo systemctl enable docker
sudo systemctl start docker
sudo usermod -aG docker ec2-user

# Install Docker Compose plugin
sudo mkdir -p /usr/local/lib/docker/cli-plugins
sudo curl -SL "https://github.com/docker/compose/releases/latest/download/docker-compose-linux-aarch64" \
  -o /usr/local/lib/docker/cli-plugins/docker-compose
sudo chmod +x /usr/local/lib/docker/cli-plugins/docker-compose

# Install Nginx
sudo dnf install -y nginx
sudo systemctl enable nginx

# Install Certbot
sudo dnf install -y certbot python3-certbot-nginx

# Install Git
sudo dnf install -y git

# Create swap (1GB - safety net for t4g.nano 512MB RAM)
sudo dd if=/dev/zero of=/swapfile bs=1M count=1024
sudo chmod 600 /swapfile
sudo mkswap /swapfile
sudo swapon /swapfile
echo '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab

# Create app directory
sudo mkdir -p /opt/alarmcon
sudo chown ec2-user:ec2-user /opt/alarmcon

echo ""
echo "=== Setup complete ==="
echo ""
echo "Next steps:"
echo "  1. Log out and back in (for docker group)"
echo "  2. Clone the repo:  cd /opt/alarmcon && git clone <REPO_URL> app"
echo "  3. Create .env:     cp /opt/alarmcon/app/.env.example /opt/alarmcon/app/.env"
echo "  4. Edit .env:       vi /opt/alarmcon/app/.env"
echo "  5. Start app:       cd /opt/alarmcon/app && docker compose up -d"
echo "  6. Setup Nginx:     sudo cp /opt/alarmcon/app/nginx/alarmcon.conf /etc/nginx/conf.d/"
echo "  7. Start Nginx:     sudo nginx -t && sudo systemctl restart nginx"
echo "  8. Setup SSL:       sudo certbot --nginx -d alarmcon.xyz --non-interactive --agree-tos -m wnslr24@gmail.com"
