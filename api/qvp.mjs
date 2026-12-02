const CORS_HEADERS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, HEAD, OPTIONS',
  'Access-Control-Allow-Headers': 'Range, If-None-Match, If-Modified-Since, Content-Type',
  'Access-Control-Expose-Headers': 'Content-Length, Content-Range, Accept-Ranges, ETag',
  'Cross-Origin-Resource-Policy': 'cross-origin',
};

const SAFE_QVP_FILE = /^[a-zA-Z0-9._\-\/]+\.(qvp|bin|atlas|webp|png|json)$/i;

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
    const rawFile = (url.searchParams.get('file') || '').trim().replace(/^\/+/, '');
    if (!rawFile || rawFile.includes('..') || rawFile.includes('\\') || !SAFE_QVP_FILE.test(rawFile)) {
      return new Response('Invalid file parameter', {
        status: 400,
        headers: CORS_HEADERS,
      });
    }

    const targetUrl = `https://cdn.quran.ws/qvp/v0.4.0/${rawFile}`;
    const reqHeaders = new Headers({
      'User-Agent': 'ngabar-vercel-proxy/1.0',
      'Accept-Encoding': 'identity',
    });
    const range = request.headers.get('range');
    if (range) reqHeaders.set('Range', range);

    try {
      const upstream = await fetch(targetUrl, {
        method: request.method,
        headers: reqHeaders,
        redirect: 'follow',
        signal: request.signal,
      });

      if (!upstream.ok && upstream.status !== 206 && upstream.status !== 304) {
        await upstream.body?.cancel().catch(() => {});
        return new Response('Upstream asset error', {
          status: upstream.status,
          headers: CORS_HEADERS,
        });
      }

      const headers = new Headers(CORS_HEADERS);
      const upstreamType = upstream.headers.get('content-type');
      headers.set('Content-Type', upstreamType || (rawFile.endsWith('.json') ? 'application/json' : 'application/octet-stream'));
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
      console.error(`[api/qvp] Failed (${targetUrl}):`, err?.message || err);
      return new Response('Failed to fetch QVP asset', {
        status: 502,
        headers: CORS_HEADERS,
      });
    }
  },
};
