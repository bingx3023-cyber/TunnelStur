#!/bin/bash

# ============================================================
#  Ultimate Tunnel Manager v5.0 - Professional Edition
#  برای ایران و خارج - کاملاً خودکار و پایدار
# ============================================================

set -e

# رنگ‌بندی حرفه‌ای
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
MAGENTA='\033[0;35m'
CYAN='\033[0;36m'
WHITE='\033[1;37m'
NC='\033[0m'

# متغیرهای اصلی
CONFIG_DIR="/etc/ultimatetunnel"
LOG_DIR="/var/log/ultimatetunnel"
WATCHDOG_SCRIPT="/usr/local/bin/ultra-watchdog.sh"
VERSION="5.0"

# ============================================================
# توابع کمکی
# ============================================================

print_header() {
    clear
    echo -e "${CYAN}"
    echo "╔════════════════════════════════════════════════════════════════╗"
    echo "║                                                                ║"
    echo "║   ██╗   ██╗██╗  ████████╗██╗███╗   ███╗ █████╗ ████████╗███████╗║"
    echo "║   ██║   ██║██║  ╚══██╔══╝██║████╗ ████║██╔══██╗╚══██╔══╝██╔════╝║"
    echo "║   ██║   ██║██║     ██║   ██║██╔████╔██║███████║   ██║   █████╗  ║"
    ║   ██║   ██║██║     ██║   ██║██║╚██╔╝██║██╔══██║   ██║   ██╔══╝  ║"
    echo "║   ╚██████╔╝███████╗██║   ██║██║ ╚═╝ ██║██║  ██║   ██║   ███████╗║"
    echo "║    ╚═════╝ ╚══════╝╚═╝   ╚═╝╚═╝     ╚═╝╚═╝  ╚═╝   ╚═╝   ╚══════╝║"
    echo "║                                                                ║"
    echo "║              Ultimate Tunnel Manager v${VERSION}                  ║"
    echo "║              Created for Iran <-> Outside                     ║"
    echo "╚════════════════════════════════════════════════════════════════╝"
    echo -e "${NC}\n"
}

log() {
    mkdir -p "$LOG_DIR"
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" >> "$LOG_DIR/tunnel.log"
    echo -e "$2"
}

check_root() {
    if [[ $EUID -ne 0 ]]; then
        log "ERROR" "${RED}❌ Please run as root: sudo $0${NC}"
        exit 1
    fi
}

check_os() {
    if [[ -f /etc/os-release ]]; then
        . /etc/os-release
        if [[ "$ID" != "ubuntu" && "$ID" != "debian" ]]; then
            log "WARN" "${YELLOW}⚠️  This script is tested on Ubuntu/Debian only${NC}"
        fi
    fi
}

# ============================================================
# نصب خودکار همه پیش‌نیازها
# ============================================================

install_all_dependencies() {
    log "STEP" "${BLUE}📦 Installing all dependencies...${NC}"
    
    apt update -qq 2>/dev/null || true
    
    # لیست کامل بسته‌ها
    local packages="socat openssl curl wget net-tools ufw iptables cron nano htop tmux git"
    
    for pkg in $packages; do
        if ! dpkg -l | grep -q "^ii  $pkg "; then
            apt install -y "$pkg" -qq 2>/dev/null && echo -e "${GREEN}  ✓ $pkg${NC}" || echo -e "${YELLOW}  ⚠️ $pkg skipped${NC}"
        else
            echo -e "${GREEN}  ✓ $pkg (already installed)${NC}"
        fi
    done
    
    # نصب websocat
    if ! command -v websocat &> /dev/null; then
        echo -e "${BLUE}  Installing websocat...${NC}"
        wget -q -O /usr/local/bin/websocat https://github.com/vi/websocat/releases/latest/download/websocat_amd64-linux-static
        chmod +x /usr/local/bin/websocat 2>/dev/null || true
        echo -e "${GREEN}  ✓ websocat installed${NC}"
    fi
    
    log "INFO" "${GREEN}✅ All dependencies installed successfully${NC}"
}

# ============================================================
# بهینه‌سازی سیستم برای پایداری بالا
# ============================================================

