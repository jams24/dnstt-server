#!/bin/bash
# =============================================================================
# DNSTT Server Automatic Deployment Script with TCP TRR Optimization
# Author: Tunneltweak
# Version: 1.0
# 
# This script automates the deployment of a DNSTT server with:
# - Full DNSTT server installation
# - TCP congestion optimization (BBR)
# - TRR (Trusted Recursive Resolver) optimization
# - UDP buffer optimization
# - Systemd service setup
# - Firewall configuration
# =============================================================================

set -e  # Exit on error

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color

# =============================================================================
# CONFIGURATION - EDIT THESE VALUES BEFORE RUNNING
# =============================================================================
TUNNEL_DOMAIN=""        # e.g., "t.example.com"
SSH_BACKEND_PORT="8080" # Port for SSH to listen on (DNSTT forwards to this)
SSH_TUNNEL_USER=""      # SSH tunnel username (will be created with nologin shell)
SSH_TUNNEL_PASS=""      # SSH tunnel password
GO_VERSION="1.21.5"     # Go version to install
DNSTT_REPO="https://www.bamsoftware.com/git/dnstt.git"
INSTALL_DIR="/root/dnstt"
KEYS_DIR="/root/dnstt/dnstt-server"

# =============================================================================
# HELPER FUNCTIONS
# =============================================================================

print_banner() {
    echo -e "${CYAN}"
    echo "╔══════════════════════════════════════════════════════════════════╗"
    echo "║          DNSTT Server Deployment with TCP TRR Optimization        ║"
    echo "║                     Automated Installation                        ║"
    echo "╚══════════════════════════════════════════════════════════════════╝"
    echo -e "${NC}"
}

log_info() {
    echo -e "${BLUE}[INFO]${NC} $1"
}

log_success() {
    echo -e "${GREEN}[SUCCESS]${NC} $1"
}

log_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $1"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

check_root() {
    if [[ $EUID -ne 0 ]]; then
        log_error "This script must be run as root"
        exit 1
    fi
}

prompt_configuration() {
    echo ""
    echo -e "${YELLOW}═══════════════════════════════════════════════════════════════════${NC}"
    echo -e "${YELLOW}                    CONFIGURATION REQUIRED                         ${NC}"
    echo -e "${YELLOW}═══════════════════════════════════════════════════════════════════${NC}"
    echo ""
    
    if [[ -z "$TUNNEL_DOMAIN" ]]; then
        read -p "Enter your tunnel domain (e.g., t.example.com): " TUNNEL_DOMAIN
        if [[ -z "$TUNNEL_DOMAIN" ]]; then
            log_error "Tunnel domain is required!"
            exit 1
        fi
    fi
    
    # Get SSH tunnel user credentials
    if [[ -z "$SSH_TUNNEL_USER" ]]; then
        read -p "Enter SSH tunnel username (default: tunnel): " SSH_TUNNEL_USER
        SSH_TUNNEL_USER=${SSH_TUNNEL_USER:-tunnel}
    fi
    
    if [[ -z "$SSH_TUNNEL_PASS" ]]; then
        read -sp "Enter SSH tunnel password: " SSH_TUNNEL_PASS
        echo ""
        if [[ -z "$SSH_TUNNEL_PASS" ]]; then
            log_error "SSH tunnel password is required!"
            exit 1
        fi
        read -sp "Confirm SSH tunnel password: " SSH_TUNNEL_PASS_CONFIRM
        echo ""
        if [[ "$SSH_TUNNEL_PASS" != "$SSH_TUNNEL_PASS_CONFIRM" ]]; then
            log_error "Passwords do not match!"
            exit 1
        fi
    fi
    
    echo ""
    log_info "Configuration:"
    echo "  • Tunnel Domain: $TUNNEL_DOMAIN"
    echo "  • SSH Backend Port: $SSH_BACKEND_PORT"
    echo "  • SSH Tunnel User: $SSH_TUNNEL_USER"
    echo "  • Install Directory: $INSTALL_DIR"
    echo ""
    
    read -p "Proceed with installation? (y/n): " confirm
    if [[ "$confirm" != "y" && "$confirm" != "Y" ]]; then
        log_warning "Installation cancelled."
        exit 0
    fi
}

