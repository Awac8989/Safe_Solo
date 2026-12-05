const express = require('express');
const router = express.Router();
const chatController = require('../controllers/chatController');
const auth = require('../middleware/auth');
const { validate, chatSchemas } = require('../middleware/validation');

// All chat routes require authentication
router.use(auth);

// Static routes MUST be registered before /:roomId dynamic routes
// @route   GET /api/chat/inbox
// @desc    Get inbox rooms with peer info & last message preview
// @access  Private
router.get('/inbox', chatController.getInbox);

// @route   GET /api/chat/contacts
// @desc    Get SafeSolo registered contacts & online presence for 1-1 chat / call
// @access  Private
router.get('/contacts', chatController.getContacts);

// @route   POST /api/chat/direct-room
// @desc    Get or create 1-1 DIRECT room with another user
// @access  Private
router.post('/direct-room', chatController.getOrCreateDirectRoom);

// @route   GET /api/chat/family-hub
// @desc    Get Family Messenger Hub (synced family group room + live member presence + welfare alerts)
// @access  Private
router.get('/family-hub', chatController.getFamilyHub);

// @route   POST /api/chat/family-room
// @desc    Get or create synced family group room
// @access  Private
router.post('/family-room', chatController.getOrCreateFamilyRoom);

// @route   POST /api/chat/family-card/:messageId/respond
// @desc    Respond 1-tap to an interactive family SAFETY_CARD inside chat
// @access  Private
router.post('/family-card/:messageId/respond', chatController.respondToFamilyCard);

// @route   POST /api/chat/:roomId/upload-image
// @desc    Upload image message to chat room
// @access  Private
router.post('/:roomId/upload-image', chatController.uploadImage);

// @route   POST /api/chat/:roomId/upload-voice
// @desc    Upload voice message to chat room
// @access  Private
router.post('/:roomId/upload-voice', chatController.uploadVoice);

// @route   POST /api/chat/:roomId/messages
// @desc    Send a message to chat room
// @access  Private
router.post('/:roomId/messages', validate(chatSchemas.sendMessage), chatController.sendMessage);

// @route   POST /api/chat/:roomId/read
// @desc    Mark a chat room as read for the current user
// @access  Private
router.post('/:roomId/read', chatController.markRoomRead);

// @route   GET /api/chat/:roomId/messages
// @desc    Get messages from chat room
// @access  Private
router.get('/:roomId/messages', chatController.getMessages);

module.exports = router;
