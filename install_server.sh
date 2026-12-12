#!/bin/bash
# ============================================================
#  通用服务器 · 终极一键部署脚本（all-in-one，幂等可重复执行）
#  一条命令装齐：管理面板 + nginx + PHP-FPM + MySQL + Redis
#  自动识别 CentOS / Rocky / AlmaLinux / Ubuntu / Debian
#  低内存调优（适配 1G 内存小机器），反代面板，PHP 建站就绪
#
#  用法：
#    bash install_server.sh              # 默认：nginx 对外 9900，面板内网 8899
#    bash install_server.sh 8080         # 指定对外端口 8080
#    bash install_server.sh 80 /www/sites  # 指定对外端口 + 站点根目录
#
#  特性：token/数据库密码只生成一次，重复执行保留原值不破坏数据
# ============================================================
set -e

PUBLIC_PORT="${1:-9900}"
WEBROOT="${2:-/var/www/sites}"
INSTALL_DIR="/opt/uniserver"
PANEL_PORT=8899
SVC="uniserver"

echo "=========================================="
echo "  通用服务器 · 终极一键部署"
echo "  管理面板 + nginx + PHP + MySQL + Redis"
echo "=========================================="

# ---------- 0. root 检查 ----------
if [ "$(id -u)" != "0" ]; then
  echo "错误：请用 root 运行（sudo bash $0）"; exit 1
fi

# ---------- 1. 识别系统 ----------
. /etc/os-release 2>/dev/null || { echo "无法识别系统 /etc/os-release"; exit 1; }
case "$ID" in
  centos|rhel|rocky|almalinux|fedora) FAMILY=rhel ;;
  ubuntu|debian|linuxmint|raspbian)   FAMILY=deb ;;
  *) echo "不支持的系统: $ID（仅支持 CentOS/RHEL/Rocky/Alma/Fedora/Ubuntu/Debian）"; exit 1 ;;
esac
echo "系统: $PRETTY_NAME (family=$FAMILY)"
echo "对外端口: $PUBLIC_PORT  面板内网端口: $PANEL_PORT  站点根: $WEBROOT"

# ---------- 2. 一次性凭据（生成后保留，重复执行不覆盖）----------
CFG="$INSTALL_DIR/config.json"
DBCONF="$INSTALL_DIR/db.conf"
mkdir -p "$INSTALL_DIR" "$WEBROOT/default"

if [ ! -f "$CFG" ]; then
  TOKEN="Uni@$(head -c 18 /dev/urandom | base64 | tr -d '/+=' | cut -c1-16)"
  echo "生成管理面板 token: $TOKEN"
else
  TOKEN=$(python3 -c "import json;print(json.load(open('$CFG'))['token'])" 2>/dev/null || echo "UniServer@2026")
  echo "沿用已有 token: $TOKEN"
fi

if [ ! -f "$DBCONF" ]; then
  MYSQL_PWD="My@$(head -c 18 /dev/urandom | base64 | tr -d '/+=' | cut -c1-16)"
  printf 'DB_USER=root\nDB_PASS=%s\n' "$MYSQL_PWD" > "$DBCONF"
  echo "生成 MySQL root 密码: $MYSQL_PWD"
else
  MYSQL_PWD=$(grep '^DB_PASS=' "$DBCONF" | cut -d= -f2-)
  echo "沿用已有 MySQL 密码"
fi
chmod 600 "$CFG" 2>/dev/null || true
chmod 600 "$DBCONF"

# ---------- 3. 安装软件包 ----------
echo "=== 安装软件包（可能需要几分钟）==="
if [ "$FAMILY" = "rhel" ]; then
  dnf install -y python3 nginx php-fpm php-mysqlnd php-cli mysql-server redis >/dev/null 2>&1 || \
  dnf install -y python3 nginx php-fpm php-mysqlnd php-cli mysql-server redis
