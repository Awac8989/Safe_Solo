const crypto = require('crypto');
const express = require('express');
const communicationHubService = require('../services/communicationHubService');
const emergencyService = require('../services/emergencyService');
const { getPublicWebBaseUrl } = require('../services/guardianResolverService');

const router = express.Router();
router.use(express.urlencoded({ extended: false }));

// Nhóm 63 (P1-A4): Single-use replay guard cho Email ACK token (tránh xử lý lặp)
const consumedAckTokens = new Map();

function escapeHtml(value) {
  return String(value ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

function sanitizeHttpUrl(url) {
  const clean = String(url || '').trim();
  return /^https?:\/\//i.test(clean) ? escapeHtml(clean) : '';
}

function sanitizeHexColor(color, fallback = '#059669') {
  const clean = String(color || '').trim();
  return /^#[0-9a-fA-F]{3,8}$/.test(clean) ? clean : fallback;
}

function tokenFingerprint(token) {
  return crypto.createHash('sha256').update(String(token || '')).digest('hex');
}

function pruneConsumedAckTokens() {
  const now = Date.now();
  for (const [k, exp] of consumedAckTokens.entries()) {
    if (exp <= now) consumedAckTokens.delete(k);
  }
  if (consumedAckTokens.size > 5000) {
    consumedAckTokens.clear();
  }
}

function renderAckHtmlPage({
  ok,
  title,
  subtitle,
  detail,
  trackUrl = '',
  badgeColor = '#059669',
  confirmToken = '',
  confirmLabel = '',
}) {
  const safeTitle = escapeHtml(title);
  const safeSubtitle = escapeHtml(subtitle);
  const safeDetail = escapeHtml(detail);
  const safeTrackUrl = sanitizeHttpUrl(trackUrl);
  const safeBadge = sanitizeHexColor(badgeColor);
  const safeConfirmToken = escapeHtml(confirmToken);
  const safeConfirmLabel = escapeHtml(confirmLabel || 'Xác nhận phản hồi ngay');

  return `<!DOCTYPE html>
<html lang="vi">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>${safeTitle} - SafeSolo TOC</title>
</head>
<body style="margin:0;padding:24px;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Arial,sans-serif;background:#f8fafc;color:#0f172a;">
  <div style="max-width:520px;margin:32px auto;background:#ffffff;border-radius:16px;border:1px solid #e2e8f0;box-shadow:0 10px 25px rgba(15,23,42,0.08);overflow:hidden;">
    <div style="background:${safeBadge};color:#ffffff;padding:24px;text-align:center;">
      <div style="font-size:12px;font-weight:700;letter-spacing:1px;text-transform:uppercase;opacity:0.9;">SAFESOLO EMERGENCY TOC · XÁC NHẬN AN TOÀN</div>
      <h1 style="margin:8px 0 0;font-size:21px;font-weight:800;">${safeTitle}</h1>
    </div>
    <div style="padding:26px;">
      <p style="margin:0 0 12px;font-size:15px;font-weight:700;color:#0f172a;">${safeSubtitle}</p>
      <p style="margin:0 0 20px;font-size:13.5px;line-height:1.6;color:#475569;">${safeDetail}</p>
      ${
        safeConfirmToken
          ? `<form method="POST" action="/api/public/comms/email-ack" style="margin:0 0 14px;">
        <input type="hidden" name="token" value="${safeConfirmToken}" />
        <button type="submit" style="width:100%;cursor:pointer;border:none;background:${safeBadge};color:#ffffff;font-weight:800;font-size:14.5px;padding:14px 18px;border-radius:10px;">${safeConfirmLabel}</button>
      </form>`
          : ''
      }
      ${
        safeTrackUrl
          ? `<a href="${safeTrackUrl}" style="display:block;text-align:center;background:#0284c7;color:#ffffff;text-decoration:none;font-weight:700;font-size:14px;padding:13px 18px;border-radius:10px;">🛰️ Mở Bản đồ Theo dõi Trực tiếp (/track)</a>`
          : ''
      }
      <p style="margin:18px 0 0;font-size:11.5px;color:#94a3b8;text-align:center;">
        SafeSolo Audit · ${escapeHtml(new Date().toLocaleString('vi-VN', { timeZone: 'Asia/Ho_Chi_Minh' }))} · ${ok ? 'Xác thực HMAC-SHA256 hợp lệ' : 'Liên kết không hợp lệ'}
      </p>
    </div>
  </div>
</body>
</html>`;
}

/**
 * GET /api/public/comms/email-ack?token=...
 * Nhóm 63 (P1-A4): Chống Microsoft SafeLinks / Gmail Link Prefetch kích hoạt nhầm ACK/115!
 * GET chỉ xác thực chữ ký HMAC và hiển thị trang xác nhận có form POST 1 chạm — TUYỆT ĐỐI KHÔNG mutate trạng thái sự cố.
 */
router.get('/email-ack', async (req, res) => {
  const token = String(req.query.token || '').trim();
  const verified = communicationHubService.verifyEmailAckToken(token);

  if (!verified.valid) {
    if (req.query.format === 'json') {
      return res.status(400).json({ success: false, error: verified.reason });
    }
    return res.status(400).send(
      renderAckHtmlPage({
        ok: false,
        title: 'Liên kết xác nhận không hợp lệ hoặc đã hết hạn',
        subtitle: 'Không thể xác thực chữ ký điện tử của liên kết này.',
        detail:
          'Vì lý do an toàn chống giả mạo, mỗi nút xác nhận trong Email SOS chỉ có hiệu lực 24 giờ và được bảo vệ bằng chữ ký HMAC-SHA256. Vui lòng mở ứng dụng SafeSolo hoặc liên hệ trực tiếp tổng đài 115.',
        badgeColor: '#dc2626',
      }),
    );
  }

  const { incidentId, shareToken, guardianName, ackStatus } = verified;
  const trackUrl = shareToken ? `${getPublicWebBaseUrl()}/track/${shareToken}` : '';
  const isNeed115 = ackStatus === 'ACK_NEED_115';

  if (req.query.format === 'json') {
    return res.json({
      success: true,
      confirmationRequired: true,
      data: { incidentId, ackStatus, guardianName, trackUrl },
    });
  }

  return res.status(200).send(
    renderAckHtmlPage({
      ok: true,
      title: isNeed115
        ? 'Xác Nhận Yêu Cầu Điều Phối 115 Khẩn Cấp'
        : 'Xác Nhận Đã Nắm Thông Tin Sự Cố SOS',
      subtitle: `Xin chào ${guardianName}. Vui lòng bấm nút bên dưới để gửi xác nhận thật về Trung tâm TOC.`,
      detail: isNeed115
        ? 'Bước xác nhận 1 chạm này bảo vệ bạn khỏi các trình quét liên kết email tự động (SafeLinks). Sau khi bấm nút, TOC 115 sẽ ưu tiên điều phối khẩn cấp ngay lập tức.'
        : 'Bước xác nhận 1 chạm này bảo vệ bạn khỏi các trình quét liên kết email tự động (SafeLinks). Sau khi bấm nút, hệ thống sẽ dừng chuông nhắc lặp lại và báo cho TOC rằng người thân đang xử lý.',
      trackUrl,
      badgeColor: isNeed115 ? '#dc2626' : '#059669',
      confirmToken: token,
      confirmLabel: isNeed115
        ? '🚑 Xác nhận: KHÔNG liên lạc được — Gọi 115 ngay!'
        : '✅ Xác nhận: Tôi đã nắm thông tin & đang tới!',
    }),
  );
});

/**
 * POST /api/public/comms/email-ack
 * Thực thi đột biến trạng thái ACK dùng 1 lần sau khi người dùng chủ động bấm xác nhận trên form.
 */
router.post('/email-ack', async (req, res) => {
  const token = String(req.body?.token || req.query?.token || '').trim();
  const verified = communicationHubService.verifyEmailAckToken(token);
  const wantsJson =
    req.query?.format === 'json' ||
    String(req.headers.accept || '').toLowerCase().includes('application/json');

  if (!verified.valid) {
    if (wantsJson) {
      return res.status(400).json({ success: false, error: verified.reason });
    }
    return res.status(400).send(
      renderAckHtmlPage({
        ok: false,
        title: 'Liên kết xác nhận không hợp lệ hoặc đã hết hạn',
        subtitle: 'Không thể xác thực chữ ký điện tử của liên kết này.',
        detail: 'Mỗi nút xác nhận chỉ có hiệu lực 24 giờ và được bảo vệ bằng chữ ký HMAC-SHA256.',
        badgeColor: '#dc2626',
      }),
    );
  }

  const { incidentId, shareToken, logId, guardianName, ackStatus } = verified;
  const trackUrl = shareToken ? `${getPublicWebBaseUrl()}/track/${shareToken}` : '';
  const isNeed115 = ackStatus === 'ACK_NEED_115';

  pruneConsumedAckTokens();
  const fp = tokenFingerprint(token);
  if (consumedAckTokens.has(fp)) {
    if (wantsJson) {
      return res.json({
        success: true,
        alreadyProcessed: true,
        data: { incidentId, ackStatus, guardianName, trackUrl },
      });
    }
    return res.status(200).send(
      renderAckHtmlPage({
        ok: true,
        title: 'Phản hồi đã được ghi nhận trước đó',
        subtitle: `Xin cảm ơn ${guardianName}. Trung tâm SafeSolo TOC đã lưu xác nhận của bạn.`,
        detail: 'Bạn không cần thao tác lại. Có thể mở bản đồ theo dõi trực tiếp bên dưới để cập nhật tiến độ cứu hộ.',
        trackUrl,
        badgeColor: isNeed115 ? '#dc2626' : '#059669',
      }),
    );
  }
  consumedAckTokens.set(fp, Date.now() + 24 * 3600 * 1000);

  const targetRef = incidentId || shareToken;

  try {
    if (targetRef && typeof emergencyService.recordGuardianAck === 'function') {
      await emergencyService.recordGuardianAck(targetRef, {
        ackStatus,
        guardianName,
        channel: 'GMAIL_1CLICK_ACK',
        note:
          ackStatus === 'ACK_NEED_115'
            ? 'Người thân xác nhận qua Gmail: KHÔNG liên lạc được — yêu cầu TOC hỗ trợ 115 khẩn cấp!'
            : 'Người thân xác nhận qua Gmail: Đã nắm thông tin và đang xử lý / tới hiện trường.',
      });
    }
  } catch (err) {
    console.warn('[publicCommsRoutes] recordGuardianAck warning:', err.message);
  }

  await communicationHubService.markLogAcknowledged({
    logId,
    incidentId,
    ackAction: ackStatus,
    acknowledgedBy: guardianName,
  });

  await communicationHubService.recordCommunicationLog({
    channel: 'GMAIL',
    direction: 'INBOUND_ACTION',
    templateType: 'SOS_GUARDIAN',
    recipientRole: 'GUARDIAN',
    recipientTarget: guardianName,
    recipientMasked: guardianName,
    incidentId,
    subjectOrPreview:
      ackStatus === 'ACK_NEED_115'
        ? `Người thân (${guardianName}) yêu cầu 115 khẩn qua nút Gmail`
        : `Người thân (${guardianName}) xác nhận ĐÃ NẮM THÔNG TIN qua nút Gmail`,
    status: 'ACKNOWLEDGED',
    ackAction: ackStatus,
    acknowledgedBy: guardianName,
    acknowledgedAt: new Date(),
  });

  try {
    const { emitTocEvent } = require('../sockets/tocSocket');
    emitTocEvent('GUARDIAN_EMAIL_ACK', {
      incidentId,
      guardianName,
      ackStatus,
      message:
        ackStatus === 'ACK_NEED_115'
          ? `🚨 Người thân ${guardianName} báo qua Gmail: KHÔNG gọi được nạn nhân — cần 115 gấp!`
          : `✅ Người thân ${guardianName} đã xác nhận nắm thông tin sự cố qua Gmail.`,
    });
  } catch (_) {}

  if (wantsJson) {
    return res.json({
      success: true,
      alreadyProcessed: false,
      data: { incidentId, ackStatus, guardianName, trackUrl },
    });
  }

  return res.status(200).send(
    renderAckHtmlPage({
      ok: true,
      title: isNeed115
        ? 'Đã Báo Trung Tâm TOC Ưu Tiên Cấp Cứu 115!'
        : 'Đã Ghi Nhận Bạn Đang Xử Lý Sự Cố!',
      subtitle: `Xin cảm ơn ${guardianName}. Phản hồi của bạn đã đồng bộ tức thì tới Trung tâm Điều phối SafeSolo.`,
      detail: isNeed115
        ? 'Cán bộ trực ca 115 TOC đã nhận tín hiệu ưu tiên khẩn cấp của bạn và đang điều phối Hiệp sĩ gần nhất cùng xe cấp cứu 115 tới tọa độ nạn nhân.'
        : 'Hệ thống đã dừng chuông nhắc leo thang lặp lại và cập nhật trạng thái "Người thân đang tới" cho điều phối viên 115.',
      trackUrl,
      badgeColor: isNeed115 ? '#dc2626' : '#059669',
    }),
  );
});

router._renderAckHtmlPage = renderAckHtmlPage;
router._escapeHtml = escapeHtml;
router._resetConsumedAckTokensForTests = () => consumedAckTokens.clear();

module.exports = router;
