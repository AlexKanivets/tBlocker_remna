#!/bin/bash

# Установка Tblocker для RemnaNode
# Telegram: @killu_zl


set -e

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

log_info() { echo -e "${BLUE}[INFO]${NC} $1"; }
log_success() { echo -e "${GREEN}[OK]${NC} $1"; }
log_warning() { echo -e "${YELLOW}[!]${NC} $1"; }
log_error() { echo -e "${RED}[ERROR]${NC} $1"; }

echo -e "${GREEN}"
echo "╔════════════════════════════════════════════════╗"
echo "║   Установка Tblocker для RemnaNode             ║"
echo "╚════════════════════════════════════════════════╝"
echo -e "${NC}"

if [ "$EUID" -ne 0 ]; then 
    log_error "Запустите от root: sudo bash tblocker.sh"
    exit 1
fi

# 1. Docker Compose
echo ""
log_info "Шаг 1: Настройка docker-compose.yml"
cd /opt/remnanode || { log_error "Директория /opt/remnanode не найдена"; exit 1; }

[ ! -f "docker-compose.yml.backup" ] && cp docker-compose.yml docker-compose.yml.backup

if grep -q "/var/log/remnanode:/var/log/remnanode" docker-compose.yml; then
    log_warning "Volumes уже настроены"
else
    cat > docker-compose.yml << 'EOF'
services:
    remnanode:
        container_name: remnanode
        hostname: remnanode
        image: remnawave/node:latest
        restart: always
        network_mode: host
        env_file:
            - .env
        volumes:
            - '/var/log/remnanode:/var/log/remnanode'
EOF
    log_success "Docker-compose.yml настроен"
fi

# 2. Папка логов
echo ""
log_info "Шаг 2: Создание папки логов"
mkdir -p /var/log/remnanode
chmod 755 /var/log/remnanode
chown root:root /var/log/remnanode
log_success "Папка создана"

# 3. Logrotate
echo ""
log_info "Шаг 3: Настройка logrotate"
command -v logrotate &> /dev/null || apt update && apt install -y logrotate

