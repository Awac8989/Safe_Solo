const { APP_KNOWLEDGE_DOCS, FEW_SHOT_TRAINING_DIALOGUES } = require('../data/soloCareTrainingCorpus');

function normalizeVi(str) {
  return String(str || '')
    .toLowerCase()
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .replace(/đ/g, 'd')
    .replace(/[^a-z0-9\s-]/g, ' ')
    .replace(/\s+/g, ' ')
    .trim();
}

const SYNONYM_GROUPS = [
  ['lac may', 'lac dien thoai', 'rung lac', 'te nga', 'bao nga gia', 'shake sos', 'phone motion guard'],
  ['safefeed', 'mang xa hoi', 'dang bai', 'chia se nhac', 'chia se video', 'dang status', 'bang tin'],
  ['an gi', 'doi bung', 'doi qua', 'nau gi', 'nau an', 'cong thuc', 'mon ngon', 'bua toi', 'com toi'],
  ['chuyen cuoi', 'ke chuyen vui', 'do vui', 'chan qua', 'xa stress', 'hai huoc', 'choc cuoi'],
  ['ket ban', 'safeid', 'quet qr', 'goi dien', 'goi video', 'safecall', 'nhan tin', 'khong goi duoc'],
  ['ket sinh tu', 'break glass', 'may tinh nguy trang', 'duress pin', 'pin gia', 'bao dong cam'],
  ['ho tong', 'safe ride', 'live journey', 've khuya', 'di dem', 'hen gio', 'goi gia', 'fake call'],
  ['diem danh', 'dead man', 'chu ky', 'nhac chuong', 'khien dem', 'night shield'],
  ['ho so y te', 'nhom mau', 'uong thuoc', 'drugshield', 'di ung', 'tuong tac thuoc'],
  ['hiep si', 'kyc', 'aed', 'safepoint', 'sbar', 'ban tin nguy co', 'telegram'],
  ['watch', 'dong ho', 'galaxy watch', 'spo2', 'hrv', 'afib'],
];

function tokenize(normStr) {
  return normStr.split(' ').filter((w) => w.length >= 2);
}

function buildBigrams(tokens) {
  const out = [];
  for (let i = 0; i + 1 < tokens.length; i += 1) {
    out.push(`${tokens[i]} ${tokens[i + 1]}`);
  }
  return out;
}

function buildCharTrigrams(normStr) {
  const compact = normStr.replace(/\s+/g, ' ').trim();
  const out = [];
  for (let i = 0; i + 3 <= compact.length; i += 1) {
    out.push(compact.slice(i, i + 3));
  }
  return out;
}

function buildFeatureCounts(normStr) {
  const counts = new Map();
  for (const tok of tokenize(normStr)) {
    counts.set(`w:${tok}`, (counts.get(`w:${tok}`) || 0) + 1);
  }
  for (const tri of buildCharTrigrams(normStr)) {
    counts.set(`c:${tri}`, (counts.get(`c:${tri}`) || 0) + 0.35);
  }
  return counts;
}

// Pre-index all knowledge docs once at startup (< 2ms) with TF-IDF cosine vectors (Nhóm 64 P2-A5)
const RAW_INDEXED_DOCS = APP_KNOWLEDGE_DOCS.map((doc) => {
  const normKeywords = (doc.keywords || []).map(normalizeVi).filter(Boolean);
  const normBody = normalizeVi(`${doc.title} ${doc.facts} ${normKeywords.join(' ')}`);
  const tokens = new Set(tokenize(normBody));
  const bigrams = new Set(buildBigrams(tokenize(normBody)));
  const featureCounts = buildFeatureCounts(normBody);
  return { doc, normKeywords, normBody, tokens, bigrams, featureCounts };
});

const DOC_FREQ = new Map();
for (const entry of RAW_INDEXED_DOCS) {
  for (const term of entry.featureCounts.keys()) {
    DOC_FREQ.set(term, (DOC_FREQ.get(term) || 0) + 1);
  }
}
const TOTAL_DOCS = Math.max(1, RAW_INDEXED_DOCS.length);

