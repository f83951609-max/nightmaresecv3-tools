#!/usr/bin/env bash
# NightmareSec v2.0 - Dark Purple Neon Theme
# All-in-one pentest installer & launcher (UI upgraded)
# Supports: Debian/Ubuntu (and derivatives) + Termux (Android) + WSL
# Features: colorful CLI UI, loading animation, progress status, ping-sweep, port-scan, nikto/wpscan hooks,
#           optional sqlmap install & run, report generation, auto-update stub, installer alias.
# WARNING: Use only on systems you own or have explicit written permission to test.
# AUTHOR: ChatGPT (for user) — Theme: Dark Purple Neon

set -euo pipefail
: ${DEBIAN_FRONTEND:=noninteractive}
SCRIPT_NAME="nightmaresec_v2.sh"
REPORT_FILE="nightmare_report_$(date +%Y%m%d_%H%M%S).txt"

# ---- Colors (Dark Purple / Neon) ----
CSI="\033["
RESET="${CSI}0m"
PURPLE="${CSI}38;5;93m"
NEON="${CSI}38;5;51m"
PINK="${CSI}38;5;205m"
YELLOW="${CSI}38;5;220m"
RED="${CSI}31m"
BOLD="${CSI}1m"

CLEAR(){ clear; }
PAUSE(){ read -rp "${NEON}Press Enter to continue...${RESET}"; }

# ---- Small utilities ----
log(){
  local msg="$1"
  echo -e "[${NEON}*${RESET}] $msg"
}
err(){
  local msg="$1"
  echo -e "${RED}[ERROR]${RESET} $msg" >&2
}

loading_bar(){
  local duration=${1:-2}
  local i
  printf "${PURPLE}%s${RESET}" "["
  for ((i=0;i<20;i++)); do
    printf "#"
    sleep $(awk "BEGIN {print $duration/20}")
  done
  printf "]\n"
}

spinner(){
  local pid=$1
  local delay=0.1
  local spinstr='|/-\\'
  while kill -0 "$pid" 2>/dev/null; do
    for i in $(seq 0 3); do
      printf "\r${PURPLE}%s${RESET}" "${spinstr:i:1}"
      sleep $delay
    done
  done
  printf "\r"
}

# ---- Platform detection ----
detect_platform(){
  if command -v apt >/dev/null 2>&1; then
    PLATFORM="debian"
  elif command -v pkg >/dev/null 2>&1 && [ "$(uname -o 2>/dev/null || true)" = "Android" ]; then
    PLATFORM="termux"
  else
    PLATFORM="unknown"
  fi
}

require_root(){
  if [ "$PLATFORM" = "termux" ]; then
    return 0
  fi
  if [ "$EUID" -ne 0 ]; then
    err "This option requires root. Run with sudo."; exit 1
  fi
}

# ---- Install helpers ----
install_common_debian(){
  apt update -y && apt install -y wget curl git build-essential ca-certificates gnupg lsb-release ruby-full ruby-dev zlib1g-dev liblz4-tool libssl-dev libpq-dev unzip
}
install_common_termux(){
  pkg update -y && pkg upgrade -y && pkg install -y wget curl git ruby make clang proot
}

install_nmap(){
  log "Installing Nmap..."
  if [ "$PLATFORM" = "debian" ]; then apt install -y nmap; else pkg install -y nmap; fi
}
install_wireshark(){
  log "Installing Wireshark (desktop only)..."
  if [ "$PLATFORM" = "debian" ]; then
    apt install -y wireshark || true
    dpkg-reconfigure --frontend noninteractive wireshark-common || true
    usermod -aG wireshark "${SUDO_USER:-$USER}" 2>/dev/null || true
  else
    log "Wireshark not supported on Termux."
  fi
}
install_zap(){
  log "Installing OWASP ZAP (GUI on desktop)..."
  if [ "$PLATFORM" = "debian" ]; then
    if command -v snap >/dev/null 2>&1; then snap install zaproxy --classic || true; fi
  else
    log "ZAP GUI not available on Termux."
  fi
}
install_metasploit(){
  log "Installing Metasploit (may take long)..."
  if [ "$PLATFORM" = "debian" ]; then
    apt install -y metasploit-framework || true
  else
    pkg install -y metasploit || true
  fi
}
install_nikto(){
  log "Installing Nikto..."
  if [ "$PLATFORM" = "debian" ]; then apt install -y nikto || true; else pkg install -y nikto || git clone https://github.com/sullo/nikto.git "$HOME/nikto"; fi
}
install_wpscan(){
  log "Installing WPScan..."
  if [ "$PLATFORM" = "debian" ]; then apt install -y wpscan || gem install wpscan bundler || true; else pkg install -y ruby && gem install wpscan || true; fi
}
install_sqlmap(){
  log "Installing sqlmap..."
  if [ "$PLATFORM" = "debian" ]; then apt install -y sqlmap || git clone --depth 1 https://github.com/sqlmapproject/sqlmap.git "$HOME/sqlmap"; else git clone --depth 1 https://github.com/sqlmapproject/sqlmap.git "$HOME/sqlmap"; fi
}

