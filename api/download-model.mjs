const ALLOWED_MODELS = new Set([
  'zipformer_p_arabic_v3.int8.onnx',
]);

const DEFAULT_MODEL = 'zipformer_p_arabic_v3.int8.onnx';

const CORS_HEADERS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, HEAD, OPTIONS',
  'Access-Control-Allow-Headers': 'Range, If-None-Match, If-Modified-Since, Content-Type',
  'Access-Control-Expose-Headers': 'Content-Length, Content-Range, Accept-Ranges, ETag',
  'Cross-Origin-Resource-Policy': 'cross-origin',
};

function buildMirrors(modelFile) {
  return [
    `https://github.com/Recite-Quran/Natlu/releases/download/models-latest/${encodeURIComponent(modelFile)}`,
    `https://github.com/Iam-Muslim/Natlu/releases/download/models-latest/${encodeURIComponent(modelFile)}`,
    'https://tathbeet.pythonanywhere.com/api/recitation/model/',
  ];
}

export default {
  async fetch(request) {
    if (request.method === 'OPTIONS') {
      return new Response(null, { status: 204, headers: CORS_HEADERS });
    }

    if (request.method !== 'GET' && request.method !== 'HEAD') {
      return new Response('Method not allowed', {
        status: 405,
        headers: CORS_HEADERS,
      });
    }

    const url = new URL(request.url);
    const rawModel = (url.searchParams.get('model') || DEFAULT_MODEL).trim();
    if (!ALLOWED_MODELS.has(rawModel)) {
      return new Response('Invalid model name', {
        status: 400,
        headers: CORS_HEADERS,
      });
    }

    const reqHeaders = new Headers({
      'User-Agent': 'ngabar-vercel-proxy/1.0',
      'Accept-Encoding': 'identity',
    });
    const range = request.headers.get('range');
    if (range) reqHeaders.set('Range', range);
    const ifNoneMatch = request.headers.get('if-none-match');
    if (ifNoneMatch) reqHeaders.set('If-None-Match', ifNoneMatch);
    const ifModifiedSince = request.headers.get('if-modified-since');
    if (ifModifiedSince) reqHeaders.set('If-Modified-Since', ifModifiedSince);

    const mirrors = buildMirrors(rawModel);
    for (const mirrorUrl of mirrors) {
      try {
        const upstream = await fetch(mirrorUrl, {
          method: request.method,
          headers: reqHeaders,
          redirect: 'follow',
          signal: request.signal,
        });

        if (upstream.status !== 200 && upstream.status !== 206 && upstream.status !== 304) {
          await upstream.body?.cancel().catch(() => {});
          continue;
        }

        const cType = upstream.headers.get('content-type') || '';
        if (cType.includes('text/html')) {
          await upstream.body?.cancel().catch(() => {});
          continue;
        }

        const headers = new Headers(CORS_HEADERS);
        headers.set('Content-Type', 'application/octet-stream');
        headers.set('Content-Disposition', `inline; filename="${rawModel}"`);
        headers.set('Cache-Control', 'public, max-age=31536000, immutable');

        for (const key of ['content-length', 'content-range', 'accept-ranges', 'etag', 'last-modified']) {
          const val = upstream.headers.get(key);
          if (val) headers.set(key, val);
        }

        if (request.method === 'HEAD') {
          await upstream.body?.cancel().catch(() => {});
          return new Response(null, { status: upstream.status, headers });
        }

        return new Response(upstream.body, {
          status: upstream.status,
          headers,
        });
      } catch (err) {
        if (request.signal?.aborted) break;
        console.warn(`[api/download-model] Mirror failed (${mirrorUrl}):`, err?.message || err);
      }
    }

    return new Response('All model CDN mirrors unavailable', {
      status: 502,
      headers: CORS_HEADERS,
    });
  },
};
