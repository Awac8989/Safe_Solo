import { useState } from "react";
import { useQuery } from "@tanstack/react-query";
import {
  FileText,
  Printer,
  Copy,
  Check,
  X,
  ShieldCheck,
  Clock,
  HeartPulse,
  Activity,
  User,
  MapPin,
  Lock,
} from "lucide-react";
import { fetchIncidentDossier, verifySbarHandoffPublic, type IncidentDossier } from "@/lib/api";

interface IncidentDossierModalProps {
  incidentId: string;
  onClose: () => void;
}

export function IncidentDossierModal({ incidentId, onClose }: IncidentDossierModalProps) {
  const [copied, setCopied] = useState(false);
  const [sbarVerifyModalOpen, setSbarVerifyModalOpen] = useState(false);
  const [sbarVerifyResult, setSbarVerifyResult] = useState<any>(null);
  const [isVerifyingSbar, setIsVerifyingSbar] = useState(false);

  const handleVerifySbar = async (hash: string) => {
    setIsVerifyingSbar(true);
    try {
      const res = await verifySbarHandoffPublic(hash);
      setSbarVerifyResult(res.data);
      setSbarVerifyModalOpen(true);
    } catch (e: any) {
      alert("Lỗi xác thực hồ sơ SBAR: " + (e.message || e));
    } finally {
      setIsVerifyingSbar(false);
    }
  };

  const dossierQuery = useQuery({
    queryKey: ["incident-dossier", incidentId],
    queryFn: () => fetchIncidentDossier(incidentId),
  });

  const dossier = dossierQuery.data?.data;

  const handleCopyHash = (hash: string) => {
    navigator.clipboard.writeText(hash);
    setCopied(true);
    setTimeout(() => setCopied(false), 2500);
  };

  const handlePrint = () => {
    window.print();
  };

  const handleExportJson = () => {
    if (!dossier) return;
    const blob = new Blob([JSON.stringify(dossier, null, 2)], { type: "application/json;charset=utf-8" });
    const url = URL.createObjectURL(blob);
    const a = document.createElement("a");
    a.href = url;
    a.download = `${dossier.dossierId || `DOS-${incidentId}`}.json`;
    a.click();
    URL.revokeObjectURL(url);
  };

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/80 p-4 backdrop-blur-sm overflow-y-auto">
      <div className="relative w-full max-w-4xl rounded-2xl border border-border bg-card shadow-2xl overflow-hidden my-6">
        {/* Modal Top Action Bar */}
        <div className="sticky top-0 z-20 flex items-center justify-between border-b border-border bg-card/95 px-6 py-3.5 backdrop-blur">
          <div className="flex items-center gap-2">
            <FileText className="h-5 w-5 text-sky-400" />
            <span className="text-sm font-bold tracking-wide">
              Hồ Sơ Bằng Chứng Sự Cố Khẩn Cấp (Legal Incident Dossier)
            </span>
            <span className="rounded bg-sky-500/15 px-2 py-0.5 font-mono text-[11px] font-bold text-sky-400">
              {dossier?.dossierId || `DOS-${incidentId}`}
            </span>
          </div>

          <div className="flex items-center gap-2 no-print">
            <button
              onClick={handleExportJson}
              disabled={!dossier}
              className="inline-flex items-center gap-1.5 rounded-lg border border-sky-500/40 bg-sky-500/15 px-3 py-1.5 text-xs font-semibold text-sky-300 hover:bg-sky-500/25 transition disabled:opacity-40"
            >
              <FileText className="h-3.5 w-3.5" /> Xuất JSON Pháp y
            </button>
            <button
              onClick={handlePrint}
              className="inline-flex items-center gap-1.5 rounded-lg border border-border bg-background px-3 py-1.5 text-xs font-semibold hover:bg-accent transition"
            >
              <Printer className="h-3.5 w-3.5" /> In / Lưu PDF
            </button>
            <button
              onClick={onClose}
              className="rounded-lg p-1.5 text-muted-foreground hover:bg-accent hover:text-foreground transition"
              aria-label="Đóng"
            >
              <X className="h-5 w-5" />
            </button>
          </div>
        </div>

        {/* Dossier Document Body */}
        <div className="p-6 md:p-8 space-y-6 text-foreground bg-background/50 print:bg-white print:text-black">
          {dossierQuery.isLoading ? (
            <div className="p-12 text-center text-sm text-muted-foreground">
              Đang tổng hợp dữ liệu mật mã và hồ sơ bằng chứng...
            </div>
          ) : dossier ? (
            <>
              {/* Document Header */}
              <div className="border-b-2 border-border pb-5 flex flex-col md:flex-row md:items-center md:justify-between gap-4">
                <div>
                  <div className="text-[11px] font-bold uppercase tracking-widest text-sky-500">
                    CỘNG HÒA XÃ HỘI CHỦ NGHĨA VIỆT NAM · SAFESOLO DISPATCH COMMAND
                  </div>
                  <h1 className="text-xl font-black mt-1">
                    BIÊN BẢN ĐIỀU PHỐI & GIÁM SÁT SỰ CỐ KHẨN CẤP
                  </h1>
                  <p className="text-xs text-muted-foreground mt-0.5">
                    Mã lưu trữ điện tử: <strong>{dossier.dossierId}</strong> · Thời gian lập: {new Date(dossier.generatedAt).toLocaleString("vi-VN")}
                  </p>
                </div>

                <div className="rounded-xl border border-sky-500/30 bg-sky-950/20 p-3 text-right">
                  <div className="flex items-center justify-end gap-1 text-[11px] font-bold text-sky-400">
                    <Lock className="h-3.5 w-3.5" /> CHỮ KÝ SỐ SHA-256
                  </div>
                  <div className="mt-1 font-mono text-xs font-semibold text-foreground break-all max-w-xs">
                    {dossier.legalVerificationHash}
                  </div>
                  <button
                    onClick={() => handleCopyHash(dossier.legalVerificationHash)}
                    className="mt-1 inline-flex items-center gap-1 text-[10px] text-sky-400 hover:underline"
                  >
                    {copied ? <Check className="h-3 w-3" /> : <Copy className="h-3 w-3" />}
                    {copied ? "Đã sao chép" : "Sao chép mã hash"}
                  </button>
                </div>
              </div>

              {/* Victim & Emergency Info */}
              <div className="grid gap-4 md:grid-cols-2">
                <div className="rounded-xl border border-border bg-card/60 p-4 space-y-2">
                  <div className="text-xs font-bold uppercase tracking-wider text-muted-foreground flex items-center gap-1.5">
                    <User className="h-3.5 w-3.5 text-sky-400" /> THÔNG TIN NẠN NHÂN
                  </div>
                  <div className="grid grid-cols-2 gap-2 text-xs">
                    <div>
                      <span className="text-muted-foreground">Họ tên:</span>
                      <div className="font-bold">{dossier.victim.name}</div>
                    </div>
                    <div>
                      <span className="text-muted-foreground">Số điện thoại:</span>
                      <div className="font-bold">{dossier.victim.phone || "Không có"}</div>
                    </div>
                    <div>
                      <span className="text-muted-foreground">Nhóm máu:</span>
                      <div className="font-bold text-rose-400">{dossier.victim.bloodType}</div>
                    </div>
                    <div>
                      <span className="text-muted-foreground">Tiền sử dị ứng/bệnh:</span>
                      <div className="font-bold">{dossier.victim.allergies}</div>
                    </div>
                  </div>
                  <div className="text-xs pt-1 border-t border-border/50">
                    <span className="text-muted-foreground">Vị trí xảy ra sự cố:</span>
                    <div className="font-semibold flex items-center gap-1 mt-0.5">
                      <MapPin className="h-3 w-3 text-rose-500" /> {dossier.victim.approxLocation}
                    </div>
                  </div>
                </div>

                {/* Thông số y tế ghi nhận thời điểm sự cố SOS */}
                <div className="rounded-xl border border-border bg-card/60 p-4 space-y-2">
                  <div className="text-xs font-bold uppercase tracking-wider text-muted-foreground flex items-center gap-1.5">
                    <Activity className="h-3.5 w-3.5 text-rose-400" /> THÔNG SỐ Y TẾ THỜI ĐIỂM SỰ CỐ
                  </div>
                  <div className="grid grid-cols-2 gap-2 text-xs">
                    <div>
                      <span className="text-muted-foreground">Nguồn báo cáo:</span>
                      <div className="font-semibold">{dossier.vitalsTelemetry.device || "Ứng dụng SafeSolo"}</div>
                    </div>
                    <div>
                      <span className="text-muted-foreground">Đánh giá:</span>
                      <div className="font-semibold text-amber-400">{dossier.vitalsTelemetry.strokeRisk || "--"}</div>
                    </div>
                    <div>
                      <span className="text-muted-foreground">Nhịp tim (BPM):</span>
                      <div className="font-black text-rose-400 text-sm">
                        {dossier.vitalsTelemetry.heartRate > 0 ? `${dossier.vitalsTelemetry.heartRate} bpm` : "--"}
                      </div>
                    </div>
                    <div>
                      <span className="text-muted-foreground">Nồng độ SpO2:</span>
                      <div className="font-black text-sky-400 text-sm">
                        {dossier.vitalsTelemetry.spo2 > 0 ? `${dossier.vitalsTelemetry.spo2}%` : "--"}
                      </div>
                    </div>
                  </div>
                </div>
              </div>

              {/* Timeline Table */}
              <div className="rounded-xl border border-border bg-card/60 p-4 space-y-2.5">
                <div className="text-xs font-bold uppercase tracking-wider text-muted-foreground flex items-center gap-1.5">
                  <Clock className="h-3.5 w-3.5 text-sky-400" /> NHẬT KÝ DIỄN TIẾN TỪNG GIÂY (CHRONOLOGICAL EVENT LOG)
                </div>
                <div className="space-y-2">
                  {dossier.timeline.map((item, idx) => (
                    <div key={idx} className="flex items-start gap-3 text-xs">
                      <span className="font-mono font-bold text-sky-400 shrink-0 w-20">{item.time}</span>
                      <span className="text-foreground leading-relaxed">{item.event}</span>
                    </div>
                  ))}
                </div>
              </div>

              {/* Assigned Responders */}
              <div className="rounded-xl border border-border bg-card/60 p-4 space-y-2">
                <div className="text-xs font-bold uppercase tracking-wider text-muted-foreground flex items-center gap-1.5">
                  <ShieldCheck className="h-3.5 w-3.5 text-emerald-400" /> HIỆP SĨ ĐƯỢC ĐIỀU ĐỘNG TIẾP CẬN
                </div>
                <div className="grid gap-2 sm:grid-cols-2">
                  {dossier.assignedHeroes.map((hero, idx) => (
                    <div key={idx} className="rounded-lg border border-border bg-background/60 p-2.5 text-xs flex items-center justify-between">
                      <div>
                        <div className="font-bold flex items-center gap-1">
                          {hero.name} <span className="text-[10px] text-emerald-400 bg-emerald-500/10 px-1 rounded">Hiệp sĩ</span>
                        </div>
                        <div className="text-muted-foreground text-[11px]">SĐT: {hero.phone} · Cách: {hero.distance}</div>
                      </div>
                      <div className="text-right">
                        <div className="font-bold text-amber-400">⭐ {hero.trustScore}</div>
                        <div className="text-[10px] text-sky-400">ETA: {hero.eta}</div>
                      </div>
                    </div>
                  ))}
                </div>
              </div>

              {/* Handoff Record & Photo Proof */}
              {dossier.handoffRecord && (
                <div className="rounded-xl border border-emerald-500/30 bg-emerald-950/20 p-4 space-y-3">
                  <div className="flex items-center justify-between">
                    <div className="text-xs font-bold uppercase tracking-wider text-emerald-400 flex items-center gap-1.5">
                      <ShieldCheck className="h-4 w-4 text-emerald-400" /> BIÊN BẢN BÀN GIAO KÍP CẤP CỨU 115 & BẰNG CHỨNG HIỆN TRƯỜNG
                    </div>
                    <span className="rounded bg-emerald-500/20 px-2 py-0.5 text-[10px] font-bold text-emerald-300">
                      GOOD SAMARITAN SHIELD
                    </span>
                  </div>

                  <div className="grid gap-4 md:grid-cols-2">
                    <div className="space-y-2 text-xs">
                      <div className="rounded-lg bg-background/60 p-2.5 border border-border/60">
                        <span className="text-muted-foreground">Xe Cấp cứu tiếp nhận:</span>
                        <div className="font-mono font-bold text-amber-400 text-sm mt-0.5">
                          {dossier.handoffRecord.ambulancePlate}
                        </div>
                      </div>
                      <div className="rounded-lg bg-background/60 p-2.5 border border-border/60">
                        <span className="text-muted-foreground">Bác sĩ kíp tiếp nhận:</span>
                        <div className="font-semibold text-foreground mt-0.5">
                          {dossier.handoffRecord.paramedicName}
                        </div>
                      </div>
                      <div className="rounded-lg bg-background/60 p-2.5 border border-border/60">
                        <span className="text-muted-foreground">Tình trạng bệnh nhân khi bàn giao:</span>
                        <div className="font-medium text-emerald-400 mt-0.5">
                          {dossier.handoffRecord.patientStatusOnTransfer || "Ổn định sau sơ cứu BLS"}
                        </div>
                      </div>
                      <div className="rounded-lg bg-background/60 p-2.5 border border-border/60">
                        <span className="text-muted-foreground">Thời gian bàn giao:</span>
                        <div className="font-mono text-muted-foreground mt-0.5">
                          {new Date(dossier.handoffRecord.handedOverAt).toLocaleString("vi-VN")}
                        </div>
                      </div>
                    </div>

                    {/* Proof Photo Display */}
                    <div className="space-y-1.5">
                      <span className="text-[11px] font-bold text-muted-foreground uppercase">
                        ẢNH CHỤP BẰNG CHỨNG XE 115 / HIỆN TRƯỜNG (CAMERA PROOF):
                      </span>
                      {dossier.handoffRecord.proofImageUrl ? (
                        <div className="relative rounded-lg overflow-hidden border border-emerald-500/40 bg-black/40 group">
                          <img
                            src={dossier.handoffRecord.proofImageUrl}
                            alt="Bằng chứng bàn giao xe 115"
                            className="w-full h-44 object-cover md:object-contain rounded"
                          />
                          <div className="absolute bottom-0 inset-x-0 bg-black/80 p-1.5 text-center text-[10px] font-mono text-emerald-400 border-t border-emerald-500/20">
                            Mã xác thực SHA-256: {dossier.handoffRecord.qrVerificationHash.slice(0, 24)}...
                          </div>
                        </div>
                      ) : (
                        <div className="h-44 rounded-lg border border-dashed border-border flex items-center justify-center text-xs text-muted-foreground bg-background/40">
                          Chưa tải lên ảnh bằng chứng
                        </div>
                      )}
                    </div>
                  </div>

                  <div className="flex flex-wrap items-center justify-between gap-2 rounded-lg bg-background/50 p-2.5 border border-emerald-500/25">
                    <div className="text-[11px] text-muted-foreground">
                      <strong>Ghi chú chuyển tuyến:</strong> {dossier.handoffRecord.notes}
                    </div>
                    {dossier.handoffRecord.qrVerificationHash && (
                      <button
                        type="button"
                        disabled={isVerifyingSbar}
                        onClick={() => handleVerifySbar(dossier.handoffRecord!.qrVerificationHash)}
                        className="inline-flex items-center gap-1.5 rounded-lg border border-emerald-500/40 bg-emerald-500/15 px-3 py-1.5 text-[11px] font-bold text-emerald-300 hover:bg-emerald-500/25 disabled:opacity-50 cursor-pointer"
                      >
                        <ShieldCheck className="h-3.5 w-3.5" />
                        {isVerifyingSbar ? "Đang kiểm tra chữ ký..." : "Xác thực chữ ký SBAR (HMAC-SHA256)"}
                      </button>
                    )}
                  </div>
                  {sbarVerifyModalOpen && sbarVerifyResult && (
                    <div className="rounded-lg border border-emerald-500/40 bg-emerald-950/35 p-3 text-[11px] space-y-1">
                      <div className="flex items-center justify-between font-bold text-emerald-300">
                        <span>
                          {sbarVerifyResult.hmacValid === false
                            ? "⚠️ CẢNH BÁO: CHỮ KÝ HMAC KHÔNG KHỚP"
                            : "✅ CHỮ KÝ SBAR ĐÃ ĐƯỢC XÁC THỰC HỢP LỆ TỪ SERVER"}
                        </span>
                        <button
                          type="button"
                          onClick={() => setSbarVerifyModalOpen(false)}
                          className="text-muted-foreground hover:text-foreground"
                        >
                          <X className="h-3.5 w-3.5" />
                        </button>
                      </div>
                      <div className="font-mono text-[10px] text-slate-300">
                        Mã ca: {sbarVerifyResult.incidentId || incidentId} · Xe 115: {sbarVerifyResult.handoffRecord?.ambulancePlate || dossier.handoffRecord.ambulancePlate}
                      </div>
                    </div>
                  )}
                  <div className="text-[10px] text-sky-400 italic">
                    ⚖️ Căn cứ Điều 87 Luật Khám bệnh, chữa bệnh 2023 & Điều 132 Bộ luật Hình sự: Người tham gia sơ cứu ngoài cơ sở y tế được pháp luật bảo vệ quyền miễn trừ trách nhiệm dân sự khi thực hiện đúng chức năng và khả năng.
                  </div>
                </div>
              )}

              {/* Forensic SHA-256 Evidence Chain */}
              {dossier.evidenceChain && (
                <div
                  data-testid="dossier-evidence-chain"
                  className="p-3.5 rounded-xl border border-emerald-500/30 bg-emerald-500/5 space-y-2.5"
                >
                  <div className="flex flex-wrap items-center justify-between gap-2">
                    <div className="text-xs font-bold uppercase tracking-wider text-emerald-400 flex items-center gap-1.5">
                      <ShieldCheck className="h-4 w-4" />
                      CHUỖI BẰNG CHỨNG PHÁP Y CHỐNG CHỈNH SỬA (SHA-256 HASH CHAIN)
                    </div>
                    <span
                      className={`px-2 py-0.5 rounded-full text-[10px] font-bold border ${
                        dossier.evidenceChain.verified
                          ? "bg-emerald-500/15 border-emerald-500/40 text-emerald-400"
                          : "bg-rose-500/15 border-rose-500/40 text-rose-400"
                      }`}
                    >
                      {dossier.evidenceChain.verified
                        ? `ĐÃ XÁC THỰC TOÀN VẸN (${dossier.evidenceChain.validRecords}/${dossier.evidenceChain.totalRecords})`
                        : `ĐỨT GÃY TẠI #${dossier.evidenceChain.brokenAtSequence ?? "?"}`}
                    </span>
                  </div>

                  {dossier.evidenceChain.items.length === 0 ? (
                    <div className="text-[11px] text-muted-foreground italic">
                      Chưa ghi nhận gói bằng chứng Blackbox/Evidence rời gắn trực tiếp vào ca này (sử dụng con dấu tổng thể SBAR SHA-256).
                    </div>
                  ) : (
                    <div className="space-y-2 max-h-80 overflow-y-auto pr-1">
                      {dossier.evidenceChain.items.map((ev) => (
                        <div
                          key={ev.id}
                          className="rounded-lg border border-border/70 bg-background/60 p-2.5 text-[11px] font-mono space-y-1.5"
                        >
                          <div className="flex items-center justify-between gap-2">
                            <span className="font-bold text-foreground">
                              #{ev.sequenceNumber} · {ev.triggerSource}
                            </span>
                            <span className={ev.hashValid ? "text-emerald-400" : "text-rose-400"}>
                              {ev.hashValid ? "SHA-256 VALID" : "TAMPER DETECTED"}
                              {ev.serverHmac ? " · HMAC SEALED" : ""}
                            </span>
                          </div>
                          <div className="text-[10px] text-muted-foreground truncate">
                            prevHash: {ev.prevHash.slice(0, 18)}... &rarr; hash: {ev.evidenceHash.slice(0, 22)}...
                          </div>
                          {ev.photoUrl && (
                            <div className="pt-1">
                              <img
                                src={ev.photoUrl}
                                alt={`Bằng chứng Hộp đen #${ev.sequenceNumber}`}
                                className="max-h-44 rounded-lg border border-border object-contain bg-black/40"
                              />
                            </div>
                          )}
                          {ev.audioUrl && (
                            <div className="pt-1">
                              <audio controls src={ev.audioUrl} className="w-full h-8" />
                            </div>
                          )}
                          <div className="text-[10px] text-sky-400">
                            {ev.hasPhoto ? "Ảnh hiện trường ✓ " : ""}
                            {ev.hasAudio ? "Ghi âm hiện trường ✓ " : ""}
                            {ev.lat != null && ev.lng != null ? `GPS: ${ev.lat.toFixed(5)}, ${ev.lng.toFixed(5)}` : ""}
                          </div>
                        </div>
                      ))}
                    </div>
                  )}
                </div>
              )}

              {/* Nhóm 31: Chứng nhận Nghĩa hiệp Good Samaritan HMAC-SHA256 */}
              {dossier.goodSamaritanCertificates && dossier.goodSamaritanCertificates.length > 0 && (
                <div className="p-3.5 rounded-xl border border-sky-500/30 bg-sky-500/5 space-y-2">
                  <div className="text-xs font-bold uppercase tracking-wider text-sky-400 flex items-center gap-1.5">
                    <ShieldCheck className="h-4 w-4" />
                    CHỨNG NHẬN NGHĨA HIỆP GOOD SAMARITAN (ĐIỀU 87 LUẬT KCB 2023)
                  </div>
                  <div className="grid gap-2 sm:grid-cols-2">
                    {dossier.goodSamaritanCertificates.map((cert, idx) => (
                      <div key={idx} className="rounded-lg border border-sky-500/25 bg-background/70 p-2.5 text-xs space-y-0.5">
                        <div className="font-mono font-bold text-emerald-400">{cert.certificateCode}</div>
                        <div className="font-semibold text-foreground">{cert.heroName || cert.heroId} · {cert.responderRole || "HERO"}</div>
                        {cert.signatureHash && (
                          <div className="font-mono text-[10px] text-muted-foreground truncate">
                            HMAC: {cert.signatureHash.slice(0, 28)}...
                          </div>
                        )}
                      </div>
                    ))}
                  </div>
                </div>
              )}

              {/* Digital Seal & Signature */}
              <div className="border-t-2 border-border pt-4 flex flex-col md:flex-row items-center justify-between gap-4 text-center md:text-left">
                <div className="text-xs text-muted-foreground space-y-0.5">
                  <div>Biên bản được lập tự động từ Hệ thống Trung tâm Điều phối Khẩn cấp SafeSolo.</div>
                  <div>Tiêu chuẩn an toàn dữ liệu: <strong>{dossier.supervisorSignature.auditStandard}</strong></div>
                  <div>Mã con dấu điện tử: <strong className="font-mono text-sky-400">{dossier.supervisorSignature.digitalSeal}</strong></div>
                </div>

                <div className="text-center p-3 rounded-xl border border-border bg-background/80 min-w-[220px]">
                  <div className="text-[11px] uppercase tracking-wider text-muted-foreground font-semibold">
                    NGƯỜI XÁC THỰC BIÊN BẢN
                  </div>
                  <div className="my-2 h-10 flex items-center justify-center">
                    <span className="font-serif italic font-bold text-emerald-400 text-lg">Đoàn Minh Quân</span>
                  </div>
                  <div className="text-xs font-bold">{dossier.supervisorSignature.supervisorName}</div>
                  <div className="text-[10px] text-muted-foreground font-mono">Mã giám sát: {dossier.supervisorSignature.supervisorId}</div>
                </div>
              </div>
            </>
          ) : (
            <div className="p-12 text-center text-sm text-sos">Không tìm thấy dữ liệu hồ sơ sự cố.</div>
          )}
        </div>
      </div>
    </div>
  );
}
