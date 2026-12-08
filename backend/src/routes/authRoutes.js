const express = require('express');
const authController = require('../controllers/authController');
const { validate, userSchemas } = require('../middleware/validation');
const auth = require('../middleware/auth');

const router = express.Router();

// Public routes
router.post('/register', validate(userSchemas.register), authController.register);
router.post('/login', validate(userSchemas.login), authController.login);
router.post('/refresh', authController.refreshToken);
router.post('/login-password', validate(userSchemas.loginPassword), authController.loginPassword);
router.post('/forgot-password', validate(userSchemas.forgotPassword), authController.forgotPassword);
router.post('/reset-password', validate(userSchemas.resetPassword), authController.resetPassword);
router.post('/verify-otp', validate(userSchemas.verifyOtp), authController.verifyOTP);
router.post('/trusted-login', validate(userSchemas.trustedLogin), authController.trustedLogin);
router.post('/google-mock', validate(userSchemas.googleMock), authController.googleMock);
router.post('/google', authController.googleAuth);
router.get('/google-config', authController.googleConfig);
router.post('/gmail/send-otp', validate(userSchemas.gmailSendOtp), authController.gmailSendOtp);
router.get('/gmail-magic', authController.gmailMagicRedirect);
router.post('/gmail-magic-verify', validate(userSchemas.gmailMagicVerify), authController.gmailMagicVerify);
router.post('/telegram/send-otp', validate(userSchemas.telegramSendOtp), authController.telegramSendOtp);
router.post('/telegram/verify-otp', validate(userSchemas.telegramVerifyOtp), authController.telegramVerifyOtp);
router.post('/telegram/webhook', authController.telegramWebhook);
// Nhóm 42: Telegram Super-Bot 3.0 — QR 2 Chiều & Đăng nhập 1-chạm
router.post('/telegram/qr-session', authController.createTelegramQrSession);
router.get('/telegram/qr-session/:sessionId', authController.pollTelegramQrSession);
router.post('/telegram/qr-scan-claim', authController.claimTelegramBotQr);

// Protected routes
router.use(auth); // All routes below require authentication
router.get('/sessions', authController.getSessions);
router.post('/sessions/revoke-others', authController.revokeOtherSessions);
router.post('/logout', authController.logout);
router.get('/profile', authController.getProfile);
router.put('/profile', validate(userSchemas.updateProfile), authController.updateProfile);
router.patch('/settings', validate(userSchemas.settings), authController.updateSettings);
router.get('/bootstrap', authController.bootstrap);
router.delete('/profile', authController.deactivateAccount);
// Nhóm 42: Quản lý kết nối & 8 công tắc Thông báo Telegram cho người dùng đang đăng nhập
router.get('/telegram/status', authController.getTelegramStatus);
router.patch('/telegram/notification-prefs', authController.updateTelegramNotificationPrefs);
router.post('/telegram/test-notification', authController.sendTelegramTestNotification);
router.post('/telegram/unlink', authController.unlinkTelegramAccount);

module.exports = router;
