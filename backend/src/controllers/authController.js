const jwt = require('jsonwebtoken');
const authService = require('../services/authService');
const telegramAuthSessionService = require('../services/telegramAuthSessionService');
const User = require('../models/User');

function resolveOptionalUserId(req) {
  if (req.user?.id) return String(req.user.id);
  const header = req.headers.authorization || '';
  const token = header.startsWith('Bearer ') ? header.slice(7).trim() : null;
  if (token) {
    try {
      const decoded = jwt.verify(token, process.env.JWT_SECRET || 'safesolo-dev-secret');
      if (decoded?.id) return String(decoded.id);
    } catch (_) {}
  }
  const devUser = req.headers['x-user-id'];
  if (devUser && (process.env.NODE_ENV !== 'production' || process.env.ALLOW_DEV_USER_HEADER === 'true')) {
    return String(devUser).trim();
  }
  return null;
}

class AuthController {
  async register(req, res, next) {
    try {
      const result = await authService.register(req.body);
      res.status(201).json({ success: true, data: result });
    } catch (error) {
      next(error);
    }
  }

  async login(req, res, next) {
    try {
      const result = await authService.login(req.body.email);
      res.status(200).json({ success: true, data: result });
    } catch (error) {
      next(error);
    }
  }

  async googleMock(req, res, next) {
    try {
      const result = await authService.googleMock(req.body);
      res.status(200).json({ success: true, data: result });
    } catch (error) {
      next(error);
    }
  }

  async verifyOTP(req, res, next) {
    try {
      const result = await authService.verifyOTP(req.body.email, req.body.otp, {
        deviceId: req.body.deviceId || null,
        deviceName: req.body.deviceName || req.headers['user-agent'] || 'SafeSolo Mobile',
        ipAddress: req.ip || req.connection?.remoteAddress || '127.0.0.1',
        userAgent: req.headers['user-agent'] || '',
        trustDevice: Boolean(req.body.trustDevice),
      });
      res.status(200).json({ success: true, data: result });
    } catch (error) {
      next(error);
    }
  }

  async trustedLogin(req, res, next) {
    try {
      const result = await authService.trustedDeviceLogin({
        email: req.body.email,
        deviceId: req.body.deviceId,
        trustedDeviceToken: req.body.trustedDeviceToken,
        deviceName: req.body.deviceName || req.headers['user-agent'] || 'SafeSolo Mobile',
        ipAddress: req.ip || req.connection?.remoteAddress || '127.0.0.1',
        userAgent: req.headers['user-agent'] || '',
      });
      res.status(200).json({ success: true, data: result });
    } catch (error) {
      next(error);
    }
  }

  async googleAuth(req, res, next) {
    try {
      const result = await authService.googleAuth({
        ...req.body,
        ipAddress: req.ip || req.connection?.remoteAddress || '127.0.0.1',
        userAgent: req.headers['user-agent'] || '',
      });
      res.status(200).json({ success: true, data: result });
    } catch (error) {
      next(error);
    }
  }

  async telegramSendOtp(req, res, next) {
    try {
      const result = await authService.telegramSendOtp(req.body.identifier || req.body.chatId || req.body.phone || req.body.email);
      res.status(200).json({ success: true, data: result });
    } catch (error) {
      next(error);
    }
  }

  async telegramVerifyOtp(req, res, next) {
    try {
      const result = await authService.telegramVerifyOtp(
        req.body.identifier || req.body.chatId || req.body.phone || req.body.email,
        req.body.otp,
        {
          deviceId: req.body.deviceId || null,
          deviceName: req.body.deviceName || req.headers['user-agent'] || 'SafeSolo Mobile',
          ipAddress: req.ip || req.connection?.remoteAddress || '127.0.0.1',
          userAgent: req.headers['user-agent'] || '',
          trustDevice: Boolean(req.body.trustDevice),
        },
      );
      res.status(200).json({ success: true, data: result });
    } catch (error) {
      next(error);
    }
  }

