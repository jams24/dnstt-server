# DNSTT Server Deployer

Automated deployment script for setting up a **DNSTT (DNS Tunnel)** server with SSH tunneling capabilities. This script configures everything needed to run a DNS-based VPN tunnel server with optimized TCP settings.

## Features

- 🚀 **One-command deployment** - Fully automated server setup
- 🔐 **SSH tunnel server** - Creates dedicated tunnel user
- 📡 **DNSTT integration** - DNS over HTTPS (DoH) tunnel support
- ⚡ **TCP BBR optimization** - Enhanced network performance
- 🔧 **BadVPN UDPGW** - UDP gateway for better connectivity
- 🔥 **Firewall configuration** - Automatic UFW setup

## Requirements

- Ubuntu/Debian-based VPS (tested on Ubuntu 20.04/22.04)
- Root access
- A domain with DNS control (for DNSTT nameserver records)
- Minimum 512MB RAM

## Quick Start

```bash
# Download and run
wget https://raw.githubusercontent.com/jams24/dnstt-server/main/deploy_dnstt_server.sh
chmod +x deploy_dnstt_server.sh
sudo ./deploy_dnstt_server.sh
```

## What It Does

1. **System Update** - Updates packages and installs dependencies
2. **Go Installation** - Installs Go 1.21 for building DNSTT
3. **DNSTT Setup** - Clones and builds dnstt-server
4. **SSH Configuration** - Creates tunnel user with secure settings
5. **BadVPN UDPGW** - Installs UDP gateway on port 7300
6. **TCP BBR** - Enables BBR congestion control for better speeds
7. **Firewall** - Configures UFW with necessary ports open
8. **Systemd Services** - Creates auto-start services for DNSTT and UDPGW

## DNS Configuration

After running the script, configure your DNS records:

| Type | Name | Value |
|------|------|-------|
| NS | t | ns.yourdomain.com |
| A | ns | YOUR_SERVER_IP |

## Output

The script generates:
- DNSTT public key (save this for your client!)
- SSH credentials for the tunnel user
- Systemd service status

## Files Included

- `deploy_dnstt_server.sh` - Main deployment script
- `tcp_bbr_optimize.sh` - Standalone TCP optimization script
- `dnstt_server_guide.md` - Detailed manual setup guide

## Client Configuration

Use these settings in your DNSTT client:

```
DoH Resolver: https://1.1.1.1/dns-query (or any DoH provider)
Nameserver: t.yourdomain.com
Public Key: (from script output)
SSH Host: 127.0.0.1:9502 (via DNSTT tunnel)
```

## Troubleshooting

Check service status:
```bash
systemctl status dnstt-server
systemctl status badvpn-udpgw
```

View logs:
```bash
journalctl -u dnstt-server -f
journalctl -u badvpn-udpgw -f
```

## Security Notes

- Change default SSH credentials immediately after setup
- Consider restricting SSH access to tunnel-only (no shell login)
- Regularly update DNSTT binary to patch vulnerabilities
- Use strong, unique passwords for the tunnel user

## Contributing

Contributions are welcome! Please open an issue or submit a pull request.

## License

MIT License - Feel free to use and modify.

## Acknowledgments

- [DNSTT](https://www.bamsoftware.com/git/dnstt.git) by David Fifield
- [BadVPN](https://github.com/niceeyes/badvpn-udpgw) for UDP gateway
