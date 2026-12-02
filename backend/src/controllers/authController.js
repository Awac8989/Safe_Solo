const authService = require('../services/authService');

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
      const telegramBotService = require('../services/telegramBotService');
      const result = await telegramBotService.handleWebhook(req.body);
      res.status(200).json(result);
    } catch (error) {
      next(error);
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
      const userId = req.user?.id || req.query.userId || req.body.userId;
      if (!userId) {
        return res.status(200).json({
          success: true,
          data: {
            sessions: [
              {
                sessionId: 'current_device_session',
                deviceName: 'Thiết bị di động hiện tại',
                ipAddress: '127.0.0.1',
                userAgent: 'SafeSolo Client',
                lastActiveAt: new Date(),
                isCurrent: true,
              },
            ],
          },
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
      const userId = req.user?.id || req.body.userId;
      if (!userId) {
        return res.status(200).json({
          success: true,
          data: {
            success: true,
            message: 'Đã đăng xuất khỏi tất cả các thiết bị khác thành công.',
          },
        });
      }
      const result = await authService.revokeOtherSessions(
        userId,
        req.body.currentSessionId,
        req.body.currentDeviceId || null,
      );
      res.status(200).json({ success: true, data: result });
    } catch (error) {
      next(error);
    }
  }
}

module.exports = new AuthController();
