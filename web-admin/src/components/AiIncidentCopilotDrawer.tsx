import { useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import {
  AlertTriangle,
  Brain,
  Check,
  CheckCircle2,
  Clock,
  Copy,
  FileSignature,
  HeartPulse,
  Lock,
  MessageSquare,
  Mic,
  Play,
  Send,
  ShieldAlert,
  ShieldCheck,
  Sparkles,
  UserCheck,
  X,
} from "lucide-react";
import { useAdminAuth } from "@/context/AdminAuthContext";
import { OfficialDocumentA4Modal } from "@/components/OfficialDocumentA4Modal";
import {
  askIncidentAiCopilotApi,
  executeSopAction,
  fetchAiIncidentBriefing,
  signOfficialDocumentApi,
  type OfficialDocumentItem,
} from "@/lib/api";

interface AiIncidentCopilotDrawerProps {
  incidentId: string;
  onClose: () => void;
}

const QUICK_AI_PROMPTS = [
  { mode: "SBAR_RADIO", label: "Đọc bộ đàm SBAR 115" },
  { mode: "DRUG_SAFETY", label: "Soi Dị ứng & Thuốc" },
  { mode: "HERO_STRATEGY", label: "Chiến lược Hiệp sĩ & Bẫy" },
  { mode: "FAMILY_REASSURE", label: "Soạn tin gửi Gia đình" },
];

export function AiIncidentCopilotDrawer({ incidentId, onClose }: AiIncidentCopilotDrawerProps) {
  const queryClient = useQueryClient();
  const { adminUser } = useAdminAuth();

  const [supervisorNote, setSupervisorNote] = useState("");
  const [actionSuccessNotice, setActionSuccessNotice] = useState<string | null>(null);
  const [actionErrorNotice, setActionErrorNotice] = useState<string | null>(null);
  const [issuedDoc, setIssuedDoc] = useState<OfficialDocumentItem | null>(null);

  // Interactive AI Q&A state
  const [aiQuestion, setAiQuestion] = useState("");
  const [aiResponses, setAiResponses] = useState<
    Array<{ id: string; promptLabel: string; titleVi: string; answerVi: string; sourceEngine: string }>
  >([]);
  const [copiedId, setCopiedId] = useState<string | null>(null);

  const briefingQuery = useQuery({
    queryKey: ["ai-briefing", incidentId],
    queryFn: () => fetchAiIncidentBriefing(incidentId),
  });

  const data = briefingQuery.data?.data;
  const mm = data?.multimodalAnalysis;
  const sopSteps = data?.sopSteps ?? [];
  const playbook = data?.playbook;
  const contrainds = data?.clinicalContraindications ?? [];

  const sopMutation = useMutation({
    mutationFn: ({ actionCode, note }: { actionCode: string; note?: string }) =>
      executeSopAction(incidentId, actionCode, {
        note,
        supervisorName: adminUser?.name || "Điều phối viên TOC",
      }),
    onSuccess: (res) => {
      void queryClient.invalidateQueries({ queryKey: ["ai-briefing", incidentId] });
      void queryClient.invalidateQueries({ queryKey: ["admin-overview"] });
      void queryClient.invalidateQueries({ queryKey: ["admin-comms-logs"] });
      setSupervisorNote("");
      setActionErrorNotice(null);
      setActionSuccessNotice(
        res.data?.summaryMessage || `Thực thi thành công: ${res.data?.updatedStep?.label || ""}`,
      );
      if (res.data?.issuedDocument) {
        setIssuedDoc(res.data.issuedDocument);
      }
      setTimeout(() => setActionSuccessNotice(null), 6000);
    },
    onError: (err: Error) => {
      setActionErrorNotice(err.message || "Không thể thực thi bước SOP.");
      setTimeout(() => setActionErrorNotice(null), 5000);
    },
  });

  const askAiMutation = useMutation({
    mutationFn: ({ question, quickMode }: { question?: string; quickMode?: string; promptLabel: string }) =>
      askIncidentAiCopilotApi(incidentId, { question, quickMode }),
    onSuccess: (res, vars) => {
      setAiResponses((prev) => [
        {
          id: `${Date.now()}`,
          promptLabel: vars.promptLabel,
          titleVi: res.data.titleVi,
          answerVi: res.data.answerVi,
          sourceEngine: res.data.sourceEngine,
        },
        ...prev,
      ]);
      setAiQuestion("");
    },
  });

  const signDocMutation = useMutation({
    mutationFn: (docId: string) => signOfficialDocumentApi(docId, true),
    onSuccess: (res) => setIssuedDoc(res.data),
  });

  const handleExecute = (code: string) => {
    sopMutation.mutate({
      actionCode: code,
      note: supervisorNote.trim() || "Thực thi 1-chạm từ AI Chỉ huy Ca nạn TOC",
    });
  };

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/80 p-3 md:p-6 backdrop-blur-md overflow-y-auto">
      <div className="relative w-full max-w-5xl rounded-2xl border border-sky-500/35 bg-card shadow-2xl overflow-hidden my-4 flex flex-col max-h-[92vh]">
        {/* Header */}
        <div className="flex items-center justify-between border-b border-border bg-card/95 px-6 py-3.5 backdrop-blur shrink-0">
          <div className="flex items-center gap-2.5">
            <div className="flex h-8 w-8 items-center justify-center rounded-lg bg-sky-500/20 text-sky-500">
              <Brain className="h-4 w-4 animate-pulse" />
            </div>
            <div>
              <div className="flex flex-wrap items-center gap-2">
                <span className="text-sm font-black tracking-wide text-foreground">
                  AI CHỈ HUY PHẢN ỨNG XỬ CA THỰC CHIẾN (SOP &amp; COPILOT)
                </span>
                <span className="rounded bg-sky-500/15 px-2 py-0.5 font-mono text-[11px] font-bold text-sky-500">
                  {incidentId.slice(0, 14)}
                </span>
                {playbook && (
                  <span
                    className={`rounded px-2 py-0.5 font-mono text-[10px] font-bold ${
                      data?.covert
                        ? "bg-rose-600 text-white"
                        : "bg-primary/15 text-primary"
                    }`}
                  >
                    {playbook.code}
                  </span>
                )}
              </div>
              <p className="text-[11px] text-muted-foreground">
                100% Dữ liệu thật MongoDB · DrugShield · 6 Mô hình ML · Thực thi SOP 1-Chạm (Gmail / Telegram / 115 / BB-115)
              </p>
            </div>
          </div>

          <button
            type="button"
            onClick={onClose}
            className="rounded-lg p-1.5 text-muted-foreground hover:bg-accent hover:text-foreground transition cursor-pointer"
            aria-label="Đóng"
          >
            <X className="h-5 w-5" />
          </button>
        </div>

        {/* Notices */}
        {actionSuccessNotice && (
          <div className="bg-emerald-500/15 border-b border-emerald-500/35 px-6 py-2.5 text-xs font-bold text-emerald-500 flex items-center gap-2">
            <CheckCircle2 className="h-4 w-4 shrink-0" />
            <span>{actionSuccessNotice}</span>
          </div>
        )}
        {actionErrorNotice && (
          <div className="bg-rose-500/15 border-b border-rose-500/35 px-6 py-2.5 text-xs font-bold text-rose-500 flex items-center gap-2">
            <AlertTriangle className="h-4 w-4 shrink-0" />
            <span>{actionErrorNotice}</span>
          </div>
        )}

        {/* Body */}
        <div className="p-5 space-y-4 overflow-y-auto flex-1">
          {briefingQuery.isLoading ? (
            <div className="p-16 text-center text-sm text-muted-foreground animate-pulse">
              AI Chỉ huy đang hợp nhất Hồ sơ Y tế Nhóm 36, DrugShield, ML-4/ML-5 &amp; Nhật ký Truyền tin...
            </div>
          ) : data ? (
            <>
              {/* Covert Duress Red Lock Banner */}
              {data.covert && (
                <div className="rounded-xl border-2 border-rose-500 bg-rose-500/15 p-3.5 text-xs text-rose-500 space-y-1">
                  <div className="font-black flex items-center gap-2 text-sm">
                    <Lock className="h-4 w-4 shrink-0" />
                    GIAO THỨC IM LẶNG P0 (DURESS PIN — NẠN NHÂN ĐANG BỊ KHỐNG CHẾ)
                  </div>
                  <p className="text-foreground/90 leading-relaxed">
                    Hệ thống đã <strong>KHÓA CỨNG còi hú 100dB</strong> và <strong>CHẶN gửi Gmail/Telegram vào máy nạn nhân</strong>.
                    Tuyệt đối không gọi điện cho nạn nhân — chỉ phối hợp ngầm với Công an 113 &amp; cặp Buddy-Pair!
                  </p>
                </div>
              )}

              {/* Clinical Contraindications (DrugShield Alert) */}
              {contrainds.length > 0 && (
                <div className="rounded-xl border border-rose-500/50 bg-rose-500/10 p-3.5 space-y-1.5">
                  <div className="text-xs font-extrabold text-rose-500 flex items-center gap-1.5">
                    <AlertTriangle className="h-4 w-4 shrink-0" />
                    CẢNH BÁO CHỐNG CHỈ ĐỊNH THUỐC &amp; LÂM SÀNG (DRUGSHIELD · {contrainds.length})
                  </div>
                  <ul className="list-disc pl-5 text-xs text-foreground space-y-1">
                    {contrainds.map((c, idx) => (
                      <li key={idx} className="font-medium leading-relaxed">
                        {c}
                      </li>
                    ))}
                  </ul>
                </div>
              )}

              {/* Top Banner: Playbook + Credibility + Golden Hour */}
              <div className="grid gap-3 sm:grid-cols-2">
                <div className="flex items-center gap-3 rounded-xl border border-emerald-500/35 bg-emerald-500/10 p-3.5">
                  <div className="flex h-12 w-12 items-center justify-center rounded-xl bg-emerald-500/20 text-emerald-500 shrink-0">
                    <ShieldCheck className="h-6 w-6" />
                  </div>
                  <div className="min-w-0">
                    <div className="text-[11px] font-bold uppercase tracking-wider text-emerald-500">
                      Độ Tin Cậy AI (ML-5 Anti-Ambush)
                    </div>
                    <div className="text-xl font-black text-foreground mt-0.5 flex items-center gap-2">
                      <span className="text-emerald-500">{data.credibilityScore}%</span>
                      <span className="text-xs font-semibold text-muted-foreground truncate">
                        · {data.victimName}
                      </span>
                    </div>
                    <p className="text-[10.5px] text-muted-foreground mt-0.5">
                      {data.credibilityVerdict}
                    </p>
                  </div>
                </div>

                <div className="flex items-center gap-3 rounded-xl border border-rose-500/35 bg-rose-500/10 p-3.5">
                  <div className="flex h-12 w-12 items-center justify-center rounded-xl bg-rose-500/20 text-rose-500 shrink-0">
                    <Clock className="h-6 w-6" />
                  </div>
                  <div className="min-w-0">
                    <div className="text-[11px] font-bold uppercase tracking-wider text-rose-500">
                      {playbook?.labelVi || "Tiên Lượng Thời Gian Vàng"}
                    </div>
                    <div className="text-xl font-black text-rose-500 mt-0.5">
                      Còn {data.goldenHourPrognosis.remainingMinutes} phút vàng
                    </div>
                    <p className="text-[10.5px] text-muted-foreground mt-0.5 leading-snug">
                      {data.goldenHourPrognosis.advice}
                    </p>
                  </div>
                </div>
              </div>

              {/* Real 4-Pillars Intelligence Matrix */}
              <div className="grid gap-2.5 sm:grid-cols-2">
                {/* Pillar 1: Biometrics & Vitals */}
                <div className="rounded-xl border border-border bg-background/60 p-3 space-y-1.5">
                  <div className="flex items-center justify-between text-xs font-bold text-rose-500">
                    <span className="flex items-center gap-1.5">
                      <HeartPulse className="h-3.5 w-3.5" /> Sinh hiệu &amp; Cảm biến Thực tế
                    </span>
                    <span className="font-mono text-[10px] text-muted-foreground">
                      {mm?.biometrics.currentHr ? `${mm.biometrics.currentHr} BPM` : "Chưa có HR"}
                      {mm?.biometrics.spo2 ? ` · SpO2 ${mm.biometrics.spo2}%` : ""}
                    </span>
                  </div>
                  <div className="rounded-lg bg-card p-2 text-xs border border-border/60">
                    <strong>Trạng thái:</strong> {mm?.biometrics.rhythm}
                  </div>
                  <div className="text-[10.5px] text-muted-foreground">
                    IMU/Té ngã: {mm?.motion.status} {mm?.motion.impactG ? `(${mm.motion.impactG}g)` : ""}
                  </div>
                </div>

                {/* Pillar 2: Hospital-Grade Medical Profile (Nhóm 36) */}
                <div className="rounded-xl border border-border bg-background/60 p-3 space-y-1.5">
                  <div className="flex items-center justify-between text-xs font-bold text-indigo-500">
                    <span className="flex items-center gap-1.5">
                      <UserCheck className="h-3.5 w-3.5" /> Hồ sơ Y tế Chuẩn Bệnh Viện
                    </span>
                    <span className="font-mono text-[10px] font-bold text-rose-500">
                      Nhóm máu {mm?.medicalContext.bloodType}
                    </span>
                  </div>
                  <div className="rounded-lg bg-card p-2 text-xs border border-border/60 space-y-0.5">
                    <div>
                      <strong>Dị ứng:</strong> {mm?.medicalContext.allergies}
                      {mm?.medicalContext.hasEpiPen ? " · 💉 Có EpiPen" : ""}
                    </div>
                    <div>
                      <strong>Bệnh nền:</strong> {mm?.medicalContext.chronicConditions} ·{" "}
                      <strong>Thuốc:</strong> {mm?.medicalContext.medications || "Chưa ghi nhận"}
                    </div>
                  </div>
                  <div className="text-[10.5px] text-muted-foreground">
                    Người thân: {mm?.medicalContext.emergencyContact}
                  </div>
                </div>

                {/* Pillar 3: ML-4 Heroes & ML-5 Ambush XAI */}
                <div className="rounded-xl border border-border bg-background/60 p-3 space-y-1.5">
                  <div className="flex items-center justify-between text-xs font-bold text-amber-500">
                    <span className="flex items-center gap-1.5">
                      <Sparkles className="h-3.5 w-3.5" /> Đề xuất Hiệp sĩ (ML-4) &amp; Nghi bẫy (ML-5)
                    </span>
                    <span className="font-mono text-[10px]">
                      ML-5: {data.ambushAssessment?.score ?? 0}/100
                    </span>
                  </div>
                  <div className="rounded-lg bg-card p-2 text-xs border border-border/60 space-y-1">
                    {data.ml4TopCandidates && data.ml4TopCandidates.length > 0 ? (
                      data.ml4TopCandidates.slice(0, 2).map((h) => (
                        <div key={h.id} className="flex items-center justify-between text-[11px]">
                          <span className="font-semibold truncate">{h.fullName}</span>
                          <span className="font-mono text-emerald-500 shrink-0">
                            ETA ~{h.predictedEtaMin}p · {h.mlDispatchScore}/100
                          </span>
                        </div>
                      ))
                    ) : (
                      <span className="text-muted-foreground">
                        Chưa có Hiệp sĩ khả dụng gần — nên Mở Vòng 2 hoặc Tiền báo 115.
                      </span>
                    )}
                  </div>
                  <div className="text-[10.5px] text-muted-foreground truncate">
                    BV gần nhất: {data.nearestHospital?.name || "Tuyến đầu 115"}
                  </div>
                </div>

                {/* Pillar 4: Real Comms & Audio Vault */}
                <div className="rounded-xl border border-border bg-background/60 p-3 space-y-1.5">
                  <div className="flex items-center justify-between text-xs font-bold text-sky-500">
                    <span className="flex items-center gap-1.5">
                      <Mic className="h-3.5 w-3.5" /> Kênh Gmail/Telegram ACK &amp; Safe Vault
                    </span>
                    <span
                      className={`font-mono text-[10px] font-bold ${
                        data.commsStatus?.guardianAcked ? "text-emerald-500" : "text-amber-500"
                      }`}
                    >
                      {data.commsStatus?.guardianAcked ? "✓ ĐÃ ACK" : "CHỜ ACK"}
                    </span>
                  </div>
                  <div className="rounded-lg bg-card p-2 text-xs border border-border/60 italic text-foreground/90">
                    &ldquo;{mm?.audio.transcript}&rdquo;
                  </div>
                  <div className="text-[10.5px] text-muted-foreground">
                    Đã phát {data.commsStatus?.totalDispatched ?? 0} bản tin đa kênh · {mm?.audio.ambientStatus}
                  </div>
                </div>
              </div>

              {/* Interactive AI Incident Commander Q&A & Quick Drafter */}
              <div className="rounded-xl border border-primary/35 bg-primary/5 p-4 space-y-3">
                <div className="flex flex-wrap items-center justify-between gap-2">
                  <div className="flex items-center gap-2 text-xs font-extrabold uppercase tracking-wider text-primary">
                    <MessageSquare className="h-4 w-4" />
                    Trợ Lý AI Hỏi-Đáp &amp; Soạn Thảo Tác Chiến (Dữ Liệu Thật · Zero-Hallucination)
                  </div>
                </div>
                <div className="flex flex-wrap gap-1.5">
                  {QUICK_AI_PROMPTS.map((qp) => (
                    <button
                      key={qp.mode}
                      type="button"
                      disabled={askAiMutation.isPending}
                      onClick={() =>
                        askAiMutation.mutate({ quickMode: qp.mode, promptLabel: qp.label })
                      }
                      className="rounded-lg border border-primary/35 bg-card px-2.5 py-1.5 text-[11px] font-semibold text-primary hover:bg-primary/15 cursor-pointer disabled:opacity-50"
                    >
                      ✨ {qp.label}
                    </button>
                  ))}
                </div>
                <form
                  onSubmit={(e) => {
                    e.preventDefault();
                    if (!aiQuestion.trim()) return;
                    askAiMutation.mutate({
                      question: aiQuestion.trim(),
                      promptLabel: aiQuestion.trim(),
                    });
                  }}
                  className="flex items-center gap-2"
                >
                  <input
                    type="text"
                    value={aiQuestion}
                    onChange={(e) => setAiQuestion(e.target.value)}
                    placeholder="Hỏi AI về ca nạn này (VD: Nạn nhân tránh thuốc gì? Tóm tắt bàn giao 115? Nên điều ai?)..."
                    className="flex-1 rounded-lg border border-border bg-card px-3 py-2 text-xs text-foreground outline-none focus:border-primary"
                  />
                  <button
                    type="submit"
                    disabled={askAiMutation.isPending || !aiQuestion.trim()}
                    className="inline-flex items-center gap-1.5 rounded-lg bg-primary px-3.5 py-2 text-xs font-bold text-primary-foreground hover:bg-primary/90 disabled:opacity-50 cursor-pointer"
                  >
                    <Send className="h-3.5 w-3.5" />
                    {askAiMutation.isPending ? "Đang phân tích..." : "Hỏi AI"}
                  </button>
                </form>

                {aiResponses.length > 0 && (
                  <div className="space-y-2 max-h-52 overflow-y-auto">
                    {aiResponses.map((item) => (
                      <div
                        key={item.id}
                        className="rounded-lg border border-border bg-card p-3 text-xs space-y-1.5"
                      >
                        <div className="flex items-center justify-between gap-2">
                          <span className="font-bold text-primary">{item.titleVi}</span>
                          <div className="flex items-center gap-2">
                            <span className="font-mono text-[9.5px] text-muted-foreground">
                              {item.sourceEngine}
                            </span>
                            <button
                              type="button"
                              onClick={() => {
                                void navigator.clipboard?.writeText(item.answerVi);
                                setCopiedId(item.id);
                                setTimeout(() => setCopiedId(null), 1500);
                              }}
                              className="inline-flex items-center gap-1 rounded border border-border px-1.5 py-0.5 text-[10px] hover:bg-accent cursor-pointer"
                            >
                              {copiedId === item.id ? (
                                <Check className="h-3 w-3 text-emerald-500" />
                              ) : (
                                <Copy className="h-3 w-3" />
                              )}
                              {copiedId === item.id ? "Đã chép" : "Chép"}
                            </button>
                          </div>
                        </div>
                        <pre className="whitespace-pre-wrap font-sans text-xs text-foreground/95 leading-relaxed">
                          {item.answerVi}
                        </pre>
                      </div>
                    ))}
                  </div>
                )}
              </div>

              {/* Real SOP Action Checklist */}
              <div className="rounded-xl border border-border bg-background/70 p-4 space-y-3">
                <div className="flex flex-wrap items-center justify-between gap-2 border-b border-border pb-2.5">
                  <div>
                    <span className="text-xs font-extrabold uppercase tracking-wider text-foreground flex items-center gap-2">
                      <ShieldAlert className="h-4 w-4 text-sky-500" />
                      Quy Trình Ứng Phó Chuẩn 115 (Thực Thi Nghiệp Vụ Thật)
                    </span>
                    <p className="text-[11px] text-muted-foreground mt-0.5">
                      Mỗi thao tác ghi chuỗi băm Audit Trail, phát lệnh thật &amp; cập nhật CommunicationLog.
                    </p>
                  </div>
                  <span className="font-mono text-xs font-bold text-sky-500">
                    {sopSteps.filter((s) => s.status === "COMPLETED").length} / {sopSteps.length} Hoàn tất
                  </span>
                </div>

                <input
                  type="text"
                  value={supervisorNote}
                  onChange={(e) => setSupervisorNote(e.target.value)}
                  placeholder="Ghi chú kèm theo bước SOP (tùy chọn — tự lưu vào Audit Trail & Phiếu BB-115)..."
                  className="w-full rounded-lg border border-border bg-card px-3 py-1.5 text-xs outline-none focus:border-primary"
                />

                <div className="space-y-2">
                  {sopSteps.map((step, index) => {
                    const isDone = step.status === "COMPLETED";
                    const isHardLocked = step.mode === "HARD_BLOCKED";

                    return (
                      <div
                        key={step.code}
                        className={`flex flex-col sm:flex-row sm:items-center justify-between gap-3 rounded-xl border p-3 transition ${
                          isDone
                            ? "border-emerald-500/35 bg-emerald-500/10"
                            : isHardLocked
                              ? "border-amber-500/45 bg-amber-500/10"
                              : "border-border bg-card"
                        }`}
                      >
                        <div className="flex items-start gap-3">
                          <div
                            className={`flex h-6 w-6 items-center justify-center rounded-full text-xs font-bold shrink-0 mt-0.5 ${
                              isDone
                                ? "bg-emerald-500 text-white"
                                : isHardLocked
                                  ? "bg-amber-500 text-black"
                                  : "bg-secondary text-muted-foreground"
                            }`}
                          >
                            {isDone ? <CheckCircle2 className="h-4 w-4" /> : index + 1}
                          </div>
                          <div>
                            <div className="flex flex-wrap items-center gap-1.5">
                              <span className="text-xs font-bold text-foreground">{step.label}</span>
                              {step.mode === "HARD_BLOCKED" && (
                                <span className="rounded bg-rose-500/20 px-1.5 py-0.5 text-[9.5px] font-bold text-rose-500">
                                  KHÓA AN TOÀN
                                </span>
                              )}
                              {step.code === "SOP_PREALERT_HOSPITAL_115" && (
                                <span className="inline-flex items-center gap-0.5 rounded bg-sky-500/15 px-1.5 py-0.5 text-[9.5px] font-bold text-sky-500">
                                  <FileSignature className="h-2.5 w-2.5" /> Tự ký BB-115 + Gmail SBAR
                                </span>
                              )}
                            </div>
                            <p className="text-[11px] text-muted-foreground mt-0.5 leading-relaxed">
                              {step.description}
                            </p>
                            {isDone && step.actor && (
                              <div className="mt-1 text-[10px] font-mono text-emerald-500">
                                ✓ {step.actor}
                                {step.completedAt
                                  ? ` · ${new Date(step.completedAt).toLocaleTimeString("vi-VN")}`
                                  : ""}
                              </div>
                            )}
                          </div>
                        </div>

                        <div className="shrink-0 flex items-center gap-2">
                          {isDone ? (
                            <span className="inline-flex items-center gap-1 rounded-lg bg-emerald-500/15 border border-emerald-500/35 px-3 py-1.5 text-xs font-bold text-emerald-500">
                              <CheckCircle2 className="h-3.5 w-3.5" /> ĐÃ THỰC THI
                            </span>
                          ) : (
                            <button
                              type="button"
                              onClick={() => handleExecute(step.code)}
                              disabled={sopMutation.isPending || step.canExecute === false}
                              className={`inline-flex items-center gap-1.5 rounded-lg px-3.5 py-2 text-xs font-bold text-white shadow-sm transition disabled:opacity-50 cursor-pointer ${
                                isHardLocked
                                  ? "bg-amber-600 hover:bg-amber-500"
                                  : step.code === "SOP_RESOLVE_ALL_CLEAR"
                                    ? "bg-emerald-600 hover:bg-emerald-500"
                                    : "bg-sky-600 hover:bg-sky-500"
                              }`}
                            >
                              <Play className="h-3 w-3 fill-current" />
                              {isHardLocked ? "Bật Thu Âm Bí Mật" : "Thực Thi 1-Chạm"}
                            </button>
                          )}
                        </div>
                      </div>
                    );
                  })}
                </div>
              </div>
            </>
          ) : null}
        </div>
      </div>

      {issuedDoc && (
        <OfficialDocumentA4Modal
          document={issuedDoc}
          onClose={() => setIssuedDoc(null)}
          onSignNow={(id) => signDocMutation.mutate(id)}
          isBusy={signDocMutation.isPending}
        />
      )}
    </div>
  );
}
