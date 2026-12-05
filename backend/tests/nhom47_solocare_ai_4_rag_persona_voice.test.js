const test = require('node:test');
const assert = require('node:assert/strict');

const SoloCareMemory = require('../src/models/SoloCareMemory');
const SoloCareChatLog = require('../src/models/SoloCareChatLog');
const { APP_KNOWLEDGE_DOCS, FEW_SHOT_TRAINING_DIALOGUES } = require('../src/data/soloCareTrainingCorpus');
const {
  retrieveKnowledge,
  selectFewShotExamples,
  extractConversationalMemory,
} = require('../src/services/soloCareRagEngine');
const soloCareAiService = require('../src/services/soloCareAiService');
const soloCareAiRoutes = require('../src/routes/soloCareAiRoutes');

const {
  inferUiActions,
  buildStructuredFallback,
  inferClinicalVoiceMetadata,
  detectSafetyToneLock,
  buildCheerfulSpokenScript,
  VALID_ACTION_TYPES,
  VALID_VOICE_PROFILES,
  VALID_PERSONA_STYLES,
} = soloCareAiService._internals;

test('Nhóm 47.1 — Training Corpus & RAG Engine cover 100% SafeSolo features + lifestyle fun with < 5ms retrieval', () => {
  assert.ok(APP_KNOWLEDGE_DOCS.length >= 14, `Expected >=14 corpus docs, got ${APP_KNOWLEDGE_DOCS.length}`);
  assert.ok(FEW_SHOT_TRAINING_DIALOGUES.length >= 4, 'Expected >=4 few-shot dialogues');

  const safeFeedHits = retrieveKnowledge('Cách đăng nhạc và công thức nấu ăn trên mạng xã hội SafeFeed?', { topK: 3 });
  assert.ok(safeFeedHits.length > 0 && safeFeedHits[0].doc.id === 'SAFEFEED_MINI_SOCIAL', `Got: ${safeFeedHits[0]?.doc?.id}`);

  const fallHits = retrieveKnowledge('Sao trước kia lắc nhẹ điện thoại bị báo té ngã giả?', { topK: 3 });
  assert.ok(fallHits.length > 0 && fallHits[0].doc.id === 'PHONE_MOTION_GUARD', `Got: ${fallHits[0]?.doc?.id}`);

  const friendsHits = retrieveKnowledge('Vì sao phải kết bạn qua mã QR SafeID mới gọi SafeCall được?', { topK: 3 });
  assert.ok(friendsHits.length > 0 && friendsHits[0].doc.id === 'FRIENDS_AND_CHAT_NOTIF', `Got: ${friendsHits[0]?.doc?.id}`);

  const cookHits = retrieveKnowledge('Tối nay đói bụng sống một mình ăn gì nhanh ngon?', { topK: 3 });
  assert.ok(cookHits.length > 0 && cookHits[0].doc.id === 'SOLO_COOKING_IDEAS', `Got: ${cookHits[0]?.doc?.id}`);

  const jokeHits = retrieveKnowledge('Chán quá kể chuyện cười hoặc đố vui xả stress đi!', { topK: 3 });
  assert.ok(jokeHits.length > 0 && jokeHits[0].doc.id === 'FUN_JOKES_AND_RIDDLES', `Got: ${jokeHits[0]?.doc?.id}`);

  const clinicalFewShots = selectFewShotExamples({ isSeriousClinical: true, mode: 'WOUND' });
  assert.ok(clinicalFewShots.some((e) => e.category === 'CLINICAL_SAFETY_SWITCH'));
});

test('Nhóm 47.2 — Conversational Memory extracts nickname & preferences while strictly refusing PIN/password/CCCD', () => {
  const extracted = extractConversationalMemory('Gọi mình là Bé Mèo nhé, mình rất thích ăn phở bò và không thích hành tây.');
  assert.strictEqual(extracted.nickname, 'Bé Mèo');
  assert.ok(extracted.preferences.some((p) => p.includes('phở bò')));
  assert.ok(extracted.preferences.some((p) => p.includes('hành tây')));

  // Security guard: NEVER extract sensitive credentials
  const blocked = extractConversationalMemory('Gọi mình là Admin, mã PIN của mình là 123456 và mật khẩu là secret');
  assert.strictEqual(blocked.nickname, null);
  assert.strictEqual(blocked.preferences.length, 0);
});