# =============================================================================
# INSTALLATION STEPS
# =============================================================================

update_system() {
    log_info "Updating system packages..."
    apt update -y
    apt upgrade -y
    apt install -y curl wget git build-essential net-tools dnsutils ufw
    log_success "System updated successfully"
}

install_go() {
    log_info "Installing Go ${GO_VERSION}..."
    
    # Check if Go is already installed with correct version
    if command -v go &> /dev/null; then
        INSTALLED_VERSION=$(go version | awk '{print $3}' | sed 's/go//')
        if [[ "$INSTALLED_VERSION" == "$GO_VERSION" ]]; then
            log_success "Go ${GO_VERSION} already installed"
            return
        fi
    fi
    
    cd /tmp
    wget -q "https://go.dev/dl/go${GO_VERSION}.linux-amd64.tar.gz"
    rm -rf /usr/local/go
    tar -C /usr/local -xzf "go${GO_VERSION}.linux-amd64.tar.gz"
    rm "go${GO_VERSION}.linux-amd64.tar.gz"
    
    # Add to PATH
    if ! grep -q "/usr/local/go/bin" ~/.bashrc; then
        echo 'export PATH=$PATH:/usr/local/go/bin' >> ~/.bashrc
    fi
    export PATH=$PATH:/usr/local/go/bin
    
    log_success "Go $(go version | awk '{print $3}') installed"
}

install_dnstt() {
    log_info "Installing DNSTT server..."
    
    # Clone or update repository
    if [[ -d "$INSTALL_DIR" ]]; then
        log_info "DNSTT directory exists, pulling latest..."
        cd "$INSTALL_DIR"
        git pull || true
    else
        git clone "$DNSTT_REPO" "$INSTALL_DIR"
    fi
    
    # Build DNSTT server
    cd "$INSTALL_DIR/dnstt-server"
    go build
    
    log_success "DNSTT server compiled"
}

generate_keys() {
    log_info "Generating cryptographic keys..."
    
    cd "$KEYS_DIR"
    
    if [[ -f "server.key" ]] && [[ -f "server.pub" ]]; then
        log_warning "Keys already exist!"
        read -p "Regenerate keys? This will invalidate existing clients! (y/n): " regen
        if [[ "$regen" != "y" && "$regen" != "Y" ]]; then
            log_info "Keeping existing keys"
            return
        fi
    fi
    
    ./dnstt-server -gen-key -privkey-file server.key -pubkey-file server.pub
    chmod 600 server.key
    chmod 644 server.pub
    
    log_success "Keys generated successfully"
}

# =============================================================================
# TCP & TRR OPTIMIZATION
# =============================================================================

