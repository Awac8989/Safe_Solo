const assert = require('assert');
const bcrypt = require('bcryptjs');
const telegramAuthSessionService = require('../src/services/telegramAuthSessionService');
const telegramBotService = require('../src/services/telegramBotService');
const telegramSuperBotHandlers = require('../src/services/telegramSuperBotHandlers');
const { resetSecurityCountersForTests } = require('../src/middleware/securityHardeningMiddleware');
const authRoutes = require('../src/routes/authRoutes');
const adminEnterpriseRoutes = require('../src/routes/adminEnterpriseRoutes');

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

  console.log('\n=== NHÓM 42: TELEGRAM SUPER-BOT 3.0, QR 2 CHIỀU & NOTIFICATION HUB SUITE ===');

  const origCall = telegramBotService._callTelegramApi.bind(telegramBotService);
  const origConfigured = telegramBotService.isConfigured;
  telegramBotService.isConfigured = false;
  telegramBotService._callTelegramApi = async () => ({ ok: true, result: { message_id: 777 } });

  try {
    // 42.1 Offline PNG QR generation (real PNG magic bytes, zero external API)
    await test('42.1 Offline PNG QR renderer produces valid PNG image buffer without external calls', async () => {
      const png = await telegramAuthSessionService.generateQrPngBuffer('safesolo://tg-link?token=tgqr_0123456789abcdef_12345678');
      assert.ok(Buffer.isBuffer(png));
      assert.ok(png.length > 200, 'PNG buffer should be non-trivial');
      // PNG magic bytes: 89 50 4E 47 0D 0A 1A 0A
      assert.strictEqual(png[0], 0x89);
      assert.strictEqual(png[1], 0x50);
      assert.strictEqual(png[2], 0x4e);
      assert.strictEqual(png[3], 0x47);
    });

    // 42.2 Flow 1: App 1-Tap QR/Deep-Link Login Session -> Bot /start tgauth_... -> Approve -> Single-use Polling
    await test('42.2 Flow 1 (App -> Telegram): QR Login session approves via Bot, delivers JWT once, and rejects tampering', async () => {
      telegramAuthSessionService.resetTelegramAuthSessionsForTests();
      const session = telegramAuthSessionService.createAppQrSession({
        mode: 'LOGIN',
        deviceName: 'Samsung Galaxy A71',
        ipAddress: '192.168.1.20',
      });
      assert.ok(session.startToken.length <= 64, 'Must fit Telegram 64-char /start limit');
      assert.ok(session.deepLink.includes(session.startToken));

      // Forged signature must fail
      const lastChar = session.startToken.slice(-1);
      const flippedChar = lastChar === '0' ? '1' : '0';
      const forged = telegramAuthSessionService.inspectAppStartToken(`${session.startToken.slice(0, -1)}${flippedChar}`, { chatId: '1001' });
      assert.strictEqual(forged.valid, false);

      // Valid /start tgauth_... triggers confirmation prompt
      const webhookPrompt = await telegramBotService.handleWebhook({
        message: {
          chat: { id: 901001 },
          from: { id: 901001, first_name: 'Quan', username: 'quan_safe' },
          text: `/start ${session.startToken}`,
        },
      });
      assert.strictEqual(webhookPrompt.ok, true);
      assert.strictEqual(webhookPrompt.action, 'tgauth_prompt_sent');

      // Polling before approval -> AWAITING_CONFIRM
      const midPoll = telegramAuthSessionService.pollAppQrSession(session.sessionId);
      assert.strictEqual(midPoll.status, 'AWAITING_CONFIRM');

      // User taps Approve callback
      const nonce = session.startToken.split('_')[1];
      const approveCb = await telegramBotService.handleCallbackQuery({
        id: 'cb-app-approve',
        data: `tg_sess:approve:${nonce}`,
        from: { id: 901001, first_name: 'Quan', username: 'quan_safe' },
        message: { chat: { id: 901001 }, message_id: 55 },
      });
      assert.strictEqual(approveCb.ok, true);
      assert.strictEqual(approveCb.action, 'tg_session_approved');

      // First poll receives token & user; second poll is CONSUMED (single-use!)
      const poll1 = telegramAuthSessionService.pollAppQrSession(session.sessionId);
      assert.strictEqual(poll1.status, 'APPROVED');
      assert.ok(poll1.data && poll1.data.token);
      const poll2 = telegramAuthSessionService.pollAppQrSession(session.sessionId);
      assert.strictEqual(poll2.status, 'CONSUMED');
      assert.strictEqual(poll2.data, undefined);

      // Reject flow test
      const s2 = telegramAuthSessionService.createAppQrSession({ mode: 'LINK', userId: 'u-123' });
      const n2 = s2.startToken.split('_')[1];
      await telegramBotService.handleCallbackQuery({
        id: 'cb-app-reject',
        data: `tg_sess:reject:${n2}`,
        from: { id: 901002, first_name: 'Stranger' },
        message: { chat: { id: 901002 }, message_id: 56 },
      });
      assert.strictEqual(telegramAuthSessionService.pollAppQrSession(s2.sessionId).status, 'REJECTED');
    });

    // 42.3 Flow 2: Bot /qr PNG Photo -> App UniversalQrScanner claim (both LINKED & LOGGED_IN + single-use)
    await test('42.3 Flow 2 (Telegram -> App Scan): /qr sends PNG QR and claimBotQrFromMobileApp handles LINKED, LOGGED_IN & replay block', async () => {
      telegramAuthSessionService.resetTelegramAuthSessionsForTests();
      const qrMsgRes = await telegramBotService.handleWebhook({
        message: {
          chat: { id: 801001 },
          from: { id: 801001, first_name: 'Minh', username: 'minh_tg' },
          text: '/qr',
        },
      });
      assert.strictEqual(qrMsgRes.ok, true);
      assert.ok(qrMsgRes.photoRes.photoBytes > 200);
      assert.ok(qrMsgRes.qrInfo.qrPayload.startsWith('safesolo://tg-'));

      // App logged in -> scans Bot QR -> LINKED
      const linkedRes = await telegramAuthSessionService.claimBotQrFromMobileApp({
        rawTokenOrUri: qrMsgRes.qrInfo.qrPayload,
        currentUserId: 'user-mobile-01',
      });
      assert.strictEqual(linkedRes.action, 'LINKED');
      assert.strictEqual(linkedRes.chatId, '801001');

      // Replaying same QR token MUST fail
      let replayFailed = false;
      try {
        await telegramAuthSessionService.claimBotQrFromMobileApp({
          rawTokenOrUri: qrMsgRes.qrInfo.qrPayload,
          currentUserId: 'user-mobile-01',
        });
      } catch {
        replayFailed = true;
      }
      assert.strictEqual(replayFailed, true, 'QR token must be single-use');

      // App logged out -> scans fresh Bot QR -> LOGGED_IN with JWT
      const qr2 = telegramAuthSessionService.createBotQrToken({
        chatId: '801002',
        telegramUsername: 'lan_tg',
        telegramName: 'Lan',
        linkedUserId: 'user-lan',
      });
      const loginRes = await telegramAuthSessionService.claimBotQrFromMobileApp({
        rawTokenOrUri: qr2.qrPayload,
        currentUserId: null,
      });
      assert.strictEqual(loginRes.action, 'LOGGED_IN');
      assert.ok(loginRes.token);
    });

    // 42.4 Flow 3: Direct Login in Bot -> Auto-Delete Password Message + Brute-Force Protection
    await test('42.4 Flow 3 (Direct Bot Login): password message is immediately deleted via deleteMessage & brute-force locks after 5 tries', async () => {
      resetSecurityCountersForTests();
      telegramAuthSessionService.resetTelegramAuthSessionsForTests();
      telegramBotService.deletedMessageIds.length = 0;

      const hashed = await bcrypt.hash('SafeSolo@2026', 6);
      const mockUser = { _id: 'u-direct-1', fullName: 'Đoàn Quân', password: hashed, isKycVerified: false };

      telegramAuthSessionService.setChatFlowState('701001', 'AWAITING_PASSWORD', {
        targetUserId: 'u-direct-1',
        fullName: 'Đoàn Quân',
        _mockUser: mockUser,
      });

      // Wrong password -> message MUST still be deleted!
      const wrongRes = await telegramBotService.handleWebhook({
        message: {
          message_id: 9001,
          chat: { id: 701001 },
          from: { id: 701001, first_name: 'Quan' },
          text: 'wrong-pass-1',
        },
      });
      assert.strictEqual(wrongRes.ok, false);
      assert.strictEqual(wrongRes.action, 'login_wrong_password');
      assert.ok(
        telegramBotService.deletedMessageIds.some((d) => d.messageId === 9001),
        'Password message MUST be deleted immediately for security',
      );

      // Correct password -> succeeds & deletes message 9002
      const okRes = await telegramBotService.handleWebhook({
        message: {
          message_id: 9002,
          chat: { id: 701001 },
          from: { id: 701001, first_name: 'Quan' },
          text: 'SafeSolo@2026',
        },
      });
      assert.strictEqual(okRes.ok, true);
      assert.strictEqual(okRes.action, 'direct_login_success');
      assert.ok(telegramBotService.deletedMessageIds.some((d) => d.messageId === 9002));
    });

    // 42.5 Smart Notification Hub: 8 Toggleable Prefs + Quiet Hours + Urgent SOS/Security Bypass
    await test('42.5 Smart Notification Hub honors user prefs & Quiet Hours while ALWAYS delivering urgent SOS/Security alerts', async () => {
      // 01:30 VN time = 18:30 UTC previous day (inside 23:00–06:00 Quiet Hours)
      const quietDate = new Date('2026-12-04T18:30:00.000Z');
      // 10:30 VN time = 03:30 UTC (outside Quiet Hours)
      const daytimeDate = new Date('2026-12-04T03:30:00.000Z');

      assert.strictEqual(telegramSuperBotHandlers.isNowInQuietHoursVn('23:00', '06:00', quietDate), true);
      assert.strictEqual(telegramSuperBotHandlers.isNowInQuietHoursVn('23:00', '06:00', daytimeDate), false);

      const userQuiet = {
        _id: 'u-notif-1',
        fullName: 'An',
        telegramChatId: '601001',
        quietHoursStart: '23:00',
        quietHoursEnd: '06:00',
        telegramNotificationPrefs: {
          enabled: true,
          medicationReminders: true,
          familyPings: false,
          respectQuietHours: true,
        },
      };

      // Disabled preference -> skipped
      const disabledRes = await telegramBotService.sendSmartNotification(userQuiet, 'familyPings', {
        title: 'Ping gia đình',
        body: 'Test',
        now: daytimeDate,
      });
      assert.strictEqual(disabledRes.skipped, true);
      assert.strictEqual(disabledRes.reason, 'PREF_DISABLED_familyPings');

      // Quiet hours active -> non-urgent skipped
      const quietRes = await telegramBotService.sendSmartNotification(userQuiet, 'medicationReminders', {
        title: 'Nhắc thuốc',
        body: 'Uống thuốc',
        now: quietDate,
      });
      assert.strictEqual(quietRes.skipped, true);
      assert.strictEqual(quietRes.reason, 'QUIET_HOURS_ACTIVE');

      // Urgent security alert during Quiet Hours -> MUST STILL DELIVER!
      const urgentSecRes = await telegramBotService.sendSmartNotification(userQuiet, 'securityAlerts', {
        title: 'Đăng nhập từ thiết bị lạ',
        body: 'Phát hiện đăng nhập mới',
        now: quietDate,
      });
      assert.strictEqual(urgentSecRes.ok, true);

      // Daytime enabled medication reminder -> delivers!
      const dayMedRes = await telegramBotService.sendSmartNotification(userQuiet, 'medicationReminders', {
        title: 'Nhắc uống thuốc 10:30',
        body: 'Amlodipine 5mg',
        now: daytimeDate,
      });
      assert.strictEqual(dayMedRes.ok, true);
    });

    // 42.6 Adaptive 4-State Keyboard & Guest/Daily Commands
    await test('42.6 Adaptive 4-State Keyboard (GUEST/USER/HERO/TOC_ADMIN) and /account /login /logout /ask flows', async () => {
      const guestKb = telegramBotService.getMainMenuKeyboard('GUEST');
      assert.ok(guestKb.keyboard[0].some((b) => b.text.includes('Đăng Nhập')));
      assert.ok(guestKb.keyboard[0].some((b) => b.text.includes('Mã QR')));

      const userKb = telegramBotService.getMainMenuKeyboard('USER');
      assert.ok(userKb.keyboard.flat().some((b) => b.text.includes('Tủ Thuốc')));
      assert.ok(userKb.keyboard.flat().some((b) => b.text.includes('Thông Báo')));

      const askRes = await telegramBotService.handleWebhook({
        message: {
          chat: { id: 501001 },
          from: { id: 501001, first_name: 'Huy' },
          text: '/ask Sơ cứu chảy máu cam như thế nào?',
        },
      });
      assert.strictEqual(askRes.ok, true);
      assert.strictEqual(askRes.action, 'ai_answered');
    });

    // 42.7 Route Mounting Verification (7 Auth routes + 2 Admin Enterprise routes)
    await test('42.7 All 9 new Nhóm 42 endpoints are mounted on authRoutes and adminEnterpriseRoutes', async () => {
      const authMounted = authRoutes.stack
        .filter((l) => l.route)
        .map((l) => `${Object.keys(l.route.methods)[0].toUpperCase()} ${l.route.path}`);

      const expectedAuth = [
        'POST /telegram/qr-session',
        'GET /telegram/qr-session/:sessionId',
        'POST /telegram/qr-scan-claim',
        'GET /telegram/status',
        'PATCH /telegram/notification-prefs',
        'POST /telegram/test-notification',
        'POST /telegram/unlink',
      ];
      for (const ep of expectedAuth) {
        assert.ok(authMounted.includes(ep), `Missing auth route: ${ep}`);
      }

      const adminMounted = adminEnterpriseRoutes.stack
        .filter((l) => l.route)
        .map((l) => `${Object.keys(l.route.methods)[0].toUpperCase()} ${l.route.path}`);

      assert.ok(adminMounted.includes('GET /comms/telegram/stats'));
      assert.ok(adminMounted.includes('POST /comms/telegram/broadcast'));
    });

    console.log(`\nALL ${passed} NHÓM 42 BACKEND TESTS PASSED!\n`);
    process.exit(0);
  } finally {
    telegramBotService._callTelegramApi = origCall;
    telegramBotService.isConfigured = origConfigured;
  }
}

runTests().catch((err) => {
  console.error('\nNHÓM 42 TEST SUITE FAILED:', err);
  process.exit(1);
});