# ---- Scanners / Actions ----
ping_sweep(){
  local net="$1"
  log "Running ping sweep on $net (this may take a while)..."
  nmap -sn "$net" | tee -a "$REPORT_FILE"
}
port_scan(){
  local tgt="$1"
  log "Running default port scan against $tgt..."
  nmap -sC -sV "$tgt" -oN "scan_$tgt.txt" | tee -a "$REPORT_FILE"
}
nikto_scan(){
  local url="$1"
  log "Running Nikto against $url..."
  nikto -host "$url" | tee -a "$REPORT_FILE"
}
wpscan_scan(){
  local url="$1"
  log "Running WPScan against $url... (may need API token for full results)"
  wpscan --url "$url" --enumerate vp,tt,cb,dbe --no-banner | tee -a "$REPORT_FILE"
}
sqlmap_run(){
  local target_url="$1"
  if command -v sqlmap >/dev/null 2>&1; then
    log "Running sqlmap against $target_url (basic checks)..."
    sqlmap -u "$target_url" --batch --level=1 --risk=1 | tee -a "$REPORT_FILE"
  elif [ -d "$HOME/sqlmap" ]; then
    python3 "$HOME/sqlmap/sqlmap.py" -u "$target_url" --batch --level=1 --risk=1 | tee -a "$REPORT_FILE"
  else
    err "sqlmap not installed. Use installer option to install it."
  fi
}

# ---- Report generation ----
init_report(){
  echo "NightmareSec Report" > "$REPORT_FILE"
  echo "Generated: $(date -u)" >> "$REPORT_FILE"
  echo "Platform: $PLATFORM" >> "$REPORT_FILE"
  echo "----------------------------------------" >> "$REPORT_FILE"
}

# ---- Menu & UI ----
banner(){
  CLEAR
  cat <<'EOF'

\033[38;5;93m      _   _ _       _                 _                       
                                *                                     
                     )     )  (  `                                    
       (   (  (   ( /(  ( /(  )\))(      )  (      (          (       
  (    )\  )\))(  )\()) )\())((_)()\  ( /(  )(    ))\   (    ))\  (   
  )\ )((_)((_))\ ((_)\ (_))/ (_()((_) )(_))(()\  /((_)  )\  /((_) )\  
 _(_/( (_) (()(_)| |(_)| |_  |  \/  |((_)_  ((_)(_))   ((_)(_))  ((_) 
| ' \))| |/ _` | | ' \ |  _| | |\/| |/ _` || '_|/ -_)  (_-</ -_)/ _|  
|_||_| |_|\__, | |_||_| \__| |_|  |_|\__,_||_|  \___|  /__/\___|\__|  
          |___/                                                       
