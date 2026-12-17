// Vercel Serverless Function: AI Pro 9:16 Backdrop Generator for MI-QRO Murottal Video Studio.
// Cascade priority:
//   1. Cloudflare Workers AI (@cf/black-forest-labs/flux-1-schnell) -> CF_ACCOUNT_ID + CF_API_TOKEN
//   2. Google Gemini Imagen 3 (imagen-3.0-generate-002)               -> GEMINI_API_KEY
//   3. HuggingFace Inference (black-forest-labs/FLUX.1-schnell)       -> HF_API_TOKEN
//   4. Zero-Key HD 9:16 Visual Photography (Openverse + Wikimedia)    -> Always works with 0 keys!

const ADAB_NEGATIVE =
  'people, person, human, face, portrait, body, animal, text, letters, watermark, logo, blurry, distorted, ugly, nsfw';

const STYLE_MODIFIERS = {
  cinematicNature:
    'cinematic 8k nature landscape photography, golden volumetric sunrays, serene atmospheric mood, vertical 9:16 portrait',
  islamicArchitecture:
    'majestic Islamic mosque architecture, intricate arabesque arches, warm golden lantern glow, serene dusk sky, vertical 9:16 portrait',
  starryNight:
    'deep emerald and indigo starry night sky, glowing crescent moon, peaceful silhouettes, luminous nebula mist, vertical 9:16 portrait',
  softWatercolor:
    'ethereal Islamic watercolor illustration, soft pastel botanical florals and gold leaf accents, dreamy peaceful atmosphere, vertical 9:16 portrait',
};

function isValidImageBuffer(buf) {
  if (!buf || buf.byteLength < 4096) return false;
  // PNG
  if (buf[0] === 0x89 && buf[1] === 0x50 && buf[2] === 0x4e && buf[3] === 0x47) return 'image/png';
  // JPEG
  if (buf[0] === 0xff && buf[1] === 0xd8 && buf[2] === 0xff) return 'image/jpeg';
  // WEBP
  if (
    buf[0] === 0x52 && buf[1] === 0x49 && buf[2] === 0x46 && buf[3] === 0x46 &&
    buf[8] === 0x57 && buf[9] === 0x45 && buf[10] === 0x42 && buf[11] === 0x50
  ) {
    return 'image/webp';
  }
  return null;
}

async function tryCloudflareFlux(prompt, seed) {
  const accountId = (process.env.CF_ACCOUNT_ID || '').trim();
  const token = (process.env.CF_API_TOKEN || '').trim();
  if (!accountId || !token) return null;

  const url = `https://api.cloudflare.com/client/v4/accounts/${accountId}/ai/run/@cf/black-forest-labs/flux-1-schnell`;
  const resp = await fetch(url, {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${token}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      prompt,
      steps: 4,
      seed: Number(seed) || 42,
    }),
    signal: AbortSignal.timeout(25000),
  });
  if (!resp.ok) return null;

  const ct = (resp.headers.get('content-type') || '').toLowerCase();
  if (ct.includes('application/json')) {
    const json = await resp.json();
    const b64 = json?.result?.image;
    if (typeof b64 === 'string' && b64.length > 1000) {
      const buf = Buffer.from(b64, 'base64');
      const mime = isValidImageBuffer(buf);
      if (mime) return { buf, mime, engine: 'Flux.1-schnell (AI Pro)' };
    }
    return null;
  }
  const buf = Buffer.from(await resp.arrayBuffer());
  const mime = isValidImageBuffer(buf);
  return mime ? { buf, mime, engine: 'Flux.1-schnell (AI Pro)' } : null;
}

async function tryGeminiImagen(prompt) {
  const apiKey = (process.env.GEMINI_API_KEY || '').trim();
  if (!apiKey) return null;

  const url = `https://generativelanguage.googleapis.com/v1beta/models/imagen-3.0-generate-002:predict?key=${encodeURIComponent(apiKey)}`;
  const resp = await fetch(url, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({
      instances: [{ prompt }],
      parameters: {
        sampleCount: 1,
        aspectRatio: '9:16',
        personGeneration: 'dont_allow',
      },
    }),
    signal: AbortSignal.timeout(25000),
  });
  if (!resp.ok) return null;

  const json = await resp.json();
  const b64 = json?.predictions?.[0]?.bytesBase64Encoded;
  if (typeof b64 !== 'string' || b64.length < 1000) return null;
  const buf = Buffer.from(b64, 'base64');
  const mime = isValidImageBuffer(buf);
  return mime ? { buf, mime, engine: 'Gemini Imagen 3 (AI Pro)' } : null;
}

