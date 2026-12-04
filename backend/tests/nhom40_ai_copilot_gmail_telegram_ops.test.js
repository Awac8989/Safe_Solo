const assert = require('assert');
const aiIncidentCommanderService = require('../src/services/aiIncidentCommanderService');
const communicationHubService = require('../src/services/communicationHubService');
const emailService = require('../src/services/emailService');
const telegramBotService = require('../src/services/telegramBotService');
const adminPortalRoutes = require('../src/routes/adminPortalRoutes');
const adminEnterpriseRoutes = require('../src/routes/adminEnterpriseRoutes');
const requireApiKey = require('../src/middleware/apiKeyAuth');

async function runTests() {
  let passed = 0;

  async function test(name, fn) {
    try {
      await fn();
      passed += 1;
      console.log(`  ✅ PASS: ${name}`);
    } catch (err) {
      console.error(`  ❌ FAIL: ${name}`);
      console.error(err);
      process.exit(1);
    }
  }

  console.log('\n=== NHÓM 40: AI INCIDENT COMMANDER, GMAIL 115 & TELEGRAM 4-PERSONA SUITE ===');

  await test('40.1 AI Incident Commander: Zero Mock, 7 Playbooks, DrugShield & 4 Q&A Drafting Modes', async () => {
    // 1. Duress P0 Silent Protocol -> MUST hard-block remote siren & forbid victim contact
    const duressBrief = aiIncidentCommanderService.buildBriefingFromContext({
      incident: {
        _id: 'INC-DURESS-01',
        incidentType: 'DURESS_SILENT_SOS',
        severityLevel: 'P0_SILENT',
        covert: true,
        status: 'OPEN',
        createdAt: new Date(Date.now() - 2 * 60 * 1000),
      },
      victim: { fullName: 'Nguyễn Minh A' },
      medical: {
        bloodType: 'O-',
        bloodTypeVerified: true,
        severeAllergies: 'Penicillin',
        medications: 'Warfarin 5mg',
        hasEpiPen: true,
        implantedDevices: 'Máy tạo nhịp tim',
      },
      guardians: [{ name: 'Chị Lan', email: 'lan@safesolo.test' }],
      ambushEval: { score: 18, xaiTopDrivers: [] },
    });

    const serialized = JSON.stringify(duressBrief);
    assert.strictEqual(serialized.includes('Lê Hữu Phước'), false, 'Must NOT contain legacy hardcoded mock hero');
    assert.strictEqual(serialized.includes('Hen suyễn nhẹ'), false, 'Must NOT contain legacy hardcoded mock condition');
    assert.strictEqual(duressBrief.playbook.code, 'SILENT_DURESS_PROTOCOL');
    assert.strictEqual(duressBrief.playbook.forbidRemoteSiren, true);
    assert.strictEqual(duressBrief.playbook.forbidVictimContact, true);
    const sirenStep = duressBrief.sopSteps.find((s) => s.code === 'SOP_REMOTE_SIREN_OR_COVERT_VAULT');
    assert.strictEqual(sirenStep.mode, 'HARD_BLOCKED');
    assert.strictEqual(sirenStep.hardBlockedSiren, true);

    // 2. Stroke BE-FAST + Warfarin -> DrugShield flags bleeding/INR warning
    const strokeBrief = aiIncidentCommanderService.buildBriefingFromContext({
      incident: {
        _id: 'INC-STROKE-02',
        incidentType: 'STROKE_BEFAST_EMERGENCY',
        status: 'OPEN',
        vitals: { heartRate: 112, spo2: 93 },
      },
      victim: { fullName: 'Trần Văn B' },
      medical: {
        bloodType: 'A+',
        severeAllergies: 'Penicillin',
        medications: 'Warfarin 5mg',
        implantedDevices: 'Máy tạo nhịp tim',
      },
      ambushEval: { score: 10, xaiTopDrivers: [] },
    });
    assert.strictEqual(strokeBrief.playbook.code, 'STROKE_BEFAST_PROTOCOL');
    assert.ok(strokeBrief.clinicalContraindications.length >= 3, 'Must detect Warfarin, Penicillin & Pacemaker warnings');

    // 3. Ambush High Risk (ML-5 >= 60) -> enforces Buddy-Pair
    const ambushBrief = aiIncidentCommanderService.buildBriefingFromContext({
      incident: { _id: 'INC-AMB-03', incidentType: 'SECURITY_SOS', status: 'OPEN' },
      victim: { fullName: 'Tài khoản lạ' },
      ambushEval: { score: 78, xaiTopDrivers: [{ labelVi: 'Tài khoản mới tạo' }] },
    });
    assert.strictEqual(ambushBrief.playbook.code, 'AMBUSH_FRAUD_GUARD_PROTOCOL');
    assert.strictEqual(ambushBrief.playbook.enforceBuddyPair, true);

    // 4. Deterministic AI Q&A 4 Modes
    for (const mode of ['SBAR_RADIO', 'DRUG_SAFETY', 'HERO_STRATEGY', 'FAMILY_REASSURE']) {
      const ans = aiIncidentCommanderService.buildDeterministicCopilotAnswer(strokeBrief, '', mode);
      assert.ok(ans.answerVi.length > 40, `Mode ${mode} must produce substantive Vietnamese brief`);
    }
    const duressFamilyMsg = aiIncidentCommanderService.buildDeterministicCopilotAnswer(duressBrief, '', 'FAMILY_REASSURE');
    assert.ok(duressFamilyMsg.answerVi.includes('TUYỆT ĐỐI KHÔNG gọi điện'), 'Duress family draft must forbid calling victim');
  });

  await test('40.2 CommunicationHub & Gmail: Duress Firewall, 1-Click HMAC ACK, Dedup & 6 Domain Workflows', async () => {
    communicationHubService.resetCommunicationHubForTests();

    // 1. Duress Firewall MUST block sending email to victim's own inbox
    const blockedRes = await emailService.sendMail({
      to: 'victim@safesolo.test',
      subject: 'Test Duress Leak',
      html: '<p>Test</p>',
      meta: {
        covert: true,
        victimEmail: 'victim@safesolo.test',
        templateType: 'SOS_DURESS_COVERT',
      },
    });
    assert.strictEqual(blockedRes.blockedByDuress, true, 'Duress Firewall must block victim inbox');

    // 2. Duress SOS Email omits victim tel: link and never falls back to victim email
    const duressEmail = await emailService.sendSosEmergencyAlertEmail({
      to: ['guardian@safesolo.test'],
      victimName: 'Nguyễn Văn Duress',
      victimPhone: '0909123456',
      victimEmail: 'victim@safesolo.test',
      triggerSource: 'DURESS_PIN',
      covert: true,
      incidentId: 'INC-D-40',
      medicalProfile: { bloodType: 'O+', bloodTypeVerified: true },
    });
    assert.strictEqual(duressEmail.ok, true);
    const lastHtml = emailService.outbox[0]?.html || '';
    assert.strictEqual(lastHtml.includes('tel:0909123456'), false, 'Duress email MUST NOT include tel: link to victim');
    assert.ok(lastHtml.includes('TUYỆT ĐỐI KHÔNG GỌI ĐIỆN'), 'Duress email must warn not to call victim');
    assert.ok(lastHtml.includes('/public/comms/email-ack?token='), 'SOS email must embed HMAC 1-Click ACK links');

    // 3. HMAC 1-Click ACK token validation & tamper rejection
    const validTok = communicationHubService.createEmailAckToken({
      incidentId: 'INC-ACK-1',
      guardianName: 'Anh Hai',
      ackStatus: 'ACK_EN_ROUTE',
    });
    const okCheck = communicationHubService.verifyEmailAckToken(validTok);
    assert.strictEqual(okCheck.valid, true);
    assert.strictEqual(okCheck.incidentId, 'INC-ACK-1');
    const tampered = communicationHubService.verifyEmailAckToken(`${validTok}x`);
    assert.strictEqual(tampered.valid, false);

    // 4. All 4 new Gmail enterprise templates + Dedup guard
    const sbarRes = await emailService.sendHospital115SbarPreAlertEmail({
      to: 'hospital115@safesolo.test',
      incidentId: 'INC-SBAR-1',
      docNumber: 'BB-115-2026-0099',
      drugContraindications: ['Tránh Warfarin'],
      medical: { bloodType: 'B+', bloodTypeVerified: true },
    });
    assert.strictEqual(sbarRes.ok, true);
    // Immediate repeat must be deduplicated
    const sbarDup = await emailService.sendHospital115SbarPreAlertEmail({
      to: 'hospital115@safesolo.test',
      incidentId: 'INC-SBAR-1',
      docNumber: 'BB-115-2026-0099',
    });
    assert.strictEqual(sbarDup.skippedDuplicate, true, 'Duplicate SBAR email within 45s must be deduped');

    const docRes = await emailService.sendOfficialDocumentIssuedEmail({
      to: 'hero@safesolo.test',
      document: { docNumber: 'QD-KYC-2026-001', title: 'Quyết định KYC', contentHash: 'abcdef1234567890' },
    });
    assert.strictEqual(docRes.ok, true);

    const welfareRes = await emailService.sendProactiveWelfareAlertEmail({
      to: 'family@safesolo.test',
      userName: 'Bác Hùng',
    });
    assert.strictEqual(welfareRes.ok, true);

    const digestRes = await emailService.sendTocShiftDigestEmail({
      to: 'commander@safesolo.test',
      executiveSummary: { readinessScore: 92, policyVersion: 2, sla: { overallSlaScore: 95, breaches: [] } },
    });
    assert.strictEqual(digestRes.ok, true);

    const logsData = await communicationHubService.listCommunicationLogs({ limit: 30 });
    assert.ok(logsData.logs.length >= 6, 'CommunicationLog must capture all enterprise Gmail dispatches');
    assert.ok(logsData.summary.blockedDuress >= 1);
  });

  await test('40.3 Telegram Bot 4 Personas: Deep-Link Bind (<=64 chars), RBAC Gate, Duress Firewall & Zero-Impersonation', async () => {
    communicationHubService.resetCommunicationHubForTests();

    // Stub Telegram network API cleanly for offline deterministic unit testing
    const origCall = telegramBotService._callTelegramApi.bind(telegramBotService);
    const origConfigured = telegramBotService.isConfigured;
    telegramBotService.isConfigured = false;
    telegramBotService._callTelegramApi = async () => ({ ok: true, result: { message_id: 999 } });

    try {
      // 1. Deep-Link token MUST fit Telegram's 64-character /start payload limit
      const bind = communicationHubService.createTelegramBindToken({
        targetType: 'TOC_ADMIN',
        targetId: 'admin_01',
        name: 'Đoàn Minh Quân',
        email: 'admin@safesolo.vn',
        role: 'superadmin',
        badgeNumber: 'TOC-ADMIN-01',
      });
      assert.ok(bind.token.length <= 64, `Telegram /start token must be <=64 chars, got ${bind.token.length}`);

      // 2. Unauthorized chat clicking toc_cmd MUST be denied
      const denied = await telegramBotService.handleCallbackQuery({
        id: 'cb-1',
        data: 'toc_cmd:dispatch:INC-999',
        from: { id: 888888, first_name: 'Stranger' },
        message: { chat: { id: 888888 }, message_id: 1 },
      });
      assert.strictEqual(denied.unauthorized, true, 'Unbound user must be blocked from toc_cmd');

      // 3. Unlinked stranger clicking accept_incident MUST be rejected (ZERO impersonation!)
      const heroDenied = await telegramBotService.handleCallbackQuery({
        id: 'cb-2',
        data: 'accept_incident:INC-999',
        from: { id: 777777, first_name: 'Random' },
        message: { chat: { id: 777777 }, message_id: 2 },
      });
      assert.strictEqual(heroDenied.ok, false);
      assert.strictEqual(heroDenied.reason, 'HERO_KYC_REQUIRED');

      // 4. Deep-link /start bind_... binds TOC Commander cleanly
      const boundRes = await telegramBotService.handleWebhook({
        message: {
          chat: { id: 555111 },
          from: { id: 555111, first_name: 'Quan', username: 'toc_quan' },
          text: `/start ${bind.token}`,
        },
      });
      assert.strictEqual(boundRes.ok, true);
      assert.strictEqual(boundRes.action, 'toc_bound');
      const binding = await communicationHubService.getTocBindingByChatId('555111');
      assert.strictEqual(binding.role, 'superadmin');

      // 5. Duress Firewall blocks sending Guardian SOS to victim's own Telegram
      const tgDuress = await telegramBotService.sendGuardianSosAlert({
        chatId: '444222',
        incidentId: 'INC-D-TG',
        victimName: 'Nạn nhân Duress',
        victimTelegramChatId: '444222',
        covert: true,
      });
      assert.strictEqual(tgDuress.blockedByDuress, true);
    } finally {
      telegramBotService._callTelegramApi = origCall;
      telegramBotService.isConfigured = origConfigured;
    }
  });

  await test('40.4 Routes & Public Email ACK Auth Whitelist verified', async () => {
    // Public email-ack path must pass apiKeyAuth without x-api-key header
    let passedPublic = false;
    requireApiKey(
      { path: '/public/comms/email-ack', method: 'GET', headers: {}, query: {} },
      { status: () => ({ json: () => {} }) },
      () => { passedPublic = true; },
    );
    assert.strictEqual(passedPublic, true, '/public/comms/email-ack must bypass API key check');

    const portalPaths = adminPortalRoutes.stack
      .filter((l) => l.route)
      .map((l) => `${Object.keys(l.route.methods)[0].toUpperCase()} ${l.route.path}`);
    assert.ok(portalPaths.includes('POST /incidents/:id/ai-copilot/ask'));

    const entPaths = adminEnterpriseRoutes.stack
      .filter((l) => l.route)
      .map((l) => `${Object.keys(l.route.methods)[0].toUpperCase()} ${l.route.path}`);
    for (const expected of [
      'GET /comms/logs',
      'POST /comms/logs/:id/retry',
      'POST /comms/telegram/bind-link',
      'GET /comms/telegram/bindings',
      'DELETE /comms/telegram/bindings/:id',
      'POST /comms/gmail/send-sla-digest',
      'POST /comms/test-scenario',
    ]) {
      assert.ok(entPaths.includes(expected), `Missing enterprise comms route: ${expected}`);
    }
  });

  console.log(`\n🎉 NHÓM 40 SUITE COMPLETE: ${passed}/4 tests PASSED!\n`);
}

runTests()
  .then(() => process.exit(0))
  .catch((err) => {
    console.error(err);
    process.exit(1);
  });