function getIdf(term) {
  const df = DOC_FREQ.get(term) || 0;
  return Math.log((TOTAL_DOCS + 1) / (df + 1)) + 1;
}

const INDEXED_DOCS = RAW_INDEXED_DOCS.map((entry) => {
  const tfidf = new Map();
  let normSq = 0;
  for (const [term, tf] of entry.featureCounts.entries()) {
    const w = (1 + Math.log(tf)) * getIdf(term);
    tfidf.set(term, w);
    normSq += w * w;
  }
  return {
    doc: entry.doc,
    normKeywords: entry.normKeywords,
    normBody: entry.normBody,
    tokens: entry.tokens,
    bigrams: entry.bigrams,
    tfidf,
    tfidfNorm: Math.sqrt(normSq) || 1,
  };
});

/**
 * Nhóm 64 (P2-A5): Tính độ tương đồng Cosine TF-IDF (unigram + char 3-gram chịu lỗi chính tả tiếng Việt).
 */
function computeTfIdfCosine(normQuery, docEntry) {
  const qCounts = buildFeatureCounts(normQuery);
  if (qCounts.size === 0 || !docEntry?.tfidf) return 0;
  let dot = 0;
  let qNormSq = 0;
  for (const [term, tf] of qCounts.entries()) {
    const qw = (1 + Math.log(tf)) * getIdf(term);
    qNormSq += qw * qw;
    const dw = docEntry.tfidf.get(term);
    if (dw) dot += qw * dw;
  }
  const qNorm = Math.sqrt(qNormSq);
  if (!qNorm || !docEntry.tfidfNorm) return 0;
  return dot / (qNorm * docEntry.tfidfNorm);
}

function expandQuery(normQuery) {
  const expanded = [normQuery];
  for (const group of SYNONYM_GROUPS) {
    if (group.some((phrase) => normQuery.includes(phrase))) {
      expanded.push(group.join(' '));
    }
  }
  return expanded.join(' ');
}

/**
 * Truy hồi Top-K tài liệu liên quan nhất bằng BM25-lite + Phrase/Keyword Boost (< 2ms).
 */
function retrieveKnowledge(query, { mode = 'COMPANION', topK = 4 } = {}) {
  const normRaw = normalizeVi(query);
  if (!normRaw) return [];

  const expandedStr = expandQuery(normRaw);
  const queryTokens = tokenize(expandedStr);
  const queryBigrams = buildBigrams(tokenize(normRaw));

  const scored = [];
  for (const entry of INDEXED_DOCS) {
    let score = 0;

    // 1. Strong phrase boost for explicit domain keywords
    for (const kw of entry.normKeywords) {
      if (normRaw.includes(kw)) {
        score += kw.includes(' ') ? 7.5 : 4.5;
      } else if (expandedStr.includes(kw)) {
        score += kw.includes(' ') ? 2.5 : 1.2;
      }
    }

    // 2. Bi-gram overlap
    for (const bg of queryBigrams) {
      if (entry.bigrams.has(bg)) score += 3.0;
    }

    // 3. Unigram BM25-lite token match
    let tokenHits = 0;
    for (const t of queryTokens) {
      if (entry.tokens.has(t)) tokenHits += 1;
    }
    if (tokenHits > 0) {
      score += Math.min(8, tokenHits * 0.9);
    }

    // 3.5 Nhóm 64 (P2-A5): Semantic TF-IDF cosine rerank boost (chịu lỗi chính tả & diễn đạt đồng nghĩa)
    const semanticScore = computeTfIdfCosine(expandedStr, entry);
    if (semanticScore > 0.04) {
      score += semanticScore * 6.0;
    }

    // 4. Mode affinity light boost
    if ((mode === 'WOUND' || mode === 'MEDICATION') && entry.doc.isSeriousClinical) {
      score += 1.5;
    } else if (mode === 'COPILOT' && entry.doc.domain === 'APP_GUIDE') {
      score += 1.2;
    } else if (mode === 'COMPANION' && entry.doc.domain === 'LIFESTYLE_FUN') {
      score += 0.8;
    }

    if (score >= 3.0) {
      scored.push({
        doc: entry.doc,
        score: Number(score.toFixed(2)),
        semanticScore: Number(semanticScore.toFixed(3)),
      });
    }
  }

  scored.sort((a, b) => b.score - a.score);
  return scored.slice(0, topK);
}

