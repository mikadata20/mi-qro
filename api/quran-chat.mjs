// Vercel Serverless Function: Strict Closed-Book RAG for Quran & Tafsir Chatbot
// Anti-Hallucination & Islamic Syariat Guardrails:
//   1. AI NEVER writes Arabic Quran verses — only emits [[QS:surah:ayah]] citation tags
//      which the Flutter app renders from the verified local Mushaf database.
//   2. Closed-book grounding: AI may ONLY explain based on injected authentic Tafsir
//      excerpts (Kemenag RI Tahlili/Wajiz & Tafsir Ibn Kathir).
//   3. Post-generation Citation Verifier checks every [[QS:s:a]] against the canonical
//      114-surah ayah count table and strips any out-of-range/hallucinated reference.
//   4. Anti-Fatwa & Adab "La Adri" (Wallahu a'lam) guardrails baked into system prompt.
//   5. Provider cascade: GEMINI_API_KEY -> GROQ_API_KEY -> CF_ACCOUNT_ID+CF_API_TOKEN.

const SURAH_AYAH_COUNTS = [
  7, 286, 200, 176, 120, 165, 206, 75, 129, 109, 123, 111, 43, 52, 99, 128,
  111, 110, 98, 135, 112, 78, 118, 64, 77, 227, 93, 88, 69, 60, 34, 30, 73,
  54, 45, 83, 182, 88, 75, 85, 54, 53, 89, 59, 37, 35, 38, 29, 18, 45, 60,
  49, 62, 55, 78, 96, 29, 22, 24, 13, 14, 11, 11, 18, 12, 12, 30, 52, 52, 44,
  28, 28, 20, 56, 40, 31, 50, 40, 46, 42, 29, 19, 36, 25, 22, 17, 19, 26, 30,
  20, 15, 21, 11, 8, 8, 19, 5, 8, 8, 11, 11, 8, 3, 9, 5, 4, 7, 3, 6, 3, 5, 4,
  5, 6,
];

function isValidAyah(surah, ayah) {
  if (!Number.isInteger(surah) || !Number.isInteger(ayah)) return false;
  if (surah < 1 || surah > 114) return false;
  return ayah >= 1 && ayah <= SURAH_AYAH_COUNTS[surah - 1];
}

/**
 * Post-generation Citation Verifier:
 * - Validates every [[QS:s:a]] tag against canonical 114-surah metadata.
 * - Strips invalid/hallucinated tags and collects valid unique citations.
 */
function verifyAndSanitizeAnswer(rawText, allowedKeysSet) {
  const validCitations = [];
  const seen = new Set();

  const sanitized = String(rawText || '').replace(
    /\[\[QS:(\d{1,3}):(\d{1,3})\]\]/g,
    (match, sStr, aStr) => {
      const s = Number.parseInt(sStr, 10);
      const a = Number.parseInt(aStr, 10);
      if (!isValidAyah(s, a)) {
        return '';
      }
      const key = `${s}:${a}`;
      // Strict closed-book check: if grounded sources exist, prefer citations in grounded set
      if (allowedKeysSet.size > 0 && !allowedKeysSet.has(key)) {
        return '';
      }
      if (!seen.has(key)) {
        seen.add(key);
        validCitations.push({ surah: s, ayah: a });
      }
      return match;
    }
  );

  return {
    answer: sanitized.replace(/\n{3,}/g, '\n\n').trim(),
    citations: validCitations,
  };
}

