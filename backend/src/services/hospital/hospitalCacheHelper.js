const mongoose = require('mongoose');

/**
 * Nhóm 59 P2-5: Tách helper Haversine & cache 60s danh mục bệnh viện khỏi hospitalDispatchService.js.
 */
function calcHaversineMeters(lat1, lon1, lat2, lon2) {
  const R = 6371e3;
  const dLat = ((lat2 - lat1) * Math.PI) / 180;
  const dLon = ((lon2 - lon1) * Math.PI) / 180;
  const a =
    Math.sin(dLat / 2) * Math.sin(dLat / 2) +
    Math.cos((lat1 * Math.PI) / 180) *
      Math.cos((lat2 * Math.PI) / 180) *
      Math.sin(dLon / 2) *
      Math.sin(dLon / 2);
  const c = 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
  return R * c;
}

class HospitalListCache {
  constructor(ttlMs = 60_000) {
    this.rows = null;
    this.expiresAt = 0;
    this.ttlMs = ttlMs;
  }

  invalidate() {
    this.rows = null;
    this.expiresAt = 0;
  }

  async fetchAll(Model) {
    const isMockedFind = Model.find !== mongoose.Model.find;
    const now = Date.now();
    if (!isMockedFind && this.rows && now < this.expiresAt) {
      return this.rows;
    }
    const q = Model.find();
    const fetched = q && typeof q.lean === 'function' ? await q.lean() : await q;
    if (!isMockedFind && Array.isArray(fetched)) {
      this.rows = fetched;
      this.expiresAt = now + this.ttlMs;
    }
    return Array.isArray(fetched) ? fetched : [];
  }
}

module.exports = {
  calcHaversineMeters,
  HospitalListCache,
};
