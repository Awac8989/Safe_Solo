const mongoose = require('mongoose');
const RescueIncident = require('../models/RescueIncident');
const User = require('../models/User');
const SafePointAsset = require('../models/SafePointAsset');
const MlTelemetryRecord = require('../models/MlTelemetryRecord');

const EARTH_RADIUS_KM = 6371.0088;

const ACTIVE_SOS_STATUSES = [
  'ACTIVE',
  'TRIGGERED',
  'DISPATCHING_R1',
  'DISPATCHING_R2',
  'ACCEPTED',
  'EN_ROUTE',
  'ON_SCENE',
  'SCENE_HAZARD_HOLD',
  'ESCALATED_115',
];

const MODEL_CATALOG = [
  { id: 'ML0_VITALS', nameVi: 'ML-0 Cảnh báo Sinh hiệu (Edge TFLite)', domain: 'Edge Biometrics' },
  { id: 'ML1_FALL_5CLASS', nameVi: 'ML-1 Phân loại Té ngã 5 lớp (Edge TFLite)', domain: 'Edge Motion IMU' },
  { id: 'ML2_JOURNEY', nameVi: 'ML-2 Rủi ro Hành trình Đêm (Edge TFLite)', domain: 'Edge Journey GPS' },
  { id: 'ML3_WELLNESS_DRIFT', nameVi: 'ML-3 Suy giảm Nhịp sinh hoạt 7 ngày (MLP + K-Means)', domain: 'Backend Wellness' },
  { id: 'ML4_DISPATCH_ETA', nameVi: 'ML-4 Dự đoán ETA & Xếp hạng Hiệp sĩ (MLP)', domain: 'Backend Dispatch' },
  { id: 'ML5_AMBUSH_FRAUD', nameVi: 'ML-5 Chống Phục kích & Gian lận SOS (MLP + XAI)', domain: 'Backend Anti-Fraud' },
];

// Phân phối điểm tham chiếu (5 khoảng [0..0.2, 0.2..0.4, 0.4..0.6, 0.6..0.8, 0.8..1.0])
// chỉ dùng khi mô hình mới triển khai chưa đủ >= 8 bản ghi lịch sử để tách đôi cửa sổ thời gian.
const CALIBRATED_BASELINE_BINS = {
  ML0_VITALS: [0.45, 0.25, 0.15, 0.1, 0.05],
  ML1_FALL_5CLASS: [0.4, 0.22, 0.18, 0.12, 0.08],
  ML2_JOURNEY: [0.5, 0.22, 0.14, 0.09, 0.05],
  ML3_WELLNESS_DRIFT: [0.42, 0.26, 0.16, 0.1, 0.06],
  ML4_DISPATCH_ETA: [0.18, 0.34, 0.28, 0.14, 0.06],
  ML5_AMBUSH_FRAUD: [0.55, 0.22, 0.12, 0.07, 0.04],
};

function round2(n) {
  return Math.round(Number(n || 0) * 100) / 100;
}

function round4(n) {
  return Math.round(Number(n || 0) * 10000) / 10000;
}

function toRad(deg) {
  return (deg * Math.PI) / 180;
}

/**
 * Khoảng cách địa lý chính xác theo công thức Haversine (km)
 */
function haversineKm(lat1, lng1, lat2, lng2) {
  const aLat = Number(lat1);
  const aLng = Number(lng1);
  const bLat = Number(lat2);
  const bLng = Number(lng2);
  if (![aLat, aLng, bLat, bLng].every(Number.isFinite)) return Infinity;

  const dLat = toRad(bLat - aLat);
  const dLng = toRad(bLng - aLng);
  const sinLat = Math.sin(dLat / 2);
  const sinLng = Math.sin(dLng / 2);
  const a = sinLat * sinLat + Math.cos(toRad(aLat)) * Math.cos(toRad(bLat)) * sinLng * sinLng;
  const c = 2 * Math.atan2(Math.sqrt(a), Math.sqrt(Math.max(0, 1 - a)));
  return EARTH_RADIUS_KM * c;
}

function isValidCoord(lat, lng) {
  return (
    Number.isFinite(Number(lat)) &&
    Number.isFinite(Number(lng)) &&
    Math.abs(Number(lat)) <= 90 &&
    Math.abs(Number(lng)) <= 180 &&
    !(Number(lat) === 0 && Number(lng) === 0)
  );
}

