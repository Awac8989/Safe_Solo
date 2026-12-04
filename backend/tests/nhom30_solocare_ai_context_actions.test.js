/* eslint-disable no-console */
const assert = require('assert');
const SoloCareChatLog = require('../src/models/SoloCareChatLog');
const soloCareAiService = require('../src/services/soloCareAiService');
const soloCareAiRoutes = require('../src/routes/soloCareAiRoutes');

const {
  checkDrugAndAllergyConflict,
  inferUiActions,
  buildStructuredFallback,
} = soloCareAiService._internals;

async function runTests() {
  let passed = 0;
  async function test(name, fn) {
    try {
      await fn();
      passed += 1;
      console.log(`  [PASS] ${name}`);
    } catch (err) {
      console.error(`  [FAIL] ${name}:`, err.message);
      throw err;
    }
  }

  console.log('=== Nhóm 30 Phase 1: Backend SoloCare AI 3.0 Context, DrugShield & UI Actions Verification ===');

  await test('1. SoloCareChatLog schema supports COPILOT mode, actions array & contextSummary', async () => {
    const doc = new SoloCareChatLog({
      userId: 'user-n30-1',
      role: 'assistant',
      mode: 'COPILOT',
      content: 'Đã sẵn sàng đổi nhạc chuông điểm danh cho bạn!',
      triageLevel: 'NONE',
      contextSummary: 'Tab: Trang chủ | Nhịp tim: 74 bpm',
      actions: [
        {
          type: 'OPEN_RINGTONE_SETTINGS',
          label: 'Mở cài đặt nhạc chuông',
          subtitle: 'Chọn bài hát MP3 hoặc chuông hệ thống',
          params: { source: 'ai' },
          destructive: false,
        },
      ],
    });
    await doc.validate();
    assert.strictEqual(doc.mode, 'COPILOT');
    assert.strictEqual(doc.actions.length, 1);
    assert.strictEqual(doc.actions[0].type, 'OPEN_RINGTONE_SETTINGS');
    assert.strictEqual(doc.contextSummary, 'Tab: Trang chủ | Nhịp tim: 74 bpm');
  });

  await test('2. checkDrugAndAllergyConflict catches Penicillin, NSAID+Dengue, Warfarin, Liver+Paracetamol & Asthma+Beta-blocker', async () => {
    const wPen = checkDrugAndAllergyConflict('Mình uống Augmentin được không?', 'Dị ứng Penicillin', '', '');
    assert.ok(wPen.includes('Penicillin'), `Expected Penicillin warning, got: ${wPen}`);

    const wDengue = checkDrugAndAllergyConflict('Mình sốt xuất huyết uống Ibuprofen hạ sốt được không?', '', '', '');
    assert.ok(wDengue.toLowerCase().includes('nsaid') || wDengue.toLowerCase().includes('xuất huyết'), `Got: ${wDengue}`);

    const wWarfarin = checkDrugAndAllergyConflict('Uống Aspirin giảm đau đầu nhé', '', '', 'Warfarin 5mg');
    assert.ok(wWarfarin.toLowerCase().includes('chống đông') || wWarfarin.toLowerCase().includes('chảy máu'), `Got: ${wWarfarin}`);

    const wLiver = checkDrugAndAllergyConflict('Uống Panadol 500mg được không?', '', 'Viêm gan B mãn tính', '');
    assert.ok(wLiver.toLowerCase().includes('gan'), `Got: ${wLiver}`);

    const wAsthma = checkDrugAndAllergyConflict('Bác sĩ cho Propranolol', '', 'Hen phế quản', '');
    assert.ok(wAsthma.toLowerCase().includes('hen'), `Got: ${wAsthma}`);

    const safe = checkDrugAndAllergyConflict('Hôm nay trời mát quá', 'Không dị ứng', 'Không bệnh nền', '');
    assert.strictEqual(safe, '');
  });

  await test('3. inferUiActions extracts deterministic UI actions & caps at 3 items', async () => {
    const a1 = inferUiActions('Đổi nhạc chuông điểm danh và điểm danh ngay giúp mình', 'COPILOT', {}, 'NONE');
    const types1 = a1.map((x) => x.type);
    assert.ok(types1.includes('CHECK_IN_NOW'), `Missing CHECK_IN_NOW in ${types1}`);
    assert.ok(types1.includes('OPEN_RINGTONE_SETTINGS'), `Missing OPEN_RINGTONE_SETTINGS in ${types1}`);

    const a2 = inferUiActions('Đặt thời gian chờ điểm danh 12 giờ và bật chế độ tối', 'COPILOT', {}, 'NONE');
    const grace = a2.find((x) => x.type === 'SET_GRACE_HOURS');
    const dark = a2.find((x) => x.type === 'TOGGLE_DARK_MODE');
    assert.ok(grace && grace.params.hours === 12, `Expected SET_GRACE_HOURS=12, got ${JSON.stringify(grace)}`);
    assert.ok(dark && dark.params.enabled === true, `Expected TOGGLE_DARK_MODE=true, got ${JSON.stringify(dark)}`);

    const a3 = inferUiActions('Tôi đi về khuya một mình cần hẹn giờ 45 phút và hộ tống', 'COPILOT', {}, 'NONE');
    const timer = a3.find((x) => x.type === 'START_SAFETY_TIMER');
    const journey = a3.find((x) => x.type === 'START_LIVE_JOURNEY');
    assert.ok(timer && timer.params.minutes === 45, `Expected timer 45m, got ${JSON.stringify(timer)}`);
    assert.ok(journey, 'Expected START_LIVE_JOURNEY');

    const aRed = inferUiActions('Đau thắt ngực khó thở quá', 'COMPANION', {}, 'RED_CALL_115_NOW');
    const call115 = aRed.find((x) => x.type === 'CALL_115');
    assert.ok(call115 && call115.destructive === true, 'RED triage must include destructive CALL_115');
    assert.ok(aRed.length <= 3, 'Actions must be capped at 3');
  });

  await test('4. buildStructuredFallback handles RED emergency, MEDICATION allergy escalation & COPILOT settings', async () => {
    const red = buildStructuredFallback({
      message: 'Bỗng nhiên méo miệng yếu nửa người phải',
      mode: 'COMPANION',
      userName: 'Lan',
    });
    assert.strictEqual(red.triageLevel, 'RED_CALL_115_NOW');
    assert.strictEqual(red.suggest115, true);
    assert.ok(red.actions.some((a) => a.type === 'CALL_115'));

    const med = buildStructuredFallback({
      message: 'Uống Amoxicillin trị viêm họng được không?',
      mode: 'MEDICATION',
      userName: 'Minh',
      allergies: 'Penicillin',
    });
    assert.strictEqual(med.triageLevel, 'YELLOW_SEE_DOCTOR_24H');
    assert.ok(med.allergyWarning.includes('Penicillin'));

    const copilot = buildStructuredFallback({
      message: 'Bật chế độ tối và bật Khiên Đêm giúp mình',
      mode: 'COPILOT',
      userName: 'An',
    });
    assert.strictEqual(copilot.triageLevel, 'NONE');
    assert.ok(copilot.actions.some((a) => a.type === 'TOGGLE_DARK_MODE'));
    assert.ok(copilot.actions.some((a) => a.type === 'TOGGLE_NIGHT_SHIELD'));
  });

  await test('5. soloCareAiService.chat grounds liveContext & returns actions safely offline (no LLM/DB)', async () => {
    const origKey = process.env.GEMINI_API_KEY;
    delete process.env.GEMINI_API_KEY;
    try {
      const res = await soloCareAiService.chat('anonymous', {
        message: 'Tìm trạm AED gần nhất và hướng dẫn ép tim CPR',
        mode: 'COPILOT',
        liveContext: {
          activeTab: 'Trang chủ',
          userName: 'Hùng',
          gracePeriodHours: 24,
          heartRateBpm: 88,
          isNightShieldOn: false,
        },
      });
      assert.ok(typeof res.reply === 'string' && res.reply.length > 10);
      assert.ok(Array.isArray(res.actions) && res.actions.length >= 1);
      const types = res.actions.map((a) => a.type);
      assert.ok(types.includes('OPEN_SAFEPOINTS_MAP') || types.includes('OPEN_CPR_COACH'), `Got actions: ${types}`);
      assert.ok(res.contextSummary.includes('Trang chủ'), `Expected liveContext summary, got: ${res.contextSummary}`);
    } finally {
      if (origKey !== undefined) process.env.GEMINI_API_KEY = origKey;
    }
  });

  await test('6. soloCareAiRoutes mounts rate-limiter and validates empty/oversized message & invalid mode', async () => {
    const chatLayer = soloCareAiRoutes.stack.find((l) => l.route && l.route.path === '/chat' && l.route.methods.post);
    assert.ok(chatLayer, 'POST /chat route must exist');
    assert.ok(chatLayer.route.stack.length >= 3, 'POST /chat must have rate-limit + validator + handler');

    // Run validator middleware directly (second-to-last handler)
    const validatorFn = chatLayer.route.stack[chatLayer.route.stack.length - 2].handle;
    let statusCode = 200;
    let jsonBody = null;
    let nextCalled = false;
    const mockRes = {
      status(c) {
        statusCode = c;
        return this;
      },
      json(b) {
        jsonBody = b;
        return this;
      },
    };

    // Empty message & no image => 400
    validatorFn({ body: { message: '   ', mode: 'COPILOT' } }, mockRes, () => {
      nextCalled = true;
    });
    assert.strictEqual(statusCode, 400);
    assert.strictEqual(nextCalled, false);
    assert.ok(jsonBody && jsonBody.error);

    // Invalid mode => 400
    statusCode = 200;
    validatorFn({ body: { message: 'Hi', mode: 'HACK_MODE' } }, mockRes, () => {
      nextCalled = true;
    });
    assert.strictEqual(statusCode, 400);

    // Oversized message (> 2000 chars) => 400
    statusCode = 200;
    validatorFn({ body: { message: 'a'.repeat(2005), mode: 'COMPANION' } }, mockRes, () => {
      nextCalled = true;
    });
    assert.strictEqual(statusCode, 400);

    // Valid COPILOT payload => next()
    statusCode = 200;
    nextCalled = false;
    validatorFn({ body: { message: 'Điểm danh giúp mình', mode: 'COPILOT' } }, mockRes, () => {
      nextCalled = true;
    });
    assert.strictEqual(nextCalled, true);
  });

  console.log(`\nALL ${passed} NHÓM 30 BACKEND TESTS PASSED!`);
}

runTests().catch((err) => {
  console.error('TEST SUITE FAILED:', err);
  process.exit(1);
});
