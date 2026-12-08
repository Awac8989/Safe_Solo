const crypto = require('crypto');
const nodemailer = require('nodemailer');
const communicationHubService = require('./communicationHubService');
const { getPublicWebBaseUrl } = require('./guardianResolverService');

function resolvePublicApiBaseUrl() {
  const webBase = getPublicWebBaseUrl();
  if (webBase.includes(':5173')) {
    return webBase.replace(':5173', ':4000') + '/api';
  }
  return `${webBase}/api`;
}

class EmailService {
  constructor() {
    this._configSignature = '';
    this.transporter = null;
    this.reloadConfig();
    this.outbox = []; // Lưu trữ email đã gửi phục vụ debug/kiểm thử
  }

  reloadConfig() {
    this.user = process.env.GMAIL_USER || process.env.SMTP_USER || '';
    this.pass = process.env.GMAIL_APP_PASSWORD || process.env.SMTP_PASSWORD || '';
    this.from = process.env.EMAIL_FROM || (this.user ? `"SafeSolo Security" <${this.user}>` : '"SafeSolo Security" <no-reply@safesolo.vn>');
    this.isConfigured = Boolean(this.user && this.pass && this.user.includes('@'));

    const nextSig = this.isConfigured ? `${this.user}:${this.pass}:${this.from}` : '';
    if (!this.isConfigured) {
      if (this.transporter && typeof this.transporter.close === 'function') {
        try {
          this.transporter.close();
        } catch (_) {}
      }
      this.transporter = null;
      this._configSignature = '';
      return;
    }

    // Nhóm 63 (P1-A3): Tái sử dụng pooled transporter khi cấu hình SMTP không đổi
    if (this.transporter && this._configSignature === nextSig) {
      return;
    }

    if (this.transporter && typeof this.transporter.close === 'function') {
      try {
        this.transporter.close();
      } catch (_) {}
    }

    this._configSignature = nextSig;
    this.transporter = nodemailer.createTransport({
      service: 'gmail',
      pool: true,
      maxConnections: 3,
      maxMessages: 100,
      connectionTimeout: 10000,
      greetingTimeout: 10000,
      socketTimeout: 15000,
      auth: {
        user: this.user,
        pass: this.pass.replace(/\s+/g, ''), // Xóa khoảng trắng nếu người dùng copy từ Google App Password
      },
    });
  }

  /**
   * Gửi email HTML với CommunicationHub (Duress Firewall + Dedup + Retry 3x + CommunicationLog MongoDB)
   */
  async sendMail({ to, subject, html, text, meta = {} }) {
    this.reloadConfig();

    const rawRecipientList = (Array.isArray(to) ? to : [to])
      .map((x) => String(x || '').trim())
      .filter(Boolean);
    let recipientList = rawRecipientList;

    // Cổng tường lửa Duress (Nhóm 60 P0-A2): Lọc LOẠI BỎ mọi địa chỉ hộp thư nạn nhân đang bị khống chế
    // kể cả khi mảng `to` chứa cả người bảo hộ lẫn nạn nhân!
    if (meta.covert && meta.victimEmail) {
      const blockedRecipients = [];
      const allowedRecipients = [];
      for (const addr of rawRecipientList) {
        const check = communicationHubService.enforceDuressPolicy({
          covert: true,
          channel: 'GMAIL',
          recipientTarget: addr,
          victimEmail: meta.victimEmail,
        });
        if (check.allowed) {
          allowedRecipients.push(addr);
        } else {
          blockedRecipients.push(addr);
        }
      }
      if (blockedRecipients.length > 0) {
        await communicationHubService.recordCommunicationLog({
          channel: 'GMAIL',
          direction: 'OUTBOUND',
          templateType: meta.templateType || 'SOS_DURESS_COVERT',
          recipientRole: meta.recipientRole || 'GUARDIAN',
          recipientTarget: blockedRecipients.join(','),
          incidentId: meta.incidentId || null,
          subjectOrPreview: subject,
          status: 'BLOCKED_BY_DURESS',
          errorMessage: 'Tường lửa Duress chặn gửi email vào hộp thư nạn nhân đang bị khống chế.',
        });
      }
      if (allowedRecipients.length === 0) {
        return {
          success: false,
          blockedByDuress: true,
          mode: 'blocked-by-duress',
          recipient: to,
        };
      }
      recipientList = allowedRecipients;
    }

    const effectiveTo = Array.isArray(to) ? recipientList : recipientList.join(',');
    const recipientStr = recipientList.join(',');

    const replyTo = process.env.EMAIL_REPLY_TO || this.user || 'support@safesolo.vn';
    const messageId = `<${crypto.randomUUID()}@safesolo.vn>`;
    const isEmergencyOrAuth = /(SOS|DURESS|OTP|MAGIC|PASSWORD|RESET|SBAR|EMERGENCY)/i.test(
      String(meta.templateType || ''),
    );
    const unsubUrl = !isEmergencyOrAuth ? `${getPublicWebBaseUrl()}/settings/notifications` : '';

    const mailOptions = {
      from: this.from,
      to: effectiveTo,
      replyTo,
      messageId,
      subject,
      text: text || String(html || '').replace(/<[^>]+>/g, ''),
      html,
      headers: {
        'X-Entity-Ref-ID': String(meta.incidentId || crypto.randomUUID()),
        'X-Auto-Response-Suppress': 'OOF, AutoReply',
        ...(unsubUrl ? { 'List-Unsubscribe': `<${unsubUrl}>` } : {}),
      },
    };

    const isSecretOutbox = /(OTP|MAGIC|PASSWORD|RESET)/i.test(String(meta.templateType || ''));
    // Ghi nhận vào outbox nội bộ (che mã bí mật OTP/Magic Link, giữ nguyên HTML cho SOS/test tương thích ngược)
    const outboxItem = {
      to: effectiveTo,
      subject,
      replyTo,
      messageId,
      headers: mailOptions.headers,
      timestamp: new Date().toISOString(),
      preview: isSecretOutbox ? '[REDACTED_AUTH_EMAIL]' : text || subject,
      html: isSecretOutbox ? '[REDACTED_AUTH_HTML]' : html,
    };
    this.outbox.unshift(outboxItem);
    if (this.outbox.length > 50) this.outbox.pop();

    const rawSend = async () => {
      if (recipientStr.endsWith('@example.com') || recipientStr.endsWith('@safesolo.test')) {
        return {
          success: true,
          mode: 'test-sink',
          recipient: effectiveTo,
          message: 'Test sink email captured without external SMTP dispatch.',
          outboxItem,
        };
      }

      if (this.isConfigured && this.transporter) {
        try {
          console.log(`[EmailService] Đang gửi thư thật qua Gmail SMTP đến: ${recipientStr}...`);
          const info = await this.transporter.sendMail(mailOptions);
          console.log(`[EmailService] Gửi email thành công qua Gmail: ${info.messageId}`);
          return {
            success: true,
            mode: 'gmail-live',
            messageId: info.messageId,
            recipient: effectiveTo,
          };
        } catch (error) {
          console.error(`[EmailService] Lỗi khi gửi qua Gmail SMTP: ${error.message}`);
          return {
            success: false,
            mode: 'gmail-error-fallback',
            error: error.message,
            recipient: effectiveTo,
            outboxItem,
          };
        }
      }

      console.log(`[EmailService] [Sandbox Mode] Đã tạo thư gửi đến ${recipientStr}: "${subject}" (Chưa cấu hình GMAIL_USER / GMAIL_APP_PASSWORD)`);
      return {
        success: true,
        mode: 'sandbox-simulated',
        recipient: effectiveTo,
        message: 'Email đã được ghi nhận trong hệ thống SafeSolo Outbox.',
        outboxItem,
      };
    };

    if (meta.skipHubLogging) {
      return rawSend();
    }

    return communicationHubService.dispatchWithReliability({
      channel: 'GMAIL',
      templateType: meta.templateType || 'SECURITY_ALERT',
      recipientRole: meta.recipientRole || 'USER',
      recipientTarget: recipientStr,
      incidentId: meta.incidentId || null,
      docNumber: meta.docNumber || null,
      subjectOrPreview: subject,
      dedupKey: meta.dedupKey || null,
      dedupWindowMs: meta.dedupWindowMs || 30000,
      maxRetries: meta.maxRetries ?? 2,
      payloadSnapshot: communicationHubService.redactSensitivePayload(
        { to: effectiveTo, subject, html, text, meta: { ...meta, skipHubLogging: true } },
        meta.templateType || 'SECURITY_ALERT',
      ),
      metadata: {
        covert: Boolean(meta.covert),
        hasAckButtons: Boolean(meta.hasAckButtons),
      },
      executor: rawSend,
    });
  }