/**
 * AI-7 Core: Thuật toán gom cụm mật độ địa lý DBSCAN (Density-Based Spatial Clustering) dùng khoảng cách Haversine.
 * Không cần định trước số cụm K, tự động loại nhiễu (NOISE) và phát hiện cụm tai nạn hàng loạt (MCI).
 */
function runDbscanGeo(points = [], { epsKm = 0.5, minPts = 3 } = {}) {
  const validPoints = points.filter((p) => isValidCoord(p.lat, p.lng));
  const n = validPoints.length;
  const labels = new Array(n).fill(undefined); // undefined = unvisited, -1 = noise, >=0 = clusterId
  let clusterId = 0;

  function regionQuery(idx) {
    const p = validPoints[idx];
    const neighbors = [];
    for (let j = 0; j < n; j += 1) {
      if (haversineKm(p.lat, p.lng, validPoints[j].lat, validPoints[j].lng) <= epsKm) {
        neighbors.push(j);
      }
    }
    return neighbors;
  }

  for (let i = 0; i < n; i += 1) {
    if (labels[i] !== undefined) continue;
    const neighbors = regionQuery(i);
    if (neighbors.length < minPts) {
      labels[i] = -1;
      continue;
    }

    labels[i] = clusterId;
    const queue = neighbors.filter((idx) => idx !== i);
    const inQueue = new Set(queue);

    while (queue.length > 0) {
      const curr = queue.shift();
      if (labels[curr] === -1) {
        labels[curr] = clusterId;
      }
      if (labels[curr] !== undefined) continue;
      labels[curr] = clusterId;

      const currNeighbors = regionQuery(curr);
      if (currNeighbors.length >= minPts) {
        for (const nb of currNeighbors) {
          if (!inQueue.has(nb) && (labels[nb] === undefined || labels[nb] === -1)) {
            queue.push(nb);
            inQueue.add(nb);
          }
        }
      }
    }
    clusterId += 1;
  }

  const clusterMap = new Map();
  const noise = [];
  for (let i = 0; i < n; i += 1) {
    if (labels[i] === -1 || labels[i] === undefined) {
      noise.push(validPoints[i]);
    } else {
      if (!clusterMap.has(labels[i])) clusterMap.set(labels[i], []);
      clusterMap.get(labels[i]).push(validPoints[i]);
    }
  }

  const clusters = Array.from(clusterMap.entries())
    .map(([id, members]) => {
      const centerLat = members.reduce((s, m) => s + Number(m.lat), 0) / members.length;
      const centerLng = members.reduce((s, m) => s + Number(m.lng), 0) / members.length;
      let maxDistKm = 0;
      for (const m of members) {
        const d = haversineKm(centerLat, centerLng, m.lat, m.lng);
        if (d > maxDistKm) maxDistKm = d;
      }
      return {
        clusterId: id,
        count: members.length,
        centerLat: Number(centerLat.toFixed(6)),
        centerLng: Number(centerLng.toFixed(6)),
        radiusMeters: Math.max(50, Math.round(maxDistKm * 1000)),
        members,
      };
    })
    .sort((a, b) => b.count - a.count);

  return { clusters, noise, totalPoints: n };
}