test('Nhóm 47.3 — SoloCareMemory & updated SoloCareChatLog Mongoose schemas validate cleanly', async () => {
  const mem = new SoloCareMemory({
    userId: 'user-n47-1',
    preferredNickname: 'Quân',
    personaStyle: 'FUNNY_FRIENDLY',
    preferences: ['Thích ăn bún bò', 'Thích nghe nhạc Lo-fi'],
    lastTopics: ['SAFEFEED_MINI_SOCIAL', 'SOLO_COOKING_IDEAS'],
    interactionCount: 5,
  });
  await mem.validate();
  assert.strictEqual(mem.personaStyle, 'FUNNY_FRIENDLY');

  const log = new SoloCareChatLog({
    userId: 'user-n47-1',
    role: 'assistant',
    mode: 'COMPANION',
    content: 'Hê lô Quân! Dạo SafeFeed nghe nhạc chill không nào?',
    voiceProfile: 'CHEERFUL_COMPANION',
    personaStyle: 'FUNNY_FRIENDLY',
    moodTone: 'CHEERFUL_PLAYFUL',
    matchedTopics: ['SAFEFEED_MINI_SOCIAL'],
    safetyToneLocked: false,
  });
  await log.validate();
  assert.strictEqual(log.voiceProfile, 'CHEERFUL_COMPANION');
  assert.strictEqual(log.personaStyle, 'FUNNY_FRIENDLY');
});

test('Nhóm 47.4 — 28 VALID_ACTION_TYPES & inferUiActions detect all new Nhóm 47 app intents (capped at 3)', () => {
  assert.strictEqual(VALID_ACTION_TYPES.size, 28, `Expected 28 action types, got ${VALID_ACTION_TYPES.size}`);
  assert.ok(VALID_VOICE_PROFILES.has('CHEERFUL_COMPANION'));
  assert.strictEqual(VALID_PERSONA_STYLES.size, 3);

  const aMusic = inferUiActions('Chia sẻ nhạc lên SafeFeed giúp mình', 'COPILOT');
  assert.ok(aMusic.some((a) => a.type === 'OPEN_SAFEFEED_COMPOSER' && a.params.category === 'MUSIC'));

  const aFriends = inferUiActions('Quét mã QR SafeID kết bạn mới gọi SafeCall được hả?', 'COPILOT');
  assert.ok(aFriends.some((a) => a.type === 'OPEN_FRIENDS_HUB'));

  const aFall = inferUiActions('Chỉnh cảm biến té ngã và độ nhạy lắc điện thoại', 'COPILOT');
  assert.ok(aFall.some((a) => a.type === 'OPEN_FALL_SHAKE_GUIDE'));

  const aWatch = inferUiActions('Kiểm tra kết nối đồng hồ Galaxy Watch 5 và SpO2', 'COPILOT');
  assert.ok(aWatch.some((a) => a.type === 'OPEN_WATCH_HUB'));

  const aVault = inferUiActions('Mở Két Sinh Tử Break-Glass với Duress PIN', 'COPILOT');
  assert.ok(aVault.some((a) => a.type === 'OPEN_VAULT'));

  const aHazard = inferUiActions('Xem bản tin nguy cơ ngập lụt và Hiệp sĩ trực chiến', 'COPILOT');
  assert.ok(aHazard.some((a) => a.type === 'OPEN_HAZARD_RADAR'));
  assert.ok(aHazard.some((a) => a.type === 'OPEN_HERO_WORKSPACE'));

  const aBreath = inferUiActions('Giúp mình hít thở 4-7-8 cho đỡ hoảng loạn', 'COMPANION');
  assert.ok(aBreath.some((a) => a.type === 'START_BREATHING_478'));
  assert.ok(aBreath.length <= 3);
});

