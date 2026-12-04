const { decryptJson, encryptJson } = require('./securityCrypto');

function normalizePositiveNumber(value, min, max) {
  if (value === null || value === undefined || value === '') return null;
  const num = Number(value);
  if (!Number.isFinite(num) || num < min || num > max) return null;
  return Math.round(num * 10) / 10;
}

function normalizeStringList(list, maxItems = 24, maxLen = 80) {
  if (!Array.isArray(list)) return [];
  return list
    .map((item) => String(item || '').trim().slice(0, maxLen))
    .filter(Boolean)
    .slice(0, maxItems);
}

function normalizeStructuredAllergies(list) {
  if (!Array.isArray(list)) return [];
  const validCategories = new Set(['DRUG', 'FOOD', 'OTHER']);
  const validSeverities = new Set(['MILD', 'MODERATE', 'SEVERE']);
  return list
    .slice(0, 24)
    .map((item) => {
      if (typeof item === 'string') {
        const name = item.trim().slice(0, 80);
        return name ? { name, category: 'DRUG', severity: 'MODERATE', reaction: '' } : null;
      }
      const name = String(item?.name || '').trim().slice(0, 80);
      if (!name) return null;
      const cat = String(item?.category || 'DRUG').toUpperCase();
      const sev = String(item?.severity || 'MODERATE').toUpperCase();
      return {
        name,
        category: validCategories.has(cat) ? cat : 'OTHER',
        severity: validSeverities.has(sev) ? sev : 'MODERATE',
        reaction: String(item?.reaction || '').trim().slice(0, 120),
      };
    })
    .filter(Boolean);
}

function normalizeStructuredMedications(list) {
  if (!Array.isArray(list)) return [];
  return list
    .slice(0, 20)
    .map((item) => {
      const name = String(item?.name || '').trim().slice(0, 80);
      if (!name) return null;
      const rawTimes = Array.isArray(item?.times)
        ? item.times
            .map((t) => String(t || '').trim())
            .filter((t) => /^([01]\d|2[0-3]):([0-5]\d)$/.test(t))
            .slice(0, 4)
        : [];
      const fallbackTime = /^([01]\d|2[0-3]):([0-5]\d)$/.test(String(item?.timeHHmm || '').trim())
        ? String(item.timeHHmm).trim()
        : rawTimes[0] || '08:00';
      return {
        id: String(item?.id || '').trim().slice(0, 64),
        name,
        dosage: String(item?.dosage || '').trim().slice(0, 60),
        timeHHmm: fallbackTime,
        times: rawTimes.length > 0 ? rawTimes : [fallbackTime],
        mealTiming: String(item?.mealTiming || 'ANYTIME').trim().toUpperCase().slice(0, 24),
        category: String(item?.category || '').trim().slice(0, 48),
        notes: String(item?.notes || '').trim().slice(0, 140),
        isHighRisk: Boolean(item?.isHighRisk),
        highRiskReason: String(item?.highRiskReason || '').trim().slice(0, 120),
      };
    })
    .filter(Boolean);
}

