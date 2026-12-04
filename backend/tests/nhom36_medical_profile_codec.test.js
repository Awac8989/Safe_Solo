const test = require('node:test');
const assert = require('node:assert/strict');

const {
  buildMedicalPayload,
  buildEncryptedMedicalUpdate,
  decryptMedicalPayload,
} = require('../src/lib/medicalProfileCodec');
const { mapMedicalProfileDoc } = require('../src/lib/mongoCore');

test('Nhóm 36: encrypts & decrypts full hospital-grade medical fields accurately', () => {
  const userId = 'user-nhom36-01';
  const encryptedUpdate = buildEncryptedMedicalUpdate(userId, {
    fullName: 'Nguyễn Thị Lan',
    birthYear: '1988',
    bloodType: 'O-',
    bloodTypeVerified: true,
    gender: 'FEMALE',
    heightCm: 162,
    weightKg: 54.5,
    isPregnantOrNursing: true,
    organDonor: true,
    carriesEpiPen: true,
    implants: ['Máy tạo nhịp tim'],
    structuredAllergies: [
      { name: 'Penicillin / Amoxicillin', category: 'DRUG', severity: 'SEVERE', reaction: 'Khó thở' },
      { name: 'Hải sản (Tôm, cua)', category: 'FOOD', severity: 'MILD', reaction: 'Nổi mẩn' },
    ],
    structuredConditions: ['Tăng huyết áp', 'Hen suyễn'],
    structuredMedications: [
      {
        id: 'med-1',
        name: 'Warfarin',
        dosage: '2.5mg · 1 viên',
        timeHHmm: '20:00',
        times: ['20:00'],
        mealTiming: 'AFTER_MEAL',
        category: 'Chống đông máu',
        isHighRisk: true,
        highRiskReason: 'Thuốc chống đông máu',
      },
    ],
    emergencyPhone: '0909111222',
    preferredHospital: 'Bệnh viện Chợ Rẫy',
    doctorName: 'BS. Trần Minh',
    doctorPhone: '0912345678',
    insuranceProvider: 'BHYT',
    insuranceNumber: 'DN4790123456789',
  });

  // Sensitive fields at top-level document must stay blank (AES-256-GCM encrypted in encryptedProfile)
  assert.equal(encryptedUpdate.fullName, '');
  assert.equal(encryptedUpdate.allergies, '');
  assert.equal(encryptedUpdate.bloodType, 'O-');
  assert.ok(encryptedUpdate.encryptedProfile);

  const mapped = mapMedicalProfileDoc({
    userId,
    ...encryptedUpdate,
    createdAt: new Date('2026-12-01T00:00:00Z'),
    updatedAt: new Date('2026-12-04T00:00:00Z'),
  });

  assert.equal(mapped.fullName, 'Nguyễn Thị Lan');
  assert.equal(mapped.bloodType, 'O-');
  assert.equal(mapped.bloodTypeVerified, true);
  assert.equal(mapped.gender, 'FEMALE');
  assert.equal(mapped.heightCm, 162);
  assert.equal(mapped.weightKg, 54.5);
  assert.equal(mapped.isPregnantOrNursing, true);
  assert.equal(mapped.organDonor, true);
  assert.equal(mapped.carriesEpiPen, true);
  assert.deepEqual(mapped.implants, ['Máy tạo nhịp tim']);
  assert.equal(mapped.structuredAllergies.length, 2);
  assert.equal(mapped.structuredAllergies[0].severity, 'SEVERE');
  assert.equal(mapped.structuredMedications.length, 1);
  assert.equal(mapped.structuredMedications[0].isHighRisk, true);
  assert.equal(mapped.preferredHospital, 'Bệnh viện Chợ Rẫy');
  assert.equal(mapped.doctorName, 'BS. Trần Minh');

  // Auto-derived flat summaries remain populated for Watch 5 / QR / legacy consumers
  assert.match(mapped.allergies, /Penicillin \/ Amoxicillin \(Nặng\)/);
  assert.match(mapped.conditions, /Tăng huyết áp/);
  assert.match(mapped.medications, /Warfarin 2\.5mg/);
});

test('Nhóm 36: decodes legacy medical profile records with safe defaults', () => {
  const legacyDoc = {
    userId: 'user-legacy-01',
    fullName: 'Trần Văn Nam',
    bloodType: 'B+',
    allergies: 'Hải sản',
    conditions: 'Tiểu đường',
    medications: 'Metformin 500mg',
  };

  const payload = decryptMedicalPayload(legacyDoc);
  assert.equal(payload.fullName, 'Trần Văn Nam');
  assert.equal(payload.bloodType, 'B+');
  assert.equal(payload.bloodTypeVerified, false);
  assert.equal(payload.heightCm, null);
  assert.equal(payload.weightKg, null);
  assert.equal(payload.isPregnantOrNursing, false);
  assert.deepEqual(payload.implants, []);
  assert.deepEqual(payload.structuredAllergies, []);
  assert.deepEqual(payload.structuredMedications, []);
});

test('Nhóm 36: sanitizes out-of-range metrics cleanly', () => {
  const normalized = buildMedicalPayload({
    gender: 'INVALID',
    heightCm: 999,
    weightKg: -5,
  });
  assert.equal(normalized.gender, '');
  assert.equal(normalized.heightCm, null);
  assert.equal(normalized.weightKg, null);
});