function summarizeIncidentCluster(cluster, { isMci = false } = {}) {
  const typeCounts = new Map();
  const hourCounts = new Map();
  let sampleAddress = '';
  for (const m of cluster.members) {
    const t = String(m.incidentType || 'SOS_EMERGENCY');
    typeCounts.set(t, (typeCounts.get(t) || 0) + 1);
    if (m.createdAt) {
      const vnHour = (new Date(m.createdAt).getUTCHours() + 7) % 24;
      hourCounts.set(vnHour, (hourCounts.get(vnHour) || 0) + 1);
    }
    if (!sampleAddress && m.approxAddress) sampleAddress = m.approxAddress;
  }

  const dominantType =
    Array.from(typeCounts.entries()).sort((a, b) => b[1] - a[1])[0]?.[0] || 'SOS_EMERGENCY';
  const peakHour = Array.from(hourCounts.entries()).sort((a, b) => b[1] - a[1])[0]?.[0];

  const riskLevel =
    isMci || cluster.count >= 5 ? 'CRITICAL' : cluster.count >= 3 ? 'HIGH' : 'MODERATE';

  return {
    clusterId: `${isMci ? 'MCI' : 'HOTSPOT'}-${cluster.clusterId + 1}`,
    incidentCount: cluster.count,
    centerLat: cluster.centerLat,
    centerLng: cluster.centerLng,
    radiusMeters: cluster.radiusMeters,
    dominantType,
    peakHourVn: peakHour !== undefined ? `${String(peakHour).padStart(2, '0')}:00` : 'Đa khung giờ',
    sampleAddress: sampleAddress || `${cluster.centerLat.toFixed(4)}, ${cluster.centerLng.toFixed(4)}`,
    riskLevel,
    incidentIds: cluster.members.map((m) => String(m.id || m._id)).slice(0, 12),
    recommendedActionVi: isMci
      ? `NGHI NGỜ TAI NẠN HÀNG LOẠT (MCI): ${cluster.count} ca SOS đồng thời trong bán kính ${cluster.radiusMeters}m — Đề xuất kích hoạt Chế độ Điều phối Đa nạn nhân (115/114/113) & gom Hiệp sĩ lân cận!`
      : `Điểm nóng ${dominantType} (${cluster.count} ca / 30 ngày, cao điểm ${peakHour !== undefined ? `${peakHour}h` : 'nhiều khung giờ'}) — Đề xuất tăng cường tuần tra Hiệp sĩ & cảnh báo cộng đồng.`,
  };
}

/**
 * AI-7 Service: Phân tích điểm nóng không-thời gian & Phát hiện tự động Tai nạn hàng loạt (Auto-MCI)
 */
async function analyzeSpatioTemporalHotspots(options = {}) {
  const mciEpsKm = Number(options.mciEpsKm || 0.5);
  const mciMinPts = Number(options.mciMinPts || 3);
  const mciWindowMin = Number(options.mciWindowMin || 15);
  const hotspotEpsKm = Number(options.hotspotEpsKm || 0.8);
  const hotspotMinPts = Number(options.hotspotMinPts || 2);
  const lookbackDays = Number(options.lookbackDays || 30);

  let incidents = Array.isArray(options.incidentsOverride) ? options.incidentsOverride : null;

  if (!incidents) {
    if (mongoose.connection.readyState !== 1) {
      incidents = [];
    } else {
      const since = new Date(Date.now() - lookbackDays * 24 * 60 * 60 * 1000);
      incidents = await RescueIncident.find({
        $or: [{ createdAt: { $gte: since } }, { status: { $in: ACTIVE_SOS_STATUSES } }],
      })
        .select('_id incidentType severityLevel status exactLat exactLng fuzzedLat fuzzedLng approxAddress createdAt')
        .sort({ createdAt: -1 })
        .limit(500)
        .lean()
        .catch(() => []);
    }
  }

  const normalized = incidents
    .map((inc) => ({
      id: String(inc._id || inc.id || ''),
      incidentType: inc.incidentType || 'SOS_EMERGENCY',
      severityLevel: inc.severityLevel || 'P1_CRITICAL',
      status: inc.status || 'ACTIVE',
      lat: Number(inc.exactLat ?? inc.fuzzedLat ?? inc.lat),
      lng: Number(inc.exactLng ?? inc.fuzzedLng ?? inc.lng),
      approxAddress: inc.approxAddress || '',
      createdAt: inc.createdAt ? new Date(inc.createdAt) : new Date(),
    }))
    .filter((p) => isValidCoord(p.lat, p.lng));

  const mciCutoffMs = Date.now() - mciWindowMin * 60 * 1000;
  const recentOrActive = normalized.filter(
    (p) => ACTIVE_SOS_STATUSES.includes(p.status) || p.createdAt.getTime() >= mciCutoffMs,
  );

  const mciDbscan = runDbscanGeo(recentOrActive, { epsKm: mciEpsKm, minPts: mciMinPts });
  const hotspotDbscan = runDbscanGeo(normalized, { epsKm: hotspotEpsKm, minPts: hotspotMinPts });

  const autoMciCandidates = mciDbscan.clusters.map((c) => summarizeIncidentCluster(c, { isMci: true }));
  const historicalHotspots = hotspotDbscan.clusters
    .slice(0, 10)
    .map((c) => summarizeIncidentCluster(c, { isMci: false }));

  return {
    engineId: 'AI-7_SPATIOTEMPORAL_DBSCAN',
    algorithm: 'Haversine Spatio-Temporal DBSCAN',
    parameters: { mciEpsKm, mciMinPts, mciWindowMin, hotspotEpsKm, hotspotMinPts, lookbackDays },
    totalIncidentsAnalyzed: normalized.length,
    activeOrRecentWindowCount: recentOrActive.length,
    autoMciDetected: autoMciCandidates.length > 0,
    autoMciCandidates,
    historicalHotspots,
    noisePointsCount: hotspotDbscan.noise.length,
    computedAt: new Date().toISOString(),
  };
}

