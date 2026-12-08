const express = require('express');
const router = express.Router();
const chatController = require('../controllers/chatController');
const auth = require('../middleware/auth');
const { validate, chatSchemas } = require('../middleware/validation');

// All chat routes require authentication
router.use(auth);

// Static routes MUST be registered before /:roomId dynamic routes
router.get('/inbox', chatController.getInbox);
router.get('/contacts', chatController.getContacts);
router.post('/direct-room', chatController.getOrCreateDirectRoom);
router.get('/family-hub', chatController.getFamilyHub);
router.post('/family-room', chatController.getOrCreateFamilyRoom);
router.post('/family-card/:messageId/respond', chatController.respondToFamilyCard);

// Nhóm 50: Static routes for Cross-App Video Link Preview & 24h Active Notes
router.post('/link-preview', chatController.previewLink);
router.get('/notes', chatController.getActiveNotes);
router.post('/notes', chatController.upsertActiveNote);
router.delete('/notes', chatController.deleteActiveNote);

// Dynamic /:roomId routes
router.post('/:roomId/upload-image', chatController.uploadImage);
router.post('/:roomId/upload-voice', chatController.uploadVoice);
router.post('/:roomId/upload-video', chatController.uploadVideo);

router.get('/:roomId/streak', chatController.getRoomStreak);
router.post('/:roomId/streak/restore', chatController.restoreRoomStreak);

router.get('/:roomId/history-summary', chatController.getRoomHistorySummary);
router.get('/:roomId/media-vault', chatController.getRoomMediaVault);
router.get('/:roomId/search', chatController.searchRoomMessages);
router.patch('/:roomId/theme', chatController.updateRoomTheme);

router.post('/:roomId/messages/:messageId/react', chatController.toggleMessageReaction);
router.post('/:roomId/messages/:messageId/pin', chatController.togglePinMessage);
router.patch('/:roomId/messages/:messageId', chatController.editMessage);
router.delete('/:roomId/messages/:messageId', chatController.deleteMessage);

router.post('/:roomId/messages', validate(chatSchemas.sendMessage), chatController.sendMessage);
router.post('/:roomId/read', chatController.markRoomRead);
router.get('/:roomId/messages', chatController.getMessages);

module.exports = router;