  async telegramWebhook(req, res, next) {
    try {
      const crypto = require('crypto');
      const configuredSecret = String(process.env.TELEGRAM_WEBHOOK_SECRET || '').trim();
      const providedSecret = String(req.headers?.['x-telegram-bot-api-secret-token'] || '').trim();
      if (!configuredSecret || !providedSecret) {
        return res.status(403).json({
          success: false,
          code: 'TELEGRAM_WEBHOOK_FORBIDDEN',
          error: 'Telegram webhook secret missing or not configured.',
        });
      }
      const a = Buffer.from(providedSecret, 'utf8');
      const b = Buffer.from(configuredSecret, 'utf8');
      if (a.length !== b.length || !crypto.timingSafeEqual(a, b)) {
        return res.status(403).json({
          success: false,
          code: 'TELEGRAM_WEBHOOK_FORBIDDEN',
          error: 'Invalid Telegram webhook secret token.',
        });
      }

      const telegramBotService = require('../services/telegramBotService');
      const result = await telegramBotService.handleWebhook(req.body);
      res.status(200).json(result);
    } catch (error) {
      next(error);
    }
  }

  // ===== Nhóm 42: Telegram Super-Bot 3.0 QR 2 Chiều & Trung tâm Thông báo =====
  async createTelegramQrSession(req, res, next) {
    try {
      const userId = resolveOptionalUserId(req);
      const mode = String(req.body?.mode || (userId ? 'LINK' : 'LOGIN')).toUpperCase();
      if (mode === 'LINK' && !userId) {
        return res.status(401).json({
          success: false,
          error: 'Vui lòng đăng nhập ứng dụng SafeSolo để tạo mã liên kết Telegram.',
        });
      }
      const data = telegramAuthSessionService.createAppQrSession({
        mode,
        userId,
        deviceName: req.body?.deviceName || req.headers['user-agent'] || 'SafeSolo Mobile',
        deviceId: req.body?.deviceId || null,
        ipAddress: req.ip || req.connection?.remoteAddress || '127.0.0.1',
        userAgent: req.headers['user-agent'] || '',
      });
      return res.status(201).json({ success: true, data });
    } catch (error) {
      return next(error);
    }
  }

  async pollTelegramQrSession(req, res, next) {
    try {
      const data = telegramAuthSessionService.pollAppQrSession(req.params.sessionId);
      return res.status(200).json({ success: true, data });
    } catch (error) {
      return next(error);
    }
  }

  async claimTelegramBotQr(req, res, next) {
    try {
      const currentUserId = resolveOptionalUserId(req);
      const rawTokenOrUri = req.body?.token || req.body?.qrPayload || req.body?.raw || '';
      const result = await telegramAuthSessionService.claimBotQrFromMobileApp({
        rawTokenOrUri,
        currentUserId,
        deviceName: req.body?.deviceName || req.headers['user-agent'] || 'SafeSolo Mobile',
        deviceId: req.body?.deviceId || null,
        ipAddress: req.ip || req.connection?.remoteAddress || '127.0.0.1',
        userAgent: req.headers['user-agent'] || '',
      });

      // Thông báo ngược sang Telegram Bot ngay khi App quét QR thành công
      try {
        const telegramBotService = require('../services/telegramBotService');
        const persona = result.user?.isKycVerified ? 'HERO' : 'USER';
        await telegramBotService.sendMessage({
          chatId: result.chatId,
          text:
            result.action === 'LINKED'
              ? `✅ <b>LIÊN KẾT ỨNG DỤNG SAFESOLO QUA MÃ QR THÀNH CÔNG!</b>\n👤 Tài khoản: <b>${result.user?.fullName || 'SafeSolo User'}</b>\n📱 Thiết bị: <i>${req.body?.deviceName || 'SafeSolo Mobile'}</i>\n\nBạn đã sẵn sàng nhận thông báo & dùng đầy đủ tính năng trên Bot!`
              : `🔐 <b>ĐĂNG NHẬP SAFESOLO QUA MÃ QR THÀNH CÔNG!</b>\n👤 Tài khoản: <b>${result.user?.fullName || 'SafeSolo User'}</b>\n📱 Thiết bị: <i>${req.body?.deviceName || 'SafeSolo Mobile'}</i>`,
          parse_mode: 'HTML',
          reply_markup: telegramBotService.getMainMenuKeyboard(persona),
        });
      } catch (_) {}

      return res.status(200).json({ success: true, data: result });
    } catch (error) {
      return next(error);
    }
  }