  /**
   * Template email: Mã OTP Đăng nhập Gmail (Bảo mật 2 lớp, hiệu lực 5 phút)
   */
  async sendLoginOtpEmail(email, otpCode, recipientName = 'Người dùng SafeSolo', meta = {}) {
    const deviceName = meta.deviceName || 'Thiết bị di động SafeSolo';
    const ipAddress = meta.ipAddress || 'Không xác định';
    const magicLoginUrl = meta.magicLoginUrl ? String(meta.magicLoginUrl).trim() : '';
    const requestedAt = new Date().toLocaleString('vi-VN', { timeZone: 'Asia/Ho_Chi_Minh' });
    const subject = `[SafeSolo] Đăng nhập 1 chạm hoặc mã OTP: ${otpCode}`;
    const magicCtaHtml = magicLoginUrl
      ? `
      <div style="text-align: center; margin-bottom: 22px;">
        <a href="${magicLoginUrl}" style="display: inline-block; background: linear-gradient(135deg, #059669 0%, #0d9488 100%); color: #ffffff; text-decoration: none; font-weight: 800; font-size: 16px; padding: 16px 30px; border-radius: 14px; box-shadow: 0 6px 18px rgba(5, 150, 105, 0.28);">
          ✅ Đăng Nhập SafeSolo Ngay (1 Chạm)
        </a>
        <div style="font-size: 12px; color: #64748b; margin-top: 8px;">Chạm nút xanh để mở thẳng ứng dụng SafeSolo không cần nhập tay</div>
      </div>`
      : '';
    const html = `
<!DOCTYPE html>
<html lang="vi">
<head>
  <meta charset="UTF-8">
  <title>Mã xác thực đăng nhập SafeSolo</title>
  <style>
    body { font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif; background-color: #f8fafc; margin: 0; padding: 24px; color: #1e293b; }
    .container { max-width: 560px; margin: 0 auto; background: #ffffff; border-radius: 16px; border: 1px solid #e2e8f0; overflow: hidden; box-shadow: 0 4px 12px rgba(0,0,0,0.05); }
    .header { background: linear-gradient(135deg, #059669 0%, #0284c7 100%); padding: 30px 24px; text-align: center; color: #ffffff; }
    .header h1 { margin: 0; font-size: 23px; font-weight: 800; letter-spacing: -0.4px; }
    .header p { margin: 6px 0 0 0; font-size: 13.5px; opacity: 0.92; }
    .content { padding: 30px 26px; }
    .greeting { font-size: 16px; font-weight: 700; margin-bottom: 10px; color: #0f172a; }
    .desc { font-size: 14px; line-height: 1.6; color: #475569; margin-bottom: 22px; }
    .otp-box { background: #f0fdf4; border: 2px dashed #10b981; border-radius: 14px; padding: 20px; text-align: center; margin-bottom: 22px; }
    .otp-label { font-size: 11.5px; font-weight: 700; text-transform: uppercase; color: #047857; letter-spacing: 1.1px; margin-bottom: 8px; }
    .otp-code { font-family: 'SF Mono', Consolas, Monaco, monospace; font-size: 38px; font-weight: 800; color: #0f172a; letter-spacing: 9px; }
    .meta-box { background: #f8fafc; border: 1px solid #e2e8f0; border-radius: 10px; padding: 14px; font-size: 12.5px; color: #475569; line-height: 1.65; margin-bottom: 20px; }
    .notice { background: #fffbeb; border: 1px solid #fde68a; border-radius: 10px; padding: 14px; font-size: 12.5px; color: #92400e; line-height: 1.55; margin-bottom: 20px; }
    .footer { background: #f8fafc; padding: 18px; text-align: center; font-size: 12px; color: #94a3b8; border-top: 1px solid #f1f5f9; }
  </style>
</head>
<body>
  <div class="container">
    <div class="header">
      <h1>🛡️ SafeSolo Security</h1>
      <p>Xác Thực Đăng Nhập Gmail An Toàn 2 Lớp</p>
    </div>
    <div class="content">
      <div class="greeting">Xin chào ${recipientName},</div>
      <div class="desc">
        Hệ thống vừa nhận được yêu cầu đăng nhập vào tài khoản <strong>SafeSolo</strong> bằng địa chỉ Gmail này. Bạn có thể chạm nút xanh bên dưới để vào ứng dụng ngay, hoặc nhập mã OTP 6 chữ số:
      </div>
      ${magicCtaHtml}
      <div class="otp-box">
        <div class="otp-label">MÃ XÁC THỰC ĐĂNG NHẬP (DÙNG 1 LẦN)</div>
        <div class="otp-code">${otpCode}</div>
      </div>
      <div class="meta-box">
        📱 <strong>Thiết bị yêu cầu:</strong> ${deviceName}<br>
        🌐 <strong>Địa chỉ IP:</strong> ${ipAddress}<br>
        🕒 <strong>Thời gian:</strong> ${requestedAt} (GMT+7)
      </div>
      <div class="notice">
        ⏱️ <strong>Hiệu lực 5 phút & tối đa 5 lần nhập sai.</strong><br>
        🔒 SafeSolo <strong>KHÔNG BAO GIỜ</strong> gọi điện hay nhắn tin yêu cầu bạn cung cấp mã OTP này. Tuyệt đối không chia sẻ cho bất kỳ ai để bảo vệ vị trí GPS và hồ sơ y tế khẩn cấp của bạn.
      </div>
      <div class="desc" style="margin-bottom: 0; font-size: 13px;">
        Nếu bạn không thực hiện yêu cầu này, bạn có thể yên tâm bỏ qua email — không ai có thể đăng nhập nếu thiếu mã OTP này.
      </div>
    </div>
    <div class="footer">
      © 2026 SafeSolo Security · Bảo Vệ An Toàn Cá Nhân Độc Lập
    </div>
  </div>
</body>
</html>
    `;

    return this.sendMail({
      to: email,
      subject,
      html,
      text: `[SafeSolo] Mã OTP đăng nhập của bạn là: ${otpCode} (hiệu lực 5 phút, thiết bị: ${deviceName}). Tuyệt đối không chia sẻ mã này.`,
    });
  }

  /**
   * Template email: Cảnh báo bảo mật khi phát hiện đăng nhập từ thiết bị mới
   */
  async sendNewDeviceLoginAlertEmail(email, recipientName = 'Người dùng SafeSolo', meta = {}) {
    if (!email) return { success: false, error: 'Missing email' };
    const deviceName = meta.deviceName || 'Thiết bị không xác định';
    const ipAddress = meta.ipAddress || 'Không xác định';
    const authMethod = meta.authMethod || 'GMAIL_OTP';
    const loginTime = new Date().toLocaleString('vi-VN', { timeZone: 'Asia/Ho_Chi_Minh' });
    const methodLabel =
      authMethod === 'GMAIL_OTP'
        ? 'Xác thực Gmail OTP'
        : authMethod === 'GMAIL_MAGIC_LINK'
          ? 'Đăng nhập 1 chạm Gmail'
        : authMethod === 'GOOGLE_OAUTH'
          ? 'Google One-Tap OAuth'
          : authMethod === 'TRUSTED_BIOMETRIC'
            ? 'Mở khóa sinh trắc học thiết bị tin cậy'
            : 'Mật khẩu tài khoản';

    const subject = `🔐 [SafeSolo] Thông báo đăng nhập từ thiết bị mới: ${deviceName}`;
    const html = `
<!DOCTYPE html>
<html lang="vi">
<head>
  <meta charset="UTF-8">
  <title>Cảnh báo đăng nhập thiết bị mới SafeSolo</title>
  <style>
    body { font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif; background-color: #f8fafc; margin: 0; padding: 24px; color: #1e293b; }
    .container { max-width: 560px; margin: 0 auto; background: #ffffff; border-radius: 16px; border: 1px solid #e2e8f0; overflow: hidden; }
    .header { background: linear-gradient(135deg, #0f172a 0%, #1e293b 100%); padding: 26px 24px; text-align: center; color: #ffffff; }
    .content { padding: 28px 24px; }
    .info-card { background: #f8fafc; border: 1px solid #cbd5e1; border-radius: 12px; padding: 16px; margin: 18px 0; font-size: 13.5px; line-height: 1.7; }
    .warn { background: #fef2f2; border: 1px solid #fecaca; border-radius: 10px; padding: 14px; font-size: 13px; color: #991b1b; line-height: 1.55; }
    .footer { background: #f8fafc; padding: 16px; text-align: center; font-size: 12px; color: #94a3b8; border-top: 1px solid #f1f5f9; }
  </style>
</head>
<body>
  <div class="container">
    <div class="header">
      <h2 style="margin: 0;">🔐 Cảnh Báo Đăng Nhập Thiết Bị Mới</h2>
      <p style="margin: 6px 0 0; font-size: 13px; color: #cbd5e1;">Hệ thống giám sát bảo vệ tài khoản SafeSolo</p>
    </div>
    <div class="content">
      <p style="font-size: 14.5px; margin-top: 0;">Xin chào <strong>${recipientName}</strong>,</p>
      <p style="font-size: 14px; color: #475569; line-height: 1.6;">
        Tài khoản SafeSolo của bạn vừa được đăng nhập thành công trên một thiết bị mới:
      </p>
      <div class="info-card">
        📱 <strong>Thiết bị:</strong> ${deviceName}<br>
        🔑 <strong>Phương thức:</strong> ${methodLabel}<br>
        🌐 <strong>Địa chỉ IP:</strong> ${ipAddress}<br>
        🕒 <strong>Thời điểm:</strong> ${loginTime} (GMT+7)
      </div>
      <div class="warn">
        ⚠️ <strong>Không phải bạn?</strong> Hãy mở ngay ứng dụng SafeSolo → <strong>Cài đặt → Bảo mật → Thiết bị</strong> và bấm <strong>"Đăng xuất khỏi tất cả thiết bị khác"</strong>, đồng thời đặt lại mật khẩu của bạn.
      </div>
    </div>
    <div class="footer">
      © 2026 SafeSolo Security · Thông báo bảo mật tự động
    </div>
  </div>
</body>
</html>
    `;

    return this.sendMail({
      to: email,
      subject,
      html,
      text: `[SafeSolo] Phát hiện đăng nhập mới từ ${deviceName} (${methodLabel}, IP ${ipAddress}) lúc ${loginTime}. Nếu không phải bạn, hãy thu hồi phiên đăng nhập trong mục Bảo mật ngay.`,
    });
  }

  /**
   * Template email: Khôi phục & Đặt lại Mật khẩu
   */
  async sendPasswordResetEmail(email, resetCode, recipientName = 'Người dùng SafeSolo') {
    const subject = `[SafeSolo] Mã khôi phục mật khẩu: ${resetCode}`;
    const html = `
<!DOCTYPE html>
<html lang="vi">
<head>
  <meta charset="UTF-8">
  <title>Khôi phục mật khẩu SafeSolo</title>
  <style>
    body { font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif; background-color: #f8fafc; margin: 0; padding: 24px; color: #1e293b; }
    .container { max-width: 560px; margin: 0 auto; background: #ffffff; border-radius: 16px; border: 1px solid #e2e8f0; overflow: hidden; box-shadow: 0 4px 12px rgba(0,0,0,0.05); }
    .header { background: linear-gradient(135deg, #dc2626 0%, #b91c1c 100%); padding: 32px 24px; text-align: center; color: #ffffff; }
    .header h1 { margin: 0; font-size: 24px; font-weight: 700; letter-spacing: -0.5px; }
    .header p { margin: 6px 0 0 0; font-size: 14px; opacity: 0.9; }
    .content { padding: 32px 28px; }
    .greeting { font-size: 16px; font-weight: 600; margin-bottom: 12px; }
    .desc { font-size: 14px; line-height: 1.6; color: #475569; margin-bottom: 24px; }
    .otp-box { background: #fef2f2; border: 2px dashed #ef4444; border-radius: 14px; padding: 20px; text-align: center; margin-bottom: 24px; }
    .otp-label { font-size: 12px; font-weight: 700; text-transform: uppercase; color: #b91c1c; letter-spacing: 1px; margin-bottom: 8px; }
    .otp-code { font-family: 'SF Mono', Consolas, Monaco, monospace; font-size: 38px; font-weight: 800; color: #991b1b; letter-spacing: 8px; }
    .notice { background: #fff1f2; border: 1px solid #fecdd3; border-radius: 10px; padding: 14px; font-size: 13px; color: #9f1239; line-height: 1.5; margin-bottom: 24px; }
    .footer { background: #f8fafc; padding: 20px; text-align: center; font-size: 12px; color: #94a3b8; border-top: 1px solid #f1f5f9; }
  </style>
</head>
<body>
  <div class="container">
    <div class="header">
      <h1>🔐 SafeSolo Account Recovery</h1>
      <p>Khôi Phục Quyền Truy Cập Tài Khoản An Toàn</p>
    </div>
    <div class="content">
      <div class="greeting">Xin chào ${recipientName},</div>
      <div class="desc">
        Hệ thống nhận được yêu cầu <strong>đặt lại mật khẩu</strong> cho tài khoản SafeSolo gắn với địa chỉ Gmail này.
        Vui lòng nhập mã bảo mật 6 số bên dưới vào ứng dụng:
      </div>
      <div class="otp-box">
        <div class="otp-label">MÃ XÁC THỰC ĐẶT LẠI MẬT KHẨU</div>
        <div class="otp-code">${resetCode}</div>
      </div>
      <div class="notice">
        ⏱️ <strong>Thời hạn sử dụng:</strong> Mã này có hiệu lực trong <strong>15 phút</strong>.<br>
        ⚠️ <strong>Cảnh báo bảo mật:</strong> Nếu bạn KHÔNG thực hiện yêu cầu này, vui lòng mở ứng dụng SafeSolo và kích hoạt tính năng khóa tài khoản khẩn cấp ngay lập tức.
      </div>
    </div>
    <div class="footer">
      © 2026 SafeSolo Inc. Hệ thống cảnh báo & Bảo mật tài khoản cá nhân.
    </div>
  </div>
</body>
</html>
    `;

    return this.sendMail({
      to: email,
      subject,
      html,
      text: `[SafeSolo] Mã khôi phục mật khẩu của bạn là: ${resetCode}. Hiệu lực 15 phút. Tuyệt đối không chia sẻ mã này.`,
    });
  }

