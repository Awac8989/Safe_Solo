const { toIso } = require('../../lib/mongoCore');
const {
  decryptEmergencyMemoPayload,
  encryptEmergencyMemoPayload,
} = require('../../lib/sensitivePayloadCodec');

/**
 * Nhóm 59 P2-5: Tách helper giải mã & chuẩn hóa EmergencyMemo khỏi God File emergencyService.js.
 */
function mapMemo(doc) {
  if (!doc) {
    return null;
  }
  const row = doc.toObject ? doc.toObject() : doc;
  const sensitive = decryptEmergencyMemoPayload(row);
  return {
    id: row._id,
    incidentId: row.incidentId,
    victimId: row.victimId,
    createdAt: toIso(row.createdAt),
    duration: row.duration,
    victimName: sensitive.victimName,
    lat: row.lat,
    lng: row.lng,
    approxAddress: sensitive.approxAddress,
    contentUrl: sensitive.contentUrl,
    transcript: sensitive.transcript,
    isAnonymous: Boolean(row.isAnonymous),
  };
}

function buildEncryptedMemoRecord({ incidentId, userId, duration, lat, lng, victimName, approxAddress, contentUrl, transcript }) {
  return {
    incidentId,
    victimId: userId,
    duration,
    victimName: '',
    lat,
    lng,
    approxAddress: null,
    contentUrl: null,
    transcript: '',
    encryptedPayload: encryptEmergencyMemoPayload({
      incidentId,
      victimName: victimName || '',
      approxAddress: approxAddress || null,
      contentUrl: contentUrl || null,
      transcript: transcript || '',
    }),
    encryptionVersion: 1,
    isAnonymous: true,
  };
}

module.exports = {
  mapMemo,
  buildEncryptedMemoRecord,
};
