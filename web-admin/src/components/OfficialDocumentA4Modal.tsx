import { useEffect, useState } from "react";
import {
  CheckCircle2,
  Copy,
  Download,
  ExternalLink,
  FileSignature,
  Lock,
  Printer,
  ShieldAlert,
  ShieldCheck,
  X,
  Ban,
} from "lucide-react";
import { OfflineQrCode } from "@/components/OfflineQrCode";
import { resolvePublicWebOrigin, type OfficialDocumentItem } from "@/lib/api";

interface OfficialDocumentA4ModalProps {
  document: OfficialDocumentItem;
  onClose: () => void;
  onSignNow?: (docId: string) => void;
  onRevokeNow?: (docId: string, reason: string) => void;
  isBusy?: boolean;
}

const DOC_TYPE_LABELS: Record<string, string> = {
  BIEN_BAN_BAN_GIAO_115: "Phiếu Bàn giao Cấp cứu 115 (SBAR)",
  QUYET_DINH_PHE_DUYET_KYC: "Quyết định Thẩm định KYC Hiệp sĩ",
  GIAY_CHUNG_NHAN_NGHIA_HIEP: "Giấy Chứng nhận Công dân Nghĩa hiệp",
  BIEN_BAN_XU_LY_GIAN_LAN_SOS: "Biên bản Xử lý Báo giả / Phục kích",
  PHIEU_CANH_BAO_Y_TE_CONG_DONG: "Phiếu Can thiệp Sớm Sức khỏe (ML-3)",
  BAO_CAO_TONG_HOP_CA_TRUC_TOC: "Biên bản Bàn giao Ca trực TOC",
};