  /**
   * Template email: Cảnh báo Cấp Cứu SOS Khẩn Cấp gửi Người Bảo Hộ & Gia Đình
   * Nhóm 40: Hỗ trợ Duress-Safe tuyệt đối (không gửi nạn nhân, cấm khuyên gọi điện), Hồ sơ Y tế Nhóm 36 đầy đủ & 2 Nút 1-Click HMAC ACK.
   */
  async sendSosEmergencyAlertEmail(firstArg = {}, locationArg = {}, contactsArg = [], optionsArg = {}) {
    let to;
    let victimName;
    let victimPhone;
    let victimEmailLower = '';
    let lat = null;
    let lng = null;
    let approxAddress;
    let heartRate;
    let spo2 = null;
    let battery;
    let triggerSource;
    let medicalProfile;
    let trackingUrl = '';
    let incidentId = '';
    let shareToken = '';
    let covert = false;
    let nearestHospital = '';
    let isSelfBackupOnly = false;

    const isObjectForm = Boolean(firstArg && (firstArg.to !== undefined || firstArg.victimName !== undefined) && !firstArg._id);
    if (!isObjectForm && firstArg && (firstArg.fullName || firstArg._id || contactsArg.length > 0 || locationArg?.lat !== undefined)) {
      const user = firstArg;
      victimName = user.fullName || 'Người dùng SafeSolo';
      victimPhone = user.phoneNumber || '';
      victimEmailLower = String(user.email || '').trim().toLowerCase();
      if (Number.isFinite(Number(locationArg?.lat)) && Number.isFinite(Number(locationArg?.lng))) {
        lat = Number(locationArg.lat);
        lng = Number(locationArg.lng);
      }
      approxAddress = locationArg?.address || user.approxAddress || (lat != null ? 'Theo tọa độ GPS trực tiếp' : 'Chưa định vị được GPS (cần xác minh)');
      triggerSource = optionsArg?.triggerSource || 'SOS_BUTTON';
      covert = Boolean(optionsArg?.covert || String(triggerSource).toUpperCase().includes('DURESS'));
      trackingUrl = optionsArg?.trackingUrl || '';
      incidentId = String(optionsArg?.incidentId || '');
      shareToken = String(optionsArg?.shareToken || '');
      heartRate = optionsArg?.heartRate;
      spo2 = optionsArg?.spo2 ?? optionsArg?.spO2 ?? null;
      battery = optionsArg?.battery;
      nearestHospital = optionsArg?.nearestHospital || '';
      medicalProfile = optionsArg?.medicalProfile || {
        bloodType: user.bloodType || 'Chưa cập nhật',
        allergies: user.allergies || user.medicalNotes || 'Chưa ghi nhận',
        conditions: user.conditions || 'Chưa ghi nhận',
        medications: user.medications || 'Chưa ghi nhận',
      };

      const contactList = Array.isArray(contactsArg) && contactsArg.length > 0
        ? contactsArg
        : (user.emergencyContacts || []);
      const contactEmails = [...new Set(
        contactList
          .map((c) => String(c?.email || '').trim().toLowerCase())
          .filter((e) => e && e.includes('@') && e !== victimEmailLower),
      )];

      if (contactEmails.length > 0) {
        to = contactEmails;
      } else if (covert) {
        // Duress-Safe: Tuyệt đối KHÔNG gửi về email nạn nhân, định tuyến về hộp thư trực TOC!
        to = process.env.GMAIL_USER || 'toc-dispatch@safesolo.vn';
        isSelfBackupOnly = false;
      } else if (victimEmailLower) {
        to = victimEmailLower;
        isSelfBackupOnly = true;
      } else {
        to = process.env.GMAIL_USER || 'toc-dispatch@safesolo.vn';
        isSelfBackupOnly = true;
      }
    } else {
      const opts = firstArg;
      victimName = opts.victimName || 'Người dùng SafeSolo';
      victimPhone = opts.victimPhone || '';
      victimEmailLower = String(opts.victimEmail || '').trim().toLowerCase();
      triggerSource = opts.triggerSource || 'SOS_BUTTON';
      covert = Boolean(opts.covert || String(triggerSource).toUpperCase().includes('DURESS'));
      const rawTo = Array.isArray(opts.to) ? opts.to : [opts.to || process.env.GMAIL_USER];
      const safeTo = covert && victimEmailLower
        ? rawTo.filter((e) => String(e || '').trim().toLowerCase() !== victimEmailLower)
        : rawTo;
      to = safeTo.length > 0 ? safeTo : (process.env.GMAIL_USER || 'toc-dispatch@safesolo.vn');
      if (Number.isFinite(Number(opts.lat)) && Number.isFinite(Number(opts.lng))) {
        lat = Number(opts.lat);
        lng = Number(opts.lng);
      }
      approxAddress = opts.approxAddress || (lat != null ? 'Theo tọa độ GPS trực tiếp' : 'Chưa định vị được GPS');
      heartRate = opts.heartRate;
      spo2 = opts.spo2 ?? opts.spO2 ?? null;
      battery = opts.battery;
      trackingUrl = opts.trackingUrl || '';
      incidentId = String(opts.incidentId || '');
      shareToken = String(opts.shareToken || '');
      nearestHospital = opts.nearestHospital || '';
      medicalProfile = opts.medicalProfile;
      isSelfBackupOnly = Boolean(opts.isSelfBackupOnly) && !covert;
    }

    const hasRealGps = lat != null && lng != null;
    const mapUrl = hasRealGps ? `https://www.google.com/maps?q=${lat},${lng}` : '';
    const backupTag = isSelfBackupOnly ? ' [Bản sao lưu - Chưa có email người bảo hộ]' : '';
    const subject = covert
      ? `🔇 [CẢNH BÁO BÍ MẬT - DURESS] ${victimName.toUpperCase()} CẦN CAN THIỆP 113 NGAY — KHÔNG GỌI ĐIỆN CHO NẠN NHÂN!`
      : `🚨 [KHẨN CẤP SOS] ${victimName.toUpperCase()} ĐANG CẦN TRỢ GIÚP GẤP!${backupTag}`;

    const triggerLabels = {
      DURESS_PIN: 'Mã bí mật Duress PIN (Bị đe dọa / Khống chế)',
      DURESS_SILENT_SOS: 'Mã bí mật Duress PIN (Bị đe dọa / Khống chế)',
      DEADMAN_EXPIRED: 'Hết hạn Dead-Man Timer không phản hồi',
      DEAD_MAN_TIMEOUT: 'Hết hạn Dead-Man Timer không phản hồi',
      WATCH_FALL_4PHASE: 'Phát hiện té ngã 4 pha trên Samsung Galaxy Watch 5',
      FALL_DETECTED: 'Phát hiện té ngã khẩn cấp',
      SOFT_COLLAPSE_DETECTED: 'Phát hiện gục mềm / nghi ngờ đột quỵ trên Watch 5',
      STROKE_BEFAST_EMERGENCY: 'Cảnh báo Đột quỵ BE-FAST (Giờ Vàng 4.5h)',
      STROKE_GOLDEN_HOUR_EMERGENCY: 'Cảnh báo Đột quỵ BE-FAST (Giờ Vàng 4.5h)',
      RESTING_HR_ANOMALY: 'Cảnh báo nhịp tim nghỉ bất thường trên Watch 5',
      WATCH_HARDWARE_SOS: 'Kích hoạt nút SOS trực tiếp trên Galaxy Watch 5',
      SAFETY_TIMER_OVERDUE: 'Hết thời gian hẹn giờ an toàn không điểm danh',
    };
    const triggerText = triggerLabels[triggerSource] || 'Kích hoạt tín hiệu SOS Khẩn cấp';

    const bloodType = medicalProfile?.bloodType || 'Chưa cập nhật';
    const bloodVerifiedBadge = medicalProfile?.bloodTypeVerified ? ' ✓ (Đã xét nghiệm)' : '';
    const allergies = medicalProfile?.severeAllergies || medicalProfile?.allergies || 'Chưa ghi nhận';
    const conditions = medicalProfile?.conditions || 'Chưa ghi nhận';
    const medications = medicalProfile?.medications || 'Chưa ghi nhận';
    const implanted = medicalProfile?.implantedDevices || '';
    const hasEpiPen = Boolean(medicalProfile?.hasEpiPen);

    // Tạo 2 nút 1-Click HMAC ACK ngay trong Gmail
    const apiBase = resolvePublicApiBaseUrl();
    const ackEnRouteToken = incidentId
      ? communicationHubService.createEmailAckToken({
          incidentId,
          shareToken,
          guardianName: 'Người bảo hộ (Gmail)',
          ackStatus: 'ACK_EN_ROUTE',
        })
      : '';
    const ackNeed115Token = incidentId
      ? communicationHubService.createEmailAckToken({
          incidentId,
          shareToken,
          guardianName: 'Người bảo hộ (Gmail)',
          ackStatus: 'ACK_NEED_115',
        })
      : '';
    const ackEnRouteUrl = ackEnRouteToken ? `${apiBase}/public/comms/email-ack?token=${encodeURIComponent(ackEnRouteToken)}` : '';
    const ackNeed115Url = ackNeed115Token ? `${apiBase}/public/comms/email-ack?token=${encodeURIComponent(ackNeed115Token)}` : '';

    const headerBg = covert
      ? 'linear-gradient(135deg,#7c2d12 0%,#991b1b 100%)'
      : 'linear-gradient(135deg,#dc2626 0%,#991b1b 100%)';

    const duressBannerHtml = covert
      ? `<div style="background:#fef2f2;border:2px solid #dc2626;border-radius:12px;padding:16px;margin-bottom:18px;color:#991b1b;">
          <div style="font-size:13px;font-weight:900;text-transform:uppercase;letter-spacing:0.5px;margin-bottom:6px;">
            🔇 GIAO THỨC CẢNH BÁO BÍ MẬT — NẠN NHÂN ĐANG BỊ KHỐNG CHẾ
          </div>
          <div style="font-size:13px;line-height:1.6;">
            • <strong>TUYỆT ĐỐI KHÔNG GỌI ĐIỆN HOẶC NHẮN TIN</strong> cho nạn nhân để tránh làm đối tượng kích động.<br>
            • Hệ thống đã tự động khóa còi hú và kích hoạt ghi âm bí mật Safe Vault.<br>
            • Hãy <strong>báo ngay Công an 113</strong> hoặc bấm nút xác nhận bên dưới để Trung tâm TOC phối hợp xử lý ngầm.
          </div>
        </div>`
      : '';

    const ackButtonsHtml = ackEnRouteUrl
      ? `<div style="background:#f8fafc;border:1px solid #cbd5e1;border-radius:12px;padding:16px;margin:18px 0;">
          <div style="font-size:11.5px;font-weight:800;color:#334155;text-transform:uppercase;letter-spacing:0.6px;margin-bottom:10px;">
            ⚡ XÁC NHẬN 1-CHẠM VỀ TRUNG TÂM ĐIỀU PHỐI TOC (KHÔNG CẦN ĐĂNG NHẬP)
          </div>
          <a href="${ackEnRouteUrl}" style="display:block;background:#059669;color:#ffffff;text-align:center;padding:13px 16px;border-radius:10px;font-weight:800;text-decoration:none;font-size:13.5px;margin-bottom:10px;">
            ✅ TÔI ĐÃ NẮM THÔNG TIN — ĐANG XỬ LÝ / ĐANG TỚI
          </a>
          <a href="${ackNeed115Url}" style="display:block;background:#b91c1c;color:#ffffff;text-align:center;padding:12px 16px;border-radius:10px;font-weight:800;text-decoration:none;font-size:13px;">
            🚑 KHÔNG LIÊN LẠC ĐƯỢC — NHỜ 115 / TOC HỖ TRỢ KHẨN CẤP
          </a>
        </div>`
      : '';

    const html = `<!DOCTYPE html>
<html lang="vi">
<head><meta charset="UTF-8"><title>${subject}</title></head>
<body style="margin:0;padding:20px;background:#f1f5f9;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Arial,sans-serif;color:#0f172a;">
  <div style="max-width:600px;margin:0 auto;background:#ffffff;border-radius:16px;border:2px solid #dc2626;overflow:hidden;box-shadow:0 8px 24px rgba(15,23,42,0.08);">
    <div style="background:${headerBg};padding:26px 24px;text-align:center;color:#ffffff;">
      <div style="font-size:11px;font-weight:800;letter-spacing:1.2px;text-transform:uppercase;opacity:0.9;">
        SAFESOLO EMERGENCY TOC · ${covert ? 'P0 SILENT DURESS' : 'P1 CRITICAL SOS'}
      </div>
      <h1 style="margin:6px 0 0;font-size:21px;font-weight:900;">${covert ? '🔇 CẢNH BÁO BÍ MẬT KHẨN CẤP' : '🚨 CẢNH BÁO CẤP CỨU SOS KHẨN'}</h1>
      <p style="margin:6px 0 0;font-size:13px;opacity:0.92;">Thời điểm phát lệnh: ${new Date().toLocaleString('vi-VN', { timeZone: 'Asia/Ho_Chi_Minh' })} (GMT+7)</p>
    </div>
    <div style="padding:24px;">
      ${duressBannerHtml}
      <div style="background:#fef2f2;border-left:4px solid #dc2626;border-radius:10px;padding:14px 16px;margin-bottom:18px;">
        <div style="font-size:11px;font-weight:800;color:#b91c1c;text-transform:uppercase;">NẠN NHÂN CẦN HỖ TRỢ:</div>
        <div style="font-size:19px;font-weight:900;color:#0f172a;margin-top:2px;">${victimName.toUpperCase()}</div>
        <div style="font-size:13px;color:#991b1b;margin-top:4px;">Nguyên nhân: <strong>${triggerText}</strong></div>
      </div>

      <table role="presentation" style="width:100%;border-collapse:collapse;font-size:13px;margin-bottom:18px;">
        <tr><td style="padding:7px 0;color:#64748b;border-bottom:1px solid #f1f5f9;">📍 Vị trí ước tính:</td><td style="padding:7px 0;font-weight:700;text-align:right;border-bottom:1px solid #f1f5f9;">${approxAddress}</td></tr>
        <tr><td style="padding:7px 0;color:#64748b;border-bottom:1px solid #f1f5f9;">🌐 Tọa độ GPS:</td><td style="padding:7px 0;font-weight:700;text-align:right;font-family:monospace;border-bottom:1px solid #f1f5f9;">${hasRealGps ? `${lat.toFixed(6)}, ${lng.toFixed(6)}` : 'Chưa lấy được GPS'}</td></tr>
        ${heartRate ? `<tr><td style="padding:7px 0;color:#64748b;border-bottom:1px solid #f1f5f9;">❤️ Nhịp tim Watch:</td><td style="padding:7px 0;font-weight:800;color:#dc2626;text-align:right;border-bottom:1px solid #f1f5f9;">${heartRate} BPM${spo2 ? ` · SpO2 ${spo2}%` : ''}</td></tr>` : ''}
        ${battery != null ? `<tr><td style="padding:7px 0;color:#64748b;border-bottom:1px solid #f1f5f9;">🔋 Mức pin thiết bị:</td><td style="padding:7px 0;font-weight:700;text-align:right;border-bottom:1px solid #f1f5f9;">${battery}%</td></tr>` : ''}
        ${!covert && victimPhone ? `<tr><td style="padding:7px 0;color:#64748b;border-bottom:1px solid #f1f5f9;">📞 Số điện thoại nạn nhân:</td><td style="padding:7px 0;font-weight:800;text-align:right;border-bottom:1px solid #f1f5f9;"><a href="tel:${victimPhone}" style="color:#0284c7;text-decoration:none;">${victimPhone}</a></td></tr>` : ''}
        ${nearestHospital ? `<tr><td style="padding:7px 0;color:#64748b;">🏥 Bệnh viện 115 gần nhất:</td><td style="padding:7px 0;font-weight:700;text-align:right;">${nearestHospital}</td></tr>` : ''}
      </table>

      ${hasRealGps ? `<a href="${mapUrl}" style="display:block;background:#dc2626;color:#ffffff;text-align:center;padding:13px 18px;border-radius:10px;font-weight:800;text-decoration:none;margin-bottom:10px;font-size:13.5px;">🗺️ MỞ GOOGLE MAPS CHỈ ĐƯỜNG TỚI HIỆN TRƯỜNG</a>` : ''}
      ${trackingUrl ? `<a href="${trackingUrl}" style="display:block;background:#0284c7;color:#ffffff;text-align:center;padding:12px 18px;border-radius:10px;font-weight:800;text-decoration:none;margin-bottom:12px;font-size:13.5px;">🛰️ MỞ BẢN ĐỒ THEO DÕI TRỰC TIẾP (/track)</a>` : ''}

      ${ackButtonsHtml}

      <div style="background:#f0f9ff;border:1px solid #bae6fd;border-left:4px solid #0284c7;border-radius:10px;padding:15px;margin-bottom:16px;">
        <div style="font-size:11.5px;font-weight:800;color:#0369a1;text-transform:uppercase;margin-bottom:8px;">📋 HỒ SƠ Y TẾ KHẨN CẤP (CHUẨN BỆNH VIỆN)</div>
        <div style="font-size:13px;color:#1e293b;line-height:1.65;">
          • <strong>Nhóm máu:</strong> <span style="color:#b45309;font-weight:800;">${bloodType}${bloodVerifiedBadge}</span><br>
          • <strong>Dị ứng nghiêm trọng:</strong> <span style="color:#dc2626;font-weight:700;">${allergies}</span>${hasEpiPen ? ' · <strong>(Có mang bút tiêm EpiPen)</strong>' : ''}<br>
          • <strong>Bệnh nền / Tiền sử:</strong> ${conditions}<br>
          • <strong>Thuốc đang sử dụng:</strong> ${medications}
          ${implanted ? `<br>• <strong>Thiết bị cấy ghép:</strong> ${implanted}` : ''}
        </div>
      </div>

      <div style="font-size:12px;color:#475569;text-align:center;line-height:1.55;">
        ${
          covert
            ? '🔇 <strong>Nhắc lại:</strong> KHÔNG gọi điện hay nhắn tin vào điện thoại nạn nhân. Hãy phối hợp ngay với Công an 113 & Trung tâm TOC.'
            : '⚠️ <strong>Hướng dẫn khẩn:</strong> Hãy xác nhận bằng nút màu xanh ở trên, gọi kiểm tra nạn nhân hoặc gọi ngay Tổng đài Cấp cứu <strong>115</strong> / Công an <strong>113</strong>.'
        }
      </div>
    </div>
    <div style="background:#f8fafc;padding:14px;text-align:center;font-size:11px;color:#64748b;border-top:1px solid #e2e8f0;">
      © 2026 SafeSolo Emergency Response TOC · Mã ca: ${incidentId || 'LIVE-SOS'} · Xác thực HMAC-SHA256
    </div>
  </div>
</body>
</html>`;

    const res = await this.sendMail({
      to,
      subject,
      html,
      text: covert
        ? `[BÍ MẬT DURESS] ${victimName} cần can thiệp 113 ngay! TUYỆT ĐỐI KHÔNG GỌI ĐIỆN CHO NẠN NHÂN. Vị trí: ${approxAddress}${hasRealGps ? ` (${mapUrl})` : ''}${ackEnRouteUrl ? ` | Xác nhận TOC: ${ackEnRouteUrl}` : ''}`
        : `[KHẨN CẤP SOS] ${victimName} (${triggerText})! Vị trí: ${approxAddress}${hasRealGps ? ` (${mapUrl})` : ''}${trackingUrl ? ` | Theo dõi: ${trackingUrl}` : ''}. Nhóm máu: ${bloodType}. Dị ứng: ${allergies}.`,
      meta: {
        templateType: covert ? 'SOS_DURESS_COVERT' : 'SOS_GUARDIAN',
        recipientRole: covert && !contactsArg?.length ? 'TOC_ADMIN' : 'GUARDIAN',
        incidentId,
        covert,
        victimEmail: victimEmailLower,
        hasAckButtons: Boolean(ackEnRouteUrl),
        dedupKey: incidentId ? `gmail:sos:${incidentId}:${Array.isArray(to) ? to.join(',') : to}` : null,
        dedupWindowMs: 25000,
      },
    });
    return {
      ...res,
      recipients: Array.isArray(to) ? to : [to],
      isSelfBackupOnly,
      covert,
    };
  }

