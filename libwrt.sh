#!/bin/bash
set -e

# ==================== 1. 宿主机依赖 ====================
echo ">>> Installing host dependencies..."
apt-get update
apt-get install -y cups libcups2-dev

# ==================== 2. Feeds ====================
echo ">>> Updating feeds..."
./scripts/feeds update -a
./scripts/feeds install -a

# ==================== 3. 拉第三方源码 ====================
echo ">>> Cloning printing packages..."
git clone --depth=1 https://github.com/master-0123/openwrt-printing-packages package/printing-packages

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

# ==================== 5. 128G overlay 扩容 ====================
echo ">>> Setting up overlay fstab..."
mkdir -p files/etc/config
cat > files/etc/config/fstab <<'EOF'
config global
	option anon_mount '1'
	option run_fsck '0'

config mount
	option target '/overlay'
	option device '/dev/mmcblk0p27'
	option fstype 'ext4'
	option options 'rw,noatime'
	option enabled '1'
	option enabled_fsck '0'
EOF

# ==================== 6. 定时关无线 + 定时重启 ====================
echo ">>> Setting up cron jobs..."
mkdir -p files/etc/crontabs
cat > files/etc/crontabs/root <<'EOF'
# 每天 01:00 关闭 Wi-Fi
0 1 * * * /sbin/wifi down
# 每天 06:00 开启 Wi-Fi
0 6 * * * /sbin/wifi up
# 每周日 04:00 重启
0 4 * * 0 /sbin/reboot
EOF
chmod 0644 files/etc/crontabs/root

# ==================== 7. Python 网页打印服务 ====================
echo ">>> Setting up Python web print..."
mkdir -p files/root/web-print/templates

cat > files/root/web-print/app.py <<'PYEOF'
#!/usr/bin/env python3
import os
import cups
from flask import Flask, render_template, request, redirect, url_for, flash

app = Flask(__name__)
app.secret_key = 'libwrt-print-2026'

UPLOAD_DIR = '/tmp/uploads'
os.makedirs(UPLOAD_DIR, exist_ok=True)

@app.route('/')
def index():
    conn = cups.Connection()
    printers = conn.getPrinters()
    jobs = conn.getJobs()
    return render_template('index.html', printers=printers, jobs=jobs)

@app.route('/upload', methods=['POST'])
def upload():
    if 'file' not in request.files:
        flash('没有选择文件')
        return redirect(url_for('index'))
    file = request.files['file']
    printer = request.form.get('printer', '')
    copies = int(request.form.get('copies', 1))
    if file.filename == '':
        flash('文件名为空')
        return redirect(url_for('index'))
    filepath = os.path.join(UPLOAD_DIR, file.filename)
    file.save(filepath)
    conn = cups.Connection()
    conn.printFile(printer, filepath, file.filename, {'copies': str(copies), 'media': 'A4'})
    flash(f'已发送到打印机 {printer}')
    return redirect(url_for('index'))

@app.route('/cancel/<int:job_id>')
def cancel(job_id):
    conn = cups.Connection()
    conn.cancelJob(job_id)
    return redirect(url_for('index'))

if __name__ == '__main__':
    app.run(host='0.0.0.0', port=8080, debug=False)
PYEOF

cat > files/root/web-print/templates/index.html <<'HTMLEOF'
<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>路由器网页打印</title>
<style>
body { font-family: -apple-system, sans-serif; max-width: 600px; margin: 20px auto; padding: 20px; }
.card { border: 1px solid #ddd; border-radius: 8px; padding: 16px; margin-bottom: 16px; }
.btn { background: #1677ff; color: white; border: none; padding: 8px 16px; border-radius: 4px; cursor: pointer; }
.btn-danger { background: #ff4d4f; }
select, input { width: 100%; padding: 8px; margin: 8px 0; }
.flash { background: #f6ffed; border: 1px solid #b7eb8f; padding: 8px; border-radius: 4px; margin: 8px 0; }
</style>
</head>
<body>
<h1>🖨️ 路由器网页打印</h1>
{% with messages = get_flashed_messages() %}
  {% if messages %}
    {% for m in messages %}<div class="flash">{{ m }}</div>{% endfor %}
  {% endif %}
{% endwith %}
<div class="card">
<h3>📄 上传并打印</h3>
<form method="POST" action="/upload" enctype="multipart/form-data">
  <label>选择打印机：</label>
  <select name="printer">
    {% for name, info in printers.items() %}
    <option value="{{ name }}">{{ name }} ({{ info.state }})</option>
    {% endfor %}
  </select>
  <label>份数：</label>
  <input type="number" name="copies" value="1" min="1" max="99">
  <label>选择文件（PDF/TXT/JPG/PNG）：</label>
  <input type="file" name="file" accept=".pdf,.txt,.jpg,.png">
  <button class="btn" type="submit">🖨️ 打印</button>
</form>
</div>
<div class="card">
<h3>📋 打印队列</h3>
{% if jobs %}
  <ul>
  {% for jid, info in jobs.items() %}
    <li>{{ info.title }} - {{ info.state }} <a href="/cancel/{{ jid }}"><button class="btn btn-danger">取消</button></a></li>
  {% endfor %}
  </ul>
{% else %}
  <p>队列为空</p>
{% endif %}
</div>
</body>
</html>
HTMLEOF

chmod +x files/root/web-print/app.py

# 开机自启
mkdir -p files/etc/init.d
cat > files/etc/init.d/web-print <<'INITEOF'
#!/bin/sh /etc/rc.common
START=99
STOP=10
start() {
    cd /root/web-print && python3 app.py &
}
stop() {
    killall python3 2>/dev/null || true
}
INITEOF
chmod +x files/etc/init.d/web-print

# ==================== 8. 复制 config + 编译 ====================
echo ">>> Applying config..."
cp configs/jdc-ax1800-pro-wifi.config .config
make defconfig

echo ">>> Building..."
make -j$(nproc)