export function OfficialDocumentA4Modal({
  document: doc,
  onClose,
  onSignNow,
  onRevokeNow,
  isBusy = false,
}: OfficialDocumentA4ModalProps) {
  const [copiedHash, setCopiedHash] = useState(false);
  const [showRevokeBox, setShowRevokeBox] = useState(false);
  const [revokeReason, setRevokeReason] = useState("");

  useEffect(() => {
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === "Escape") onClose();
    };
    window.addEventListener("keydown", onKeyDown);
    return () => window.removeEventListener("keydown", onKeyDown);
  }, [onClose]);

  const verifyUrl = doc.qrVerifyPath
    ? `${resolvePublicWebOrigin()}${doc.qrVerifyPath}`
    : `${resolvePublicWebOrigin()}/verify-doc/${encodeURIComponent(doc.docNumber)}`;

  const signedAtDate = doc.signedBy?.signedAt ? new Date(doc.signedBy.signedAt) : new Date(doc.createdAt);
  const isSigned = Boolean(doc.contentHash && doc.signatureHmac);
  const isRevoked = doc.status === "REVOKED";

  const handleCopyHash = () => {
    if (!doc.contentHash) return;
    void navigator.clipboard.writeText(doc.contentHash);
    setCopiedHash(true);
    setTimeout(() => setCopiedHash(false), 2000);
  };

  const handleExportJson = () => {
    const blob = new Blob([JSON.stringify(doc, null, 2)], { type: "application/json;charset=utf-8" });
    const url = URL.createObjectURL(blob);
    const a = window.document.createElement("a");
    a.href = url;
    a.download = `${doc.docNumber.replace(/[^a-zA-Z0-9_-]/g, "_")}.json`;
    a.click();
    URL.revokeObjectURL(url);
  };

  const payloadEntries = Object.entries(doc.structuredPayload || {}).filter(
    ([, val]) => val !== null && val !== undefined && val !== "",
  );

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/80 p-4 backdrop-blur-sm overflow-y-auto">
      <div
        role="dialog"
        aria-modal="true"
        aria-labelledby="official-doc-modal-title"
        className="relative w-full max-w-4xl rounded-2xl border border-border bg-card shadow-2xl overflow-hidden my-6"
      >
        {/* Top Action Bar */}
        <div className="sticky top-0 z-20 flex flex-wrap items-center justify-between gap-2 border-b border-border bg-card/95 px-5 py-3 backdrop-blur no-print">
          <div className="flex items-center gap-2 min-w-0">
            <FileSignature className="h-5 w-5 text-primary shrink-0" />
            <div className="min-w-0">
              <h2 id="official-doc-modal-title" className="text-xs font-bold truncate">
                {DOC_TYPE_LABELS[doc.docType] || doc.docType}
              </h2>
              <p className="text-[11px] font-mono text-primary font-semibold">{doc.docNumber}</p>
            </div>
          </div>

          <div className="flex flex-wrap items-center gap-2">
            {!isSigned && !isRevoked && onSignNow && (
              <button
                type="button"
                disabled={isBusy}
                onClick={() => onSignNow(doc.id)}
                className="inline-flex items-center gap-1.5 rounded-lg bg-emerald-600 px-3 py-1.5 text-xs font-bold text-white hover:bg-emerald-500 cursor-pointer disabled:opacity-50"
              >
                <ShieldCheck className="h-3.5 w-3.5" /> Ký số HMAC &amp; Gửi App
              </button>
            )}
            {isSigned && !isRevoked && onRevokeNow && (
              <button
                type="button"
                onClick={() => setShowRevokeBox((v) => !v)}
                className="inline-flex items-center gap-1.5 rounded-lg border border-rose-500/40 bg-rose-500/10 px-3 py-1.5 text-xs font-semibold text-rose-300 hover:bg-rose-500/20 cursor-pointer"
              >
                <Ban className="h-3.5 w-3.5" /> Thu hồi
              </button>
            )}
            <button
              type="button"
              onClick={handleExportJson}
              className="inline-flex items-center gap-1.5 rounded-lg border border-border bg-background px-3 py-1.5 text-xs font-semibold hover:bg-accent cursor-pointer"
            >
              <Download className="h-3.5 w-3.5" /> JSON Pháp y
            </button>
            <button
              type="button"
              onClick={() => window.print()}
              className="inline-flex items-center gap-1.5 rounded-lg bg-primary px-3 py-1.5 text-xs font-semibold text-primary-foreground hover:bg-primary/90 cursor-pointer"
            >
              <Printer className="h-3.5 w-3.5" /> In / Lưu PDF A4
            </button>
            <button
              type="button"
              onClick={onClose}
              className="rounded-lg p-1.5 text-muted-foreground hover:bg-accent cursor-pointer"
            >
              <X className="h-5 w-5" />
            </button>
          </div>
        </div>

        {/* Revoke confirmation bar */}
        {showRevokeBox && onRevokeNow && (
          <div className="bg-rose-950/40 border-b border-rose-500/40 px-5 py-3 flex flex-wrap items-center gap-2 no-print">
            <input
              type="text"
              value={revokeReason}
              onChange={(e) => setRevokeReason(e.target.value)}
              placeholder="Nhập lý do thu hồi văn bản (bắt buộc lưu Audit Log)..."
              className="flex-1 min-w-[220px] rounded-lg border border-rose-500/40 bg-background px-3 py-1.5 text-xs"
            />
            <button
              type="button"
              disabled={isBusy || !revokeReason.trim()}
              onClick={() => {
                onRevokeNow(doc.id, revokeReason.trim());
                setShowRevokeBox(false);
              }}
              className="rounded-lg bg-rose-600 px-3 py-1.5 text-xs font-bold text-white hover:bg-rose-500 cursor-pointer disabled:opacity-50"
            >
              Xác nhận Thu hồi
            </button>
          </div>
        )}

        {/* A4 Vietnamese Administrative Standard Sheet (Nghị định 30/2020/NĐ-CP) */}
        <div className="p-6 md:p-10 bg-white text-slate-900 space-y-6 text-sm leading-relaxed">
          {/* Quốc hiệu & Cơ quan ban hành */}
          <div className="grid grid-cols-1 md:grid-cols-2 gap-4 border-b-2 border-slate-900 pb-4 text-center">
            <div>
              <p className="text-xs font-bold uppercase tracking-wide text-slate-700">
                HỆ THỐNG BẢO VỆ NGƯỜI SỐNG MỘT MÌNH SAFESOLO
              </p>
              <p className="text-xs font-extrabold uppercase text-slate-900">
                TRUNG TÂM ĐIỀU PHỐI KHẨN CẤP (TOC 115)
              </p>
              <p className="text-[11px] font-mono mt-1 text-slate-600">Số: {doc.docNumber}</p>
            </div>
            <div>
              <p className="text-xs font-extrabold uppercase text-slate-900">
                CỘNG HÒA XÃ HỘI CHỦ NGHĨA VIỆT NAM
              </p>
              <p className="text-xs font-bold underline underline-offset-4 text-slate-800">
                Độc lập - Tự do - Hạnh phúc
              </p>
              <p className="text-[11px] italic text-slate-600 mt-1">
                Ngày {signedAtDate.getDate()} tháng {signedAtDate.getMonth() + 1} năm{" "}
                {signedAtDate.getFullYear()}
              </p>
            </div>
          </div>

          {isRevoked && (
            <div className="rounded-xl border-2 border-rose-600 bg-rose-50 p-3 text-center text-rose-700">
              <p className="text-sm font-extrabold uppercase flex items-center justify-center gap-1.5">
                <ShieldAlert className="h-4 w-4" /> VĂN BẢN ĐÃ BỊ THU HỒI
              </p>
              <p className="text-xs mt-0.5">
                Lý do: {doc.revokedInfo?.reason || "Theo quyết định điều chỉnh của Ban Chỉ Huy TOC"}
              </p>
            </div>
          )}

          {/* Tiêu đề & Căn cứ */}
          <div className="text-center space-y-1">
            <h2 className="text-lg font-extrabold uppercase text-slate-900">{doc.title}</h2>
            <p className="text-xs italic text-slate-600">Căn cứ pháp lý: {doc.legalBasis}</p>
          </div>

          {/* Thông tin đối tượng & Tham chiếu */}
          <div className="rounded-xl border border-slate-300 bg-slate-50 p-4 grid grid-cols-1 md:grid-cols-2 gap-3 text-xs">
            <div>
              <span className="text-slate-500">Đối tượng thụ hưởng / liên quan:</span>
              <p className="font-bold text-slate-900 text-sm">{doc.recipientName || "—"}</p>
              {doc.recipientMaskedPhone && (
                <p className="font-mono text-slate-600">Liên hệ (đã che): {doc.recipientMaskedPhone}</p>
              )}
            </div>
            <div>
              <span className="text-slate-500">Hồ sơ nguồn &amp; Lưu trữ:</span>
              <p className="font-mono font-semibold text-slate-800">
                {doc.refEntityType} · #{doc.refEntityId || "TOC-DIRECT"}
              </p>
              <p className="text-slate-600">
                Thời hạn bảo quản: <b>{doc.retentionYears} năm</b>
                {doc.retentionUntil
                  ? ` (đến ${new Date(doc.retentionUntil).toLocaleDateString("vi-VN")})`
                  : ""}
              </p>
            </div>
          </div>

          {/* Nội dung có cấu trúc tự trích xuất từ MongoDB */}
          <div className="space-y-2">
            <h3 className="text-xs font-extrabold uppercase tracking-wider text-slate-800 border-b border-slate-300 pb-1">
              I. NỘI DUNG XÁC MINH &amp; PHÁN QUYẾT NGHIỆP VỤ
            </h3>
            <div className="overflow-x-auto">
              <table className="w-full text-xs border-collapse border border-slate-300">
                <tbody>
                  {payloadEntries.map(([key, val]) => (
                    <tr key={key} className="border-b border-slate-200">
                      <td className="p-2 font-semibold bg-slate-50 text-slate-700 w-1/3 border-r border-slate-200 align-top">
                        {key}
                      </td>
                      <td className="p-2 text-slate-900 break-words">
                        {typeof val === "object" ? (
                          <pre className="whitespace-pre-wrap font-sans text-xs">
                            {JSON.stringify(val, null, 2)}
                          </pre>
                        ) : (
                          String(val)
                        )}
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          </div>

          {/* Phụ lục Dẫn chứng Học máy & XAI */}
          {doc.aiEvidenceSnapshot && (
            <div className="space-y-2">
              <h3 className="text-xs font-extrabold uppercase tracking-wider text-slate-800 border-b border-slate-300 pb-1">
                II. PHỤ LỤC PHÂN TÍCH HỌC MÁY &amp; GIẢI THÍCH (AI / XAI APPENDIX)
              </h3>
              <div className="rounded-lg border border-sky-200 bg-sky-50/70 p-3 text-xs text-slate-800">
                <pre className="whitespace-pre-wrap font-mono text-[11px]">
                  {JSON.stringify(doc.aiEvidenceSnapshot, null, 2)}
                </pre>
              </div>
            </div>
          )}

          {/* Ghi chú điều phối viên */}
          {doc.operatorNotes && (
            <div className="space-y-1">
              <h3 className="text-xs font-extrabold uppercase tracking-wider text-slate-800">
                III. Ý KIẾN CHỈ ĐẠO &amp; XỬ LÝ CỦA CÁN BỘ TRỰC CA
              </h3>
              <p className="text-xs text-slate-800 bg-amber-50/60 border border-amber-200 rounded-lg p-3">
                {doc.operatorNotes}
              </p>
            </div>
          )}

          {/* Chữ ký số HMAC-SHA256 & Mã QR Xác thực Công khai */}
          <div className="pt-4 border-t-2 border-slate-300 grid grid-cols-1 md:grid-cols-12 gap-4 items-center">
            <div className="md:col-span-4 flex flex-col items-center">
              <OfflineQrCode value={verifyUrl} size={120} label={`QR xác thực ${doc.docNumber}`} />
              <a
                href={doc.qrVerifyPath || `/verify-doc/${encodeURIComponent(doc.docNumber)}`}
                target="_blank"
                rel="noreferrer"
                className="mt-1.5 inline-flex items-center gap-1 text-[10px] font-semibold text-sky-700 hover:underline no-print"
              >
                Mở trang xác thực QR <ExternalLink className="h-3 w-3" />
              </a>
            </div>

            <div className="md:col-span-4 space-y-1 text-[11px] text-slate-600">
              <p className="font-bold text-slate-800 flex items-center gap-1">
                <Lock className="h-3.5 w-3.5 text-emerald-700" />
                Xác thực Toàn vẹn SHA-256 Chain
              </p>
              {isSigned ? (
                <>
                  <p className="font-mono break-all text-[10px]">
                    Hash: {doc.contentHash?.slice(0, 28)}...
                  </p>
                  <p className="font-mono break-all text-[10px]">
                    HMAC: {doc.signatureHmac?.slice(0, 28)}...
                  </p>
                  <button
                    type="button"
                    onClick={handleCopyHash}
                    className="inline-flex items-center gap-1 text-[10px] font-semibold text-slate-700 hover:text-slate-900 cursor-pointer no-print"
                  >
                    {copiedHash ? (
                      <>
                        <CheckCircle2 className="h-3 w-3 text-emerald-600" /> Đã sao chép SHA-256
                      </>
                    ) : (
                      <>
                        <Copy className="h-3 w-3" /> Sao chép mã băm
                      </>
                    )}
                  </button>
                </>
              ) : (
                <p className="text-amber-700 font-semibold">
                  Bản nháp — chưa ký số điện tử HMAC-SHA256.
                </p>
              )}
            </div>

            <div className="md:col-span-4 text-center space-y-1">
              <p className="text-xs font-extrabold uppercase text-slate-900">
                {doc.signedBy?.roleTitle || "ĐẠI DIỆN TRUNG TÂM TOC 115"}
              </p>
              <div className="py-2">
                {isSigned ? (
                  <span className="inline-block rounded-md border-2 border-emerald-700 bg-emerald-50 px-3 py-1 text-[10px] font-mono font-extrabold text-emerald-800 uppercase">
                    ✓ ĐÃ KÝ SỐ ĐIỆN TỬ · {doc.signedBy?.badgeNumber || "TOC"}
                  </span>
                ) : (
                  <span className="inline-block rounded-md border border-dashed border-amber-500 px-3 py-1 text-[10px] font-mono text-amber-700">
                    CHỜ KÝ DUYỆT
                  </span>
                )}
              </div>
              <p className="text-xs font-bold text-slate-900">
                {doc.signedBy?.name || "Chưa ký ban hành"}
              </p>
            </div>
          </div>
        </div>
      </div>
    </div>
  );
}