/**
 * Chọn các cặp Few-Shot huấn luyện phù hợp nhất cho prompt gửi lên LLM.
 */
function selectFewShotExamples({ isSeriousClinical = false, mode = 'COMPANION' } = {}) {
  if (isSeriousClinical || mode === 'WOUND' || mode === 'MEDICATION') {
    return FEW_SHOT_TRAINING_DIALOGUES.filter(
      (ex) => ex.category === 'CLINICAL_SAFETY_SWITCH' || ex.category === 'APP_MASTERY',
    ).slice(0, 3);
  }
  return FEW_SHOT_TRAINING_DIALOGUES;
}

/**
 * Trích xuất trí nhớ hội thoại thân thiện (biệt danh, sở thích ăn uống/âm nhạc/công việc)
 * — KHÔNG bao giờ lưu mật khẩu, mã PIN hay dữ liệu tài chính!
 */
function extractConversationalMemory(rawMessage) {
  const text = String(rawMessage || '').trim();
  if (!text || text.length > 600) return { nickname: null, preferences: [] };

  const norm = normalizeVi(text);
  // Skip sensitive patterns (PIN / password / CCCD)
  if (norm.includes('mat khau') || norm.includes('password') || norm.includes('ma pin') || norm.includes('cccd')) {
    return { nickname: null, preferences: [] };
  }

  let nickname = null;
  const nickMatch = /(?:gọi\s+(?:mình|tôi|em|anh|chị)\s+là|tên\s+(?:mình|tôi)\s+là|biệt danh\s+là)\s+([A-Za-zÀ-ỹ0-9\s]{2,28})/i.exec(text);
  if (nickMatch && nickMatch[1]) {
    nickname = nickMatch[1]
      .replace(/[.,!?]+$/, '')
      .replace(/\s+(?:nhé|nha|nhỉ|ạ|nghen|hen|nhá|đi|nào|ha)$/i, '')
      .trim()
      .split(/\s+/)
      .slice(0, 3)
      .join(' ');
  }

  const preferences = [];
  const likeMatch = /(?:mình|tôi|em)\s+(?:rất\s+)?(?:thích|mê|khoái|hay ăn|hay nghe)\s+([^.,!?\n]{3,60})/i.exec(text);
  if (likeMatch && likeMatch[1]) {
    preferences.push(`Thích ${likeMatch[1].trim()}`);
  }
  const dislikeMatch = /(?:mình|tôi|em)\s+(?:không thích|không ăn được|ghét)\s+([^.,!?\n]{3,60})/i.exec(text);
  if (dislikeMatch && dislikeMatch[1]) {
    preferences.push(`Không thích ${dislikeMatch[1].trim()}`);
  }
  const roleMatch = /(?:mình|tôi|em)\s+(?:đang học|là sinh viên|đang làm|làm nghề)\s+([^.,!?\n]{3,50})/i.exec(text);
  if (roleMatch && roleMatch[1]) {
    preferences.push(`Công việc/Học tập: ${roleMatch[1].trim()}`);
  }

  return { nickname, preferences };
}

function pickRotatingVariant(doc, userName = 'bạn', seedText = '') {
  const shortName = String(userName || 'bạn').trim().split(/\s+/).pop() || 'bạn';
  if (Array.isArray(doc.variants) && doc.variants.length > 0) {
    let hash = Date.now() >> 12; // gently rotates across turns
    for (let i = 0; i < seedText.length; i += 1) {
      hash = (hash * 31 + seedText.charCodeAt(i)) & 0x7fffffff;
    }
    const chosen = doc.variants[hash % doc.variants.length];
    return chosen.replace(/\{name\}/g, shortName);
  }
  if (doc.cheerfulReply) {
    return doc.cheerfulReply.replace(/\{name\}/g, shortName);
  }
  return doc.facts || '';
}

module.exports = {
  normalizeVi,
  computeTfIdfCosine,
  retrieveKnowledge,
  selectFewShotExamples,
  extractConversationalMemory,
  pickRotatingVariant,
};