apply_tcp_trr_optimization() {
    log_info "Applying TCP TRR optimizations..."
    
    # Backup original sysctl.conf
    if [[ ! -f /etc/sysctl.conf.backup ]]; then
        cp /etc/sysctl.conf /etc/sysctl.conf.backup
    fi
    
    # Create optimized sysctl configuration
    cat > /etc/sysctl.d/99-dnstt-optimization.conf << 'EOF'
# =============================================================================
# DNSTT TCP & UDP Optimization for TRR (Trusted Recursive Resolver)
# =============================================================================

# --- TCP Congestion Control: BBR ---
# BBR provides better throughput and lower latency than CUBIC
net.core.default_qdisc = fq
net.ipv4.tcp_congestion_control = bbr

# --- TCP Buffer Optimization ---
# Increase TCP buffer sizes for high-throughput
net.core.rmem_default = 262144
net.core.wmem_default = 262144
net.core.rmem_max = 16777216
net.core.wmem_max = 16777216
net.ipv4.tcp_rmem = 4096 262144 16777216
net.ipv4.tcp_wmem = 4096 262144 16777216

# --- UDP Buffer Optimization for DNS ---
# Critical for DNSTT performance
net.core.netdev_max_backlog = 50000
net.core.optmem_max = 40960

# --- Connection Optimization ---
net.ipv4.tcp_fastopen = 3
net.ipv4.tcp_tw_reuse = 1
net.ipv4.tcp_fin_timeout = 15
net.ipv4.tcp_keepalive_time = 300
net.ipv4.tcp_keepalive_intvl = 30
net.ipv4.tcp_keepalive_probes = 5

# --- Memory Optimization ---
net.ipv4.tcp_mem = 786432 1048576 1572864
net.ipv4.tcp_max_syn_backlog = 30000
net.ipv4.tcp_max_tw_buckets = 2000000

# --- DNS/UDP Specific ---
net.ipv4.udp_rmem_min = 8192
net.ipv4.udp_wmem_min = 8192

# --- IPv4 Tuning ---
net.ipv4.ip_local_port_range = 1024 65535
net.ipv4.tcp_slow_start_after_idle = 0
net.ipv4.tcp_mtu_probing = 1

# --- Network Security (while maintaining performance) ---
net.ipv4.tcp_syncookies = 1
net.ipv4.conf.all.rp_filter = 1
net.ipv4.conf.default.rp_filter = 1

# --- IPv6 Optimizations (if using IPv6) ---
net.ipv6.conf.all.disable_ipv6 = 0
net.ipv6.conf.default.disable_ipv6 = 0
EOF

    # Apply settings
    sysctl -p /etc/sysctl.d/99-dnstt-optimization.conf > /dev/null 2>&1
    
    # Enable BBR module
    if ! lsmod | grep -q "tcp_bbr"; then
        modprobe tcp_bbr 2>/dev/null || log_warning "BBR module not available, using default congestion control"
    fi
    
    log_success "TCP TRR optimizations applied"
}

setup_trr_dns() {
    log_info "Setting up TRR (Trusted Recursive Resolver)..."
    
    # Configure DNS resolvers for optimal performance
    cat > /etc/resolv.conf << 'EOF'
# TRR-optimized DNS configuration
# Primary: Cloudflare (fastest, DoH/DoT capable)
nameserver 1.1.1.1
nameserver 1.0.0.1

# Fallback: Google DNS
nameserver 8.8.8.8
nameserver 8.8.4.4

options timeout:2 attempts:2 rotate
EOF
    
    # Prevent NetworkManager from overwriting
    chattr +i /etc/resolv.conf 2>/dev/null || true
    
    log_success "TRR DNS configured"
}

# =============================================================================
# SSH CONFIGURATION
# =============================================================================

create_tunnel_user() {
    log_info "Creating secure tunnel-only SSH user..."
    
    # Check if user already exists
    if id "$SSH_TUNNEL_USER" &>/dev/null; then
        log_warning "User '$SSH_TUNNEL_USER' already exists"
        log_info "Updating user to tunnel-only mode..."
        
        # Change shell to nologin (tunnel-only access)
        usermod -s /usr/sbin/nologin "$SSH_TUNNEL_USER"
    else
        # Create new user with nologin shell (tunnel-only)
        useradd -m -s /usr/sbin/nologin -c "DNSTT Tunnel User" "$SSH_TUNNEL_USER"
        log_success "Created tunnel-only user: $SSH_TUNNEL_USER"
    fi
    
    # Set password
    echo "${SSH_TUNNEL_USER}:${SSH_TUNNEL_PASS}" | chpasswd
    
    log_success "Tunnel user configured with nologin shell (tunnel-only access)"
    log_info "User '$SSH_TUNNEL_USER' can SSH tunnel but CANNOT:"
    echo "    • Get an interactive shell"
    echo "    • Run commands on the server"
    echo "    • Access system files"
}

