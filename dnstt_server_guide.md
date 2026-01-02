# DNSTT Private Server Deployment Guide

## Overview
Deploy your own fast DNSTT server to bypass censorship and improve speed over public servers.

**Time Required:** ~30-45 minutes  
**Cost:** $5-10/month for VPS + $10/year for domain

---

## Prerequisites

### 1. **VPS (Virtual Private Server)**
Recommended providers:
- **DigitalOcean** - $6/month, easy setup, good speed
- **Vultr** - $5/month, multiple locations
- **Linode** - $5/month, reliable
- **Hetzner** - €4.5/month, fast European servers

**Requirements:**
- Ubuntu 20.04/22.04 LTS
- 1GB RAM minimum
- 20GB SSD
- **UDP port 53 open** (critical for DNS)

### 2. **Domain Name**
Buy a domain (~$10/year) from:
- Namecheap
- Cloudflare Registrar  
- Porkbun
- Google Domains

**Example:** `example.com`

### 3. **Tools**
- SSH client (Terminal on Mac, PuTTY on Windows)
- Text editor

---

## Step 1: VPS Setup

### A. Create VPS
1. Sign up for a VPS provider
2. Create a new server:
   - **OS:** Ubuntu 22.04 LTS
   - **Location:** Choose closest to your users
   - **Size:** Basic plan ($5-6/month)
3. Note your server's **IP address** (e.g., `203.0.113.50`)

### B. Connect via SSH
```bash
ssh root@YOUR_SERVER_IP
```

### C. Update System
```bash
apt update && apt upgrade -y
```

---

## Step 2: DNS Configuration

### A. Point Domain to Server
In your domain registrar's DNS settings:

**Create these records:**
```
Type: A
Name: ns
Value: YOUR_SERVER_IP
TTL: 3600

Type: NS
Name: t
Value: ns.example.com
TTL: 3600
```

**Example for `example.com` with IP `203.0.113.50`:**
```
A     ns.example.com  →  203.0.113.50
NS    t.example.com   →  ns.example.com
```

**What this does:**
- `ns.example.com` = Your DNS server's hostname
- `t.example.com` = Your tunnel domain (NS delegation)

### B. Verify DNS Propagation (wait 5-10 minutes)
```bash
dig +short NS t.example.com
# Should return: ns.example.com
```

---

## Step 3: Install Go

```bash
# Download Go 1.21
wget https://go.dev/dl/go1.21.5.linux-amd64.tar.gz

# Extract
rm -rf /usr/local/go
tar -C /usr/local -xzf go1.21.5.linux-amd64.tar.gz

# Add to PATH
echo 'export PATH=$PATH:/usr/local/go/bin' >> ~/.bashrc
source ~/.bashrc

# Verify
go version
```

---

## Step 4: Install DNSTT Server

### A. Download & Compile
```bash
# Clone repository
git clone https://www.bamsoftware.com/git/dnstt.git
cd dnstt/dnstt-server

# Build
go build
```

### B. Generate Keys
```bash
./dnstt-server -gen-key -privkey-file server.key -pubkey-file server.pub

# View public key (you'll need this for the client)
cat server.pub
```

**Save the output** - it looks like:
```
b6cb5fd74ee3c97c3306a604a33dc7b3ad8d6719f86e61e69ee9e1ca2bb60107
```

---

## Step 5: Configure Firewall

```bash
# Allow SSH (don't lock yourself out!)
ufw allow 22/tcp

# Allow DNS (UDP port 53)
ufw allow 53/udp

# Enable firewall
ufw enable
```

---

## Step 6: Run DNSTT Server

### A. Manual Test
```bash
./dnstt-server -udp :53 -privkey-file server.key t.example.com 127.0.0.1:8080
```

**Explanation:**
- `-udp :53` - Listen on UDP port 53
- `-privkey-file server.key` - Your private key
- `t.example.com` - Your tunnel domain
- `127.0.0.1:8080` - Forward traffic to localhost:8080 (SSH will listen here)

### B. Create systemd Service (Auto-start)

**Create service file:**
```bash
nano /etc/systemd/system/dnstt.service
```

**Paste this:**
```ini
[Unit]
Description=DNSTT Server
After=network.target

[Service]
Type=simple
User=root
WorkingDirectory=/root/dnstt/dnstt-server
ExecStart=/root/dnstt/dnstt-server -udp :53 -privkey-file server.key t.example.com 127.0.0.1:8080
Restart=always
RestartSec=10

[Install]
WantedBy=multi-user.target
```

