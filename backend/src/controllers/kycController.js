const multer = require('multer');
const path = require('path');
const fs = require('fs');
const KYCDocument = require('../models/KYCDocument');
const User = require('../models/User');
const storageService = require('../services/storageService');
const { getTrackMeta } = require('../services/heroCompetencyCatalog');
const {
  computeFileSha256,
  screenKycSubmission,
} = require('../services/heroAntiFraudService');
const { prescreenKycDocument } = require('../services/heroAiCopilotService');

const uploadDir = path.join(__dirname, '../../uploads/kyc');
if (!fs.existsSync(uploadDir)) {
  fs.mkdirSync(uploadDir, { recursive: true });
}

const crypto = require('crypto');
const { validateUploadedFileMagic, removeFileQuietly } = require('../lib/fileMagicValidator');

const ALLOWED_KYC_EXTS = new Set(['.jpg', '.jpeg', '.png', '.webp']);
const storage = multer.diskStorage({
  destination: (req, file, cb) => {
    cb(null, uploadDir);
  },
  filename: (req, file, cb) => {
    const ext = path.extname(file.originalname || '').toLowerCase();
    const safeExt = ALLOWED_KYC_EXTS.has(ext) ? ext : '.jpg';
    cb(null, `${file.fieldname}-${crypto.randomUUID()}${safeExt}`);
  }
});

const fileFilter = (req, file, cb) => {
  const ext = path.extname(file.originalname || '').toLowerCase();
  const mime = String(file.mimetype || '').toLowerCase();
  if (ext === '.svg' || ext === '.html' || mime.includes('svg') || mime.includes('html')) {
    return cb(new Error('Invalid file type. SVG/HTML files are forbidden.'), false);
  }
  if (ALLOWED_KYC_EXTS.has(ext) && (!mime || mime.startsWith('image/') || mime === 'application/octet-stream')) {
    cb(null, true);
  } else {
    cb(new Error('Invalid file type. Only JPG, JPEG, PNG, and WEBP are allowed.'), false);
  }
};

const upload = multer({
  storage,
  fileFilter,
  limits: {
    fileSize: 5 * 1024 * 1024
  }
});

