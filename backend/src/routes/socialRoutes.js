const express = require('express');
const router = express.Router();
const auth = require('../middleware/auth');
const socialController = require('../controllers/socialController');

router.use(auth);

router.get('/feed', socialController.listFeed);
router.post('/posts', socialController.createPost);
router.post('/upload-media', socialController.uploadMedia);
router.post('/link-preview', socialController.linkPreview);
router.post('/posts/:postId/react', socialController.toggleReaction);
router.post('/posts/:postId/comments', socialController.addComment);
router.post('/posts/:postId/bookmark', socialController.toggleBookmark);
router.post('/posts/:postId/report', socialController.reportPost);
router.post('/posts/:postId/poll-vote', socialController.votePoll);
router.post('/posts/:postId/rsvp', socialController.toggleEventRsvp);
router.post('/posts/:postId/repost', socialController.repostPost);
router.delete('/posts/:postId', socialController.deletePost);

module.exports = router;