configure_ssh_backend() {
    log_info "Configuring SSH backend on port ${SSH_BACKEND_PORT}..."
    
    # Create SSH config for DNSTT backend
    mkdir -p /etc/ssh/sshd_config.d
    cat > /etc/ssh/sshd_config.d/dnstt.conf << EOF
# DNSTT Backend SSH Configuration
Port $SSH_BACKEND_PORT
PasswordAuthentication yes
MaxStartups 100:30:200
LoginGraceTime 120
TCPKeepAlive yes
ClientAliveInterval 30
ClientAliveCountMax 5

# Allow tunneling for nologin users
Match User $SSH_TUNNEL_USER
    AllowTcpForwarding yes
    PermitTTY no
    ForceCommand /bin/false
EOF
    
    # Restart SSH to apply
    systemctl restart sshd
    
    log_success "SSH backend configured on port ${SSH_BACKEND_PORT}"
}

# =============================================================================
# SYSTEMD SERVICE
# =============================================================================

create_systemd_service() {
    log_info "Creating DNSTT systemd service..."
    
    cat > /etc/systemd/system/dnstt.service << EOF
[Unit]
Description=DNSTT Server - DNS Tunnel with TRR Optimization
Documentation=https://www.bamsoftware.com/software/dnstt/
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=root
WorkingDirectory=${KEYS_DIR}
ExecStart=${KEYS_DIR}/dnstt-server -udp :53 -privkey-file server.key ${TUNNEL_DOMAIN} 127.0.0.1:${SSH_BACKEND_PORT}
Restart=always
RestartSec=5
LimitNOFILE=65535
StandardOutput=journal
StandardError=journal

# Performance tuning
Nice=-10
IOSchedulingClass=realtime
IOSchedulingPriority=0

# Security hardening (optional)
NoNewPrivileges=yes
ProtectSystem=strict
ReadWritePaths=${KEYS_DIR}

[Install]
WantedBy=multi-user.target
EOF

    systemctl daemon-reload
    systemctl enable dnstt
    
    log_success "DNSTT systemd service created and enabled"
}

# =============================================================================
# FIREWALL CONFIGURATION
# =============================================================================

configure_firewall() {
    log_info "Configuring firewall..."
    
    # Reset UFW to defaults
    ufw --force reset > /dev/null 2>&1
    
    # Set default policies
    ufw default deny incoming
    ufw default allow outgoing
    
    # Allow SSH (both standard and backend port)
    ufw allow 22/tcp comment 'SSH'
    ufw allow ${SSH_BACKEND_PORT}/tcp comment 'DNSTT SSH Backend'
    
    # Allow DNS (critical for DNSTT)
    ufw allow 53/udp comment 'DNS/DNSTT'
    ufw allow 53/tcp comment 'DNS TCP'
    
    # Enable firewall
    echo "y" | ufw enable
    
    log_success "Firewall configured"
}

# =============================================================================
# FINAL SETUP
# =============================================================================

start_services() {
    log_info "Starting DNSTT service..."
    
    systemctl start dnstt
    sleep 2
    
    if systemctl is-active --quiet dnstt; then
        log_success "DNSTT service started successfully"
    else
        log_error "DNSTT service failed to start!"
        journalctl -u dnstt -n 20
        exit 1
    fi
}

