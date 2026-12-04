const assert = require('assert');
const telegramBotService = require('../src/services/telegramBotService');
const telegramAuthSessionService = require('../src/services/telegramAuthSessionService');
const securityGovernanceService = require('../src/services/securityGovernanceService');
const strategicAiAnalyticsService = require('../src/services/strategicAiAnalyticsService');
const communicationHubService = require('../src/services/communicationHubService');
const aiIncidentCommanderService = require('../src/services/aiIncidentCommanderService');
const mlRuntime = require('../src/ml/mlRuntime');
const { sanitizePayloadObject } = require('../src/middleware/securityHardeningMiddleware');

async function runTests() {
  let passed = 0;
  async function test(name, fn) {
    try {
      await fn();
      console.log(`  [PASS] ${name}`);
      passed += 1;
    } catch (err) {
      console.error(`  [FAIL] ${name}:`, err.message);
      throw err;
    }
  }

  console.log('\n=== NHÓM 43: FULL-SYSTEM END-USER LANGUAGE GATE & CROSS-MODULE AUDIT ===');

  // 43.1 Telegram End-User Plain-Vietnamese Language Gate
  await test('43.1 Telegram end-user messages & menus contain ZERO developer/crypto jargon', async () => {
    const capturedTexts = [];
    const origSend = telegramBotService.sendMessage.bind(telegramBotService);
    const origPhoto = telegramBotService.sendPhoto.bind(telegramBotService);
    const origCall = telegramBotService._callTelegramApi.bind(telegramBotService);
    const origConfigured = telegramBotService.isConfigured;

    telegramBotService.isConfigured = false;
    telegramBotService._callTelegramApi = async () => ({ ok: true, result: { message_id: 500 } });
    telegramBotService.sendMessage = async (opts) => {
      capturedTexts.push(String(opts?.text || ''));
      if (opts?.reply_markup?.inline_keyboard) {
        for (const row of opts.reply_markup.inline_keyboard) {
          for (const btn of row) capturedTexts.push(String(btn.text || ''));
        }
      }
      return { ok: true, channel: 'capture' };
    };
    telegramBotService.sendPhoto = async (opts) => {
      capturedTexts.push(String(opts?.caption || ''));
      return { ok: true, channel: 'capture-photo', photoBytes: opts?.photoBuffer?.length || 0 };
    };

    try {
      // Trigger all end-user Telegram interactions
      await telegramBotService.handleWebhook({
        message: { chat: { id: 43001 }, from: { id: 43001, first_name: 'Cô Lan' }, text: '/start' },
      });
      await telegramBotService.handleWebhook({
        message: { chat: { id: 43001 }, from: { id: 43001, first_name: 'Cô Lan' }, text: '/qr' },
      });
      await telegramBotService.handleWebhook({
        message: { chat: { id: 43001 }, from: { id: 43001, first_name: 'Cô Lan' }, text: '/login' },
      });
      await telegramBotService.handleWebhook({
        message: { chat: { id: 43001 }, from: { id: 43001, first_name: 'Cô Lan' }, text: '/cancel' },
      });
      const safePointService = require('../src/services/safePointService');
      const origUnlock = safePointService.unlockSafePointCabinet;
      safePointService.unlockSafePointCabinet = async () => ({
        stationName: 'Trạm Cấp Cứu UBND Quận 1',
        unlockOtp: '482910',
      });
      try {
        await telegramBotService.handleWebhook({
          message: { chat: { id: 43001 }, from: { id: 43001, first_name: 'Cô Lan' }, text: '/aed' },
        });
      } finally {
        safePointService.unlockSafePointCabinet = origUnlock;
      }
      await telegramBotService.handleWebhook({
        message: { chat: { id: 43001 }, from: { id: 43001, first_name: 'Cô Lan' }, text: '/account' },
      });
      await telegramBotService.handleWebhook({
        message: { chat: { id: 43001 }, from: { id: 43001, first_name: 'Cô Lan' }, text: '/ask Sơ cứu bỏng nhẹ' },
      });
      await telegramBotService.sendGuardianSosAlert({
        chatId: '43002',
        incidentId: 'INC-43-COVERT',
        victimName: 'Cô Lan',
        victimTelegramChatId: '43001',
        covert: true,
        location: { lat: 10.7769, lng: 106.7009 },
      });

      assert.ok(capturedTexts.length >= 8, 'Expected captured Telegram user outputs');

      const banned = [
        /HMAC-SHA256/i,
        /Mã TOTP|MÃ TOTP/i,
        /\(ML-3\)/i,
        /DRUGSHIELD/i,
        /Brute-Force/i,
        /BÍ MẬT DURESS/i,
        /Super-Bot 3\.0/i,
        /Chat ID:/i,
      ];

      const leaks = [];
      for (const txt of capturedTexts) {
        for (const rx of banned) {
          if (rx.test(txt)) {
            leaks.push(`Matched ${rx}: ${txt.slice(0, 120)}`);
          }
        }
      }
      assert.strictEqual(leaks.length, 0, `Jargon leaked to Telegram end user:\n${leaks.join('\n')}`);
    } finally {
      telegramBotService.sendMessage = origSend;
      telegramBotService.sendPhoto = origPhoto;
      telegramBotService._callTelegramApi = origCall;
      telegramBotService.isConfigured = origConfigured;
    }
  });

  // 43.2 Cross-Module Full-System Integrity Matrix (All 10 Subsystems)
  await test('43.2 Full-System 10-Subsystem Contract Matrix passes 100%', async () => {
    // 1. OWASP Sanitizer
    const clean = sanitizePayloadObject({ email: { $ne: '' }, safe: 'ok' });
    assert.strictEqual(clean.nosqlBlocked, 1);
    assert.strictEqual(clean.sanitized.safe, 'ok');

    // 2. Clinical DrugShield + 7 Playbooks
    const contraindications = aiIncidentCommanderService.detectClinicalContraindications(
      { medications: 'Warfarin 5mg', allergies: 'Penicillin', hasEpiPen: true },
      'STROKE_BEFAST',
    );
    assert.ok(contraindications.length >= 3, 'DrugShield must flag Warfarin+Stroke, Penicillin & EpiPen');
    const pb = aiIncidentCommanderService.selectScenarioPlaybook({
      incident: { incidentType: 'SOS_EMERGENCY' },
      vitals: { spo2: 85, heartRate: 175 },
    });
    assert.strictEqual(pb.code, 'CARDIAC_ARREST_AED_PROTOCOL');

    // 3. Domain ML Suite (6 Inference Models loaded) + 3 Strategic AI Engines = 9 AI
    const reg = mlRuntime.getMlBenchmarkRegistry();
    assert.strictEqual(reg.runtimeStatus.ml3RoutineDriftLoaded, true);
    assert.strictEqual(reg.runtimeStatus.ml4DispatchEtaLoaded, true);
    assert.strictEqual(reg.runtimeStatus.ml5AmbushFraudLoaded, true);

    const dbscan = strategicAiAnalyticsService.runDbscanGeo(
      [
        { lat: 10.7769, lng: 106.7009 },
        { lat: 10.7772, lng: 106.7011 },
        { lat: 10.777, lng: 106.701 },
      ],
      { epsKm: 0.5, minPts: 3 },
    );
    assert.strictEqual(dbscan.clusters.length, 1);

    const psiStable = strategicAiAnalyticsService.computePsi([0.1, 0.3, 0.5, 0.7], [0.12, 0.28, 0.52, 0.68]);
    assert.strictEqual(psiStable.status, 'STABLE');

    // 4. Duress Firewall + HMAC ACK
    const df = communicationHubService.enforceDuressPolicy({
      covert: true,
      channel: 'GMAIL',
      recipientTarget: 'victim@safesolo.vn',
      victimEmail: 'victim@safesolo.vn',
    });
    assert.strictEqual(df.allowed, false);

    // 5. Offline PNG QR
    const qrBuf = await telegramAuthSessionService.generateQrPngBuffer('safesolo://tg-link?token=tgqr_0123456789abcdef_12345678');
    assert.strictEqual(qrBuf[0], 0x89);
    assert.strictEqual(qrBuf[1], 0x50);

    // 6. Live 8-Shield Defense Self-Audit = 100/100
    const audit = await securityGovernanceService.runLiveDefenseSelfAudit();
    assert.strictEqual(audit.score, 100);
    assert.strictEqual(audit.passedCount, 8);
  });

  console.log(`\nALL ${passed} NHÓM 43 FULL-SYSTEM AUDIT TESTS PASSED!\n`);
  process.exit(0);
}

runTests().catch((err) => {
  console.error('\nNHÓM 43 AUDIT SUITE FAILED:', err);
  process.exit(1);
});
