// Mesin Bot WhatsApp generik.
// Yang membedakan bot ini untuk apa adalah prompt.txt (instruksi)
// dan knowledge.txt (base knowledge / sumber pengetahuan).
// Kedua file itu bebas diubah lewat aplikasi Bot WA Panel.
//
// v2.0.0: pesan gambar (vision), pesan suara (transkripsi), dan grup
// (hanya menjawab bila di-mention atau diawali kata kunci menu).
const { makeWASocket, useMultiFileAuthState, DisconnectReason, fetchLatestBaileysVersion, downloadMediaMessage } = require("@whiskeysockets/baileys");
const qrcode = require("qrcode-terminal");
const fs = require("fs");
const path = require("path");

function bacaEnv() {
    const env = {};
    try {
        for (const line of fs.readFileSync(path.join(__dirname, ".env"), "utf8").split("\n")) {
            const m = line.match(/^\s*([A-Z_]+)\s*=\s*(.+)\s*$/);
            if (m) env[m[1]] = m[2].replace(/^["']|["']$/g, "");
        }
    } catch (e) { /* .env belum ada */ }
    return env;
}

// Pengaturan dari file .env (diisi aplikasi) menang atas process.env.
function ambilPengaturan(nama, cadangan) {
    const env = bacaEnv();
    if (env[nama] !== undefined && env[nama] !== "") return env[nama];
    if (process.env[nama] !== undefined && process.env[nama] !== "") return process.env[nama];
    return cadangan;
}

function bacaFile(nama, cadangan) {
    try { return fs.readFileSync(path.join(__dirname, nama), "utf8").trim(); }
    catch (e) { return cadangan; }
}

function catatChat(from, direction, text) {
    try {
        fs.appendFileSync(path.join(__dirname, "chats.jsonl"),
            JSON.stringify({ time: Date.now(), from: from.split("@")[0], direction, text }) + "\n");
    } catch (e) {}
}

function catatTakTerjawab(nomorPengirim, text) {
    try {
        fs.appendFileSync(path.join(__dirname, "unanswered.jsonl"),
            JSON.stringify({ ts: Date.now(), from: nomorPengirim, text }) + "\n");
    } catch (e) {}
}

function ambilRelevan(knowledge, pertanyaan) {
    const kata = pertanyaan.toLowerCase().split(/[^a-z0-9]+/).filter(w => w.length > 3);
    const potongan = knowledge.split(/\n\s*\n/).map(p => p.trim()).filter(Boolean);
    if (!kata.length || potongan.length <= 3) return knowledge;
    const skor = potongan.map(p => {
        const rendah = p.toLowerCase();
        return { p, n: kata.reduce((a, w) => a + (rendah.includes(w) ? 1 : 0), 0) };
    }).sort((a, b) => b.n - a.n);
    const terpilih = skor.filter(x => x.n > 0).slice(0, 6).map(x => x.p);
    return terpilih.length ? terpilih.join("\n\n") : knowledge;
}

const riwayat = new Map();
// Ingatan persisten: riwayat per nomor disimpan ke memory.json agar
// tidak hilang saat bot/HP restart. Ringan: maks 6 pasang pesan per
// nomor, kedaluwarsa 30 hari, maks 500 nomor.
// Di grup kuncinya gabungan "jidGrup:nomorPengirim" agar riwayat
// tiap orang di grup yang sama tidak tercampur.
const berkasMemori = path.join(__dirname, "memory.json");
try {
    const tersimpan = JSON.parse(fs.readFileSync(berkasMemori, "utf8"));
    const batas = Date.now() - 30 * 86400000;
    for (const [nomor, data] of Object.entries(tersimpan)) {
        if (data && data.ts > batas && Array.isArray(data.hist)) riwayat.set(nomor, data.hist.slice(-12));
    }
    console.log(`Ingatan persisten dimuat: ${riwayat.size} nomor.`);
} catch (e) {}
let simpanMemoriTimer = null;
function simpanMemori() {
    clearTimeout(simpanMemoriTimer);
    simpanMemoriTimer = setTimeout(() => {
        try {
            const batas = Date.now() - 30 * 86400000;
            const keluar = {};
            for (const [nomor, hist] of [...riwayat.entries()].slice(-500)) {
                keluar[nomor] = { ts: Date.now(), hist: hist.slice(-12) };
            }
            fs.writeFileSync(berkasMemori, JSON.stringify(keluar));
        } catch (e) {}
    }, 2000);
}
const terakhir = new Map();

function alamatDasarAI(env) {
    return (env.AI_BASE_URL || "https://ai-gateway.vercel.sh/v1")
        .replace(/\/+$/, "").replace(/\/chat\/completions$/, "");
}

// kunciRiwayat: nomor/jid untuk chat pribadi, "jidGrup:nomor" untuk grup.
// gambarDataUri: opsional, "data:image/jpeg;base64,..." untuk pesan gambar.
// Riwayat yang disimpan hanya teksnya (gambar diganti penanda) agar
// memory.json tidak membengkak.
async function tanyaAI(kunciRiwayat, pertanyaan, gambarDataUri) {
    const env = bacaEnv();
    const apiKey = env.AI_API_KEY || env.AI_GATEWAY_API_KEY || "";
    if (!apiKey) return null;
    const model = env.AI_MODEL || "google/gemini-2.5-flash-lite";

    const now = Date.now();
    if (now - (terakhir.get(kunciRiwayat) || 0) < 3000) return null;
    terakhir.set(kunciRiwayat, now);

    const prompt = bacaFile("prompt.txt", "Anda adalah admin layanan informasi yang ramah dan sopan. Jawab singkat, jelas, dalam Bahasa Indonesia.");
    let knowledge = bacaFile("knowledge.txt", "");
    if ((env.RAG_MODE || "").toLowerCase() === "true") knowledge = ambilRelevan(knowledge, pertanyaan);

    const hist = riwayat.get(kunciRiwayat) || [];
    const isiPengguna = gambarDataUri
        ? [
            { type: "text", text: pertanyaan },
            { type: "image_url", image_url: { url: gambarDataUri } },
        ]
        : pertanyaan;
    const messages = [
        { role: "system", content: `${prompt}\n\nBASE KNOWLEDGE (sumber pengetahuan, jawab hanya dari sini; bila tidak ada, katakan jujur belum ada informasinya dan arahkan ke kontak yang tercantum):\n${knowledge}` },
        ...hist,
        { role: "user", content: isiPengguna },
    ];

    const endpoint = alamatDasarAI(env) + "/chat/completions";
    const res = await fetch(endpoint, {
        method: "POST",
        headers: { "Content-Type": "application/json", Authorization: `Bearer ${apiKey}` },
        body: JSON.stringify({ model, messages, max_tokens: parseInt(env.MAX_TOKENS || "500", 10) || 500 }),
    });
    if (!res.ok) throw new Error("AI provider HTTP " + res.status);
    const data = await res.json();
    const jawaban = data.choices?.[0]?.message?.content?.trim();
    if (!jawaban) throw new Error("AI kosong");

    const teksRiwayat = gambarDataUri ? `[Gambar] ${pertanyaan}` : pertanyaan;
    hist.push({ role: "user", content: teksRiwayat }, { role: "assistant", content: jawaban });
    riwayat.set(kunciRiwayat, hist.slice(-12));
    simpanMemori();
    return jawaban;
}

// Transkripsi pesan suara lewat endpoint OpenAI-compatible
// POST {base}/audio/transcriptions (multipart). Tidak semua provider
// mendukungnya (mis. Gemini/Vercel gateway bisa gagal) — kegagalan
// ditangani pemanggil dengan balasan sopan, bot tidak diam.
async function transkripsiSuara(buffer, mimetype) {
    const env = bacaEnv();
    const apiKey = env.AI_API_KEY || env.AI_GATEWAY_API_KEY || "";
    if (!apiKey) throw new Error("kunci API belum diisi");
    const model = env.TRANSCRIBE_MODEL || process.env.TRANSCRIBE_MODEL || "whisper-1";
    const ext = /mp4|m4a/.test(mimetype || "") ? "m4a"
        : /mpeg|mp3/.test(mimetype || "") ? "mp3"
        : /wav/.test(mimetype || "") ? "wav" : "ogg";
    const form = new FormData();
    form.append("file", new Blob([buffer], { type: mimetype || "audio/ogg" }), "suara." + ext);
    form.append("model", model);
    const res = await fetch(alamatDasarAI(env) + "/audio/transcriptions", {
        method: "POST",
        headers: { Authorization: `Bearer ${apiKey}` },
        body: form,
    });
    if (!res.ok) throw new Error("transkripsi HTTP " + res.status);
    const data = await res.json();
    const teks = String(data.text || "").trim();
    if (!teks) throw new Error("transkripsi kosong");
    return teks;
}

function petaMenu() {
    const peta = {};
    for (const baris of bacaFile("menu.txt", "").split("\n")) {
        const i = baris.indexOf("=");
        if (i > 0) peta[baris.slice(0, i).trim().toLowerCase()] = baris.slice(i + 1).trim().replace(/\\n/g, "\n");
    }
    return peta;
}

// Di grup pesan boleh diawali kata kunci menu (mis. "menu tolong"),
// di chat pribadi tetap harus sama persis seperti sebelumnya.
function jawabanMenu(text, longgar) {
    const peta = petaMenu();
    const kunci = text.trim().toLowerCase();
    if (peta[kunci]) return peta[kunci];
    if (longgar) {
        for (const k of Object.keys(peta).sort((a, b) => b.length - a.length)) {
            if (kunci.startsWith(k) && /[\s.,!?:;]/.test(kunci.charAt(k.length))) return peta[k];
        }
    }
    return null;
}

function diawaliKataMenu(text) {
    return jawabanMenu(text, true) !== null;
}

// Buka bungkus pesan ephemeral / sekali-lihat agar isinya terbaca.
function bukaPesan(pesan) {
    let isi = pesan;
    for (let i = 0; i < 3 && isi; i++) {
        const bungkus = isi.ephemeralMessage?.message
            || isi.viewOnceMessage?.message
            || isi.viewOnceMessageV2?.message
            || isi.documentWithCaptionMessage?.message;
        if (!bungkus) break;
        isi = bungkus;
    }
    return isi || {};
}

function nomorDariJid(jid) {
    return String(jid || "").split("@")[0].split(":")[0].replace(/\D/g, "");
}

let sockGlobal = null;
const readline = require("readline");
readline.createInterface({ input: process.stdin }).on("line", async (line) => {
    let cmd;
    try { cmd = JSON.parse(line); } catch (e) { return; }
    if ((cmd.type !== "send" && cmd.type !== "sendDoc") || !sockGlobal) {
        if (cmd.id) console.log("SEND_FAIL:" + cmd.id + ":bot belum siap");
        return;
    }
    const jid = String(cmd.to).replace(/\D/g, "") + "@s.whatsapp.net";
    try {
        await sockGlobal.sendPresenceUpdate("composing", jid);
        await new Promise(r => setTimeout(r, 1200 + Math.random() * 2000));
        if (cmd.type === "sendDoc" && cmd.filePath) {
            const buffer = fs.readFileSync(cmd.filePath);
            const ext = (cmd.fileName || "").split(".").pop().toLowerCase();
            if (["jpg", "jpeg", "png", "webp"].includes(ext)) {
                await sockGlobal.sendMessage(jid, { image: buffer, caption: cmd.text });
            } else {
                await sockGlobal.sendMessage(jid, {
                    document: buffer, fileName: cmd.fileName || "dokumen",
                    mimetype: cmd.mime || "application/octet-stream", caption: cmd.text,
                });
            }
        } else {
            await sockGlobal.sendMessage(jid, { text: cmd.text });
        }
        await sockGlobal.sendPresenceUpdate("paused", jid);
        catatChat(jid, "out", cmd.text);
        console.log("SEND_OK:" + cmd.id);
    } catch (e) {
        console.log("SEND_FAIL:" + cmd.id + ":" + (e && e.message ? e.message : e));
    }
});

async function startBot() {
    const { state, saveCreds } = await useMultiFileAuthState(path.join(__dirname, "auth_info"));
    const { version } = await fetchLatestBaileysVersion();
    const sock = makeWASocket({ version, auth: state });
    sockGlobal = sock;
    sock.ev.on("creds.update", saveCreds);

    const env = bacaEnv();
    if (!sock.authState.creds.registered && env.WA_NUMBER) {
        setTimeout(async () => {
            try {
                const code = await sock.requestPairingCode(env.WA_NUMBER.replace(/\D/g, ""));
                console.log("PAIRING_CODE:" + code);
            } catch (e) {
                console.log("PAIRING_CODE_ERROR:" + (e && e.message ? e.message : e));
            }
        }, 3000);
    }

    sock.ev.on("connection.update", (update) => {
        const { connection, lastDisconnect, qr } = update;
        if (qr) {
            console.log("QR_CODE:" + qr);
            if (!env.WA_NUMBER) qrcode.generate(qr, { small: true });
        }
        if (connection === "close") {
            const loggedOut = lastDisconnect?.error?.output?.statusCode === DisconnectReason.loggedOut;
            console.log(loggedOut ? "WA_LOGGED_OUT" : "WA_DISCONNECTED");
            if (!loggedOut) startBot();
        } else if (connection === "open") {
            console.log("WA_CONNECTED");
            console.log("✅ Bot tersambung ke WhatsApp.");
        }
    });

    sock.ev.on("messages.upsert", async ({ messages }) => {
        try {
            await tanganiPesan(sock, messages[0]);
        } catch (e) {
            console.log("Gagal menangani pesan:", e && e.message ? e.message : e);
        }
    });
}

async function tanganiPesan(sock, m) {
    if (!m || !m.message || m.key.fromMe) return;
    const from = m.key.remoteJid;
    if (!from || from === "status@broadcast") return;
    const diGrup = from.endsWith("@g.us");
    const pengirimJid = diGrup ? (m.key.participant || "") : from;
    const nomorPengirim = nomorDariJid(pengirimJid);
    if (!nomorPengirim) return;

    const isi = bukaPesan(m.message);
    const gambar = isi.imageMessage || null;
    const suara = isi.audioMessage || null;
    let text = (isi.conversation || isi.extendedTextMessage?.text || gambar?.caption || "").trim();
    const konteks = isi.extendedTextMessage?.contextInfo
        || gambar?.contextInfo || suara?.contextInfo || {};
    const disebut = Array.isArray(konteks.mentionedJid) ? konteks.mentionedJid : [];

    // Nomor bot dari sesi WA dan/atau WA_NUMBER di .env.
    const nomorBot = new Set();
    for (const calon of [sock.user?.id, sock.user?.lid, bacaEnv().WA_NUMBER]) {
        const n = nomorDariJid(calon);
        if (n) nomorBot.add(n);
    }
    const botDiMention = disebut.some(jid => nomorBot.has(nomorDariJid(jid)));

    // Di grup: hanya menjawab bila bot di-mention atau pesan diawali
    // kata kunci menu. Selain itu diam total (tidak dicatat, tidak
    // diunduh medianya) agar bot tidak berisik di grup.
    if (diGrup && !botDiMention && !diawaliKataMenu(text)) return;

    // Buang token mention "@62812..." dari teks sebelum diproses.
    if (botDiMention) {
        for (const n of nomorBot) text = text.replace(new RegExp("@" + n + "\\b", "g"), " ");
        text = text.replace(/\s+/g, " ").trim();
    }

    const kunciRiwayat = diGrup ? `${from}:${nomorPengirim}` : from;

    async function balas(teks, sebutPengirim) {
        const isiBalasan = diGrup && sebutPengirim ? `@${nomorPengirim} ${teks}` : teks;
        const opsi = diGrup && sebutPengirim ? { mentions: [pengirimJid] } : {};
        await sock.sendMessage(from, { text: isiBalasan, ...opsi });
        catatChat(pengirimJid, "out", teks);
    }

    const labelMasuk = gambar ? `[Gambar] ${text}`.trim()
        : suara ? "[Pesan suara]" : text;
    console.log(`Pesan masuk dari ${nomorPengirim}${diGrup ? " (grup)" : ""}: ${labelMasuk.slice(0, 80)}`);
    catatChat(pengirimJid, "in", labelMasuk);

    // Menu angka & kata kunci: jawaban pasti tanpa AI.
    // (Pesan suara dicek menunya setelah ditranskripsi di bawah.)
    if (!suara) {
        const menu = jawabanMenu(text, diGrup);
        if (menu) {
            await balas(menu, false);
            console.log(`Balasan menu terkirim ke ${nomorPengirim}`);
            return;
        }
    }

    // Jam layanan: di luar jam, balas template sekali per nomor per hari.
    if ((ambilPengaturan("SERVICE_HOURS_ENABLED", "")).toLowerCase() === "true") {
        const kini = new Date();
        const menit = kini.getHours() * 60 + kini.getMinutes();
        const keMenit = (t) => { const [j, mm] = String(t || "0:0").split(":").map(Number); return j * 60 + (mm || 0); };
        const mulai = keMenit(ambilPengaturan("SERVICE_START", "07:00"));
        const selesai = keMenit(ambilPengaturan("SERVICE_END", "21:00"));
        const diLuar = mulai <= selesai ? (menit < mulai || menit >= selesai) : (menit < mulai && menit >= selesai);
        if (diLuar) {
            const berkas = path.join(__dirname, "service_replied.json");
            let sudah = {};
            try { sudah = JSON.parse(fs.readFileSync(berkas, "utf8")); } catch (e) {}
            const kunciHari = nomorPengirim + ":" + kini.toDateString();
            if (!sudah[kunciHari]) {
                sudah[kunciHari] = true;
                try { fs.writeFileSync(berkas, JSON.stringify(sudah)); } catch (e) {}
                const pesan = (ambilPengaturan("SERVICE_MESSAGE",
                    "Terima kasih, saat ini di luar jam layanan.")).replace(/\\n/g, "\n");
                await balas(pesan, diGrup);
            }
            return;
        }
    }

    // AI dijeda (mis. setelah blast / dibalas manual): seperti pesan
    // teks, bot diam dan admin yang menangani.
    let jedaAI = false;
    try {
        const jeda = JSON.parse(fs.readFileSync(path.join(__dirname, "ai_paused.json"), "utf8"));
        jedaAI = (jeda[nomorPengirim] || 0) > Date.now();
    } catch (e) {}
    if (jedaAI) {
        console.log(`AI dijeda untuk ${nomorPengirim}, pesan diteruskan ke admin manual.`);
        return;
    }

    // Pesan suara: unduh lalu transkripsi; teks hasilnya diproses
    // seperti pesan biasa. Gagal -> tetap membalas, minta ditulis.
    if (suara) {
        let hasilSuara = null;
        try {
            await sock.sendPresenceUpdate("composing", from);
            const buffer = await downloadMediaMessage(m, "buffer", {});
            hasilSuara = await transkripsiSuara(buffer, suara.mimetype);
        } catch (e) {
            console.log("Transkripsi suara gagal:", e && e.message ? e.message : e);
        } finally {
            try { await sock.sendPresenceUpdate("paused", from); } catch (e) {}
        }
        if (!hasilSuara) {
            catatTakTerjawab(nomorPengirim, "[Pesan suara]");
            await balas("Assalamualaikum warahmatullahi wabarakatuh. Mohon maaf, pesan suara Anda belum bisa kami dengar secara otomatis. Silakan tuliskan pertanyaannya, akan kami bantu jawab.", diGrup);
            return;
        }
        text = hasilSuara;
        catatChat(pengirimJid, "in", `[Suara] ${text}`);
        const menuSuara = jawabanMenu(text, diGrup);
        if (menuSuara) {
            await balas(menuSuara, false);
            return;
        }
    }

    // Pesan gambar: unduh, kirim ke AI sebagai image_url base64
    // beserta caption/pertanyaannya. Gagal atau model tidak mendukung
    // gambar -> tetap membalas sopan dan dicatat belum terjawab.
    if (gambar) {
        const pertanyaan = text || "Tolong jelaskan isi gambar ini dan jawab sesuai informasi yang tersedia.";
        let reply = null;
        try {
            await sock.sendPresenceUpdate("composing", from);
            const buffer = await downloadMediaMessage(m, "buffer", {});
            if (!buffer || buffer.length > 8 * 1024 * 1024) throw new Error("gambar terlalu besar");
            const mime = gambar.mimetype || "image/jpeg";
            const dataUri = `data:${mime};base64,${buffer.toString("base64")}`;
            reply = await tanyaAI(kunciRiwayat, pertanyaan, dataUri);
        } catch (e) {
            console.log("AI gambar error:", e && e.message ? e.message : e);
        } finally {
            try { await sock.sendPresenceUpdate("paused", from); } catch (e) {}
        }
        if (!reply) {
            catatTakTerjawab(nomorPengirim, `[Gambar] ${text}`.trim());
            await balas("Assalamualaikum warahmatullahi wabarakatuh. Terima kasih, gambar Anda sudah kami terima dan akan kami teruskan kepada admin untuk ditindaklanjuti.", diGrup);
            return;
        }
        if (/tidak (tahu|memiliki|ada) (informasi|data)|belum (tahu|ada informasi)|maaf.*tidak/i.test(reply)) {
            catatTakTerjawab(nomorPengirim, `[Gambar] ${text}`.trim());
        }
        await balas(reply, diGrup);
        console.log(`Balasan gambar terkirim ke ${nomorPengirim}`);
        return;
    }

    if (!text) {
        // Bot hanya di-mention tanpa pertanyaan: undang bertanya.
        // Jenis pesan lain (stiker, lokasi, dokumen, dsb.) tetap
        // diabaikan seperti sebelumnya.
        if (botDiMention) {
            await balas("Assalamualaikum warahmatullahi wabarakatuh. Silakan sampaikan pertanyaan Anda, akan kami bantu jawab.", diGrup);
        }
        return;
    }

    let reply = null;
    try {
        await sock.sendPresenceUpdate("composing", from);
        reply = await tanyaAI(kunciRiwayat, text);
        await sock.sendPresenceUpdate("paused", from);
    } catch (e) {
        console.log("AI error:", e.message);
    }
    const takTerjawab = !reply || /tidak (tahu|memiliki|ada) (informasi|data)|belum (tahu|ada informasi)|maaf.*tidak/i.test(reply);
    if (takTerjawab) catatTakTerjawab(nomorPengirim, text);
    if (!reply) {
        reply = "Assalamualaikum warahmatullahi wabarakatuh. Silakan sampaikan pertanyaan Anda, akan kami bantu jawab.";
    }
    await balas(reply, diGrup);
    console.log(`Balasan terkirim ke ${nomorPengirim}`);
}

startBot();
