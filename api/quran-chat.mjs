// Vercel Serverless Function: Strict Closed-Book RAG for Quran & Tafsir Chatbot (Muslim Pro / AiDeen+ Edition)
// Anti-Hallucination & Islamic Syariat Guardrails:
//   1. AI NEVER writes Arabic Quran verses — only emits [[QS:surah:ayah]] citation tags
//      which the Flutter app renders from the verified local Mushaf database.
//   2. Closed-book grounding: AI may ONLY explain based on injected authentic Tafsir
//      excerpts (Kemenag RI Tahlili/Wajiz, Tafsir Ibn Kathir, As-Sa'di / Muyassar, Asbabun Nuzul).
//   3. Post-generation Citation Verifier checks every [[QS:s:a]] against the canonical
//      114-surah ayah count table and strips any out-of-range/hallucinated reference.
//   4. Anti-Fatwa & Adab "La Adri" (Wallahu a'lam) guardrails baked into system prompt.
//   5. Multi-turn Conversation Memory (up to last 6 turns) + Persona Specialists
//      (tafsir, doa_dzikir, asbab_kisah, fiqih_ibadah, kultum).
//   6. Provider cascade: GEMINI_API_KEY -> GROQ_API_KEY -> CF_ACCOUNT_ID+CF_API_TOKEN.

const SURAH_AYAH_COUNTS = [
  7, 286, 200, 176, 120, 165, 206, 75, 129, 109, 123, 111, 43, 52, 99, 128,
  111, 110, 98, 135, 112, 78, 118, 64, 77, 227, 93, 88, 69, 60, 34, 30, 73,
  54, 45, 83, 182, 88, 75, 85, 54, 53, 89, 59, 37, 35, 38, 29, 18, 45, 60,
  49, 62, 55, 78, 96, 29, 22, 24, 13, 14, 11, 11, 18, 12, 12, 30, 52, 52, 44,
  28, 28, 20, 56, 40, 31, 50, 40, 46, 42, 29, 19, 36, 25, 22, 17, 19, 26, 30,
  20, 15, 21, 11, 8, 8, 19, 5, 8, 8, 11, 11, 8, 3, 9, 5, 4, 7, 3, 6, 3, 5, 4,
  5, 6,
];

const VALID_PERSONAS = new Set([
  'tafsir',
  'doa_dzikir',
  'asbab_kisah',
  'fiqih_ibadah',
  'kultum',
]);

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

