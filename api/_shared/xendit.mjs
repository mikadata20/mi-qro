import crypto from 'node:crypto';

export const XENDIT_PLANS = {
  ngabar_premium_yearly: {
    id: 'ngabar_premium_yearly',
    shortCode: 'yearly',
    amount: 199000,
    currency: 'IDR',
    durationDays: 366,
    description: 'Ngabar Premium Tahunan (1 Tahun) — Akses Penuh Semua Fitur AI',
  },
  ngabar_premium_monthly: {
    id: 'ngabar_premium_monthly',
    shortCode: 'monthly',
    amount: 29000,
    currency: 'IDR',
    durationDays: 31,
    description: 'Ngabar Premium Bulanan (30 Hari) — Akses Penuh Semua Fitur AI',
  },
};

export const CORS_HEADERS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
  'Access-Control-Allow-Headers': 'Content-Type, Authorization, X-Callback-Token',
  'Cache-Control': 'no-store',
  'Cross-Origin-Resource-Policy': 'cross-origin',
};

export function jsonResponse(body, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      ...CORS_HEADERS,
      'Content-Type': 'application/json; charset=utf-8',
    },
  });
}

export function getXenditSecretKey() {
  return (process.env.XENDIT_SECRET_KEY || '').trim();
}

export function getXenditWebhookToken() {
  return (process.env.XENDIT_WEBHOOK_TOKEN || '').trim();
}

export function buildXenditAuthHeader(secretKey) {
  const encoded = Buffer.from(`${secretKey}:`, 'utf8').toString('base64');
  return `Basic ${encoded}`;
}

export function buildExternalId(planId) {
  const plan = XENDIT_PLANS[planId];
  const tag = plan ? plan.shortCode : 'monthly';
  const rand = crypto.randomBytes(4).toString('hex');
  return `ngabar_${tag}_${Date.now()}_${rand}`;
}

export function resolvePlanFromExternalId(externalId = '') {
  if (typeof externalId !== 'string') return null;
  if (externalId.startsWith('ngabar_yearly_')) {
    return XENDIT_PLANS.ngabar_premium_yearly;
  }
  if (externalId.startsWith('ngabar_monthly_')) {
    return XENDIT_PLANS.ngabar_premium_monthly;
  }
  return null;
}

export function sanitizeOrigin(candidateOrigin, fallbackUrl) {
  const tryOrigin = (raw) => {
    if (!raw || typeof raw !== 'string') return null;
    try {
      const u = new URL(raw);
      if (u.protocol === 'https:' || u.protocol === 'http:') {
        return u.origin;
      }
    } catch (_) {}
    return null;
  };
  return (
    tryOrigin(candidateOrigin) ||
    tryOrigin(fallbackUrl) ||
    'https://mi-qro.vercel.app'
  );
}

export function isValidEmail(email) {
  if (!email || typeof email !== 'string') return false;
  return /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email.trim());
}

export function evaluateInvoiceEntitlement(invoice) {
  if (!invoice || typeof invoice !== 'object') {
    return { active: false, paid: false, expired: false };
  }
  const status = String(invoice.status || '').toUpperCase();
  const isPaid = status === 'PAID' || status === 'SETTLED';
  const plan =
    resolvePlanFromExternalId(invoice.external_id) ||
    (Number(invoice.amount) >= XENDIT_PLANS.ngabar_premium_yearly.amount
      ? XENDIT_PLANS.ngabar_premium_yearly
      : XENDIT_PLANS.ngabar_premium_monthly);

  const amountValid = Number(invoice.amount) >= plan.amount;
  const paidIso = invoice.paid_at || invoice.updated || invoice.created;
  const paidMs = paidIso ? Date.parse(paidIso) : NaN;
  const expiresAtMs = Number.isFinite(paidMs)
    ? paidMs + plan.durationDays * 86400000
    : Date.now() + plan.durationDays * 86400000;
  const isWithinWindow = Date.now() < expiresAtMs;
  const active = isPaid && amountValid && isWithinWindow;

  return {
    active,
    paid: isPaid && amountValid,
    expired: (isPaid && !isWithinWindow) || status === 'EXPIRED',
    status,
    planId: plan.id,
    invoiceId: invoice.id || '',
    externalId: invoice.external_id || '',
    amount: Number(invoice.amount || 0),
    currency: invoice.currency || 'IDR',
    payerEmail: invoice.payer_email || '',
    invoiceUrl: invoice.invoice_url || '',
    paymentMethod: invoice.payment_method || null,
    paymentChannel: invoice.payment_channel || null,
    paidAt: paidIso || null,
    expiresAtMs,
  };
}

export function safeTokenEquals(a, b) {
  if (!a || !b) return false;
  const bufA = Buffer.from(String(a), 'utf8');
  const bufB = Buffer.from(String(b), 'utf8');
  if (bufA.length !== bufB.length) return false;
  return crypto.timingSafeEqual(bufA, bufB);
}

export async function optionalRedisSavePaidInvoice(entitlement) {
  const url = (
    process.env.UPSTASH_REDIS_REST_URL ||
    process.env.KV_REST_API_URL ||
    ''
  ).trim();
  const token = (
    process.env.UPSTASH_REDIS_REST_TOKEN ||
    process.env.KV_REST_API_TOKEN ||
    ''
  ).trim();
  if (!url || !token || !entitlement?.active || !entitlement.externalId) {
    return;
  }
  try {
    const key = `xendit:inv:${entitlement.externalId}`;
    const ttlSeconds = Math.max(
      60,
      Math.floor((entitlement.expiresAtMs - Date.now()) / 1000),
    );
    await fetch(`${url.replace(/\/$/, '')}/set/${encodeURIComponent(key)}?EX=${ttlSeconds}`, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${token}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify(entitlement),
    });
  } catch (err) {
    console.warn('[xendit] Optional Redis save warning:', err?.message || err);
  }
}