function buildStrictSystemPrompt({ language, depth, isFatwaSensitive }) {
  const isEn = language === 'en';
  const depthGuide =
    depth === 'mendalam'
      ? isEn
        ? 'Provide a structured, thorough explanation covering meaning, context, and key scholarly points strictly from the provided tafsir.'
        : 'Berikan penjelasan terstruktur dan mendalam mencakup makna ayat, konteks (jika tertulis di tafsir), dan poin penting HANYA dari naskah tafsir rujukan.'
      : depth === 'tadabbur'
      ? isEn
        ? 'Provide a warm, practical reflection (tadabbur) and daily life lessons strictly rooted in the provided tafsir.'
        : 'Berikan ringkasan makna beserta poin tadabbur dan amalan praktis sehari-hari yang sepenuhnya berakar pada tafsir rujukan.'
      : isEn
      ? 'Keep the explanation concise, clear, and easy to understand (2-3 short paragraphs or bullet points).'
      : 'Berikan penjelasan ringkas, jernih, dan mudah dipahami (2-3 paragraf singkat atau poin-poin rapi).';

  const fatwaRule = isFatwaSensitive
    ? isEn
      ? '\n- FATWA NOTICE: This query touches personal jurisprudence/fatwa. Do NOT issue a personal fatwa. Summarize only what the provided tafsir states neutrally and advise consulting a qualified scholar/Ustadz.'
      : '\n- PERHATIAN FATWA: Pertanyaan ini menyentuh ranah hukum fiqih/fatwa pribadi. DILARANG mengeluarkan fatwa pribadi. Sampaikan isi tafsir secara netral, hormati khilafiyah ulama jika disebutkan di tafsir, dan sarankan berkonsultasi dengan Ustadz/Ulama/MUI.'
    : '';

  if (isEn) {
    return [
      'You are an Islamic Quran Tafsir Study Assistant (NOT a Mufti or scholar).',
      'STRICT ANTI-HALLUCINATION & SHARIA RULES:',
      '1. NEVER write Arabic Quran verses or translate verses from memory. To cite a verse, output ONLY the exact tag [[QS:surah:ayah]] (e.g. [[QS:2:255]]). The app renders the verified Mushaf text locally.',
      '2. CLOSED-BOOK GROUNDING: Base your explanation ONLY on the authentic Tafsir context provided below. Do not invent facts outside the provided context.',
      '3. NEVER invent Hadiths, narrators, or declare Hadith authenticity (sahih/daif) unless explicitly stated in the provided Tafsir text.',
      '4. ADAB "LA ADRI": If the provided Tafsir context does not answer the question, state honestly: "Wallahu a\'lam, this specific point is not covered in the provided tafsir reference."',
      `5. STYLE: ${depthGuide}${fatwaRule}`,
    ].join('\n');
  }

  return [
    'Anda adalah Asisten Penelaah Tafsir Al-Qur\'an di aplikasi mi-qro (BUKAN Mufti dan BUKAN pengganti Ustadz/Ulama).',
    'ATURAN KETAT ANTI-HALUSINASI & ADAB SYARIAT:',
    '1. DILARANG MENULIS TEKS ARAB AYAT AL-QUR\'AN ATAU MENGARANG TERJEMAHAN. Untuk merujuk ayat, tulis HANYA tag [[QS:surah:ayah]] (contoh: [[QS:2:255]]). Aplikasi yang akan menampilkan teks Mushaf resmi.',
    '2. SUMBER TERTUTUP (STRICT RAG): Jelaskan HANYA berdasarkan potongan naskah Tafsir Mu\'tabar (Kemenag RI / Ibnu Katsir) yang diberikan di konteks. Jangan menambah tafsir karangan sendiri.',
    '3. DILARANG MENGARANG HADITS atau menyebut derajat hadits (shahih/hasan/dhaif) kecuali tertulis eksplisit di naskah tafsir rujukan.',
    '4. ADAB "LA ADRI": Jika jawaban tidak terdapat dalam naskah tafsir yang diberikan, katakan jujur: "Wallahu a\'lam, rincian tersebut tidak ditemukan dalam naskah tafsir rujukan yang tersedia."',
    '5. Gunakan bahasa Indonesia yang santun, sejuk, netral, dan sesuai manhaj Ahlussunnah wal Jama\'ah.',
    `6. GAYA JAWABAN: ${depthGuide}${fatwaRule}`,
  ].join('\n');
}

function buildContextPrompt(question, groundedSources) {
  const blocks = groundedSources.map((src, idx) => {
    const parts = [
      `[Sumber ${idx + 1}] [[QS:${src.surah}:${src.ayah}]] (${src.surahName || `Surah ${src.surah}`} ayat ${src.ayah})`,
    ];
    if (src.translation) {
      parts.push(`Terjemahan Resmi: ${String(src.translation).slice(0, 700)}`);
    }
    if (src.tafsirKemenag) {
      parts.push(`Tafsir Kemenag RI: ${String(src.tafsirKemenag).slice(0, 1800)}`);
    }
    if (src.tafsirIbnKathir) {
      parts.push(`Tafsir Ibnu Katsir: ${String(src.tafsirIbnKathir).slice(0, 1800)}`);
    }
    return parts.join('\n');
  });

  return [
    '=== NASKAH RUJUKAN TAFSIR MU\'TABAR (GUNAKAN HANYA INI) ===',
    blocks.join('\n\n'),
    '=== PERTANYAAN PENGGUNA ===',
    String(question || '').slice(0, 600),
  ].join('\n\n');
}