function extractUserCoord(u) {
  if (isValidCoord(u?.lastKnownLocation?.lat, u?.lastKnownLocation?.lng)) {
    return { lat: Number(u.lastKnownLocation.lat), lng: Number(u.lastKnownLocation.lng) };
  }
  if (isValidCoord(u?.homeGeofence?.lat, u?.homeGeofence?.lng)) {
    return { lat: Number(u.homeGeofence.lat), lng: Number(u.homeGeofence.lng) };
  }
  if (
    Array.isArray(u?.lastDutyLocation?.coordinates) &&
    u.lastDutyLocation.coordinates.length >= 2 &&
    isValidCoord(u.lastDutyLocation.coordinates[1], u.lastDutyLocation.coordinates[0])
  ) {
    return {
      lat: Number(u.lastDutyLocation.coordinates[1]),
      lng: Number(u.lastDutyLocation.coordinates[0]),
    };
  }
  if (isValidCoord(u?.lat, u?.lng)) {
    return { lat: Number(u.lat), lng: Number(u.lng) };
  }
  return null;
}

function extractAssetCoord(asset) {
  if (
    Array.isArray(asset?.location?.coordinates) &&
    asset.location.coordinates.length >= 2 &&
    isValidCoord(asset.location.coordinates[1], asset.location.coordinates[0])
  ) {
    return {
      lat: Number(asset.location.coordinates[1]),
      lng: Number(asset.location.coordinates[0]),
    };
  }
  if (isValidCoord(asset?.lat, asset?.lng)) {
    return { lat: Number(asset.lat), lng: Number(asset.lng) };
  }
  return null;
}

/**
 * AI-8 Service: Phân tích Vùng mù Cứu hộ (Coverage Blind-Spots) & Tối ưu Hóa Vị trí đặt tủ OpenAED / Tuyển Hiệp sĩ
 */