cat > /etc/logrotate.d/remnanode << 'EOF'
/var/log/remnanode/*.log {
    size 50M
    rotate 5
    compress
    missingok
    notifempty
    copytruncate
    su root root
}
EOF
logrotate -f /etc/logrotate.d/remnanode > /dev/null 2>&1
log_success "Logrotate настроен"

# 4. Перезапуск контейнера
echo ""
log_info "Шаг 4: Перезапуск контейнера"
cd /opt/remnanode
docker compose down
docker compose up -d
log_success "Контейнер перезапущен"
sleep 3

# 5. Удаление старого Tblocker
echo ""
log_info "Шаг 5: Проверка старого Tblocker"
if dpkg -l | grep -q "^ii.*tblocker"; then
    apt remove -y tblocker > /dev/null 2>&1
    log_success "Старый Tblocker удален"
fi

# 6. Установка Tblocker
echo ""
log_info "Шаг 6: Установка Tblocker"
log_warning "При установке введите:"
log_warning "  Путь к логам: /var/log/remnanode/access.log"
log_warning "  Режим: 1 (iptables)"
echo ""
read -p "Нажмите Enter для продолжения..."

bash <(curl -fsSL git.new/install)
log_success "Tblocker установлен"

# 7. Настройка конфигурации
echo ""
log_info "Шаг 7: Настройка конфигурации"
echo ""
echo -e "${YELLOW}Введите домен бота (например: bot.example.com):${NC}"
read -p "Домен: " BOT_DOMAIN
while [ -z "$BOT_DOMAIN" ]; do
    log_error "Домен не может быть пустым!"
    read -p "Домен: " BOT_DOMAIN
done

echo ""
echo -e "${YELLOW}Срок блокировки в минутах (по умолчанию 30):${NC}"
read -p "Минуты: " BLOCK_DURATION
BLOCK_DURATION=${BLOCK_DURATION:-30}

# Получаем hostname сервера
HOSTNAME=$(hostname)

[ -f "/opt/tblocker/config.yaml" ] && cp /opt/tblocker/config.yaml /opt/tblocker/config.yaml.backup

cat > /opt/tblocker/config.yaml << EOF
LogFile: "/var/log/remnanode/access.log"
BlockDuration: $BLOCK_DURATION
TorrentTag: "TORRENT"
BlockMode: "iptables"
BypassIPS:
  - "127.0.0.1"
  - "::1"
StorageDir: "/opt/tblocker"
UsernameRegex: "email: (\\\\S+)"
SendWebhook: true
WebhookURL: "https://$BOT_DOMAIN/tblocker/webhook"
WebhookTemplate: '{"username":"%s","ip":"%s","server":"%s","action":"%s","duration":%d,"timestamp":"%s"}'
EOF
log_success "Конфигурация создана"

# 8. Перезапуск Tblocker
echo ""
log_info "Шаг 8: Перезапуск Tblocker"
systemctl restart tblocker
sleep 2

if systemctl is-active --quiet tblocker; then
    log_success "Tblocker запущен!"
else
    log_error "Tblocker не запустился! Логи: journalctl -u tblocker -n 50"
    exit 1
fi

# 9. Управляющие команды
echo ""
log_info "Шаг 9: Создание команд управления"

cat > /usr/local/bin/tblocker-status << 'SCRIPT'
#!/bin/bash
echo "=== Статус Tblocker ==="
systemctl status tblocker --no-pager | head -15
echo ""
echo "=== Последние 10 логов ==="
journalctl -u tblocker -n 10 --no-pager
echo ""
tblocker-list
SCRIPT

cat > /usr/local/bin/tblocker-list << 'SCRIPT'
#!/bin/bash
echo "=== Заблокированные IP ==="

if command -v nft &> /dev/null; then
    # Используем nft list ruleset для nftables
    result=$(nft list ruleset 2>/dev/null | grep -A 20 "chain TBLOCKER_BLOCKED" | grep "ip saddr")
    
    if [ -z "$result" ]; then
        echo "Нет заблокированных IP"
    else
        echo "IP адрес          | Пакетов | Байтов"
        echo "------------------|---------|-------------"
        echo "$result" | while read line; do
            ip=$(echo "$line" | grep -oP '\d+\.\d+\.\d+\.\d+')
            pkts=$(echo "$line" | grep -oP 'packets \K\d+')
            bytes=$(echo "$line" | grep -oP 'bytes \K\d+')
            printf "%-17s | %-7s | %s\n" "$ip" "$pkts" "$bytes"
        done
    fi
else
    # Fallback на iptables для старых систем
    iptables -L TBLOCKER_BLOCKED -n -v --line-numbers 2>/dev/null || echo "Цепочка не найдена"
fi
SCRIPT

cat > /usr/local/bin/tblocker-unblock-ip << 'SCRIPT'
#!/bin/bash
if [ -z "$1" ]; then
    echo "Использование: tblocker-unblock-ip <IP>"
    exit 1
fi

if command -v nft &> /dev/null; then
    # Находим handle через ruleset
    handle=$(nft -a list ruleset 2>/dev/null | grep -A 20 "chain TBLOCKER_BLOCKED" | grep "$1" | grep -oP 'handle \K\d+')
    
    if [ -n "$handle" ]; then
        # Находим имя таблицы
        table=$(nft list ruleset 2>/dev/null | grep -B 5 "chain TBLOCKER_BLOCKED" | grep "table" | head -1 | awk '{print $2" "$3}')
        nft delete rule $table TBLOCKER_BLOCKED handle $handle 2>/dev/null && \
        echo "✓ IP $1 разблокирован" || \
        echo "✗ Ошибка при разблокировке"
    else
        echo "✗ IP $1 не найден в списке блокировок"
    fi
else
    # Fallback на iptables
    if iptables -L TBLOCKER_BLOCKED -n 2>/dev/null | grep -q "$1"; then
        iptables -D TBLOCKER_BLOCKED -s "$1" -j DROP 2>/dev/null && \
        echo "✓ IP $1 разблокирован" || \
        echo "✗ Ошибка при разблокировке"
    else
        echo "✗ IP $1 не найден в списке блокировок"
    fi
fi
SCRIPT

cat > /usr/local/bin/tblocker-unblock-all << 'SCRIPT'
#!/bin/bash
echo "Снимаю все блокировки..."

# Очищаем файл состояния
if [ -f "/opt/tblocker/blocked_ips.json" ]; then
    echo "{}" > /opt/tblocker/blocked_ips.json
    echo "✓ Файл состояния очищен"
fi

# Очищаем цепочку firewall
if command -v nft &> /dev/null; then
    table=$(nft list ruleset 2>/dev/null | grep -B 5 "chain TBLOCKER_BLOCKED" | grep "table" | head -1 | awk '{print $2" "$3}')
    nft flush chain $table TBLOCKER_BLOCKED 2>/dev/null && \
    echo "✓ Цепочка firewall очищена" || \
    echo "✗ Ошибка очистки цепочки"
else
    iptables -F TBLOCKER_BLOCKED 2>/dev/null && \
    echo "✓ Цепочка firewall очищена" || \
    echo "✗ Ошибка очистки цепочки"
fi

# Перезапускаем tblocker для сброса внутреннего состояния
systemctl restart tblocker 2>/dev/null && \
echo "✓ Служба tblocker перезапущена" || \
echo "✗ Ошибка перезапуска службы"

echo ""
echo "✓ Все блокировки сняты!"
echo ""
tblocker-list
SCRIPT

chmod +x /usr/local/bin/tblocker-*
log_success "Команды созданы"

# Завершение
echo ""
echo -e "${GREEN}╔════════════════════════════════════════════════╗${NC}"
echo -e "${GREEN}║          Установка завершена!                  ║${NC}"
echo -e "${GREEN}╚════════════════════════════════════════════════╝${NC}"
echo ""
log_info "Настройки:"
echo "  ✓ Hostname: $HOSTNAME"
echo "  ✓ Webhook: https://$BOT_DOMAIN/tblocker/webhook"
echo "  ✓ Блокировка: $BLOCK_DURATION минут"
echo ""
log_warning "ВАЖНО! Добавьте hostname в модуль бота:"
echo ""
echo "В /путь/к/боту/modules/tblocker/settings.py добавьте:"
echo ""
echo -e "${YELLOW}SERVER_COUNTRIES = {"
echo "    \"$HOSTNAME\": \"🌍 Ваше название сервера\","
echo "}"
echo -e "${NC}"
echo "Затем перезапустите бота"
echo ""
log_warning "Настройте панель remnawave:"
echo ""
echo 'В профилях (конфиг xray) добавьте:'
echo '1. "log": {"error": "/var/log/remnanode/error.log", "access": "/var/log/remnanode/access.log", "loglevel": "warning"}'
echo '2. В "outbounds": {"tag": "TORRENT", "protocol": "blackhole"}'
echo '3. В "routing": {"type": "field", "protocol": ["bittorrent"], "outboundTag": "TORRENT"}'
echo ""
log_info "Управление:"
echo "  tblocker-status              # Полная информация"
echo "  tblocker-list                # Список заблокированных"
echo "  tblocker-unblock-ip 1.2.3.4  # Разблокировать IP"
echo "  tblocker-unblock-all         # Разблокировать все"
echo ""
echo "  systemctl restart tblocker   # Перезапустить"
echo "  journalctl -u tblocker -f    # Логи в реальном времени"
echo ""
echo -e "${BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo -e "${BLUE}  ❤️ by. @killu_zl ❤️${NC}" 
echo -e "${BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo ""
log_success "Готово!"
