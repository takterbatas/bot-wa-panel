#!/data/data/com.termux/files/usr/bin/bash
# Pemasangan Bot WA Panel satu perintah untuk pengguna awam.
set -e
echo "=== Memasang Bot WA Panel ==="
pkg update -y
pkg install -y nodejs curl
mkdir -p ~/bot-baileys
cd ~/bot-baileys
BASE="https://raw.githubusercontent.com/takterbatas/bot-wa-panel/main/backend"
for f in index.js manager.js prompt.txt knowledge.txt menu.txt package.json; do
  # Jangan timpa data pengguna yang sudah ada
  if [ "$f" = "prompt.txt" ] || [ "$f" = "knowledge.txt" ] || [ "$f" = "menu.txt" ]; then
    [ -f "$f" ] || curl -fsSL "$BASE/$f" -o "$f"
  else
    curl -fsSL "$BASE/$f" -o "$f"
  fi
done
npm install --no-audit --no-fund
# Auto-start setelah HP restart (perlu aplikasi Termux:Boot dibuka sekali)
mkdir -p ~/.termux/boot
cat > ~/.termux/boot/start-bot.sh <<'BOOT'
#!/data/data/com.termux/files/usr/bin/sh
termux-wake-lock
cd ~/bot-baileys
nohup node manager.js > manager.log 2>&1 &
sleep 3
curl -s -X POST http://127.0.0.1:3030/start > /dev/null
BOOT
chmod +x ~/.termux/boot/start-bot.sh
termux-wake-lock || true
# Jalankan manager sekarang
if ! curl -s -m 3 http://127.0.0.1:3030/status > /dev/null; then
  nohup node manager.js > manager.log 2>&1 &
  sleep 3
fi
echo ""
echo "=== Selesai ==="
echo "Bot Manager berjalan. Buka aplikasi Bot WA Panel,"
echo "isi kunci API di Pengaturan, lalu hubungkan WhatsApp di menu Bot."