\033[0m
\033[38;5;51m    ~ NIGHTMARESEC_V3 ketik aja anj perintah nya jan manja (freee ga dijual) DEV:the_real_nuib support:DASL
EOF
}

menu(){
  while true; do
    banner
    echo -e "${NEON}Platform detected:${RESET} $PLATFORM"
    echo -e "${PINK}1)${RESET} Install all recommended tools (nmap, nikto, wpscan, sqlmap)"
    echo -e "${PINK}2)${RESET} Install optional tools (Metasploit, ZAP, Wireshark)"
    echo -e "${PINK}3)${RESET} Ping sweep (CIDR)"
    echo -e "${PINK}4)${RESET} Port scan (host/IP)"
    echo -e "${PINK}5)${RESET} Web scans (Nikto / WPScan)"
    echo -e "${PINK}6)${RESET} SQLi quick test (sqlmap)"
    echo -e "${PINK}7)${RESET} Generate report & show path"
    echo -e "${PINK}8)${RESET} Install alias 'nightmare' to /usr/local/bin (requires sudo)"
    echo -e "${PINK}0)${RESET} Exit"
    echo -e "${PINK}9)${RESET} DDOS LAYER7"
    echo -e "${PINK}10)${RESET} doxing"
    echo -e "${PINK}11)${RESET} BTS Tower Scanner (MCC/MNC/LAC/CID)"
    echo -e "${PINK}12)${RESET} CellID → Tower Location Lookup"
    read -rp "${NEON}Choose: ${RESET}" opt
    case "$opt" in
      1)
        require_root
        if [ "$PLATFORM" = "debian" ]; then install_common_debian; else install_common_termux; fi
        install_nmap; install_nikto; install_wpscan; install_sqlmap
        PAUSE
        ;;
      2)
        require_root
        install_metasploit; install_zap; install_wireshark
        PAUSE
        ;;
      3)
        read -rp "CIDR (e.g. 192.168.1.0/24): " cidr
        init_report
        ping_sweep "$cidr"
        PAUSE
        ;;
      4)
        read -rp "Target host/IP: " tgt
        init_report
        port_scan "$tgt"
        PAUSE
        ;;
      5)
        read -rp "Target URL nya taruh sini anj (e.g. https://example.com): " url
        init_report
        nikto_scan "$url"
        wpscan_scan "$url" || true
        PAUSE
        ;;
      6)
        read -rp "Target URL SQLi taruh sini : " sqli_target
        init_report
        sqlmap_run "$sqli_target"
        PAUSE
        ;;
      7)
        echo -e "Report saved to: ${YELLOW}$(pwd)/$REPORT_FILE${RESET}"
        ls -lh "$REPORT_FILE" || true
        PAUSE
        ;;
      8)
        if [ "$EUID" -ne 0 ]; then
          echo -e "${YELLOW}Creating alias requires sudo. You will be asked for your password.${RESET}"
        fi
        sudo bash -c "cat > /usr/local/bin/nightmare <<'SH'\n#!/usr/bin/env bash\nexec bash \"$(pwd)/$SCRIPT_NAME\" \"$@\"\nSH\nchmod +x /usr/local/bin/nightmare || true"
        echo -e "${NEON}Alias '/usr/local/bin/nightmare' created. Run with: nightmare${RESET}"
        PAUSE
        ;;
          11)
        echo -e "${NEON}Scanning BTS tower info...${RESET}"
        if [ "$PLATFORM" = "termux" ]; then
          termux-telephony-cellinfo
        else
          echo -e "${YELLOW}Feature requires external modem / dongle or Android.${RESET}"
          echo -e "On Debian, connect LTE modem and run:"
          echo -e "${PURPLE}sudo grgsm_scanner${RESET}"
        fi
        PAUSE
        ;;

      12)
        read -rp "MCC (e.g. 510 for Indonesia): " mcc
        read -rp "MNC (e.g. 10 for Telkomsel, 01 Indosat, 11 XL): " mnc
        read -rp "LAC/TAC: " lac
        read -rp "CID: " cid
        log "Looking up tower location..."
        if ! command -v cellid >/dev/null 2>&1; then
          echo -e "${YELLOW}Installing cellid lookup tool...${RESET}"
          if [ "$PLATFORM" = "debian" ]; then
            apt install -y cellid-cli || true
          else
            pkg install -y cellid-cli || true
          fi
        fi
        cellid "$mcc" "$mnc" "$lac" "$cid" | tee -a "$REPORT_FILE"
        PAUSE
        ;;

      0)
        echo -e "${NEON}DADA anak anj.${RESET}"
        exit 0
        ;;
      *) echo -e "${RED}Invalid option.${RESET}"; PAUSE ;;
    esac
  done
}

main(){
  detect_platform
  init_report
  menu
}

# Run
main "$@"
