// Bot Manager: jembatan antara aplikasi Bot WA Panel dan mesin bot di Termux.
// Hanya mendengarkan di 127.0.0.1 (HP sendiri), port 3030.
//
// v2.0.0: anti-banned (warm-up otomatis, jam aktif blast, berhenti
// otomatis setelah 5 gagal beruntun) dan label kontak untuk blast.
const http = require("http");
const fs = require("fs");
const path = require("path");
const { spawn } = require("child_process");

const DIR = __dirname;
const PORT = 3030;

let bot = null;
let waConnected = false;
let pairingCode = null;
let qrCode = null;
let connectedAt = null;
let logBuffer = "";

function catatLog(baris) {
    const teks = baris.toString();
    logBuffer = (logBuffer + teks).slice(-60000);
    try { fs.appendFileSync(path.join(DIR, "bot.log"), teks); } catch (e) {}
    if (teks.includes("WA_CONNECTED")) { waConnected = true; pairingCode = null; qrCode = null; connectedAt = Date.now(); }
    if (teks.includes("WA_DISCONNECTED") || teks.includes("WA_LOGGED_OUT")) waConnected = false;
    const m = teks.match(/PAIRING_CODE:([A-Za-z0-9-]+)/);
    if (m) pairingCode = m[1];
    const q = teks.match(/QR_CODE:(\S+)/);
    if (q) qrCode = q[1];
    for (const hasil of teks.matchAll(/SEND_(OK|FAIL):([A-Za-z0-9_-]+)/g)) {
        const penunggu = penungguKirim.get(hasil[2]);
        if (penunggu) { penungguKirim.delete(hasil[2]); penunggu(hasil[1] === "OK"); }
    }
}

function startBot() {
    if (bot) return false;
    bot = spawn("node", ["index.js"], { cwd: DIR });
    catatLog(`[manager] Bot dijalankan (pid ${bot.pid})\n`);
    bot.stdout.on("data", catatLog);
    bot.stderr.on("data", catatLog);
    bot.on("exit", (code) => {
        catatLog(`[manager] Bot berhenti (exit ${code})\n`);
        bot = null;
        waConnected = false;
    });
    return true;
}

function stopBot() {
    if (!bot) return false;
    bot.kill("SIGTERM");
    return true;
}