  /**
   * Template email: Thông báo Hủy báo động nhầm / Nạn nhân đã an toàn
   */
  async sendSosCancelledEmail({ to, victimName, isFalseAlarm = true, resolvedBy = '', notes = '' }) {
    const recipients = (Array.isArray(to) ? to : [to])
      .map((e) => String(e || '').trim().toLowerCase())
      .filter((e) => e && e.includes('@'));
    if (!recipients.length) {
      return { success: false, skipped: true, reason: 'No guardian email recipients' };
    }
    const cleanVictim = victimName || 'Người thân SafeSolo';
    const title = isFalseAlarm
      ? `✅ [ĐÃ HỦY BÁO ĐỘNG NHẦM] ${cleanVictim} xác nhận an toàn`
      : `✅ [ĐÃ KẾT THÚC SỰ CỐ] ${cleanVictim} hiện đã an toàn`;
    const detail = isFalseAlarm
      ? `${cleanVictim} vừa xác nhận tín hiệu SOS trước đó là báo động nhầm và hiện hoàn toàn bình an.`
      : `Sự cố khẩn cấp của ${cleanVictim} đã được xử lý và đóng lại an toàn.`;
    const html = `
<!DOCTYPE html>
<html lang="vi">
<body style="font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Arial, sans-serif; background:#0b0f19; color:#f1f5f9; padding:20px;">
  <div style="max-width:580px; margin:0 auto; background:#0f172a; border-radius:16px; border:2px solid #10b981; overflow:hidden;">
    <div style="background:linear-gradient(135deg,#059669,#047857); padding:24px; text-align:center; color:#fff;">
      <h2 style="margin:0;">${title}</h2>
    </div>
    <div style="padding:24px; font-size:14px; line-height:1.6; color:#e2e8f0;">
      <p>${detail}</p>
      ${resolvedBy ? `<p><strong>Người xác nhận:</strong> ${resolvedBy}</p>` : ''}
      ${notes ? `<p><strong>Ghi chú:</strong> ${notes}</p>` : ''}
      <p style="color:#94a3b8; font-size:12px;">Thời gian: ${new Date().toLocaleString('vi-VN', { timeZone: 'Asia/Ho_Chi_Minh' })}</p>
    </div>
  </div>
</body>
</html>`;
    return this.sendMail({
      to: recipients,
      subject: title,
      html,
      text: `${title}. ${detail}${notes ? ` Ghi chú: ${notes}` : ''}`,
      meta: {
        templateType: 'ALL_CLEAR',
        recipientRole: 'GUARDIAN',
      },
    });
  }