else
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -qq >/dev/null 2>&1 || true
  apt-get install -y -qq python3 nginx php-fpm php-mysql php-cli mysql-server redis-server >/dev/null 2>&1 || \
  apt-get install -y python3 nginx php-fpm php-mysql php-cli mysql-server redis-server
fi
echo "软件包就绪"

PY3=$(command -v python3)

# ---------- 4. 部署 uniserver（面板绑内网，nginx 反代）----------
echo "=== 部署管理面板 ==="
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
if [ -f "$SCRIPT_DIR/uniserver.py" ]; then
  cp -f "$SCRIPT_DIR/uniserver.py" "$INSTALL_DIR/uniserver.py"
elif [ ! -f "$INSTALL_DIR/uniserver.py" ]; then
  echo "错误：找不到 uniserver.py（需与脚本同目录）"; exit 1
fi
chmod 755 "$INSTALL_DIR/uniserver.py"
# 初始化站点配置与域名映射（幂等：已存在则保留）
[ -f "$INSTALL_DIR/sites_conf.json" ] || echo '{}' > "$INSTALL_DIR/sites_conf.json"
[ -f "$INSTALL_DIR/domains.json" ] || echo '{}' > "$INSTALL_DIR/domains.json"
# 写入配置：host 固定 127.0.0.1（仅 nginx 反代可达），面板端口 8899，对外端口 $PUBLIC_PORT
cat > "$CFG" <<EOF
{
  "token": "$TOKEN",
  "port": $PANEL_PORT,
  "public_port": $PUBLIC_PORT,
  "root": "$WEBROOT",
  "host": "127.0.0.1"
}
EOF
chmod 600 "$CFG"
cat > /etc/systemd/system/${SVC}.service <<EOF
[Unit]
Description=UniServer Management Panel
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
WorkingDirectory=$INSTALL_DIR
ExecStart=$PY3 $INSTALL_DIR/uniserver.py
Restart=always
RestartSec=3
StandardOutput=journal
StandardError=journal

[Install]
WantedBy=multi-user.target
EOF
echo "面板配置就绪"

# ---------- 5. MySQL 初始化 + 低内存调优（幂等）----------
echo "=== 配置 MySQL ==="
MYSVC=mysqld; [ "$FAMILY" = "deb" ] && MYSVC=mysql
mkdir -p /etc/my.cnf.d /etc/mysql/conf.d 2>/dev/null || true
if [ "$FAMILY" = "rhel" ]; then
  CNF=/etc/my.cnf.d/uniserver-tune.cnf
  cat > "$CNF" <<'EOF'
[mysqld]
innodb_buffer_pool_size = 64M
innodb_redo_log_capacity = 16M
innodb_flush_log_at_trx_commit = 2
max_connections = 50
performance_schema = OFF
table_open_cache = 64
tmp_table_size = 16M
max_heap_table_size = 16M
skip-name-resolve
character-set-server = utf8mb4
collation-server = utf8mb4_unicode_ci
EOF
else
  CNF=/etc/mysql/conf.d/uniserver-tune.cnf
  cat > "$CNF" <<'EOF'
[mysqld]
innodb_buffer_pool_size = 64M
innodb_flush_log_at_trx_commit = 2
max_connections = 50
performance_schema = OFF
character-set-server = utf8mb4
EOF
fi
systemctl enable "$MYSVC" >/dev/null 2>&1 || true
# 首次：数据目录为空则初始化
if [ ! -d /var/lib/mysql/mysql ]; then
  echo "首次初始化 MySQL 数据目录..."
  mysqld --initialize-insecure --user=mysql >/dev/null 2>&1 || \
  mysql_install_db --user=mysql >/dev/null 2>&1 || true
fi
systemctl restart "$MYSVC" 2>/dev/null || systemctl start "$MYSVC"
for _ in $(seq 1 20); do
  mysqladmin -uroot ping >/dev/null 2>&1 && break || sleep 1
