import { createFileRoute } from "@tanstack/react-router";
import { useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import {
  BrainCircuit,
  CheckCircle2,
  Database,
  Download,
  FileSignature,
  Filter,
  History,
  Layers,
  ShieldAlert,
  ShieldCheck,
  Sparkles,
  ThumbsDown,
  ThumbsUp,
  AlertTriangle,
  Activity,
  Cpu,
} from "lucide-react";
import {
  BarChart,
  Bar,
  XAxis,
  YAxis,
  CartesianGrid,
  Tooltip,
  ResponsiveContainer,
} from "recharts";
import { Topbar } from "@/components/Topbar";
import { OfficialDocumentA4Modal } from "@/components/OfficialDocumentA4Modal";
import { CaseClaimLockBanner } from "@/components/CaseClaimLockBanner";
import { useAdminAuth } from "@/context/AdminAuthContext";
import {
  bulkLabelTelemetryApi,
  fetchDecisionQueue,
  fetchDecisionHistory,
  executeAdminDecisionApi,
  fetchMlPipelineHealth,
  fetchMlTelemetryRecords,
  labelMlTelemetryApi,
  downloadMlDatasetExport,
  type DecisionQueueItem,
  type OfficialDocumentItem,
} from "@/lib/api";

export const Route = createFileRoute("/decisions")({
  head: () => ({
    meta: [{ title: "Phán đoán AI & Dữ liệu Học máy - SafeSolo TOC" }],
  }),
  component: AiDecisionsAndDataOpsPage,
});

const CASE_TYPE_LABELS: Record<string, string> = {
  SOS_DISPATCH: "Điều phối SOS (ML-4)",
  AMBUSH_FRAUD_REVIEW: "Nghi bẫy / Báo giả (ML-5)",
  KYC_APPROVAL: "Thẩm định KYC 6 Ngạch",
  ESCROW_COLLUSION: "Kiểm toán Thưởng Escrow",
  WELFARE_INTERVENTION: "Cảnh báo Sức khỏe 7 ngày (ML-3)",
  SAFETY_REPORT: "Phản ánh An toàn",
};

function AiDecisionsAndDataOpsPage() {
  const qc = useQueryClient();
  const { adminUser } = useAdminAuth();
  const [activeTab, setActiveTab] = useState<"queue" | "pipeline" | "telemetry" | "history">("queue");
  const [caseTypeFilter, setCaseTypeFilter] = useState("ALL");
  const [selectedQueueId, setSelectedQueueId] = useState<string | null>(null);
  const [justification, setJustification] = useState("");
  const [autoIssueDocument, setAutoIssueDocument] = useState(true);
  const [selectedHeroIds, setSelectedHeroIds] = useState<string[]>([]);
  const [notice, setNotice] = useState<string | null>(null);
  const [previewDoc, setPreviewDoc] = useState<OfficialDocumentItem | null>(null);

  // Telemetry filters
  const [modelFilter, setModelFilter] = useState("ALL");
  const [hitlFilter, setHitlFilter] = useState("ALL");
  const [selectedTelemetryIds, setSelectedTelemetryIds] = useState<string[]>([]);
  const [exporting, setExporting] = useState(false);

  const queueQuery = useQuery({
    queryKey: ["admin-decisions-queue", caseTypeFilter],
    queryFn: () => fetchDecisionQueue(caseTypeFilter),
    refetchInterval: 15_000,
  });

  const historyQuery = useQuery({
    queryKey: ["admin-decisions-history"],
    queryFn: () => fetchDecisionHistory(40),
  });

  const pipelineQuery = useQuery({
    queryKey: ["admin-ml-pipeline-health"],
    queryFn: () => fetchMlPipelineHealth(30),
    refetchInterval: 30_000,
  });

  const telemetryQuery = useQuery({
    queryKey: ["admin-ml-telemetry-records", modelFilter, hitlFilter],
    queryFn: () =>
      fetchMlTelemetryRecords({
        modelId: modelFilter,
        hitlStatus: hitlFilter,
        limit: 80,
      }),
    refetchInterval: 20_000,
  });

  const executeMutation = useMutation({
    mutationFn: executeAdminDecisionApi,
    onSuccess: (res) => {
      const issued = res.data.issuedDocument;
      setJustification("");
      setSelectedHeroIds([]);
      setNotice(
        issued
          ? `Đã thực thi phán quyết & tự động ký ban hành văn bản ${issued.docNumber}!`
          : "Đã thực thi phán quyết, ghi nhận HITL và cập nhật Audit Log!",
      );
      if (issued) {
        setPreviewDoc(issued);
      }
      setTimeout(() => setNotice(null), 6000);
      void qc.invalidateQueries({ queryKey: ["admin-decisions-queue"] });
      void qc.invalidateQueries({ queryKey: ["admin-decisions-history"] });
      void qc.invalidateQueries({ queryKey: ["admin-ml-pipeline-health"] });
      void qc.invalidateQueries({ queryKey: ["admin-ml-telemetry-records"] });
      void qc.invalidateQueries({ queryKey: ["admin-official-documents"] });
    },
    onError: (err: Error) => {
      setNotice(`Không thể thực thi: ${err.message}`);
    },
  });

  const labelMutation = useMutation({
    mutationFn: ({ id, hitlStatus }: { id: string; hitlStatus: string }) =>
      labelMlTelemetryApi(id, { hitlStatus }),
    onSuccess: () => {
      setNotice("Đã lưu nhãn kiểm chứng thực tế (HITL Ground-Truth) vào Feature Store!");
      setTimeout(() => setNotice(null), 3500);
      void qc.invalidateQueries({ queryKey: ["admin-ml-telemetry-records"] });
      void qc.invalidateQueries({ queryKey: ["admin-ml-pipeline-health"] });
    },
  });

  const bulkLabelMutation = useMutation({
    mutationFn: ({ recordIds, hitlStatus }: { recordIds: string[]; hitlStatus: string }) =>
      bulkLabelTelemetryApi(recordIds, hitlStatus, "Gán nhãn HITL hàng loạt bởi TOC"),
    onSuccess: (res, vars) => {
      setSelectedTelemetryIds([]);
      setNotice(`Đã gán nhãn ${vars.hitlStatus} hàng loạt cho ${res.data.updatedCount} bản ghi AI!`);
      setTimeout(() => setNotice(null), 4500);
      void qc.invalidateQueries({ queryKey: ["admin-ml-telemetry-records"] });
      void qc.invalidateQueries({ queryKey: ["admin-ml-pipeline-health"] });
    },
    onError: (err: Error) => setNotice(`Lỗi gán nhãn hàng loạt: ${err.message}`),
  });

  const queueItems = queueQuery.data?.data.items ?? [];
  const selectedItem: DecisionQueueItem | null =
    queueItems.find((i) => i.queueId === selectedQueueId) ?? queueItems[0] ?? null;

  const pipeline = pipelineQuery.data?.data;
  const telemetryRecords = telemetryQuery.data?.data ?? [];
  const historyData = historyQuery.data?.data;

  const handleRunDecision = (acceptAi: boolean, overrideAction?: string) => {
    if (!selectedItem) return;
    const chosenAction = overrideAction || selectedItem.aiAssessment.recommendedAction;
    const heroCandidates = selectedItem.aiAssessment.topHeroCandidates || [];
    const volunteerIds =
      selectedHeroIds.length > 0
        ? selectedHeroIds
        : heroCandidates.slice(0, 1).map((h) => h.id);

    executeMutation.mutate({
      caseType: selectedItem.caseType,
      refEntityId: selectedItem.refEntityId,
      chosenAction,
      acceptAiRecommendation: acceptAi,
      justification:
        justification.trim() ||
        (acceptAi
          ? `Đồng thuận khuyến nghị AI (${selectedItem.aiAssessment.recommendedActionLabelVi})`
          : "Điều phối viên điều chỉnh thủ công theo bối cảnh thực tế hiện trường"),
      autoIssueDocument,
      subjectUserId: selectedItem.subjectUserId,
      subjectName: selectedItem.subjectName,
      aiAssessmentSnapshot: selectedItem.aiAssessment as unknown as Record<string, unknown>,
      extraParams: {
        urgencyScore: selectedItem.urgencyScore,
        severity: selectedItem.severity,
        volunteerIds,
        alsoAlertGuardian: selectedItem.severity === "HIGH" || selectedItem.severity === "CRITICAL",
      },
    });
  };

  const handleExportDataset = async (format: "jsonl" | "csv") => {
    setExporting(true);
    try {
      await downloadMlDatasetExport({ modelId: modelFilter, format, onlyVerified: false });
      setNotice(`Đã tải xuống bộ dữ liệu sạch (${format.toUpperCase()}, đã loại bỏ PII)!`);
      setTimeout(() => setNotice(null), 4000);
    } catch (err) {
      setNotice((err as Error).message);
    } finally {
      setExporting(false);
    }
  };

  return (
    <div className="flex flex-1 flex-col min-h-0">
      <Topbar
        title="Trung tâm Phán đoán AI & Dữ liệu Học máy (ML Data Ops)"
        subtitle="Vòng lặp khép kín: Thu thập & Làm sạch dữ liệu → Phán đoán 6 mô hình ML + XAI → Thực thi & Gán nhãn HITL → Ban hành Văn bản Ký số"
      />

      <div className="flex-1 overflow-y-auto p-4 md:p-6 space-y-5">
        {notice && (
          <div className="rounded-xl border border-emerald-500/30 bg-emerald-500/10 px-4 py-2.5 text-xs font-semibold text-emerald-300 flex items-center justify-between gap-2">
            <span className="flex items-center gap-2">
              <CheckCircle2 className="h-4 w-4 shrink-0" />
              {notice}
            </span>
            <button
              type="button"
              onClick={() => setNotice(null)}
              className="text-emerald-200 hover:underline cursor-pointer"
            >
              Đóng
            </button>
          </div>
        )}

        {/* Top 4 Operational KPIs */}
        <div className="grid grid-cols-2 lg:grid-cols-4 gap-3">
          <div className="rounded-xl border border-border bg-card p-4">
            <p className="text-xs text-muted-foreground">Hồ sơ chờ phán đoán</p>
            <p className="text-2xl font-bold mt-1 tabular-nums">
              {queueQuery.data?.data.totalPending ?? 0}
            </p>
            <p className="text-[11px] text-rose-400 mt-0.5">
              {queueQuery.data?.data.criticalCount ?? 0} ca khẩn cấp · {queueQuery.data?.data.highCount ?? 0} ca ưu tiên cao
            </p>
          </div>
          <div className="rounded-xl border border-border bg-card p-4">
            <p className="text-xs text-muted-foreground">Mẫu dữ liệu ML đã thu thập (30 ngày)</p>
            <p className="text-2xl font-bold mt-1 tabular-nums">
              {pipeline?.summary.totalCollected ?? 0}
            </p>
            <p className="text-[11px] text-emerald-400 mt-0.5">
              Độ đầy đủ TB: {pipeline?.summary.avgCompletenessPct ?? 100}% · Đã gán HITL: {pipeline?.summary.verifiedHitlCount ?? 0}
            </p>
          </div>
          <div className="rounded-xl border border-border bg-card p-4">
            <p className="text-xs text-muted-foreground">Độ đồng thuận AI ↔ Admin TOC</p>
            <p className="text-2xl font-bold mt-1 tabular-nums">
              {historyData?.agreementRatePct ?? 100}%
            </p>
            <p className="text-[11px] text-muted-foreground mt-0.5">
              Tổng {historyData?.totalDecided ?? 0} phán quyết đã lưu kiểm toán
            </p>
          </div>
          <div className="rounded-xl border border-border bg-card p-4">
            <p className="text-xs text-muted-foreground">Độ chính xác Sống (HITL Precision)</p>
            <p className="text-2xl font-bold mt-1 tabular-nums">
              {pipeline?.summary.livePrecisionPct != null ? `${pipeline.summary.livePrecisionPct}%` : "Chờ nhãn"}
            </p>
            <p className="text-[11px] text-sky-400 mt-0.5">
              Lá chắn an toàn đã chặn: {pipeline?.summary.safetyGuardsTriggeredCount ?? 0} lần
            </p>
          </div>
        </div>

        {/* 4 Tab Switcher */}
        <div className="flex flex-wrap items-center gap-2 border-b border-border pb-2">
          {[
            { id: "queue", label: `Hàng đợi Phán đoán (${queueItems.length})`, icon: BrainCircuit },
            { id: "pipeline", label: "Thu thập & Chất lượng Dữ liệu", icon: Database },
            { id: "telemetry", label: `Nhật ký Suy luận & Gán nhãn HITL (${telemetryRecords.length})`, icon: Cpu },
            { id: "history", label: `Lịch sử Phán quyết (${historyData?.totalDecided ?? 0})`, icon: History },
          ].map((tab) => {
            const Icon = tab.icon;
            return (
              <button
                key={tab.id}
                type="button"
                onClick={() => setActiveTab(tab.id as typeof activeTab)}
                className={`inline-flex items-center gap-1.5 rounded-lg px-3.5 py-2 text-xs font-semibold transition cursor-pointer ${
                  activeTab === tab.id
                    ? "bg-primary text-primary-foreground shadow-sm"
                    : "text-muted-foreground hover:bg-accent hover:text-foreground"
                }`}
              >
                <Icon className="h-3.5 w-3.5" />
                {tab.label}
              </button>
            );
          })}
        </div>

        {/* TAB 1: UNIFIED AI DECISION QUEUE */}
        {activeTab === "queue" && (
          <div className="space-y-4">
            <div className="flex flex-wrap items-center gap-2">
              <Filter className="h-3.5 w-3.5 text-muted-foreground" />
              {[
                { v: "ALL", l: "Tất cả nghiệp vụ" },
                { v: "SOS_DISPATCH", l: "SOS (ML-4)" },
                { v: "AMBUSH_FRAUD_REVIEW", l: "Nghi bẫy (ML-5)" },
                { v: "KYC_APPROVAL", l: "KYC 6 Ngạch" },
                { v: "ESCROW_COLLUSION", l: "Escrow Gian lận" },
                { v: "WELFARE_INTERVENTION", l: "Sức khỏe 7 ngày (ML-3)" },
              ].map((f) => (
                <button
                  key={f.v}
                  type="button"
                  onClick={() => setCaseTypeFilter(f.v)}
                  className={`rounded-full px-3 py-1 text-xs font-medium border cursor-pointer ${
                    caseTypeFilter === f.v
                      ? "border-primary bg-primary/15 text-primary"
                      : "border-border bg-card text-muted-foreground hover:text-foreground"
                  }`}
                >
                  {f.l}
                </button>
              ))}
            </div>

            {queueItems.length === 0 ? (
              <div className="rounded-xl border border-border bg-card p-10 text-center space-y-2">
                <ShieldCheck className="h-10 w-10 text-emerald-400 mx-auto" />
                <p className="text-sm font-semibold">Không còn hồ sơ tồn đọng cần phán quyết</p>
                <p className="text-xs text-muted-foreground">
                  Hệ thống tự động quét 15 giây/lần khi có SOS mới, hồ sơ KYC, khoản thưởng Escrow hoặc cảnh báo suy giảm sức khỏe ML-3.
                </p>
              </div>
            ) : (
              <div className="grid grid-cols-1 lg:grid-cols-12 gap-4">
                {/* Left Queue List */}
                <div className="lg:col-span-5 space-y-2.5 max-h-[680px] overflow-y-auto pr-1">
                  {queueItems.map((item) => {
                    const isSelected = selectedItem?.queueId === item.queueId;
                    return (
                      <button
                        key={item.queueId}
                        type="button"
                        onClick={() => {
                          setSelectedQueueId(item.queueId);
                          setSelectedHeroIds([]);
                        }}
                        className={`w-full text-left rounded-xl border p-3.5 transition cursor-pointer ${
                          isSelected
                            ? "border-primary bg-primary/10 ring-1 ring-primary/30"
                            : "border-border bg-card hover:border-primary/40"
                        }`}
                      >
                        <div className="flex items-center justify-between gap-2 mb-1">
                          <span className="text-[10px] font-bold uppercase tracking-wider px-2 py-0.5 rounded bg-muted text-foreground">
                            {CASE_TYPE_LABELS[item.caseType] || item.caseType}
                          </span>
                          <span
                            className={`text-[10px] font-mono font-bold px-2 py-0.5 rounded-full ${
                              item.severity === "CRITICAL"
                                ? "bg-rose-500/20 text-rose-400"
                                : item.severity === "HIGH"
                                  ? "bg-amber-500/20 text-amber-400"
                                  : "bg-sky-500/20 text-sky-400"
                            }`}
                          >
                            Ưu tiên {item.urgencyScore}/100
                          </span>
                        </div>
                        <p className="text-sm font-bold text-foreground truncate">{item.subjectName}</p>
                        <p className="text-xs text-muted-foreground line-clamp-2 mt-0.5">
                          {item.contextSummary}
                        </p>
                        <div className="mt-2 flex flex-wrap gap-1">
                          {item.aiAssessment.primaryModels.map((m) => (
                            <span
                              key={m}
                              className="text-[10px] font-mono rounded bg-primary/10 text-primary px-1.5 py-0.5"
                            >
                              {m}
                            </span>
                          ))}
                        </div>
                      </button>
                    );
                  })}
                </div>

                {/* Right AI Decision Brief & Action Panel */}
                {selectedItem && (
                  <div className="lg:col-span-7 rounded-xl border border-border bg-card p-5 space-y-4">
                    <div className="flex flex-wrap items-start justify-between gap-2 border-b border-border pb-3">
                      <div>
                        <span className="text-[11px] font-mono text-primary font-semibold">
                          {CASE_TYPE_LABELS[selectedItem.caseType]} · REF #{selectedItem.refEntityId.slice(0, 12)}
                        </span>
                        <h3 className="text-lg font-bold mt-0.5">{selectedItem.subjectName}</h3>
                        <p className="text-xs text-muted-foreground">{selectedItem.contextSummary}</p>
                      </div>
                      <div className="text-right">
                        <p className="text-[11px] text-muted-foreground">Độ tin cậy mô hình</p>
                        <p className="text-xl font-bold font-mono text-primary">
                          {Math.round((selectedItem.aiAssessment.confidence || 0.85) * 100)}%
                        </p>
                      </div>
                    </div>

                    {/* Real-time Anti-Collision Case Lock (Nhóm 39) */}
                    <CaseClaimLockBanner
                      entityType="DECISION"
                      entityId={selectedItem.refEntityId}
                    />

                    {/* AI Recommendation Box */}
                    <div className="rounded-xl border border-primary/30 bg-primary/8 p-4 space-y-2">
                      <div className="flex items-center gap-2 text-xs font-bold text-primary">
                        <Sparkles className="h-4 w-4" />
                        PHÁN ĐOÁN &amp; KIẾN NGHỊ TỪ HỆ THỐNG HỌC MÁY
                      </div>
                      <p className="text-sm font-bold text-foreground">
                        {selectedItem.aiAssessment.recommendedActionLabelVi}
                      </p>
                      <p className="text-xs text-muted-foreground leading-relaxed">
                        {selectedItem.aiAssessment.summaryVi}
                      </p>
                      <div className="flex flex-wrap gap-1.5 pt-1">
                        {selectedItem.aiAssessment.hardGuardrails.map((g) => (
                          <span
                            key={g}
                            className="inline-flex items-center gap-1 rounded-md border border-amber-500/30 bg-amber-500/10 px-2 py-0.5 text-[10px] font-mono font-semibold text-amber-300"
                          >
                            <ShieldAlert className="h-3 w-3" /> {g}
                          </span>
                        ))}
                      </div>
                    </div>

                    {/* Top-3 XAI Drivers */}
                    {selectedItem.aiAssessment.xaiTopDrivers.length > 0 && (
                      <div className="space-y-2">
                        <p className="text-xs font-semibold text-foreground/90">
                          Cơ sở giải thích (XAI Feature Attributions)
                        </p>
                        <div className="space-y-1.5">
                          {selectedItem.aiAssessment.xaiTopDrivers.slice(0, 4).map((d, idx) => (
                            <div
                              key={idx}
                              className="flex items-center justify-between gap-3 rounded-lg border border-border/70 bg-muted/20 px-3 py-2 text-xs"
                            >
                              <span className="font-medium text-foreground">
                                {d.labelVi || d.feature}
                              </span>
                              {d.contribution != null && (
                                <span className="font-mono text-[11px] font-bold text-amber-400">
                                  +{Number(d.contribution).toFixed(2)}
                                </span>
                              )}
                            </div>
                          ))}
                        </div>
                      </div>
                    )}

                    {/* ML-4 Hero Candidates (if SOS Dispatch) */}
                    {selectedItem.aiAssessment.topHeroCandidates &&
                      selectedItem.aiAssessment.topHeroCandidates.length > 0 && (
                        <div className="space-y-2">
                          <p className="text-xs font-semibold text-foreground/90">
                            Ứng viên Hiệp sĩ xếp hạng bởi ML-4 (ETA &amp; Xác suất nhận ca)
                          </p>
                          <div className="grid grid-cols-1 md:grid-cols-2 gap-2">
                            {selectedItem.aiAssessment.topHeroCandidates.map((h) => {
                              const picked = selectedHeroIds.includes(h.id);
                              return (
                                <button
                                  key={h.id}
                                  type="button"
                                  onClick={() =>
                                    setSelectedHeroIds((prev) =>
                                      prev.includes(h.id)
                                        ? prev.filter((x) => x !== h.id)
                                        : [...prev, h.id],
                                    )
                                  }
                                  className={`text-left rounded-lg border p-2.5 text-xs transition cursor-pointer ${
                                    picked
                                      ? "border-emerald-500 bg-emerald-500/15"
                                      : "border-border bg-muted/20 hover:border-primary/40"
                                  }`}
                                >
                                  <div className="flex justify-between font-bold">
                                    <span>{h.fullName}</span>
                                    <span className="text-emerald-400 font-mono">
                                      ETA ~{h.predictedEtaMin}p
                                    </span>
                                  </div>
                                  <p className="text-[11px] text-muted-foreground mt-0.5">
                                    Sẵn sàng {Math.round(h.acceptProbability * 100)}% · Điểm ML {h.mlDispatchScore}/100
                                  </p>
                                  <p className="text-[10px] text-primary mt-0.5 truncate">
                                    {h.dispatchReasonVi}
                                  </p>
                                </button>
                              );
                            })}
                          </div>
                        </div>
                      )}

                    {/* Admin Justification & Auto Document Checkbox */}
                    <div className="space-y-3 pt-2 border-t border-border">
                      <div>
                        <label className="text-xs font-semibold text-foreground/90 block mb-1">
                          Ghi chú nghiệp vụ / Căn cứ phán quyết của Cán bộ TOC
                        </label>
                        <textarea
                          rows={2}
                          value={justification}
                          onChange={(e) => setJustification(e.target.value)}
                          placeholder="Nhập nhận định hiện trường hoặc lý do điều chỉnh (tự lưu vào Audit Log & Văn bản)..."
                          className="w-full rounded-lg border border-border bg-background px-3 py-2 text-xs text-foreground focus:outline-none focus:ring-1 focus:ring-primary"
                        />
                      </div>

                      <label className="flex items-center gap-2 text-xs cursor-pointer select-none">
                        <input
                          type="checkbox"
                          checked={autoIssueDocument}
                          onChange={(e) => setAutoIssueDocument(e.target.checked)}
                          className="rounded border-border"
                        />
                        <FileSignature className="h-3.5 w-3.5 text-primary" />
                        <span>
                          Tự động lập, ký số HMAC-SHA256 &amp; gửi văn bản{" "}
                          <code className="font-mono text-primary font-bold">
                            {selectedItem.recommendedDocType}
                          </code>{" "}
                          vào Kho Lưu trữ &amp; App Mobile
                        </span>
                      </label>

                      <div className="flex flex-wrap gap-2 pt-1">
                        <button
                          type="button"
                          disabled={executeMutation.isPending}
                          onClick={() => handleRunDecision(true)}
                          className="inline-flex items-center gap-1.5 rounded-lg bg-primary px-4 py-2 text-xs font-bold text-primary-foreground hover:bg-primary/90 cursor-pointer disabled:opacity-50"
                        >
                          <CheckCircle2 className="h-4 w-4" />
                          {executeMutation.isPending
                            ? "Đang thực thi..."
                            : "Chấp nhận AI & Thực thi Khép kín"}
                        </button>

                        {selectedItem.caseType === "KYC_APPROVAL" && (
                          <button
                            type="button"
                            disabled={executeMutation.isPending}
                            onClick={() =>
                              handleRunDecision(false, "REJECT_OR_REQUEST_REVERIFY")
                            }
                            className="inline-flex items-center gap-1.5 rounded-lg border border-rose-500/40 bg-rose-500/10 px-3.5 py-2 text-xs font-semibold text-rose-300 hover:bg-rose-500/20 cursor-pointer"
                          >
                            Từ chối hồ sơ KYC
                          </button>
                        )}

                        {selectedItem.caseType === "SOS_DISPATCH" && (
                          <button
                            type="button"
                            disabled={executeMutation.isPending}
                            onClick={() => handleRunDecision(false, "ESCALATE_115_STAT")}
                            className="inline-flex items-center gap-1.5 rounded-lg border border-amber-500/40 bg-amber-500/10 px-3.5 py-2 text-xs font-semibold text-amber-300 hover:bg-amber-500/20 cursor-pointer"
                          >
                            Chuyển tuyến Cấp cứu 115 STAT
                          </button>
                        )}
                      </div>
                    </div>
                  </div>
                )}
              </div>
            )}
          </div>
        )}

        {/* TAB 2: DATA COLLECTION & QUALITY PIPELINE */}
        {activeTab === "pipeline" && (
          <div className="space-y-4">
            <div className="flex flex-wrap items-center justify-between gap-2">
              <h3 className="text-sm font-bold flex items-center gap-2">
                <Database className="h-4 w-4 text-primary" />
                Đường ống Thu thập, Làm sạch &amp; Kiểm soát Chất lượng Dữ liệu 6 Mô hình
              </h3>
              {adminUser?.role === "superadmin" && (
                <div className="flex items-center gap-2">
                  <button
                    type="button"
                    disabled={exporting}
                    onClick={() => handleExportDataset("jsonl")}
                    className="inline-flex items-center gap-1.5 rounded-lg border border-primary/40 bg-primary/10 px-3 py-1.5 text-xs font-semibold text-primary hover:bg-primary/20 cursor-pointer"
                  >
                    <Download className="h-3.5 w-3.5" /> Xuất Dataset JSONL (Train)
                  </button>
                  <button
                    type="button"
                    disabled={exporting}
                    onClick={() => handleExportDataset("csv")}
                    className="inline-flex items-center gap-1.5 rounded-lg border border-border bg-card px-3 py-1.5 text-xs font-semibold hover:bg-accent cursor-pointer"
                  >
                    <Download className="h-3.5 w-3.5" /> Xuất CSV Sạch
                  </button>
                </div>
              )}
            </div>

            <div className="grid grid-cols-1 lg:grid-cols-2 gap-4">
              <div className="rounded-xl border border-border bg-card p-4">
                <h4 className="text-xs font-semibold mb-3">
                  Phân bổ Dữ liệu Thu thập &amp; Chất lượng theo từng Mô hình ML
                </h4>
                <div className="overflow-x-auto">
                  <table className="w-full text-xs">
                    <thead>
                      <tr className="border-b border-border text-muted-foreground">
                        <th className="py-2 text-left">Mô hình</th>
                        <th className="py-2 text-right">Đã thu thập</th>
                        <th className="py-2 text-right">Đầy đủ %</th>
                        <th className="py-2 text-right">Tự điền thiếu</th>
                        <th className="py-2 text-right">HITL Đúng</th>
                        <th className="py-2 text-right">Trễ (ms)</th>
                      </tr>
                    </thead>
                    <tbody className="divide-y divide-border/50 font-mono">
                      {(pipeline?.byModel || []).map((m) => (
                        <tr key={m.modelId}>
                          <td className="py-2 font-bold text-foreground">{m.modelId}</td>
                          <td className="py-2 text-right">{m.totalRecords}</td>
                          <td className="py-2 text-right text-emerald-400">
                            {m.avgCompletenessPct}%
                          </td>
                          <td className="py-2 text-right text-amber-400">{m.imputedCount}</td>
                          <td className="py-2 text-right">
                            {m.livePrecisionPct != null ? `${m.livePrecisionPct}%` : "—"}
                          </td>
                          <td className="py-2 text-right text-muted-foreground">
                            {m.avgLatencyMs}
                          </td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
              </div>

              <div className="rounded-xl border border-border bg-card p-4">
                <h4 className="text-xs font-semibold mb-3">
                  Lưu lượng Thu thập Telemetry Edge &amp; Server theo ngày
                </h4>
                {pipeline && pipeline.dailyTrend.length > 0 ? (
                  <ResponsiveContainer width="100%" height={240}>
                    <BarChart data={pipeline.dailyTrend}>
                      <CartesianGrid strokeDasharray="3 3" stroke="oklch(0.3 0.01 260)" />
                      <XAxis dataKey="date" tick={{ fontSize: 10 }} />
                      <YAxis tick={{ fontSize: 10 }} />
                      <Tooltip />
                      <Bar dataKey="edge" name="Edge TinyML" fill="oklch(0.72 0.18 220)" stackId="a" />
                      <Bar dataKey="server" name="Server ML" fill="oklch(0.70 0.18 150)" stackId="a" />
                    </BarChart>
                  </ResponsiveContainer>
                ) : (
                  <div className="h-[240px] flex flex-col items-center justify-center text-xs text-muted-foreground">
                    <Activity className="h-8 w-8 mb-2 opacity-40" />
                    <p>Dữ liệu biểu đồ sẽ tự cập nhật khi có suy luận ML từ Mobile/Backend.</p>
                  </div>
                )}
              </div>
            </div>
          </div>
        )}

        {/* TAB 3: LIVE TELEMETRY & HITL LABELING */}
        {activeTab === "telemetry" && (
          <div className="space-y-3">
            <div className="flex flex-wrap items-center gap-2">
              <select
                value={modelFilter}
                onChange={(e) => setModelFilter(e.target.value)}
                className="rounded-lg border border-border bg-card px-3 py-1.5 text-xs"
              >
                <option value="ALL">Tất cả 6 mô hình</option>
                <option value="ML0_VITALS">ML-0 Vitals+IMU</option>
                <option value="ML1_FALL_5CLASS">ML-1 Té ngã 5 lớp</option>
                <option value="ML2_JOURNEY">ML-2 Hành trình</option>
                <option value="ML3_WELLNESS_DRIFT">ML-3 Suy giảm 7 ngày</option>
                <option value="ML4_DISPATCH_ETA">ML-4 ETA &amp; Ranker</option>
                <option value="ML5_AMBUSH_FRAUD">ML-5 Nghi bẫy XAI</option>
              </select>
              <select
                value={hitlFilter}
                onChange={(e) => setHitlFilter(e.target.value)}
                className="rounded-lg border border-border bg-card px-3 py-1.5 text-xs"
              >
                <option value="ALL">Mọi trạng thái HITL</option>
                <option value="UNVERIFIED">Chưa gán nhãn</option>
                <option value="CONFIRMED_TRUE">Đúng thực tế</option>
                <option value="FALSE_POSITIVE">Báo giả</option>
                <option value="ADMIN_OVERRIDE">Admin điều chỉnh</option>
              </select>
            </div>

            {/* Bulk HITL Labeling Bar (Nhóm 39) */}
            {selectedTelemetryIds.length > 0 && (
              <div
                data-testid="telemetry-bulk-bar"
                className="flex flex-wrap items-center justify-between gap-2 rounded-xl border border-primary/40 bg-primary/10 px-4 py-2.5 text-xs"
              >
                <span className="font-bold text-primary">
                  Đã chọn {selectedTelemetryIds.length} bản ghi suy luận AI
                </span>
                <div className="flex flex-wrap items-center gap-2">
                  <button
                    type="button"
                    disabled={bulkLabelMutation.isPending}
                    onClick={() =>
                      bulkLabelMutation.mutate({
                        recordIds: selectedTelemetryIds,
                        hitlStatus: "CONFIRMED_TRUE",
                      })
                    }
                    className="inline-flex items-center gap-1 rounded-lg bg-emerald-600 px-3 py-1.5 font-bold text-white hover:bg-emerald-500 disabled:opacity-50 cursor-pointer"
                  >
                    <ThumbsUp className="h-3.5 w-3.5" /> Đúng thực tế hàng loạt
                  </button>
                  <button
                    type="button"
                    disabled={bulkLabelMutation.isPending}
                    onClick={() =>
                      bulkLabelMutation.mutate({
                        recordIds: selectedTelemetryIds,
                        hitlStatus: "FALSE_POSITIVE",
                      })
                    }
                    className="inline-flex items-center gap-1 rounded-lg bg-rose-600 px-3 py-1.5 font-bold text-white hover:bg-rose-500 disabled:opacity-50 cursor-pointer"
                  >
                    <ThumbsDown className="h-3.5 w-3.5" /> Báo giả hàng loạt
                  </button>
                  <button
                    type="button"
                    onClick={() => setSelectedTelemetryIds([])}
                    className="rounded-lg border border-border bg-card px-2.5 py-1.5 text-muted-foreground hover:text-foreground cursor-pointer"
                  >
                    Bỏ chọn
                  </button>
                </div>
              </div>
            )}

            <div className="rounded-xl border border-border bg-card overflow-x-auto">
              <table className="w-full text-xs">
                <thead>
                  <tr className="border-b border-border text-muted-foreground bg-muted/20">
                    <th className="p-2.5 w-8 text-center">
                      <input
                        type="checkbox"
                        aria-label="Chọn tất cả bản ghi AI"
                        checked={
                          telemetryRecords.length > 0 &&
                          selectedTelemetryIds.length === telemetryRecords.length
                        }
                        onChange={(e) =>
                          setSelectedTelemetryIds(
                            e.target.checked ? telemetryRecords.map((r) => r.id) : [],
                          )
                        }
                        className="rounded border-border cursor-pointer"
                      />
                    </th>
                    <th className="p-2.5 text-left">Thời gian</th>
                    <th className="p-2.5 text-left">Mô hình / Runtime</th>
                    <th className="p-2.5 text-left">Đối tượng</th>
                    <th className="p-2.5 text-left">Phán đoán AI</th>
                    <th className="p-2.5 text-center">Chất lượng</th>
                    <th className="p-2.5 text-center">Gán nhãn thực tế (HITL)</th>
                  </tr>
                </thead>
                <tbody className="divide-y divide-border/50">
                  {telemetryRecords.length === 0 ? (
                    <tr>
                      <td colSpan={7} className="p-8 text-center text-muted-foreground">
                        Chưa có bản ghi suy luận khớp bộ lọc.
                      </td>
                    </tr>
                  ) : (
                    telemetryRecords.map((r) => {
                      const isChecked = selectedTelemetryIds.includes(r.id);
                      return (
                      <tr key={r.id} className={`hover:bg-accent/20 ${isChecked ? "bg-primary/5" : ""}`}>
                        <td className="p-2.5 text-center">
                          <input
                            type="checkbox"
                            aria-label={`Chọn bản ghi ${r.id}`}
                            checked={isChecked}
                            onChange={(e) =>
                              setSelectedTelemetryIds((prev) =>
                                e.target.checked
                                  ? [...prev, r.id]
                                  : prev.filter((id) => id !== r.id),
                              )
                            }
                            className="rounded border-border cursor-pointer"
                          />
                        </td>
                        <td className="p-2.5 font-mono text-[11px] text-muted-foreground whitespace-nowrap">
                          {new Date(r.createdAt).toLocaleString("vi-VN")}
                        </td>
                        <td className="p-2.5">
                          <p className="font-mono font-bold text-primary">{r.modelId}</p>
                          <p className="text-[10px] text-muted-foreground">{r.sourceRuntime}</p>
                        </td>
                        <td className="p-2.5">
                          <p className="font-semibold">{r.subjectName || r.entityId.slice(0, 12)}</p>
                          <p className="text-[10px] font-mono text-muted-foreground">{r.entityType}</p>
                        </td>
                        <td className="p-2.5">
                          <span className="font-mono font-bold text-foreground">
                            {r.predictedLabel} ({r.predictedScore})
                          </span>
                          <p className="text-[10px] text-muted-foreground truncate max-w-xs">
                            {Object.entries(r.rawFeatureSummary || {})
                              .slice(0, 3)
                              .map(([k, v]) => `${k}=${String(v)}`)
                              .join(" · ")}
                          </p>
                        </td>
                        <td className="p-2.5 text-center font-mono text-[11px]">
                          <span className="text-emerald-400">{r.dataQuality?.completenessPct ?? 100}%</span>
                        </td>
                        <td className="p-2.5 text-center">
                          <div className="inline-flex items-center gap-1">
                            <button
                              type="button"
                              onClick={() =>
                                labelMutation.mutate({ id: r.id, hitlStatus: "CONFIRMED_TRUE" })
                              }
                              className={`inline-flex items-center gap-1 rounded px-2 py-1 text-[10px] font-bold border cursor-pointer ${
                                r.hitlStatus === "CONFIRMED_TRUE"
                                  ? "bg-emerald-500/20 text-emerald-300 border-emerald-500/40"
                                  : "border-border hover:bg-emerald-500/10"
                              }`}
                            >
                              <ThumbsUp className="h-3 w-3" /> Đúng
                            </button>
                            <button
                              type="button"
                              onClick={() =>
                                labelMutation.mutate({ id: r.id, hitlStatus: "FALSE_POSITIVE" })
                              }
                              className={`inline-flex items-center gap-1 rounded px-2 py-1 text-[10px] font-bold border cursor-pointer ${
                                r.hitlStatus === "FALSE_POSITIVE"
                                  ? "bg-rose-500/20 text-rose-300 border-rose-500/40"
                                  : "border-border hover:bg-rose-500/10"
                              }`}
                            >
                              <ThumbsDown className="h-3 w-3" /> Báo giả
                            </button>
                            <button
                              type="button"
                              onClick={() =>
                                labelMutation.mutate({ id: r.id, hitlStatus: "MISSED_NEGATIVE" })
                              }
                              className={`inline-flex items-center gap-1 rounded px-2 py-1 text-[10px] font-bold border cursor-pointer ${
                                r.hitlStatus === "MISSED_NEGATIVE"
                                  ? "bg-amber-500/20 text-amber-300 border-amber-500/40"
                                  : "border-border hover:bg-amber-500/10"
                              }`}
                            >
                              <AlertTriangle className="h-3 w-3" /> Bỏ sót
                            </button>
                          </div>
                        </td>
                      </tr>
                    );
                    })
                  )}
                </tbody>
              </table>
            </div>
          </div>
        )}

        {/* TAB 4: DECISION HISTORY */}
        {activeTab === "history" && (
          <div className="rounded-xl border border-border bg-card overflow-x-auto">
            <table className="w-full text-xs">
              <thead>
                <tr className="border-b border-border text-muted-foreground bg-muted/20">
                  <th className="p-2.5 text-left">Mã Hồ sơ</th>
                  <th className="p-2.5 text-left">Nghiệp vụ</th>
                  <th className="p-2.5 text-left">Đối tượng</th>
                  <th className="p-2.5 text-left">Phán quyết TOC</th>
                  <th className="p-2.5 text-left">Văn bản Ký số</th>
                  <th className="p-2.5 text-left">Cán bộ ký duyệt</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-border/50">
                {(historyData?.items || []).length === 0 ? (
                  <tr>
                    <td colSpan={6} className="p-8 text-center text-muted-foreground">
                      Chưa có phán quyết nào được lưu.
                    </td>
                  </tr>
                ) : (
                  (historyData?.items || []).map((h) => (
                    <tr key={h.id} className="hover:bg-accent/20">
                      <td className="p-2.5 font-mono font-bold text-primary">{h.caseCode}</td>
                      <td className="p-2.5">{CASE_TYPE_LABELS[h.caseType] || h.caseType}</td>
                      <td className="p-2.5 font-semibold">{h.subjectName}</td>
                      <td className="p-2.5">
                        <span
                          className={`inline-block rounded px-1.5 py-0.5 text-[10px] font-bold mr-1.5 ${
                            h.adminDecision.status === "ACCEPTED_AI"
                              ? "bg-emerald-500/15 text-emerald-400"
                              : "bg-amber-500/15 text-amber-400"
                          }`}
                        >
                          {h.adminDecision.status === "ACCEPTED_AI" ? "ĐỒNG THUẬN AI" : "ĐIỀU CHỈNH"}
                        </span>
                        <span className="text-muted-foreground">{h.executionResult?.summaryVi}</span>
                      </td>
                      <td className="p-2.5 font-mono text-sky-400">
                        {h.officialDocumentNumber || "—"}
                      </td>
                      <td className="p-2.5 text-muted-foreground">
                        {h.adminDecision.decidedByName} ·{" "}
                        {h.adminDecision.decidedAt
                          ? new Date(h.adminDecision.decidedAt).toLocaleString("vi-VN")
                          : ""}
                      </td>
                    </tr>
                  ))
                )}
              </tbody>
            </table>
          </div>
        )}
      </div>

      {previewDoc && (
        <OfficialDocumentA4Modal
          document={previewDoc}
          onClose={() => setPreviewDoc(null)}
        />
      )}
    </div>
  );
}