  /**
   * Template email: Thư Bổ Nhiệm & Cấp Quyền Hiệp Sĩ 6 Ngạch Chuyên Môn (Nhóm 35 + Nhóm 40)
   */
  async sendHeroKycApprovedEmail(user, document, issuedDoc = null) {
    const to = user.email || document.email;
    if (!to) return { success: false, error: 'User has no email' };

    const heroName = user.fullName || document.fullName || 'Hiệp Sĩ SafeSolo';
    const cat = document.professionCategory || 'MEDICAL_NURSE';
    const tier = document.specialtyTier || document.competencyTier || 'TIER_A_SPECIALIZED';
    const certNum = document.credentialNumber || 'CERT-APPROVED';
    const unit = document.workingUnit || 'Mạng lưới Phản ứng Nhanh TOC SafeSolo';

    const trackMap = {
      MEDICAL_EMERGENCY: {
        title: 'BÁC SĨ / CẤP CỨU NGOẠI VIỆN (TIER S — Y TẾ CHUYÊN SÂU)',
        color: '#059669',
        scope: 'CPR/AED chuẩn AHA, quản lý đường thở, băng ép garô CAT, xử trí phản vệ / đột quỵ / chấn thương theo y lệnh 115.',
      },
      MEDICAL_NURSE: {
        title: 'ĐIỀU DƯỠNG / Y SĨ CẤP CỨU NGOẠI VIỆN (TIER S)',
        color: '#059669',
        scope: 'CPR/AED chuẩn AHA, kiểm soát chảy máu, theo dõi sinh tồn & bàn giao SBAR 115.',
      },
      FIRE_RESCUE: {
        title: 'CẢNH SÁT PCCC & CỨU NẠN CỨU HỘ (TIER A)',
        color: '#dc2626',
        scope: 'Cứu nạn không gian kín, sơ tán hỏa hoạn / ngập lụt, phối hợp Tổng đài 114 & 115.',
      },
      POLICE_SECURITY: {
        title: 'LỰC LƯỢNG AN NINH / TRẬT TỰ CƠ SỞ (TIER A)',
        color: '#0284c7',
        scope: 'Bảo vệ hiện trường, hỗ trợ ca an ninh phức tạp theo cặp Buddy-Pair, phối hợp Công an 113.',
      },
      SEARCH_RESCUE_WFR: {
        title: 'CỨU HỘ DÃ NGOẠI / ĐỊA HÌNH HIỂM TRỞ WFR (TIER A)',
        color: '#d97706',
        scope: 'Định vị ngoại tuyến, cố định chấn thương dã chiến, chống hạ thân nhiệt & tải thương.',
      },
      WILDERNESS_EXPLORER: {
        title: 'CỨU HỘ ĐỊA HÌNH HIỂM TRỞ WFR (TIER A)',
        color: '#d97706',
        scope: 'Định vị ngoại tuyến, cố định chấn thương dã chiến, chống hạ thân nhiệt & tải thương.',
      },
      CERTIFIED_FIRST_AID: {
        title: 'CỨU THƯƠNG VIÊN SƠ CẤP CỨU CHỮ THẬP ĐỎ (TIER B)',
        color: '#2563eb',
        scope: 'Sơ cấp cứu ban đầu an toàn, mở tủ OpenAED, dẫn đường xe 115 (áp dụng Tập sự 2 ca đầu, không đi đơn lẻ ca an ninh cao).',
      },
      COMMUNITY_HELPER: {
        title: 'TÌNH NGUYỆN VIÊN CỘNG ĐỒNG XÁC THỰC (TIER B)',
        color: '#2563eb',
        scope: 'Hỗ trợ tiếp cận ban đầu, mở tủ AED, phối hợp dẫn đường 115 (bắt buộc Tập sự 2 ca đầu & không xử lý đơn lẻ ca Nghi bẫy).',
      },
    };
    const track = trackMap[cat] || trackMap.MEDICAL_NURSE;
    const verifyUrl = issuedDoc?.docNumber
      ? `${getPublicWebBaseUrl()}/verify-doc/${encodeURIComponent(issuedDoc.docNumber)}`
      : '';

    const subject = `🎖️ [SAFESOLO TOC] QUYẾT ĐỊNH BỔ NHIỆM HIỆP SĨ CỨU HỘ: ${heroName.toUpperCase()}`;
    const html = `<!DOCTYPE html>
<html lang="vi">
<head><meta charset="UTF-8"><title>Bổ nhiệm Hiệp Sĩ SafeSolo</title></head>
<body style="margin:0;padding:20px;background:#f1f5f9;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Arial,sans-serif;color:#0f172a;">
  <div style="max-width:600px;margin:0 auto;background:#ffffff;border-radius:16px;border:2px solid ${track.color};overflow:hidden;">
    <div style="background:${track.color};padding:26px 24px;text-align:center;color:#ffffff;">
      <div style="font-size:11px;font-weight:800;letter-spacing:1.2px;text-transform:uppercase;">HỘI ĐỒNG THẨM ĐỊNH 6 NGẠCH SAFESOLO TOC</div>
      <h1 style="margin:6px 0 0;font-size:21px;font-weight:900;">QUYẾT ĐỊNH BỔ NHIỆM HIỆP SĨ CỨU HỘ</h1>
      ${issuedDoc?.docNumber ? `<p style="margin:6px 0 0;font-family:monospace;font-size:13px;">Số hiệu văn bản: ${issuedDoc.docNumber}</p>` : ''}
    </div>
    <div style="padding:24px;font-size:14px;line-height:1.65;color:#1e293b;">
      <p style="margin-top:0;">Kính gửi Đồng chí / Hiệp sĩ <strong>${heroName}</strong>,</p>
      <p>Hội đồng Thẩm định TOC xác nhận hồ sơ KYC &amp; bài sát hạch của bạn đã đạt chuẩn năng lực cứu hộ ngoại viện SafeSolo.</p>
      <div style="background:#f8fafc;border:1px solid #cbd5e1;border-left:4px solid ${track.color};border-radius:10px;padding:16px;margin:16px 0;font-size:13px;">
        <div style="font-weight:800;color:${track.color};margin-bottom:8px;">${track.title}</div>
        • <strong>Số hiệu CCHN / Chứng chỉ:</strong> <code>${certNum}</code><br>
        • <strong>Đơn vị công tác:</strong> ${unit}<br>
        • <strong>Phân hạng năng lực:</strong> ${tier}<br>
        • <strong>Phạm vi tác chiến:</strong> ${track.scope}
      </div>
      <div style="background:#eff6ff;border-left:4px solid #2563eb;border-radius:8px;padding:13px;font-size:12.5px;color:#1e3a8a;margin-bottom:16px;">
        ⚖️ <strong>Lá Chắn Pháp Lý:</strong> Điều 87 Luật Khám bệnh, chữa bệnh 2023 &amp; Điều 23 BLHS 2015 · Quỹ HeroShield bảo trợ pháp lý &amp; bồi hoàn vật tư sơ cứu.
      </div>
      ${verifyUrl ? `<a href="${verifyUrl}" style="display:block;text-align:center;background:#0f172a;color:#ffffff;text-decoration:none;font-weight:700;padding:12px 18px;border-radius:10px;font-size:13px;">🔐 Tra cứu &amp; Xác thực Quyết định Ký số QR (${issuedDoc.docNumber})</a>` : ''}
    </div>
    <div style="background:#f8fafc;padding:14px;text-align:center;font-size:11px;color:#64748b;border-top:1px solid #e2e8f0;">
      © 2026 SafeSolo Emergency Response TOC · Chứng chỉ điện tử bảo mật HMAC-SHA256
    </div>
  </div>
</body>
</html>`;

    return this.sendMail({
      to,
      subject,
      html,
      text: `[SAFESOLO] Chúc mừng ${heroName} đã được bổ nhiệm Hiệp Sĩ ${track.title} (CCHN: ${certNum})${issuedDoc?.docNumber ? ` | Văn bản: ${issuedDoc.docNumber}` : ''}.`,
      meta: {
        templateType: 'KYC_RESULT',
        recipientRole: 'HERO',
        docNumber: issuedDoc?.docNumber || null,
      },
    });
  }

  /**
   * Template email: Thư Từ Chối KYC & Hướng Dẫn Bổ Sung
   */
  async sendHeroKycRejectedEmail(user, reason = 'Hồ sơ chưa đáp ứng tiêu chuẩn') {
    const to = user.email;
    if (!to) return { success: false, error: 'User has no email' };
    const name = user.fullName || 'Bạn';

    const subject = `⚠️ [SAFESOLO] THÔNG BÁO KẾT QUẢ THẨM ĐỊNH HỒ SƠ HIỆP SĨ`;
    const html = `
<!DOCTYPE html>
<html lang="vi">
<head>
  <meta charset="UTF-8">
  <title>Kết quả thẩm định KYC SafeSolo</title>
  <style>
    body { font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif; background-color: #0b0f19; margin: 0; padding: 20px; color: #f1f5f9; }
    .container { max-width: 560px; margin: 0 auto; background: #0f172a; border-radius: 16px; border: 1px solid #eab308; overflow: hidden; }
    .header { background: #1e293b; padding: 24px; text-align: center; border-bottom: 2px solid #eab308; }
    .content { padding: 24px; }
    .reason-box { background: rgba(234, 179, 8, 0.15); border: 1px solid #eab308; border-radius: 10px; padding: 14px; margin: 16px 0; color: #fef08a; font-size: 13px; line-height: 1.5; }
    .footer { background: #0b1120; padding: 16px; text-align: center; font-size: 11px; color: #64748b; }
  </style>
</head>
<body>
  <div class="container">
    <div class="header">
      <h2 style="margin: 0; color: #facc15;">THÔNG BÁO THẨM ĐỊNH HỒ SƠ</h2>
      <p style="margin: 4px 0 0; color: #94a3b8; font-size: 12.5px;">Hội đồng Chuyên môn Cấp cứu SafeSolo TOC</p>
    </div>
    <div class="content">
      <p style="color: #cbd5e1; font-size: 14px; line-height: 1.6;">
        Chào bạn <strong>${name}</strong>,<br>
        Cảm ơn tinh thần nhiệt huyết của bạn dành cho cộng đồng. Sau khi đối soát, hồ sơ của bạn chưa đủ điều kiện thăng hạng Hiệp Sĩ Phản Ứng Nhanh vì lý do sau:
      </p>
      <div class="reason-box">
        📋 <strong>Lý do từ chối:</strong><br>
        ${reason}
      </div>
      <p style="color: #94a3b8; font-size: 13px; line-height: 1.5;">
        Theo quy định tại <strong>Điều 87 Luật Khám bệnh, chữa bệnh 2023</strong>, thành viên tham gia phản ứng nhanh ngoại viện bắt buộc phải có chứng chỉ chuyên môn (Y tế, Công an, PCCC, hoặc Cứu hộ dã ngoại WFR) và vượt qua bài sát hạch lâm sàng tối thiểu 18/20 điểm.
      </p>
      <p style="color: #38bdf8; font-size: 13px;">
        👉 Bạn có thể nộp bổ sung bằng cấp hoặc thi lại bài sát hạch lâm sàng bất kỳ lúc nào trên ứng dụng SafeSolo.
      </p>
    </div>
    <div class="footer">
      © 2026 SafeSolo Emergency Response TOC
    </div>
  </div>
</body>
</html>
    `;

    return this.sendMail({
      to,
      subject,
      html,
      text: `[SAFESOLO] Hồ sơ Hiệp sĩ của bạn chưa đạt yêu cầu: ${reason}. Vui lòng mở app SafeSolo để bổ sung chứng chỉ theo hướng dẫn.`,
    });
  }

