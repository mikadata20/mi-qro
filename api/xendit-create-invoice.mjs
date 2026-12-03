import {
  CORS_HEADERS,
  XENDIT_PLANS,
  buildExternalId,
  buildXenditAuthHeader,
  getXenditSecretKey,
  isValidEmail,
  jsonResponse,
  sanitizeOrigin,
} from './_shared/xendit.mjs';

export default {
  async fetch(request) {
    if (request.method === 'OPTIONS') {
      return new Response(null, { status: 204, headers: CORS_HEADERS });
    }
    if (request.method !== 'POST') {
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

    let payload;
    try {
      payload = await request.json();
    } catch (_) {
      return jsonResponse({ error: 'Invalid JSON request body' }, 400);
    }

    const planId = String(payload?.planId || '').trim();
    const plan = XENDIT_PLANS[planId];
    if (!plan) {
      return jsonResponse({ error: 'Unknown subscription planId' }, 400);
    }

    const rawEmail =
      typeof payload?.email === 'string' ? payload.email.trim() : '';
    if (rawEmail && !isValidEmail(rawEmail)) {
      return jsonResponse({ error: 'Format email tidak valid' }, 400);
    }

    const origin = sanitizeOrigin(payload?.origin, request.url);
    const externalId = buildExternalId(plan.id);
    const successUrl = `${origin}/?xendit_ext=${encodeURIComponent(externalId)}&xendit_status=success`;
    const failureUrl = `${origin}/?xendit_ext=${encodeURIComponent(externalId)}&xendit_status=failed`;

    const xenditBody = {
      external_id: externalId,
      amount: plan.amount,
      currency: plan.currency,
      description: plan.description,
      invoice_duration: 86400,
      success_redirect_url: successUrl,
      failure_redirect_url: failureUrl,
      ...(rawEmail ? { payer_email: rawEmail } : {}),
    };

    try {
      const xenditRes = await fetch('https://api.xendit.co/v2/invoices', {
        method: 'POST',
        headers: {
          Authorization: buildXenditAuthHeader(secretKey),
          'Content-Type': 'application/json',
        },
        body: JSON.stringify(xenditBody),
        signal: request.signal,
      });

      const data = await xenditRes.json().catch(() => ({}));
      if (!xenditRes.ok || !data?.invoice_url) {
        console.error('[xendit-create-invoice] Xendit API error:', xenditRes.status, data);
        return jsonResponse(
          {
            code: 'XENDIT_UPSTREAM_ERROR',
            error: data?.message || `Xendit error HTTP ${xenditRes.status}`,
          },
          xenditRes.status >= 400 && xenditRes.status < 500
            ? xenditRes.status
            : 502,
        );
      }

      return jsonResponse(
        {
          invoiceId: data.id,
          externalId: data.external_id || externalId,
          invoiceUrl: data.invoice_url,
          amount: Number(data.amount || plan.amount),
          currency: data.currency || plan.currency,
          planId: plan.id,
          status: data.status || 'PENDING',
          expiryDate: data.expiry_date || null,
        },
        201,
      );
    } catch (err) {
      console.error('[xendit-create-invoice] Request failed:', err?.message || err);
      return jsonResponse(
        {
          code: 'XENDIT_NETWORK_ERROR',
          error: 'Gagal menghubungi gateway pembayaran Xendit.',
        },
        502,
      );
    }
  },
};
