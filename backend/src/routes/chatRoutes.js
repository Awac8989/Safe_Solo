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

// @route   POST /api/chat/family-room
// @desc    Get or create family room
// @access  Private
router.post('/family-room', chatController.getOrCreateFamilyRoom);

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