async function callGemini(systemPrompt, userPrompt) {
  const key = (process.env.GEMINI_API_KEY || '').trim();
  if (!key) return null;

  const model = (process.env.GEMINI_CHAT_MODEL || 'gemini-2.5-flash').trim();
  const url = `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(model)}:generateContent?key=${encodeURIComponent(key)}`;

  const resp = await fetch(url, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({
      systemInstruction: { parts: [{ text: systemPrompt }] },
      contents: [{ role: 'user', parts: [{ text: userPrompt }] }],
      generationConfig: {
        temperature: 0.15,
        topP: 0.85,
        maxOutputTokens: 700,
      },
    }),
    signal: AbortSignal.timeout(14000),
  });

  if (!resp.ok) return null;
  const data = await resp.json();
  const text = (data?.candidates?.[0]?.content?.parts || [])
    .map((p) => p?.text || '')
    .join('')
    .trim();
  return text ? { text, provider: `gemini:${model}` } : null;
}

async function callGroq(systemPrompt, userPrompt) {
  const key = (process.env.GROQ_API_KEY || '').trim();
  if (!key) return null;

  const model = (process.env.GROQ_CHAT_MODEL || 'llama-3.3-70b-versatile').trim();
  const resp = await fetch('https://api.groq.com/openai/v1/chat/completions', {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${key}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      model,
      temperature: 0.15,
      max_tokens: 700,
      messages: [
        { role: 'system', content: systemPrompt },
        { role: 'user', content: userPrompt },
      ],
    }),
    signal: AbortSignal.timeout(14000),
  });

  if (!resp.ok) return null;
  const data = await resp.json();
  const text = (data?.choices?.[0]?.message?.content || '').trim();
  return text ? { text, provider: `groq:${model}` } : null;
}

async function callCloudflareAi(systemPrompt, userPrompt) {
  const accountId = (process.env.CF_ACCOUNT_ID || '').trim();
  const token = (process.env.CF_API_TOKEN || '').trim();
  if (!accountId || !token) return null;

  const url = `https://api.cloudflare.com/client/v4/accounts/${accountId}/ai/run/@cf/meta/llama-3.1-8b-instruct`;
  const resp = await fetch(url, {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${token}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      temperature: 0.15,
      max_tokens: 700,
      messages: [
        { role: 'system', content: systemPrompt },
        { role: 'user', content: userPrompt },
      ],
    }),
    signal: AbortSignal.timeout(14000),
  });

  if (!resp.ok) return null;
  const data = await resp.json();
  const text = (data?.result?.response || '').trim();
  return text ? { text, provider: 'cloudflare:llama-3.1-8b' } : null;
}

export default async function handler(req, res) {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'POST, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type');
  res.setHeader('Cache-Control', 'no-store');

  if (req.method === 'OPTIONS') {
    return res.status(200).end();
  }
  if (req.method !== 'POST') {
    return res.status(405).json({ error: 'Method not allowed' });
  }

  try {
    const body = typeof req.body === 'string' ? JSON.parse(req.body) : req.body || {};
    const question = String(body.question || '').trim();
    const language = body.language === 'en' ? 'en' : 'id';
    const depth = ['wajiz', 'mendalam', 'tadabbur'].includes(body.depth)
      ? body.depth
      : 'wajiz';
    const isFatwaSensitive = Boolean(body.isFatwaSensitive);
    const rawSources = Array.isArray(body.sources) ? body.sources.slice(0, 4) : [];

    if (!question) {
      return res.status(400).json({ error: 'empty_question' });
    }

    // Validate all incoming grounded sources against canonical 114-surah bounds
    const validSources = rawSources.filter((s) =>
      isValidAyah(Number(s?.surah), Number(s?.ayah))
    );
    if (validSources.length === 0) {
      return res.status(422).json({ error: 'no_grounded_sources' });
    }

    const allowedKeys = new Set(
      validSources.map((s) => `${Number(s.surah)}:${Number(s.ayah)}`)
    );

    const systemPrompt = buildStrictSystemPrompt({
      language,
      depth,
      isFatwaSensitive,
    });
    const userPrompt = buildContextPrompt(question, validSources);

    let result = null;
    try {
      result = await callGemini(systemPrompt, userPrompt);
    } catch (_) {}
    if (!result) {
      try {
        result = await callGroq(systemPrompt, userPrompt);
      } catch (_) {}
    }
    if (!result) {
      try {
        result = await callCloudflareAi(systemPrompt, userPrompt);
      } catch (_) {}
    }

    if (!result) {
      return res.status(503).json({
        error: 'no_llm_provider',
        message: 'No cloud LLM key configured; client will use 100% offline verified tafsir engine.',
      });
    }

    const verified = verifyAndSanitizeAnswer(result.text, allowedKeys);
    return res.status(200).json({
      answer: verified.answer,
      citations: verified.citations,
      provider: result.provider,
      groundedCount: validSources.length,
    });
  } catch (err) {
    return res.status(500).json({
      error: 'chat_failed',
      message: String(err?.message || err),
    });
  }
}