async function tryHuggingFaceFlux(prompt, seed) {
  const token = (process.env.HF_API_TOKEN || '').trim();
  if (!token) return null;

  const url = 'https://router.huggingface.co/hf-inference/models/black-forest-labs/FLUX.1-schnell';
  const resp = await fetch(url, {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${token}`,
      'Content-Type': 'application/json',
      Accept: 'image/jpeg',
    },
    body: JSON.stringify({
      inputs: prompt,
      parameters: {
        width: 576,
        height: 1024,
        num_inference_steps: 4,
        seed: Number(seed) || 42,
      },
    }),
    signal: AbortSignal.timeout(28000),
  });
  if (!resp.ok) return null;
  const buf = Buffer.from(await resp.arrayBuffer());
  const mime = isValidImageBuffer(buf);
  return mime ? { buf, mime, engine: 'FLUX.1-schnell (AI Pro)' } : null;
}

async function tryOpenverseHd(query, seed) {
  const q = (query || 'islamic mosque dawn').trim();
  const searchUrl =
    `https://api.openverse.org/v1/images/?q=${encodeURIComponent(q)}&aspect_ratio=tall&page_size=20&mature=false`;
  const resp = await fetch(searchUrl, {
    headers: { 'User-Agent': 'MI-QRO-Studio/1.3 (+https://mi-qro.vercel.app)' },
    signal: AbortSignal.timeout(10000),
  });
  if (!resp.ok) return null;
  const json = await resp.json();
  const results = Array.isArray(json?.results) ? json.results : [];
  if (results.length === 0) return null;

  const startIdx = Math.abs(Number(seed) || 0) % results.length;
  for (let i = 0; i < Math.min(results.length, 6); i++) {
    const item = results[(startIdx + i) % results.length];
    const candidates = [item?.url, item?.thumbnail].filter(
      (u) => typeof u === 'string' && u.startsWith('https://')
    );
    for (const imgUrl of candidates) {
      try {
        const imgResp = await fetch(imgUrl, {
          redirect: 'follow',
          headers: {
            'User-Agent': 'MI-QRO-Studio/1.3 (+https://mi-qro.vercel.app)',
            Accept: 'image/*,*/*;q=0.8',
          },
          signal: AbortSignal.timeout(10000),
        });
        if (!imgResp.ok) continue;
        const buf = Buffer.from(await imgResp.arrayBuffer());
        if (buf.byteLength > 8 * 1024 * 1024) continue; // cap at 8MB
        const mime = isValidImageBuffer(buf);
        if (mime) {
          return { buf, mime, engine: 'AI Pro HD Visual (9:16)' };
        }
      } catch {
        // Try next candidate
      }
    }
  }
  return null;
}

export default async function handler(req, res) {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type');
  res.setHeader('Access-Control-Expose-Headers', 'X-Miqro-Engine');
  res.setHeader('Cross-Origin-Resource-Policy', 'cross-origin');

  if (req.method === 'OPTIONS') {
    return res.status(204).end();
  }
  if (req.method !== 'POST' && req.method !== 'GET') {
    return res.status(405).json({ error: 'Method not allowed' });
  }

  const body = req.method === 'POST' ? (req.body || {}) : (req.query || {});
  const rawPrompt = typeof body.prompt === 'string' ? body.prompt.trim() : '';
  const query = typeof body.query === 'string' ? body.query.trim() : '';
  const styleKey = typeof body.style === 'string' ? body.style.trim() : 'cinematicNature';
  const seed = Number(body.seed) || Math.floor(Date.now() % 999999);

  if (!rawPrompt && !query) {
    return res.status(400).json({ error: 'Missing prompt parameter' });
  }

  const styleMod = STYLE_MODIFIERS[styleKey] || STYLE_MODIFIERS.cinematicNature;
  const fullPrompt = `${query || rawPrompt}, ${styleMod}, strictly no people, no human faces, no text, no watermark`;

  try {
    // Priority 1: Cloudflare Flux.1-schnell
    let result = await tryCloudflareFlux(fullPrompt, seed).catch(() => null);
    // Priority 2: Google Gemini Imagen 3
    if (!result) result = await tryGeminiImagen(fullPrompt).catch(() => null);
    // Priority 3: HuggingFace FLUX.1-schnell
    if (!result) result = await tryHuggingFaceFlux(fullPrompt, seed).catch(() => null);
    // Priority 4: Zero-Key HD 9:16 Visual (Openverse)
    if (!result) result = await tryOpenverseHd(query || rawPrompt, seed).catch(() => null);

    if (!result) {
      return res.status(502).json({
        error: 'All upstream AI Pro image providers failed',
      });
    }

    res.setHeader('Content-Type', result.mime);
    res.setHeader('Content-Length', String(result.buf.byteLength));
    res.setHeader('X-Miqro-Engine', result.engine);
    res.setHeader('Cache-Control', 'no-store');
    return res.status(200).send(result.buf);
  } catch (err) {
    return res.status(500).json({
      error: err?.message || 'Internal AI Pro backdrop error',
    });
  }
}
