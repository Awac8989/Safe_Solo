# Báo cáo Thực nghiệm & Đối chiếu Đa Mô hình Học máy — Hệ sinh thái SafeSolo (Nhóm 37)

> Sinh tự động từ pipeline tái lập `scripts/ml/train_all_safesolo_ml.py` (Seed = `42`, chia Train/Val/Test `60/20/20` **trước khi fit Scaler/Imputer**, kèm 5-Fold CV & 95% Bootstrap CI).

## 1. Bảng Tổng hợp 6 Mô hình Học máy Đang Vận hành trong SafeSolo

| Mã | Tên Cơ chế Nghiệp vụ | Hướng ML | Nơi chạy | Chỉ số Chính (Tập Test) | So với Ngưỡng cũ / Baseline |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **ML-0** | Giám sát Bất thường Nhịp tim / SpO2 + IMU | Binary Neural Net | Edge (`.tflite`, 2176 B) | F1 = **0.9983**, ROC-AUC = **1.0** | Nền tảng sinh tồn cơ bản |
| **ML-1** | Phân loại Vận động & Té ngã 5 Lớp | Multi-Class Neural Net | Edge (`.tflite`, 5308 B) | Macro-F1 = **0.982** (95% CI: `[0.9752, 0.9877]`), Stroke Recall = **1.0** | Lọc rơi máy/ngồi mạnh, bắt ngã mềm |
| **ML-2** | Phát hiện Bất thường Hành trình Hộ tống | Contextual Anomaly Net | Edge (`.tflite`, 3492 B) | F1 = **0.975**, PR-AUC = **0.9748**, FAR = **0.025** | Giảm FAR từ **0.6093** → **0.025** |
| **ML-3** | Học Thói quen & Cảnh báo Suy giảm 7 ngày | K-Means + Drift Classifier | Backend Node.js | Silhouette (k=3) = **0.673** · Drift F1 = **0.8275** | Phát hiện suy giảm âm thầm 24–48h sớm |
| **ML-4** | Dự đoán ETA Cứu hộ & Xếp hạng Hiệp sĩ | Regression + Ranking | Backend Node.js | ETA MAE = **1.424 phút** ($R^2$=0.9794) · Ranker NDCG@3 = **0.8432** | Giảm sai số ETA từ **10.608p** → **1.424p** |
| **ML-5** | Chấm điểm Nghi bẫy & Gian lận SOS (XAI) | Hybrid Fraud Classifier | Backend Node.js | F1 = **0.973**, PR-AUC = **0.9685**, Recall = **0.9787** | Tăng F1 từ Rule **0.5757** → **0.973** |

## 2. Kết quả Đối chiếu Đa Thuật toán

### ML-1: Phân loại Té ngã & Vận động 5 Lớp (12 đặc trưng, 15% thiếu Watch Vitals)
| Mô hình | Accuracy | Macro-F1 | Recall Ngã mềm Đột quỵ | Latency (µs/mẫu) |
| :--- | :---: | :---: | :---: | :---: |
| Majority Baseline | 0.2 | 0.0667 | 0.0 | 1.0 |
| Logistic Regression | 0.98 | 0.98 | 1.0 | 17.94 |
| Random Forest (90 trees) | 0.9927 | 0.9927 | 1.0 | 18.36 |
| Gradient Boosting | 0.9933 | 0.9933 | 1.0 | 3.6 |
| Edge TinyML MLP (TFLite v3 — Selected) | 0.982 | 0.982 | 1.0 | 0.37 |

### ML-2: Phát hiện Bất thường Hành trình Hộ tống (10 đặc trưng ngữ cảnh)
| Mô hình | F1-Score | PR-AUC | Tỷ lệ Báo giả Ban ngày (FAR) |
| :--- | :---: | :---: | :---: |
| Legacy Threshold (>300m or >180s) | 0.7405 | 0.6029 | 0.6093 |
| Isolation Forest (Unsupervised) | 0.8 | 0.9697 | 0.4791 |
| Logistic Regression | 0.9699 | 0.9745 | 0.025 |
| Random Forest (80 trees) | 0.9759 | 0.9707 | 0.025 |
| Edge TinyML MLP (TFLite v3 — Selected) | 0.975 | 0.9748 | 0.025 |

### ML-4A: Hồi quy Dự đoán Thời gian Tới Hiện trường (ETA)
| Mô hình | MAE (phút) | RMSE (phút) | $R^2$ |
| :--- | :---: | :---: | :---: |
| Fixed-Speed Baseline (20 km/h) | 10.608 | 16.069 | 0.3077 |
| Ridge Regression | 3.649 | 5.594 | 0.9161 |
| Random Forest Regressor | 1.247 | 2.205 | 0.987 |
| Gradient Boosting Regressor | 1.201 | 1.905 | 0.9903 |
| Nonlinear ETA MLP (Selected) | 1.424 | 2.769 | 0.9794 |

### ML-5: Chấm điểm Nghi bẫy & Gian lận SOS Giải thích được (XAI)
| Mô hình | F1-Score | PR-AUC | ROC-AUC |
| :--- | :---: | :---: | :---: |
| Handcrafted Rule Baseline | 0.5757 | 0.8118 | 0.8656 |
| Logistic Regression (XAI Linear) | 0.9659 | 0.9704 | 0.9853 |
| Random Forest (80 trees) | 0.9788 | 0.9644 | 0.9832 |
| Gradient Boosting | 0.9754 | 0.9669 | 0.9849 |
| Hybrid Ambush & Fraud MLP + XAI (Selected) | 0.973 | 0.9685 | 0.9872 |