async function analyzeRescueCoverageGaps(options = {}) {
  const maxHeroRadiusKm = Number(options.maxHeroRadiusKm || 3.0);
  const maxEtaMinutes = Number(options.maxEtaMinutes || 10.0);
  const maxAedRadiusKm = Number(options.maxAedRadiusKm || 1.5);

  let users = Array.isArray(options.usersOverride) ? options.usersOverride : null;
  let heroes = Array.isArray(options.heroesOverride) ? options.heroesOverride : null;
  let assets = Array.isArray(options.assetsOverride) ? options.assetsOverride : null;

  if (!users || !heroes || !assets) {
    if (mongoose.connection.readyState !== 1) {
      users = users || [];
      heroes = heroes || [];
      assets = assets || [];
    } else {
      const [dbUsers, dbHeroes, dbAssets] = await Promise.all([
        users
          ? Promise.resolve(users)
          : User.find({ isActive: { $ne: false }, role: { $ne: 'admin' } })
              .select('_id fullName approxAddress lastKnownLocation homeGeofence personaType')
              .limit(400)
              .lean()
              .catch(() => []),
        heroes
          ? Promise.resolve(heroes)
          : User.find({ isKycVerified: true, isActive: { $ne: false } })
              .select('_id fullName heroTier lastDutyLocation lastKnownLocation homeGeofence')
              .limit(200)
              .lean()
              .catch(() => []),
        assets
          ? Promise.resolve(assets)
          : SafePointAsset.find({ status: 'READY' })
              .select('_id assetType location addressDetails')
              .limit(200)
              .lean()
              .catch(() => []),
      ]);
      users = dbUsers;
      heroes = dbHeroes;
      assets = dbAssets;
    }
  }

  const heroCoords = heroes
    .map((h) => ({ id: String(h._id || h.id || ''), name: h.fullName || 'Hiệp sĩ', ...extractUserCoord(h) }))
    .filter((h) => isValidCoord(h.lat, h.lng));

  const aedCoords = assets
    .map((a) => ({
      id: String(a._id || a.id || ''),
      assetType: a.assetType || 'AED',
      buildingName: a.addressDetails?.buildingName || 'Trạm OpenAED',
      ...extractAssetCoord(a),
    }))
    .filter((a) => isValidCoord(a.lat, a.lng));

  const demandPoints = users
    .map((u) => {
      const coord = extractUserCoord(u);
      if (!coord) return null;
      return {
        id: String(u._id || u.id || ''),
        fullName: u.fullName || 'Cư dân',
        personaType: u.personaType || 'GENERAL_SOLO',
        approxAddress: u.approxAddress || '',
        lat: coord.lat,
        lng: coord.lng,
      };
    })
    .filter(Boolean);

  const blindSpotUsers = [];
  let coveredHeroCount = 0;
  let coveredAedCount = 0;
  let etaSum = 0;

  for (const pt of demandPoints) {
    let nearestHeroKm = Infinity;
    for (const h of heroCoords) {
      const d = haversineKm(pt.lat, pt.lng, h.lat, h.lng);
      if (d < nearestHeroKm) nearestHeroKm = d;
    }
    let nearestAedKm = Infinity;
    for (const a of aedCoords) {
      const d = haversineKm(pt.lat, pt.lng, a.lat, a.lng);
      if (d < nearestAedKm) nearestAedKm = d;
    }

    // Vận tốc trung bình xe máy đô thị ~24 km/h (2.5 phút/km) + 1.5 phút điều phối tiếp nhận
    const estimatedEtaMin = Number.isFinite(nearestHeroKm)
      ? round2(nearestHeroKm * 2.5 + 1.5)
      : 30;
    etaSum += estimatedEtaMin;

    const isHeroBlindSpot = !Number.isFinite(nearestHeroKm) || nearestHeroKm > maxHeroRadiusKm || estimatedEtaMin > maxEtaMinutes;
    const isAedBlindSpot = !Number.isFinite(nearestAedKm) || nearestAedKm > maxAedRadiusKm;

    if (!isHeroBlindSpot) coveredHeroCount += 1;
    if (!isAedBlindSpot) coveredAedCount += 1;

    if (isHeroBlindSpot || isAedBlindSpot) {
      blindSpotUsers.push({
        ...pt,
        nearestHeroKm: Number.isFinite(nearestHeroKm) ? round2(nearestHeroKm) : null,
        nearestAedKm: Number.isFinite(nearestAedKm) ? round2(nearestAedKm) : null,
        estimatedEtaMin,
        isHeroBlindSpot,
        isAedBlindSpot,
      });
    }
  }

  // Gom cụm nhu cầu vùng mù bằng DBSCAN (bán kính phục vụ tối ưu 1.5km) để đề xuất Top 3 vị trí đặt OpenAED / tuyển Hiệp sĩ
  const gapClusters = runDbscanGeo(blindSpotUsers, { epsKm: 1.5, minPts: 1 }).clusters;
  const recommendations = gapClusters
    .map((cluster, idx) => {
      const heroGapUsers = cluster.members.filter((m) => m.isHeroBlindSpot).length;
      const aedGapUsers = cluster.members.filter((m) => m.isAedBlindSpot).length;
      const avgHeroDist =
        cluster.members.reduce((s, m) => s + (m.nearestHeroKm ?? 8), 0) / cluster.members.length;
      const avgAedDist =
        cluster.members.reduce((s, m) => s + (m.nearestAedKm ?? 5), 0) / cluster.members.length;
      const impactScore = Math.round(
        cluster.count * 25 + heroGapUsers * 12 + aedGapUsers * 10 + Math.min(20, avgHeroDist * 2.5),
      );
      const projectedEtaReductionMin = round2(Math.max(2.0, (avgHeroDist - 1.0) * 2.3));
      const priorityType =
        heroGapUsers > 0 && aedGapUsers > 0
          ? 'BOTH_HERO_AND_OPENAED'
          : heroGapUsers > 0
            ? 'RECRUIT_LOCAL_HERO'
            : 'DEPLOY_OPENAED_CABINET';

      return {
        rank: idx + 1,
        zoneId: `OPT-ZONE-${idx + 1}`,
        priorityType,
        centerLat: cluster.centerLat,
        centerLng: cluster.centerLng,
        affectedUsersCount: cluster.count,
        heroBlindSpotCount: heroGapUsers,
        aedBlindSpotCount: aedGapUsers,
        avgNearestHeroKm: round2(avgHeroDist),
        avgNearestAedKm: round2(avgAedDist),
        projectedEtaReductionMin,
        impactScore,
        recommendationVi:
          priorityType === 'BOTH_HERO_AND_OPENAED'
            ? `Đặt trạm OpenAED & tuyển tối thiểu 2 Hiệp sĩ KYC quanh (${cluster.centerLat.toFixed(4)}, ${cluster.centerLng.toFixed(4)}) để phủ sóng ${cluster.count} cư dân vùng mù (giảm ETA ~${projectedEtaReductionMin} phút).`
            : priorityType === 'RECRUIT_LOCAL_HERO'
              ? `Mở chiến dịch tuyển Hiệp sĩ KYC quanh (${cluster.centerLat.toFixed(4)}, ${cluster.centerLng.toFixed(4)}) cho ${cluster.count} người dùng hiện cách Hiệp sĩ ~${round2(avgHeroDist)}km.`
              : `Đề xuất lắp đặt tủ OpenAED công cộng tại (${cluster.centerLat.toFixed(4)}, ${cluster.centerLng.toFixed(4)}) phục vụ ${cluster.count} cư dân vượt ngưỡng vàng 1.5km.`,
      };
    })
    .sort((a, b) => b.impactScore - a.impactScore)
    .slice(0, 3)
    .map((item, idx) => ({ ...item, rank: idx + 1 }));

  const totalGeolocatedUsers = demandPoints.length;
  const heroCoveragePct =
    totalGeolocatedUsers > 0 ? round2((coveredHeroCount / totalGeolocatedUsers) * 100) : 100;
  const aedCoveragePct =
    totalGeolocatedUsers > 0 ? round2((coveredAedCount / totalGeolocatedUsers) * 100) : 100;

  return {
    engineId: 'AI-8_COVERAGE_BLINDSPOT_OPTIMIZER',
    algorithm: 'Spatial Demand Clustering & Greedy Maximal Covering Facility Location',
    thresholds: { maxHeroRadiusKm, maxEtaMinutes, maxAedRadiusKm },
    totals: {
      geolocatedUsers: totalGeolocatedUsers,
      activeKycHeroesWithGps: heroCoords.length,
      readySafePointAssets: aedCoords.length,
      blindSpotUsersCount: blindSpotUsers.length,
      heroCoveragePct,
      aedCoveragePct,
      avgEstimatedEtaMin: totalGeolocatedUsers > 0 ? round2(etaSum / totalGeolocatedUsers) : 0,
    },
    topRecommendations: recommendations,
    sampleBlindSpots: blindSpotUsers.slice(0, 10),
    computedAt: new Date().toISOString(),
  };
}