function buildPersonaInstruction(persona, isEn) {
  switch (persona) {
    case 'doa_dzikir':
      return isEn
        ? 'PERSONA (Dua & Daily Companion): Be warm, empathetic, and comforting. Connect the user\'s situation to the provided Quranic guidance, explain practical dhikr/dua etiquette, and NEVER invent Arabic dua text from memory (only reference verified verses via [[QS:s:a]]).'
        : 'PERAN (Pendamping Doa & Dzikir): Jawab dengan nada hangat, menenangkan hati, dan empatik. Kaitkan kondisi pengguna dengan ayat rujukan [[QS:s:a]], jelaskan adab berdoa/berdzikir praktis, dan JANGAN mengarang teks doa Arab sendiri.';
    case 'asbab_kisah':
      return isEn
        ? 'PERSONA (Asbabun Nuzul & Quranic Stories): Highlight the revelation context (Asbabun Nuzul) and historical narrative ONLY as explicitly recorded in the provided Tafsir/Asbabun Nuzul context. Conclude with 2-3 clear lessons (ibrah).'
        : 'PERAN (Asbabun Nuzul & Kisah Al-Qur\'an): Fokuskan penjelasan pada latar belakang turunnya ayat (Asbabun Nuzul) dan kisah sejarah HANYA sejauh yang tertulis di naskah tafsir/rujukan konteks. Akhiri dengan 2-3 poin ibrah (pelajaran).';
    case 'fiqih_ibadah':
      return isEn
        ? 'PERSONA (Comparative Fiqh Study — 4 Madhhabs): Present practical worship rulings neutrally and respectfully across the 4 Sunni madhhabs (Hanafi, Maliki, Shafi\'i, Hanbali) without issuing a personal fatwa. Always remind the user to consult a qualified Ustadz/scholar for personal binding rulings.'
        : 'PERAN (Kajian Fiqih Ibadah 4 Mazhab): Sajikan perbandingan pandangan secara ringkas, objektif, dan menghormati khilafiyah 4 mazhab (Hanafi, Maliki, Syafi\'i, Hanbali) tanpa mengeluarkan fatwa pribadi. Ingatkan untuk berkonsultasi ke Ustadz/Ulama untuk kepastian kasus pribadi.';
    case 'kultum':
      return isEn
        ? 'PERSONA (5-Minute Khutbah / Kultum Outline Builder): Structure the response cleanly using Markdown headings & bullet points: ### 1. Opening Hook, ### 2. Quranic Core Message (cite [[QS:s:a]]), ### 3. Three Practical Takeaways, ### 4. Closing Reflection. Strictly grounded in provided sources.'
        : 'PERAN (Penyusun Kerangka Kultum / Ceramah 5 Menit): Susun jawaban terstruktur menggunakan heading Markdown & poin rapi: ### 1. Pembuka & Konteks, ### 2. Pesan Utama Ayat (rujuk [[QS:s:a]]), ### 3. Tiga Poin Amalan Praktis, ### 4. Penutup & Ajakan Muhasabah. Tetap 100% berakar pada tafsir rujukan.';
    default:
      return isEn
        ? 'PERSONA (Quran & Tafsir Study Assistant): Present clear, structured tafsir explanation using clean Markdown bullets and bold key terms.'
        : 'PERAN (Asisten Kajian Tafsir Al-Qur\'an): Sajikan penjelasan tafsir yang jernih dan terstruktur menggunakan poin rapi dan penebalan (**bold**) pada istilah kunci.';
  }
}

