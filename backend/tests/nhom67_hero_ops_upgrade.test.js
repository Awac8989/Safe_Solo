/**
 * Nhóm 67 — Nâng cấp Toàn diện Chức năng Hiệp sĩ (Hero Ops 4.0 · Backend Tests)
 * Covers:
 *  1. radarService.normalizeHeroEquipment & recommendGearForIncident (mobile <-> backend gear sync, zero PII).
 *  2. trustService.computeHeroReliabilityTier (5 tiers) & calculateAndUpdateTrustScore (NaN-safe, auto off-duty < 25).
 *  3. heroEvaluationRewardService.computeNextRankProgress (BRONZE -> SILVER %, COMMANDER max rank).
 *  4. heroEvaluationRewardService.getHeroLeaderboard (ranking order, myStanding, ZERO PII leak).
 *  5. GET /api/hero-pro/leaderboard auth guard (401 without JWT, 200 with valid JWT).
 *  6. radarService.js auto-arrival geofence uses <= 50m with GPS accuracy guard (<= 65m).
 */
const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const path = require('path');
const http = require('http');
const express = require('express');
const jwt = require('jsonwebtoken');

const { getJwtSecret } = require('../src/config/securityEnv');
const User = require('../src/models/User');
const radarService = require('../src/services/radarService');
const trustService = require('../src/services/trustService');
const {
  computeNextRankProgress,
  getHeroLeaderboard,
} = require('../src/services/heroEvaluationRewardService');
const heroProRoutes = require('../src/routes/heroProRoutes');

function makeChain(val) {
  const obj = {
    select() { return obj; },
    sort() { return obj; },
    limit() { return obj; },
    lean() { return Promise.resolve(val); },
    catch() { return Promise.resolve(val); },
    then(res, rej) { return Promise.resolve(val).then(res, rej); },
  };
  return obj;
}

function startApp(app) {
  return new Promise((resolve) => {
    const server = http.createServer(app);
    server.listen(0, '127.0.0.1', () => {
      resolve({ server, port: server.address().port });
    });
  });
}

function reqJson(port, method, urlPath, headers = {}) {
  return new Promise((resolve, reject) => {
    const req = http.request(
      { hostname: '127.0.0.1', port, path: urlPath, method, headers },
      (res) => {
        let data = '';
        res.on('data', (chunk) => { data += chunk; });
        res.on('end', () => {
          try {
            resolve({ status: res.statusCode, body: JSON.parse(data || '{}') });
          } catch (_) {
            resolve({ status: res.statusCode, body: data });
          }
        });
      },
    );
    req.on('error', reject);
    req.end();
  });
}

test('Nhóm 67.1: normalizeHeroEquipment & recommendGearForIncident map mobile codes cleanly with zero PII', () => {
  const norm = radarService.normalizeHeroEquipment([
    'IFAK_TOURNIQUET',
    'AED_PORTABLE',
    'POCKET_MASK',
    'GLOVES_NITRILE',
    'FIRST_AID',
  ]);
  assert.ok(norm.includes('TOURNIQUET'));
  assert.ok(norm.includes('PORTABLE_AED'));
  assert.ok(norm.includes('POCKET_MASK'));
  assert.ok(norm.includes('GLOVES_NITRILE'));
  assert.ok(norm.includes('FIRST_AID_KIT'));

  const cardiacGear = radarService.recommendGearForIncident('CARDIAC_ARREST');
  assert.ok(cardiacGear.some((g) => g.includes('AED')));
  assert.ok(cardiacGear.length <= 3);

  const traumaGear = radarService.recommendGearForIncident('TRAUMA_HEMORRHAGE');
  assert.ok(traumaGear.some((g) => g.includes('Garô')));
});

test('Nhóm 67.2: trustService classifies 5 reliability tiers, handles NaN, and disables duty when trust < 25', async () => {
  assert.equal(trustService.computeHeroReliabilityTier({ trustScore: 95, heroStrikes: 0 }).tier, 'ELITE');
  assert.equal(trustService.computeHeroReliabilityTier({ trustScore: 84, heroStrikes: 1 }).tier, 'TRUSTED');
  assert.equal(trustService.computeHeroReliabilityTier({ trustScore: 68 }).tier, 'STANDARD');
  assert.equal(trustService.computeHeroReliabilityTier({ trustScore: 45 }).tier, 'WATCHLIST');
  assert.equal(trustService.computeHeroReliabilityTier({ trustScore: 20 }).tier, 'SUSPENDED');

  const origFindById = User.findById;
  try {
    let savedDoc = null;
    const mockHero = {
      _id: 'hero_trust_67',
      trustScore: 30,
      isOnlineForRescue: true,
      async save() {
        savedDoc = { trustScore: this.trustScore, isOnlineForRescue: this.isOnlineForRescue };
        return this;
      },
    };
    User.findById = async () => mockHero;

    // NaN rating must be a safe no-op
    await trustService.calculateAndUpdateTrustScore('hero_trust_67', 'not-a-number');
    assert.equal(mockHero.trustScore, 30);

    // Penalty dropping trust below 25 auto-disables duty to protect victims
    await trustService.calculateAndUpdateTrustScore('hero_trust_67', -15);
    assert.equal(savedDoc.trustScore, 15);
    assert.equal(savedDoc.isOnlineForRescue, false);
  } finally {
    User.findById = origFindById;
  }
});

