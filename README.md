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

## Baru di v2.0.1

- Perbaikan tampilan mode gelap: kartu berwarna terang kini mengikuti
  tema (teks terbaca di mode terang dan gelap) di Paket Contoh, Bot,
  Log, Statistik, Panduan, Kontak, Blast, dan Pengaturan.
- Kartu Paket Contoh diperbaiki: judul dan deskripsi tidak lagi tampil
  vertikal satu huruf per baris; tombol Pakai di bawah kartu.

## Baru di v2.0.0

- **Paket contoh** — paket bot contoh siap pakai untuk mulai cepat:
  prompt, knowledge base, dan menu contoh tinggal dipilih lalu
  disesuaikan, tidak perlu menulis dari nol.
- **Update dalam aplikasi** — aplikasi memeriksa versi terbaru,
  mengunduh APK-nya di dalam aplikasi, lalu membuka installer sistem;
  pengguna tinggal mengetuk Install sekali. Pertama kali Android
  meminta izin "install aplikasi tidak dikenal" untuk aplikasi ini.
  APK unduhan berasal dari asset GitHub Release berpola
  `BotWA-v<versi>.apk` (lihat bagian Build APK).
- **Gambar & suara** — dukungan media gambar dan suara pada bot.
- **Grup & mention** — bot bisa dipakai di grup WhatsApp dan
  merespons saat disebut (mention).
- **Anti-banned lengkap** — perlindungan blast diperluas: jeda acak,
  indikator mengetik (typing presence), variasi pesan (spintax),
  batas harian bertahap, jam aktif wajar, antrean bisa dijeda, dan
  berhenti saat ada sinyal blokir/laporan. Tetap tanpa jaminan
  anti-banned karena memakai jalur WhatsApp tidak resmi (Baileys);
  gunakan nomor khusus, bukan nomor utama, dan hanya kirim ke
  kontak yang setuju (opt-in).
- **Label kontak** — kontak bisa diberi label untuk pengelompokan
  penerima blast/jadwal yang lebih rapi.

Sejak v1.9.1 tombol Aktifkan Sekarang meminta izin runtime
`com.termux.permission.RUN_COMMAND` sebelum mengirim intent ke Termux
(izin berbahaya tidak diberikan Android hanya lewat manifest). Bila
izin ditolak, modal Pemeriksaan Awal menampilkan tombol Buka
Pengaturan Aplikasi untuk memberi izin manual. Intent RUN_COMMAND
dikirim dari kode native sebagai intent eksplisit ke service
`com.termux.app.RunCommandService` (`startService`), lengkap elemen
`<queries>` untuk package visibility Android 11+. Bila aktivasi gagal
(mis. Termux pernah di-force-stop), modal menjelaskan membuka Termux
sekali manual dan menyediakan tombol Buka Termux.

## Halaman (v2.0.0)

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
  label kontak, toggle opt-in, hapus).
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
- **Tentang / Update Aplikasi** (di Pengaturan) — menampilkan versi
  terpasang dan memeriksa versi terbaru di GitHub Release. Bila ada
  yang lebih baru, APK `BotWA-v<versi>.apk` diunduh di dalam aplikasi
  (dengan progres unduhan) lalu installer sistem dibuka; pengguna
  mengetuk Install sekali, tanpa tautan keluar. Pertama kali perlu
  izin "install aplikasi tidak dikenal" untuk aplikasi ini.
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
menghasilkan dua artifact:

- **bot-wa-panel-apk** — berisi `app-release.apk`.
- **bot-wa-panel-apk-rilis** — berisi salinan APK yang sama dengan
  nama berversi `BotWA-v<versi>.apk` (versi diambil workflow dari
  `pubspec.yaml`, mis. `BotWA-v2.0.0.apk`), siap dijadikan asset
  GitHub Release.

> **Penting — workflow harus ditempel ulang:** setiap kali
> `.github/workflows/build-apk.yml` berubah (termasuk v2.0.0 ini,
> yang menambah izin `REQUEST_INSTALL_PACKAGES`, FileProvider, dan
> handler native `pasangApk`/`folderUnduhan` untuk update dalam
> aplikasi), isi file workflow di repo GitHub harus diganti manual
> dengan versi terbaru (tempel ulang seluruh isinya), karena
> perubahan workflow tidak ikut ter-push otomatis. Tanpa langkah
> itu, build masih memakai workflow lama dan fitur update dalam
> aplikasi tidak akan bekerja.

### Membuat Release asset untuk update dalam aplikasi

Workflow **tidak** membuat GitHub Release sendiri; Release dibuat
manual sekali per versi:

1. Push ke `main`, tunggu workflow **Build APK** hijau di tab Actions.
2. Unduh artifact **bot-wa-panel-apk-rilis**, ekstrak, ambil file
   `BotWA-v2.0.0.apk` (sesuai versi di `pubspec.yaml`).
3. Di repo GitHub buka **Releases → Draft a new release**.
4. Isi tag `v2.0.0` (pola `v<versi>`, sama dengan versi pubspec
   tanpa `+build`), judul bebas, lalu unggah file
   `BotWA-v2.0.0.apk` sebagai asset — **nama file jangan diubah**.
5. Klik **Publish release**. Setelah itu aplikasi versi lama bisa
   menemukan, mengunduh, dan memasang update ini dari dalam aplikasi.

Catatan signing: APK ditandatangani kunci tanda tangan tetap
(`signing/debug.keystore.b64`, dipasang workflow sebagai signing
config `fixed`), jadi versi baru bisa diinstall menimpa versi lama
tanpa uninstall — syarat wajib agar update dalam aplikasi mulus.
Data bot (prompt, knowledge base, sesi WhatsApp) tersimpan di Termux,
bukan di APK, jadi mengganti APK tidak menghapus data bot.

<!-- build ulang v2.0.0 -->
