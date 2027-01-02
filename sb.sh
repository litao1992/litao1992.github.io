#!/bin/sh
# Paste hysteria2 link, generate sing-box config, start service.
printf 'Paste hysteria2 link then Enter: '
read LINK
case "$LINK" in
  hysteria2://*|hy2://*) ;;
  *) echo 'Not a hysteria2 link'; exit 1;;
esac
REST=$(echo "$LINK" | sed 's|^[^:]*://||')
AUTH=$(echo "$REST" | cut -d@ -f1)
HOSTPORT=$(echo "$REST" | cut -d@ -f2 | cut -d/ -f1 | cut -d'?' -f1)
SERVER=$(echo "$HOSTPORT" | cut -d: -f1)
PORT=$(echo "$HOSTPORT" | cut -d: -f2)
[ "$PORT" = "$SERVER" ] && PORT=443
QUERY=$(echo "$REST" | sed -n 's|.*?\([^#]*\).*|\1|p')
getq() { echo "$QUERY" | tr '&' '\n' | sed -n "s|^$1=||p" | head -1; }
urldecode() { s=$1; out=""; while case "$s" in *%*) true;; *) false;; esac; do pre=${s%%\%*}; rest=${s#*\%}; hex=$(printf '%.2s' "$rest"); rest=${rest#??}; out="$out$pre$(printf "\\$(printf '%03o' "0x$hex")")"; s=$rest; done; printf '%s%s' "$out" "$s"; }
PASS=$(urldecode "$AUTH")
SNI=$(getq sni); [ -z "$SNI" ] && SNI="$SERVER"
INSECURE=$(getq insecure); [ "$INSECURE" = "1" ] && INS=true || INS=false
OBFS=$(getq obfs)
OBFSPASS=$(urldecode "$(getq obfs-password)")
mkdir -p /etc/sing-box
cat > /etc/sing-box/config.json <<EOF
{
  "log": {"level": "info", "timestamp": true},
  "dns": {
    "servers": [
      {"type": "udp", "tag": "remote", "server": "8.8.8.8", "detour": "proxy"},
      {"type": "udp", "tag": "local", "server": "223.5.5.5"}
    ],
    "rules": [
      {"rule_set": ["geosite-cn"], "server": "local"}
    ],
    "final": "remote",
    "strategy": "ipv4_only"
  },
  "inbounds": [
    {"type": "tun", "tag": "tun-in", "address": ["172.19.0.1/30"], "auto_route": true, "strict_route": true, "stack": "mixed"}
  ],
  "outbounds": [
    {
      "type": "hysteria2", "tag": "proxy",
      "server": "$SERVER", "server_port": $PORT,
      "password": "$PASS",
      "tls": {"enabled": true, "server_name": "$SNI", "insecure": $INS}
EOF
if [ -n "$OBFS" ]; then
cat >> /etc/sing-box/config.json <<EOF
      ,"obfs": {"type": "$OBFS", "password": "$OBFSPASS"}
EOF
fi
cat >> /etc/sing-box/config.json <<'EOF'
    },
    {"type": "direct", "tag": "direct"}
  ],
  "route": {
    "rules": [
      {"action": "sniff"},
      {"protocol": "dns", "action": "hijack-dns"},
      {"ip_is_private": true, "outbound": "direct"},
      {"rule_set": ["geosite-cn", "geoip-cn"], "outbound": "direct"}
    ],
    "rule_set": [
      {"type": "remote", "tag": "geosite-cn", "format": "binary", "url": "https://cdn.jsdelivr.net/gh/SagerNet/sing-geosite@rule-set/geosite-cn.srs", "download_detour": "direct", "update_interval": "1d"},
      {"type": "remote", "tag": "geoip-cn", "format": "binary", "url": "https://cdn.jsdelivr.net/gh/SagerNet/sing-geoip@rule-set/geoip-cn.srs", "download_detour": "direct", "update_interval": "1d"}
    ],
    "final": "proxy",
    "auto_detect_interface": true
  },
  "experimental": {"cache_file": {"enabled": true}}
}
EOF
chmod 600 /etc/sing-box/config.json
sing-box check -c /etc/sing-box/config.json || exit 1
uci set sing-box.main.enabled=1
uci commit sing-box
/etc/init.d/sing-box enable
/etc/init.d/sing-box restart
sleep 3
/etc/init.d/sing-box status
echo DONE
