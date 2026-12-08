const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const path = require('path');

const User = require('../src/models/User');
const VolunteerResponse = require('../src/models/VolunteerResponse');
const auth = require('../src/middleware/auth');
const radarService = require('../src/services/radarService');
const domainEventBus = require('../src/lib/domainEventBus');
const soloCareRagEngine = require('../src/services/soloCareRagEngine');
const emergencyGuardHelpers = require('../src/services/emergencyGuardHelpers');

test('Nhóm 64 (P1-A10): auth.loadAuthUser supports Mongoose .select().lean() AND plain mock User.findById', async () => {
  const origFindById = User.findById;
  try {
    let selectCalled = false;
    let leanCalled = false;
    User.findById = () => ({
      select() {
        selectCalled = true;
        return {
          async lean() {
            leanCalled = true;
            return { _id: 'u_chain_1', role: 'user', isActive: true, tokenVersion: 0 };
          },
        };
      },
    });
    const chained = await auth.loadAuthUser('u_chain_1');
    assert.equal(selectCalled, true);
    assert.equal(leanCalled, true);
    assert.equal(chained._id, 'u_chain_1');

    User.findById = async () => ({ _id: 'u_plain_2', role: 'user', isActive: true, tokenVersion: 0 });
    const plain = await auth.loadAuthUser('u_plain_2');
    assert.equal(plain._id, 'u_plain_2');
  } finally {
    User.findById = origFindById;
  }
});

test('Nhóm 64 (P1-A10): radarService builds 2dsphere $geoWithin filter & filters stale or noisy (>350m) GPS heroes', async () => {
  const geoFilter = radarService.buildGeoRadiusFilter(10.7769, 106.7009, 3);
  assert.deepEqual(geoFilter.lastDutyLocation.$geoWithin.$centerSphere[0], [106.7009, 10.7769]);
  assert.ok(geoFilter.lastDutyLocation.$geoWithin.$centerSphere[1] > 0);

  const origVrFind = VolunteerResponse.find;
  const origUserFind = User.find;
  const now = Date.now();
  const mockHeroes = [
    {
      _id: 'hero_fresh_ok',
      fullName: 'Hiệp sĩ Tươi',
      isHero: true,
      isKycVerified: true,
      isOnlineForRescue: true,
      heroTier: 'TIER_BLS_FIRST_AID',
      dutyRadiusKm: 5,
      lastKnownLocation: { lat: 10.777, lng: 106.701, updatedAt: new Date(now - 60_000), accuracyMeters: 18 },
    },
    {
      _id: 'hero_stale_gps',
      fullName: 'Hiệp sĩ GPS Cũ',
      isHero: true,
      isKycVerified: true,
      isOnlineForRescue: true,
      heroTier: 'TIER_BLS_FIRST_AID',
      dutyRadiusKm: 5,
      lastKnownLocation: { lat: 10.777, lng: 106.701, updatedAt: new Date(now - 45 * 60_000), accuracyMeters: 15 },
    },
    {
      _id: 'hero_noisy_gps',
      fullName: 'Hiệp sĩ GPS Nhiễu',
      isHero: true,
      isKycVerified: true,
      isOnlineForRescue: true,
      heroTier: 'TIER_BLS_FIRST_AID',
      dutyRadiusKm: 5,
      lastKnownLocation: { lat: 10.777, lng: 106.701, updatedAt: new Date(now - 30_000), accuracyMeters: 900 },
    },
  ];

  VolunteerResponse.find = () => ({ lean: async () => [] });
  User.find = () => ({ lean: async () => mockHeroes });

  try {
    const candidates = await radarService.findNearbyVolunteers(10.7769, 106.7009, 'victim_1', 3, {
      skipVictimBlockCheck: true,
      skipScopeFilter: true,
    });
    const ids = candidates.map((c) => c.id);
    assert.deepEqual(ids, ['hero_fresh_ok']);
  } finally {
    VolunteerResponse.find = origVrFind;
    User.find = origUserFind;
  }

  assert.equal(
    emergencyGuardHelpers.isGpsLocationFreshAndAccurate({ lat: 10.77, lng: 106.7, updatedAt: new Date(), accuracyMeters: 12 }),
    true,
  );
  assert.equal(
    emergencyGuardHelpers.isGpsLocationFreshAndAccurate({ lat: 10.77, lng: 106.7, updatedAt: new Date(), accuracyMeters: 800 }),
    false,
  );
});

test('Nhóm 64 (P2-A1): domainEventBus isolates throwing listeners so other subscribers still execute', () => {
  let healthyCalled = false;
  const offBad = domainEventBus.onDomainEvent('test:nhom64_isolation', () => {
    throw new Error('simulated subscriber failure');
  });
  const offGood = domainEventBus.onDomainEvent('test:nhom64_isolation', (payload) => {
    if (payload.tag === 'ok') healthyCalled = true;
  });
  try {
    domainEventBus.emitDomainEvent('test:nhom64_isolation', { tag: 'ok' });
    assert.equal(healthyCalled, true);
  } finally {
    offBad();
    offGood();
  }
});

test('Nhóm 64 (P2-A5): soloCareRagEngine attaches TF-IDF cosine semanticScore & ranks Vietnamese queries', () => {
  const hits = soloCareRagEngine.retrieveKnowledge('cách bật máy tính ngụy trang và mã pin cưỡng bức duress', {
    mode: 'COPILOT',
    topK: 3,
  });
  assert.ok(hits.length >= 1, 'Expected at least 1 RAG hit');
  assert.ok(typeof hits[0].semanticScore === 'number' && hits[0].semanticScore > 0);
});

test('Nhóm 64 (P2-A6 & P2-A7): Docker Compose removes safesolo-turn-dev-secret & Caddyfile hardens CSP', () => {
  const composeSrc = fs.readFileSync(
    path.join(__dirname, '..', '..', 'azure', 'docker-compose.azure.yml'),
    'utf8',
  );
  assert.equal(composeSrc.includes('safesolo-turn-dev-secret'), false, 'Hardcoded TURN dev secret fallback must be removed');

  const caddySrc = fs.readFileSync(
    path.join(__dirname, '..', '..', 'azure', 'Caddyfile'),
    'utf8',
  );
  assert.ok(caddySrc.includes("object-src 'none'"));
  assert.ok(caddySrc.includes("base-uri 'self'"));
  assert.ok(caddySrc.includes("form-action 'self'"));
  assert.ok(caddySrc.includes('X-Permitted-Cross-Domain-Policies none'));
});
