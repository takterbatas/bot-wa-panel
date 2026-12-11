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

## Halaman (v1.4.0)

Bottom navigation: **Beranda, Log, Pengaturan**.

- **Beranda** — header AI WhatsApp Bot Manager, kartu status bot dengan
  switch jalankan/berhentikan, grid menu Bot, Prompt, Knowledge Base, Log,
  Blast & Jadwal, dan Pengaturan.
- **Blast & Jadwal** — tab Blast (editor pesan/caption dengan variabel
  `{nama}` dan spintax `{halo|hai}`, lampiran tanpa dokumen / dokumen sama
  untuk semua / dokumen berbeda per penerima dengan pencocokan nama file
  nomor atau nama kontak, pilihan AI tetap menjawab atau diam 24 jam/3 hari
  setelah blast, penerima semua opt-in atau terpilih, pengaturan
  anti-banned jeda acak + batas harian, progres kampanye dengan
  Jeda/Lanjut/Batalkan), tab Jadwal (pesan terjadwal
  Sekali/Harian/Mingguan ke semua kontak opt-in), dan tab Kontak
  (impor dari kontak HP dengan pencarian dan pilihan banyak, tambah manual,
  impor tempel banyak nomor, toggle opt-in, hapus).
- **Bot** — status koneksi, tombol Hubungkan WhatsApp yang menampilkan
  kode pairing besar (tanpa QR), Hentikan/Jalankan/Restart, informasi
  koneksi (nomor, durasi aktif, total pesan).
- **Prompt** — kotak info, editor teks bebas dengan penghitung karakter,
  tombol simpan di AppBar dan di bawah.
- **Knowledge Base** — chip Editor/Upload/Paste; upload file
  txt/md/csv/json/pdf ke Bot Manager, tempel dari clipboard, daftar file
  terupload bisa dihapus, tombol Simpan & Indeks Ulang.
- **Log** — riwayat chat berupa gelembung masuk/keluar dengan filter
  Semua/Masuk/Keluar dan statistik Total Chat + Hari Ini.
- **Pengaturan** — API key, model AI, nomor bot, alamat server
  (tersimpan lokal, default `http://127.0.0.1:3030`, bisa diganti bila
  backend pindah perangkat), Mode RAG, dan Max Token.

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

Catatan signing: versi ini memakai **debug signing** bawaan
template Flutter agar APK bisa langsung diinstall. Konsekuensinya,
bila nanti signing diganti ke keystore tetap, APK versi baru mungkin
harus di-uninstall dulu sekali sebelum bisa menimpa versi ini.
Data bot (prompt, knowledge base, sesi WhatsApp) tersimpan di Termux,
bukan di APK, jadi uninstall APK tidak menghapus data bot.
