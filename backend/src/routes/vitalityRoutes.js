const express = require('express');
const router = express.Router();
const auth = require('../middleware/auth');
const vitalityController = require('../controllers/vitalityController');

router.use(auth);

router.get('/dashboard', vitalityController.getDashboard);
router.put('/hydration', vitalityController.updateHydration);
router.put('/sleep-log', vitalityController.logSleep);
router.get('/workouts', vitalityController.listWorkouts);
router.post('/workouts', vitalityController.recordWorkout);
router.get('/leaderboard', vitalityController.getLeaderboard);
router.get('/challenges', vitalityController.listChallenges);
router.post('/challenges', vitalityController.createChallenge);
router.post('/challenges/:challengeId/join', vitalityController.joinChallenge);
router.post('/challenges/:challengeId/cheer', vitalityController.cheerParticipant);

module.exports = router;
