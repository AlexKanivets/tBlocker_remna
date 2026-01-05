# Tblocker - Установка на RemnaNode

---

Самое важное, открой скрипт через редактор кода и замени 114 строку кода на свой домен бота

## 🚀 Установка (4 шага)

### 1️⃣ Запустить скрипт на ноде

```bash
chmod +x tblocker_remna.sh
sudo bash tblocker_remna.sh
```

При установке введите:
- Путь к логам: `/var/log/remnanode/access.log`
- Режим: `1` (iptables)
- Домен бота: `bot.домен.com`
- Срок блокировки: `30` минут

Скрипт покажет **hostname** в конце - скопируйте его!

---

### 2️⃣ Настроить панель RemnaWave

Откройте **Профили** и добавьте:

```json
"log": {
  "error": "/var/log/remnanode/error.log",
  "access": "/var/log/remnanode/access.log",
  "loglevel": "warning"
}
```

```json
"outbounds": [
  {
    "tag": "TORRENT",
    "protocol": "blackhole"
  }
]
```

```json
"routing": {
  "rules": [
    {
      "type": "field",
      "protocol": ["bittorrent"],
      "outboundTag": "TORRENT"
    }
  ]
}
```

Нажмите **"Форматировать и сохранить конфиг"**

---

### 3️⃣ Добавить hostname в модуль бота

**На сервере с ботом:**

```bash
nano /root/bot/modules/tblocker/settings.py
```

Найдите `SERVER_COUNTRIES` и добавьте:

```python
SERVER_COUNTRIES = {
    "ваш-hostname": "🌍 Название сервера",
}
```

Сохраните: `Ctrl+O`, `Enter`, `Ctrl+X`

---

### 4️⃣ Перезапустить бота

**Готово!** ✅

---

## 🎮 Команды

```bash
tblocker-status              # Статус + логи + список IP
tblocker-list                # Список заблокированных IP
tblocker-unblock-ip 1.2.3.4  # Разблокировать IP
tblocker-unblock-all         # Снять все блокировки

systemctl restart tblocker   # Перезапустить службу
journalctl -u tblocker -f    # Логи в реальном времени
```