  async getTelegramStatus(req, res, next) {
    try {
      const user = await User.findById(req.user.id)
        .select('telegramChatId telegramUsername telegramLinkedAt telegramNotificationPrefs fullName quietHoursStart quietHoursEnd')
        .lean();
      if (!user) {
        return res.status(404).json({ success: false, error: 'Không tìm thấy tài khoản.' });
      }
      const botUsername = String(process.env.TELEGRAM_BOT_USERNAME || 'SFESOLOBot').replace(/^@/, '');
      return res.status(200).json({
        success: true,
        data: {
          connected: Boolean(user.telegramChatId && /^-?\d+$/.test(String(user.telegramChatId))),
          telegramChatId: user.telegramChatId || null,
          telegramUsername: user.telegramUsername || null,
          telegramLinkedAt: user.telegramLinkedAt || null,
          botUsername,
          botUrl: `https://t.me/${botUsername}`,
          quietHoursStart: user.quietHoursStart || '23:00',
          quietHoursEnd: user.quietHoursEnd || '06:00',
          notificationPrefs: telegramAuthSessionService.normalizeTelegramNotificationPrefs(
            user.telegramNotificationPrefs,
          ),
        },
      });
    } catch (error) {
      return next(error);
    }
  }

  async updateTelegramNotificationPrefs(req, res, next) {
    try {
      const user = await User.findById(req.user.id);
      if (!user) {
        return res.status(404).json({ success: false, error: 'Không tìm thấy tài khoản.' });
      }
      const merged = telegramAuthSessionService.normalizeTelegramNotificationPrefs({
        ...(user.telegramNotificationPrefs?.toObject?.() || user.telegramNotificationPrefs || {}),
        ...(req.body || {}),
      });
      user.telegramNotificationPrefs = merged;
      await user.save();
      return res.status(200).json({
        success: true,
        data: { notificationPrefs: merged },
      });
    } catch (error) {
      return next(error);
    }
  }

  async sendTelegramTestNotification(req, res, next) {
    try {
      const user = await User.findById(req.user.id).lean();
      if (!user || !user.telegramChatId) {
        return res.status(400).json({
          success: false,
          error: 'Tài khoản chưa liên kết Telegram. Hãy quét mã QR hoặc bấm Mở Telegram để kết nối trước!',
        });
      }
      const telegramBotService = require('../services/telegramBotService');
      const result = await telegramBotService.sendSmartNotification(user, 'checkinReminders', {
        title: 'Kiểm tra kết nối Thông báo SafeSolo',
        body: `Xin chào ${user.fullName || 'bạn'}! Kênh thông báo Telegram Super-Bot 3.0 đang hoạt động ổn định.`,
        bypassQuietHours: true,
        inlineKeyboard: [
          [
            { text: '💚 Điểm danh bình an ngay', callback_data: `checkin:${user._id}` },
            { text: '🔔 Mở cài đặt thông báo', callback_data: `tg_notify:open` },
          ],
        ],
      });
      return res.status(200).json({ success: true, data: result });
    } catch (error) {
      return next(error);
    }
  }

  async unlinkTelegramAccount(req, res, next) {
    try {
      const user = await User.findById(req.user.id);
      if (!user) {
        return res.status(404).json({ success: false, error: 'Không tìm thấy tài khoản.' });
      }
      const oldChatId = user.telegramChatId;
      user.telegramChatId = null;
      user.telegramUsername = null;
      user.telegramLinkedAt = null;
      await user.save();

      if (oldChatId) {
        try {
          const telegramBotService = require('../services/telegramBotService');
          await telegramBotService.sendMessage({
            chatId: oldChatId,
            text: `🔓 <b>Đã ngắt liên kết tài khoản SafeSolo (${user.fullName}).</b>\nBạn có thể bấm <b>🔐 Đăng Nhập Tài Khoản</b> hoặc <b>📱 Lấy Mã QR Quét App</b> bất cứ lúc nào để kết nối lại.`,
            parse_mode: 'HTML',
            reply_markup: telegramBotService.getMainMenuKeyboard('GUEST'),
          });
        } catch (_) {}
      }

      return res.status(200).json({
        success: true,
        data: { unlinked: true },
      });
    } catch (error) {
      return next(error);
    }
  }