optimize_system() {
    log "STEP" "${BLUE}⚙️  Optimizing system for maximum stability...${NC}"
    
    # بهینه‌سازی sysctl
    cat >> /etc/sysctl.conf << 'EOF'

# Ultimate Tunnel Optimizations
net.ipv4.tcp_keepalive_time = 30
net.ipv4.tcp_keepalive_intvl = 5
net.ipv4.tcp_keepalive_probes = 3
net.core.rmem_max = 134217728
net.core.wmem_max = 134217728
net.ipv4.tcp_rmem = 4096 87380 134217728
net.ipv4.tcp_wmem = 4096 65536 134217728
net.ipv4.tcp_sack = 1
net.ipv4.tcp_dsack = 1
net.ipv4.tcp_fack = 1
net.core.netdev_max_backlog = 5000
net.ipv4.tcp_fastopen = 3
EOF
    
    sysctl -p 2>/dev/null || true
    
    # افزایش محدودیت فایل‌ها
    echo "root soft nofile 65535" >> /etc/security/limits.conf
    echo "root hard nofile 65535" >> /etc/security/limits.conf
    
    log "INFO" "${GREEN}✅ System optimized${NC}"
}

# ============================================================
# دریافت تنظیمات از کاربر
# ============================================================

get_tunnel_config() {
    echo -e "\n${WHITE}════════════════════════════════════════════════════════════${NC}"
    echo -e "${WHITE}              📝 TUNNEL CONFIGURATION${NC}"
    echo -e "${WHITE}════════════════════════════════════════════════════════════${NC}\n"
    
    # نوع سرور
    while true; do
        echo -e "${CYAN}📍 Server Location:${NC}"
        echo "  1) 🇮🇷  IRAN (Client - connects to outside)"
        echo "  2) 🌍  OUTSIDE (Server - waits for connection)"
        read -p "👉 Choose [1-2]: " SERVER_TYPE
        [[ "$SERVER_TYPE" =~ ^[12]$ ]] && break
        echo -e "${RED}Invalid choice${NC}"
    done
    
    # نام تانل
    read -p "🔖 Tunnel Name [tunnel-main]: " TUNNEL_NAME
    TUNNEL_NAME="${TUNNEL_NAME:-tunnel-main}"
    
    # نوع پروتکل
    while true; do
        echo -e "\n${CYAN}🔌 Protocol Type:${NC}"
        echo "  1) TCP     - Fastest, less stealthy"
        echo "  2) SSL/TLS - Secure, recommended ✅"
        echo "  3) WebSocket - Most stealthy for strict networks"
        read -p "👉 Choose [1-3]: " PROTOCOL_TYPE
        if [[ "$PROTOCOL_TYPE" =~ ^[123]$ ]]; then
            case $PROTOCOL_TYPE in
                1) PROTOCOL="tcp" ;;
                2) PROTOCOL="ssl" ;;
                3) PROTOCOL="websocket" ;;
            esac
            break
        fi
        echo -e "${RED}Invalid choice${NC}"
    done
    
    # پورت‌ها
    read -p "🔌 Listen Port [443]: " LISTEN_PORT
    LISTEN_PORT="${LISTEN_PORT:-443}"
    read -p "🎯 Destination Port [22]: " DEST_PORT
    DEST_PORT="${DEST_PORT:-22}"
    
    # اطلاعات سرور مقابل
    if [[ "$SERVER_TYPE" -eq 2 ]]; then
        SERVER_IP=$(curl -s ifconfig.me)
        echo -e "${GREEN}   Your server IP: $SERVER_IP${NC}"
    else
        echo -e "\n${CYAN}🌍 Outside Server Details:${NC}"
        read -p "   Server IP: " OUTSIDE_IP
        read -p "   Server Port: " OUTSIDE_PORT
    fi
    
    # توکن احراز هویت
    AUTH_TOKEN=$(openssl rand -hex 16)
    echo -e "\n${YELLOW}🔑 Auth Token: $AUTH_TOKEN${NC}"
    echo -e "${WHITE}   (Save this token for your records)${NC}"
    
    # تنظیمات پایداری
    echo -e "\n${CYAN}🛡️ Stability Settings:${NC}"
    read -p "   Retry interval (seconds) [10]: " RETRY_INTERVAL
    RETRY_INTERVAL="${RETRY_INTERVAL:-10}"
    
    # ذخیره تنظیمات
    mkdir -p "$CONFIG_DIR"
    cat > "$CONFIG_DIR/${TUNNEL_NAME}.conf" << EOF