function bacaEnv() {
    const env = {};
    try {
        for (const line of fs.readFileSync(path.join(DIR, ".env"), "utf8").split("\n")) {
            const m = line.match(/^\s*([A-Z_]+)\s*=\s*(.+)\s*$/);
            if (m) env[m[1]] = m[2].replace(/^["']|["']$/g, "");
        }
    } catch (e) {}
    return env;
}

function tulisEnv(env) {
    const isi = Object.entries(env).map(([k, v]) => `${k}=${v}`).join("\n") + "\n";
    fs.writeFileSync(path.join(DIR, ".env"), isi, { mode: 0o600 });
}

function bacaFile(nama) {
    try { return fs.readFileSync(path.join(DIR, nama), "utf8"); }
    catch (e) { return ""; }
}

function tulisFile(nama, teks) {
    const target = path.join(DIR, nama);
    try { fs.copyFileSync(target, target + ".bak"); } catch (e) {}
    fs.writeFileSync(target, teks);
}

function bacaChats() {
    try {
        return fs.readFileSync(path.join(DIR, "chats.jsonl"), "utf8")
            .split("\n").filter(Boolean).slice(-500)
            .map(l => { try { return JSON.parse(l); } catch (e) { return null; } })
            .filter(Boolean);
    } catch (e) { return []; }
}

function folderKB() {
    const d = path.join(DIR, "kb_files");
    fs.mkdirSync(d, { recursive: true });
    return d;
}

async function ekstrakTeks(nama, buffer) {
    if (/\.pdf$/i.test(nama)) {
        const pdfParse = require("pdf-parse");
        const hasil = await pdfParse(buffer);
        return hasil.text.trim();
    }
    return buffer.toString("utf8").trim();
}

// ===== Blast & Penjadwalan anti-banned =====
const penungguKirim = new Map();
let kampanye = null;
try { kampanye = JSON.parse(fs.readFileSync(path.join(DIR, "blast_state.json"), "utf8")); } catch (e) {}
if (kampanye && kampanye.status === "running") {
    kampanye.status = "paused";
    kampanye.pauseReason = "Manager dimulai ulang, kampanye dijeda. Ketuk Lanjutkan untuk meneruskan.";
}
// status "waiting_hours" dan "paused_auto" dipertahankan apa adanya:
// waiting_hours lanjut sendiri saat masuk jam aktif (lihat interval
// di bawah), paused_auto menunggu dilanjutkan manual oleh pengguna.

function bacaJSON(nama, cadangan) {
    try { return JSON.parse(fs.readFileSync(path.join(DIR, nama), "utf8")); }
    catch (e) { return cadangan; }
}
function tulisJSON(nama, obj) {
    fs.writeFileSync(path.join(DIR, nama), JSON.stringify(obj, null, 2));
}
function simpanKampanye() { tulisJSON("blast_state.json", kampanye); }

function kembangkanPesan(pesan, kontak) {
    let teks = pesan.replace(/\{nama\}/gi, kontak.name || "");
    teks = teks.replace(/\{([^{}|]+(?:\|[^{}|]+)+)\}/g, (_, grup) => {
        const pilihan = grup.split("|");
        return pilihan[Math.floor(Math.random() * pilihan.length)];
    });
    return teks;
}

function kirimKeBot(nomor, teks, lampiran) {
    return new Promise((resolve) => {
        if (!bot || !waConnected) return resolve(false);
        const id = "k" + Date.now() + Math.floor(Math.random() * 100000);
        penungguKirim.set(id, resolve);
        const perintah = { type: lampiran ? "sendDoc" : "send", id, to: nomor, text: teks };
        if (lampiran) Object.assign(perintah, lampiran);
        bot.stdin.write(JSON.stringify(perintah) + "\n");
        setTimeout(() => { if (penungguKirim.delete(id)) resolve(false); }, 30000);
    });
}

function hitungHarian() {
    const hari = new Date().toISOString().slice(0, 10);
    const data = bacaJSON("blast_daily.json", { date: hari, count: 0 });
    return data.date === hari ? data : { date: hari, count: 0 };
}

// ===== Anti-banned v2.0.0: warm-up, jam aktif, berhenti otomatis =====
// Warm-up: nomor yang baru pertama blast dibatasi bertahap agar tidak
// terlihat seperti spam. Tanggal blast pertama dicatat di warmup.json.
function catatBlastPertama() {
    const data = bacaJSON("warmup.json", null);
    if (!data || !data.firstBlastAt) {
        tulisJSON("warmup.json", { firstBlastAt: Date.now() });
        catatLog("[blast] Blast pertama tercatat, masa warm-up dimulai.\n");
    }
}

function infoWarmup(env, sekarang) {
    env = env || bacaEnv();
    const kini = sekarang || new Date();
    const enabled = String(env.WARMUP_ENABLED || "true").toLowerCase() !== "false";
    const dailyLimit = Math.max(1, parseInt(env.BLAST_DAILY_LIMIT || "50", 10) || 50);
    const data = bacaJSON("warmup.json", null);
    let day = 0; // 0 = belum pernah blast
    if (data && data.firstBlastAt) {
        const awalHari = (t) => { const d = new Date(t); d.setHours(0, 0, 0, 0); return d.getTime(); };
        day = Math.max(1, Math.floor((awalHari(kini) - awalHari(data.firstBlastAt)) / 86400000) + 1);
    }
    // Tahap umur (hari ke-1 dihitung sejak blast pertama; sebelum
    // blast pertama dipakai tahap hari ke-1 sebagai gambaran):
    const umur = Math.max(1, day);
    const batasTahap = umur <= 3 ? 20 : umur <= 7 ? 50 : umur <= 14 ? 100 : Infinity;
    const effectiveLimit = enabled ? Math.min(dailyLimit, batasTahap) : dailyLimit;
    return { enabled, day, effectiveLimit, dailyLimit };
}

function keMenit(t, cadangan) {
    const m = String(t || "").match(/^(\d{1,2}):(\d{2})$/);
    if (!m) return cadangan;
    const menit = Number(m[1]) * 60 + Number(m[2]);
    return menit >= 0 && menit < 1440 ? menit : cadangan;
}

function jamAktifBlast(env, sekarang) {
    env = env || bacaEnv();
    const kini = sekarang || new Date();
    const enabled = String(env.BLAST_ACTIVE_ENABLED || "true").toLowerCase() !== "false";
    const start = env.BLAST_START || "08:00";
    const end = env.BLAST_END || "20:00";
    let aktif = true;
    if (enabled) {
        const menit = kini.getHours() * 60 + kini.getMinutes();
        const mulai = keMenit(start, 8 * 60);
        const selesai = keMenit(end, 20 * 60);
        // mulai == selesai diartikan aktif 24 jam; rentang melewati
        // tengah malam (mis. 20:00-02:00) juga didukung.
        aktif = mulai === selesai ? true
            : mulai < selesai ? (menit >= mulai && menit < selesai)
            : (menit >= mulai || menit < selesai);
    }
    return { enabled, start, end, aktif };
}

function normalisasiKontak(k) {
    return { ...k, label: String(k.label || "").trim() };
}
function bacaKontak() {
    return bacaJSON("contacts.json", []).map(normalisasiKontak);
}

async function prosesKampanye() {
    if (!kampanye || kampanye.status !== "running" || kampanye._proses) return;
    kampanye._proses = true;
    while (kampanye && kampanye.status === "running" && kampanye.antrean.length) {
        // Pengaturan dibaca ulang tiap putaran agar perubahan dari
        // aplikasi (batas, jam aktif, warm-up) langsung berlaku.
        const env = bacaEnv();
        const jedaMin = Math.max(5, parseInt(env.BLAST_DELAY_MIN || "20", 10) || 20);
        const jedaMax = Math.max(jedaMin, parseInt(env.BLAST_DELAY_MAX || "60", 10) || 60);
        const jam = jamAktifBlast(env);
        if (!jam.aktif) {
            kampanye.status = "waiting_hours";
            kampanye.pauseReason = `Di luar jam aktif blast (${jam.start}-${jam.end}). Antrean menunggu dan lanjut otomatis saat masuk jam aktif.`;
            kampanye.pending = kampanye.antrean.length;
            simpanKampanye();
            catatLog("[blast] Di luar jam aktif, antrean menunggu.\n");
            break;
        }
        const warmup = infoWarmup(env);
        const batas = warmup.effectiveLimit;
        const harian = hitungHarian();
        if (harian.count >= batas) {
            kampanye.status = "paused";
            kampanye.pauseReason = warmup.enabled && batas < warmup.dailyLimit
                ? `Batas warm-up hari ke-${Math.max(1, warmup.day)} tercapai (${batas} pesan/hari, batas Anda ${warmup.dailyLimit}). Lanjutkan besok atau naikkan tahap warm-up secara alami.`
                : `Batas harian tercapai (${batas} pesan). Lanjutkan besok.`;
            kampanye.pending = kampanye.antrean.length;
            simpanKampanye();
            catatLog("[blast] Batas harian tercapai, kampanye dijeda.\n");
            break;
        }
        const kontak = kampanye.antrean.shift();
        let lampiran = null;
        if (kampanye.attachment && kampanye.attachment.mode === "same" && kampanye.attachment.file) {
            const namaFile = path.basename(kampanye.attachment.file);
            lampiran = { filePath: path.join(DIR, "blast_files", namaFile), fileName: namaFile };
        } else if (kampanye.attachment && kampanye.attachment.mode === "perContact") {
            const cocok = (kampanye.attachment.files || []).find(f => {
                const dasar = path.basename(f).replace(/\.[^.]+$/, "").toLowerCase();
                return dasar === kontak.number || dasar === (kontak.name || "").toLowerCase();
            });
            if (cocok) {
                const namaFile = path.basename(cocok);
                lampiran = { filePath: path.join(DIR, "blast_files", namaFile), fileName: namaFile };
            }
        }
        const ok = await kirimKeBot(kontak.number, kembangkanPesan(kampanye.message, kontak), lampiran);
        if (ok) {
            kampanye.sent++;
            kampanye.gagalBeruntun = 0;
            harian.count++;
            tulisJSON("blast_daily.json", harian);
        } else {
            kampanye.failed++;
            kampanye.gagalBeruntun = (kampanye.gagalBeruntun || 0) + 1;
        }
        kampanye.pending = kampanye.antrean.length;
        // Berhenti otomatis: 5 gagal beruntun menandakan koneksi/
        // nomor bermasalah; meneruskan hanya memperparah risiko banned.
        if (!ok && kampanye.gagalBeruntun >= 5) {
            kampanye.status = "paused_auto";
            kampanye.pauseReason = "Dijeda otomatis: 5 pengiriman gagal beruntun. Periksa koneksi WhatsApp dan nomor bot, lalu ketuk Lanjutkan.";
            simpanKampanye();
            catatLog("[blast] 5 gagal beruntun, kampanye dijeda otomatis.\n");
            break;
        }
        simpanKampanye();
        if (kampanye.antrean.length && kampanye.status === "running") {
            const jeda = (jedaMin + Math.random() * (jedaMax - jedaMin)) * 1000;
            await new Promise(r => setTimeout(r, jeda));
        }
    }
    if (kampanye && kampanye.status === "running" && !kampanye.antrean.length) {
        kampanye.status = "done";
        kampanye.pending = 0;
        kampanye.pauseReason = null;
        simpanKampanye();
        catatLog("[blast] Kampanye selesai.\n");
    }
    if (kampanye) kampanye._proses = false;
}

function mulaiKampanye(pesan, kontakList, attachment, aiPauseHours, label) {
    catatBlastPertama();
    kampanye = {
        id: "c" + Date.now(), message: pesan, total: kontakList.length,
        sent: 0, failed: 0, pending: kontakList.length, status: "running",
        antrean: kontakList, attachment: attachment || null,
        label: label || "", gagalBeruntun: 0, pauseReason: null,
    };
    if (aiPauseHours > 0) {
        const jeda = bacaJSON("ai_paused.json", {});
        const sampai = Date.now() + aiPauseHours * 3600000;
        for (const k of kontakList) jeda[k.number] = sampai;
        tulisJSON("ai_paused.json", jeda);
        catatLog("[blast] AI dijeda " + aiPauseHours + " jam untuk penerima blast.\n");
    }
    simpanKampanye();
    prosesKampanye();
    const { antrean, _proses, ...ringkas } = kampanye;
    return ringkas;
}

setInterval(() => {
    // Antrean yang menunggu jam aktif lanjut sendiri begitu masuk jam.
    if (kampanye && kampanye.status === "waiting_hours" && kampanye.antrean && kampanye.antrean.length
        && jamAktifBlast(bacaEnv()).aktif) {
        kampanye.status = "running";
        kampanye.pauseReason = null;
        simpanKampanye();
        catatLog("[blast] Masuk jam aktif, antrean dilanjutkan otomatis.\n");
        prosesKampanye();
    }
    const jadwal = bacaJSON("schedules.json", []);
    const sekarang = Date.now();
    let berubah = false;
    for (const j of jadwal) {
        if (j.enabled && j.at <= sekarang) {
            const kontak = bacaKontak().filter(k => k.optIn);
            if (kontak.length && (!kampanye || kampanye.status !== "running")) {
                mulaiKampanye(j.message, kontak);
                catatLog("[jadwal] Pesan terjadwal dijalankan.\n");
            }
            j.lastRun = sekarang;
            if (j.repeat === "daily") j.at += 86400000;
            else if (j.repeat === "weekly") j.at += 604800000;
            else j.enabled = false;
            berubah = true;
        }
    }
    if (berubah) tulisJSON("schedules.json", jadwal);
}, 15000);

function kirim(res, status, obj) {
    const body = JSON.stringify(obj);
    res.writeHead(status, { "Content-Type": "application/json", "Access-Control-Allow-Origin": "*" });
    res.end(body);
}

const server = http.createServer((req, res) => {
    const url = new URL(req.url, "http://127.0.0.1");
    let body = "";
    req.on("data", (c) => { body += c; if (body.length > 2000000) req.destroy(); });
    req.on("end", async () => {
        let data = {};
        try { data = body ? JSON.parse(body) : {}; } catch (e) {}
        const rute = `${req.method} ${url.pathname}`;
        try {
            switch (rute) {
                case "GET /status": {
                    const env = bacaEnv();
                    return kirim(res, 200, {
                        botRunning: !!bot, waConnected, pairingCode, qr: qrCode,
                        waNumber: env.WA_NUMBER || "", connectedAt,
                        totalMessages: bacaChats().length,
                    });
                }
                case "GET /chats":
                    return kirim(res, 200, { chats: bacaChats() });
                case "POST /start":
                    return kirim(res, 200, { ok: true, started: startBot() });
                case "POST /pairing":
                    pairingCode = null;
                    return kirim(res, 200, { ok: true, started: startBot() });
                case "POST /stop":
                    return kirim(res, 200, { ok: true, stopped: stopBot() });
                case "POST /restart": {
                    const wasRunning = !!bot;
                    stopBot();
                    setTimeout(startBot, wasRunning ? 1500 : 0);
                    return kirim(res, 200, { ok: true });
                }
                case "GET /log":
                    return kirim(res, 200, { log: logBuffer || bacaFile("bot.log").slice(-60000) });
                case "GET /prompt":
                    return kirim(res, 200, { text: bacaFile("prompt.txt") });
                case "PUT /prompt":
                    tulisFile("prompt.txt", String(data.text || ""));
                    return kirim(res, 200, { ok: true });
                case "GET /knowledge":
                    return kirim(res, 200, { text: bacaFile("knowledge.txt") });
                case "PUT /knowledge":
                    tulisFile("knowledge.txt", String(data.text || ""));
                    return kirim(res, 200, { ok: true });
                case "POST /knowledge/reindex": {
                    const chunks = bacaFile("knowledge.txt").split(/\n\s*\n/).filter(p => p.trim()).length;
                    fs.writeFileSync(path.join(DIR, "kb_index.json"), JSON.stringify({ chunks, at: Date.now() }));
                    return kirim(res, 200, { ok: true, chunks });
                }
                case "GET /knowledge/files": {
                    const files = fs.readdirSync(folderKB()).map(nama => ({
                        name: nama, size: fs.statSync(path.join(folderKB(), nama)).size,
                    }));
                    return kirim(res, 200, { files });
                }
                case "POST /knowledge/upload": {
                    const nama = path.basename(String(data.name || "dokumen.txt"));
                    const buffer = Buffer.from(String(data.base64 || ""), "base64");
                    fs.writeFileSync(path.join(folderKB(), nama), buffer);
                    return ekstrakTeks(nama, buffer).then(teks => {
                        const lama = bacaFile("knowledge.txt");
                        tulisFile("knowledge.txt", (lama ? lama.trimEnd() + "\n\n" : "") + "## " + nama + "\n" + teks + "\n");
                        kirim(res, 200, { ok: true, chars: teks.length });
                    }).catch(e => kirim(res, 500, { ok: false, error: "Gagal membaca file: " + e.message }));
                }
                case "DELETE /knowledge/files": {
                    const nama = path.basename(url.searchParams.get("name") || "");
                    try { fs.unlinkSync(path.join(folderKB(), nama)); } catch (e) {}
                    return kirim(res, 200, { ok: true });
                }
                case "GET /settings": {
                    const env = bacaEnv();
                    return kirim(res, 200, {
                        model: env.AI_MODEL || "google/gemini-2.5-flash-lite",
                        waNumber: env.WA_NUMBER || "",
                        hasApiKey: !!(env.AI_API_KEY || env.AI_GATEWAY_API_KEY),
                        provider: env.AI_PROVIDER || "vercel",
                        baseUrl: env.AI_BASE_URL || "https://ai-gateway.vercel.sh/v1",
                        ragMode: (env.RAG_MODE || "").toLowerCase() === "true",
                        maxTokens: parseInt(env.MAX_TOKENS || "500", 10) || 500,
                        blastDelayMin: parseInt(env.BLAST_DELAY_MIN || "20", 10) || 20,
                        blastDelayMax: parseInt(env.BLAST_DELAY_MAX || "60", 10) || 60,
                        blastDailyLimit: parseInt(env.BLAST_DAILY_LIMIT || "50", 10) || 50,
                        serviceHoursEnabled: (env.SERVICE_HOURS_ENABLED || "").toLowerCase() === "true",
                        serviceStart: env.SERVICE_START || "07:00",
                        serviceEnd: env.SERVICE_END || "21:00",
                        serviceMessage: env.SERVICE_MESSAGE || "Terima kasih sudah menghubungi kami. Saat ini di luar jam layanan, pesan Anda akan kami balas pada jam layanan berikutnya.",
                        warmupEnabled: String(env.WARMUP_ENABLED || "true").toLowerCase() !== "false",
                        blastActiveEnabled: String(env.BLAST_ACTIVE_ENABLED || "true").toLowerCase() !== "false",
                        blastStart: env.BLAST_START || "08:00",
                        blastEnd: env.BLAST_END || "20:00",
                    });
                }
                case "PUT /settings": {
                    const env = bacaEnv();
                    if (data.apiKey) env.AI_API_KEY = String(data.apiKey).trim();
                    if (data.provider) env.AI_PROVIDER = String(data.provider).trim();
                    if (data.baseUrl !== undefined) env.AI_BASE_URL = String(data.baseUrl).trim().replace(/\/+$/, "");
                    if (data.model) env.AI_MODEL = String(data.model).trim();
                    if (data.waNumber !== undefined) env.WA_NUMBER = String(data.waNumber).replace(/\D/g, "");
                    if (data.ragMode !== undefined) env.RAG_MODE = data.ragMode ? "true" : "false";
                    if (data.maxTokens !== undefined) env.MAX_TOKENS = String(parseInt(data.maxTokens, 10) || 500);
                    if (data.blastDelayMin !== undefined) env.BLAST_DELAY_MIN = String(Math.max(5, parseInt(data.blastDelayMin, 10) || 20));
                    if (data.blastDelayMax !== undefined) env.BLAST_DELAY_MAX = String(Math.max(5, parseInt(data.blastDelayMax, 10) || 60));
                    if (data.blastDailyLimit !== undefined) env.BLAST_DAILY_LIMIT = String(Math.max(1, parseInt(data.blastDailyLimit, 10) || 50));
                    if (data.serviceHoursEnabled !== undefined) env.SERVICE_HOURS_ENABLED = data.serviceHoursEnabled ? "true" : "false";
                    if (data.serviceStart) env.SERVICE_START = String(data.serviceStart);
                    if (data.serviceEnd) env.SERVICE_END = String(data.serviceEnd);
                    if (data.serviceMessage !== undefined) env.SERVICE_MESSAGE = String(data.serviceMessage).replace(/\n/g, "\\n");
                    if (data.warmupEnabled !== undefined) env.WARMUP_ENABLED = data.warmupEnabled ? "true" : "false";
                    if (data.blastActiveEnabled !== undefined) env.BLAST_ACTIVE_ENABLED = data.blastActiveEnabled ? "true" : "false";
                    if (data.blastStart !== undefined && keMenit(data.blastStart, -1) >= 0) env.BLAST_START = String(data.blastStart);
                    if (data.blastEnd !== undefined && keMenit(data.blastEnd, -1) >= 0) env.BLAST_END = String(data.blastEnd);
                    tulisEnv(env);
                    return kirim(res, 200, { ok: true });
                }
                case "GET /stats": {
                    const chats = bacaFile("chats.jsonl").split("\n").filter(Boolean)
                        .map(b => { try { return JSON.parse(b); } catch (e) { return null; } }).filter(Boolean);
                    const hariIni = new Date(); hariIni.setHours(0, 0, 0, 0);
                    const week = [];
                    for (let i = 6; i >= 0; i--) {
                        const awal = hariIni.getTime() - i * 86400000;
                        week.push(chats.filter(c => c.direction === "in" && c.time >= awal && c.time < awal + 86400000).length);
                    }
                    const hitung = {};
                    for (const c of chats) if (c.direction === "in") {
                        const k = String(c.text || "").trim().toLowerCase().slice(0, 80);
                        if (k) hitung[k] = (hitung[k] || 0) + 1;
                    }
                    const topQuestions = Object.entries(hitung).sort((a, b) => b[1] - a[1]).slice(0, 10)
                        .map(([text, count]) => ({ text, count }));
                    const belum = bacaFile("unanswered.jsonl").split("\n").filter(Boolean).length;
                    return kirim(res, 200, {
                        todayIn: chats.filter(c => c.direction === "in" && c.time >= hariIni.getTime()).length,
                        todayOut: chats.filter(c => c.direction === "out" && c.time >= hariIni.getTime()).length,
                        week, unanswered: belum,
                        contacts: bacaKontak().length, topQuestions,
                    });
                }
                case "GET /export/contacts": {
                    const baris = ["nama,nomor,grup,optin,label"];
                    for (const k of bacaKontak())
                        baris.push([k.name || "", k.number || "", k.group || "", k.optIn ? "ya" : "tidak", k.label || ""]
                            .map(x => '"' + String(x).replace(/"/g, '""') + '"').join(","));
                    res.writeHead(200, { "Content-Type": "text/csv; charset=utf-8" });
                    return res.end(baris.join("\n"));
                }
                case "GET /export/chats": {
                    const baris = ["waktu,nomor,arah,pesan"];
                    for (const b of bacaFile("chats.jsonl").split("\n").filter(Boolean)) {
                        try { const c = JSON.parse(b);
                            baris.push([new Date(c.time).toISOString(), c.from || "", c.direction || "", c.text || ""]
                                .map(x => '"' + String(x).replace(/"/g, '""') + '"').join(","));
                        } catch (e) {}
                    }
                    res.writeHead(200, { "Content-Type": "text/csv; charset=utf-8" });
                    return res.end(baris.join("\n"));
                }
                case "GET /menu":
                    return kirim(res, 200, { text: bacaFile("menu.txt") });
                case "PUT /menu":
                    tulisFile("menu.txt", String(data.text || ""));
                    return kirim(res, 200, { ok: true });
                case "GET /backup": {
                    const env = bacaEnv();
                    return kirim(res, 200, { backup: {
                        prompt: bacaFile("prompt.txt"), knowledge: bacaFile("knowledge.txt"),
                        menu: bacaFile("menu.txt"), contacts: bacaKontak(),
                        schedules: bacaJSON("schedules.json", []),
                        settings: { provider: env.AI_PROVIDER || "vercel", baseUrl: env.AI_BASE_URL || "", model: env.AI_MODEL || "", waNumber: env.WA_NUMBER || "" },
                    }});
                }
                case "POST /backup": {
                    const b = data.backup || {};
                    if (b.prompt !== undefined) tulisFile("prompt.txt", String(b.prompt));
                    if (b.knowledge !== undefined) tulisFile("knowledge.txt", String(b.knowledge));
                    if (b.menu !== undefined) tulisFile("menu.txt", String(b.menu));
                    if (Array.isArray(b.contacts)) tulisJSON("contacts.json", b.contacts.map(normalisasiKontak));
                    if (Array.isArray(b.schedules)) tulisJSON("schedules.json", b.schedules);
                    return kirim(res, 200, { ok: true });
                }
                case "POST /send": {
                    const nomor = String(data.to || "").replace(/\D/g, "");
                    if (!nomor || !data.text) return kirim(res, 400, { error: "Nomor dan teks wajib." });
                    if (data.pauseHours > 0) {
                        const jeda = bacaJSON("ai_paused.json", {});
                        jeda[nomor] = Date.now() + data.pauseHours * 3600000;
                        tulisJSON("ai_paused.json", jeda);
                    }
                    const ok = await kirimKeBot(nomor, String(data.text));
                    return kirim(res, 200, { ok });
                }
                case "POST /ai-pause": {
                    const nomor = String(data.number || "").replace(/\D/g, "");
                    const jeda = bacaJSON("ai_paused.json", {});
                    if (data.hours > 0) jeda[nomor] = Date.now() + data.hours * 3600000;
                    else delete jeda[nomor];
                    tulisJSON("ai_paused.json", jeda);
                    return kirim(res, 200, { ok: true, paused: jeda });
                }
                case "GET /ai-paused":
                    return kirim(res, 200, { paused: bacaJSON("ai_paused.json", {}) });
                case "GET /unanswered": {
                    const daftar = bacaFile("unanswered.jsonl").split("\n").filter(Boolean)
                        .map(b => { try { return JSON.parse(b); } catch (e) { return null; } }).filter(Boolean);
                    return kirim(res, 200, { unanswered: daftar.slice(-100).reverse() });
                }
                case "DELETE /unanswered": {
                    const ts = url.searchParams.get("ts");
                    const sisa = bacaFile("unanswered.jsonl").split("\n").filter(Boolean)
                        .filter(b => { try { return String(JSON.parse(b).ts) !== ts; } catch (e) { return false; } });
                    tulisFile("unanswered.jsonl", sisa.join("\n") + (sisa.length ? "\n" : ""));
                    return kirim(res, 200, { ok: true });
                }
                case "GET /templates":
                    return kirim(res, 200, { templates: bacaJSON("templates.json", []) });
                case "POST /templates": {
                    const daftar = bacaJSON("templates.json", []);
                    const baru = { id: "t" + Date.now(), name: String(data.name || "Template").trim(), text: String(data.text || "") };
                    daftar.push(baru); tulisJSON("templates.json", daftar);
                    return kirim(res, 200, { ok: true, template: baru });
                }
                case "DELETE /templates": {
                    const id = url.searchParams.get("id");
                    tulisJSON("templates.json", bacaJSON("templates.json", []).filter(t => t.id !== id));
                    return kirim(res, 200, { ok: true });
                }
                case "POST /simulate": {
                    const teks = String(data.text || "").trim();
                    const peta = {};
                    for (const baris of bacaFile("menu.txt").split("\n")) {
                        const i = baris.indexOf("=");
                        if (i > 0) peta[baris.slice(0, i).trim().toLowerCase()] = baris.slice(i + 1).trim().replace(/\\n/g, "\n");
                    }
                    if (peta[teks.toLowerCase()]) return kirim(res, 200, { reply: peta[teks.toLowerCase()] });
                    const env = bacaEnv();
                    const kunci = env.AI_API_KEY || env.AI_GATEWAY_API_KEY || "";
                    if (!kunci) return kirim(res, 200, { reply: "(Kunci API belum diisi di Pengaturan)" });
                    try {
                        const r = await fetch((env.AI_BASE_URL || "https://ai-gateway.vercel.sh/v1") + "/chat/completions", {
                            method: "POST",
                            headers: { "Content-Type": "application/json", Authorization: "Bearer " + kunci },
                            body: JSON.stringify({ model: env.AI_MODEL || "google/gemini-2.5-flash-lite",
                                max_tokens: Number(env.MAX_TOKENS) || 500,
                                messages: [
                                    { role: "system", content: bacaFile("prompt.txt") + "\n\nBASE KNOWLEDGE:\n" + bacaFile("knowledge.txt") },
                                    { role: "user", content: teks },
                                ] }),
                        });
                        const j = await r.json();
                        const reply = j.choices?.[0]?.message?.content || "(AI tidak memberi jawaban)";
                        return kirim(res, 200, { reply });
                    } catch (e) { return kirim(res, 200, { reply: "(Gagal menghubungi AI: " + e.message + ")" }); }
                }
                case "GET /contacts": {
                    let kontak = bacaKontak();
                    const label = (url.searchParams.get("label") || "").trim().toLowerCase();
                    if (label) kontak = kontak.filter(k => k.label.toLowerCase() === label);
                    return kirim(res, 200, { contacts: kontak });
                }
                case "POST /contacts": {
                    const kontak = bacaKontak();
                    const baru = {
                        id: "k" + Date.now() + Math.floor(Math.random() * 10000),
                        name: String(data.name || "").trim(),
                        number: String(data.number || "").replace(/\D/g, ""),
                        optIn: data.optIn !== false, group: String(data.group || "").trim(),
                        label: String(data.label || "").trim(),
                    };
                    kontak.push(baru);
                    tulisJSON("contacts.json", kontak);
                    return kirim(res, 200, { ok: true, contact: baru });
                }
                case "POST /contacts/import": {
                    // Format per baris: nama,nomor[,label]. Label juga
                    // bisa diberikan sekali untuk semua lewat data.label
                    // (kolom label per baris menang). Kontak lama yang
                    // nomornya sama tidak digandakan; labelnya diperbarui
                    // bila label baru diberikan.
                    const kontak = bacaKontak();
                    let added = 0, updated = 0;
                    for (const baris of String(data.text || "").split("\n")) {
                        const bersih = baris.trim();
                        if (!bersih) continue;
                        const bagian = bersih.split(/[,;\t]/).map(x => x.trim());
                        const nomor = (bagian.length > 1 ? bagian[1] : bagian[0]).replace(/\D/g, "");
                        if (nomor.length < 9) continue;
                        const labelBaris = String(bagian[2] || data.label || "").trim();
                        const lama = kontak.find(k => k.number === nomor);
                        if (lama) {
                            if (labelBaris && lama.label !== labelBaris) { lama.label = labelBaris; updated++; }
                            continue;
                        }
                        kontak.push({
                            id: "k" + Date.now() + added,
                            name: bagian.length > 1 ? bagian[0] : "",
                            number: nomor, optIn: true, group: String(data.group || "").trim(),
                            label: labelBaris,
                        });
                        added++;
                    }
                    tulisJSON("contacts.json", kontak);
                    return kirim(res, 200, { ok: true, added, updated });
                }
                case "PUT /contacts": {
                    const kontak = bacaKontak();
                    const target = kontak.find(k => k.id === data.id);
                    if (target && data.optIn !== undefined) target.optIn = !!data.optIn;
                    if (target && data.group !== undefined) target.group = String(data.group).trim();
                    if (target && data.name !== undefined) target.name = String(data.name).trim();
                    if (target && data.label !== undefined) target.label = String(data.label).trim();
                    tulisJSON("contacts.json", kontak);
                    return kirim(res, 200, { ok: true, contact: target || null });
                }
                case "DELETE /contacts": {
                    const id = url.searchParams.get("id");
                    tulisJSON("contacts.json", bacaKontak().filter(k => k.id !== id));
                    return kirim(res, 200, { ok: true });
                }
                case "POST /blast": {
                    // Penerima = kontak opt-in, disaring berurutan:
                    // label (data.label string, atau data.labels array =
                    // gabungan beberapa label) lalu contactIds. Bila
                    // keduanya diberikan hasilnya irisan (harus cocok
                    // dua-duanya), jadi tidak ada penerima tak sengaja.
                    let kontak = bacaKontak().filter(k => k.optIn);
                    const labelDiminta = (Array.isArray(data.labels) ? data.labels : [data.label])
                        .map(x => String(x || "").trim().toLowerCase()).filter(Boolean);
                    if (labelDiminta.length) {
                        kontak = kontak.filter(k => labelDiminta.includes(k.label.toLowerCase()));
                    }
                    if (Array.isArray(data.contactIds)) {
                        kontak = kontak.filter(k => data.contactIds.includes(k.id));
                    }
                    if (!kontak.length) return kirim(res, 400, { ok: false,
                        error: labelDiminta.length
                            ? `Tidak ada kontak opt-in berlabel "${labelDiminta.join(", ")}"`
                            : "Tidak ada kontak opt-in" });
                    return kirim(res, 200, { ok: true, campaign: mulaiKampanye(
                        String(data.message || ""), kontak, data.attachment || null,
                        Number(data.aiPauseHours) || 0, labelDiminta.join(", ")) });
                }
                case "POST /blast/file": {
                    const nama = path.basename(String(data.name || "dokumen"));
                    fs.mkdirSync(path.join(DIR, "blast_files"), { recursive: true });
                    fs.writeFileSync(path.join(DIR, "blast_files", nama), Buffer.from(String(data.base64 || ""), "base64"));
                    return kirim(res, 200, { ok: true, file: nama });
                }
                case "GET /blast": {
                    const warmup = infoWarmup(bacaEnv());
                    if (!kampanye) return kirim(res, 200, { campaign: null, warmup });
                    const { antrean, _proses, ...ringkas } = kampanye;
                    ringkas.pauseReason = kampanye.pauseReason || null;
                    ringkas.warmup = warmup;
                    return kirim(res, 200, { campaign: ringkas, warmup });
                }
                case "POST /blast/pause":
                    if (kampanye && ["running", "waiting_hours", "paused_auto"].includes(kampanye.status)) {
                        kampanye.status = "paused";
                        kampanye.pauseReason = "Dijeda manual oleh pengguna.";
                        simpanKampanye();
                    }
                    return kirim(res, 200, { ok: true });
                case "POST /blast/resume":
                    if (kampanye && (!kampanye.antrean || !kampanye.antrean.length)
                        && ["paused", "paused_auto", "waiting_hours"].includes(kampanye.status)) {
                        // Antrean sudah habis (mis. paused_auto tepat di
                        // penerima terakhir): kampanye dianggap selesai.
                        kampanye.status = "done";
                        kampanye.pending = 0;
                        kampanye.pauseReason = null;
                        simpanKampanye();
                    } else if (kampanye && kampanye.antrean && kampanye.antrean.length) {
                        // Lanjutkan manual mengosongkan hitungan gagal
                        // beruntun; bila masih di luar jam aktif, status
                        // kembali waiting_hours dengan alasannya.
                        kampanye.gagalBeruntun = 0;
                        kampanye.pauseReason = null;
                        kampanye.status = "running";
                        simpanKampanye(); prosesKampanye();
                    }
                    return kirim(res, 200, { ok: true });
                case "POST /blast/cancel":
                    if (kampanye) { kampanye.status = "cancelled"; kampanye.antrean = []; kampanye.pending = 0; kampanye.pauseReason = null; simpanKampanye(); }
                    return kirim(res, 200, { ok: true });
                case "GET /schedules":
                    return kirim(res, 200, { schedules: bacaJSON("schedules.json", []) });
                case "POST /schedules": {
                    const jadwal = bacaJSON("schedules.json", []);
                    const baru = {
                        id: "j" + Date.now(), message: String(data.message || ""),
                        at: Number(data.at) || Date.now(),
                        repeat: ["none", "daily", "weekly"].includes(data.repeat) ? data.repeat : "none",
                        enabled: true, lastRun: null,
                    };
                    jadwal.push(baru);
                    tulisJSON("schedules.json", jadwal);
                    return kirim(res, 200, { ok: true, schedule: baru });
                }
                case "DELETE /schedules": {
                    const id = url.searchParams.get("id");
                    tulisJSON("schedules.json", bacaJSON("schedules.json", []).filter(j => j.id !== id));
                    return kirim(res, 200, { ok: true });
                }
                default:
                    return kirim(res, 404, { ok: false, error: "rute tidak dikenal" });
            }
        } catch (e) {
            return kirim(res, 500, { ok: false, error: e.message });
        }
    });
});

server.listen(PORT, "127.0.0.1", () => {
    console.log(`Bot Manager jalan di http://127.0.0.1:${PORT}`);
});