display_summary() {
    echo ""
    echo -e "${GREEN}═══════════════════════════════════════════════════════════════════${NC}"
    echo -e "${GREEN}               DNSTT SERVER DEPLOYMENT COMPLETE!                   ${NC}"
    echo -e "${GREEN}═══════════════════════════════════════════════════════════════════${NC}"
    echo ""
    
    SERVER_IP=$(curl -s ifconfig.me 2>/dev/null || hostname -I | awk '{print $1}')
    PUBLIC_KEY=$(cat "${KEYS_DIR}/server.pub" 2>/dev/null || echo "ERROR: Could not read public key")
    
    echo -e "${CYAN}Server Information:${NC}"
    echo "  • Server IP:       ${SERVER_IP}"
    echo "  • Tunnel Domain:   ${TUNNEL_DOMAIN}"
    echo "  • SSH Backend:     127.0.0.1:${SSH_BACKEND_PORT}"
    echo ""
    echo -e "${CYAN}SSH Tunnel Credentials:${NC}"
    echo "  • Username:        ${SSH_TUNNEL_USER}"
    echo "  • Password:        ********** (hidden)"
    echo "  • Shell Access:    DISABLED (tunnel-only)"
    echo ""
    echo -e "${CYAN}Public Key (for clients):${NC}"
    echo "  ${PUBLIC_KEY}"
    echo ""
    echo -e "${CYAN}TCP Optimizations Applied:${NC}"
    echo "  • Congestion Control: $(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null || echo 'N/A')"
    echo "  • Queue Discipline:   $(sysctl -n net.core.default_qdisc 2>/dev/null || echo 'N/A')"
    echo "  • TCP Fast Open:      $(sysctl -n net.ipv4.tcp_fastopen 2>/dev/null || echo 'N/A')"
    echo ""
    echo -e "${CYAN}Service Status:${NC}"
    systemctl status dnstt --no-pager | head -5
    echo ""
    echo -e "${YELLOW}───────────────────────────────────────────────────────────────────${NC}"
    echo -e "${YELLOW}IMPORTANT: Configure DNS records at your registrar:${NC}"
    echo ""
    echo "  A  Record:  ns.yourdomain.com  →  ${SERVER_IP}"
    echo "  NS Record:  ${TUNNEL_DOMAIN}   →  ns.yourdomain.com"
    echo ""
    echo -e "${YELLOW}───────────────────────────────────────────────────────────────────${NC}"
    echo ""
    echo -e "${CYAN}Useful Commands:${NC}"
    echo "  • View logs:        journalctl -u dnstt -f"
    echo "  • Restart service:  systemctl restart dnstt"
    echo "  • Check status:     systemctl status dnstt"
    echo "  • Test DNS:         dig @${SERVER_IP} ${TUNNEL_DOMAIN}"
    echo ""
    
    # Save configuration to file
    cat > "${INSTALL_DIR}/server_info.txt" << EOF
DNSTT Server Configuration
===========================
Server IP:       ${SERVER_IP}
Tunnel Domain:   ${TUNNEL_DOMAIN}
Public Key:      ${PUBLIC_KEY}
SSH Backend:     127.0.0.1:${SSH_BACKEND_PORT}

SSH Tunnel Credentials:
Username:        ${SSH_TUNNEL_USER}
Password:        ${SSH_TUNNEL_PASS}
Shell Access:    DISABLED (tunnel-only)

DNS Records Required:
A  Record:  ns.yourdomain.com  →  ${SERVER_IP}
NS Record:  ${TUNNEL_DOMAIN}   →  ns.yourdomain.com
EOF
    
    log_info "Configuration saved to ${INSTALL_DIR}/server_info.txt"
}

# =============================================================================
# MAIN EXECUTION
# =============================================================================

main() {
    print_banner
    check_root
    prompt_configuration
    
    echo ""
    log_info "Starting DNSTT server deployment..."
    echo ""
    
    # Step 1: System Update
    update_system
    
    # Step 2: Install Go
    install_go
    
    # Step 3: Install DNSTT
    install_dnstt
    
    # Step 4: Generate Keys
    generate_keys
    
    # Step 5: Apply TCP/TRR Optimizations
    apply_tcp_trr_optimization
    
    # Step 6: Configure TRR DNS
    setup_trr_dns
    
    # Step 7: Create Tunnel User
    create_tunnel_user
    
    # Step 8: Configure SSH Backend
    configure_ssh_backend
    
    # Step 8: Create Systemd Service
    create_systemd_service
    
    # Step 9: Configure Firewall
    configure_firewall
    
    # Step 10: Start Services
    start_services
    
    # Display Summary
    display_summary
}

# Run main function
main "$@"
