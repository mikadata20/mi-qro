// Vercel Serverless Function: Best-effort 1-Click YouTube Audio Extractor.
// Priority 1: Optional self-hosted Cobalt/yt-dlp endpoint via process.env.YT_EXTRACTOR_URL
// Priority 2: Public Piped / Invidious audio-only stream resolvers
// Always returns CORS-safe audio bytes (<= 25 MB) or a structured JSON fallback hint.

const MAX_BYTES = 25 * 1024 * 1024;

const PIPED_INSTANCES = [
  'https://pipedapi.kavin.rocks',
  'https://pipedapi.adminforge.de',
  'https://api.piped.private.coffee',
];

const INVIDIOUS_INSTANCES = [
  'https://inv.nadeko.net',
  'https://invidious.nerdvpn.de',
  'https://yt.artemislena.eu',
];

async function fetchWithTimeout(url, options = {}, timeoutMs = 8000) {
  const ctrl = new AbortController();
  const t = setTimeout(() => ctrl.abort(), timeoutMs);
  try {
    return await fetch(url, { ...options, signal: ctrl.signal });
  } finally {
    clearTimeout(t);
  }
}

async function resolveAudioStreamUrl(videoId) {
  // 1. Optional self-hosted Cobalt / yt-dlp API
  const customApi = (process.env.YT_EXTRACTOR_URL || '').trim();
  if (customApi) {
    try {
      const r = await fetchWithTimeout(
        customApi,
        {
          method: 'POST',
          headers: {
            'Content-Type': 'application/json',
            Accept: 'application/json',
          },
          body: JSON.stringify({
            url: `https://www.youtube.com/watch?v=${videoId}`,
            downloadMode: 'audio',
            audioFormat: 'mp3',
          }),
        },
        12000,
      );
      if (r.ok) {
        const data = await r.json();
        if (typeof data?.url === 'string' && data.url.startsWith('http')) {
          return { url: data.url, title: data.filename || `YouTube_${videoId}` };
        }
      }
    } catch (_) {}
  }

  // 2. Public Piped audio-only streams
  for (const base of PIPED_INSTANCES) {
    try {
      const r = await fetchWithTimeout(
        `${base}/streams/${videoId}`,
        { headers: { Accept: 'application/json' } },
        6500,
      );
      if (!r.ok) continue;
      const data = await r.json();
      const streams = Array.isArray(data?.audioStreams) ? data.audioStreams : [];
      const sorted = streams
        .filter((s) => typeof s?.url === 'string' && s.url.startsWith('http'))
        .sort((a, b) => (b.bitrate || 0) - (a.bitrate || 0));
      const m4a = sorted.find((s) => String(s.mimeType || '').includes('mp4'));
      const pick = m4a || sorted[0];
      if (pick?.url) {
        return { url: pick.url, title: data.title || `YouTube_${videoId}` };
      }
    } catch (_) {}
  }

  // 3. Public Invidious audio-only streams
  for (const base of INVIDIOUS_INSTANCES) {
    try {
      const r = await fetchWithTimeout(
        `${base}/api/v1/videos/${videoId}?fields=title,adaptiveFormats`,
        { headers: { Accept: 'application/json' } },
        6500,
      );
      if (!r.ok) continue;
      const data = await r.json();
      const formats = Array.isArray(data?.adaptiveFormats)
        ? data.adaptiveFormats
        : [];
      const audioOnly = formats
        .filter(
          (f) =>
            typeof f?.url === 'string' &&
            f.url.startsWith('http') &&
            String(f.type || '').startsWith('audio/'),
        )
        .sort((a, b) => Number(b.bitrate || 0) - Number(a.bitrate || 0));
      const m4a = audioOnly.find((f) => String(f.type || '').includes('mp4'));
      const pick = m4a || audioOnly[0];
      if (pick?.url) {
        return { url: pick.url, title: data.title || `YouTube_${videoId}` };
      }
    } catch (_) {}
  }

  return null;
}

export default async function handler(req, res) {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'GET, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type');
  res.setHeader('Cross-Origin-Resource-Policy', 'cross-origin');

  if (req.method === 'OPTIONS') return res.status(204).end();
  if (req.method !== 'GET') {
    return res.status(405).json({ error: 'Method not allowed' });
  }

  const videoId = typeof req.query?.id === 'string' ? req.query.id.trim() : '';
  if (!/^[A-Za-z0-9_-]{11}$/.test(videoId)) {
    return res.status(400).json({ error: 'Invalid YouTube video ID' });
  }

  const resolved = await resolveAudioStreamUrl(videoId);
  if (!resolved) {
    return res.status(502).json({
      error:
        'YouTube memblokir ekstraksi otomatis dari server cloud. Gunakan tombol "Tangkap Audio Tab" (anti-blokir).',
      fallback: 'tab_capture',
    });
  }

  try {
    const upstream = await fetchWithTimeout(
      resolved.url,
      {
        redirect: 'follow',
        headers: {
          'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)',
          Accept: 'audio/*,*/*;q=0.8',
        },
      },
      25000,
    );
    if (!upstream.ok) {
      return res.status(502).json({
        error: `Stream upstream HTTP ${upstream.status}`,
        fallback: 'tab_capture',
      });
    }
    const buf = Buffer.from(await upstream.arrayBuffer());
    if (buf.byteLength === 0 || buf.byteLength > MAX_BYTES) {
      return res.status(413).json({
        error: 'Audio size out of range (max 25 MB)',
        fallback: 'tab_capture',
      });
    }
    const contentType = upstream.headers.get('content-type') || 'audio/mp4';
    res.setHeader('Content-Type', contentType);
    res.setHeader('Content-Length', String(buf.byteLength));
    res.setHeader(
      'X-Audio-Title',
      encodeURIComponent(String(resolved.title || videoId).slice(0, 80)),
    );
    res.setHeader('Cache-Control', 'public, max-age=1800');
    return res.status(200).send(buf);
  } catch (err) {
    return res.status(502).json({
      error: err?.message || 'Failed to download stream',
      fallback: 'tab_capture',
    });
  }
}