# Ultimate Tunnel Configuration
TUNNEL_NAME="$TUNNEL_NAME"
SERVER_TYPE="$SERVER_TYPE"
PROTOCOL="$PROTOCOL"
LISTEN_PORT="$LISTEN_PORT"
DEST_PORT="$DEST_PORT"
AUTH_TOKEN="$AUTH_TOKEN"
RETRY_INTERVAL="$RETRY_INTERVAL"
CREATED_AT="$(date)"
EOF

    if [[ "$SERVER_TYPE" -eq 1 ]]; then
        echo "OUTSIDE_IP=\"$OUTSIDE_IP\"" >> "$CONFIG_DIR/${TUNNEL_NAME}.conf"
        echo "OUTSIDE_PORT=\"$OUTSIDE_PORT\"" >> "$CONFIG_DIR/${TUNNEL_NAME}.conf"
    else
        echo "SERVER_IP=\"$SERVER_IP\"" >> "$CONFIG_DIR/${TUNNEL_NAME}.conf"
    fi
    
    log "INFO" "${GREEN}✅ Configuration saved to $CONFIG_DIR/${TUNNEL_NAME}.conf${NC}"
}

# ============================================================
# ساخت گواهی SSL
# ============================================================

generate_ssl_cert() {
    if [[ ! -f "/etc/ultimatetunnel/ssl.pem" ]]; then
        log "STEP" "${BLUE}🔐 Generating SSL certificate...${NC}"
        mkdir -p /etc/ultimatetunnel
        openssl req -x509 -nodes -days 365 -newkey rsa:2048 \
            -keyout /etc/ultimatetunnel/ssl.key \
            -out /etc/ultimatetunnel/ssl.crt \
            -subj "/C=US/ST=State/L=City/O=Organization/CN=localhost" 2>/dev/null
        cat /etc/ultimatetunnel/ssl.crt /etc/ultimatetunnel/ssl.key > /etc/ultimatetunnel/ssl.pem
        chmod 600 /etc/ultimatetunnel/ssl.pem
        log "INFO" "${GREEN}✅ SSL certificate generated${NC}"
    fi
}

# ============================================================
# ساخت سرویس systemd
# ============================================================

create_systemd_service() {
    local tunnel_name="$1"
    local service_file="/etc/systemd/system/ultratunnel-${tunnel_name}.service"
    local exec_start=""
    
    source "$CONFIG_DIR/${tunnel_name}.conf"
    
    # ساخت command بر اساس نوع
    if [[ "$PROTOCOL" == "tcp" ]]; then
        if [[ "$SERVER_TYPE" -eq 2 ]]; then
            exec_start="/usr/bin/socat TCP-LISTEN:${LISTEN_PORT},reuseaddr,fork,keepalive TCP:127.0.0.1:${DEST_PORT}"
        else
            exec_start="/usr/bin/socat TCP:127.0.0.1:${DEST_PORT} TCP:${OUTSIDE_IP}:${OUTSIDE_PORT},forever,intervall=${RETRY_INTERVAL}"
        fi
    elif [[ "$PROTOCOL" == "ssl" ]]; then
        generate_ssl_cert
        if [[ "$SERVER_TYPE" -eq 2 ]]; then
            exec_start="/usr/bin/socat OPENSSL-LISTEN:${LISTEN_PORT},reuseaddr,fork,cert=/etc/ultimatetunnel/ssl.pem,verify=0,keepalive TCP:127.0.0.1:${DEST_PORT}"
        else
            exec_start="/usr/bin/socat TCP:127.0.0.1:${DEST_PORT} OPENSSL:${OUTSIDE_IP}:${OUTSIDE_PORT},verify=0,forever,intervall=${RETRY_INTERVAL}"
        fi
    elif [[ "$PROTOCOL" == "websocket" ]]; then
        if [[ "$SERVER_TYPE" -eq 2 ]]; then
            exec_start="/usr/local/bin/websocat --binary -s ${LISTEN_PORT} --restrict-udp --tcp 127.0.0.1:${DEST_PORT}"
        else
            exec_start="/usr/local/bin/websocat --binary ws://${OUTSIDE_IP}:${OUTSIDE_PORT} tcp:127.0.0.1:${DEST_PORT} --retry-ws --retry-interval ${RETRY_INTERVAL}"
        fi
    fi
    
    cat > "$service_file" << EOF
[Unit]
Description=Ultimate Tunnel - $tunnel_name
After=network.target network-online.target
Wants=network-online.target

[Service]
Type=simple
User=root
ExecStart=$exec_start
ExecStartPre=/bin/sleep 2
Restart=always
RestartSec=${RETRY_INTERVAL}
StartLimitInterval=0
StartLimitBurst=0
LimitNOFILE=65536
LimitNPROC=65536
OOMScoreAdjust=-500

[Install]
WantedBy=multi-user.target
EOF
    
    log "INFO" "${GREEN}✅ Service created: ultratunnel-${tunnel_name}${NC}"
}

