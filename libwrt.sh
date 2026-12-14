echo ">>> Patching dnsmasq hijack rule..."
DNSMASQ_INIT=$(find . -path "*/dnsmasq/files/dnsmasq.init" -o -path "*/dnsmasq*/dnsmasq.init" 2>/dev/null | head -n1)

if [ -n "$DNSMASQ_INIT" ] && grep -q 'redirect to :\$dns_port' "$DNSMASQ_INIT"; then
    echo ">>> Patching DNSMASQ HIJACK rule in $DNSMASQ_INIT"
    sed -i "/config_get dns_port \"\$cfg\" port 53/a\\	config_get dns_redirect_port \"\$cfg\" dns_redirect_port \"\$dns_port\"" "$DNSMASQ_INIT"
    sed -i 's/redirect to :\$dns_port/redirect to :$dns_redirect_port/' "$DNSMASQ_INIT"
else
    echo ">>> WARNING: dnsmasq.init not found or pattern changed, skipping patch" >&2
fi
