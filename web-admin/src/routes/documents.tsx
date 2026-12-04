import { createFileRoute } from "@tanstack/react-router";
import { useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import * as XLSX from "xlsx";
import {
  CheckCircle2,
  FilePlus2,
  FileSignature,
  FileSpreadsheet,
  Lock,
  Printer,
  Search,
  ShieldAlert,
  ShieldCheck,
  X,
  Send,
} from "lucide-react";
import { Topbar } from "@/components/Topbar";
import { OfficialDocumentA4Modal } from "@/components/OfficialDocumentA4Modal";
import {
  bulkSignDocumentsApi,
  fetchOfficialDocuments,
  fetchDocumentSources,
  createOfficialDocumentApi,
  signOfficialDocumentApi,
  revokeOfficialDocumentApi,
  verifyDocumentChainApi,
  type OfficialDocumentItem,
} from "@/lib/api";

export const Route = createFileRoute("/documents")({
  head: () => ({
    meta: [{ title: "Quyết định & Hồ sơ Pháp lý Ký số - SafeSolo TOC" }],
  }),
  component: OfficialDocumentsCenterPage,
});

const DOC_TYPES = [
  { code: "BIEN_BAN_BAN_GIAO_115", short: "BB-115", label: "Phiếu Bàn giao Cấp cứu 115 (SBAR)", sourceKey: "incidents" as const },
  { code: "QUYET_DINH_PHE_DUYET_KYC", short: "QĐ-KYC", label: "Quyết định Thẩm định KYC Hiệp sĩ", sourceKey: "kycDocs" as const },
  { code: "GIAY_CHUNG_NHAN_NGHIA_HIEP", short: "GCN-NH", label: "Giấy Chứng nhận Nghĩa hiệp", sourceKey: "heroes" as const },
  { code: "BIEN_BAN_XU_LY_GIAN_LAN_SOS", short: "BB-GL", label: "Biên bản Xử lý Báo giả / Phục kích", sourceKey: "incidents" as const },
  { code: "PHIEU_CANH_BAO_Y_TE_CONG_DONG", short: "P-YT", label: "Phiếu Can thiệp Sớm Sức khỏe (ML-3)", sourceKey: "users" as const },
  { code: "BAO_CAO_TONG_HOP_CA_TRUC_TOC", short: "BC-TOC", label: "Biên bản Bàn giao Ca trực TOC", sourceKey: null },
];

const STATUS_BADGE: Record<string, { label: string; cls: string }> = {
  DRAFT: { label: "Bản nháp", cls: "bg-amber-500/15 text-amber-400" },
  ISSUED_SIGNED: { label: "Đã ký số", cls: "bg-emerald-500/15 text-emerald-400" },
  DISPATCHED_TO_APP: { label: "Đã ký & Gửi App", cls: "bg-sky-500/15 text-sky-400" },
  ARCHIVED: { label: "Đã lưu trữ", cls: "bg-slate-500/20 text-slate-300" },
  REVOKED: { label: "Đã thu hồi", cls: "bg-rose-500/20 text-rose-400" },
};

function OfficialDocumentsCenterPage() {
  const qc = useQueryClient();
  const [docTypeFilter, setDocTypeFilter] = useState("ALL");
  const [statusFilter, setStatusFilter] = useState("ALL");
  const [search, setSearch] = useState("");
  const [selectedDoc, setSelectedDoc] = useState<OfficialDocumentItem | null>(null);
  const [selectedDocIds, setSelectedDocIds] = useState<string[]>([]);
  const [showCreateModal, setShowCreateModal] = useState(false);

  // Create Wizard state
  const [newDocType, setNewDocType] = useState("BIEN_BAN_BAN_GIAO_115");
  const [selectedRefId, setSelectedRefId] = useState("");
  const [operatorNotes, setOperatorNotes] = useState("");
  const [autoSign, setAutoSign] = useState(true);
  const [dispatchToApp, setDispatchToApp] = useState(true);
  const [notice, setNotice] = useState<string | null>(null);
  const [chainResult, setChainResult] = useState<{
    valid: boolean;
    totalSigned: number;
    brokenDocNumber: string | null;
    checkedAt: string;
  } | null>(null);

  const docsQuery = useQuery({
    queryKey: ["admin-official-documents", docTypeFilter, statusFilter, search],
    queryFn: () =>
      fetchOfficialDocuments({
        docType: docTypeFilter,
        status: statusFilter,
        q: search.trim() || undefined,
      }),
    refetchInterval: 20_000,
  });

  const sourcesQuery = useQuery({
    queryKey: ["admin-document-sources"],
    queryFn: fetchDocumentSources,
    enabled: showCreateModal,
  });

  const createMutation = useMutation({
    mutationFn: createOfficialDocumentApi,
    onSuccess: (res) => {
      setShowCreateModal(false);
      setOperatorNotes("");
      setSelectedRefId("");
      setSelectedDoc(res.data);
      setNotice(`Đã lập thành công văn bản ${res.data.docNumber}!`);
      setTimeout(() => setNotice(null), 5000);
      void qc.invalidateQueries({ queryKey: ["admin-official-documents"] });
    },
    onError: (err: Error) => setNotice(`Lỗi lập văn bản: ${err.message}`),
  });

  const signMutation = useMutation({
    mutationFn: (docId: string) => signOfficialDocumentApi(docId, true),
    onSuccess: (res) => {
      setSelectedDoc(res.data);
      setNotice(`Đã ký số điện tử HMAC-SHA256 văn bản ${res.data.docNumber} & đẩy về App!`);
      setTimeout(() => setNotice(null), 5000);
      void qc.invalidateQueries({ queryKey: ["admin-official-documents"] });
    },
    onError: (err: Error) => setNotice(`Không thể ký văn bản: ${err.message}`),
  });

  const revokeMutation = useMutation({
    mutationFn: ({ docId, reason }: { docId: string; reason: string }) =>
      revokeOfficialDocumentApi(docId, reason),
    onSuccess: (res) => {
      setSelectedDoc(res.data);
      setNotice(`Đã thu hồi văn bản ${res.data.docNumber} (đã lưu vết kiểm toán).`);
      setTimeout(() => setNotice(null), 5000);
      void qc.invalidateQueries({ queryKey: ["admin-official-documents"] });
    },
    onError: (err: Error) => setNotice(`Không thể thu hồi: ${err.message}`),
  });

  const bulkSignMutation = useMutation({
    mutationFn: (docIds: string[]) => bulkSignDocumentsApi(docIds, true),
    onSuccess: (res) => {
      setSelectedDocIds([]);
      setNotice(
        `Đã ký số hàng loạt thành công ${res.data.signedCount} văn bản (${res.data.failedCount} bỏ qua/lỗi)!`,
      );
      setTimeout(() => setNotice(null), 5000);
      void qc.invalidateQueries({ queryKey: ["admin-official-documents"] });
      void qc.invalidateQueries({ queryKey: ["admin-workload-badges"] });
    },
    onError: (err: Error) => setNotice(`Lỗi ký hàng loạt: ${err.message}`),
  });

  const verifyChainMutation = useMutation({
    mutationFn: verifyDocumentChainApi,
    onSuccess: (res) => {
      setChainResult(res.data);
    },
  });

  const docs = docsQuery.data?.data ?? [];
  const signedCount = docs.filter((d) => d.status === "ISSUED_SIGNED" || d.status === "DISPATCHED_TO_APP").length;
  const draftCount = docs.filter((d) => d.status === "DRAFT").length;

  const activeDocTypeMeta = DOC_TYPES.find((t) => t.code === newDocType);
  const availableSources =
    activeDocTypeMeta?.sourceKey && sourcesQuery.data?.data
      ? sourcesQuery.data.data[activeDocTypeMeta.sourceKey] || []
      : [];

  return (
    <div className="flex flex-1 flex-col min-h-0">
      <Topbar
        title="Trung tâm Quyết Giấy tờ, Ký số & Lưu trữ Hồ sơ Pháp lý"
        subtitle="Tự động điền từ dữ liệu thật MongoDB + ML/XAI · Ký số điện tử HMAC-SHA256 · Chuỗi băm SHA-256 · In A4 & Xác thực QR Công khai"
      />

      <div className="flex-1 overflow-y-auto p-4 md:p-6 space-y-5">
        {notice && (
          <div className="rounded-xl border border-emerald-500/30 bg-emerald-500/10 px-4 py-2.5 text-xs font-semibold text-emerald-300 flex items-center justify-between">
            <span className="flex items-center gap-2">
              <CheckCircle2 className="h-4 w-4" /> {notice}
            </span>
            <button type="button" onClick={() => setNotice(null)} className="cursor-pointer">
              Đóng
            </button>
          </div>
        )}

        {chainResult && (
          <div
            className={`rounded-xl border px-4 py-3 text-xs flex flex-wrap items-center justify-between gap-2 ${
              chainResult.valid
                ? "border-emerald-500/40 bg-emerald-500/10 text-emerald-300"
                : "border-rose-500/40 bg-rose-500/15 text-rose-300"
            }`}
          >
            <div className="flex items-center gap-2 font-semibold">
              {chainResult.valid ? (
                <ShieldCheck className="h-4 w-4" />
              ) : (
                <ShieldAlert className="h-4 w-4" />
              )}
              {chainResult.valid
                ? `CHUỖI BĂM SHA-256 TOÀN VẸN 100%: Đã xác minh ${chainResult.totalSigned} văn bản đã ký — 0 dấu hiệu sửa xóa!`
                : `PHÁT HIỆN SAI LỆCH CHUỖI BĂM TẠI VĂN BẢN: ${chainResult.brokenDocNumber}`}
            </div>
            <span className="font-mono text-[10px]">
              {new Date(chainResult.checkedAt).toLocaleString("vi-VN")}
            </span>
          </div>
        )}

        {/* Top KPIs + Action Buttons */}
        <div className="flex flex-wrap items-center justify-between gap-3">
          <div className="grid grid-cols-3 gap-3 flex-1 min-w-[260px]">
            <div className="rounded-xl border border-border bg-card p-3.5">
              <p className="text-[11px] text-muted-foreground">Tổng hồ sơ lưu trữ</p>
              <p className="text-xl font-bold font-mono mt-0.5">{docs.length}</p>
            </div>
            <div className="rounded-xl border border-border bg-card p-3.5">
              <p className="text-[11px] text-muted-foreground">Đã ký số HMAC-SHA256</p>
              <p className="text-xl font-bold font-mono text-emerald-400 mt-0.5">{signedCount}</p>
            </div>
            <div className="rounded-xl border border-border bg-card p-3.5">
              <p className="text-[11px] text-muted-foreground">Bản nháp chờ ký</p>
              <p className="text-xl font-bold font-mono text-amber-400 mt-0.5">{draftCount}</p>
            </div>
          </div>

          <div className="flex flex-wrap items-center gap-2">
            <button
              type="button"
              onClick={() => verifyChainMutation.mutate()}
              disabled={verifyChainMutation.isPending}
              className="inline-flex items-center gap-1.5 rounded-lg border border-emerald-500/40 bg-emerald-500/10 px-3.5 py-2 text-xs font-semibold text-emerald-300 hover:bg-emerald-500/20 cursor-pointer"
            >
              <Lock className="h-3.5 w-3.5" />
              {verifyChainMutation.isPending ? "Đang kiểm toán..." : "Kiểm tra Chuỗi băm SHA-256"}
            </button>
            <button
              type="button"
              onClick={() => setShowCreateModal(true)}
              className="inline-flex items-center gap-1.5 rounded-lg bg-primary px-4 py-2 text-xs font-bold text-primary-foreground hover:bg-primary/90 shadow-sm cursor-pointer"
            >
              <FilePlus2 className="h-4 w-4" /> Soạn &amp; Ký Văn bản Mới
            </button>
          </div>
        </div>

        {/* Filters */}
        <div className="flex flex-wrap items-center gap-2">
          <div className="relative flex-1 min-w-[220px]">
            <Search className="h-3.5 w-3.5 text-muted-foreground absolute left-3 top-1/2 -translate-y-1/2" />
            <input
              type="text"
              value={search}
              onChange={(e) => setSearch(e.target.value)}
              placeholder="Tìm theo Số hiệu (BB-115...), tên người nhận, mã sự cố..."
              className="w-full rounded-lg border border-border bg-card pl-8 pr-3 py-1.5 text-xs"
            />
          </div>
          <select
            value={docTypeFilter}
            onChange={(e) => setDocTypeFilter(e.target.value)}
            className="rounded-lg border border-border bg-card px-3 py-1.5 text-xs"
          >
            <option value="ALL">Tất cả 6 loại văn bản</option>
            {DOC_TYPES.map((t) => (
              <option key={t.code} value={t.code}>
                [{t.short}] {t.label}
              </option>
            ))}
          </select>
          <select
            value={statusFilter}
            onChange={(e) => setStatusFilter(e.target.value)}
            className="rounded-lg border border-border bg-card px-3 py-1.5 text-xs"
          >
            <option value="ALL">Mọi trạng thái</option>
            <option value="DRAFT">Bản nháp</option>
            <option value="ISSUED_SIGNED">Đã ký số</option>
            <option value="DISPATCHED_TO_APP">Đã ký &amp; Gửi App</option>
            <option value="REVOKED">Đã thu hồi</option>
          </select>
        </div>

        {/* Bulk Operations Toolbar (Nhóm 39) */}
        {selectedDocIds.length > 0 && (
          <div
            data-testid="documents-bulk-bar"
            className="flex flex-wrap items-center justify-between gap-2 rounded-xl border border-primary/40 bg-primary/10 px-4 py-2.5 text-xs"
          >
            <span className="font-bold text-primary">
              Đã chọn {selectedDocIds.length} văn bản
            </span>
            <div className="flex flex-wrap items-center gap-2">
              <button
                type="button"
                disabled={bulkSignMutation.isPending}
                onClick={() => {
                  const draftIds = docs
                    .filter((d) => selectedDocIds.includes(d.id) && d.status === "DRAFT")
                    .map((d) => d.id);
                  if (draftIds.length === 0) {
                    setNotice("Các văn bản đã chọn đều đã ký số hoặc đã thu hồi.");
                    setTimeout(() => setNotice(null), 3500);
                    return;
                  }
                  bulkSignMutation.mutate(draftIds);
                }}
                className="inline-flex items-center gap-1.5 rounded-lg bg-emerald-600 px-3 py-1.5 font-bold text-white hover:bg-emerald-500 disabled:opacity-50 cursor-pointer"
              >
                <FileSignature className="h-3.5 w-3.5" />
                {bulkSignMutation.isPending ? "Đang ký số..." : "Ký số hàng loạt (Bản nháp)"}
              </button>
              <button
                type="button"
                onClick={() => {
                  const chosen = docs.filter((d) => selectedDocIds.includes(d.id));
                  const rows = chosen.map((d) => ({
                    SoHieu: d.docNumber,
                    Loai: d.docType,
                    TieuDe: d.title,
                    NguoiNhan: d.recipientName,
                    TrangThai: d.status,
                    NguoiKy: d.signedBy?.name || "",
                    MaBamSHA256: d.contentHash || "",
                    NgayTao: d.createdAt,
                  }));
                  const wb = XLSX.utils.book_new();
                  XLSX.utils.book_append_sheet(wb, XLSX.utils.json_to_sheet(rows), "VanBan_DaChon");
                  XLSX.writeFile(wb, `SafeSolo_Documents_Selected_${chosen.length}.xlsx`);
                }}
                className="inline-flex items-center gap-1.5 rounded-lg border border-sky-500/40 bg-sky-500/15 px-3 py-1.5 font-semibold text-sky-500 hover:bg-sky-500/25 cursor-pointer"
              >
                <FileSpreadsheet className="h-3.5 w-3.5" />
                Xuất Excel ({selectedDocIds.length})
              </button>
              <button
                type="button"
                onClick={() => setSelectedDocIds([])}
                className="rounded-lg border border-border bg-card px-2.5 py-1.5 text-muted-foreground hover:text-foreground cursor-pointer"
              >
                Bỏ chọn
              </button>
            </div>
          </div>
        )}

        {/* Document Vault Table */}
        <div className="rounded-xl border border-border bg-card overflow-x-auto">
          <table className="w-full text-xs">
            <thead>
              <tr className="border-b border-border bg-muted/20 text-muted-foreground">
                <th className="p-3 w-8 text-center">
                  <input
                    type="checkbox"
                    aria-label="Chọn tất cả văn bản"
                    checked={docs.length > 0 && selectedDocIds.length === docs.length}
                    onChange={(e) =>
                      setSelectedDocIds(e.target.checked ? docs.map((d) => d.id) : [])
                    }
                    className="rounded border-border cursor-pointer"
                  />
                </th>
                <th className="p-3 text-left">Số hiệu Văn bản</th>
                <th className="p-3 text-left">Loại &amp; Tiêu đề</th>
                <th className="p-3 text-left">Đối tượng liên quan</th>
                <th className="p-3 text-center">Trạng thái</th>
                <th className="p-3 text-left">Người ký &amp; Bảo quản</th>
                <th className="p-3 text-right">Thao tác</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-border/50">
              {docs.length === 0 ? (
                <tr>
                  <td colSpan={7} className="p-10 text-center text-muted-foreground">
                    Chưa có văn bản nào trong Kho Lưu trữ. Bấm{" "}
                    <b>"Soạn &amp; Ký Văn bản Mới"</b> để ban hành văn bản đầu tiên tự động điền từ dữ liệu thật!
                  </td>
                </tr>
              ) : (
                docs.map((doc) => {
                  const badge = STATUS_BADGE[doc.status] || {
                    label: doc.status,
                    cls: "bg-muted text-foreground",
                  };
                  const checked = selectedDocIds.includes(doc.id);
                  return (
                    <tr key={doc.id} className={`hover:bg-accent/20 ${checked ? "bg-primary/5" : ""}`}>
                      <td className="p-3 text-center">
                        <input
                          type="checkbox"
                          aria-label={`Chọn ${doc.docNumber}`}
                          checked={checked}
                          onChange={(e) =>
                            setSelectedDocIds((prev) =>
                              e.target.checked
                                ? [...prev, doc.id]
                                : prev.filter((id) => id !== doc.id),
                            )
                          }
                          className="rounded border-border cursor-pointer"
                        />
                      </td>
                      <td className="p-3 font-mono font-bold text-primary whitespace-nowrap">
                        {doc.docNumber}
                      </td>
                      <td className="p-3">
                        <p className="font-semibold text-foreground">{doc.title}</p>
                        <p className="text-[10px] text-muted-foreground font-mono">
                          {doc.contentHash
                            ? `SHA-256: ${doc.contentHash.slice(0, 18)}...`
                            : "Chưa có mã băm (Bản nháp)"}
                        </p>
                      </td>
                      <td className="p-3">
                        <p className="font-medium">{doc.recipientName || "—"}</p>
                        <p className="text-[10px] text-muted-foreground font-mono">
                          {doc.refEntityType} · {doc.refEntityId.slice(0, 10) || "TOC"}
                        </p>
                      </td>
                      <td className="p-3 text-center">
                        <span
                          className={`inline-block rounded-full px-2.5 py-0.5 text-[10px] font-bold ${badge.cls}`}
                        >
                          {badge.label}
                        </span>
                      </td>
                      <td className="p-3 text-muted-foreground">
                        <p>{doc.signedBy?.name || "Chưa ký"}</p>
                        <p className="text-[10px]">Lưu trữ {doc.retentionYears} năm</p>
                      </td>
                      <td className="p-3 text-right whitespace-nowrap">
                        <button
                          type="button"
                          onClick={() => setSelectedDoc(doc)}
                          className="inline-flex items-center gap-1 rounded-lg border border-border bg-background px-2.5 py-1 text-[11px] font-semibold hover:bg-accent cursor-pointer"
                        >
                          <Printer className="h-3 w-3" /> Xem / In A4
                        </button>
                      </td>
                    </tr>
                  );
                })
              )}
            </tbody>
          </table>
        </div>
      </div>

      {/* Create & Auto-Fill Wizard Modal */}
      {showCreateModal && (
        <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/75 p-4 backdrop-blur-sm">
          <div className="w-full max-w-lg rounded-2xl border border-border bg-card shadow-2xl overflow-hidden">
            <div className="flex items-center justify-between border-b border-border px-5 py-3.5">
              <div className="flex items-center gap-2 font-bold text-sm">
                <FileSignature className="h-4 w-4 text-primary" />
                Trình Soạn &amp; Ký Văn bản Pháp lý (Tự động Điền Dữ liệu Thật)
              </div>
              <button
                type="button"
                onClick={() => setShowCreateModal(false)}
                className="p-1 text-muted-foreground hover:text-foreground cursor-pointer"
              >
                <X className="h-4 w-4" />
              </button>
            </div>

            <div className="p-5 space-y-4 text-xs">
              <div>
                <label className="font-semibold block mb-1">1. Chọn loại văn bản nghiệp vụ</label>
                <select
                  value={newDocType}
                  onChange={(e) => {
                    setNewDocType(e.target.value);
                    setSelectedRefId("");
                  }}
                  className="w-full rounded-lg border border-border bg-background px-3 py-2 text-xs"
                >
                  {DOC_TYPES.map((t) => (
                    <option key={t.code} value={t.code}>
                      [{t.short}] {t.label}
                    </option>
                  ))}
                </select>
              </div>

              {activeDocTypeMeta?.sourceKey && (
                <div>
                  <label className="font-semibold block mb-1">
                    2. Chọn hồ sơ thật từ MongoDB để tự động trích xuất (Auto-Fill)
                  </label>
                  <select
                    value={selectedRefId}
                    onChange={(e) => setSelectedRefId(e.target.value)}
                    className="w-full rounded-lg border border-border bg-background px-3 py-2 text-xs"
                  >
                    <option value="">-- Tự động chọn hoặc để trống nhập thủ công --</option>
                    {availableSources.map((src) => (
                      <option key={src.id} value={src.id}>
                        {src.label}
                      </option>
                    ))}
                  </select>
                </div>
              )}

              <div>
                <label className="font-semibold block mb-1">
                  3. Ý kiến chỉ đạo / Ghi chú của Cán bộ TOC
                </label>
                <textarea
                  rows={3}
                  value={operatorNotes}
                  onChange={(e) => setOperatorNotes(e.target.value)}
                  placeholder="Nhập kết luận xác minh, hướng xử lý hoặc lưu ý bàn giao 115..."
                  className="w-full rounded-lg border border-border bg-background px-3 py-2 text-xs"
                />
              </div>

              <div className="space-y-2 rounded-lg border border-border/70 bg-muted/20 p-3">
                <label className="flex items-center gap-2 cursor-pointer">
                  <input
                    type="checkbox"
                    checked={autoSign}
                    onChange={(e) => setAutoSign(e.target.checked)}
                  />
                  <ShieldCheck className="h-3.5 w-3.5 text-emerald-400" />
                  <span>Ký số điện tử HMAC-SHA256 &amp; Nối chuỗi băm SHA-256 ngay</span>
                </label>
                {autoSign && (
                  <label className="flex items-center gap-2 cursor-pointer">
                    <input
                      type="checkbox"
                      checked={dispatchToApp}
                      onChange={(e) => setDispatchToApp(e.target.checked)}
                    />
                    <Send className="h-3.5 w-3.5 text-sky-400" />
                    <span>Gửi thông báo &amp; bản sao điện tử tới App Mobile người liên quan</span>
                  </label>
                )}
              </div>

              <div className="flex justify-end gap-2 pt-2 border-t border-border">
                <button
                  type="button"
                  onClick={() => setShowCreateModal(false)}
                  className="rounded-lg border border-border px-3.5 py-2 text-xs font-semibold hover:bg-accent cursor-pointer"
                >
                  Hủy
                </button>
                <button
                  type="button"
                  disabled={createMutation.isPending}
                  onClick={() =>
                    createMutation.mutate({
                      docType: newDocType,
                      refEntityId: selectedRefId,
                      operatorNotes,
                      autoSign,
                      dispatchToApp,
                    })
                  }
                  className="rounded-lg bg-primary px-4 py-2 text-xs font-bold text-primary-foreground hover:bg-primary/90 cursor-pointer disabled:opacity-50"
                >
                  {createMutation.isPending
                    ? "Đang khởi tạo..."
                    : autoSign
                      ? "Tạo, Ký số & Xem Bản A4"
                      : "Lưu Bản nháp"}
                </button>
              </div>
            </div>
          </div>
        </div>
      )}

      {selectedDoc && (
        <OfficialDocumentA4Modal
          document={selectedDoc}
          onClose={() => setSelectedDoc(null)}
          onSignNow={(id) => signMutation.mutate(id)}
          onRevokeNow={(id, reason) => revokeMutation.mutate({ docId: id, reason })}
          isBusy={signMutation.isPending || revokeMutation.isPending}
        />
      )}
    </div>
  );
}