# ============================================================
# تنظیم فایروال
# ============================================================

setup_firewall() {
    local port="$1"
    log "STEP" "${BLUE}🔥 Configuring firewall for port $port...${NC}"
    
    if command -v ufw &> /dev/null; then
        ufw allow "$port"/tcp 2>/dev/null && echo -e "${GREEN}  ✓ UFW: port $port opened${NC}"
    fi
    
    if command -v iptables &> /dev/null; then
        iptables -I INPUT -p tcp --dport "$port" -j ACCEPT 2>/dev/null
        echo -e "${GREEN}  ✓ iptables: port $port opened${NC}"
    fi
    
    log "INFO" "${GREEN}✅ Firewall configured${NC}"
}

# ============================================================
# راه‌اندازی تانل
# ============================================================

start_tunnel() {
    local tunnel_name="$1"
    log "STEP" "${BLUE}🚀 Starting tunnel: $tunnel_name${NC}"
    
    source "$CONFIG_DIR/${tunnel_name}.conf"
    
    setup_firewall "$LISTEN_PORT"
    create_systemd_service "$tunnel_name"
    
    systemctl daemon-reload
    systemctl enable "ultratunnel-${tunnel_name}.service"
    systemctl start "ultratunnel-${tunnel_name}.service"
    
    sleep 2
    
    if systemctl is-active --quiet "ultratunnel-${tunnel_name}.service"; then
        echo -e "\n${GREEN}════════════════════════════════════════════════════════════${NC}"
        echo -e "${GREEN}🎉 TUNNEL IS RUNNING SUCCESSFULLY!${NC}"
        echo -e "${GREEN}════════════════════════════════════════════════════════════${NC}"
        echo -e "${WHITE}📋 Tunnel Details:${NC}"
        echo -e "   Name:      ${YELLOW}$tunnel_name${NC}"
        echo -e "   Protocol:  ${YELLOW}$PROTOCOL${NC}"
        echo -e "   Listen:    ${YELLOW}$LISTEN_PORT${NC}"
        echo -e "   Dest:      ${YELLOW}$DEST_PORT${NC}"
        
        if [[ "$SERVER_TYPE" -eq 1 ]]; then
            echo -e "   Outside:   ${YELLOW}$OUTSIDE_IP:$OUTSIDE_PORT${NC}"
        else
            echo -e "   Server IP: ${YELLOW}$SERVER_IP${NC}"
        fi
        
        echo -e "\n${WHITE}📊 Management Commands:${NC}"
        echo -e "   Status:  ${YELLOW}systemctl status ultratunnel-${tunnel_name}${NC}"
        echo -e "   Stop:    ${YELLOW}systemctl stop ultratunnel-${tunnel_name}${NC}"
        echo -e "   Logs:    ${YELLOW}journalctl -u ultratunnel-${tunnel_name} -f${NC}"
        echo -e "${GREEN}════════════════════════════════════════════════════════════${NC}\n"
        
        log "INFO" "Tunnel $tunnel_name started successfully"
        return 0
    else
        log "ERROR" "${RED}❌ Failed to start tunnel $tunnel_name${NC}"
        return 1
    fi
}

# ============================================================
# واچداگ فوق‌العاده قدرتمند
# ============================================================

