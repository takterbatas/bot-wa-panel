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

## Halaman (v1.9.1)

v1.9.1: tombol Aktifkan Sekarang kini meminta izin runtime
`com.termux.permission.RUN_COMMAND` sebelum mengirim intent ke Termux
(izin berbahaya tidak diberikan Android hanya lewat manifest). Bila
izin ditolak, modal Pemeriksaan Awal menampilkan tombol Buka
Pengaturan Aplikasi untuk memberi izin manual. Intent RUN_COMMAND kini
dikirim dari kode native sebagai intent eksplisit ke service
`com.termux.app.RunCommandService` (`startService`), lengkap elemen
`<queries>` untuk package visibility Android 11+. Bila aktivasi gagal
(mis. Termux pernah di-force-stop), modal menjelaskan membuka Termux
sekali manual dan menyediakan tombol Buka Termux.

Bottom navigation: **Beranda, Log, Pengaturan**.

- **Beranda** — header AI WhatsApp Bot Manager (ikon Pemeriksaan Awal di
  kanan atas), kartu status bot dengan switch jalankan/berhentikan, grid
  menu Bot, Prompt, Knowledge Base, Log, Blast & Jadwal, Menu & Kata
  Kunci, Panduan Instalasi, Belum Terjawab, Tes Bot, Statistik, dan Pengaturan.
- **Pemeriksaan Awal** — modal yang muncul otomatis saat aplikasi dibuka
  bila ada yang belum beres (Bot Manager, Bot Berjalan, WhatsApp
  Terhubung, Kunci API), dan bisa dibuka manual dari ikon di Beranda.
  Tombol **Aktifkan Sekarang** menyalakan Bot Manager + bot di Termux
  lewat intent resmi `com.termux.RUN_COMMAND` (plugin
  `android_intent_plus`, izin `com.termux.permission.RUN_COMMAND`),
  jadi setelah HP mati/restart pengguna tidak perlu membuka Termux dan
  mengetik kode. Syarat sekali saja: `allow-external-apps=true` di
  `~/.termux/termux.properties` (langkah di Panduan Instalasi). Modal
  memeriksa ulang tiap 3 detik setelah Aktifkan ditekan.
- **Panduan Instalasi** — 9 langkah bernomor untuk pengguna awam dengan
  checklist tersimpan, tombol buka tautan F-Droid/Google AI Studio,
  tombol salin satu perintah pemasangan Termux, tombol menuju
  Pengaturan/Bot, dan kartu status otomatis (Bot Manager, bot berjalan,
  WhatsApp terhubung, kunci API terisi) dengan tombol Periksa Ulang.
- **Menu & Kata Kunci** — editor teks bebas format per baris
  `kata kunci = jawaban`; ketikan persis dijawab bot tanpa AI,
  `menu` menampilkan menu.
- **Blast & Jadwal** — tab Blast (editor pesan/caption dengan variabel
  `{nama}` dan spintax `{halo|hai}`, lampiran tanpa dokumen / dokumen sama
  untuk semua / dokumen berbeda per penerima dengan pencocokan nama file
  nomor atau nama kontak, pilihan AI tetap menjawab atau diam 24 jam/3 hari
  setelah blast, template pesan tersimpan (simpan/pakai/hapus), penerima semua opt-in,
  per grup kontak, atau terpilih, pengaturan
  anti-banned jeda acak + batas harian, progres kampanye dengan
  Jeda/Lanjut/Batalkan), tab Jadwal (pesan terjadwal
  Sekali/Harian/Mingguan ke semua kontak opt-in), dan tab Kontak
  (impor dari kontak HP dengan pencarian dan pilihan banyak, tambah manual,
  impor tempel banyak nomor, kolom grup kontak dengan filter grup,
  toggle opt-in, hapus).
- **Bot** — status koneksi, tombol Hubungkan WhatsApp yang menampilkan
  kode pairing besar (tanpa QR), Hentikan/Jalankan/Restart, informasi
  koneksi (nomor, durasi aktif, total pesan).
- **Prompt** — kotak info, editor teks bebas dengan penghitung karakter,
  tombol simpan di AppBar dan di bawah.
- **Knowledge Base** — chip Editor/Upload/Paste; upload file
  txt/md/csv/json/pdf ke Bot Manager, tempel dari clipboard, daftar file
  terupload bisa dihapus, tombol Simpan & Indeks Ulang.
- **Log** — riwayat chat berupa gelembung masuk/keluar dengan filter
  Semua/Masuk/Keluar dan statistik Total Chat + Hari Ini. Ketuk percakapan
  untuk membuka chat per nomor: balas manual (AI otomatis dijeda 24 jam)
  dan atur jeda AI 1 jam/24 jam/3 hari atau nyalakan lagi.
- **Belum Terjawab** — daftar pertanyaan yang belum bisa dijawab bot;
  tombol Tambah ke Knowledge membuka editor knowledge dengan pertanyaan
  sebagai awalan, tinggal dilengkapi jawabannya.
- **Tes Bot** — simulator chat untuk menguji jawaban bot tanpa terkirim
  ke WhatsApp.
- **Statistik** — kartu pesan masuk/keluar hari ini, belum terjawab,
  dan kontak; bar chart pesan masuk 7 hari terakhir; daftar pertanyaan
  terbanyak; export kontak dan log chat ke file CSV (`GET /stats`,
  `GET /export/contacts`, `GET /export/chats`).
- **Jam Layanan** (di Pengaturan) — switch aktif, jam mulai/selesai
  (time picker), dan teks balasan di luar jam; tersimpan lewat
  `PUT /settings` (`serviceHoursEnabled`, `serviceStart`, `serviceEnd`,
  `serviceMessage`).
- **Kunci PIN Aplikasi** (di Pengaturan) — PIN 4-6 digit tersimpan lokal
  sebagai hash sederhana; bila aktif, layar PIN pad tampil sebelum
  Beranda setiap aplikasi dibuka. Ubah/hapus PIN wajib verifikasi PIN lama.
- **Tentang / Cek Versi Baru** (di Pengaturan) — menampilkan versi
  terpasang dan membandingkannya dengan `version` di `pubspec.yaml`
  repo GitHub; bila ada yang lebih baru, tombol membuka halaman Actions.
- **Pengaturan** — provider AI fleksibel (Gemini gratis, Vercel, OpenAI,
  OpenRouter, DeepSeek, custom), API key, model bebas, nomor bot, alamat
  server (tersimpan lokal, default `http://127.0.0.1:3030`), Mode RAG,
  Max Token, izin & tes notifikasi lokal (bot terputus, pertanyaan belum
  terjawab baru, blast selesai; bekerja selama aplikasi tidak ditutup
  paksa), serta Export/Import Backup JSON seluruh data bot.

## Syarat

- Aplikasi **Termux** terinstall di HP yang sama, berisi folder bot
  (`~/bot-baileys`) lengkap dengan `manager.js` (Bot Manager).
- Termux tidak dimatikan oleh hemat baterai Android
  (atur baterai Termux ke "Tidak dibatasi" di pengaturan HP).
- Koneksi internet untuk AI dan WhatsApp.

## Urutan pertama kali

Pengguna awam cukup membuka menu **Panduan Instalasi** di aplikasi dan
mengikuti 8 langkahnya. Ringkasnya:

1. Install Termux dan Termux:Boot dari F-Droid, tempel satu perintah
   pemasangan dari panduan ke Termux.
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

<!-- build ulang v1.9.0 sesudah rate limit Maven -->
