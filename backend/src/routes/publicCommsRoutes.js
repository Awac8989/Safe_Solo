const express = require('express');
const communicationHubService = require('../services/communicationHubService');
const emergencyService = require('../services/emergencyService');
const { getPublicWebBaseUrl } = require('../services/guardianResolverService');

const router = express.Router();

function renderAckHtmlPage({ ok, title, subtitle, detail, trackUrl = '', badgeColor = '#059669' }) {
  return `<!DOCTYPE html>
<html lang="vi">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>${title} - SafeSolo TOC</title>
</head>
<body style="margin:0;padding:24px;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Arial,sans-serif;background:#f8fafc;color:#0f172a;">
  <div style="max-width:520px;margin:32px auto;background:#ffffff;border-radius:16px;border:1px solid #e2e8f0;box-shadow:0 10px 25px rgba(15,23,42,0.08);overflow:hidden;">
    <div style="background:${badgeColor};color:#ffffff;padding:24px;text-align:center;">
      <div style="font-size:12px;font-weight:700;letter-spacing:1px;text-transform:uppercase;opacity:0.9;">SAFESOLO EMERGENCY TOC · XÁC NHẬN 1-CHẠM</div>
      <h1 style="margin:8px 0 0;font-size:21px;font-weight:800;">${title}</h1>
    </div>
    <div style="padding:26px;">
      <p style="margin:0 0 12px;font-size:15px;font-weight:700;color:#0f172a;">${subtitle}</p>
      <p style="margin:0 0 20px;font-size:13.5px;line-height:1.6;color:#475569;">${detail}</p>
      ${
        trackUrl
          ? `<a href="${trackUrl}" style="display:block;text-align:center;background:#0284c7;color:#ffffff;text-decoration:none;font-weight:700;font-size:14px;padding:13px 18px;border-radius:10px;">🛰️ Mở Bản đồ Theo dõi Trực tiếp (/track)</a>`
          : ''
      }
      <p style="margin:18px 0 0;font-size:11.5px;color:#94a3b8;text-align:center;">
        Phản hồi đã được ghi nhận vào Sổ Kiểm toán Truyền tin SafeSolo lúc ${new Date().toLocaleString('vi-VN', { timeZone: 'Asia/Ho_Chi_Minh' })} · ${ok ? 'Xác thực HMAC-SHA256 hợp lệ' : 'Liên kết không hợp lệ'}
      </p>
    </div>
  </div>
</body>
</html>`;
}

/**
 * GET /api/public/comms/email-ack?token=...
 * Nút xác nhận 1-chạm ký HMAC-SHA256 nhúng trực tiếp trong Email cảnh báo SOS gửi Người bảo hộ.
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

  const { incidentId, shareToken, logId, guardianName, ackStatus } = verified;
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

  const trackUrl = shareToken ? `${getPublicWebBaseUrl()}/track/${shareToken}` : '';

  if (req.query.format === 'json') {
    return res.json({
      success: true,
      data: { incidentId, ackStatus, guardianName, trackUrl },
    });
  }

  const isNeed115 = ackStatus === 'ACK_NEED_115';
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

module.exports = router;
