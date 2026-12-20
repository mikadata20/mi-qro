// Vercel Serverless Function: Authentic Hadith Search & Lookup
// Powered by MIT-licensed gadingnst/hadith-api dataset directly via GitHub Raw
// (bypasses TLS errors on api.hadith.gading.dev and adds full Indonesian/Arabic keyword search).
//
// Sharia & Accuracy Policy:
//   - Keyword search strictly queries Shahih Bukhari & Shahih Muslim (Shahihain)
//     so unverified da'if narrations are never accidentally suggested.
//   - Explicit number lookup (?book=...&number=...) supports all 9 Kutubut Tis'ah books
//     and transparently labels Bukhari/Muslim as "Shahih" and Sunan books as "Kitab Sunan (cek derajat)".

const BOOK_META = {
  bukhari: { name: 'HR. Bukhari', grade: 'Shahih' },
  muslim: { name: 'HR. Muslim', grade: 'Shahih' },
  tirmidzi: { name: 'HR. Tirmidzi', grade: 'Kitab Sunan (cek derajat)' },
  nasai: { name: 'HR. Nasa\'i', grade: 'Kitab Sunan (cek derajat)' },
  'abu-daud': { name: 'HR. Abu Daud', grade: 'Kitab Sunan (cek derajat)' },
  'ibnu-majah': { name: 'HR. Ibnu Majah', grade: 'Kitab Sunan (cek derajat)' },
  ahmad: { name: 'HR. Ahmad', grade: 'Musnad (cek derajat)' },
  darimi: { name: 'HR. Darimi', grade: 'Kitab Sunan (cek derajat)' },
  malik: { name: 'HR. Malik', grade: 'Muwaththa (cek derajat)' },
};

const STOP_WORDS = new Set([
  'yang', 'dan', 'di', 'ke', 'dari', 'pada', 'untuk', 'dengan', 'adalah', 'ini',
  'itu', 'atau', 'oleh', 'telah', 'tidak', 'ada', 'dalam', 'akan', 'juga',
  'tentang', 'hadits', 'hadis', 'hadith', 'nabi', 'rasulullah', 'sabda',
  'riwayat', 'cari', 'tolong', 'apa', 'bagaimana', 'tentang', 'mengenai',
]);

// Warm lambda in-memory cache per book
const bookCache = new Map();

async function loadBook(bookId) {
  if (bookCache.has(bookId)) {
    return bookCache.get(bookId);
  }
  const url = `https://raw.githubusercontent.com/gadingnst/hadith-api/master/books/${encodeURIComponent(bookId)}.json`;
  const resp = await fetch(url, { signal: AbortSignal.timeout(12000) });
  if (!resp.ok) {
    throw new Error(`Failed loading ${bookId}: HTTP ${resp.status}`);
  }
  const raw = await resp.json();
  const list = Array.isArray(raw) ? raw : [];
  // Store lightweight lowercased search text on warm cache
  const indexed = list.map((h) => ({
    number: Number(h.number),
    arab: String(h.arab || ''),
    id: String(h.id || ''),
    idLower: String(h.id || '').toLowerCase(),
  }));
  bookCache.set(bookId, indexed);
  return indexed;
}

function tokenizeQuery(q) {
  return String(q || '')
    .toLowerCase()
    .replace(/[^\p{L}\p{N}\s']/gu, ' ')
    .split(/\s+/)
    .filter((w) => w.length >= 3 && !STOP_WORDS.has(w))
    .slice(0, 6);
}

export default async function handler(req, res) {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'GET, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type');
  res.setHeader('Cache-Control', 'public, s-maxage=86400, stale-while-revalidate=604800');

  if (req.method === 'OPTIONS') {
    return res.status(200).end();
  }
  if (req.method !== 'GET') {
    return res.status(405).json({ error: 'Method not allowed' });
  }

  try {
    const bookParam = String(req.query?.book || '').toLowerCase().trim();
    const numParam = Number.parseInt(String(req.query?.number || ''), 10);
    const qParam = String(req.query?.q || '').trim();
    const limit = Math.min(Math.max(Number.parseInt(String(req.query?.limit || '2'), 10) || 2, 1), 5);

    // Mode 1: Exact Book + Number Lookup (e.g. ?book=bukhari&number=1)
    if (bookParam && Number.isInteger(numParam) && numParam > 0) {
      const meta = BOOK_META[bookParam];
      if (!meta) {
        return res.status(400).json({ error: 'unknown_book', supported: Object.keys(BOOK_META) });
      }
      const list = await loadBook(bookParam);
      const found = list.find((h) => h.number === numParam);
      if (!found) {
        return res.status(404).json({ error: 'hadith_not_found' });
      }
      return res.status(200).json({
        source: 'gadingnst/hadith-api (MIT)',
        items: [
          {
            book: bookParam,
            bookName: meta.name,
            number: found.number,
            grade: meta.grade,
            arab: found.arab,
            translationId: found.id,
          },
        ],
      });
    }

    // Mode 2: Keyword Search strictly in Shahih Bukhari & Shahih Muslim (Shahihain)
    const tokens = tokenizeQuery(qParam);
    if (tokens.length === 0) {
      return res.status(400).json({ error: 'empty_query' });
    }

    const [bukhari, muslim] = await Promise.all([
      loadBook('bukhari'),
      loadBook('muslim'),
    ]);

    const scored = [];
    const scanPool = (bookId, list) => {
      const meta = BOOK_META[bookId];
      for (const h of list) {
        // Prefer readable concise-to-medium narrations for chat cards
        if (h.id.length > 1600) continue;
        let matchCount = 0;
        let freqScore = 0;
        for (const tok of tokens) {
          const idx = h.idLower.indexOf(tok);
          if (idx !== -1) {
            matchCount++;
            freqScore += 2.0;
            // Bonus if appears in the matn (second half after sanad)
            if (idx > h.idLower.length * 0.35) {
              freqScore += 0.8;
            }
          }
        }
        const minNeeded = tokens.length >= 2 ? 2 : 1;
        if (matchCount >= minNeeded) {
          // Slight preference for concise hadiths & Bukhari
          const lenBonus = Math.max(0, (1200 - h.id.length) / 1200) * 0.6;
          const bookBonus = bookId === 'bukhari' ? 0.15 : 0.0;
          scored.push({
            score: freqScore + matchCount * 1.5 + lenBonus + bookBonus,
            item: {
              book: bookId,
              bookName: meta.name,
              number: h.number,
              grade: meta.grade,
              arab: h.arab,
              translationId: h.id,
            },
          });
        }
      }
    };

    scanPool('bukhari', bukhari);
    scanPool('muslim', muslim);

    scored.sort((a, b) => b.score - a.score);
    const items = [];
    const seenMatn = new Set();
    for (const entry of scored) {
      // Deduplicate near-identical narrations
      const sig = entry.item.translationId.slice(-90).toLowerCase();
      if (seenMatn.has(sig)) continue;
      seenMatn.add(sig);
      items.push(entry.item);
      if (items.length >= limit) break;
    }

    return res.status(200).json({
      source: 'gadingnst/hadith-api (MIT) — Shahih Bukhari & Muslim',
      queryTokens: tokens,
      items,
    });
  } catch (err) {
    return res.status(500).json({
      error: 'hadith_search_failed',
      message: String(err?.message || err),
    });
  }
}