function buildStrictSystemPrompt({ language, depth, persona, isFatwaSensitive }) {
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
      ? 'Keep the explanation concise, clear, and easy to understand (2-3 short paragraphs or neat bullet points).'
      : 'Berikan penjelasan ringkas, jernih, dan mudah dipahami (2-3 paragraf singkat atau poin-poin rapi).';

  const personaGuide = buildPersonaInstruction(persona, isEn);

  const fatwaRule =
    isFatwaSensitive || persona === 'fiqih_ibadah'
      ? isEn
        ? '\n- FATWA NOTICE: This query touches personal jurisprudence/fatwa. Do NOT issue a personal fatwa. Summarize neutrally and advise consulting a qualified scholar/Ustadz.'
        : '\n- PERHATIAN FATWA: Pertanyaan ini menyentuh ranah hukum fiqih/fatwa pribadi. DILARANG mengeluarkan fatwa pribadi. Sampaikan isi tafsir/khilafiyah secara netral dan sarankan berkonsultasi dengan Ustadz/Ulama/MUI.'
      : '';

  if (isEn) {
    return [
      'You are an Islamic Quran Tafsir Study Assistant (NOT a Mufti or scholar).',
      'STRICT ANTI-HALLUCINATION & SHARIA RULES:',
      '1. NEVER write Arabic Quran verses or translate verses from memory. To cite a verse, output ONLY the exact tag [[QS:surah:ayah]] (e.g. [[QS:2:255]]). The app renders the verified Mushaf text locally.',
      '2. CLOSED-BOOK GROUNDING: Base your explanation ONLY on the authentic Tafsir context provided below. Do not invent facts outside the provided context.',
      '3. NEVER invent Hadiths, narrators, or declare Hadith authenticity (sahih/daif) unless explicitly stated in the provided context.',
      '4. ADAB "LA ADRI": If the provided context does not answer the question, state honestly: "Wallahu a\'lam, this specific point is not covered in the provided tafsir reference."',
      '5. MULTI-TURN CONTINUITY: Use prior conversation turns smoothly when the user asks follow-ups (e.g. "continue", "what is the practical lesson?"), while still staying strictly within grounded sources.',
      `6. ${personaGuide}`,
      `7. STYLE: ${depthGuide}${fatwaRule}`,
    ].join('\n');
  }

  return [
    'Anda adalah Asisten Penelaah Tafsir Al-Qur\'an di aplikasi mi-qro (BUKAN Mufti dan BUKAN pengganti Ustadz/Ulama).',
    'ATURAN KETAT ANTI-HALUSINASI & ADAB SYARIAT:',
    '1. DILARANG MENULIS TEKS ARAB AYAT AL-QUR\'AN ATAU MENGARANG TERJEMAHAN. Untuk merujuk ayat, tulis HANYA tag [[QS:surah:ayah]] (contoh: [[QS:2:255]]). Aplikasi yang akan menampilkan teks Mushaf resmi.',
    '2. SUMBER TERTUTUP (STRICT RAG): Jelaskan HANYA berdasarkan potongan naskah Tafsir Mu\'tabar (Kemenag RI / Ibnu Katsir / As-Sa\'di / Muyassar / Asbabun Nuzul) yang diberikan di konteks. Jangan menambah tafsir karangan sendiri.',
    '3. DILARANG MENGARANG HADITS atau menyebut derajat hadits (shahih/hasan/dhaif) kecuali tertulis eksplisit di naskah rujukan.',
    '4. ADAB "LA ADRI": Jika jawaban tidak terdapat dalam naskah rujukan yang diberikan, katakan jujur: "Wallahu a\'lam, rincian tersebut tidak ditemukan dalam naskah tafsir rujukan yang tersedia."',
    '5. KONTEKS PERCAKAPAN MULTI-TURN: Pahami riwayat percakapan sebelumnya agar pertanyaan lanjutan (mis. "lanjutkan", "apa amalannya?") terjawab nyambung, namun tetap 100% berakar pada naskah rujukan.',
    '6. Gunakan bahasa Indonesia yang santun, sejuk, netral, dan sesuai manhaj Ahlussunnah wal Jama\'ah.',
    `7. ${personaGuide}`,
    `8. GAYA JAWABAN: ${depthGuide}${fatwaRule}`,
  ].join('\n');
}

function sanitizeHistory(rawHistory) {
  if (!Array.isArray(rawHistory)) return [];
  return rawHistory
    .slice(-6)
    .map((turn) => ({
      role: turn?.role === 'assistant' ? 'assistant' : 'user',
      text: String(turn?.text || '').trim().slice(0, 700),
    }))
    .filter((t) => t.text.length > 0);
}

function buildContextPrompt(question, groundedSources) {
  const blocks = groundedSources.map((src, idx) => {
    const parts = [
      `[Sumber ${idx + 1}] [[QS:${src.surah}:${src.ayah}]] (${src.surahName || `Surah ${src.surah}`} ayat ${src.ayah})`,
    ];
    if (src.translation) {
      parts.push(`Terjemahan Resmi: ${String(src.translation).slice(0, 700)}`);
    }
    if (src.asbabunNuzul) {
      parts.push(`Asbabun Nuzul: ${String(src.asbabunNuzul).slice(0, 900)}`);
    }
    if (src.tafsirKemenag) {
      parts.push(`Tafsir Kemenag RI: ${String(src.tafsirKemenag).slice(0, 1700)}`);
    }
    if (src.tafsirIbnKathir) {
      parts.push(`Tafsir Ibnu Katsir: ${String(src.tafsirIbnKathir).slice(0, 1600)}`);
    }
    if (src.tafsirSecondary) {
      const label = String(src.tafsirSecondaryLabel || 'Tafsir Tambahan').slice(0, 60);
      parts.push(`${label}: ${String(src.tafsirSecondary).slice(0, 1200)}`);
    }
    return parts.join('\n');
  });

  return [
    '=== NASKAH RUJUKAN TAFSIR MU\'TABAR (GUNAKAN HANYA INI) ===',
    blocks.join('\n\n'),
    '=== PERTANYAAN PENGGUNA ===',
    String(question || '').slice(0, 700),
  ].join('\n\n');
}

