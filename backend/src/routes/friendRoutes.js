const express = require('express');
const router = express.Router();
const auth = require('../middleware/auth');
const friendController = require('../controllers/friendController');

router.use(auth);

router.get('/me-card', friendController.getMeCard);
router.get('/lookup', friendController.lookup);
router.get('/', friendController.list);
router.post('/request', friendController.sendRequest);
router.post('/respond', friendController.respond);
router.patch('/:connectionId', friendController.updateConnection);
router.delete('/:connectionId', friendController.removeConnection);

module.exports = router;
