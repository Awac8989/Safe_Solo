import { createFileRoute } from "@tanstack/react-router";
import { useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import {
  Camera,
  CheckCircle2,
  ClipboardList,
  Clock,
  Download,
  ExternalLink,
  FileCheck2,
  MapPin,
  MessageSquarePlus,
  Mic,
  Phone,
  Search,
  Send,
  ShieldAlert,
  ShieldCheck,
} from "lucide-react";
import { Topbar } from "@/components/Topbar";
import { Tag } from "@/components/Badge";
import {
  resolveAssetUrl,
  resolveIncident,
  createOfficialDocumentApi,
  type OfficialDocumentItem,
} from "@/lib/api";
import { OfficialDocumentA4Modal } from "@/components/OfficialDocumentA4Modal";
import {
  fetchIncidentCaseDetail,
  fetchIncidentHistory,
  postIncidentOperatorNote,
  type IncidentHistoryItem,
} from "@/lib/realOpsApi";
import { exportWorkbook } from "@/lib/excel";

export const Route = createFileRoute("/incidents")({
  head: () => ({
    meta: [{ title: "Kho Sự Cố & Hồ Sơ Vụ Việc - SafeSolo TOC" }],
  }),
  component: IncidentsArchivePage,
});

const RESOLUTION_TEMPLATES = [
  "Đã liên hệ xác nhận người dùng an toàn",
  "Đã bàn giao đội cấp cứu 115 / Hiệp sĩ hỗ trợ thành công",
  "Người dùng xác nhận bấm nhầm vô ý (False Alarm)",
  "Đã phối hợp người thân ICE xử lý ổn thỏa",
];

const NOTE_CATEGORIES = [
  { value: "VERIFY_CALL", label: "Gọi xác minh" },
  { value: "DISPATCH_NOTE", label: "Ghi chú điều phối" },
  { value: "HANDOVER_NOTE", label: "Bàn giao ca trực" },
  { value: "RESOLUTION_REASON", label: "Kết quả xử lý" },
];

function formatDateTime(iso: string | null) {
  if (!iso) return "--";
  const d = new Date(iso);
  return Number.isNaN(d.getTime()) ? "--" : d.toLocaleString("vi-VN");
}

function IncidentsArchivePage() {
  const queryClient = useQueryClient();
  const [statusFilter, setStatusFilter] = useState<"ALL" | "OPEN" | "RESOLVED" | "CANCELLED">("ALL");
  const [typeFilter, setTypeFilter] = useState<"ALL" | "SOS" | "DURESS" | "MEDICAL">("ALL");
  const [search, setSearch] = useState("");
  const [selectedId, setSelectedId] = useState<string | null>(null);

  const [noteText, setNoteText] = useState("");
  const [noteCategory, setNoteCategory] = useState("VERIFY_CALL");
  const [resolveReason, setResolveReason] = useState(RESOLUTION_TEMPLATES[0]);
  const [feedback, setFeedback] = useState<string | null>(null);
  const [issuedCaseDoc, setIssuedCaseDoc] = useState<OfficialDocumentItem | null>(null);

  const issueIncidentDocMutation = useMutation({
    mutationFn: ({ incidentId, docType }: { incidentId: string; docType: string }) =>
      createOfficialDocumentApi({
        docType,
        refEntityId: incidentId,
        operatorNotes: noteText.trim() || `Lập trực tiếp từ Kho Sự cố & Hồ sơ (${selected?.type || "SOS"}).`,
        autoSign: true,
        dispatchToApp: true,
      }),
    onSuccess: (res) => {
      setIssuedCaseDoc(res.data);
      setFeedback(`Đã lập & ký số văn bản ${res.data.docNumber} thành công!`);
      setTimeout(() => setFeedback(null), 5000);
    },
  });

  const historyQuery = useQuery({
    queryKey: ["admin-incidents-history", statusFilter, typeFilter, search],
    queryFn: () =>
      fetchIncidentHistory({
        status: statusFilter,
        type: typeFilter,
        q: search.trim() || undefined,
        limit: 100,
      }),
    refetchInterval: 15_000,
  });

  const items = historyQuery.data?.data.items ?? [];
  const summary = historyQuery.data?.data.summary ?? { total: 0, open: 0, resolved: 0, cancelled: 0 };
  const selected: IncidentHistoryItem | null =
    items.find((i) => i.id === selectedId) ?? items[0] ?? null;

  const caseDetailQuery = useQuery({
    queryKey: ["admin-incident-case", selected?.id],
    queryFn: () => fetchIncidentCaseDetail(selected!.id),
    enabled: Boolean(selected?.id),
  });

  const addNoteMutation = useMutation({
    mutationFn: () =>
      postIncidentOperatorNote(selected!.id, {
        note: noteText.trim(),
        category: noteCategory,
      }),
    onSuccess: () => {
      setNoteText("");
      setFeedback("Đã lưu ghi chú trực ca vào MongoDB.");
      setTimeout(() => setFeedback(null), 3500);
      void queryClient.invalidateQueries({ queryKey: ["admin-incident-case", selected?.id] });
      void queryClient.invalidateQueries({ queryKey: ["admin-incidents-history"] });
    },
  });

  const resolveMutation = useMutation({
    mutationFn: (id: string) => resolveIncident(id, resolveReason),
    onSuccess: () => {
      setFeedback("Đã đóng sự cố và lưu lý do vào Nhật ký Hệ thống.");
      setTimeout(() => setFeedback(null), 3500);
      void queryClient.invalidateQueries({ queryKey: ["admin-incidents-history"] });
      void queryClient.invalidateQueries({ queryKey: ["admin-overview"] });
    },
  });

  const handleExport = () => {
    exportWorkbook("safesolo-incidents-history.xlsx", [
      {
        name: "Kho sự cố SOS",
        rows: items.map((item) => ({
          "Mã sự cố": item.id,
          "Nạn nhân": item.victimName,
          SĐT: item.victimPhone,
          "Phân loại": item.type,
          "Trạng thái": item.status,
          "Địa chỉ": item.address,
          "Thời điểm tạo": formatDateTime(item.createdAt),
          "Thời điểm đóng": formatDateTime(item.resolvedAt),
          "Kết quả xử lý": item.resolutionNotes,
          "Số bằng chứng": item.evidenceCount,
          "Số ghi chú ca trực": item.notesCount,
        })),
      },
    ]);
  };

  return (
    <>
      <Topbar
        title="Kho Sự Cố & Hồ Sơ Vụ Việc (Incident Case Management)"
        subtitle="Tra cứu toàn vòng đời sự cố SOS, xem bằng chứng SHA-256 và sổ ghi chú điều phối giữa các ca trực"
      />
      <div className="space-y-4 p-4 pb-12">
        {feedback && (
          <div className="flex items-center gap-2 rounded-xl border border-emerald-500/40 bg-emerald-950/30 px-3.5 py-2.5 text-xs font-semibold text-emerald-300">
            <CheckCircle2 className="h-4 w-4 text-emerald-400 shrink-0" />
            <span>{feedback}</span>
          </div>
        )}

        {/* Summary & Filter Toolbar */}
        <div className="flex flex-wrap items-center justify-between gap-3 rounded-xl border border-border bg-card p-3">
          <div className="flex flex-wrap items-center gap-2">
            {(
              [
                { key: "ALL", label: `Tất cả (${summary.total})` },
                { key: "OPEN", label: `Đang mở (${summary.open})` },
                { key: "RESOLVED", label: `Đã xử lý (${summary.resolved})` },
                { key: "CANCELLED", label: `Hủy báo nhầm (${summary.cancelled})` },
              ] as const
            ).map((btn) => (
              <button
                key={btn.key}
                type="button"
                onClick={() => setStatusFilter(btn.key)}
                className={`rounded-lg px-2.5 py-1.5 text-xs font-semibold transition cursor-pointer ${
                  statusFilter === btn.key
                    ? "bg-primary text-primary-foreground"
                    : "border border-border bg-background text-muted-foreground hover:text-foreground"
                }`}
              >
                {btn.label}
              </button>
            ))}

            <select
              value={typeFilter}
              onChange={(e) => setTypeFilter(e.target.value as typeof typeFilter)}
              className="rounded-lg border border-border bg-background px-2.5 py-1.5 text-xs font-medium text-foreground outline-none"
            >
              <option value="ALL">Mọi phân loại</option>
              <option value="SOS">SOS Khẩn cấp</option>
              <option value="MEDICAL">Y tế / Đột quỵ / Té ngã</option>
              <option value="DURESS">Mã im lặng (Duress)</option>
            </select>
          </div>

          <div className="flex items-center gap-2">
            <div className="flex items-center gap-1.5 rounded-lg border border-border bg-background px-2.5 py-1.5 text-xs">
              <Search className="h-3.5 w-3.5 text-muted-foreground" />
              <input
                type="text"
                value={search}
                onChange={(e) => setSearch(e.target.value)}
                placeholder="Tìm tên, SĐT, mã ca..."
                className="w-44 bg-transparent outline-none text-foreground placeholder:text-muted-foreground"
              />
            </div>
            <button
              type="button"
              onClick={handleExport}
              className="inline-flex items-center gap-1.5 rounded-lg border border-border bg-background px-3 py-1.5 text-xs font-semibold hover:bg-accent cursor-pointer"
            >
              <Download className="h-3.5 w-3.5" /> Xuất Excel
            </button>
          </div>
        </div>

        {/* Main Master-Detail Layout */}
        <div className="grid gap-4 lg:grid-cols-12">
          {/* Left: Incident Table */}
          <div className="lg:col-span-7 overflow-hidden rounded-xl border border-border bg-card">
            {historyQuery.isLoading ? (
              <div className="p-10 text-center text-xs text-muted-foreground">Đang tải kho sự cố...</div>
            ) : items.length === 0 ? (
              <div className="p-10 text-center text-xs text-muted-foreground">
                Không có sự cố nào phù hợp bộ lọc hiện tại.
              </div>
            ) : (
              <div className="max-h-[68vh] overflow-x-auto overflow-y-auto">
                <table className="w-full text-left text-xs">
                  <thead className="sticky top-0 border-b border-border bg-card text-[11px] uppercase text-muted-foreground">
                    <tr>
                      <th className="px-3.5 py-2.5">Nạn nhân &amp; Mã ca</th>
                      <th className="px-3.5 py-2.5">Loại</th>
                      <th className="px-3.5 py-2.5">Trạng thái</th>
                      <th className="px-3.5 py-2.5">Thời gian</th>
                      <th className="px-3.5 py-2.5 text-right">Hồ sơ</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y divide-border/60">
                    {items.map((item) => {
                      const active = selected?.id === item.id;
                      return (
                        <tr
                          key={item.id}
                          onClick={() => setSelectedId(item.id)}
                          className={`cursor-pointer transition ${
                            active ? "bg-primary/10" : "hover:bg-accent/40"
                          }`}
                        >
                          <td className="px-3.5 py-2.5">
                            <div className="font-semibold text-foreground">{item.victimName}</div>
                            <div className="text-[10px] font-mono text-muted-foreground">
                              {item.victimPhone || "--"} · #{item.id.slice(-8)}
                            </div>
                          </td>
                          <td className="px-3.5 py-2.5">
                            <Tag tone={item.type === "DURESS" ? "warning" : item.type === "MEDICAL" ? "sos" : "info"}>
                              {item.type}
                            </Tag>
                          </td>
                          <td className="px-3.5 py-2.5">
                            <Tag
                              tone={
                                item.status === "OPEN"
                                  ? "sos"
                                  : item.status === "CANCELLED"
                                    ? "warning"
                                    : "success"
                              }
                            >
                              {item.status === "OPEN"
                                ? "Đang mở"
                                : item.status === "CANCELLED"
                                  ? "Hủy nhầm"
                                  : "Đã xử lý"}
                            </Tag>
                          </td>
                          <td className="px-3.5 py-2.5 text-[11px] text-muted-foreground">
                            {formatDateTime(item.createdAt)}
                          </td>
                          <td className="px-3.5 py-2.5 text-right font-mono text-[10px] text-muted-foreground">
                            {item.notesCount} ghi chú · {item.evidenceCount} tệp
                          </td>
                        </tr>
                      );
                    })}
                  </tbody>
                </table>
              </div>
            )}
          </div>

          {/* Right: Case Detail + Operator Notes + Evidence */}
          <div className="lg:col-span-5 rounded-xl border border-border bg-card p-4 space-y-4">
            {!selected ? (
              <div className="py-12 text-center text-xs text-muted-foreground">
                Chọn một sự cố bên trái để xem hồ sơ chi tiết, bằng chứng và sổ ghi chú ca trực.
              </div>
            ) : (
              <>
                <div className="flex items-start justify-between gap-2 border-b border-border pb-3">
                  <div>
                    <div className="flex items-center gap-2">
                      <h3 className="text-sm font-bold text-foreground">{selected.victimName}</h3>
                      <Tag tone={selected.status === "OPEN" ? "sos" : selected.status === "CANCELLED" ? "warning" : "success"}>
                        {selected.status}
                      </Tag>
                    </div>
                    <div className="text-[11px] font-mono text-muted-foreground mt-0.5">
                      ID: {selected.id} · Nguồn: {selected.source}
                    </div>
                  </div>
                  {selected.victimPhone && (
                    <a
                      href={`tel:${selected.victimPhone}`}
                      className="inline-flex items-center gap-1 rounded-lg bg-emerald-600 px-2.5 py-1.5 text-[11px] font-bold text-white hover:bg-emerald-500"
                    >
                      <Phone className="h-3 w-3" /> {selected.victimPhone}
                    </a>
                  )}
                </div>

                {/* Location & Resolution */}
                <div className="space-y-2 text-xs">
                  <div className="rounded-lg border border-border/70 bg-background/60 p-2.5 space-y-1">
                    <div className="flex items-center justify-between gap-2">
                      <span className="font-semibold text-foreground flex items-center gap-1">
                        <MapPin className="h-3.5 w-3.5 text-rose-400" /> Vị trí sự cố
                      </span>
                      {selected.location && (
                        <a
                          href={`https://www.google.com/maps?q=${selected.location.lat},${selected.location.lng}`}
                          target="_blank"
                          rel="noreferrer"
                          className="inline-flex items-center gap-1 text-[11px] text-sky-400 hover:underline"
                        >
                          <ExternalLink className="h-3 w-3" /> Google Maps
                        </a>
                      )}
                    </div>
                    <div className="text-muted-foreground">{selected.address}</div>
                    <div className="text-[11px] text-muted-foreground flex items-center gap-3 pt-1">
                      <span className="inline-flex items-center gap-1">
                        <Clock className="h-3 w-3" /> Mở: {formatDateTime(selected.createdAt)}
                      </span>
                      {selected.resolvedAt && <span>Đóng: {formatDateTime(selected.resolvedAt)}</span>}
                    </div>
                  </div>

                  {selected.resolutionNotes && (
                    <div className="rounded-lg border border-emerald-500/30 bg-emerald-950/15 p-2.5 text-[11px]">
                      <div className="font-semibold text-emerald-400">Kết quả xử lý đã lưu:</div>
                      <div className="text-foreground mt-0.5">{selected.resolutionNotes}</div>
                    </div>
                  )}

                  {/* Quick Close Open Incident with Standardized Reason */}
                  {selected.status === "OPEN" && (
                    <div className="rounded-lg border border-rose-500/35 bg-rose-950/15 p-3 space-y-2">
                      <div className="text-[11px] font-bold text-rose-300 flex items-center gap-1.5">
                        <ShieldAlert className="h-3.5 w-3.5" /> Đóng sự cố đang mở (chọn lý do chuẩn hóa)
                      </div>
                      <select
                        value={resolveReason}
                        onChange={(e) => setResolveReason(e.target.value)}
                        className="w-full rounded-lg border border-border bg-background px-2.5 py-1.5 text-xs outline-none"
                      >
                        {RESOLUTION_TEMPLATES.map((tpl) => (
                          <option key={tpl} value={tpl}>
                            {tpl}
                          </option>
                        ))}
                      </select>
                      <button
                        type="button"
                        disabled={resolveMutation.isPending}
                        onClick={() => resolveMutation.mutate(selected.id)}
                        className="w-full inline-flex items-center justify-center gap-1.5 rounded-lg bg-emerald-600 hover:bg-emerald-500 py-1.5 text-xs font-bold text-white cursor-pointer disabled:opacity-60"
                      >
                        <ShieldCheck className="h-3.5 w-3.5" />
                        {resolveMutation.isPending ? "Đang đóng sự cố..." : "Xác nhận đóng sự cố"}
                      </button>
                    </div>
                  )}
                </div>

                {/* Blackbox Evidence List */}
                <div className="space-y-2 border-t border-border pt-3">
                  <div className="flex items-center justify-between text-xs font-bold text-foreground">
                    <span className="flex items-center gap-1.5">
                      <FileCheck2 className="h-3.5 w-3.5 text-sky-400" />
                      Bằng chứng Hộp đen (SHA-256)
                    </span>
                    <span className="font-mono text-[10px] text-muted-foreground">
                      {caseDetailQuery.data?.data.evidences.length ?? 0} gói
                    </span>
                  </div>
                  {(caseDetailQuery.data?.data.evidences ?? []).length === 0 ? (
                    <p className="text-[11px] text-muted-foreground">
                      Không có tệp ảnh/âm thanh đính kèm cho sự cố này.
                    </p>
                  ) : (
                    <div className="space-y-1.5 max-h-36 overflow-y-auto">
                      {(caseDetailQuery.data?.data.evidences ?? []).map((ev) => (
                        <div
                          key={ev.id}
                          className="rounded-lg border border-border/70 bg-background/60 p-2 text-[11px] space-y-1"
                        >
                          <div className="flex items-center justify-between">
                            <span className="font-semibold text-foreground">
                              #{ev.sequenceNumber} · {ev.triggerSource}
                            </span>
                            <span className="text-[10px] text-muted-foreground">
                              {formatDateTime(ev.createdAt)}
                            </span>
                          </div>
                          {ev.evidenceHash && (
                            <div className="font-mono text-[10px] text-emerald-400 truncate">
                              SHA-256: {ev.evidenceHash}
                            </div>
                          )}
                          <div className="flex items-center gap-2">
                            {ev.photoUrl && (
                              <a
                                href={resolveAssetUrl(ev.photoUrl)}
                                target="_blank"
                                rel="noreferrer"
                                className="inline-flex items-center gap-1 text-sky-400 hover:underline"
                              >
                                <Camera className="h-3 w-3" /> Xem ảnh
                              </a>
                            )}
                            {ev.audioUrl && (
                              <a
                                href={resolveAssetUrl(ev.audioUrl)}
                                target="_blank"
                                rel="noreferrer"
                                className="inline-flex items-center gap-1 text-amber-400 hover:underline"
                              >
                                <Mic className="h-3 w-3" /> Nghe ghi âm
                              </a>
                            )}
                          </div>
                        </div>
                      ))}
                    </div>
                  )}
                </div>

                {/* Nhóm 38: Lập & Ký Văn bản Pháp lý 1 chạm trực tiếp từ Hồ sơ vụ việc */}
                <div className="flex flex-wrap items-center gap-2 border-t border-border pt-3">
                  <button
                    type="button"
                    disabled={issueIncidentDocMutation.isPending}
                    onClick={() =>
                      issueIncidentDocMutation.mutate({
                        incidentId: selected.id,
                        docType: "BIEN_BAN_BAN_GIAO_115",
                      })
                    }
                    className="inline-flex items-center gap-1.5 rounded-lg border border-sky-500/40 bg-sky-500/15 px-3 py-1.5 text-[11px] font-bold text-sky-300 hover:bg-sky-500/25 cursor-pointer"
                  >
                    <FileCheck2 className="h-3.5 w-3.5" /> Lập &amp; Ký Phiếu Bàn giao 115 (BB-115)
                  </button>
                  <button
                    type="button"
                    disabled={issueIncidentDocMutation.isPending}
                    onClick={() =>
                      issueIncidentDocMutation.mutate({
                        incidentId: selected.id,
                        docType: "BIEN_BAN_XU_LY_GIAN_LAN_SOS",
                      })
                    }
                    className="inline-flex items-center gap-1.5 rounded-lg border border-rose-500/40 bg-rose-500/15 px-3 py-1.5 text-[11px] font-bold text-rose-300 hover:bg-rose-500/25 cursor-pointer"
                  >
                    <ShieldAlert className="h-3.5 w-3.5" /> Lập Biên bản Báo giả / Phục kích (BB-GL)
                  </button>
                </div>

                {/* Operator Case Notes (MongoDB Persisted) */}
                <div className="space-y-2.5 border-t border-border pt-3">
                  <div className="flex items-center justify-between text-xs font-bold text-foreground">
                    <span className="flex items-center gap-1.5">
                      <ClipboardList className="h-3.5 w-3.5 text-amber-400" />
                      Sổ Ghi Chú Trực Ca (Lưu MongoDB)
                    </span>
                    <span className="font-mono text-[10px] text-muted-foreground">
                      {caseDetailQuery.data?.data.notes.length ?? 0} ghi chú
                    </span>
                  </div>

                  <div className="space-y-2">
                    <div className="flex gap-2">
                      <select
                        value={noteCategory}
                        onChange={(e) => setNoteCategory(e.target.value)}
                        className="rounded-lg border border-border bg-background px-2 py-1.5 text-[11px] font-medium outline-none"
                      >
                        {NOTE_CATEGORIES.map((c) => (
                          <option key={c.value} value={c.value}>
                            {c.label}
                          </option>
                        ))}
                      </select>
                      <input
                        type="text"
                        value={noteText}
                        onChange={(e) => setNoteText(e.target.value)}
                        placeholder="Ghi nhận kết quả gọi xác minh / bàn giao ca..."
                        className="flex-1 rounded-lg border border-border bg-background px-2.5 py-1.5 text-xs outline-none focus:border-primary"
                      />
                      <button
                        type="button"
                        disabled={!noteText.trim() || addNoteMutation.isPending}
                        onClick={() => addNoteMutation.mutate()}
                        className="inline-flex items-center gap-1 rounded-lg bg-primary px-3 py-1.5 text-xs font-bold text-primary-foreground hover:bg-primary/90 disabled:opacity-50 cursor-pointer"
                      >
                        <MessageSquarePlus className="h-3.5 w-3.5" /> Lưu
                      </button>
                    </div>

                    <div className="space-y-1.5 max-h-48 overflow-y-auto">
                      {(caseDetailQuery.data?.data.notes ?? []).length === 0 ? (
                        <p className="text-[11px] text-muted-foreground">
                          Chưa có ghi chú trực ca nào cho sự cố này.
                        </p>
                      ) : (
                        (caseDetailQuery.data?.data.notes ?? []).map((n) => (
                          <div
                            key={n.id}
                            className="rounded-lg border border-border/70 bg-background/60 p-2.5 text-xs space-y-1"
                          >
                            <div className="flex items-center justify-between gap-2 text-[10px]">
                              <span className="font-bold text-sky-400">
                                {n.actorName} {n.badgeNumber ? `(${n.badgeNumber})` : ""}
                              </span>
                              <span className="text-muted-foreground">{formatDateTime(n.createdAt)}</span>
                            </div>
                            <p className="text-foreground leading-relaxed">{n.note}</p>
                            <div className="text-[10px] font-mono text-muted-foreground">
                              Phân loại: {NOTE_CATEGORIES.find((c) => c.value === n.category)?.label || n.category}
                            </div>
                          </div>
                        ))
                      )}
                    </div>
                  </div>
                </div>
              </>
            )}
          </div>
        </div>
      </div>
      {issuedCaseDoc && (
        <OfficialDocumentA4Modal
          document={issuedCaseDoc}
          onClose={() => setIssuedCaseDoc(null)}
        />
      )}
    </>
  );
}