  async gmailSendOtp(req, res, next) {
    try {
      const result = await authService.gmailSendOtp(req.body.email, {
        deviceName: req.body.deviceName || req.headers['user-agent'] || 'SafeSolo Mobile',
        ipAddress: req.ip || req.connection?.remoteAddress || '127.0.0.1',
      });
      res.status(200).json({ success: true, data: result });
    } catch (error) {
      next(error);
    }
  }

  async googleConfig(_req, res, next) {
    try {
      const config = authService.getGoogleClientConfig();
      res.status(200).json({ success: true, data: config });
    } catch (error) {
      next(error);
    }
  }

  async gmailMagicRedirect(req, res) {
    const email = String(req.query.email || '').trim().toLowerCase();
    const token = String(req.query.token || '').trim();
    if (!email || !token) {
      return res.status(400).send('<h3>Liên kết đăng nhập SafeSolo không hợp lệ.</h3>');
    }
    const qs = `email=${encodeURIComponent(email)}&token=${encodeURIComponent(token)}`;
    const appDeepLink = `safesolo://auth/magic?${qs}`;
    const androidIntentLink = `intent://auth/magic?${qs}#Intent;scheme=safesolo;package=com.example.safesolo;end`;
    res.setHeader('Content-Type', 'text/html; charset=utf-8');
    res.send(`<!DOCTYPE html>
<html lang="vi">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width,initial-scale=1">
  <title>Đang mở SafeSolo...</title>
  <style>
    body { font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif; background: #0f172a; color: #f8fafc; display: flex; align-items: center; justify-content: center; min-height: 100vh; margin: 0; padding: 20px; text-align: center; }
    .card { max-width: 400px; width: 100%; background: #1e293b; border: 1px solid #334155; border-radius: 20px; padding: 28px 22px; box-shadow: 0 20px 50px rgba(0,0,0,0.4); }
    .btn { display: block; background: linear-gradient(135deg, #059669, #0d9488); color: #fff; text-decoration: none; font-weight: 800; font-size: 16px; padding: 16px 20px; border-radius: 14px; margin-top: 20px; }
    .sub { color: #94a3b8; font-size: 13.5px; line-height: 1.55; margin-top: 10px; }
  </style>
</head>
<body>
  <div class="card">
    <div style="font-size: 40px; margin-bottom: 10px;">🛡️</div>
    <h2 style="margin: 0 0 8px;">Đang mở ứng dụng SafeSolo</h2>
    <div class="sub">Tài khoản <strong>${email.replace(/[<>&"']/g, '')}</strong> đang được xác thực 1 chạm...</div>
    <a class="btn" id="openBtn" href="${appDeepLink}">✅ Mở SafeSolo &amp; Đăng nhập ngay</a>
    <div class="sub" style="font-size: 12px; margin-top: 14px;">Nếu ứng dụng chưa tự mở, hãy chạm nút màu xanh phía trên.</div>
  </div>
  <script>
    (function() {
      var ua = navigator.userAgent || '';
      if (/Android/i.test(ua)) {
        window.location.replace(${JSON.stringify(androidIntentLink)});
        setTimeout(function() { window.location.href = ${JSON.stringify(appDeepLink)}; }, 700);
      } else {
        window.location.href = ${JSON.stringify(appDeepLink)};
      }
    })();
  </script>
</body>
</html>`);
  }

  async gmailMagicVerify(req, res, next) {
    try {
      const result = await authService.verifyMagicLogin(req.body.email, req.body.token, {
        deviceId: req.body.deviceId || null,
        deviceName: req.body.deviceName || req.headers['user-agent'] || 'SafeSolo Mobile',
        ipAddress: req.ip || req.connection?.remoteAddress || '127.0.0.1',
        userAgent: req.headers['user-agent'] || '',
        trustDevice: req.body.trustDevice !== false,
      });
      res.status(200).json({ success: true, data: result });
    } catch (error) {
      next(error);
    }
  }

  async getProfile(req, res, next) {
    try {
      const profile = await authService.getProfile(req.user.id);
      res.status(200).json({ success: true, data: profile });
    } catch (error) {
      next(error);
    }
  }

  async updateProfile(req, res, next) {
    try {
      const profile = await authService.updateProfile(req.user.id, req.body);
      res.status(200).json({ success: true, data: profile });
    } catch (error) {
      next(error);
    }
  }