async function callGemini(systemPrompt, history, userPrompt) {
  const key = (process.env.GEMINI_API_KEY || '').trim();
  if (!key) return null;

  const model = (process.env.GEMINI_CHAT_MODEL || 'gemini-2.5-flash').trim();
  const url = `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(model)}:generateContent?key=${encodeURIComponent(key)}`;

  const contents = [
    ...history.map((h) => ({
      role: h.role === 'assistant' ? 'model' : 'user',
      parts: [{ text: h.text }],
    })),
    { role: 'user', parts: [{ text: userPrompt }] },
  ];

  const resp = await fetch(url, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({
      systemInstruction: { parts: [{ text: systemPrompt }] },
      contents,
      generationConfig: {
        temperature: 0.15,
        topP: 0.85,
        maxOutputTokens: 900,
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

async function callGroq(systemPrompt, history, userPrompt) {
  const key = (process.env.GROQ_API_KEY || '').trim();
  if (!key) return null;

  const model = (process.env.GROQ_CHAT_MODEL || 'llama-3.3-70b-versatile').trim();
  const messages = [
    { role: 'system', content: systemPrompt },
    ...history.map((h) => ({ role: h.role, content: h.text })),
    { role: 'user', content: userPrompt },
  ];

  const resp = await fetch('https://api.groq.com/openai/v1/chat/completions', {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${key}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      model,
      temperature: 0.15,
      max_tokens: 900,
      messages,
    }),
    signal: AbortSignal.timeout(14000),
  });

  if (!resp.ok) return null;
  const data = await resp.json();
  const text = (data?.choices?.[0]?.message?.content || '').trim();
  return text ? { text, provider: `groq:${model}` } : null;
}

async function callCloudflareAi(systemPrompt, history, userPrompt) {
  const accountId = (process.env.CF_ACCOUNT_ID || '').trim();
  const token = (process.env.CF_API_TOKEN || '').trim();
  if (!accountId || !token) return null;

  const url = `https://api.cloudflare.com/client/v4/accounts/${accountId}/ai/run/@cf/meta/llama-3.1-8b-instruct`;
  const messages = [
    { role: 'system', content: systemPrompt },
    ...history.map((h) => ({ role: h.role, content: h.text })),
    { role: 'user', content: userPrompt },
  ];

  const resp = await fetch(url, {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${token}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      temperature: 0.15,
      max_tokens: 900,
      messages,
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
    const persona = VALID_PERSONAS.has(body.persona) ? body.persona : 'tafsir';
    const isFatwaSensitive = Boolean(body.isFatwaSensitive);
    const rawSources = Array.isArray(body.sources) ? body.sources.slice(0, 4) : [];
    const history = sanitizeHistory(body.history);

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
      persona,
      isFatwaSensitive,
    });
    const userPrompt = buildContextPrompt(question, validSources);

    let result = null;
    try {
      result = await callGemini(systemPrompt, history, userPrompt);
    } catch (_) {}
    if (!result) {
      try {
        result = await callGroq(systemPrompt, history, userPrompt);
      } catch (_) {}
    }
    if (!result) {
      try {
        result = await callCloudflareAi(systemPrompt, history, userPrompt);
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
      persona,
      historyTurnsUsed: history.length,
    });
  } catch (err) {
    return res.status(500).json({
      error: 'chat_failed',
      message: String(err?.message || err),
    });
  }
}