function buildMedicalPayload(input = {}) {
  const structuredAllergies = normalizeStructuredAllergies(input.structuredAllergies);
  const structuredConditions = normalizeStringList(input.structuredConditions, 24, 80);
  const structuredMedications = normalizeStructuredMedications(input.structuredMedications);
  const implants = normalizeStringList(input.implants, 12, 80);
  const rawGender = String(input.gender || '').trim().toUpperCase();
  const gender = ['MALE', 'FEMALE', 'OTHER'].includes(rawGender) ? rawGender : '';

  const flatAllergies =
    String(input.allergies || '').trim() ||
    structuredAllergies
      .map((a) => (a.severity === 'SEVERE' ? `${a.name} (Nặng)` : a.name))
      .join(', ');
  const flatConditions =
    String(input.conditions || '').trim() || structuredConditions.join(', ');
  const flatMedications =
    String(input.medications || '').trim() ||
    structuredMedications
      .map((m) => [m.name, m.dosage].filter(Boolean).join(' '))
      .join(', ');

  return {
    fullName: String(input.fullName || '').trim(),
    birthYear: String(input.birthYear || '').trim(),
    citizenId: String(input.citizenId || '').trim(),
    permanentAddress: String(input.permanentAddress || '').trim(),
    bloodType: String(input.bloodType || '').trim(),
    bloodTypeVerified: Boolean(input.bloodTypeVerified),
    gender,
    heightCm: normalizePositiveNumber(input.heightCm, 40, 250),
    weightKg: normalizePositiveNumber(input.weightKg, 2, 300),
    isPregnantOrNursing: Boolean(input.isPregnantOrNursing),
    organDonor: Boolean(input.organDonor),
    carriesEpiPen: Boolean(input.carriesEpiPen),
    implants,
    allergies: flatAllergies,
    conditions: flatConditions,
    medications: flatMedications,
    structuredAllergies,
    structuredConditions,
    structuredMedications,
    emergencyPhone: String(input.emergencyPhone || '').trim(),
    insuranceProvider: String(input.insuranceProvider || '').trim(),
    insuranceNumber: String(input.insuranceNumber || '').trim(),
    doctorName: String(input.doctorName || '').trim().slice(0, 80),
    doctorPhone: String(input.doctorPhone || '').trim().slice(0, 32),
    preferredHospital: String(input.preferredHospital || '').trim().slice(0, 120),
    allergiesList: Array.isArray(input.allergiesList) ? input.allergiesList : [],
    medicationsList: Array.isArray(input.medicationsList) ? input.medicationsList : [],
    medicalConditions: Array.isArray(input.medicalConditions) ? input.medicalConditions : [],
    emergencyContact: input.emergencyContact || null,
    insuranceInfo: input.insuranceInfo || null,
    doctor: input.doctor || null,
    qrCodeValue: String(input.qrCodeValue || '').trim(),
  };
}

function encryptMedicalPayload(userId, payload) {
  return encryptJson(buildMedicalPayload(payload), `medical:${userId}`);
}

function decryptMedicalPayload(doc) {
  if (!doc) {
    return null;
  }

  const row = doc.toObject ? doc.toObject() : doc;
  const legacy = buildMedicalPayload({
    fullName: row.fullName,
    birthYear: row.birthYear,
    bloodType: row.bloodType,
    allergies: row.allergies,
    conditions: row.conditions,
    medications: row.medications,
    emergencyPhone: row.emergencyPhone,
    insuranceProvider: row.insuranceProvider,
    insuranceNumber: row.insuranceNumber,
    allergiesList: row.allergiesList,
    medicationsList: row.medicationsList,
    medicalConditions: row.medicalConditions,
    emergencyContact: row.emergencyContact,
    insuranceInfo: row.insuranceInfo,
    doctor: row.doctor,
    qrCodeValue: row.qrCodeValue,
  });

  if (!row.encryptedProfile) {
    return legacy;
  }

  try {
    const decrypted = decryptJson(row.encryptedProfile, `medical:${row.userId}`);
    return {
      ...legacy,
      ...buildMedicalPayload(decrypted || {}),
    };
  } catch (_error) {
    return legacy;
  }
}

function buildEncryptedMedicalUpdate(userId, payload) {
  const normalized = buildMedicalPayload(payload);
  return {
    bloodType: normalized.bloodType,
    encryptedProfile: encryptMedicalPayload(userId, normalized),
    encryptionVersion: 1,
    fullName: '',
    birthYear: '',
    allergies: '',
    conditions: '',
    medications: '',
    emergencyPhone: '',
    insuranceProvider: '',
    insuranceNumber: '',
    allergiesList: [],
    medicationsList: [],
    medicalConditions: [],
    emergencyContact: null,
    insuranceInfo: null,
    doctor: null,
    qrCodeValue: '',
  };
}

module.exports = {
  buildMedicalPayload,
  decryptMedicalPayload,
  encryptMedicalPayload,
  buildEncryptedMedicalUpdate,
};
