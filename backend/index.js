// Mesin Bot WhatsApp generik.
// Yang membedakan bot ini untuk apa adalah prompt.txt (instruksi)
// dan knowledge.txt (base knowledge / sumber pengetahuan).
// Kedua file itu bebas diubah lewat aplikasi Bot WA Panel.
const { makeWASocket, useMultiFileAuthState, DisconnectReason, fetchLatestBaileysVersion } = require("@whiskeysockets/baileys");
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

async function tanyaAI(from, pertanyaan) {
    const env = bacaEnv();
    const apiKey = env.AI_API_KEY || env.AI_GATEWAY_API_KEY || "";
    if (!apiKey) return null;
    const model = env.AI_MODEL || "google/gemini-2.5-flash-lite";

    const now = Date.now();
    if (now - (terakhir.get(from) || 0) < 3000) return null;
    terakhir.set(from, now);

    const prompt = bacaFile("prompt.txt", "Anda adalah admin layanan informasi yang ramah dan sopan. Jawab singkat, jelas, dalam Bahasa Indonesia.");
    let knowledge = bacaFile("knowledge.txt", "");
    if ((env.RAG_MODE || "").toLowerCase() === "true") knowledge = ambilRelevan(knowledge, pertanyaan);

    const hist = riwayat.get(from) || [];
    const messages = [
        { role: "system", content: `${prompt}\n\nBASE KNOWLEDGE (sumber pengetahuan, jawab hanya dari sini; bila tidak ada, katakan jujur belum ada informasinya dan arahkan ke kontak yang tercantum):\n${knowledge}` },
        ...hist,
        { role: "user", content: pertanyaan },
    ];

    const base = (env.AI_BASE_URL || "https://ai-gateway.vercel.sh/v1").replace(/\/+$/, "");
    const endpoint = base.endsWith("/chat/completions") ? base : base + "/chat/completions";
    const res = await fetch(endpoint, {
        method: "POST",
        headers: { "Content-Type": "application/json", Authorization: `Bearer ${apiKey}` },
        body: JSON.stringify({ model, messages, max_tokens: parseInt(env.MAX_TOKENS || "500", 10) || 500 }),
    });
    if (!res.ok) throw new Error("AI provider HTTP " + res.status);
    const data = await res.json();
    const jawaban = data.choices?.[0]?.message?.content?.trim();
    if (!jawaban) throw new Error("AI kosong");

    hist.push({ role: "user", content: pertanyaan }, { role: "assistant", content: jawaban });
    riwayat.set(from, hist.slice(-12));
    simpanMemori();
    return jawaban;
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
        const m = messages[0];
        if (!m.message || m.key.fromMe) return;
        const from = m.key.remoteJid;
        if (from.endsWith("@g.us")) return; // grup diabaikan
        const text = (m.message?.conversation || m.message?.extendedTextMessage?.text || "").trim();
        if (!text) return;
        console.log(`Pesan masuk dari ${from.split("@")[0]}: ${text.slice(0, 80)}`);
        catatChat(from, "in", text);

        // Menu angka & kata kunci: jawaban pasti tanpa AI
        const menuTeks = bacaFile("menu.txt", "");
        const petaMenu = {};
        for (const baris of menuTeks.split("\n")) {
            const i = baris.indexOf("=");
            if (i > 0) petaMenu[baris.slice(0, i).trim().toLowerCase()] = baris.slice(i + 1).trim().replace(/\\n/g, "\n");
        }
        const kunci = text.trim().toLowerCase();
        if (petaMenu[kunci]) {
            await sock.sendMessage(from, { text: petaMenu[kunci] });
            catatChat(from, "out", petaMenu[kunci]);
            console.log(`Balasan menu terkirim ke ${from.split("@")[0]}`);
            return;
        }
        // Jam layanan: di luar jam, balas template sekali per nomor per hari
        if ((process.env.SERVICE_HOURS_ENABLED || "").toLowerCase() === "true") {
            const kini = new Date();
            const menit = kini.getHours() * 60 + kini.getMinutes();
            const keMenit = (t) => { const [j, m] = String(t || "0:0").split(":").map(Number); return j * 60 + (m || 0); };
            const mulai = keMenit(process.env.SERVICE_START || "07:00");
            const selesai = keMenit(process.env.SERVICE_END || "21:00");
            const diLuar = mulai <= selesai ? (menit < mulai || menit >= selesai) : (menit < mulai && menit >= selesai);
            if (diLuar) {
                const berkas = path.join(__dirname, "service_replied.json");
                let sudah = {};
                try { sudah = JSON.parse(fs.readFileSync(berkas, "utf8")); } catch (e) {}
                const kunciHari = from.split("@")[0] + ":" + kini.toDateString();
                if (!sudah[kunciHari]) {
                    sudah[kunciHari] = true;
                    try { fs.writeFileSync(berkas, JSON.stringify(sudah)); } catch (e) {}
                    const pesan = (process.env.SERVICE_MESSAGE || "Terima kasih, saat ini di luar jam layanan.").replace(/\\n/g, "\n");
                    await sock.sendMessage(from, { text: pesan });
                    catatChat(from, "out", pesan);
                }
                return;
            }
        }
        let jedaAI = false;
        try {
            const jeda = JSON.parse(fs.readFileSync(path.join(__dirname, "ai_paused.json"), "utf8"));
            jedaAI = (jeda[from.split("@")[0]] || 0) > Date.now();
        } catch (e) {}
        if (jedaAI) {
            console.log(`AI dijeda untuk ${from.split("@")[0]}, pesan diteruskan ke admin manual.`);
            return;
        }
        let reply = null;
        try {
            await sock.sendPresenceUpdate("composing", from);
            reply = await tanyaAI(from, text);
            await sock.sendPresenceUpdate("paused", from);
        } catch (e) {
            console.log("AI error:", e.message);
        }
        const takTerjawab = !reply || /tidak (tahu|memiliki|ada) (informasi|data)|belum (tahu|ada informasi)|maaf.*tidak/i.test(reply);
        if (takTerjawab) {
            try { fs.appendFileSync(path.join(__dirname, "unanswered.jsonl"),
                JSON.stringify({ ts: Date.now(), from: from.split("@")[0], text }) + "\n"); } catch (e) {}
        }
        if (!reply) {
            reply = "Assalamualaikum warahmatullahi wabarakatuh. Silakan sampaikan pertanyaan Anda, akan kami bantu jawab.";
        }
        await sock.sendMessage(from, { text: reply });
        console.log(`Balasan terkirim ke ${from.split("@")[0]}`);
        catatChat(from, "out", reply);
    });
}

startBot();
