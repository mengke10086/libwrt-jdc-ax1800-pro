#!/bin/bash
set -e

# ==================== 2 拉第三方源码 ====================
#echo ">>> Cloning printing packages..."
# passwall2 官方源
echo 'src-git passwall2_luci https://github.com/Openwrt-Passwall/openwrt-passwall-packages.git;main' >> feeds.conf.default
# passwall2 的依赖包源（xray/sing-box/shadowsocks-rust 等核心）
echo 'src-git passwall2 https://github.com/Openwrt-Passwall/openwrt-passwall2.git;main' >> feeds.conf.default
#git clone --depth=1 https://github.com/master-0123/openwrt-printing-packages package/printing-packages
git clone --depth=1 https://github.com/taksssss/luci-app-zerotier-fw4.git package/luci-app-zerotier-fw4
# ===== 新增：diskman 专用 parted Makefile（这步最关键）=====
       mkdir -p package/parted
       wget https://raw.githubusercontent.com/lisaac/luci-app-diskman/master/Parted.Makefile \
         -O package/parted/Makefile
         echo 'src-git fantastic_packages https://github.com/fantastic-packages/packages.git;master' >> feeds.conf.default
# ==================== 3. Feeds ====================
echo ">>> Updating feeds..."
./scripts/feeds update -a
./scripts/feeds install -a

# ==================== 4. dnsmasq hijack 补丁 ====================
echo ">>> Patching dnsmasq hijack rule..."
DNSMASQ_INIT=$(find . -path "*/dnsmasq/files/dnsmasq.init" -o -path "*/dnsmasq*/dnsmasq.init" 2>/dev/null | head -n1)

if [ -n "$DNSMASQ_INIT" ] && grep -q 'redirect to :\$dns_port' "$DNSMASQ_INIT"; then
    echo ">>> Patching DNSMASQ HIJACK rule in $DNSMASQ_INIT"
    sed -i "/config_get dns_port \"\$cfg\" port 53/a\\	config_get dns_redirect_port \"\$cfg\" dns_redirect_port \"\$dns_port\"" "$DNSMASQ_INIT"
    sed -i 's/redirect to :\$dns_port/redirect to :$dns_redirect_port/' "$DNSMASQ_INIT"
else
    echo ">>> WARNING: dnsmasq.init not found or pattern changed, skipping patch" >&2
fi
# ==================== 默认中文 + 时区 ====================
mkdir -p files/etc/uci-defaults
cat > files/etc/uci-defaults/99-zhcn <<'EOF'
#!/bin/sh
# 设置 LuCI 默认语言为中文
uci set luci.main.lang='zh_cn'
uci commit luci
exit 0
EOF
chmod +x files/etc/uci-defaults/99-zhcn