  /**
   * Template email: Cấp Voucher Bồi Hoàn Vật Tư Tiêu Hao FPT Long Châu (SBAR Restock)
   */
  async sendHeroShieldVoucherEmail(user, voucherData) {
    const to = user.email;
    if (!to) return { success: false, error: 'User has no email' };

    const heroName = user.fullName || 'Hiệp Sĩ SafeSolo';
    const code = voucherData.voucherCode || 'RESTOCK-LONGCHAU-8821';
    const items = voucherData.itemsGranted || '2 Gạc vô trùng 10x10cm • 1 Băng ép garô CAT • 1 Mặt nạ CPR bỏ túi';
    const expiresAt = voucherData.expiresAt ? new Date(voucherData.expiresAt).toLocaleDateString('vi-VN') : '30 ngày tới';

    const subject = `🎁 [HEROSHIELD] VOUCHER BỒI HOÀN VẬT TƯ Y TẾ MIỄN PHÍ: ${code}`;
    const html = `
<!DOCTYPE html>
<html lang="vi">
<head>
  <meta charset="UTF-8">
  <title>Voucher Bồi Hoàn HeroShield</title>
  <style>
    body { font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif; background-color: #0b0f19; margin: 0; padding: 20px; color: #f1f5f9; }
    .container { max-width: 560px; margin: 0 auto; background: #0f172a; border-radius: 16px; border: 2px solid #f59e0b; overflow: hidden; }
    .header { background: linear-gradient(135deg, #78350f 0%, #451a03 100%); padding: 24px; text-align: center; }
    .content { padding: 24px; }
    .code-box { background: #1e293b; border: 2px dashed #f59e0b; border-radius: 12px; padding: 18px; text-align: center; margin: 18px 0; }
    .code-val { font-family: 'SF Mono', Consolas, monospace; font-size: 26px; font-weight: 800; color: #fbbf24; letter-spacing: 2px; }
    .footer { background: #0b1120; padding: 16px; text-align: center; font-size: 11px; color: #64748b; }
  </style>
</head>
<body>
  <div class="container">
    <div class="header">
      <h2 style="margin: 0; color: #ffffff;">🎁 LÁ CHẮN BẢO HIỂM HEROSHIELD</h2>
      <p style="margin: 4px 0 0; color: #fde68a; font-size: 13px;">Bồi hoàn vật tư tiêu hao khẩn cấp sau ca cứu nạn</p>
    </div>
    <div class="content">
      <p style="color: #e2e8f0; font-size: 14px; line-height: 1.6;">
        Chào Hiệp sĩ <strong>${heroName}</strong>,<br>
        Dựa trên biên bản bàn giao cấp cứu SBAR cho đội ngũ 115, Quỹ HeroShield trân trọng gửi bạn mã voucher nhận bù vật tư y tế cá nhân miễn phí:
      </p>

      <div class="code-box">
        <div style="font-size: 11px; color: #94a3b8; font-weight: bold; text-transform: uppercase; margin-bottom: 6px;">MÃ VOUCHER ĐỔI VẬT TƯ:</div>
        <div class="code-val">${code}</div>
        <div style="font-size: 12px; color: #38bdf8; margin-top: 6px;">Hạn dùng: ${expiresAt}</div>
      </div>

      <div style="background: #1e293b; border-radius: 10px; padding: 14px; margin-bottom: 16px;">
        <div style="font-size: 12px; color: #f59e0b; font-weight: bold; margin-bottom: 6px;">📦 VẬT TƯ ĐƯỢC NHẬN MIỄN PHÍ:</div>
        <div style="font-size: 13px; color: #f8fafc; line-height: 1.5;">${items}</div>
      </div>

      <p style="color: #94a3b8; font-size: 12.5px; line-height: 1.5;">
        🏥 <strong>Điểm áp dụng:</strong> Đưa mã voucher này tại bất kỳ chi nhánh <strong>Nhà thuốc FPT Long Châu</strong> hoặc <strong>Pharmacity</strong> trên toàn quốc để nhận vật tư ngay tại quầy!
      </p>
    </div>
    <div class="footer">
      © 2026 SafeSolo HeroShield · Quỹ Bảo Trợ Hiệp Sĩ Ngoại Viện
    </div>
  </div>
</body>
</html>
    `;

    return this.sendMail({
      to,
      subject,
      html,
      text: `[HEROSHIELD] Mã voucher bồi hoàn vật tư của bạn là: ${code}. Đổi vật tư miễn phí tại Nhà thuốc Long Châu toàn quốc. Hạn dùng: ${expiresAt}.`,
    });
  }

  /**
   * Template email: Lệnh Điều Phối Tiếp Sức Máu Hiếm Khẩn Cấp SafeBlood Relay
   */
  async sendSafeBloodRelayAlertEmail(donor, bloodRequest) {
    const to = donor.email;
    if (!to) return { success: false, error: 'Donor has no email' };

    const donorName = donor.fullName || 'Tình nguyện viên SafeBlood';
    const hospital = bloodRequest.hospitalName || 'Bệnh viện Chợ Rẫy TP.HCM';
    const bloodType = bloodRequest.targetBloodGroup || 'O-';
    const fastTrackQr = bloodRequest.fastTrackQr || 'FAST-TRACK-CR-STAT-0992';

    const subject = `🩸 [SAFEBLOOD STAT] KHẨN CẤP: BỆNH VIỆN CẦN NHÓM MÁU HIẾM ${bloodType}!`;
    const html = `
<!DOCTYPE html>
<html lang="vi">
<head>
  <meta charset="UTF-8">
  <title>Lệnh điều phối máu SafeBlood</title>
  <style>
    body { font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif; background-color: #0b0f19; margin: 0; padding: 20px; color: #f1f5f9; }
    .container { max-width: 560px; margin: 0 auto; background: #0f172a; border-radius: 16px; border: 2px solid #dc2626; overflow: hidden; }
    .header { background: linear-gradient(135deg, #991b1b 0%, #450a0a 100%); padding: 26px; text-align: center; }
    .content { padding: 24px; }
    .qr-card { background: #ffffff; color: #0f172a; border-radius: 12px; padding: 18px; text-align: center; margin: 18px 0; }
    .footer { background: #0b1120; padding: 16px; text-align: center; font-size: 11px; color: #64748b; }
  </style>
</head>
<body>
  <div class="container">
    <div class="header">
      <h2 style="margin: 0; color: #ffffff;">🩸 MẠNG LƯỚI TIẾP SỨC MÁU HIẾM SAFEBLOOD</h2>
      <p style="margin: 4px 0 0; color: #fca5a5; font-size: 13px;">Lệnh Điều Phối Khẩn Cấp Bệnh Viện Hạng 1</p>
    </div>
    <div class="content">
      <p style="color: #e2e8f0; font-size: 14px; line-height: 1.6;">
        Kính gửi Bạn <strong>${donorName}</strong>,<br>
        <strong>${hospital}</strong> vừa phát lệnh điều phối khẩn cấp (STAT) cần <strong>nhóm máu hiếm ${bloodType}</strong> để cấp cứu ca mổ nguy kịch. Hệ thống SafeBlood nhận diện bạn có nhóm máu tương thích sinh học hoàn hảo!
      </p>

      <div class="qr-card">
        <div style="font-size: 12px; color: #dc2626; font-weight: 800; text-transform: uppercase;">THẺ FAST-TRACK ƯU TIÊN VÀO PHÒNG LẤY MÁU</div>
        <div style="font-family: monospace; font-size: 20px; font-weight: 800; color: #0f172a; margin: 8px 0;">${fastTrackQr}</div>
        <div style="font-size: 11.5px; color: #475569;">Đưa mã này tại Bàn Hướng Dẫn Cấp Cứu ${hospital} để vào thẳng không cần bốc số!</div>
      </div>

      <p style="color: #94a3b8; font-size: 12.5px; line-height: 1.5;">
        🌟 <strong>Quyền lợi nhân đạo:</strong> Tình nguyện viên tham gia hiến máu khẩn cấp sẽ được cộng ngay <strong>+25 điểm Trust Score</strong> và cấp huy hiệu Trái Tim Vàng trên hệ thống SafeSolo.
      </p>
    </div>
    <div class="footer">
      © 2026 SafeSolo SafeBlood Relay · Ngân Hàng Máu Khẩn Cấp Ngoại Viện
    </div>
  </div>
</body>
</html>
    `;

    return this.sendMail({
      to,
      subject,
      html,
      text: `[SAFEBLOOD] ${hospital} khẩn cấp cần nhóm máu hiếm ${bloodType}. Mã ưu tiên Fast-Track của bạn: ${fastTrackQr}. Mở app SafeSolo để nhận chỉ đường ngay!`,
      meta: { templateType: 'SOS_GUARDIAN', recipientRole: 'HERO' },
    });
  }

