#!/bin/bash
set -e
#!/bin/bash
set -e

# 宿主机依赖 - 用 sudo 试试，不行就跳过（编译时可能会报 warning 但不致命）
export DEBIAN_FRONTEND=noninteractive
sudo apt-get update || true
sudo apt-get install -y --no-install-recommends cups libcups2-dev

# ==================== 2 拉第三方源码 ====================
echo ">>> Cloning printing packages..."
git clone --depth=1 https://github.com/master-0123/openwrt-printing-packages package/printing-packages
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