**Enable and start:**
```bash
systemctl daemon-reload
systemctl enable dnstt
systemctl start dnstt
systemctl status dnstt
```

---

## Step 7: Setup SSH Server (Backend)

DNSTT tunnels DNS → localhost:8080, so we need SSH listening there:

### A. Create SSH Config
```bash
nano /etc/ssh/sshd_config.d/tunnel.conf
```

**Add:**
```
Port 8080
PermitRootLogin yes
PasswordAuthentication yes
```

### B. Restart SSH
```bash
systemctl restart sshd
```

### C. Test Local SSH
```bash
ssh -p 8080 root@127.0.0.1
```

---

## Step 8: Configure Tunneltweak Client

### On Your Android App

**Server Settings:**
- **SSH Host:** `YOUR_SERVER_IP` (e.g., `203.0.113.50`)
- **SSH Port:** `22` (or custom port)
- **SSH Username:** `root`
- **SSH Password:** Your server password

**SlowDNS/DNSTT Settings:**
- **Nameserver:** `t.example.com` (your tunnel domain)
- **Public Key:** Paste the key from `server.pub`
- **DNS Resolver:** `8.8.8.8` or `1.1.1.1`

---

## Step 9: Test Connection

### A. From Your Phone
1. Open Tunneltweak
2. Select "SlowDNS" connection type
3. Fill in the settings above
4. Click "Start"

### B. Check Server Logs
```bash
journalctl -u dnstt -f
```

You should see activity when connecting.

---

## Performance Tuning

### A. Optimize DNS Resolver
Use a fast DNS resolver on the server:

```bash
nano /etc/resolv.conf
```

Change to:
```
nameserver 1.1.1.1
nameserver 8.8.8.8
```

### B. Increase UDP Buffer Size
```bash
sysctl -w net.core.rmem_max=2500000
sysctl -w net.core.wmem_max=2500000
```

Make permanent:
```bash
echo "net.core.rmem_max=2500000" >> /etc/sysctl.conf
echo "net.core.wmem_max=2500000" >> /etc/sysctl.conf
```

---

## Security Hardening

### 1. Change SSH Port
```bash
nano /etc/ssh/sshd_config
```
Change `Port 22` to something like `Port 2222`

### 2. Disable Root Login (after creating a user)
```bash
adduser yourname
usermod -aG sudo yourname
```

Then in [/etc/ssh/sshd_config](file:///etc/ssh/sshd_config):
```
PermitRootLogin no
```

### 3. Setup Firewall Rules
```bash
# Only allow your IP to SSH
ufw allow from YOUR_HOME_IP to any port 22

# Allow DNS from anywhere
ufw allow 53/udp
```

---

## Troubleshooting

### DNS Not Working
```bash
# Check if DNSTT is running
systemctl status dnstt

# Check if port 53 is listening
netstat -ulnp | grep :53

# Test DNS resolution
dig @YOUR_SERVER_IP t.example.com
```

### Can't Connect from Client
```bash
# Check logs
journalctl -u dnstt -n 100

# Verify firewall
ufw status

# Test DNS query
nslookup t.example.com YOUR_SERVER_IP
```

### Slow Speed
- Choose a VPS location closer to users
- Increase server resources (CPU/RAM)
- Use a faster DNS resolver
- Check network latency: `ping YOUR_SERVER_IP`

---

## Cost Breakdown

| Item | Cost |
|------|------|
| VPS (DigitalOcean/Vultr) | $5-6/month |
| Domain name | $10-15/year |
| **Total** | **~$7/month** |

---

## Quick Reference

### Server Info Template
```
Server IP: _______________
Domain: _______________
Tunnel Domain: t._______________ 
Public Key: _______________
SSH User: _______________
SSH Pass: _______________
```

### Commands Cheat Sheet
```bash
# Start DNSTT
systemctl start dnstt

# Stop DNSTT
systemctl stop dnstt

# View logs
journalctl -u dnstt -f

# Restart SSH
systemctl restart sshd

# Check DNS
dig @YOUR_SERVER_IP t.example.com
```

---

## Next Steps

1. ✅ Deploy server following this guide
2. ✅ Test connection from Tunneltweak
3. ✅ Share server details with trusted users only
4. 🔒 **Keep your public key private** - treat it like a password
5. 📊 Monitor server usage: `htop` and `iftop`

**Pro Tip:** Set up multiple servers in different locations for redundancy and load balancing!