test('Nhóm 67.3: computeNextRankProgress computes BRONZE->SILVER percentage & COMMANDER max rank', () => {
  const prog = computeNextRankProgress({
    heroRank: 'BRONZE',
    rescuesCount: 3,
    heroMeritPoints: 100,
    heroCompetencyAvg: 82,
    isKycVerified: true,
  });
  assert.equal(prog.currentRank, 'BRONZE');
  assert.equal(prog.nextRank, 'SILVER');
  assert.equal(prog.isMaxRank, false);
  assert.ok(prog.overallProgressPct > 50 && prog.overallProgressPct < 100);
  assert.ok(prog.remainingHints.some((h) => h.includes('2 ca')));

  const maxProg = computeNextRankProgress({
    heroRank: 'COMMANDER',
    rescuesCount: 60,
    heroMeritPoints: 3000,
    heroCompetencyAvg: 97,
    isKycVerified: true,
  });
  assert.equal(maxProg.isMaxRank, true);
  assert.equal(maxProg.overallProgressPct, 100);
});

test('Nhóm 67.4: getHeroLeaderboard ranks by Merit/360°/Rescues, returns myStanding, and strips 100% PII', async () => {
  const origFind = User.find;
  try {
    User.find = () =>
      makeChain([
        {
          _id: 'hero_b',
          fullName: 'Trần Minh B',
          phoneNumber: '0909999999',
          email: 'secret_b@safesolo.vn',
          passwordHash: '$2b$10$secret',
          lastKnownLocation: { lat: 10.77, lng: 106.7 },
          heroRank: 'SILVER',
          heroTier: 'TIER_2_PHTLS',
          professionCategory: 'HEALTHCARE_PRO',
          rescuesCount: 8,
          heroCompetencyAvg: 90,
          heroMeritPoints: 260,
          trustScore: 91,
          heroBadges: [{ code: 'GOLDEN_HANDS_CPR' }],
          isOnlineForRescue: true,
        },
        {
          _id: 'hero_a',
          fullName: 'Nguyễn An A',
          phoneNumber: '0901111111',
          email: 'secret_a@safesolo.vn',
          passwordHash: '$2b$10$secret2',
          lastKnownLocation: { lat: 10.78, lng: 106.71 },
          heroRank: 'GOLD',
          heroTier: 'TIER_3_MEDIC',
          professionCategory: 'HEALTHCARE_PRO',
          rescuesCount: 16,
          heroCompetencyAvg: 95,
          heroMeritPoints: 620,
          trustScore: 96,
          heroBadges: [{ code: 'GOLDEN_HANDS_CPR' }, { code: 'LIFESAVER_115' }],
          isOnlineForRescue: true,
        },
      ]);

    const res = await getHeroLeaderboard({ limit: 10, requesterId: 'hero_b' });
    assert.equal(res.totalVerifiedHeroes, 2);
    assert.equal(res.leaderboard[0].heroId, 'hero_a');
    assert.equal(res.leaderboard[0].rankPosition, 1);
    assert.equal(res.leaderboard[0].reliabilityTier, 'ELITE');
    assert.equal(res.myStanding.heroId, 'hero_b');
    assert.equal(res.myStanding.rankPosition, 2);

    // Zero PII leak verification
    for (const row of res.leaderboard) {
      assert.equal(row.phoneNumber, undefined);
      assert.equal(row.email, undefined);
      assert.equal(row.passwordHash, undefined);
      assert.equal(row.lastKnownLocation, undefined);
    }
  } finally {
    User.find = origFind;
  }
});

test('Nhóm 67.5: GET /api/hero-pro/leaderboard requires JWT (401 unauth, 200 auth)', async () => {
  const origFindById = User.findById;
  const origFind = User.find;
  const app = express();
  app.use(express.json());
  app.use('/api/hero-pro', heroProRoutes);
  app.use((err, _req, res, _next) => {
    res.status(err.statusCode || 500).json({ success: false, error: err.message });
  });
  const { server, port } = await startApp(app);

  try {
    const unauth = await reqJson(port, 'GET', '/api/hero-pro/leaderboard');
    assert.equal(unauth.status, 401);

    const token = jwt.sign(
      { id: 'hero_caller_67', sub: 'hero_caller_67', role: 'user', tokenVersion: 0 },
      getJwtSecret(),
      { expiresIn: '1h' },
    );
    User.findById = () =>
      makeChain({
        _id: 'hero_caller_67',
        fullName: 'Hiệp sĩ Caller',
        role: 'user',
        isActive: true,
        tokenVersion: 0,
      });
    User.find = () =>
      makeChain([
        {
          _id: 'hero_caller_67',
          fullName: 'Hiệp sĩ Caller',
          heroRank: 'GOLD',
          rescuesCount: 12,
          heroCompetencyAvg: 91,
          heroMeritPoints: 420,
          trustScore: 93,
          heroBadges: [],
          isOnlineForRescue: true,
        },
      ]);

    const authed = await reqJson(port, 'GET', '/api/hero-pro/leaderboard?limit=5', {
      Authorization: `Bearer ${token}`,
    });
    assert.equal(authed.status, 200);
    assert.equal(authed.body.success, true);
    assert.equal(authed.body.data.leaderboard.length, 1);
    assert.equal(authed.body.data.myStanding.rankPosition, 1);
  } finally {
    User.findById = origFindById;
    User.find = origFind;
    await new Promise((r) => server.close(r));
  }
});

test('Nhóm 67.6: radarService auto-arrival geofence uses <= 50m with GPS accuracy guard', () => {
  const src = fs.readFileSync(
    path.join(__dirname, '../src/services/radarService.js'),
    'utf8',
  );
  assert.match(src, /distanceMeters\s*<=\s*50/);
  assert.match(src, /isAccuracyAcceptableForAutoArrive/);
  assert.match(src, /autoArrivalThresholdMeters:\s*50/);
});