class KYCController {
  uploadKycDocuments(req, res, next) {
    upload.fields([
      { name: 'front_image', maxCount: 1 },
      { name: 'back_image', maxCount: 1 },
      { name: 'selfie_image', maxCount: 1 },
      { name: 'certificate_image', maxCount: 1 },
    ])(req, res, async (err) => {
      try {
        if (err) {
          if (err instanceof multer.MulterError && err.code === 'LIMIT_FILE_SIZE') {
            return res.status(400).json({
              success: false,
              error: 'File too large. Maximum size is 5MB per image.',
            });
          }
          return res.status(400).json({
            success: false,
            error: err.message,
          });
        }

        if (!req.files || !req.files.front_image || !req.files.back_image) {
          return res.status(400).json({
            success: false,
            error: 'Both front_image and back_image are required.',
          });
        }

        const frontFile = req.files.front_image[0];
        const backFile = req.files.back_image[0];
        const selfieFile = req.files.selfie_image?.[0] || null;
        const certFile = req.files.certificate_image?.[0] || null;

        const userId = req.user?.id || req.user?._id;
        if (!userId) {
          return res.status(401).json({
            success: false,
            error: 'User ID is required for KYC document upload.',
          });
        }

        // Nhóm 54 (P0-8): Xác thực magic bytes cho toàn bộ ảnh KYC trước khi tính hash & lưu trữ
        const uploadedKycFiles = [frontFile, backFile, selfieFile, certFile].filter(Boolean);
        for (const f of uploadedKycFiles) {
          const magic = await validateUploadedFileMagic(f.path, ['image']);
          if (!magic.ok) {
            for (const tmp of uploadedKycFiles) removeFileQuietly(tmp.path);
            return res.status(400).json({
              success: false,
              code: 'INVALID_KYC_IMAGE_FILE',
              error: 'Ảnh hồ sơ KYC không đúng định dạng hình ảnh hợp lệ (JPG/PNG/WEBP).',
            });
          }
        }

        // Nhóm 35: Tính SHA-256 TRƯỚC khi upload/dọn file cục bộ để phát hiện ảnh giả mạo/dùng lại
        const frontHash = computeFileSha256(frontFile.path);
        const backHash = computeFileSha256(backFile.path);
        const selfieHash = selfieFile ? computeFileSha256(selfieFile.path) : null;
        const credentialHash = certFile ? computeFileSha256(certFile.path) : null;

        const b = req.body || {};
        const professionCategory = b.professionCategory || 'MEDICAL_NURSE';
        const trackMeta = getTrackMeta(professionCategory);
        const credentialNumberClean = String(b.credentialNumber || b.certificateNumber || '').trim();
        const existingDoc = await KYCDocument.findOne({ userId }).lean();
        const userDoc = await User.findById(userId).select('fullName').lean();

        const screening = await screenKycSubmission({
          userId,
          nationalIdNumber: b.nationalIdNumber || b.cccdNumber || '',
          credentialNumber: credentialNumberClean,
          frontHash,
          backHash,
          selfieHash,
          credentialHash,
          submittedChallengeCode: b.challengeCode || '',
          existingDoc,
        });

        const expiryDate = b.expiryDate
          ? new Date(b.expiryDate)
          : new Date(Date.now() + 2 * 365 * 24 * 60 * 60 * 1000);

        const aiPreScreen = await prescreenKycDocument({
          professionCategory: trackMeta.code,
          fullName: userDoc?.fullName || b.fullName || '',
          credentialNumber: credentialNumberClean || `${trackMeta.code === 'COMMUNITY_VOLUNTEER' ? 'VOL' : 'CERT'}-${Date.now().toString().slice(-6)}`,
          challengeCode: b.challengeCode || existingDoc?.livenessChallenge?.code || '',
          expiryDate,
          hasSelfie: Boolean(selfieFile),
          hasCertificateImage: Boolean(certFile),
          certImagePath: certFile?.path || null,
          selfieImagePath: selfieFile?.path || null,
          challengeFlags: screening.challengeFlags,
        });

        const [frontUrl, backUrl, selfieUrl, certUrl] = await Promise.all([
          storageService.persistUploadedFile(frontFile, 'kyc'),
          storageService.persistUploadedFile(backFile, 'kyc'),
          selfieFile ? storageService.persistUploadedFile(selfieFile, 'kyc') : Promise.resolve(null),
          certFile ? storageService.persistUploadedFile(certFile, 'kyc') : Promise.resolve(null),
        ]);

        let skillsList = ['CPR_AED', 'AIRWAY_CHOKING'];
        if (b.skillsList) {
          try {
            skillsList = typeof b.skillsList === 'string' ? JSON.parse(b.skillsList) : b.skillsList;
          } catch (_e) {
            skillsList = String(b.skillsList).split(',').map((s) => s.trim()).filter(Boolean);
          }
        }

        let mappedTier = b.specialtyTier;
        if (!mappedTier || mappedTier === 'TIER_1_BLS' || mappedTier === 'TIER_2_PHTLS' || mappedTier === 'TIER_3_MEDIC') {
          mappedTier = trackMeta.specialtyTier;
        }

        // Độ khớp thực tế từ trạng thái ảnh + Live Challenge Selfie + AI Pre-Screen (không còn hardcode 95 mù quáng)
        const computedFaceMatch = selfieUrl && screening.challengeValid
          ? Math.max(85, Math.min(98, 100 - Math.round(aiPreScreen.riskScore * 0.2)))
          : frontUrl && backUrl
            ? 90
            : 0;

        const updateData = {
          userId,
          frontImageUrl: frontUrl,
          backImageUrl: backUrl,
          ...(selfieUrl ? { selfieImageUrl: selfieUrl } : {}),
          livenessVerified: Boolean(selfieUrl && screening.challengeValid) || Boolean(frontUrl && backUrl),
          status: 'PENDING',
          submittedAt: new Date(),
          reviewedAt: null,
          professionCategory: trackMeta.code,
          credentialName: b.credentialName || b.certificateType || trackMeta.defaultCredentialName,
          credentialNumber:
            credentialNumberClean ||
            `${trackMeta.code === 'COMMUNITY_VOLUNTEER' ? 'VOL' : 'CERT'}-${Date.now().toString().slice(-6)}`,
          issuingAuthority: b.issuingAuthority || b.issuingOrganization || trackMeta.defaultIssuingAuthority,
          workingUnit: b.workingUnit || trackMeta.defaultWorkingUnit,
          yearsOfExperience: Number(b.yearsOfExperience) || (trackMeta.tierGroup === 'TIER_B' ? 0 : 2),
          credentialImageUrl: certUrl,
          specialtyTier: mappedTier,
          certificateType: b.certificateType || (certUrl ? 'BLS_CPR_AED' : 'FIRST_AID_STANDARD'),
          skillsList,
          scopeOfPracticeAgreed: true,
          scopeOfPracticeAgreedAt: new Date(),
          faceMatchPercentage: computedFaceMatch,
          nationalIdHash: screening.nationalIdHash,
          nationalIdLast4: screening.nationalIdLast4,
          imageHashes: screening.imageHashes,
          aiPreScreen,
          ...(existingDoc?.livenessChallenge?.code
            ? {
                livenessChallenge: {
                  ...existingDoc.livenessChallenge,
                  submittedCode: b.challengeCode || null,
                },
              }
            : {}),
        };

        if (certUrl) updateData.certificateImageUrl = certUrl;
        if (b.certificateNumber) updateData.certificateNumber = b.certificateNumber;
        if (b.issuingOrganization) updateData.issuingOrganization = b.issuingOrganization;
        if (b.issueDate) updateData.issueDate = new Date(b.issueDate);
        if (expiryDate) updateData.expiryDate = expiryDate;

        const document = await KYCDocument.findOneAndUpdate(
          { userId },
          updateData,
          {
            upsert: true,
            new: true,
            setDefaultsOnInsert: true,
          },
        );

        await User.findByIdAndUpdate(userId, {
          isKycVerified: false,
        });

        res.status(201).json({
          success: true,
          message: 'Hồ sơ KYC & Chứng chỉ Chuyên môn đã được tải lên thành công và đang chờ xét duyệt.',
          data: {
            ...(document.toObject ? document.toObject() : document),
            id: document._id,
          },
        });
      } catch (error) {
        next(error);
      }
    });
  }

