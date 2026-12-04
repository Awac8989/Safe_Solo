import { useState } from "react";
import { createFileRoute } from "@tanstack/react-router";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import {
  Activity,
  AlertTriangle,
  BrainCircuit,
  CheckCircle2,
  Cpu,
  Download,
  FileCode2,
  Flame,
  KeyRound,
  Link2,
  Lock,
  MapPin,
  Printer,
  RefreshCw,
  Shield,
  ShieldAlert,
  ShieldCheck,
  Sparkles,
  Trash2,
  XCircle,
  Zap,
} from "lucide-react";
import { toast } from "sonner";
import { useAdminAuth } from "@/context/AdminAuthContext";
import {
  anonymizeUserPdpdApi,
  controlCircuitBreakerApi,
  exportUserPdpdPackageApi,
  fetchObservabilityApm,
  fetchPrometheusMetricsText,
  fetchSecurityOverview,
  fetchStrategicAiOverview,
  rotateAesKeysApi,
  runDefenseSelfAuditApi,
  verifySystemAuditChainApi,
  type AuditChainReport,
  type DefenseSelfAuditResult,
} from "@/lib/api";

export const Route = createFileRoute("/security-ops")({
  component: SecurityOpsPage,
});

type TabKey = "apm" | "security" | "ai" | "audit";

function formatUptime(sec: number): string {
  const h = Math.floor(sec / 3600);
  const m = Math.floor((sec % 3600) / 60);
  const s = sec % 60;
  return h > 0 ? `${h}g ${m}p ${s}s` : `${m}p ${s}s`;
}

