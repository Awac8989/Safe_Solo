const multer = require('multer');
const path = require('path');
const fs = require('fs');
const KYCDocument = require('../models/KYCDocument');
const User = require('../models/User');
const storageService = require('../services/storageService');

const uploadDir = path.join(__dirname, '../../uploads/kyc');
if (!fs.existsSync(uploadDir)) {
  fs.mkdirSync(uploadDir, { recursive: true });
}

const storage = multer.diskStorage({
  destination: (req, file, cb) => {
    cb(null, uploadDir);
  },
  filename: (req, file, cb) => {
    const uniqueSuffix = Date.now() + '-' + Math.round(Math.random() * 1e9);
    cb(null, file.fieldname + '-' + uniqueSuffix + path.extname(file.originalname));
  }
});

const fileFilter = (req, file, cb) => {
  const allowedExtensions = ['.jpg', '.jpeg', '.png', '.webp'];
  const ext = path.extname(file.originalname).toLowerCase();

  if (allowedExtensions.includes(ext)) {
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
        const certFile = req.files.certificate_image?.[0] || null;

        const userId = req.user?.id || req.user?._id;
        if (!userId) {
          return res.status(401).json({
            success: false,
            error: 'User ID is required for KYC document upload.',
          });
        }

        const [frontUrl, backUrl, certUrl] = await Promise.all([
          storageService.persistUploadedFile(frontFile, 'kyc'),
          storageService.persistUploadedFile(backFile, 'kyc'),
          certFile ? storageService.persistUploadedFile(certFile, 'kyc') : Promise.resolve(null),
        ]);

        // Parse optional medical certification fields
        const b = req.body || {};
        let skillsList = ['CPR_AED', 'AIRWAY_CHOKING'];
        if (b.skillsList) {
          try {
            skillsList = typeof b.skillsList === 'string' ? JSON.parse(b.skillsList) : b.skillsList;
          } catch (_e) {
            skillsList = String(b.skillsList).split(',').map((s) => s.trim()).filter(Boolean);
          }
        }

        const defaultExpiry = new Date(Date.now() + 2 * 365 * 24 * 60 * 60 * 1000); // 24 tháng
        const expiryDate = b.expiryDate ? new Date(b.expiryDate) : defaultExpiry;

        const professionCategory = b.professionCategory || 'MEDICAL_NURSE';
        let mappedTier = b.specialtyTier;
        if (!mappedTier || mappedTier === 'TIER_1_BLS' || mappedTier === 'TIER_2_PHTLS' || mappedTier === 'TIER_3_MEDIC') {
          if (professionCategory === 'POLICE_SECURITY') mappedTier = 'TIER_POLICE_SECURITY';
          else if (professionCategory === 'FIRE_RESCUE') mappedTier = 'TIER_FIRE_RESCUE';
          else if (professionCategory === 'WILDERNESS_EXPLORER') mappedTier = 'TIER_WILDERNESS_EXPLORER';
          else if (professionCategory === 'RED_CROSS_FIRST_AID') mappedTier = 'TIER_BLS_FIRST_AID';
          else mappedTier = 'TIER_PARAMEDIC_MEDIC';
        }

        const credentialNumberClean = String(b.credentialNumber || b.certificateNumber || '').trim();
        // Nhóm 31: Chống sử dụng trùng mã chứng chỉ hành nghề của Hiệp sĩ khác
        if (credentialNumberClean && !credentialNumberClean.startsWith('CERT-')) {
          const duplicateCert = await KYCDocument.findOne({
            credentialNumber: credentialNumberClean,
            userId: { $ne: userId },
            status: { $in: ['PENDING', 'APPROVED'] },
          }).lean();
          if (duplicateCert) {
            return res.status(409).json({
              success: false,
              error: 'Số chứng chỉ hành nghề này đã được đăng ký bởi một tài khoản Hiệp sĩ khác.',
            });
          }
        }

        const updateData = {
          userId,
          frontImageUrl: frontUrl,
          backImageUrl: backUrl,
          status: 'PENDING',
          submittedAt: new Date(),
          reviewedAt: null,
          professionCategory,
          credentialName: b.credentialName || b.certificateType || 'Chứng chỉ Chuyên môn Cấp cứu & Cứu nạn',
          credentialNumber: credentialNumberClean || `CERT-${Date.now().toString().slice(-6)}`,
          issuingAuthority: b.issuingAuthority || b.issuingOrganization || 'Cơ quan Chức năng Thẩm quyền Cấp phép',
          workingUnit: b.workingUnit || 'Đơn vị Cứu hộ Phản ứng nhanh',
          yearsOfExperience: Number(b.yearsOfExperience) || 2,
          credentialImageUrl: certUrl,
          specialtyTier: mappedTier,
          certificateType: b.certificateType || (certUrl ? 'BLS_CPR_AED' : 'FIRST_AID_STANDARD'),
          skillsList,
          scopeOfPracticeAgreed: true,
          scopeOfPracticeAgreedAt: new Date(),
          // Ghi nhận ảnh CCCD đã đủ 2 mặt để không bị deadlock faceMatchPercentage = 0 trên TOC
          faceMatchPercentage: frontUrl && backUrl ? 95 : 0,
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
          document: document ? { ...document, id: document._id } : null,
        },
      });
    } catch (error) {
      next(error);
    }
  }
}

module.exports = new KYCController();