  async updateSettings(req, res, next) {
    try {
      const settings = await authService.updateSettings(req.user.id, req.body);
      res.status(200).json({ success: true, data: settings });
    } catch (error) {
      next(error);
    }
  }

  async bootstrap(req, res, next) {
    try {
      const data = await authService.getBootstrap(req.user.id);
      res.status(200).json({ success: true, data });
    } catch (error) {
      next(error);
    }
  }

  async deactivateAccount(req, res, next) {
    try {
      const result = await authService.deactivateAccount(req.user.id);
      res.status(200).json({ success: true, data: result });
    } catch (error) {
      next(error);
    }
  }

  async loginPassword(req, res, next) {
    try {
      const result = await authService.loginWithPassword({
        identifier: req.body.identifier || req.body.email || req.body.phone,
        password: req.body.password,
        deviceId: req.body.deviceId || null,
        deviceName: req.body.deviceName || req.headers['user-agent'] || 'SafeSolo Client',
        trustDevice: Boolean(req.body.trustDevice),
        ipAddress: req.ip || req.connection?.remoteAddress || '127.0.0.1',
        userAgent: req.headers['user-agent'] || '',
      });
      res.status(200).json({ success: true, data: result });
    } catch (error) {
      next(error);
    }
  }

  async forgotPassword(req, res, next) {
    try {
      const result = await authService.forgotPassword({
        identifier: req.body.identifier || req.body.email || req.body.phone,
        channel: req.body.channel || 'auto',
      });
      res.status(200).json({ success: true, data: result });
    } catch (error) {
      next(error);
    }
  }

  async resetPassword(req, res, next) {
    try {
      const result = await authService.resetPassword({
        identifier: req.body.identifier || req.body.email || req.body.phone,
        resetCode: req.body.resetCode || req.body.otp,
        newPassword: req.body.newPassword || req.body.password,
      });
      res.status(200).json({ success: true, data: result });
    } catch (error) {
      next(error);
    }
  }

  async getSessions(req, res, next) {
    try {
      const userId = req.user?.id;
      if (!userId) {
        return res.status(401).json({
          success: false,
          code: 'USER_JWT_REQUIRED',
          error: 'Vui lòng đăng nhập để xem danh sách phiên thiết bị.',
        });
      }
      const result = await authService.getActiveSessions(userId);
      res.status(200).json({ success: true, data: result });
    } catch (error) {
      next(error);
    }
  }

  async revokeOtherSessions(req, res, next) {
    try {
      const userId = req.user?.id;
      if (!userId) {
        return res.status(401).json({
          success: false,
          code: 'USER_JWT_REQUIRED',
          error: 'Vui lòng đăng nhập để thu hồi phiên thiết bị khác.',
        });
      }
      const result = await authService.revokeOtherSessions(
        userId,
        req.body.currentSessionId || req.authSessionId || null,
        req.body.currentDeviceId || null,
      );
      res.status(200).json({ success: true, data: result });
    } catch (error) {
      next(error);
    }
  }

  async refreshToken(req, res, next) {
    try {
      const raw = req.body?.refreshToken || req.headers?.['x-refresh-token'] || '';
      const result = await authService.refreshAccessToken(raw, {
        deviceName: req.body?.deviceName || req.headers?.['user-agent'] || '',
      });
      return res.status(200).json({
        success: true,
        token: result.token,
        refreshToken: result.refreshToken,
        sessionId: result.sessionId,
        data: result,
      });
    } catch (error) {
      if (error && error.statusCode) {
        return res.status(error.statusCode).json({
          success: false,
          code: error.code || 'REFRESH_FAILED',
          error: error.message,
        });
      }
      return next(error);
    }
  }

  async logout(req, res, next) {
    try {
      const userId = req.user?.id;
      if (!userId) {
        return res.status(401).json({
          success: false,
          code: 'USER_JWT_REQUIRED',
          error: 'Vui lòng đăng nhập trước khi đăng xuất.',
        });
      }
      const result = await authService.logout(userId, req.authSessionId || null);
      res.status(200).json({ success: true, data: result });
    } catch (error) {
      next(error);
    }
  }
}

module.exports = new AuthController();