function SecurityOpsPage() {
  const { adminUser } = useAdminAuth();
  const isSuperAdmin = adminUser?.role === "superadmin";
  const queryClient = useQueryClient();

  const [activeTab, setActiveTab] = useState<TabKey>("apm");
  const [prometheusText, setPrometheusText] = useState<string | null>(null);
  const [forceRefreshIv, setForceRefreshIv] = useState(false);
  const [chainVerifyResult, setChainVerifyResult] = useState<AuditChainReport | null>(null);

  // PDPD state
  const [selectedPdpdUserId, setSelectedPdpdUserId] = useState("");
  const [lastExportProof, setLastExportProof] = useState<{
    userId: string;
    sha256Digest: string;
    hmacSignature: string;
    signedAt: string;
  } | null>(null);
  const [shredReason, setShredReason] = useState(
    "Chủ thể yêu cầu xóa dữ liệu cá nhân theo Điều 16 Nghị định 13/2023/NĐ-CP",
  );
  const [confirmShredStep, setConfirmShredStep] = useState(false);
  const [lastShredCert, setLastShredCert] = useState<{
    anonymizedTag: string;
    shredCertificateHash: string;
    completedAt: string;
  } | null>(null);

  // Live 8-Shield Defense Self-Audit result
  const [selfAuditResult, setSelfAuditResult] = useState<DefenseSelfAuditResult | null>(null);

  const apmQuery = useQuery({
    queryKey: ["nhom41-apm"],
    queryFn: fetchObservabilityApm,
    refetchInterval: activeTab === "apm" ? 10_000 : false,
  });

  const securityQuery = useQuery({
    queryKey: ["nhom41-security"],
    queryFn: fetchSecurityOverview,
    enabled: isSuperAdmin,
  });

  const strategicAiQuery = useQuery({
    queryKey: ["nhom41-strategic-ai"],
    queryFn: fetchStrategicAiOverview,
  });

  const breakerMutation = useMutation({
    mutationFn: ({ name, action }: { name: string; action: "trip" | "reset" }) =>
      controlCircuitBreakerApi(name, action),
    onSuccess: (res, vars) => {
      toast.success(
        vars.action === "trip"
          ? `Đã ngắt mạch kiểm thử ${vars.name} -> ${res.data.breaker.state}`
          : `Đã khôi phục mạch ${vars.name} -> ${res.data.breaker.state}`,
      );
      void queryClient.invalidateQueries({ queryKey: ["nhom41-apm"] });
      void queryClient.invalidateQueries({ queryKey: ["nhom41-security"] });
    },
    onError: (err: Error) => toast.error(err.message),
  });

  const prometheusMutation = useMutation({
    mutationFn: fetchPrometheusMetricsText,
    onSuccess: (text) => {
      setPrometheusText(text);
      toast.success("Đã trích xuất Prometheus Metrics chuẩn OpenMetrics.");
    },
    onError: (err: Error) => toast.error(err.message),
  });

  const verifyChainMutation = useMutation({
    mutationFn: () => verifySystemAuditChainApi(300),
    onSuccess: (res) => {
      setChainVerifyResult(res.data);
      if (res.data.valid) {
        toast.success(`Chuỗi băm SHA-256 toàn vẹn 100% (${res.data.checkedCount} mắt xích)!`);
      } else {
        toast.error(`Phát hiện sai lệch chuỗi tại ${res.data.brokenLogId}!`);
      }
      void queryClient.invalidateQueries({ queryKey: ["nhom41-security"] });
    },
    onError: (err: Error) => toast.error(err.message),
  });

  const rotateKeysMutation = useMutation({
    mutationFn: () => rotateAesKeysApi(forceRefreshIv),
    onSuccess: (res) => {
      toast.success(
        `Xoay khóa AES-256-GCM thành công (kid=${res.data.targetKid}): ${res.data.totalRotated} bản ghi được mã hóa & kiểm chứng trong ${res.data.durationMs}ms.`,
      );
      void queryClient.invalidateQueries({ queryKey: ["nhom41-security"] });
    },
    onError: (err: Error) => toast.error(err.message),
  });

  const exportPdpdMutation = useMutation({
    mutationFn: (userId: string) => exportUserPdpdPackageApi(userId),
    onSuccess: (res, userId) => {
      setLastExportProof({
        userId,
        sha256Digest: res.data.integrity.sha256Digest,
        hmacSignature: res.data.integrity.hmacSignature,
        signedAt: res.data.integrity.signedAt,
      });
      // Kích hoạt tải file JSON chuẩn Nghị định 13/2023 về máy
      const blob = new Blob([JSON.stringify(res.data, null, 2)], { type: "application/json" });
      const url = URL.createObjectURL(blob);
      const a = document.createElement("a");
      a.href = url;
      a.download = `SafeSolo-PDPD-ND13-${userId.slice(0, 8)}.json`;
      a.click();
      URL.revokeObjectURL(url);
      toast.success("Đã xuất & tải về gói dữ liệu cá nhân ký số HMAC-SHA256!");
      void queryClient.invalidateQueries({ queryKey: ["nhom41-security"] });
    },
    onError: (err: Error) => toast.error(err.message),
  });

  const shredPdpdMutation = useMutation({
    mutationFn: ({ userId, reason }: { userId: string; reason: string }) =>
      anonymizeUserPdpdApi(userId, reason),
    onSuccess: (res) => {
      setConfirmShredStep(false);
      setLastShredCert({
        anonymizedTag: res.data.anonymizedTag,
        shredCertificateHash: res.data.shredCertificateHash,
        completedAt: res.data.completedAt,
      });
      toast.success(`Đã hoàn tất Crypto-Shredding PII (${res.data.anonymizedTag})!`);
      void queryClient.invalidateQueries({ queryKey: ["nhom41-security"] });
    },
    onError: (err: Error) => {
      setConfirmShredStep(false);
      toast.error(err.message);
    },
  });

  const selfAuditMutation = useMutation({
    mutationFn: runDefenseSelfAuditApi,
    onSuccess: (res) => {
      setSelfAuditResult(res.data);
      toast.success(
        `Hoàn tất Tự kiểm định 8 Lá chắn: ${res.data.score}/${res.data.maxScore} điểm (${res.data.passedCount}/${res.data.totalChecks} đạt)!`,
      );
    },
    onError: (err: Error) => toast.error(err.message),
  });

  const apm = apmQuery.data?.data.apm;
  const breakers = apmQuery.data?.data.breakers || [];
  const sec = securityQuery.data?.data;
  const effectiveChain = chainVerifyResult || sec?.auditChain || null;
  const ai = strategicAiQuery.data?.data;

  const refreshAll = () => {
    void apmQuery.refetch();
    if (isSuperAdmin) void securityQuery.refetch();
    void strategicAiQuery.refetch();
    toast.info("Đang đồng bộ dữ liệu Kiến trúc, Bảo mật & AI...");
  };

  const tabs: Array<{ key: TabKey; label: string; icon: typeof Activity; badge?: string }> = [
    { key: "apm", label: "Kiến trúc APM & Circuit Breaker", icon: Activity },
    { key: "security", label: "Bảo mật AES-256 & PDPD NĐ 13", icon: Lock },
    {
      key: "ai",
      label: "3 Động cơ AI Chiến lược (AI-7/8/9)",
      icon: BrainCircuit,
      badge: ai?.ai7Hotspots.autoMciDetected ? "MCI!" : "9 AI",
    },
    {
      key: "audit",
      label: "Tự kiểm định 8 Lá chắn (Hội đồng)",
      icon: ShieldCheck,
      badge: selfAuditResult ? `${selfAuditResult.score}/100` : undefined,
    },
  ];

  return (
    <div className="space-y-6 p-4 md:p-6 max-w-7xl mx-auto">
      {/* Header */}
      <div className="flex flex-col md:flex-row md:items-center md:justify-between gap-4 border-b border-border pb-4">
        <div>
          <div className="flex items-center gap-2 text-xs font-mono uppercase tracking-wider text-primary mb-1">
            <Shield className="h-4 w-4" />
            <span>SafeSolo Enterprise Architecture · OWASP · PDPD 13/2023 · Strategic AI Suite</span>
          </div>
          <h1 className="text-2xl font-bold tracking-tight text-foreground">
            Kiến trúc Hệ thống, Bảo mật Dữ liệu & AI Chiến lược
          </h1>
          <p className="text-sm text-muted-foreground mt-1">
            Quan sát hiệu năng thời gian thực (p50/p95/p99), Cầu dao chịu lỗi, Mã hóa AES-256-GCM, Chuỗi băm SHA-256,
            Tuân thủ Nghị định 13/2023 và 3 Động cơ AI (DBSCAN Auto-MCI · Tối ưu OpenAED · Giám sát Drift PSI).
          </p>
        </div>
        <div className="flex items-center gap-2 shrink-0">
          <button
            type="button"
            onClick={refreshAll}
            className="inline-flex items-center gap-2 rounded-lg border border-border bg-card px-3.5 py-2 text-xs font-medium text-foreground hover:bg-muted transition-colors"
          >
            <RefreshCw className="h-3.5 w-3.5" />
            Làm mới Live
          </button>
          {isSuperAdmin && (
            <button
              type="button"
              onClick={() => {
                setActiveTab("audit");
                selfAuditMutation.mutate();
              }}
              disabled={selfAuditMutation.isPending}
              className="inline-flex items-center gap-2 rounded-lg bg-primary px-3.5 py-2 text-xs font-semibold text-primary-foreground hover:opacity-90 transition-opacity disabled:opacity-50"
            >
              <Sparkles className="h-3.5 w-3.5" />
              {selfAuditMutation.isPending ? "Đang kiểm định..." : "Chạy Tự kiểm định 8 Lá chắn"}
            </button>
          )}
        </div>
      </div>

      {/* Navigation Tabs */}
      <div className="flex flex-wrap gap-2 border-b border-border pb-2 print:hidden">
        {tabs.map((tab) => {
          const Icon = tab.icon;
          const active = activeTab === tab.key;
          return (
            <button
              key={tab.key}
              type="button"
              onClick={() => setActiveTab(tab.key)}
              className={`inline-flex items-center gap-2 rounded-lg px-3.5 py-2 text-xs font-semibold transition-all ${
                active
                  ? "bg-primary text-primary-foreground shadow-sm"
                  : "bg-card text-muted-foreground border border-border hover:text-foreground hover:bg-muted"
              }`}
            >
              <Icon className="h-4 w-4" />
              <span>{tab.label}</span>
              {tab.badge && (
                <span
                  className={`rounded-full px-1.5 py-0.5 text-[10px] font-mono ${
                    tab.badge === "MCI!"
                      ? "bg-rose-500 text-white animate-pulse"
                      : active
                        ? "bg-white/20 text-white"
                        : "bg-primary/15 text-primary"
                  }`}
                >
                  {tab.badge}
                </span>
              )}
            </button>
          );
        })}
      </div>

      {/* ===================================================================== */}
      {/* TAB 1: ARCHITECTURE APM & CIRCUIT BREAKERS                            */}
      {/* ===================================================================== */}
      {activeTab === "apm" && (
        <div className="space-y-6">
          {/* 4 Live APM KPI Cards */}
          <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-4">
            <div className="rounded-xl border border-border bg-card p-4">
              <div className="flex items-center justify-between text-xs text-muted-foreground">
                <span>Độ trễ HTTP (p50 / p95 / p99)</span>
                <Zap className="h-4 w-4 text-sky-500" />
              </div>
              <div className="mt-2 flex items-baseline gap-2 font-mono">
                <span className="text-2xl font-bold text-foreground">{apm?.latencyMs.p95 ?? 0}ms</span>
                <span className="text-xs text-muted-foreground">p95</span>
              </div>
              <div className="mt-2 flex items-center gap-3 text-[11px] font-mono text-muted-foreground">
                <span>p50: {apm?.latencyMs.p50 ?? 0}ms</span>
                <span>p99: {apm?.latencyMs.p99 ?? 0}ms</span>
                <span>avg: {apm?.latencyMs.avg ?? 0}ms</span>
              </div>
            </div>

            <div className="rounded-xl border border-border bg-card p-4">
              <div className="flex items-center justify-between text-xs text-muted-foreground">
                <span>Lưu lượng & Request Tracing</span>
                <Activity className="h-4 w-4 text-emerald-500" />
              </div>
              <div className="mt-2 flex items-baseline gap-2 font-mono">
                <span className="text-2xl font-bold text-foreground">{apm?.totalRequests ?? 0}</span>
                <span className="text-xs text-emerald-500">({apm?.reqLastMinute ?? 0} req/phút)</span>
              </div>
              <div className="mt-2 text-[11px] text-muted-foreground">
                Uptime: <span className="font-mono text-foreground">{formatUptime(apm?.uptimeSeconds ?? 0)}</span> ·
                Header <code className="text-primary">X-Request-Id</code>
              </div>
            </div>

            <div className="rounded-xl border border-border bg-card p-4">
              <div className="flex items-center justify-between text-xs text-muted-foreground">
                <span>Tỷ lệ lỗi HTTP (4xx / 5xx)</span>
                <AlertTriangle className="h-4 w-4 text-amber-500" />
              </div>
              <div className="mt-2 flex items-baseline gap-2 font-mono">
                <span className="text-2xl font-bold text-foreground">{apm?.errorRatePct ?? 0}%</span>
                <span className="text-xs text-muted-foreground">error rate</span>
              </div>
              <div className="mt-2 flex items-center gap-3 text-[11px] font-mono text-muted-foreground">
                <span>4xx: {apm?.error4xxCount ?? 0}</span>
                <span className={(apm?.error5xxCount ?? 0) > 0 ? "text-rose-500 font-semibold" : ""}>
                  5xx: {apm?.error5xxCount ?? 0}
                </span>
              </div>
            </div>

            <div className="rounded-xl border border-border bg-card p-4">
              <div className="flex items-center justify-between text-xs text-muted-foreground">
                <span>Event-Loop Lag & RAM Process</span>
                <Cpu className="h-4 w-4 text-violet-500" />
              </div>
              <div className="mt-2 flex items-baseline gap-2 font-mono">
                <span className="text-2xl font-bold text-foreground">{apm?.eventLoop.currentLagMs ?? 0}ms</span>
                <span
                  className={`text-xs font-semibold ${
                    apm?.eventLoop.healthy !== false ? "text-emerald-500" : "text-rose-500"
                  }`}
                >
                  {apm?.eventLoop.healthy !== false ? "HEALTHY" : "CONGESTED"}
                </span>
              </div>
              <div className="mt-2 text-[11px] font-mono text-muted-foreground">
                RSS: {apm?.memoryMb.rss ?? 0}MB · Heap: {apm?.memoryMb.heapUsed ?? 0}/{apm?.memoryMb.heapTotal ?? 0}MB
              </div>
            </div>
          </div>

          {/* 3-State Circuit Breaker Control Panel */}
          <div className="rounded-xl border border-border bg-card p-5 space-y-4">
            <div className="flex flex-col sm:flex-row sm:items-center sm:justify-between gap-2">
              <div>
                <h2 className="text-base font-bold text-foreground flex items-center gap-2">
                  <Zap className="h-4 w-4 text-amber-500" />
                  Cầu dao Ngắt mạch 3 Trạng thái (Circuit Breaker FSM: CLOSED → OPEN → HALF_OPEN)
                </h2>
                <p className="text-xs text-muted-foreground mt-0.5">
                  Cô lập lỗi hiệu ứng domino từ Gmail SMTP, Telegram Bot và Gemini LLM — giữ lõi cấp cứu SOS 115 luôn sống!
                </p>
              </div>
              {isSuperAdmin && (
                <button
                  type="button"
                  onClick={() => prometheusMutation.mutate()}
                  disabled={prometheusMutation.isPending}
                  className="inline-flex items-center gap-1.5 rounded-lg border border-border bg-muted/50 px-3 py-1.5 text-xs font-mono text-foreground hover:bg-muted"
                >
                  <FileCode2 className="h-3.5 w-3.5 text-primary" />
                  {prometheusMutation.isPending ? "Đang xuất..." : "Xem Prometheus /metrics"}
                </button>
              )}
            </div>

            <div className="grid grid-cols-1 md:grid-cols-3 gap-4">
              {breakers.map((b) => {
                const stateStyle =
                  b.state === "OPEN"
                    ? "bg-rose-500/15 text-rose-500 border-rose-500/40"
                    : b.state === "HALF_OPEN"
                      ? "bg-amber-500/15 text-amber-500 border-amber-500/40"
                      : "bg-emerald-500/15 text-emerald-500 border-emerald-500/40";
                return (
                  <div key={b.name} className="rounded-xl border border-border bg-background/60 p-4 space-y-3">
                    <div className="flex items-start justify-between gap-2">
                      <div>
                        <div className="text-xs font-mono font-bold text-foreground">{b.name}</div>
                        <div className="text-[11px] text-muted-foreground">{b.labelVi}</div>
                      </div>
                      <span className={`rounded-full border px-2 py-0.5 text-[10px] font-mono font-bold ${stateStyle}`}>
                        {b.state}
                      </span>
                    </div>

                    <div className="grid grid-cols-3 gap-2 text-center rounded-lg bg-muted/40 p-2 text-[11px] font-mono">
                      <div>
                        <div className="text-muted-foreground">Calls</div>
                        <div className="font-bold text-foreground">{b.totalCalls}</div>
                      </div>
                      <div>
                        <div className="text-muted-foreground">Fail</div>
                        <div className="font-bold text-amber-500">{b.totalFailures}</div>
                      </div>
                      <div>
                        <div className="text-muted-foreground">Blocked</div>
                        <div className="font-bold text-rose-500">{b.totalShortCircuited}</div>
                      </div>
                    </div>

                    {b.lastError && (
                      <div className="rounded-md bg-rose-500/10 border border-rose-500/20 px-2.5 py-1.5 text-[11px] text-rose-500 break-words">
                        Lý do gần nhất: {b.lastError}
                        {b.remainingCooldownSec > 0 ? ` (Thử lại sau ${b.remainingCooldownSec}s)` : ""}
                      </div>
                    )}

                    {isSuperAdmin && (
                      <div className="flex items-center gap-2 pt-1">
                        <button
                          type="button"
                          onClick={() => breakerMutation.mutate({ name: b.name, action: "trip" })}
                          disabled={breakerMutation.isPending || b.state === "OPEN"}
                          className="flex-1 rounded-lg border border-rose-500/40 bg-rose-500/10 px-2.5 py-1.5 text-[11px] font-semibold text-rose-500 hover:bg-rose-500/20 disabled:opacity-40"
                        >
                          Giả lập Ngắt (Trip)
                        </button>
                        <button
                          type="button"
                          onClick={() => breakerMutation.mutate({ name: b.name, action: "reset" })}
                          disabled={breakerMutation.isPending || b.state === "CLOSED"}
                          className="flex-1 rounded-lg border border-emerald-500/40 bg-emerald-500/10 px-2.5 py-1.5 text-[11px] font-semibold text-emerald-500 hover:bg-emerald-500/20 disabled:opacity-40"
                        >
                          Khôi phục (Reset)
                        </button>
                      </div>
                    )}
                  </div>
                );
              })}
            </div>

            {prometheusText && (
              <div className="rounded-xl border border-border bg-zinc-950 text-emerald-400 p-4 space-y-2">
                <div className="flex items-center justify-between">
                  <span className="text-xs font-mono font-semibold">
                    Prometheus OpenMetrics Output (/api/admin/observability/metrics)
                  </span>
                  <button
                    type="button"
                    onClick={() => setPrometheusText(null)}
                    className="text-xs text-zinc-400 hover:text-white"
                  >
                    Đóng
                  </button>
                </div>
                <pre className="text-[11px] font-mono overflow-x-auto max-h-60 leading-relaxed whitespace-pre">
                  {prometheusText}
                </pre>
              </div>
            )}
          </div>

          {/* Top Slow Routes */}
          <div className="rounded-xl border border-border bg-card p-5 space-y-3">
            <h2 className="text-base font-bold text-foreground">Top Endpoints theo Độ trễ Trung bình (Live Profiler)</h2>
            <div className="overflow-x-auto">
              <table className="w-full text-xs">
                <thead>
                  <tr className="border-b border-border text-left text-muted-foreground">
                    <th className="py-2 pr-4">Endpoint (Normalized)</th>
                    <th className="py-2 px-3 text-right">Lượt gọi</th>
                    <th className="py-2 px-3 text-right">Lỗi</th>
                    <th className="py-2 px-3 text-right">TB (ms)</th>
                    <th className="py-2 pl-3 text-right">Đỉnh Max (ms)</th>
                  </tr>
                </thead>
                <tbody className="divide-y divide-border font-mono">
                  {(apm?.topSlowRoutes || []).map((r) => (
                    <tr key={r.endpoint} className="hover:bg-muted/30">
                      <td className="py-2 pr-4 text-foreground font-medium">{r.endpoint}</td>
                      <td className="py-2 px-3 text-right">{r.count}</td>
                      <td className={`py-2 px-3 text-right ${r.errorCount > 0 ? "text-amber-500 font-semibold" : "text-muted-foreground"}`}>
                        {r.errorCount}
                      </td>
                      <td className="py-2 px-3 text-right text-sky-500 font-semibold">{r.avgMs} ms</td>
                      <td className="py-2 pl-3 text-right text-muted-foreground">{r.maxMs} ms</td>
                    </tr>
                  ))}
                  {(!apm?.topSlowRoutes || apm.topSlowRoutes.length === 0) && (
                    <tr>
                      <td colSpan={5} className="py-6 text-center text-muted-foreground font-sans">
                        Chưa có mẫu đo HTTP trong phiên hiện tại.
                      </td>
                    </tr>
                  )}
                </tbody>
              </table>
            </div>
          </div>
        </div>
      )}

      {/* ===================================================================== */}
      {/* TAB 2: SECURITY GOVERNANCE, AES-256-GCM, HASH CHAIN & PDPD NĐ 13/2023 */}
      {/* ===================================================================== */}
      {activeTab === "security" && (
        <div className="space-y-6">
          {!isSuperAdmin ? (
            <div className="rounded-xl border border-amber-500/40 bg-amber-500/10 p-6 text-center space-y-2">
              <Lock className="h-8 w-8 text-amber-500 mx-auto" />
              <h2 className="text-base font-bold text-foreground">Khu vực Giới hạn Quyền SuperAdmin</h2>
              <p className="text-xs text-muted-foreground max-w-lg mx-auto">
                Theo chính sách phân quyền RBAC & Nghị định 13/2023/NĐ-CP, các thao tác xoay khóa mã hóa AES-256-GCM,
                xuất dữ liệu cá nhân và Crypto-Shredding chỉ dành cho tài khoản Tổng Chỉ Huy (SuperAdmin).
              </p>
            </div>
          ) : (
            <>
              {/* 4 Security KPI Cards */}
              <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-4">
                <div className="rounded-xl border border-border bg-card p-4">
                  <div className="flex items-center justify-between text-xs text-muted-foreground">
                    <span>Bao phủ Mã hóa AES-256-GCM</span>
                    <KeyRound className="h-4 w-4 text-emerald-500" />
                  </div>
                  <div className="mt-2 font-mono text-2xl font-bold text-emerald-500">
                    {sec?.encryptionCoverage.overallCoveragePct ?? 100}%
                  </div>
                  <div className="mt-1 text-[11px] font-mono text-muted-foreground">
                    Active Key ID: <span className="text-foreground">{sec?.encryptionCoverage.activeKid || "primary"}</span>{" "}
                    (Keyring: {sec?.encryptionCoverage.keyringSize ?? 1})
                  </div>
                </div>

                <div className="rounded-xl border border-border bg-card p-4">
                  <div className="flex items-center justify-between text-xs text-muted-foreground">
                    <span>Chuỗi băm Nhật ký SHA-256</span>
                    <Link2 className="h-4 w-4 text-sky-500" />
                  </div>
                  <div className="mt-2 flex items-center gap-2">
                    <span
                      className={`font-mono text-xl font-bold ${
                        effectiveChain?.valid !== false ? "text-emerald-500" : "text-rose-500"
                      }`}
                    >
                      {effectiveChain?.valid !== false ? "TOÀN VẸN" : "BỊ CAN THIỆP!"}
                    </span>
                  </div>
                  <div className="mt-1 text-[11px] font-mono text-muted-foreground">
                    Chained: {effectiveChain?.chainedCount ?? 0} · Seq #{effectiveChain?.latestChainSeq ?? 0}
                  </div>
                </div>

                <div className="rounded-xl border border-border bg-card p-4">
                  <div className="flex items-center justify-between text-xs text-muted-foreground">
                    <span>OWASP NoSQL / Proto Chặn</span>
                    <ShieldAlert className="h-4 w-4 text-amber-500" />
                  </div>
                  <div className="mt-2 font-mono text-2xl font-bold text-foreground">
                    {(sec?.threatMetrics.nosqlInjectionBlocked ?? 0) +
                      (sec?.threatMetrics.prototypePollutionBlocked ?? 0)}
                  </div>
                  <div className="mt-1 text-[11px] text-muted-foreground">
                    NoSQL: {sec?.threatMetrics.nosqlInjectionBlocked ?? 0} · Proto:{" "}
                    {sec?.threatMetrics.prototypePollutionBlocked ?? 0}
                  </div>
                </div>

                <div className="rounded-xl border border-border bg-card p-4">
                  <div className="flex items-center justify-between text-xs text-muted-foreground">
                    <span>Khóa Brute-Force (HTTP 429)</span>
                    <Lock className="h-4 w-4 text-rose-500" />
                  </div>
                  <div className="mt-2 font-mono text-2xl font-bold text-foreground">
                    {sec?.threatMetrics.bruteForceLockouts ?? 0}
                  </div>
                  <div className="mt-1 text-[11px] text-muted-foreground">
                    Đang khóa: {sec?.threatMetrics.activeLockedKeys ?? 0} IP/TK · Ngưỡng: 5 lần/15p
                  </div>
                </div>
              </div>

              {/* AES-256-GCM Keyring & Zero-Downtime Rotation */}
              <div className="rounded-xl border border-border bg-card p-5 space-y-4">
                <div className="flex flex-col md:flex-row md:items-center md:justify-between gap-3">
                  <div>
                    <h2 className="text-base font-bold text-foreground flex items-center gap-2">
                      <KeyRound className="h-4 w-4 text-emerald-500" />
                      Quản trị Mã hóa Tầng Trường (AES-256-GCM AEAD) & Xoay khóa Zero-Downtime
                    </h2>
                    <p className="text-xs text-muted-foreground mt-0.5">
                      Kiểm chứng giải mã vòng tròn (round-trip) trước khi ghi xuống MongoDB — bảo vệ 100% Hồ sơ Y tế, Danh bạ & Voice Memo.
                    </p>
                  </div>
                  <div className="flex flex-wrap items-center gap-3">
                    <label className="inline-flex items-center gap-1.5 text-xs text-muted-foreground cursor-pointer">
                      <input
                        type="checkbox"
                        checked={forceRefreshIv}
                        onChange={(e) => setForceRefreshIv(e.target.checked)}
                        className="rounded border-border"
                      />
                      Làm mới cả IV 96-bit
                    </label>
                    <button
                      type="button"
                      onClick={() => rotateKeysMutation.mutate()}
                      disabled={rotateKeysMutation.isPending}
                      className="inline-flex items-center gap-1.5 rounded-lg bg-emerald-600 px-3.5 py-2 text-xs font-semibold text-white hover:bg-emerald-700 disabled:opacity-50"
                    >
                      <RefreshCw className={`h-3.5 w-3.5 ${rotateKeysMutation.isPending ? "animate-spin" : ""}`} />
                      {rotateKeysMutation.isPending ? "Đang xoay khóa..." : "Xoay khóa Zero-Downtime"}
                    </button>
                  </div>
                </div>

                <div className="overflow-x-auto">
                  <table className="w-full text-xs">
                    <thead>
                      <tr className="border-b border-border text-left text-muted-foreground">
                        <th className="py-2 pr-4">Collection dữ liệu nhạy cảm</th>
                        <th className="py-2 px-3 text-right">Tổng bản ghi</th>
                        <th className="py-2 px-3 text-right">Khóa hiện tại</th>
                        <th className="py-2 px-3 text-right">Khóa cũ</th>
                        <th className="py-2 px-3 text-right">Plaintext</th>
                        <th className="py-2 pl-3 text-right">Bao phủ (%)</th>
                      </tr>
                    </thead>
                    <tbody className="divide-y divide-border">
                      {(sec?.encryptionCoverage.collections || []).map((c) => (
                        <tr key={c.collection}>
                          <td className="py-2.5 pr-4">
                            <div className="font-mono font-semibold text-foreground">{c.collection}</div>
                            <div className="text-[11px] text-muted-foreground">{c.labelVi}</div>
                          </td>
                          <td className="py-2.5 px-3 text-right font-mono">{c.totalRecords}</td>
                          <td className="py-2.5 px-3 text-right font-mono text-emerald-500 font-semibold">
                            {c.currentKeyEncrypted}
                          </td>
                          <td className="py-2.5 px-3 text-right font-mono text-amber-500">{c.legacyKeyEncrypted}</td>
                          <td
                            className={`py-2.5 px-3 text-right font-mono ${
                              c.plaintextUnencrypted > 0 ? "text-rose-500 font-bold" : "text-muted-foreground"
                            }`}
                          >
                            {c.plaintextUnencrypted}
                          </td>
                          <td className="py-2.5 pl-3 text-right font-mono font-bold text-foreground">
                            {c.coveragePct}%
                          </td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
              </div>

              {/* SHA-256 Hash-Chain Verifier + PDPD Nghị định 13/2023 Side by Side */}
              <div className="grid grid-cols-1 lg:grid-cols-2 gap-6">
                {/* Audit Chain Card */}
                <div className="rounded-xl border border-border bg-card p-5 space-y-4">
                  <div className="flex items-start justify-between gap-2">
                    <div>
                      <h2 className="text-base font-bold text-foreground flex items-center gap-2">
                        <Link2 className="h-4 w-4 text-sky-500" />
                        Kiểm toán Chuỗi băm Bất biến SHA-256 (SystemLog)
                      </h2>
                      <p className="text-xs text-muted-foreground mt-0.5">
                        Mỗi bản ghi nhật ký liên kết mật mã với <code className="text-primary">prevHash</code> của bản ghi
                        trước đó — phát hiện ngay nếu CSDL bị sửa tay!
                      </p>
                    </div>
                    <button
                      type="button"
                      onClick={() => verifyChainMutation.mutate()}
                      disabled={verifyChainMutation.isPending}
                      className="inline-flex items-center gap-1.5 rounded-lg border border-sky-500/40 bg-sky-500/10 px-3 py-1.5 text-xs font-semibold text-sky-500 hover:bg-sky-500/20 disabled:opacity-50 shrink-0"
                    >
                      <ShieldCheck className="h-3.5 w-3.5" />
                      {verifyChainMutation.isPending ? "Đang kiểm..." : "Kiểm toán ngay"}
                    </button>
                  </div>

                  {effectiveChain && (
                    <div className="rounded-lg border border-border bg-background/60 p-3.5 space-y-2 text-xs font-mono">
                      <div className="flex justify-between">
                        <span className="text-muted-foreground">Trạng thái:</span>
                        <span className={effectiveChain.valid ? "text-emerald-500 font-bold" : "text-rose-500 font-bold"}>
                          {effectiveChain.valid ? "HỢP LỆ 100% (KHÔNG BỊ SỬA ĐỔI)" : `LỖI: ${effectiveChain.brokenReason}`}
                        </span>
                      </div>
                      <div className="flex justify-between">
                        <span className="text-muted-foreground">Số mắt xích đã xác thực:</span>
                        <span className="text-foreground">
                          {effectiveChain.checkedCount} / {effectiveChain.chainedCount} (Legacy trước N41:{" "}
                          {effectiveChain.legacyUnchainedCount})
                        </span>
                      </div>
                      <div className="flex justify-between">
                        <span className="text-muted-foreground">Mắt xích mới nhất:</span>
                        <span className="text-foreground">Seq #{effectiveChain.latestChainSeq}</span>
                      </div>
                      {effectiveChain.latestHash && (
                        <div className="pt-1 border-t border-border">
                          <div className="text-[10px] text-muted-foreground">SHA-256 Head Hash:</div>
                          <div className="text-[11px] text-primary break-all">{effectiveChain.latestHash}</div>
                        </div>
                      )}
                    </div>
                  )}

                  {/* Recent Security Audit Rows */}
                  <div className="space-y-2">
                    <div className="text-xs font-semibold text-muted-foreground">Nhật ký Bảo mật gần đây</div>
                    <div className="max-h-56 overflow-y-auto space-y-1.5 pr-1">
                      {(sec?.recentSecurityLogs || []).map((log) => (
                        <div
                          key={log.id}
                          className="rounded-lg border border-border bg-muted/20 px-3 py-2 text-[11px] space-y-0.5"
                        >
                          <div className="flex items-center justify-between gap-2">
                            <span className="font-mono font-semibold text-primary">{log.actionType}</span>
                            <span className="font-mono text-[10px] text-muted-foreground">
                              {log.chainSeq ? `#${log.chainSeq}` : "legacy"} ·{" "}
                              {new Date(log.createdAt).toLocaleString("vi-VN")}
                            </span>
                          </div>
                          {log.description && <div className="text-foreground">{log.description}</div>}
                          {log.entryHashShort && (
                            <div className="font-mono text-[10px] text-muted-foreground">SHA-256: {log.entryHashShort}</div>
                          )}
                        </div>
                      ))}
                    </div>
                  </div>
                </div>

                {/* Vietnam PDPD Nghị định 13/2023 Panel */}
                <div className="rounded-xl border border-border bg-card p-5 space-y-4">
                  <div>
                    <h2 className="text-base font-bold text-foreground flex items-center gap-2">
                      <Shield className="h-4 w-4 text-violet-500" />
                      Tuân thủ Nghị định 13/2023/NĐ-CP (Bảo vệ Dữ liệu Cá nhân — PDPD)
                    </h2>
                    <p className="text-xs text-muted-foreground mt-0.5">
                      Thực thi Điều 9 (Quyền cung cấp dữ liệu ký số) & Điều 16 (Quyền xóa dữ liệu / Crypto-Shredding có
                      lá chắn bảo vệ ca SOS đang chạy).
                    </p>
                  </div>

                  <div className="space-y-2">
                    <label className="text-xs font-medium text-foreground">Chọn chủ thể dữ liệu (User)</label>
                    <select
                      value={selectedPdpdUserId}
                      onChange={(e) => {
                        setSelectedPdpdUserId(e.target.value);
                        setConfirmShredStep(false);
                      }}
                      className="w-full rounded-lg border border-border bg-background px-3 py-2 text-xs text-foreground"
                    >
                      <option value="">-- Chọn người dùng từ MongoDB --</option>
                      {(sec?.pdpdSubjects || []).map((u) => (
                        <option key={u.id} value={u.id}>
                          {u.fullName} {u.safeId ? `[${u.safeId}]` : ""} {u.phoneNumber ? `· ${u.phoneNumber}` : ""}{" "}
                          {!u.isActive ? "(Đã ẩn danh/Khóa)" : ""}
                        </option>
                      ))}
                    </select>
                  </div>

                  {/* Art. 9 Export */}
                  <div className="rounded-lg border border-border bg-background/60 p-3.5 space-y-2.5">
                    <div className="text-xs font-semibold text-foreground">
                      1. Điều 9 — Xuất Gói Dữ liệu Cá nhân & Y tế (JSON + HMAC-SHA256)
                    </div>
                    <button
                      type="button"
                      disabled={!selectedPdpdUserId || exportPdpdMutation.isPending}
                      onClick={() => exportPdpdMutation.mutate(selectedPdpdUserId)}
                      className="inline-flex items-center gap-2 rounded-lg bg-primary px-3.5 py-2 text-xs font-semibold text-primary-foreground hover:opacity-90 disabled:opacity-40"
                    >
                      <Download className="h-3.5 w-3.5" />
                      {exportPdpdMutation.isPending ? "Đang trích xuất & ký số..." : "Tải gói dữ liệu PDPD (.json)"}
                    </button>
                    {lastExportProof && (
                      <div className="rounded-md bg-emerald-500/10 border border-emerald-500/30 p-2.5 text-[11px] font-mono space-y-1">
                        <div className="text-emerald-500 font-semibold">Đã ký chứng thực HMAC-SHA256!</div>
                        <div className="text-muted-foreground break-all">SHA-256: {lastExportProof.sha256Digest}</div>
                        <div className="text-muted-foreground break-all">HMAC: {lastExportProof.hmacSignature}</div>
                      </div>
                    )}
                  </div>

                  {/* Art. 16 Crypto-Shredding */}
                  <div className="rounded-lg border border-rose-500/30 bg-rose-500/5 p-3.5 space-y-2.5">
                    <div className="text-xs font-semibold text-rose-500">
                      2. Điều 16 — Ẩn danh hóa & Hủy PII (Crypto-Shredding Không thể đảo ngược)
                    </div>
                    <input
                      type="text"
                      value={shredReason}
                      onChange={(e) => setShredReason(e.target.value)}
                      placeholder="Lý do pháp lý thực hiện xóa dữ liệu..."
                      className="w-full rounded-lg border border-border bg-background px-3 py-1.5 text-xs text-foreground"
                    />
                    {!confirmShredStep ? (
                      <button
                        type="button"
                        disabled={!selectedPdpdUserId}
                        onClick={() => setConfirmShredStep(true)}
                        className="inline-flex items-center gap-1.5 rounded-lg border border-rose-500/50 bg-rose-500/10 px-3.5 py-2 text-xs font-semibold text-rose-500 hover:bg-rose-500/20 disabled:opacity-40"
                      >
                        <Trash2 className="h-3.5 w-3.5" />
                        Yêu cầu Crypto-Shredding Chủ thể này
                      </button>
                    ) : (
                      <div className="flex flex-wrap items-center gap-2">
                        <button
                          type="button"
                          disabled={shredPdpdMutation.isPending}
                          onClick={() =>
                            shredPdpdMutation.mutate({ userId: selectedPdpdUserId, reason: shredReason })
                          }
                          className="inline-flex items-center gap-1.5 rounded-lg bg-rose-600 px-3.5 py-2 text-xs font-semibold text-white hover:bg-rose-700 disabled:opacity-50"
                        >
                          <Trash2 className="h-3.5 w-3.5" />
                          {shredPdpdMutation.isPending ? "Đang hủy PII..." : "XÁC NHẬN HỦY VĨNH VIỄN PII"}
                        </button>
                        <button
                          type="button"
                          onClick={() => setConfirmShredStep(false)}
                          className="rounded-lg border border-border bg-card px-3 py-2 text-xs text-foreground"
                        >
                          Hủy bỏ
                        </button>
                      </div>
                    )}
                    {lastShredCert && (
                      <div className="rounded-md bg-background border border-border p-2.5 text-[11px] font-mono space-y-1">
                        <div className="text-foreground font-semibold">
                          Chứng chỉ Hủy dữ liệu: {lastShredCert.anonymizedTag}
                        </div>
                        <div className="text-muted-foreground break-all">
                          Cert Hash: {lastShredCert.shredCertificateHash}
                        </div>
                      </div>
                    )}
                  </div>
                </div>
              </div>
            </>
          )}
        </div>
      )}

      {/* ===================================================================== */}
      {/* TAB 3: 3 STRATEGIC AI ENGINES (AI-7 DBSCAN, AI-8 COVERAGE, AI-9 PSI)  */}
      {/* ===================================================================== */}
      {activeTab === "ai" && (
        <div className="space-y-6">
          {/* 9-Model Suite Overview Banner */}
          <div className="grid grid-cols-2 md:grid-cols-4 gap-4">
            <div className="rounded-xl border border-primary/30 bg-primary/5 p-4">
              <div className="text-xs text-muted-foreground">Tổng hệ sinh thái AI SafeSolo</div>
              <div className="mt-1 font-mono text-2xl font-bold text-primary">
                {ai?.aiSuiteSummary.totalAiModelsAndEngines ?? 9} Mô hình
              </div>
              <div className="text-[11px] text-muted-foreground">3 Edge TFLite + 3 Backend ML + 3 Strategic AI</div>
            </div>
            <div className="rounded-xl border border-border bg-card p-4">
              <div className="text-xs text-muted-foreground">AI-7 Điểm nóng DBSCAN (30 ngày)</div>
              <div className="mt-1 font-mono text-2xl font-bold text-foreground">
                {ai?.ai7Hotspots.historicalHotspots.length ?? 0} Cụm
              </div>
              <div className="text-[11px] text-muted-foreground">
                Phân tích {ai?.ai7Hotspots.totalIncidentsAnalyzed ?? 0} sự cố thật
              </div>
            </div>
            <div className="rounded-xl border border-border bg-card p-4">
              <div className="text-xs text-muted-foreground">AI-8 Độ phủ Hiệp sĩ / OpenAED</div>
              <div className="mt-1 font-mono text-2xl font-bold text-foreground">
                {ai?.ai8Coverage.totals.heroCoveragePct ?? 100}% / {ai?.ai8Coverage.totals.aedCoveragePct ?? 100}%
              </div>
              <div className="text-[11px] text-muted-foreground">
                {ai?.ai8Coverage.totals.blindSpotUsersCount ?? 0} cư dân vùng mù cần bổ sung
              </div>
            </div>
            <div className="rounded-xl border border-border bg-card p-4">
              <div className="text-xs text-muted-foreground">AI-9 MLOps PSI Drift (6 Model)</div>
              <div className="mt-1 font-mono text-2xl font-bold text-emerald-500">
                {ai?.ai9Drift.summary.stableCount ?? 6}/{ai?.ai9Drift.summary.totalModelsMonitored ?? 6} Ổn định
              </div>
              <div className="text-[11px] text-muted-foreground">
                Cần Retrain: {ai?.ai9Drift.summary.retrainRequiredCount ?? 0} · Cảnh báo:{" "}
                {ai?.ai9Drift.summary.warningCount ?? 0}
              </div>
            </div>
          </div>

          {/* AI-7: DBSCAN Auto-MCI & Hotspots */}
          <div className="rounded-xl border border-border bg-card p-5 space-y-4">
            <div className="flex flex-col sm:flex-row sm:items-center sm:justify-between gap-2">
              <div>
                <h2 className="text-base font-bold text-foreground flex items-center gap-2">
                  <Flame className="h-4 w-4 text-rose-500" />
                  AI-7: Phân cụm Không-Thời gian DBSCAN (Haversine) & Phát hiện Tai nạn Hàng loạt (Auto-MCI)
                </h2>
                <p className="text-xs text-muted-foreground">
                  Tự động quét cụm ≥ 3 ca SOS đồng thời trong bán kính 500m / 15 phút để đề xuất kích hoạt MCI, và bản đồ
                  điểm nóng rủi ro 30 ngày.
                </p>
              </div>
              <span
                className={`rounded-full px-3 py-1 text-xs font-mono font-bold ${
                  ai?.ai7Hotspots.autoMciDetected
                    ? "bg-rose-500 text-white animate-pulse"
                    : "bg-emerald-500/15 text-emerald-500 border border-emerald-500/30"
                }`}
              >
                {ai?.ai7Hotspots.autoMciDetected
                  ? `PHÁT HIỆN ${ai.ai7Hotspots.autoMciCandidates.length} CỤM MCI!`
                  : "KHÔNG CÓ CỤM MCI ĐỘT BIẾN"}
              </span>
            </div>

            {ai?.ai7Hotspots.autoMciDetected && (
              <div className="rounded-xl border border-rose-500/50 bg-rose-500/10 p-4 space-y-2">
                {ai.ai7Hotspots.autoMciCandidates.map((mci) => (
                  <div key={mci.clusterId} className="text-xs space-y-1">
                    <div className="font-bold text-rose-500">
                      [{mci.clusterId}] {mci.incidentCount} ca SOS trong bán kính {mci.radiusMeters}m tại{" "}
                      {mci.sampleAddress} ({mci.centerLat}, {mci.centerLng})
                    </div>
                    <div className="text-foreground">{mci.recommendedActionVi}</div>
                  </div>
                ))}
              </div>
            )}

            <div className="overflow-x-auto">
              <table className="w-full text-xs">
                <thead>
                  <tr className="border-b border-border text-left text-muted-foreground">
                    <th className="py-2 pr-3">Mã cụm</th>
                    <th className="py-2 px-3">Khu vực / Tọa độ tâm</th>
                    <th className="py-2 px-3">Loại chủ đạo</th>
                    <th className="py-2 px-3 text-right">Số ca</th>
                    <th className="py-2 px-3 text-right">Bán kính</th>
                    <th className="py-2 px-3">Cao điểm</th>
                    <th className="py-2 pl-3">Mức độ</th>
                  </tr>
                </thead>
                <tbody className="divide-y divide-border">
                  {(ai?.ai7Hotspots.historicalHotspots || []).map((h) => (
                    <tr key={h.clusterId} className="hover:bg-muted/20">
                      <td className="py-2.5 pr-3 font-mono font-bold text-primary">{h.clusterId}</td>
                      <td className="py-2.5 px-3">
                        <div className="font-medium text-foreground">{h.sampleAddress}</div>
                        <div className="font-mono text-[10px] text-muted-foreground">
                          {h.centerLat}, {h.centerLng}
                        </div>
                      </td>
                      <td className="py-2.5 px-3 font-mono">{h.dominantType}</td>
                      <td className="py-2.5 px-3 text-right font-mono font-bold">{h.incidentCount}</td>
                      <td className="py-2.5 px-3 text-right font-mono">{h.radiusMeters}m</td>
                      <td className="py-2.5 px-3 font-mono">{h.peakHourVn}</td>
                      <td className="py-2.5 pl-3">
                        <span
                          className={`rounded-full px-2 py-0.5 text-[10px] font-mono font-bold ${
                            h.riskLevel === "CRITICAL"
                              ? "bg-rose-500/15 text-rose-500"
                              : h.riskLevel === "HIGH"
                                ? "bg-amber-500/15 text-amber-500"
                                : "bg-sky-500/15 text-sky-500"
                          }`}
                        >
                          {h.riskLevel}
                        </span>
                      </td>
                    </tr>
                  ))}
                  {(!ai?.ai7Hotspots.historicalHotspots || ai.ai7Hotspots.historicalHotspots.length === 0) && (
                    <tr>
                      <td colSpan={7} className="py-5 text-center text-muted-foreground">
                        Chưa phát hiện cụm điểm nóng dày đặc nào trong 30 ngày qua (tất cả sự cố phân bố rải rác).
                      </td>
                    </tr>
                  )}
                </tbody>
              </table>
            </div>
          </div>

          {/* AI-8: Rescue Coverage Blind-Spot & OpenAED Optimizer */}
          <div className="rounded-xl border border-border bg-card p-5 space-y-4">
            <div>
              <h2 className="text-base font-bold text-foreground flex items-center gap-2">
                <MapPin className="h-4 w-4 text-emerald-500" />
                AI-8: Dự báo Vùng mù Cứu hộ & Tối ưu Hóa Vị trí Đặt Tủ OpenAED / Tuyển Hiệp sĩ
              </h2>
              <p className="text-xs text-muted-foreground">
                Đánh giá khoảng cách từ {ai?.ai8Coverage.totals.geolocatedUsers ?? 0} cư dân tới{" "}
                {ai?.ai8Coverage.totals.activeKycHeroesWithGps ?? 0} Hiệp sĩ KYC (ngưỡng &gt; 3km / ETA &gt; 10 phút) và{" "}
                {ai?.ai8Coverage.totals.readySafePointAssets ?? 0} tủ OpenAED (ngưỡng vàng &gt; 1.5km).
              </p>
            </div>

            <div className="grid grid-cols-1 md:grid-cols-3 gap-4">
              {(ai?.ai8Coverage.topRecommendations || []).map((rec) => (
                <div key={rec.zoneId} className="rounded-xl border border-border bg-background/60 p-4 space-y-2.5">
                  <div className="flex items-center justify-between">
                    <span className="rounded-md bg-emerald-500/15 text-emerald-500 px-2 py-0.5 text-[11px] font-mono font-bold">
                      TOP #{rec.rank} · {rec.zoneId}
                    </span>
                    <span className="text-[11px] font-mono text-muted-foreground">Impact: {rec.impactScore}</span>
                  </div>
                  <div className="text-xs font-semibold text-foreground">{rec.recommendationVi}</div>
                  <div className="grid grid-cols-2 gap-2 text-[11px] font-mono text-muted-foreground pt-1 border-t border-border">
                    <div>Tọa độ: {rec.centerLat.toFixed(4)}, {rec.centerLng.toFixed(4)}</div>
                    <div className="text-right text-emerald-500 font-semibold">
                      Giảm ETA ~{rec.projectedEtaReductionMin}p
                    </div>
                    <div>Cư dân ảnh hưởng: {rec.affectedUsersCount}</div>
                    <div className="text-right">Cách Hero: {rec.avgNearestHeroKm}km</div>
                  </div>
                </div>
              ))}
              {(!ai?.ai8Coverage.topRecommendations || ai.ai8Coverage.topRecommendations.length === 0) && (
                <div className="col-span-full rounded-lg border border-emerald-500/30 bg-emerald-500/5 p-4 text-xs text-emerald-500 text-center">
                  Mạng lưới Hiệp sĩ KYC & Tủ OpenAED hiện phủ kín 100% cư dân có tọa độ GPS!
                </div>
              )}
            </div>
          </div>

          {/* AI-9: MLOps Model Drift Watchdog (PSI) */}
          <div className="rounded-xl border border-border bg-card p-5 space-y-4">
            <div>
              <h2 className="text-base font-bold text-foreground flex items-center gap-2">
                <BrainCircuit className="h-4 w-4 text-violet-500" />
                AI-9: Trạm Giám sát Trôi dạt Mô hình MLOps (Population Stability Index — PSI & HITL FP%)
              </h2>
              <p className="text-xs text-muted-foreground">
                Tự động tính chỉ số PSI trên dữ liệu <code>MlTelemetryRecord</code> cho cả 6 mô hình ML (PSI &lt; 0.10:
                Ổn định · 0.10–0.25: Cảnh báo · ≥ 0.25 hoặc HITL Báo giả ≥ 30%: Bắt buộc Retrain).
              </p>
            </div>

            <div className="overflow-x-auto">
              <table className="w-full text-xs">
                <thead>
                  <tr className="border-b border-border text-left text-muted-foreground">
                    <th className="py-2 pr-3">Mô hình ML</th>
                    <th className="py-2 px-3 text-right">Mẫu 30d</th>
                    <th className="py-2 px-3 text-right">Chỉ số PSI</th>
                    <th className="py-2 px-3 text-right">HITL Báo giả</th>
                    <th className="py-2 px-3 text-right">Latency TB</th>
                    <th className="py-2 px-3">Trạng thái</th>
                    <th className="py-2 pl-3">Khuyến nghị MLOps</th>
                  </tr>
                </thead>
                <tbody className="divide-y divide-border">
                  {(ai?.ai9Drift.models || []).map((m) => {
                    const statusBadge =
                      m.overallStatus === "RETRAIN_REQUIRED"
                        ? "bg-rose-500/15 text-rose-500 border-rose-500/40"
                        : m.overallStatus === "DRIFT_WARNING"
                          ? "bg-amber-500/15 text-amber-500 border-amber-500/40"
                          : "bg-emerald-500/15 text-emerald-500 border-emerald-500/40";
                    return (
                      <tr key={m.modelId} className="hover:bg-muted/20">
                        <td className="py-2.5 pr-3">
                          <div className="font-mono font-bold text-foreground">{m.modelId}</div>
                          <div className="text-[11px] text-muted-foreground">{m.nameVi}</div>
                        </td>
                        <td className="py-2.5 px-3 text-right font-mono">{m.totalSamples}</td>
                        <td className="py-2.5 px-3 text-right font-mono font-bold text-foreground">
                          {m.psi.toFixed(4)}
                        </td>
                        <td className="py-2.5 px-3 text-right font-mono">
                          {m.hitlFalsePositivePct}% ({m.hitlLabeledCount} nhãn)
                        </td>
                        <td className="py-2.5 px-3 text-right font-mono text-muted-foreground">{m.avgLatencyMs}ms</td>
                        <td className="py-2.5 px-3">
                          <span className={`rounded-full border px-2 py-0.5 text-[10px] font-mono font-bold ${statusBadge}`}>
                            {m.overallStatus}
                          </span>
                        </td>
                        <td className="py-2.5 pl-3 text-[11px] text-muted-foreground max-w-xs">{m.recommendationVi}</td>
                      </tr>
                    );
                  })}
                </tbody>
              </table>
            </div>
          </div>
        </div>
      )}

      {/* ===================================================================== */}
      {/* TAB 4: LIVE 8-SHIELD DEFENSE SELF-AUDIT REPORT (PRINTABLE FOR JURY)   */}
      {/* ===================================================================== */}
      {activeTab === "audit" && (
        <div className="space-y-6">
          <div className="rounded-xl border border-border bg-card p-6 space-y-5">
            <div className="flex flex-col md:flex-row md:items-center md:justify-between gap-4 border-b border-border pb-4">
              <div>
                <h2 className="text-lg font-bold text-foreground flex items-center gap-2">
                  <ShieldCheck className="h-5 w-5 text-emerald-500" />
                  Báo cáo Tự kiểm định 8 Lá chắn Kiến trúc & Bảo mật (Live Verification Proof)
                </h2>
                <p className="text-xs text-muted-foreground mt-1">
                  Thực thi trực tiếp 8 bài kiểm thử mật mã, phòng thủ OWASP, tường lửa Duress P0, tầng an toàn Y khoa &
                  cầu dao ngắt mạch ngay trên Backend sống — xuất trình cho Hội đồng Chấm Khóa luận.
                </p>
              </div>
              <div className="flex items-center gap-2 print:hidden">
                {isSuperAdmin && (
                  <button
                    type="button"
                    onClick={() => selfAuditMutation.mutate()}
                    disabled={selfAuditMutation.isPending}
                    className="inline-flex items-center gap-2 rounded-lg bg-primary px-4 py-2 text-xs font-semibold text-primary-foreground hover:opacity-90 disabled:opacity-50"
                  >
                    <Sparkles className="h-4 w-4" />
                    {selfAuditMutation.isPending ? "Đang thực thi 8 kiểm thử..." : "Chạy Kiểm định Ngay"}
                  </button>
                )}
                {selfAuditResult && (
                  <button
                    type="button"
                    onClick={() => window.print()}
                    className="inline-flex items-center gap-2 rounded-lg border border-border bg-background px-3.5 py-2 text-xs font-semibold text-foreground hover:bg-muted"
                  >
                    <Printer className="h-4 w-4" />
                    In Báo cáo cho Hội đồng
                  </button>
                )}
              </div>
            </div>

            {!selfAuditResult ? (
              <div className="py-12 text-center space-y-3">
                <Shield className="h-12 w-12 text-primary/40 mx-auto" />
                <div className="text-sm font-semibold text-foreground">
                  Nhấn &ldquo;Chạy Kiểm định Ngay&rdquo; để thực thi 8 bài kiểm thử mật mã & kiến trúc trực tiếp
                </div>
                <p className="text-xs text-muted-foreground max-w-md mx-auto">
                  Hệ thống sẽ giả lập tấn công sửa bit AES-GCM, tiêm toán tử NoSQL <code>$ne/$where</code>, thử Brute-Force,
                  xác thực chuỗi băm SHA-256, thử giả mạo HMAC Email ACK, kiểm tra Tường lửa Duress, Safety Floor SpO2 &amp;
                  Circuit Breaker.
                </p>
              </div>
            ) : (
              <div className="space-y-5">
                {/* Score Summary */}
                <div className="flex flex-col sm:flex-row items-center justify-between gap-4 rounded-xl border border-emerald-500/30 bg-emerald-500/5 p-5">
                  <div className="flex items-center gap-4">
                    <div className="flex h-20 w-20 items-center justify-center rounded-full border-4 border-emerald-500 bg-background font-mono text-2xl font-extrabold text-emerald-500">
                      {selfAuditResult.score}
                    </div>
                    <div>
                      <div className="text-xs font-mono uppercase text-emerald-500 font-bold">
                        {selfAuditResult.grade}
                      </div>
                      <div className="text-lg font-bold text-foreground">
                        Đạt {selfAuditResult.passedCount} / {selfAuditResult.totalChecks} Lá chắn An toàn &amp; Bảo mật
                      </div>
                      <div className="text-xs text-muted-foreground font-mono">
                        Thời điểm chứng thực: {new Date(selfAuditResult.ranAt).toLocaleString("vi-VN")}
                      </div>
                    </div>
                  </div>
                  <div className="text-right font-mono text-xs text-muted-foreground">
                    <div>Thang điểm tối đa: {selfAuditResult.maxScore}</div>
                    <div>Cán bộ thực hiện: {adminUser?.name || "SuperAdmin"}</div>
                  </div>
                </div>

                {/* 8 Shields List */}
                <div className="grid grid-cols-1 md:grid-cols-2 gap-3">
                  {selfAuditResult.checks.map((c, idx) => (
                    <div
                      key={c.id}
                      className={`rounded-xl border p-4 space-y-1.5 ${
                        c.passed
                          ? "border-emerald-500/30 bg-emerald-500/5"
                          : "border-rose-500/40 bg-rose-500/10"
                      }`}
                    >
                      <div className="flex items-start justify-between gap-2">
                        <div className="flex items-center gap-2">
                          {c.passed ? (
                            <CheckCircle2 className="h-4 w-4 text-emerald-500 shrink-0" />
                          ) : (
                            <XCircle className="h-4 w-4 text-rose-500 shrink-0" />
                          )}
                          <span className="text-xs font-bold text-foreground">
                            Lá chắn #{idx + 1}: {c.title}
                          </span>
                        </div>
                        <span
                          className={`rounded-full px-2 py-0.5 text-[10px] font-mono font-bold shrink-0 ${
                            c.passed ? "bg-emerald-500/20 text-emerald-500" : "bg-rose-500/20 text-rose-500"
                          }`}
                        >
                          {c.passed ? `+${c.weight}đ PASS` : "0đ FAIL"}
                        </span>
                      </div>
                      <div className="text-[11px] text-muted-foreground pl-6">{c.evidence}</div>
                      <div className="text-[10px] font-mono text-muted-foreground/70 pl-6">
                        {c.id} · {c.category}
                      </div>
                    </div>
                  ))}
                </div>
              </div>
            )}
          </div>
        </div>
      )}
    </div>
  );
}
