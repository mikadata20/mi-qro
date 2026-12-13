// Vercel Serverless Function: CORS-free Direct Audio Proxy for Practice Studio Web.
// Streams public HTTPS audio files (.mp3, .wav, .m4a, .ogg, EveryAyah, QuranCDN, etc.)
// up to 25 MB with SSRF protection against private/loopback networks.

const MAX_BYTES = 25 * 1024 * 1024; // 25 MB

function isPrivateHost(hostname) {
  const h = (hostname || '').toLowerCase().trim();
  if (!h || h === 'localhost' || h.endsWith('.local') || h.endsWith('.internal')) {
    return true;
  }
  if (/^127\.|^10\.|^192\.168\.|^169\.254\.|^0\./.test(h)) return true;
  if (/^172\.(1[6-9]|2\d|3[0-1])\./.test(h)) return true;
  if (h === '::1' || h.startsWith('fc') || h.startsWith('fd') || h.startsWith('fe80')) {
    return true;
  }
  return false;
}

export default async function handler(req, res) {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'GET, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type');
  res.setHeader('Cross-Origin-Resource-Policy', 'cross-origin');

  if (req.method === 'OPTIONS') {
    return res.status(204).end();
  }
  if (req.method !== 'GET') {
    return res.status(405).json({ error: 'Method not allowed' });
  }

  const rawUrl = typeof req.query?.url === 'string' ? req.query.url.trim() : '';
  if (!rawUrl) {
    return res.status(400).json({ error: 'Missing url parameter' });
  }

  let parsed;
  try {
    parsed = new URL(rawUrl);
  } catch {
    return res.status(400).json({ error: 'Invalid URL' });
  }

  if (parsed.protocol !== 'https:' && parsed.protocol !== 'http:') {
    return res.status(400).json({ error: 'Only http/https URLs are supported' });
  }
  if (isPrivateHost(parsed.hostname)) {
    return res.status(403).json({ error: 'Private network URLs are blocked' });
  }

  try {
    const upstream = await fetch(parsed.toString(), {
      redirect: 'follow',
      headers: {
        'User-Agent': 'MiQroStudio/1.3 (+https://mi-qro.vercel.app)',
        Accept: 'audio/*,video/*,*/*;q=0.8',
      },
    });

    if (!upstream.ok) {
      return res.status(upstream.status).json({
        error: `Upstream returned HTTP ${upstream.status}`,
      });
    }

    const contentLength = Number(upstream.headers.get('content-length') || '0');
    if (contentLength > MAX_BYTES) {
      return res.status(413).json({ error: 'Audio file exceeds 25 MB limit' });
    }

    const buf = Buffer.from(await upstream.arrayBuffer());
    if (buf.byteLength > MAX_BYTES) {
      return res.status(413).json({ error: 'Audio file exceeds 25 MB limit' });
    }

    const contentType =
        upstream.headers.get('content-type') || 'application/octet-stream';
    res.setHeader('Content-Type', contentType);
    res.setHeader('Content-Length', String(buf.byteLength));
    res.setHeader('Cache-Control', 'public, max-age=3600');
    return res.status(200).send(buf);
  } catch (err) {
    return res.status(502).json({
      error: `Failed to fetch audio: ${err?.message || 'network error'}`,
    });
  }
}
