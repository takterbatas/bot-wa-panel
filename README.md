# Bot WA Panel

Aplikasi Android (Flutter, Material Design 3, Bahasa Indonesia) untuk
mengendalikan Bot WhatsApp yang mesinnya berjalan di **Termux pada HP yang
sama**. APK ini panel kontrolnya; botnya sendiri tetap berjalan di Termux
lewat program **Bot Manager** di `http://127.0.0.1:3030`.

Tidak ada form kaku untuk isi bot dan tidak ada editor source code.
Yang fleksibel dan bisa diubah sendiri dari aplikasi:

- **Prompt** — instruksi untuk AI (bot berperan sebagai apa, gaya bahasa,
  aturan menjawab), editor teks bebas satu halaman penuh.
- **Knowledge Base** — sumber pengetahuan bot (semua data/fakta yang boleh
  dipakai AI menjawab), editor teks bebas satu halaman penuh. Ganti isinya
  untuk mengubah bot jadi apa pun: yayasan, UMKM, sekolah, dan sebagainya.

## Halaman

1. **Bot** — status mesin bot dan koneksi WhatsApp, kode pairing,
   tombol Hubungkan WhatsApp, Jalankan, Berhentikan, Restart.
   Status diperbarui otomatis tiap 3 detik.
2. **Prompt** — editor teks bebas, tombol Simpan.
3. **Knowledge Base** — editor teks bebas, tombol Simpan.
4. **Log** — catatan bot, diperbarui otomatis, otomatis scroll ke bawah.
5. **Pengaturan** — kunci API AI Gateway, pilihan model AI,
   nomor WhatsApp bot (format `62...`).

## Syarat

- Aplikasi **Termux** terinstall di HP yang sama, berisi folder bot
  (`~/bot-baileys`) lengkap dengan `manager.js` (Bot Manager).
- Termux tidak dimatikan oleh hemat baterai Android
  (atur baterai Termux ke "Tidak dibatasi" di pengaturan HP).
- Koneksi internet untuk AI dan WhatsApp.

## Urutan pertama kali

1. Buka Termux, jalankan Bot Manager:
   `cd ~/bot-baileys && node manager.js`
2. Install APK ini, lalu buka. Halaman **Bot** harus menunjukkan status
   (bukan pesan "Bot Manager belum berjalan").
3. Buka **Pengaturan**: isi kunci API AI Gateway, pilih model AI,
   isi nomor WhatsApp bot, lalu **Simpan Pengaturan**.
4. Buka **Prompt** dan **Knowledge Base**: sesuaikan isi keduanya,
   lalu **Simpan** di masing-masing halaman.
5. Kembali ke halaman **Bot**, ketuk **Hubungkan WhatsApp**.
   Kode pairing 8 digit akan tampil.
6. Di WhatsApp: Pengaturan > Perangkat tertaut > Tautkan perangkat >
   Tautkan dengan nomor telepon, lalu masukkan kode pairing itu.
7. Setelah status WhatsApp "Terhubung", ketuk **Jalankan**.
   Pantau halaman **Log** untuk memastikan bot menerima dan membalas pesan.

Setelah itu semua pengaturan cukup dari APK ini. Termux hanya perlu
dinyalakan lagi bila HP restart atau Bot Manager berhenti.

## Build APK

APK dibangun otomatis oleh GitHub Actions
(`.github/workflows/build-apk.yml`): setiap push ke branch `main`
menghasilkan artifact **bot-wa-panel-apk** berisi `app-release.apk`.

Catatan signing: versi 1.0.0 ini memakai **debug signing** bawaan
template Flutter agar APK bisa langsung diinstall. Konsekuensinya,
bila nanti signing diganti ke keystore tetap, APK versi baru mungkin
harus di-uninstall dulu sekali sebelum bisa menimpa versi ini.
Data bot (prompt, knowledge base, sesi WhatsApp) tersimpan di Termux,
bukan di APK, jadi uninstall APK tidak menghapus data bot.
