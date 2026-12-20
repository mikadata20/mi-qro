// Vercel Serverless Function: Short Spoken Surah & Ayah Speech-to-Text fallback
// Used ONLY on browsers that lack native Web Speech API (e.g., Chrome iOS WKWebView / Firefox).
// Priority cascade:
//   1. Cloudflare Workers AI (@cf/openai/whisper) -> CF_ACCOUNT_ID + CF_API_TOKEN
//   2. Google Gemini Flash (gemini-2.0-flash)     -> GEMINI_API_KEY
//   3. Groq Whisper (whisper-large-v3-turbo)      -> GROQ_API_KEY

async function tryCloudflareWhisper(audioBuffer) {
  const accountId = (process.env.CF_ACCOUNT_ID || '').trim();
  const token = (process.env.CF_API_TOKEN || '').trim();
  if (!accountId || !token) return null;

  const url = `https://api.cloudflare.com/client/v4/accounts/${accountId}/ai/run/@cf/openai/whisper`;
  const resp = await fetch(url, {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${token}`,
      'Content-Type': 'application/octet-stream',
    },
    body: audioBuffer,
    signal: AbortSignal.timeout(15000),
  });
  if (!resp.ok) return null;
  const data = await resp.json();
  const text = (data?.result?.text || data?.text || '').trim();
  return text || null;
}

async function tryGeminiAudioStt(audioBase64, mimeType, locale) {
  const key = (process.env.GEMINI_API_KEY || '').trim();
  if (!key) return null;

  const cleanMime = (mimeType || 'audio/webm').split(';')[0].trim();
  const url = `https://generativelanguage.googleapis.com/v1beta/models/gemini-2.0-flash:generateContent?key=${encodeURIComponent(key)}`;
  const prompt =
    locale && locale.startsWith('en')
      ? 'Transcribe the spoken Quran Surah name and Ayah/Juz/Page number concisely as plain text (e.g. "Al-Baqarah ayah 255", "Yasin 12", "Juz 30"). Output ONLY the transcription.'
      : 'Transkrip ucapan nama Surah Al-Quran dan nomor Ayat/Juz/Halaman secara singkat sebagai teks biasa (mis. "Al-Baqarah ayat 255", "Yasin ayat 12", "Juz 30"). Keluarkan HANYA teks transkripnya.';

  const resp = await fetch(url, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({
      contents: [
        {
          parts: [
            { text: prompt },
            { inline_data: { mime_type: cleanMime, data: audioBase64 } },
          ],
        },
      ],
      generationConfig: { temperature: 0.0, maxOutputTokens: 64 },
    }),
    signal: AbortSignal.timeout(15000),
  });
  if (!resp.ok) return null;
  const data = await resp.json();
  const text = (data?.candidates?.[0]?.content?.parts?.[0]?.text || '')
    .replace(/[\r\n"]+/g, ' ')
    .trim();
  return text || null;
}

async function tryGroqWhisper(audioBuffer, mimeType, locale) {
  const key = (process.env.GROQ_API_KEY || '').trim();
  if (!key) return null;

  const cleanMime = (mimeType || 'audio/webm').split(';')[0].trim();
  const ext = cleanMime.includes('mp4') ? 'm4a' : 'webm';
  const form = new FormData();
  form.append('file', new Blob([audioBuffer], { type: cleanMime }), `cmd.${ext}`);
  form.append('model', 'whisper-large-v3-turbo');
  form.append('language', (locale || 'id').split('-')[0]);
  form.append('prompt', 'Al-Fatihah, Al-Baqarah ayat 255, Yasin ayat 12, Al-Kahfi, Al-Mulk, Al-Waqiah, Juz 30');

  const resp = await fetch('https://api.groq.com/openai/v1/audio/transcriptions', {
    method: 'POST',
    headers: { Authorization: `Bearer ${key}` },
    body: form,
    signal: AbortSignal.timeout(15000),
  });
  if (!resp.ok) return null;
  const data = await resp.json();
  const text = (data?.text || '').trim();
  return text || null;
}

export default async function handler(req, res) {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'POST, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type');

  if (req.method === 'OPTIONS') {
    res.status(204).end();
    return;
  }
  if (req.method !== 'POST') {
    res.status(405).json({ ok: false, error: 'method_not_allowed' });
    return;
  }

  try {
    const body = typeof req.body === 'string' ? JSON.parse(req.body) : req.body || {};
    const audioBase64 = (body.audioBase64 || '').trim();
    const mimeType = (body.mimeType || 'audio/webm').trim();
    const locale = (body.locale || 'id-ID').trim();

    if (!audioBase64) {
      res.status(400).json({ ok: false, error: 'empty_audio' });
      return;
    }

    const audioBuffer = Buffer.from(audioBase64, 'base64');
    if (audioBuffer.length > 2 * 1024 * 1024) {
      res.status(413).json({ ok: false, error: 'audio_too_large' });
      return;
    }

    let text = null;
    const hasAnyKey = Boolean(
      (process.env.CF_ACCOUNT_ID && process.env.CF_API_TOKEN) ||
        process.env.GEMINI_API_KEY ||
        process.env.GROQ_API_KEY
    );

    if (!hasAnyKey) {
      res.status(503).json({ ok: false, error: 'no_stt_provider' });
      return;
    }

    text = await tryGeminiAudioStt(audioBase64, mimeType, locale);
    if (!text) text = await tryCloudflareWhisper(audioBuffer);
    if (!text) text = await tryGroqWhisper(audioBuffer, mimeType, locale);

    if (!text) {
      res.status(200).json({ ok: false, text: '', candidates: [] });
      return;
    }

    res.status(200).json({
      ok: true,
      text,
      candidates: [text],
    });
  } catch (err) {
    res.status(500).json({ ok: false, error: String(err?.message || 'stt_error') });
  }
}
