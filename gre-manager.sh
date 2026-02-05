#!/bin/bash

CONF_FILE="/etc/gre-manager.conf"

load_config() {
    [ -f "$CONF_FILE" ] && source "$CONF_FILE"
}

save_config() {
    cat > "$CONF_FILE" <<EOF
IR_IP="$IR_IP"
FR_IP="$FR_IP"
TUN_IR="$TUN_IR"
TUN_FR="$TUN_FR"
EOF
}

enable_gre() {
    modprobe ip_gre
    grep -q ip_gre /etc/modules || echo ip_gre >> /etc/modules
}

create_tunnel() {
    ip tunnel del gre1 2>/dev/null
    ip tunnel add gre1 mode gre local "$LOCAL_IP" remote "$REMOTE_IP" ttl 255
    ip addr add "$TUN_LOCAL" dev gre1
    ip link set gre1 up
    ip link set gre1 mtu 1400
}

enable_forward() {
    sysctl -w net.ipv4.ip_forward=1
    grep -q net.ipv4.ip_forward /etc/sysctl.conf || \
        echo "net.ipv4.ip_forward=1" >> /etc/sysctl.conf
}

auto_install() {
    echo "🔧 نصب خودکار GRE Manager"

    # اگر مخزن GitHub تغییر کرده، لینک raw خودت را جایگزین کن
    curl -s https://raw.githubusercontent.com/USERNAME/gre-manager/main/gre-manager.sh -o /usr/local/bin/gre-manager.sh
    chmod +x /usr/local/bin/gre-manager.sh
    ln -sf /usr/local/bin/gre-manager.sh /usr/local/bin/GRE

    echo "✅ نصب کامل شد!"
    echo "حالا با تایپ 'GRE' منو باز می‌شود."
}

install_tunnel() {
    echo "📡 نصب تونل GRE"

    read -p "آی‌پی سرور ایران: " IR_IP
    read -p "آی‌پی سرور خارج: " FR_IP

    echo "📌 پیشنهاد IP تونل:"
    echo "ایران: 10.10.10.1/30"
    echo "خارج: 10.10.10.2/30"

    read -p "IP تونل این سرور (CIDR): " TUN_LOCAL
    read -p "IP تونل سمت مقابل (CIDR): " TUN_REMOTE

    read -p "این سرور ایران است یا خارج؟ (ir/fr): " TYPE

    if [[ "$TYPE" == "ir" ]]; then
        LOCAL_IP="$IR_IP"
        REMOTE_IP="$FR_IP"
        TUN_IR="$TUN_LOCAL"
        TUN_FR="$TUN_REMOTE"
    else
        LOCAL_IP="$FR_IP"
        REMOTE_IP="$IR_IP"
        TUN_FR="$TUN_LOCAL"
        TUN_IR="$TUN_REMOTE"
    fi

    enable_gre
    create_tunnel
    enable_forward
    save_config

    echo "✅ تونل با موفقیت ساخته شد"
}

create_local_ip() {
    echo "🌐 ساخت IP لوکال"
    read -p "IP لوکال موردنظر (مثلاً 192.168.50.1/24): " LOCAL_NET
    read -p "IP تونل سمت مقابل (Gateway): " GW

    ip addr add "$LOCAL_NET" dev gre1
    ip route add default via "$GW" 2>/dev/null

    echo "✅ IP لوکال ساخته شد"
}

port_forwarding() {
    echo "🔀 فوروارد پورت برای سرور ایران"

    read -p "IP لوکال مقصد خارج (مثال: 10.10.10.2): " DEST_IP
    read -p "پورت TCP برای فوروارد: " TCP_PORT
    read -p "پورت UDP برای فوروارد: " UDP_PORT

    enable_forward

    # حذف قوانین قبلی مشابه
    iptables -t nat -D PREROUTING -p tcp --dport "$TCP_PORT" -j DNAT --to-destination "$DEST_IP":"$TCP_PORT" 2>/dev/null
    iptables -t nat -D PREROUTING -p udp --dport "$UDP_PORT" -j DNAT --to-destination "$DEST_IP":"$UDP_PORT" 2>/dev/null
    iptables -t nat -D POSTROUTING -j MASQUERADE 2>/dev/null

    # اضافه کردن قوانین جدید
    iptables -t nat -A PREROUTING -p tcp --dport "$TCP_PORT" -j DNAT --to-destination "$DEST_IP":"$TCP_PORT"
    iptables -t nat -A PREROUTING -p udp --dport "$UDP_PORT" -j DNAT --to-destination "$DEST_IP":"$UDP_PORT"
    iptables -t nat -A POSTROUTING -j MASQUERADE

    echo "✅ فوروارد پورت با موفقیت انجام شد"
}

remove_port_forward() {
    echo "❌ حذف فوروارد پورت"

    read -p "IP لوکال مقصد خارج (مثال: 10.10.10.2): " DEST_IP
    read -p "پورت TCP که میخوای حذف کنی: " TCP_PORT
    read -p "پورت UDP که میخوای حذف کنی: " UDP_PORT

    iptables -t nat -D PREROUTING -p tcp --dport "$TCP_PORT" -j DNAT --to-destination "$DEST_IP":"$TCP_PORT" 2>/dev/null
    iptables -t nat -D PREROUTING -p udp --dport "$UDP_PORT" -j DNAT --to-destination "$DEST_IP":"$UDP_PORT" 2>/dev/null
    iptables -t nat -D POSTROUTING -j MASQUERADE 2>/dev/null

    echo "✅ فوروارد پورت حذف شد"
}

remove_local_ip() {
    echo "❌ حذف IP لوکال ساخته شده"
    read -p "IP لوکال که میخوای حذف بشه (مثال: 192.168.50.1/24): " LOCAL_NET
    ip addr del "$LOCAL_NET" dev gre1 2>/dev/null
    echo "✅ IP لوکال حذف شد"
}

remove_all() {
    echo "🧹 حذف همه قوانین و اسکریپت"

    # حذف تونل
    ip tunnel del gre1 2>/dev/null

    # حذف IP لوکال
    ip addr flush dev gre1

    # حذف iptables
    iptables -t nat -F
    iptables -t nat -X

    # حذف sysctl
    sed -i '/net.ipv4.ip_forward/d' /etc/sysctl.conf
    sysctl -w net.ipv4.ip_forward=0

    # حذف modprobe
    sed -i '/ip_gre/d' /etc/modules

    # حذف فایل تنظیمات
    rm -f "$CONF_FILE"

    echo "✅ همه چیز پاک شد"
}

menu() {
    clear
    echo "=============================="
    echo "   GRE Tunnel Manager 🚀"
    echo "=============================="
    echo "1) نصب خودکار (Install + GRE)"
    echo "2) نصب تونل GRE"
    echo "3) ساخت لوکال برای سرور ایران"
    echo "4) ساخت لوکال برای سرور خارج"
    echo "5) فوروارد پورت (فقط ایران)"
    echo "6) حذف فوروارد پورت"
    echo "7) حذف IP لوکال"
    echo "8) حذف همه تنظیمات"
    echo "9) خروج"
    echo "=============================="
    read -p "انتخاب کنید: " CH

    case "$CH" in
        1) auto_install ;;
        2) install_tunnel ;;
        3) create_local_ip ;;
        4) create_local_ip ;;
        5) port_forwarding ;;
        6) remove_port_forward ;;
        7) remove_local_ip ;;
        8) remove_all ;;
        9) exit 0 ;;
        *) echo "❌ انتخاب نامعتبر" ;;
    esac
}

load_config
menu