done
# 设密码（用 socket 空密码登录后设置；若已设过则跳过）
if mysql -uroot -e "select 1" >/dev/null 2>&1; then
  mysql -uroot <<SQL 2>/dev/null || true
ALTER USER 'root'@'localhost' IDENTIFIED WITH mysql_native_password BY '${MYSQL_PWD}';
CREATE USER IF NOT EXISTS 'root'@'%' IDENTIFIED WITH mysql_native_password BY '${MYSQL_PWD}';
GRANT ALL PRIVILEGES ON *.* TO 'root'@'%' WITH GRANT OPTION;
FLUSH PRIVILEGES;
SQL
  systemctl restart "$MYSVC"
fi
echo "MySQL 就绪（root / $MYSQL_PWD）"

# ---------- 6. PHP-FPM / Redis 调优 ----------
echo "=== 配置 PHP-FPM / Redis ==="
PHPFPM=$(ls /etc/php-fpm.d/www.conf /etc/php/*/fpm/pool.d/www.conf 2>/dev/null | head -1)
if [ -n "$PHPFPM" ]; then
  sed -i 's/^pm = .*/pm = dynamic/' "$PHPFPM"
  sed -i 's/^pm.max_children = .*/pm.max_children = 5/' "$PHPFPM"
  sed -i 's/^pm.start_servers = .*/pm.start_servers = 2/' "$PHPFPM"
  sed -i 's/^pm.min_spare_servers = .*/pm.min_spare_servers = 1/' "$PHPFPM"
  sed -i 's/^pm.max_spare_servers = .*/pm.max_spare_servers = 3/' "$PHPFPM"
fi
# Redis 扩展：deb 用预编译包，rhel 源码编译
if ! php -m 2>/dev/null | grep -qi redis; then
  if [ "$FAMILY" = "deb" ]; then
    apt-get install -y -qq php-redis >/dev/null 2>&1 || true
  else
    echo "源码编译 PHP redis 扩展..."
    dnf install -y php-devel gcc make >/dev/null 2>&1 || true
    cd /tmp
    [ -d redis-6.0.2 ] || { curl -sL https://pecl.php.net/get/redis-6.0.2.tgz -o redis.tgz && tar xzf redis.tgz; }
    cd /tmp/redis-6.0.2
    [ -f Makefile ] || { phpize >/dev/null 2>&1 && ./configure --with-php-config=/usr/bin/php-config >/dev/null 2>&1; }
    make -j2 >/dev/null 2>&1 && make install >/dev/null 2>&1 || true
    mkdir -p /etc/php.d
    echo "extension=redis.so" > /etc/php.d/99-redis.ini
  fi
fi
REDISCONF=$(ls /etc/redis/redis.conf /etc/redis.conf 2>/dev/null | head -1)
if [ -n "$REDISCONF" ]; then
  grep -q '^maxmemory ' "$REDISCONF" || echo 'maxmemory 32mb' >> "$REDISCONF"
fi
php -m 2>/dev/null | grep -qi redis && echo "PHP redis 扩展已加载" || echo "提示：redis 扩展未加载（不影响其他功能）"

# ---------- 7. nginx 反代 + PHP 建站 ----------
echo "=== 配置 nginx ==="
SOCK=$(grep -E '^listen = ' "$PHPFPM" 2>/dev/null | head -1 | sed 's/^listen = //')
[ -z "$SOCK" ] && SOCK="127.0.0.1:9000"
echo "$SOCK" | grep -q '^/' && FPM_PASS="unix:$SOCK" || FPM_PASS="$SOCK"
rm -f /etc/nginx/conf.d/default.conf /etc/nginx/sites-enabled/default 2>/dev/null || true
mkdir -p "$WEBROOT/default"
cat > /etc/nginx/conf.d/uniserver.conf <<NGINX
server {
    listen ${PUBLIC_PORT} default_server;
    server_name _;
    root ${WEBROOT};
    index index.html index.htm index.php;
    location = /__panel {
        proxy_pass http://127.0.0.1:${PANEL_PORT};
        proxy_set_header Host \$host;
    }
    location /__panel/ {
        proxy_pass http://127.0.0.1:${PANEL_PORT};
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_read_timeout 120s;
        client_max_body_size 100m;
    }
    location = / {
        try_files /default/index.html /default/index.htm /default/index.php =404;
    }
    location / {
        try_files \$uri \$uri/ \$uri/index.html =404;
    }
    location ~ \.php\$ {
        fastcgi_pass ${FPM_PASS};
        fastcgi_index index.php;
        fastcgi_param SCRIPT_FILENAME \$document_root\$fastcgi_script_name;
        include fastcgi_params;
    }
    location ~ /\.ht { deny all; }
}
NGINX
nginx -t 2>&1 | tail -2

# ---------- 8. OpenSSL/sshd 兼容自愈 ----------
# rhel 装 php-devel 可能升级 OpenSSL 导致 sshd 崩溃
if [ "$FAMILY" = "rhel" ] && ! /usr/sbin/sshd -t >/dev/null 2>&1; then
  echo "检测到 sshd 与 OpenSSL 不匹配，修复 openssh..."
  dnf update -y openssh-server openssh-clients >/dev/null 2>&1 || true
  systemctl restart sshd 2>/dev/null || true
  echo "openssh 已修复"
fi

# ---------- 9. 启动全部服务 + 防火墙 ----------
echo "=== 启动服务 ==="
systemctl daemon-reload
for svc in "$SVC" nginx php-fpm "$MYSVC" redis redis-server; do
  systemctl list-unit-files 2>/dev/null | grep -q "^${svc}.service" && systemctl enable "$svc" >/dev/null 2>&1 || true
done
systemctl restart "$SVC"
systemctl restart nginx
systemctl restart "$MYSVC" 2>/dev/null || true
[ "$FAMILY" = "deb" ] && systemctl restart redis-server 2>/dev/null || systemctl restart redis 2>/dev/null || true
systemctl restart php-fpm 2>/dev/null || true
sleep 2

if command -v firewall-cmd >/dev/null 2>&1 && systemctl is-active firewalld >/dev/null 2>&1; then
  firewall-cmd --permanent --add-port=${PUBLIC_PORT}/tcp >/dev/null 2>&1 || true
  firewall-cmd --reload >/dev/null 2>&1 || true
elif command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -q "Status: active"; then
  ufw allow ${PUBLIC_PORT}/tcp >/dev/null 2>&1 || true
fi

# ---------- 10. 状态汇总 ----------
echo ""
echo "=== 服务状态 ==="
for svc in nginx php-fpm "$MYSVC" redis redis-server "$SVC"; do
  st=$(systemctl is-active "$svc" 2>/dev/null || echo "-")
  [ "$st" != "-" ] && printf "  %-14s %s\n" "$svc" "$st"
done

IP=$(curl -s --max-time 5 ifconfig.me 2>/dev/null || curl -s --max-time 5 icanhazip.com 2>/dev/null || echo "服务器IP")
echo ""
echo "=========================================="
echo "  ✅ 一键部署完成！"
echo "=========================================="
echo "  网站首页:    http://${IP}:${PUBLIC_PORT}/"
echo "  管理面板:    http://${IP}:${PUBLIC_PORT}/__panel/"
echo "  面板 token:  $TOKEN  （面板已内置，打开即用）"
echo "  MySQL:       root / $MYSQL_PWD"
echo "  站点目录:    $WEBROOT"
echo "=========================================="
echo "  建 PHP 站：站点目录建文件夹放 index.php，访问 /文件夹名/"
echo "  重复执行本脚本不会重置 token/密码，可安全升级配置"
echo "=========================================="