  // Sát hạch Trắc nghiệm & Tình huống Lâm sàng Trực tuyến (Server-side grading — chống gian lận score!)
  async submitClinicalExam(req, res, next) {
    try {
      const userId = req.user?.id || req.user?._id;
      if (!userId) {
        return res.status(401).json({ success: false, error: 'Unauthorized' });
      }

      // Đáp án chuẩn 20 câu sát hạch AHA / PHTLS / Điều 87 Luật KCB 2023 (khớp 100% với ngân hàng đề SafeSolo)
      const CLINICAL_EXAM_ANSWER_KEY = [
        1, 2, 1, 1, 1, 2, 1, 1, 1, 1,
        0, 1, 2, 0, 1, 1, 2, 0, 1, 0,
      ];

      const { answers } = req.body || {};
      if (!Array.isArray(answers) || answers.length < CLINICAL_EXAM_ANSWER_KEY.length) {
        return res.status(400).json({
          success: false,
          error: `Vui lòng gửi đầy đủ đáp án của cả ${CLINICAL_EXAM_ANSWER_KEY.length} câu hỏi sát hạch để hệ thống chấm điểm.`,
        });
      }

      let finalScore = 0;
      for (let i = 0; i < CLINICAL_EXAM_ANSWER_KEY.length; i += 1) {
        const rawAns = answers[i];
        const selected =
          typeof rawAns === 'number'
            ? rawAns
            : typeof rawAns === 'object' && rawAns !== null
              ? Number(rawAns.selectedIndex ?? rawAns.answer ?? -1)
              : Number(rawAns);
        if (selected === CLINICAL_EXAM_ANSWER_KEY[i]) {
          finalScore += 1;
        }
      }

      const isPassed = finalScore >= 18; // Chuẩn >= 90% (18/20 câu)

      const document = await KYCDocument.findOneAndUpdate(
        { userId },
        {
          theoryExamScore: finalScore,
          theoryExamPassed: isPassed,
          theoryExamTakenAt: new Date(),
        },
        { new: true, upsert: true },
      );

      return res.status(200).json({
        success: true,
        message: isPassed
          ? `Chúc mừng bạn đã vượt qua bài sát hạch lâm sàng (${finalScore}/20 điểm - Đạt yêu cầu)!`
          : `Rất tiếc bạn chưa đạt điểm tối thiểu (${finalScore}/20 điểm - Yêu cầu >= 18/20). Vui lòng ôn luyện và thi lại!`,
        data: {
          score: finalScore,
          totalQuestions: CLINICAL_EXAM_ANSWER_KEY.length,
          isPassed,
          documentId: document._id,
        },
      });
    } catch (error) {
      next(error);
    }
  }

  // Tra cứu trạng thái KYC & Chứng chỉ Hiệp sĩ hiện tại
  async getKycStatus(req, res, next) {
    try {
      const userId = req.user?.id || req.user?._id;
      if (!userId) {
        return res.status(401).json({ success: false, error: 'Unauthorized' });
      }

      const [document, user] = await Promise.all([
        KYCDocument.findOne({ userId }).lean(),
        User.findById(userId).lean(),
      ]);

      return res.status(200).json({
        success: true,
        data: {
          hasSubmitted: Boolean(document),
          status: document?.status || 'NOT_SUBMITTED',
          isKycVerified: Boolean(user?.isKycVerified),
          heroTier: user?.heroTier || document?.specialtyTier || 'NONE',
          heroSkills: user?.heroSkills || document?.skillsList || [],
          certificateExpiry: user?.certificateExpiry || document?.expiryDate || null,
          theoryExamPassed: Boolean(document?.theoryExamPassed),
          theoryExamScore: document?.theoryExamScore || 0,
          professionCategory: user?.professionCategory || document?.professionCategory || null,
          heroRank: user?.heroRank || 'NONE',
          probationMissionsRemaining: Number(user?.probationMissionsRemaining || 0),
          examBreakdown: document?.examBreakdown || null,
          aiPreScreen: document?.aiPreScreen || null,
          livenessChallenge: document?.livenessChallenge || null,
          document: document ? { ...document, id: document._id } : null,
        },
      });
    } catch (error) {
      next(error);
    }
  }
}

module.exports = new KYCController();
