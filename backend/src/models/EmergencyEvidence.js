const crypto = require('crypto');
const mongoose = require('mongoose');

const EmergencyEvidenceSchema = new mongoose.Schema(
  {
    _id: { type: String, default: () => crypto.randomUUID() },
    userId: { type: String, required: true, index: true },
    incidentId: { type: String, default: null, index: true },
    triggerSource: {
      type: String,
      enum: [
        'SOS_BUTTON',
        'DURESS_PIN',
        'FALL_DETECTED',
        'SHAKE_SOS',
        'VOICE_KEYWORD',
        'MANUAL',
        'CRITICAL_CARDIAC_ARREST',
        'CRITICAL_TRAUMA_HEMORRHAGE',
        'CRITICAL_COMA_STROKE',
        'CRITICAL_BYPASS',
        'MANUAL_SOS_P1',
        'BLE_MESH_RELAY',
        'BLE_MESH_RELAY_UPLINK',
        'BLACKBOX_FALL',
      ],
      default: 'SOS_BUTTON',
    },
    photoBase64: { type: String, default: null },
    audioBase64: { type: String, default: null },
    photoUrl: { type: String, default: null },
    audioUrl: { type: String, default: null },
    lat: { type: Number, default: null },
    lng: { type: Number, default: null },
    sequenceNumber: { type: Number, default: 1 },
    prevHash: { type: String, default: '0'.repeat(64) },
    evidenceHash: { type: String, default: null, index: true },
    // Nhóm 31: Niêm phong HMAC phía Server & giữ bằng chứng pháp lý (Legal Hold)
    serverHmac: { type: String, default: null },
    sealedAt: { type: Date, default: null },
    legalHold: { type: Boolean, default: false },
    metadata: { type: mongoose.Schema.Types.Mixed, default: {} },
  },
  {
    timestamps: true,
    versionKey: false,
  },
);

module.exports =
  mongoose.models.EmergencyEvidence || mongoose.model('EmergencyEvidence', EmergencyEvidenceSchema);