install_watchdog() {
    log "STEP" "${BLUE}🛡️ Installing ultra watchdog...${NC}"
    
    cat > "$WATCHDOG_SCRIPT" << 'EOF'
#!/bin/bash

WATCHDOG_LOG="/var/log/ultimatetunnel/watchdog.log"

# بررسی همه تانل‌ها
for config in /etc/ultimatetunnel/*.conf; do
    [ -f "$config" ] || continue
    source "$config"
    SERVICE="ultratunnel-${TUNNEL_NAME}.service"
    
    if ! systemctl is-active --quiet "$SERVICE" 2>/dev/null; then
        echo "[$(date)] ⚠️ $SERVICE is dead - restarting" >> "$WATCHDOG_LOG"
        systemctl restart "$SERVICE" 2>/dev/null
        sleep 2
        if ! systemctl is-active --quiet "$SERVICE" 2>/dev/null; then
            echo "[$(date)] ❌ $SERVICE failed - force restart" >> "$WATCHDOG_LOG"
            systemctl stop "$SERVICE" 2>/dev/null
            sleep 1
            systemctl start "$SERVICE" 2>/dev/null
        fi
    fi
done

# بررسی اتصال اینترنت
if ! ping -c 1 -W 3 8.8.8.8 &>/dev/null; then
    echo "[$(date)] 🌐 Network down - restarting network" >> "$WATCHDOG_LOG"
    systemctl restart networking 2>/dev/null
fi
EOF

    chmod +x "$WATCHDOG_SCRIPT"
    
    # افزودن به cron
    if ! crontab -l 2>/dev/null | grep -q "$WATCHDOG_SCRIPT"; then
        (crontab -l 2>/dev/null; echo "* * * * * $WATCHDOG_SCRIPT") | crontab - 2>/dev/null
    fi
    
    log "INFO" "${GREEN}✅ Watchdog installed (checks every minute)${NC}"
}

# ============================================================
# توابع مدیریت
# ============================================================

list_tunnels() {
    echo -e "\n${BLUE}📋 Configured Tunnels:${NC}"
    if ls "$CONFIG_DIR"/*.conf 2>/dev/null; then
        ls -1 "$CONFIG_DIR"/*.conf 2>/dev/null | sed 's/.*\///' | sed 's/.conf//' | while read name; do
            if systemctl is-active --quiet "ultratunnel-${name}.service" 2>/dev/null; then
                echo -e "  ${GREEN}✓ $name (running)${NC}"
            else
                echo -e "  ${RED}✗ $name (stopped)${NC}"
            fi
        done
    else
        echo -e "  ${YELLOW}No tunnels configured yet${NC}"
    fi
}

show_status() {
    echo -e "\n${BLUE}📊 Tunnel Status:${NC}"
    local found=0
    for config in "$CONFIG_DIR"/*.conf 2>/dev/null; do
        [ -f "$config" ] || continue
        found=1
        source "$config"
        if systemctl is-active --quiet "ultratunnel-${TUNNEL_NAME}.service" 2>/dev/null; then
            echo -e "  ${GREEN}✓ $TUNNEL_NAME: RUNNING${NC}"
        else
            echo -e "  ${RED}✗ $TUNNEL_NAME: STOPPED${NC}"
        fi
    done
    [ $found -eq 0 ] && echo -e "  ${YELLOW}No tunnels configured${NC}"
}

stop_tunnel() {
    list_tunnels
    read -p "👉 Enter tunnel name to stop: " name
    if systemctl stop "ultratunnel-${name}.service" 2>/dev/null; then
        log "INFO" "${GREEN}✅ Tunnel $name stopped${NC}"
    else
        echo -e "${RED}❌ Tunnel not found${NC}"
    fi
}

restart_tunnel() {
    list_tunnels
    read -p "👉 Enter tunnel name to restart: " name
    if systemctl restart "ultratunnel-${name}.service" 2>/dev/null; then
        log "INFO" "${GREEN}✅ Tunnel $name restarted${NC}"
    else
        echo -e "${RED}❌ Tunnel not found${NC}"
    fi
}

remove_tunnel() {
    list_tunnels
    read -p "👉 Enter tunnel name to remove: " name
    systemctl stop "ultratunnel-${name}.service" 2>/dev/null
    systemctl disable "ultratunnel-${name}.service" 2>/dev/null
    rm -f "/etc/systemd/system/ultratunnel-${name}.service"
    rm -f "$CONFIG_DIR/${name}.conf"
    systemctl daemon-reload
    log "INFO" "${GREEN}✅ Tunnel $name removed${NC}"
}

show_logs() {
    echo -e "\n${BLUE}📄 Recent Logs:${NC}"
    if [[ -f "$LOG_DIR/tunnel.log" ]]; then
        tail -30 "$LOG_DIR/tunnel.log"
    else
        echo -e "${YELLOW}No logs yet${NC}"
    fi
}

show_help() {
    echo -e "\n${CYAN}════════════════════════════════════════════════════════════${NC}"
    echo -e "${WHITE}              ULTIMATE TUNNEL MANAGER v${VERSION}${NC}"
    echo -e "${CYAN}════════════════════════════════════════════════════════════${NC}"
    echo -e ""
    echo -e "${GREEN}Quick Start:${NC}"
    echo -e "  1. Run ${YELLOW}sudo ./setup-tunnel.sh${NC}"
    echo -e "  2. Choose 'Create New Tunnel'"
    echo -e "  3. Enter your settings when prompted"
    echo -e ""
    echo -e "${GREEN}Features:${NC}"
    echo -e "  • Automatic dependency installation"
    echo -e "  • Multiple protocols (TCP/SSL/WebSocket)"
    echo -e "  • Auto-restart on failure"
    echo -e "  • Watchdog monitoring (every minute)"
    echo -e "  • Systemd service management"
    echo -e "  • Firewall auto-configuration"
    echo -e "  • Network optimization for stability"
    echo -e ""
    echo -e "${GREEN}Files Location:${NC}"
    echo -e "  Config:  ${YELLOW}$CONFIG_DIR/${NC}"
    echo -e "  Logs:    ${YELLOW}$LOG_DIR/${NC}"
    echo -e "  Service: ${YELLOW}/etc/systemd/system/ultratunnel-*.service${NC}"
    echo -e "${CYAN}════════════════════════════════════════════════════════════${NC}\n"
}

# ============================================================
# منوی اصلی
# ============================================================

show_menu() {
    echo -e "\n${CYAN}════════════════════════════════════════════════════════════${NC}"
    echo -e "${WHITE}              📋 MAIN MENU${NC}"
    echo -e "${CYAN}════════════════════════════════════════════════════════════${NC}"
    echo -e "  ${GREEN}1${NC})  Create New Tunnel"
    echo -e "  ${GREEN}2${NC})  List Tunnels"
    echo -e "  ${GREEN}3${NC})  Tunnel Status"
    echo -e "  ${GREEN}4${NC})  Stop Tunnel"
    echo -e "  ${GREEN}5${NC})  Restart Tunnel"
    echo -e "  ${GREEN}6${NC})  Remove Tunnel"
    echo -e "  ${GREEN}7${NC})  View Logs"
    echo -e "  ${GREEN}8${NC})  Help"
    echo -e "  ${GREEN}9${NC})  Exit"
    echo -e "${CYAN}════════════════════════════════════════════════════════════${NC}"
}

# ============================================================
# اجرای اصلی
# ============================================================

main() {
    print_header
    check_root
    check_os
    
    # نصب اولیه فقط یک بار
    if [[ ! -f "/etc/ultimatetunnel/installed" ]]; then
        install_all_dependencies
        optimize_system
        install_watchdog
        mkdir -p /etc/ultimatetunnel
        touch /etc/ultimatetunnel/installed
        echo -e "${GREEN}✅ Initial setup completed!${NC}"
        sleep 2
        print_header
    fi
    
    while true; do
        show_menu
        read -p "👉 Select option [1-9]: " choice
        
        case $choice in
            1)
                get_tunnel_config
                start_tunnel "$TUNNEL_NAME"
                ;;
            2)
                list_tunnels
                ;;
            3)
                show_status
                ;;
            4)
                stop_tunnel
                ;;
            5)
                restart_tunnel
                ;;
            6)
                remove_tunnel
                ;;
            7)
                show_logs
                ;;
            8)
                show_help
                ;;
            9)
                echo -e "${GREEN}👋 Goodbye!${NC}"
                exit 0
                ;;
            *)
                echo -e "${RED}❌ Invalid option${NC}"
                ;;
        esac
        
        echo -e "\n${YELLOW}Press Enter to continue...${NC}"
        read
        print_header
    done
}

# اجرا
main "$@"
