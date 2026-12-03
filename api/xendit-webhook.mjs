import {
  CORS_HEADERS,
  evaluateInvoiceEntitlement,
  getXenditWebhookToken,
  jsonResponse,
  optionalRedisSavePaidInvoice,
  safeTokenEquals,
} from './_shared/xendit.mjs';

export default {
  async fetch(request) {
    if (request.method === 'OPTIONS') {
      return new Response(null, { status: 204, headers: CORS_HEADERS });
    }
    if (request.method !== 'POST') {
      return jsonResponse({ error: 'Method not allowed' }, 405);
    }

    const expectedToken = getXenditWebhookToken();
    if (!expectedToken) {
      console.error('[xendit-webhook] Missing XENDIT_WEBHOOK_TOKEN');
      return jsonResponse({ error: 'Webhook token not configured' }, 503);
    }

    const incomingToken = request.headers.get('x-callback-token') || '';
    if (!safeTokenEquals(incomingToken, expectedToken)) {
      return jsonResponse({ error: 'Unauthorized callback token' }, 401);
    }

    let payload;
    try {
      payload = await request.json();
    } catch (_) {
      return jsonResponse({ error: 'Invalid JSON payload' }, 400);
    }

    const entitlement = evaluateInvoiceEntitlement(payload);
    if (entitlement.active) {
      await optionalRedisSavePaidInvoice(entitlement);
    }

    console.log('[xendit-webhook] Verified event:', {
      invoiceId: entitlement.invoiceId,
      externalId: entitlement.externalId,
      status: entitlement.status,
      active: entitlement.active,
      planId: entitlement.planId,
    });

    return jsonResponse(
      {
        received: true,
        invoiceId: entitlement.invoiceId,
        externalId: entitlement.externalId,
        status: entitlement.status,
        active: entitlement.active,
      },
      200,
    );
  },
};