function normalizeScoreUnit(val) {
  const n = Number(val);
  if (!Number.isFinite(n)) return 0.5;
  if (n > 1.0 && n <= 100.0) return Math.min(1, Math.max(0, n / 100));
  if (n > 100.0) return 1.0;
  return Math.min(1, Math.max(0, n));
}

function buildScoreDistributionBins(scores, numBins = 5) {
  const counts = new Array(numBins).fill(0);
  for (const raw of scores) {
    const u = normalizeScoreUnit(raw);
    const idx = Math.min(numBins - 1, Math.floor(u * numBins));
    counts[idx] += 1;
  }
  return counts;
}

/**
 * AI-9 Core: Tính chỉ số ổn định quần thể Population Stability Index (PSI)
 * PSI = sum((A_i - E_i) * ln(A_i / E_i)) với Laplace smoothing tránh chia 0.
 * - < 0.10: STABLE
 * - 0.10..0.25: DRIFT_WARNING
 * - >= 0.25: RETRAIN_REQUIRED
 */
function computePsi(expectedInput = [], actualInput = [], { numBins = 5, expectedAreProportions = false } = {}) {
  const eps = 0.0001;
  let expectedProps;

  if (expectedAreProportions && Array.isArray(expectedInput) && expectedInput.length === numBins) {
    const sumE = expectedInput.reduce((s, v) => s + Number(v || 0), 0) || 1;
    expectedProps = expectedInput.map((v) => (Number(v || 0) / sumE + eps) / (1 + numBins * eps));
  } else {
    const expCounts = buildScoreDistributionBins(expectedInput, numBins);
    const totalExp = expCounts.reduce((s, c) => s + c, 0);
    expectedProps = expCounts.map((c) => (c + eps) / (totalExp + numBins * eps));
  }

  const actCounts = buildScoreDistributionBins(actualInput, numBins);
  const totalAct = actCounts.reduce((s, c) => s + c, 0);
  const actualProps = actCounts.map((c) => (c + eps) / (totalAct + numBins * eps));

  let psi = 0;
  for (let i = 0; i < numBins; i += 1) {
    const e = expectedProps[i];
    const a = actualProps[i];
    psi += (a - e) * Math.log(a / e);
  }

  const psiRounded = round4(Math.max(0, psi));
  const status =
    psiRounded >= 0.25 ? 'RETRAIN_REQUIRED' : psiRounded >= 0.1 ? 'DRIFT_WARNING' : 'STABLE';

  return {
    psi: psiRounded,
    status,
    expectedBins: expectedProps.map((v) => round4(v)),
    actualBins: actualProps.map((v) => round4(v)),
  };
}