  /**
   * Nhóm 40 — Luồng Gmail Mới 1: Phiếu Tiền Báo Cấp Cứu Lâm Sàng SBAR Gửi Bệnh Viện / Kíp 115
   */
  async sendHospital115SbarPreAlertEmail({
    to,
    incidentId,
    hospitalName = 'Khoa Cấp Cứu 115 Tuyến Đầu',
    victimName = 'Nạn nhân khẩn cấp',
    victimAge = null,
    address = '',
    lat = null,
    lng = null,
    sbar = {},
    vitals = {},
    medical = {},
    drugContraindications = [],
    docNumber = '',
    dispatcherName = 'Trưởng ca Điều phối TOC',
  }) {
    const targetEmail = to || process.env.HOSPITAL_115_EMAIL || process.env.GMAIL_USER || 'hospital115@safesolo.vn';
    const verifyUrl = docNumber ? `${getPublicWebBaseUrl()}/verify-doc/${encodeURIComponent(docNumber)}` : '';
    const mapUrl = Number.isFinite(Number(lat)) && Number.isFinite(Number(lng))
      ? `https://www.google.com/maps?q=${lat},${lng}`
      : '';
    const subject = `🚑 [TIỀN BÁO SBAR 115] ${hospitalName} — ${victimName.toUpperCase()} (${docNumber || incidentId})`;

    const contraindicationsHtml = drugContraindications.length > 0
      ? `<div style="background:#fef2f2;border:2px solid #dc2626;border-radius:10px;padding:14px;margin:14px 0;color:#991b1b;">
          <div style="font-size:12px;font-weight:900;text-transform:uppercase;margin-bottom:6px;">⛔ CẢNH BÁO CHỐNG CHỈ ĐỊNH THUỐC &amp; DỊ ỨNG (DRUGSHIELD)</div>
          <ul style="margin:0;padding-left:18px;font-size:13px;line-height:1.55;">
            ${drugContraindications.map((c) => `<li><strong>${c}</strong></li>`).join('')}
          </ul>
        </div>`
      : '';

    const html = `<!DOCTYPE html>
<html lang="vi">
<head><meta charset="UTF-8"><title>${subject}</title></head>
<body style="margin:0;padding:20px;background:#f1f5f9;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Arial,sans-serif;color:#0f172a;">
  <div style="max-width:640px;margin:0 auto;background:#ffffff;border-radius:14px;border:2px solid #0284c7;overflow:hidden;">
    <div style="background:#0f172a;color:#ffffff;padding:22px 24px;border-bottom:4px solid #dc2626;">
      <div style="font-size:11px;font-weight:800;letter-spacing:1.2px;color:#38bdf8;text-transform:uppercase;">
        SAFESOLO 115 TOC · PHIẾU TIỀN BÁO LÂM SÀNG (CLINICAL SBAR PRE-ALERT)
      </div>
      <h1 style="margin:6px 0 0;font-size:20px;font-weight:900;">TIẾP NHẬN BỆNH NHÂN CẤP CỨU NGOẠI VIỆN</h1>
      <p style="margin:4px 0 0;font-size:12.5px;color:#cbd5e1;">Đơn vị tiếp nhận: <strong>${hospitalName}</strong> · Số phiếu: <code style="color:#fde047;">${docNumber || incidentId}</code></p>
    </div>
    <div style="padding:22px 24px;font-size:13.5px;line-height:1.6;">
      <table role="presentation" style="width:100%;border-collapse:collapse;background:#f8fafc;border:1px solid #cbd5e1;border-radius:10px;margin-bottom:14px;">
        <tr>
          <td style="padding:10px 12px;border-right:1px solid #e2e8f0;"><strong>Bệnh nhân:</strong> ${victimName}${victimAge ? ` (${victimAge} tuổi)` : ''}</td>
          <td style="padding:10px 12px;"><strong>Nhóm máu:</strong> <span style="color:#dc2626;font-weight:900;">${medical.bloodType || 'Chưa rõ'}</span>${medical.bloodTypeVerified ? ' ✓' : ''}</td>
        </tr>
        <tr>
          <td style="padding:10px 12px;border-top:1px solid #e2e8f0;border-right:1px solid #e2e8f0;"><strong>Sinh tồn:</strong> HR ${vitals.heartRate || '--'} bpm · SpO2 ${vitals.spo2 || '--'}%</td>
          <td style="padding:10px 12px;border-top:1px solid #e2e8f0;"><strong>Vị trí:</strong> ${address || 'Theo GPS'}</td>
        </tr>
      </table>

      ${contraindicationsHtml}

      <div style="background:#ffffff;border:1px solid #e2e8f0;border-radius:10px;padding:15px;margin-bottom:16px;">
        <div style="margin-bottom:8px;"><strong style="color:#0284c7;">S (Situation — Tình huống):</strong> ${sbar.situation || 'Ca cấp cứu ngoại viện kích hoạt SOS.'}</div>
        <div style="margin-bottom:8px;"><strong style="color:#0284c7;">B (Background — Bệnh sử):</strong> Dị ứng: ${medical.allergies || 'Chưa ghi nhận'} · Bệnh nền: ${medical.conditions || 'Chưa ghi nhận'} · Thuốc: ${medical.medications || 'Chưa ghi nhận'}${medical.implantedDevices ? ` · Thiết bị cấy ghép: ${medical.implantedDevices}` : ''}</div>
        <div style="margin-bottom:8px;"><strong style="color:#0284c7;">A (Assessment — Đánh giá):</strong> ${sbar.assessment || 'Đang theo dõi sinh tồn thời gian thực qua đồng hồ/Hiệp sĩ hiện trường.'}</div>
        <div><strong style="color:#dc2626;">R (Recommendation — Đề xuất):</strong> ${sbar.recommendation || 'Chuẩn bị kíp trực cấp cứu 115, phòng hồi sức và kiểm tra chéo dị ứng thuốc trước can thiệp.'}</div>
      </div>

      ${verifyUrl ? `<a href="${verifyUrl}" style="display:block;text-align:center;background:#059669;color:#ffffff;text-decoration:none;font-weight:800;padding:12px 18px;border-radius:10px;margin-bottom:10px;">🔐 XÁC THỰC PHIẾU BÀN GIAO KÝ SỐ ${docNumber} (QR / SHA-256)</a>` : ''}
      ${mapUrl ? `<a href="${mapUrl}" style="display:block;text-align:center;background:#0284c7;color:#ffffff;text-decoration:none;font-weight:700;padding:11px 18px;border-radius:10px;">📍 MỞ TỌA ĐỘ HIỆN TRƯỜNG TRÊN GOOGLE MAPS</a>` : ''}
    </div>
    <div style="background:#f8fafc;padding:12px 24px;font-size:11px;color:#64748b;border-top:1px solid #e2e8f0;">
      Người lập phiếu: ${dispatcherName} · ${new Date().toLocaleString('vi-VN', { timeZone: 'Asia/Ho_Chi_Minh' })} · Trung tâm Điều phối SafeSolo 115 TOC
    </div>
  </div>
</body>
</html>`;

    return this.sendMail({
      to: targetEmail,
      subject,
      html,
      text: `[SBAR 115] ${hospitalName} | BN: ${victimName} | Nhóm máu: ${medical.bloodType || 'N/A'} | S: ${sbar.situation || ''} | A: ${sbar.assessment || ''} | R: ${sbar.recommendation || ''}${verifyUrl ? ` | Xác thực BB-115: ${verifyUrl}` : ''}`,
      meta: {
        templateType: 'HOSPITAL_115_SBAR',
        recipientRole: 'HOSPITAL_115',
        incidentId,
        docNumber: docNumber || null,
        dedupKey: `gmail:sbar115:${incidentId}:${targetEmail}`,
        dedupWindowMs: 45000,
      },
    });
  }

  /**
   * Nhóm 40 — Luồng Gmail Mới 2: Bàn giao Văn bản Ký số Hành chính (Chuẩn Nghị định 30/2020/NĐ-CP)
   */
  async sendOfficialDocumentIssuedEmail({ to, document }) {
    if (!to || !document) return { success: false, skipped: true, reason: 'Missing recipient or document' };
    const verifyUrl = `${getPublicWebBaseUrl()}/verify-doc/${encodeURIComponent(document.docNumber)}`;
    const hashShort = document.contentHash ? String(document.contentHash).slice(0, 16) : 'SIGNED';
    const subject = `📜 [SAFESOLO TOC] BAN HÀNH VĂN BẢN KÝ SỐ: ${document.docNumber} — ${document.title}`;

    const html = `<!DOCTYPE html>
<html lang="vi">
<head><meta charset="UTF-8"><title>${subject}</title></head>
<body style="margin:0;padding:20px;background:#f1f5f9;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Arial,sans-serif;color:#0f172a;">
  <div style="max-width:600px;margin:0 auto;background:#ffffff;border-radius:14px;border:1px solid #cbd5e1;overflow:hidden;">
    <div style="background:#0f172a;color:#ffffff;padding:22px 24px;text-align:center;">
      <div style="font-size:11px;font-weight:700;letter-spacing:1px;color:#38bdf8;text-transform:uppercase;">
        CỘNG HÒA XÃ HỘI CHỦ NGHĨA VIỆT NAM · SAFESOLO TOC
      </div>
      <h1 style="margin:6px 0 0;font-size:19px;font-weight:800;">THÔNG BÁO BAN HÀNH VĂN BẢN ĐIỆN TỬ KÝ SỐ</h1>
    </div>
    <div style="padding:24px;font-size:13.5px;line-height:1.65;color:#1e293b;">
      <p style="margin-top:0;">Kính gửi <strong>${document.recipientName || 'Quý công dân / Hiệp sĩ'}</strong>,</p>
      <p>Trung tâm Điều phối Khẩn cấp SafeSolo TOC vừa ký số điện tử và lưu kho bất biến văn bản nghiệp vụ liên quan đến hồ sơ của bạn:</p>
      <div style="background:#f8fafc;border:1px solid #cbd5e1;border-left:4px solid #059669;border-radius:10px;padding:15px;margin:16px 0;font-size:13px;">
        • <strong>Số hiệu văn bản:</strong> <code style="font-weight:800;color:#0284c7;">${document.docNumber}</code><br>
        • <strong>Trích yếu:</strong> ${document.title}<br>
        • <strong>Căn cứ pháp lý:</strong> ${document.legalBasis || 'Nghị định 30/2020/NĐ-CP & Luật KCB 2023'}<br>
        • <strong>Người ký duyệt:</strong> ${document.signedBy?.name || 'Ban Chỉ Huy TOC'} (${document.signedBy?.badgeNumber || 'TOC'})<br>
        • <strong>Dấu vân tay SHA-256:</strong> <code>${hashShort}...</code>
      </div>
      <a href="${verifyUrl}" style="display:block;text-align:center;background:#059669;color:#ffffff;text-decoration:none;font-weight:800;padding:13px 18px;border-radius:10px;font-size:13.5px;">
        🔐 TRA CỨU &amp; XÁC THỰC CHỮ KÝ SỐ CÔNG KHAI (KHÔNG CẦN ĐĂNG NHẬP)
      </a>
    </div>
    <div style="background:#f8fafc;padding:12px;text-align:center;font-size:11px;color:#64748b;border-top:1px solid #e2e8f0;">
      © 2026 SafeSolo TOC · Chuỗi băm niêm phong chống sửa đổi SHA-256
    </div>
  </div>
</body>
</html>`;

    return this.sendMail({
      to,
      subject,
      html,
      text: `[SAFESOLO TOC] Đã ban hành văn bản ký số ${document.docNumber} (${document.title}). Xác thực công khai tại: ${verifyUrl}`,
      meta: {
        templateType: 'OFFICIAL_DOCUMENT',
        recipientRole: document.docType === 'QUYET_DINH_PHE_DUYET_KYC' || document.docType === 'GIAY_CHUNG_NHAN_NGHIA_HIEP' ? 'HERO' : 'USER',
        docNumber: document.docNumber,
        dedupKey: `gmail:doc:${document.docNumber}:${to}`,
        dedupWindowMs: 60000,
      },
    });
  }