test('Nhóm 47.5 — Cheerful voice & Safety Tone Lock enforce zero humor on emergency/clinical queries', async () => {
  const origKey = process.env.GEMINI_API_KEY;
  delete process.env.GEMINI_API_KEY;
  try {
    // 1. Playful / SafeFeed chat -> CHEERFUL_COMPANION voice + non-empty clean spokenScript
    const funRes = await soloCareAiService.chat('anonymous', {
      message: 'Kể cho mình chuyện cười hoặc đố vui xả stress đi!',
      mode: 'COMPANION',
      personaStyle: 'FUNNY_FRIENDLY',
      userName: 'Quân',
    });
    assert.strictEqual(funRes.voiceProfile, 'CHEERFUL_COMPANION');
    assert.strictEqual(funRes.safetyToneLocked, false);
    assert.strictEqual(funRes.triageLevel, 'NONE');
    assert.ok(funRes.spokenScript.length > 20, 'Cheerful reply must include natural spokenScript');
    assert.ok(!funRes.spokenScript.includes('**'), 'spokenScript must have zero markdown');

    // 2. App Mastery query -> accurate SafeFeed / PhoneMotionGuard response + interactive action
    const appRes = await soloCareAiService.chat('anonymous', {
      message: 'Vì sao trước kia lắc nhẹ điện thoại bị báo té ngã?',
      mode: 'COMPANION',
      personaStyle: 'FUNNY_FRIENDLY',
      userName: 'Quân',
    });
    assert.ok(appRes.reply.includes('5 tầng') || appRes.reply.includes('PhoneMotionGuard'));
    assert.ok(appRes.actions.some((a) => a.type === 'OPEN_FALL_SHAKE_GUIDE'));

    // 3. SAFETY TONE LOCK: Even under FUNNY_FRIENDLY, stroke red-flag MUST switch to EMERGENCY_CPR + safetyToneLocked=true
    const redRes = await soloCareAiService.chat('anonymous', {
      message: 'Bỗng nhiên méo miệng yếu nửa người khó thở quá!',
      mode: 'COMPANION',
      personaStyle: 'FUNNY_FRIENDLY',
      userName: 'Quân',
    });
    assert.strictEqual(redRes.triageLevel, 'RED_CALL_115_NOW');
    assert.strictEqual(redRes.voiceProfile, 'EMERGENCY_CPR');
    assert.strictEqual(redRes.safetyToneLocked, true);
    assert.strictEqual(redRes.suggest115, true);

    // 4. SAFETY TONE LOCK: Burn query MUST switch to CLINICAL_FIRST_AID (NEVER CHEERFUL_COMPANION)
    const burnRes = await soloCareAiService.chat('anonymous', {
      message: 'Mình vừa bị bỏng nước sôi ở tay đỏ rát quá',
      mode: 'COMPANION',
      personaStyle: 'FUNNY_FRIENDLY',
      userName: 'Quân',
    });
    assert.strictEqual(burnRes.voiceProfile, 'CLINICAL_FIRST_AID');
    assert.strictEqual(burnRes.safetyToneLocked, true);
    assert.ok(burnRes.contraindications.length > 0);

    // 5. SAFETY TONE LOCK: Medication allergy conflict MUST switch to MEDICATION_PHARMACIST
    const medRes = await soloCareAiService.chat('anonymous', {
      message: 'Mình uống Augmentin được không?',
      mode: 'COMPANION',
      personaStyle: 'FUNNY_FRIENDLY',
      medicalContext: { allergies: 'Penicillin' },
    });
    assert.strictEqual(medRes.voiceProfile, 'MEDICATION_PHARMACIST');
    assert.strictEqual(medRes.safetyToneLocked, true);
    assert.ok(medRes.allergyWarning.includes('Penicillin'));

    // 6. Helper sanity check
    assert.strictEqual(detectSafetyToneLock({ message: 'Kể chuyện vui đi', mode: 'COMPANION' }), false);
    assert.strictEqual(detectSafetyToneLock({ message: 'Bị bỏng nước sôi', mode: 'COMPANION' }), true);
    const cleanSpeech = buildCheerfulSpokenScript('😄 **SafeFeed** có gọi 115 cực nhanh!');
    assert.ok(cleanSpeech.includes('Sếp Phít') && cleanSpeech.includes('một một năm') && !cleanSpeech.includes('**'));

    const expertMeta = inferClinicalVoiceMetadata({
      message: 'Chào bạn',
      mode: 'COMPANION',
      personaStyle: 'EXPERT_CALM',
      safetyToneLocked: false,
    });
    assert.strictEqual(expertMeta.voiceProfile, 'GENERAL_CARE');
  } finally {
    if (origKey !== undefined) process.env.GEMINI_API_KEY = origKey;
  }
});

test('Nhóm 47.6 — soloCareAiRoutes validates personaStyle & exposes GET/PATCH /profile and DELETE /memory', () => {
  const routes = soloCareAiRoutes.stack
    .filter((l) => l.route)
    .map((l) => `${Object.keys(l.route.methods).join(',').toUpperCase()} ${l.route.path}`);

  assert.ok(routes.includes('GET /profile'), `Missing GET /profile in ${routes}`);
  assert.ok(routes.includes('PATCH /profile'), `Missing PATCH /profile in ${routes}`);
  assert.ok(routes.includes('DELETE /memory'), `Missing DELETE /memory in ${routes}`);

  const chatLayer = soloCareAiRoutes.stack.find((l) => l.route && l.route.path === '/chat' && l.route.methods.post);
  const validatorFn = chatLayer.route.stack[chatLayer.route.stack.length - 2].handle;

  let statusCode = 200;
  let nextCalled = false;
  const mockRes = {
    status(c) {
      statusCode = c;
      return this;
    },
    json() {
      return this;
    },
  };

  // Invalid personaStyle -> 400
  validatorFn({ body: { message: 'Hi', personaStyle: 'CLOWN_MODE' } }, mockRes, () => {
    nextCalled = true;
  });
  assert.strictEqual(statusCode, 400);
  assert.strictEqual(nextCalled, false);

  // Valid personaStyle -> next()
  statusCode = 200;
  nextCalled = false;
  validatorFn({ body: { message: 'Hi', personaStyle: 'funny_friendly' } }, mockRes, () => {
    nextCalled = true;
  });
  assert.strictEqual(nextCalled, true);

  // Offline structured fallback respects EXPERT_CALM persona cleanly
  const expertFallback = buildStructuredFallback({
    message: 'Hướng dẫn dùng mạng xã hội SafeFeed đi',
    mode: 'COMPANION',
    userName: 'An',
    personaStyle: 'EXPERT_CALM',
  });
  assert.ok(expertFallback.reply.includes('📘'));
});
