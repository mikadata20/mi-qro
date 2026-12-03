import {
  CORS_HEADERS,
  buildXenditAuthHeader,
  evaluateInvoiceEntitlement,
  getXenditSecretKey,
  isValidEmail,
  jsonResponse,
} from './_shared/xendit.mjs';

export default {
  async fetch(request) {
    if (request.method === 'OPTIONS') {
      return new Response(null, { status: 204, headers: CORS_HEADERS });
    }
    if (request.method !== 'GET') {
      return jsonResponse({ error: 'Method not allowed' }, 405);
    }

    const secretKey = getXenditSecretKey();
    if (!secretKey) {
      return jsonResponse(
        {
          code: 'XENDIT_NOT_CONFIGURED',
          error:
            'XENDIT_SECRET_KEY belum dikonfigurasi di Vercel Environment Variables.',
        },
        503,
      );
    }

    const url = new URL(request.url);
    const invoiceId = (url.searchParams.get('invoice_id') || '').trim();
    const externalId = (url.searchParams.get('external_id') || '').trim();
    const email = (url.searchParams.get('email') || '').trim().toLowerCase();

    if (!invoiceId && !externalId && !email) {
      return jsonResponse(
        { error: 'Berikan invoice_id, external_id, atau email.' },
        400,
      );
    }
    if (email && !isValidEmail(email)) {
      return jsonResponse({ error: 'Format email tidak valid.' }, 400);
    }
    if (invoiceId && !/^[a-zA-Z0-9_-]{8,120}$/.test(invoiceId)) {
      return jsonResponse({ error: 'invoice_id tidak valid.' }, 400);
    }
    if (externalId && !/^[a-zA-Z0-9._:-]{6,160}$/.test(externalId)) {
      return jsonResponse({ error: 'external_id tidak valid.' }, 400);
    }

    const authHeader = buildXenditAuthHeader(secretKey);

    try {
      if (invoiceId) {
        const res = await fetch(
          `https://api.xendit.co/v2/invoices/${encodeURIComponent(invoiceId)}`,
          { headers: { Authorization: authHeader }, signal: request.signal },
        );
        const data = await res.json().catch(() => null);
        if (res.status === 404) {
          return jsonResponse({ active: false, paid: false, status: 'NOT_FOUND' }, 404);
        }
        if (!res.ok || !data) {
          return jsonResponse(
            { error: data?.message || `Xendit HTTP ${res.status}` },
            502,
          );
        }
        return jsonResponse(evaluateInvoiceEntitlement(data), 200);
      }

      if (externalId) {
        const res = await fetch(
          `https://api.xendit.co/v2/invoices?external_id=${encodeURIComponent(externalId)}`,
          { headers: { Authorization: authHeader }, signal: request.signal },
        );
        const list = await res.json().catch(() => null);
        if (!res.ok || !Array.isArray(list)) {
          return jsonResponse(
            { error: list?.message || `Xendit HTTP ${res.status}` },
            502,
          );
        }
        if (list.length === 0) {
          return jsonResponse({ active: false, paid: false, status: 'NOT_FOUND' }, 404);
        }
        const evaluated = list.map(evaluateInvoiceEntitlement);
        const best = evaluated.find((e) => e.active) || evaluated[0];
        return jsonResponse(best, 200);
      }

      // Restore by customer email across recent settled/paid invoices
      const res = await fetch(
        'https://api.xendit.co/v2/invoices?statuses=PAID,SETTLED&limit=50',
        { headers: { Authorization: authHeader }, signal: request.signal },
      );
      const list = await res.json().catch(() => null);
      if (!res.ok || !Array.isArray(list)) {
        return jsonResponse(
          { error: list?.message || `Xendit HTTP ${res.status}` },
          502,
        );
      }

      const matching = list
        .filter((inv) => String(inv?.payer_email || '').trim().toLowerCase() === email)
        .map(evaluateInvoiceEntitlement);

      if (matching.length === 0) {
        return jsonResponse(
          { active: false, paid: false, status: 'NOT_FOUND' },
          404,
        );
      }

      const activeBest = matching
        .filter((e) => e.active)
        .sort((a, b) => b.expiresAtMs - a.expiresAtMs)[0];

      return jsonResponse(activeBest || matching[0], 200);
    } catch (err) {
      console.error('[xendit-status] Error:', err?.message || err);
      return jsonResponse(
        { error: 'Gagal memverifikasi status pembayaran Xendit.' },
        502,
      );
    }
  },
};