/**
 * AI-9 Service: Giám sát trôi dạt mô hình MLOps (PSI + HITL False Positive Rate) trên cả 6 mô hình ML
 */
async function analyzeModelDriftPsi(options = {}) {
  let records = Array.isArray(options.telemetryOverride) ? options.telemetryOverride : null;

  if (!records) {
    if (mongoose.connection.readyState !== 1) {
      records = [];
    } else {
      const thirtyDaysAgo = new Date(Date.now() - 30 * 24 * 60 * 60 * 1000);
      records = await MlTelemetryRecord.find({ createdAt: { $gte: thirtyDaysAgo } })
        .select('modelId predictedScore latencyMs dataQuality.completenessPct hitlStatus createdAt')
        .sort({ createdAt: 1 })
        .limit(2000)
        .lean()
        .catch(() => []);
    }
  }

  const byModel = new Map();
  for (const m of MODEL_CATALOG) {
    byModel.set(m.id, []);
  }
  for (const r of records) {
    if (byModel.has(r.modelId)) {
      byModel.get(r.modelId).push(r);
    }
  }

  const models = MODEL_CATALOG.map((meta) => {
    const rows = byModel.get(meta.id) || [];
    const totalSamples = rows.length;
    const labeledRows = rows.filter((r) => r.hitlStatus && r.hitlStatus !== 'UNVERIFIED');
    const fpRows = labeledRows.filter((r) => r.hitlStatus === 'FALSE_POSITIVE');
    const hitlFalsePositivePct =
      labeledRows.length > 0 ? round2((fpRows.length / labeledRows.length) * 100) : 0;

    const avgLatencyMs =
      totalSamples > 0
        ? round2(rows.reduce((s, r) => s + Number(r.latencyMs || 0), 0) / totalSamples)
        : 0;
    const avgCompletenessPct =
      totalSamples > 0
        ? round2(
            rows.reduce((s, r) => s + Number(r.dataQuality?.completenessPct ?? 100), 0) / totalSamples,
          )
        : 100;

    let psiResult;
    let baselineSource;

    if (totalSamples >= 8) {
      // Đủ mẫu thực tế => tách nửa cũ (Baseline) vs nửa mới (Current Window)
      const splitIdx = Math.floor(totalSamples / 2);
      const baselineScores = rows.slice(0, splitIdx).map((r) => r.predictedScore);
      const currentScores = rows.slice(splitIdx).map((r) => r.predictedScore);
      psiResult = computePsi(baselineScores, currentScores);
      baselineSource = 'LIVE_HISTORICAL_SPLIT';
    } else if (totalSamples > 0) {
      const currentScores = rows.map((r) => r.predictedScore);
      psiResult = computePsi(CALIBRATED_BASELINE_BINS[meta.id], currentScores, {
        expectedAreProportions: true,
      });
      baselineSource = 'CALIBRATED_REFERENCE';
    } else {
      psiResult = {
        psi: 0,
        status: 'STABLE',
        expectedBins: CALIBRATED_BASELINE_BINS[meta.id],
        actualBins: CALIBRATED_BASELINE_BINS[meta.id],
      };
      baselineSource = 'NO_LIVE_TRAFFIC_YET';
    }

    let overallStatus = psiResult.status;
    let recommendationVi = 'Mô hình ổn định, phân phối đầu ra nhất quán với dữ liệu chuẩn.';

    if (overallStatus === 'RETRAIN_REQUIRED' || (labeledRows.length >= 3 && hitlFalsePositivePct >= 30)) {
      overallStatus = 'RETRAIN_REQUIRED';
      recommendationVi =
        hitlFalsePositivePct >= 30
          ? `Tỷ lệ báo động giả HITL cao (${hitlFalsePositivePct}%) — Cần xuất tập nhãn HITL và chạy tái huấn luyện (Retrain) ngay.`
          : `Chỉ số PSI = ${psiResult.psi} (≥ 0.25) cho thấy lệch phân phối dữ liệu nghiêm trọng — Đề xuất tái huấn luyện mô hình.`;
    } else if (overallStatus === 'DRIFT_WARNING' || (labeledRows.length >= 3 && hitlFalsePositivePct >= 15)) {
      overallStatus = 'DRIFT_WARNING';
      recommendationVi = `Phát hiện dịch chuyển phân phối nhẹ (PSI = ${psiResult.psi}) — Tăng cường gán nhãn HITL tại /decisions để kiểm chứng.`;
    }

    return {
      modelId: meta.id,
      nameVi: meta.nameVi,
      domain: meta.domain,
      totalSamples,
      hitlLabeledCount: labeledRows.length,
      hitlFalsePositivePct,
      avgLatencyMs,
      avgCompletenessPct,
      psi: psiResult.psi,
      psiStatus: psiResult.status,
      overallStatus,
      baselineSource,
      expectedBins: psiResult.expectedBins,
      actualBins: psiResult.actualBins,
      recommendationVi,
    };
  });

  const retrainCount = models.filter((m) => m.overallStatus === 'RETRAIN_REQUIRED').length;
  const warningCount = models.filter((m) => m.overallStatus === 'DRIFT_WARNING').length;

  return {
    engineId: 'AI-9_MLOPS_PSI_DRIFT_WATCHDOG',
    algorithm: 'Population Stability Index (PSI) + HITL Precision Monitor',
    thresholds: { stableBelow: 0.1, warningBelow: 0.25, retrainAtOrAbove: 0.25, fpAlertPct: 30 },
    summary: {
      totalModelsMonitored: models.length,
      stableCount: models.length - retrainCount - warningCount,
      warningCount,
      retrainRequiredCount: retrainCount,
      totalTelemetryAnalyzed: records.length,
    },
    models,
    computedAt: new Date().toISOString(),
  };
}

/**
 * Tổng hợp bức tranh 3 Động cơ AI Chiến lược (AI-7 + AI-8 + AI-9) cho Tab 3 /security-ops
 */
async function getStrategicAiOverview() {
  const [ai7Hotspots, ai8Coverage, ai9Drift] = await Promise.all([
    analyzeSpatioTemporalHotspots(),
    analyzeRescueCoverageGaps(),
    analyzeModelDriftPsi(),
  ]);

  return {
    aiSuiteSummary: {
      totalAiModelsAndEngines: 9,
      edgeInferenceModels: 3, // ML-0, ML-1, ML-2
      backendInferenceModels: 3, // ML-3, ML-4, ML-5
      strategicAnalyticsEngines: 3, // AI-7, AI-8, AI-9
    },
    ai7Hotspots,
    ai8Coverage,
    ai9Drift,
    generatedAt: new Date().toISOString(),
  };
}

module.exports = {
  haversineKm,
  runDbscanGeo,
  analyzeSpatioTemporalHotspots,
  analyzeRescueCoverageGaps,
  computePsi,
  analyzeModelDriftPsi,
  getStrategicAiOverview,
};