  /**
   * Nhóm 40 — Luồng Gmail Mới 3: Cảnh báo An toàn Chủ động (Zero-Jargon) cho Gia đình (Dead-Man / Suy giảm sức khỏe 7 ngày)
   */
  async sendProactiveWelfareAlertEmail({
    to,
    userName = 'Người thân của bạn',
    userPhone = '',
    reasonSummary = 'Chưa thấy điểm danh bình an đúng khung giờ quen thuộc.',
    friendlyAdvice = 'Bạn hãy gọi điện hoặc nhắn tin hỏi thăm nhẹ nhàng xem người thân có đang nghỉ ngơi hay cần hỗ trợ gì không nhé.',
    severity = 'WATCH',
  }) {
    const recipients = (Array.isArray(to) ? to : [to]).filter((e) => String(e || '').includes('@'));
    if (!recipients.length) return { success: false, skipped: true };

    const isUrgent = severity === 'ATTENTION' || severity === 'OVERDUE';
    const accent = isUrgent ? '#d97706' : '#0284c7';
    const subject = isUrgent
      ? `💛 [SafeSolo Chăm Sóc] Nhờ bạn hỏi thăm sức khỏe của ${userName}`
      : `💙 [SafeSolo Nhắc Nhẹ] Cập nhật nhịp sinh hoạt của ${userName}`;

    const html = `<!DOCTYPE html>
<html lang="vi">
<head><meta charset="UTF-8"><title>${subject}</title></head>
<body style="margin:0;padding:20px;background:#f8fafc;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Arial,sans-serif;color:#0f172a;">
  <div style="max-width:560px;margin:0 auto;background:#ffffff;border-radius:16px;border:1px solid #e2e8f0;overflow:hidden;">
    <div style="background:${accent};color:#ffffff;padding:22px 24px;text-align:center;">
      <h1 style="margin:0;font-size:19px;font-weight:800;">💛 LỜI NHẮN QUAN TÂM TỪ SAFESOLO</h1>
      <p style="margin:5px 0 0;font-size:13px;opacity:0.92;">Hỗ trợ chăm sóc sớm người sống một mình</p>
    </div>
    <div style="padding:24px;font-size:14px;line-height:1.65;color:#334155;">
      <p style="margin-top:0;">Chào gia đình,</p>
      <p>Hệ thống SafeSolo nhận thấy <strong>${userName}</strong> đang có dấu hiệu cần được hỏi thăm sớm:</p>
      <div style="background:#fffbeb;border-left:4px solid ${accent};border-radius:10px;padding:14px;margin:14px 0;color:#78350f;font-size:13.5px;">
        ${reasonSummary}
      </div>
      <p>${friendlyAdvice}</p>
      ${userPhone ? `<a href="tel:${userPhone}" style="display:block;text-align:center;background:#059669;color:#ffffff;text-decoration:none;font-weight:700;padding:12px 16px;border-radius:10px;margin-top:14px;">📞 Gọi hỏi thăm ${userName} (${userPhone})</a>` : ''}
    </div>
    <div style="background:#f8fafc;padding:12px;text-align:center;font-size:11px;color:#94a3b8;border-top:1px solid #f1f5f9;">
      SafeSolo Care · Thông báo chăm sóc chủ động (không phải báo động SOS khẩn)
    </div>
  </div>
</body>
</html>`;

    return this.sendMail({
      to: recipients,
      subject,
      html,
      text: `[SafeSolo] Nhờ gia đình hỏi thăm ${userName}: ${reasonSummary} ${friendlyAdvice}`,
      meta: {
        templateType: 'WELFARE_PROACTIVE',
        recipientRole: 'GUARDIAN',
      },
    });
  }

  /**
   * Nhóm 40 — Luồng Gmail Mới 4: Báo cáo Ban Điều hành & Vi phạm SLA Ca trực TOC
   */
  async sendTocShiftDigestEmail({ to, executiveSummary, requestedBy = 'Tổng Chỉ Huy TOC' }) {
    const targetEmail = to || process.env.GMAIL_USER || 'admin@safesolo.vn';
    if (!executiveSummary) return { success: false, error: 'Missing executive summary' };
    const sla = executiveSummary.sla || {};
    const breaches = sla.breaches || [];
    const readiness = executiveSummary.readinessScore ?? 100;
    const subject = `📊 [SAFESOLO EXECUTIVE SLA] Điểm Sẵn Sàng ${readiness}/100 · ${breaches.length} Vi Phạm SLA (${new Date().toLocaleDateString('vi-VN')})`;

    const breachRowsHtml = breaches.length === 0
      ? '<p style="color:#059669;font-weight:700;">✅ Toàn hệ thống đang đạt 100% chuẩn SLA tác chiến 115 — Không có vi phạm mở.</p>'
      : `<table role="presentation" style="width:100%;border-collapse:collapse;font-size:12.5px;">
          <tr style="background:#f1f5f9;text-align:left;"><th style="padding:8px;">Nhóm</th><th style="padding:8px;">Chi tiết</th><th style="padding:8px;">Quá hạn</th></tr>
          ${breaches.slice(0, 12).map((b) => `<tr style="border-bottom:1px solid #e2e8f0;"><td style="padding:8px;font-weight:700;color:#dc2626;">${b.category}</td><td style="padding:8px;">${b.title}</td><td style="padding:8px;font-family:monospace;">${b.elapsedLabel}</td></tr>`).join('')}
        </table>`;

    const html = `<!DOCTYPE html>
<html lang="vi">
<head><meta charset="UTF-8"><title>${subject}</title></head>
<body style="margin:0;padding:20px;background:#f1f5f9;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Arial,sans-serif;color:#0f172a;">
  <div style="max-width:640px;margin:0 auto;background:#ffffff;border-radius:14px;border:1px solid #cbd5e1;overflow:hidden;">
    <div style="background:#0f172a;color:#ffffff;padding:22px 24px;">
      <div style="font-size:11px;font-weight:700;letter-spacing:1px;color:#38bdf8;text-transform:uppercase;">SAFESOLO ENTERPRISE TOC · EXECUTIVE SLA DIGEST</div>
      <h1 style="margin:6px 0 0;font-size:20px;font-weight:900;">BÁO CÁO ĐIỀU HÀNH CA TRỰC &amp; GIÁM SÁT SLA 115</h1>
      <p style="margin:4px 0 0;font-size:12px;color:#94a3b8;">Người xuất: ${requestedBy} · Chính sách AI v${executiveSummary.policyVersion ?? 1} · ${new Date().toLocaleString('vi-VN', { timeZone: 'Asia/Ho_Chi_Minh' })}</p>
    </div>
    <div style="padding:22px 24px;">
      <table role="presentation" style="width:100%;border-collapse:collapse;margin-bottom:16px;text-align:center;">
        <tr>
          <td style="padding:12px;background:#f0fdf4;border:1px solid #bbf7d0;border-radius:8px;">
            <div style="font-size:11px;color:#15803d;font-weight:700;">SẴN SÀNG TOC</div>
            <div style="font-size:24px;font-weight:900;color:#059669;">${readiness}/100</div>
          </td>
          <td style="width:10px;"></td>
          <td style="padding:12px;background:#eff6ff;border:1px solid #bfdbfe;border-radius:8px;">
            <div style="font-size:11px;color:#1d4ed8;font-weight:700;">TUÂN THỦ SLA</div>
            <div style="font-size:24px;font-weight:900;color:#2563eb;">${sla.overallSlaScore ?? 100}%</div>
          </td>
          <td style="width:10px;"></td>
          <td style="padding:12px;background:#fef2f2;border:1px solid #fecaca;border-radius:8px;">
            <div style="font-size:11px;color:#b91c1c;font-weight:700;">VI PHẠM SLA</div>
            <div style="font-size:24px;font-weight:900;color:#dc2626;">${breaches.length}</div>
          </td>
        </tr>
      </table>
      <div style="font-size:13px;font-weight:800;margin-bottom:8px;">Danh sách Cảnh báo SLA cần xử lý:</div>
      ${breachRowsHtml}
      <div style="margin-top:16px;font-size:12px;color:#475569;">
        • SOS đang mở: <strong>${executiveSummary.fleetAndUsers?.activeSosCount ?? 0}</strong> · Hiệp sĩ KYC: <strong>${executiveSummary.fleetAndUsers?.verifiedHeroes ?? 0}</strong> · Kho văn bản ký số: <strong>${executiveSummary.documentVault?.totalSigned ?? 0}</strong> (SHA-256: ${executiveSummary.documentVault?.chainValid ? 'Toàn vẹn' : 'Cảnh báo'})
      </div>
    </div>
  </div>
</body>
</html>`;

    return this.sendMail({
      to: targetEmail,
      subject,
      html,
      text: `[SAFESOLO SLA DIGEST] Readiness=${readiness}/100 | SLA=${sla.overallSlaScore ?? 100}% | Breaches=${breaches.length} | ActiveSOS=${executiveSummary.fleetAndUsers?.activeSosCount ?? 0}`,
      meta: {
        templateType: 'SLA_DIGEST',
        recipientRole: 'TOC_ADMIN',
      },
    });
  }

  /**
   * Nhóm 49: Gửi mã OTP 6 chữ số về Gmail chính chủ để khôi phục khi quên mật khẩu Máy tính Ẩn / Két sắt.
   */
  async sendStealthPinRecoveryOtpEmail(toEmail, { fullName = 'Bạn', otpCode, expiresMinutes = 10 }) {
    const safeName = String(fullName || 'Bạn').replace(/[<>&"]/g, '');
    const safeOtp = String(otpCode || '').trim();
    const subject = `🔐 Mã OTP khôi phục Máy tính Ẩn SafeSolo: ${safeOtp}`;
    const html = `<!DOCTYPE html>
<html lang="vi">
<head><meta charset="utf-8" /></head>
<body style="margin:0;padding:24px;background:#f8fafc;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,sans-serif;color:#0f172a;">
  <div style="max-width:520px;margin:0 auto;background:#ffffff;border-radius:16px;overflow:hidden;border:1px solid #e2e8f0;box-shadow:0 10px 25px rgba(15,23,42,0.06);">
    <div style="background:linear-gradient(135deg,#059669,#0f766e);color:#ffffff;padding:22px 24px;">
      <div style="font-size:11px;font-weight:700;letter-spacing:1.2px;text-transform:uppercase;opacity:0.85;">SAFESOLO SECURITY · KHÔI PHỤC MÃ PIN</div>
      <h1 style="margin:6px 0 0;font-size:20px;font-weight:800;">Mã xác thực mở khóa Máy tính Ẩn</h1>
    </div>
    <div style="padding:24px;">
      <p style="margin:0 0 12px;font-size:14.5px;line-height:1.55;">Xin chào <strong>${safeName}</strong>,</p>
      <p style="margin:0 0 18px;font-size:14px;line-height:1.55;color:#334155;">
        Chúng tôi nhận được yêu cầu <strong>khôi phục &amp; đặt lại mã PIN Máy tính Ẩn / Két sắt SafeSolo</strong> cho tài khoản của bạn. Hãy nhập mã OTP 6 chữ số dưới đây trong ứng dụng:
      </p>
      <div style="text-align:center;margin:20px 0;">
        <div style="display:inline-block;padding:14px 28px;background:#ecfdf5;border:2px dashed #10b981;border-radius:14px;font-size:32px;font-weight:900;letter-spacing:8px;color:#047857;">
          ${safeOtp}
        </div>
      </div>
      <p style="margin:14px 0 0;font-size:12.5px;color:#64748b;line-height:1.5;">
        • Mã có hiệu lực trong <strong>${expiresMinutes} phút</strong> và chỉ sử dụng 1 lần.<br/>
        • <strong>Tuyệt đối không chia sẻ</strong> mã này cho bất kỳ ai.<br/>
        • Nếu không phải bạn yêu cầu, hãy bỏ qua thư này — mã PIN Máy tính Ẩn của bạn vẫn được giữ nguyên an toàn.
      </p>
    </div>
  </div>
</body>
</html>`;

    return this.sendMail({
      to: toEmail,
      subject,
      html,
      text: `SafeSolo: Ma OTP khoi phuc mat khau May tinh An cua ban la ${safeOtp} (hieu luc ${expiresMinutes} phut). Khong chia se ma nay cho bat ky ai.`,
      meta: {
        templateType: 'STEALTH_PIN_RECOVERY_OTP',
        recipientRole: 'USER',
        dedupWindowMs: 5000,
      },
    });
  }
}

module.exports = new EmailService();
