import { useMemo, useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { useNavigate } from "@tanstack/react-router";
import {
  Activity,
  AlertOctagon,
  Check,
  Copy,
  ExternalLink,
  Layers,
  Play,
  QrCode,
  RefreshCw,
  ShieldAlert,
  Sparkles,
  Wifi,
  X,
} from "lucide-react";
import { OfflineQrCode } from "@/components/OfflineQrCode";
import {
  fetchAdminOverview,
  fetchHealthInfo,
  prepareDefenseStageApi,
  triggerDefenseScenarioApi,
  type DefenseScenarioKey,
} from "@/lib/api";

const SCENARIO_CARDS: Array<{
  key: DefenseScenarioKey;
  badge: string;
  title: string;
  desc: string;
  targetRoute: "/" | "/vitals" | "/mci" | "/audit";
  accent: string;
}> = [
  {
    key: "DURESS_BLACKBOX",
    badge: "NHÓM 7 + 8",
    title: "Duress PIN 9999 + Blackbox Camera2/Mic",
    desc: "Tạo ca SOS ngầm P0, đính kèm chuỗi bằng chứng SHA-256 và sinh link công khai /track/:token.",
    targetRoute: "/",
    accent: "border-purple-500/40 bg-purple-950/20 text-purple-300",
  },
  {
    key: "GUARDIAN_ESCALATION_60S",
    badge: "NHÓM 8",
    title: "Leo Thang Người Thân Sau 60s Chưa ACK",
    desc: "Ép bước nhảy Escalation Step 1 -> 2 trên ca đang mở để kiểm chứng cảnh báo khẩn người bảo trợ dự phòng.",
    targetRoute: "/",
    accent: "border-amber-500/40 bg-amber-950/20 text-amber-300",
  },
  {
    key: "WATCH_CLOUD_FALLBACK",
    badge: "NHÓM 7",
    title: "Watch 5 Direct Cloud Fallback (FIFO)",
    desc: "Bơm gói telemetry HR 146 BPM, SpO2 88%, SVM 4.12G thẳng lên /vitals qua SSE khi mất Bluetooth.",
    targetRoute: "/vitals",
    accent: "border-sky-500/40 bg-sky-950/20 text-sky-300",
  },
  {
    key: "MCI_MULTI_VICTIM",
    badge: "NHÓM 9",
    title: "Thảm Họa Đa Nạn Nhân MCI START Triage",
    desc: "Khởi tạo nhanh ca diễn tập TDMU gồm 4 nạn nhân Đỏ/Vàng/Xanh/Đen đồng bộ Web & App Hiệp sĩ.",
    targetRoute: "/mci",
    accent: "border-rose-500/40 bg-rose-950/20 text-rose-300",
  },
];

export function DefenseDemoModal({
  open,
  onClose,
}: {
  open: boolean;
  onClose: () => void;
}) {
  const queryClient = useQueryClient();
  const navigate = useNavigate();
  const [selectedIp, setSelectedIp] = useState<string>("");
  const [activeToken, setActiveToken] = useState<string>("");
  const [statusBanner, setStatusBanner] = useState<string>("");
  const [copiedKey, setCopiedKey] = useState<string | null>(null);

  const healthQuery = useQuery({
    queryKey: ["backend-health-urls"],
    queryFn: fetchHealthInfo,
    enabled: open,
    staleTime: 15_000,
  });

  const overviewQuery = useQuery({
    queryKey: ["admin-overview"],
    queryFn: fetchAdminOverview,
    enabled: open,
    staleTime: 5_000,
  });

  const lanIps = healthQuery.data?.lanIps ?? [];
  const resolvedHostIp =
    selectedIp ||
    lanIps[0] ||
    (typeof window !== "undefined" && window.location.hostname !== "localhost"
      ? window.location.hostname
      : "127.0.0.1");

  const resolvedShareToken = useMemo(() => {
    if (activeToken) return activeToken;
    const withToken = (overviewQuery.data?.data.incidents ?? []).find((inc) => inc.shareToken);
    return withToken?.shareToken || "";
  }, [activeToken, overviewQuery.data]);

  const mobileDeepLink = `safesolo://server?url=${encodeURIComponent(
    `http://${resolvedHostIp}:4000/api`,
  )}`;
  const webOriginPort =
    typeof window !== "undefined" && window.location.port ? `:${window.location.port}` : ":5173";
  const publicTrackUrl = resolvedShareToken
    ? `http://${resolvedHostIp}${webOriginPort}/track/${resolvedShareToken}`
    : "";

  const prepareMutation = useMutation({
    mutationFn: () => prepareDefenseStageApi(true),
    onSuccess: async (res) => {
      const token = res.data.showcaseIncident?.shareToken || "";
      if (token) setActiveToken(token);
      setStatusBanner(
        `Đã làm sạch sân khấu & tạo ca mẫu (A71: ${res.data.accounts.victim.phone}, A53: ${res.data.accounts.hero.phone})${
          token ? ` · Token: ${token}` : ""
        }`,
      );
      await queryClient.invalidateQueries();
    },
    onError: (err: Error) => {
      setStatusBanner(`Lỗi chuẩn bị sân khấu: ${err.message}`);
    },
  });

  const scenarioMutation = useMutation({
    mutationFn: (key: DefenseScenarioKey) => triggerDefenseScenarioApi(key),
    onSuccess: async (res) => {
      if (res.data.shareToken) setActiveToken(res.data.shareToken);
      setStatusBanner(`Đã kích hoạt: ${res.data.title}`);
      await queryClient.invalidateQueries();
    },
    onError: (err: Error) => {
      setStatusBanner(`Lỗi kích hoạt kịch bản: ${err.message}`);
    },
  });

  if (!open) return null;

  const copyText = (key: string, text: string) => {
    void navigator.clipboard?.writeText(text);
    setCopiedKey(key);
    setTimeout(() => setCopiedKey(null), 1600);
  };

  return (
    <div
      className="fixed inset-0 z-50 flex items-center justify-center bg-black/75 p-4 backdrop-blur-sm"
      data-testid="defense-demo-modal"
    >
      <div className="max-h-[92vh] w-full max-w-4xl overflow-y-auto rounded-2xl border border-slate-700 bg-slate-950 text-slate-100 shadow-2xl">
        {/* Header */}
        <div className="sticky top-0 z-10 flex items-center justify-between border-b border-slate-800 bg-slate-900/95 px-5 py-3.5 backdrop-blur">
          <div className="flex items-center gap-2.5">
            <div className="flex h-9 w-9 items-center justify-center rounded-xl bg-gradient-to-br from-rose-500 to-amber-500 text-white shadow">
              <Sparkles className="h-5 w-5" />
            </div>
            <div>
              <h2 className="text-sm font-extrabold tracking-wide text-white">
                BẢNG ĐIỀU KHIỂN TRÌNH DIỄN HỘI ĐỒNG KHÓA LUẬN (DEFENSE STAGE)
              </h2>
              <p className="text-[11px] text-slate-400">
                1-Click chuẩn bị sân khấu sạch · QR offline quét ngay trên điện thoại Hội đồng · Bơm kịch bản thực chiến
              </p>
            </div>
          </div>
          <button
            type="button"
            onClick={onClose}
            className="rounded-lg border border-slate-700 p-1.5 text-slate-400 hover:bg-slate-800 hover:text-white cursor-pointer"
          >
            <X className="h-4 w-4" />
          </button>
        </div>

        <div className="p-5 space-y-5">
          {/* Action Strip: Reset Stage + LAN Selector */}
          <div className="flex flex-col gap-3 rounded-xl border border-emerald-500/30 bg-emerald-950/20 p-3.5 sm:flex-row sm:items-center sm:justify-between">
            <div className="space-y-1">
              <div className="flex items-center gap-2 text-xs font-bold text-emerald-300">
                <RefreshCw className={`h-4 w-4 ${prepareMutation.isPending ? "animate-spin" : ""}`} />
                <span>CHUẨN BỊ SÂN KHẤU SẠCH TRƯỚC KHI BÁO CÁO</span>
              </div>
              <p className="text-[11px] text-slate-300">
                Đóng ca test cũ, khôi phục 3 tài khoản (0908889999 / 0913843958 / 0901112222), ghép đôi Watch 5 &amp; tạo sẵn ca SOS kèm link /track.
              </p>
            </div>

            <div className="flex flex-wrap items-center gap-2 shrink-0">
              {lanIps.length > 0 && (
                <label className="flex items-center gap-1.5 rounded-lg border border-slate-700 bg-slate-900 px-2.5 py-1.5 text-[11px]">
                  <Wifi className="h-3.5 w-3.5 text-sky-400" />
                  <select
                    value={resolvedHostIp}
                    onChange={(e) => setSelectedIp(e.target.value)}
                    className="bg-transparent font-mono text-xs text-sky-300 outline-none"
                  >
                    {lanIps.map((ip) => (
                      <option key={ip} value={ip} className="bg-slate-900 text-slate-100">
                        {ip}
                      </option>
                    ))}
                  </select>
                </label>
              )}
              <button
                type="button"
                data-testid="defense-prepare-btn"
                onClick={() => prepareMutation.mutate()}
                disabled={prepareMutation.isPending}
                className="inline-flex items-center gap-1.5 rounded-lg bg-emerald-600 px-3.5 py-2 text-xs font-bold text-white shadow hover:bg-emerald-500 disabled:opacity-60 cursor-pointer"
              >
                <RefreshCw className={`h-3.5 w-3.5 ${prepareMutation.isPending ? "animate-spin" : ""}`} />
                {prepareMutation.isPending ? "Đang chuẩn bị..." : "Reset & Chuẩn bị Sân khấu"}
              </button>
            </div>
          </div>

          {statusBanner && (
            <div
              data-testid="defense-status-banner"
              className="rounded-lg border border-sky-500/35 bg-sky-950/30 px-3.5 py-2 text-xs font-medium text-sky-200"
            >
              {statusBanner}
            </div>
          )}

          {/* Dual Offline QR Codes: Public Tracking /track/:token + Mobile Server Link */}
          <div className="grid gap-4 md:grid-cols-2">
            {/* QR 1: Public Tracking Portal for Committee */}
            <div className="rounded-xl border border-rose-500/30 bg-slate-900/70 p-4 space-y-3">
              <div className="flex items-center justify-between">
                <div className="flex items-center gap-2 text-xs font-bold text-rose-300">
                  <QrCode className="h-4 w-4 text-rose-400" />
                  <span>QR CÔNG KHAI CHO HỘI ĐỒNG (/track/:token)</span>
                </div>
                {publicTrackUrl && (
                  <a
                    href={`/track/${resolvedShareToken}`}
                    target="_blank"
                    rel="noreferrer"
                    className="inline-flex items-center gap-1 rounded bg-rose-500/20 px-2 py-0.5 text-[10px] font-bold text-rose-300 hover:bg-rose-500/30"
                  >
                    <ExternalLink className="h-3 w-3" />
                    Mở Tab
                  </a>
                )}
              </div>

              {publicTrackUrl ? (
                <div className="flex flex-col items-center gap-3 sm:flex-row sm:items-start">
                  <OfflineQrCode
                    value={publicTrackUrl}
                    size={140}
                    label={`/track/${resolvedShareToken}`}
                  />
                  <div className="min-w-0 flex-1 space-y-2 text-[11px]">
                    <p className="text-slate-300 leading-relaxed">
                      Mời Thầy/Cô giơ camera điện thoại quét trực tiếp (chung Wi-Fi LAN) để xem bản đồ nạn nhân miễn đăng nhập và bấm <strong>1-Tap Guardian ACK</strong>.
                    </p>
                    <div className="rounded border border-slate-800 bg-slate-950 p-2 font-mono text-[10px] text-sky-300 break-all">
                      {publicTrackUrl}
                    </div>
                    <button
                      type="button"
                      onClick={() => copyText("track", publicTrackUrl)}
                      className="inline-flex items-center gap-1 rounded bg-slate-800 px-2.5 py-1 text-[10px] font-bold text-slate-200 hover:bg-slate-700 cursor-pointer"
                    >
                      {copiedKey === "track" ? <Check className="h-3 w-3 text-emerald-400" /> : <Copy className="h-3 w-3" />}
                      {copiedKey === "track" ? "Đã chép URL" : "Chép Link Tracking"}
                    </button>
                  </div>
                </div>
              ) : (
                <div className="rounded-lg border border-dashed border-slate-700 p-4 text-center text-xs text-slate-400">
                  Chưa có ca SOS đang mở có <code className="text-rose-300">shareToken</code>. Hãy bấm{" "}
                  <strong>Reset &amp; Chuẩn bị Sân khấu</strong> phía trên để tạo ca mẫu tức thì.
                </div>
              )}
            </div>

            {/* QR 2: Mobile LAN Server Link */}
            <div className="rounded-xl border border-sky-500/30 bg-slate-900/70 p-4 space-y-3">
              <div className="flex items-center gap-2 text-xs font-bold text-sky-300">
                <Wifi className="h-4 w-4 text-sky-400" />
                <span>QR ĐỔI IP BACKEND CHO A71 / A53 / WATCH 5</span>
              </div>
              <div className="flex flex-col items-center gap-3 sm:flex-row sm:items-start">
                <OfflineQrCode
                  value={mobileDeepLink}
                  size={140}
                  label={`${resolvedHostIp}:4000`}
                />
                <div className="min-w-0 flex-1 space-y-2 text-[11px]">
                  <p className="text-slate-300 leading-relaxed">
                    Dùng khi đổi sang Wi-Fi hội trường hoặc phát Hotspot cá nhân. Trong app vào{" "}
                    <strong>Cài đặt &rarr; Máy chủ Backend</strong> để quét hoặc dán chuỗi:
                  </p>
                  <div className="rounded border border-slate-800 bg-slate-950 p-2 font-mono text-[10px] text-emerald-300 break-all">
                    {mobileDeepLink}
                  </div>
                  <button
                    type="button"
                    onClick={() => copyText("deep", mobileDeepLink)}
                    className="inline-flex items-center gap-1 rounded bg-slate-800 px-2.5 py-1 text-[10px] font-bold text-slate-200 hover:bg-slate-700 cursor-pointer"
                  >
                    {copiedKey === "deep" ? <Check className="h-3 w-3 text-emerald-400" /> : <Copy className="h-3 w-3" />}
                    {copiedKey === "deep" ? "Đã chép URI" : "Chép safesolo:// URI"}
                  </button>
                </div>
              </div>
            </div>
          </div>

          {/* 4 Live Scenario Triggers */}
          <div className="space-y-2.5">
            <div className="flex items-center justify-between">
              <h3 className="flex items-center gap-1.5 text-xs font-extrabold uppercase tracking-wider text-slate-300">
                <Play className="h-3.5 w-3.5 text-amber-400" />
                KỊCH BẢN KÍCH HOẠT TỨC THÌ TRƯỚC HỘI ĐỒNG (4 PHÂN CẢNH)
              </h3>
              <span className="text-[11px] text-slate-400">
                Tài khoản A71: <code className="text-slate-200">0908889999</code> · A53 Hero:{" "}
                <code className="text-slate-200">0913843958</code> · OTP:{" "}
                <code className="text-amber-300">888888</code>
              </span>
            </div>

            <div className="grid gap-3 sm:grid-cols-2">
              {SCENARIO_CARDS.map((card) => (
                <div
                  key={card.key}
                  className={`rounded-xl border p-3.5 flex flex-col justify-between gap-2.5 ${card.accent}`}
                >
                  <div className="space-y-1">
                    <div className="flex items-center justify-between gap-2">
                      <span className="rounded bg-black/30 px-1.5 py-0.5 font-mono text-[9px] font-bold">
                        {card.badge}
                      </span>
                      <button
                        type="button"
                        onClick={() => {
                          onClose();
                          void navigate({ to: card.targetRoute });
                        }}
                        className="text-[10px] font-semibold underline opacity-85 hover:opacity-100 cursor-pointer"
                      >
                        Mở trang {card.targetRoute}
                      </button>
                    </div>
                    <div className="text-xs font-extrabold text-white">{card.title}</div>
                    <p className="text-[11px] text-slate-300 leading-relaxed">{card.desc}</p>
                  </div>
                  <button
                    type="button"
                    data-testid={`defense-scenario-${card.key}`}
                    onClick={() => scenarioMutation.mutate(card.key)}
                    disabled={scenarioMutation.isPending}
                    className="inline-flex items-center justify-center gap-1.5 rounded-lg bg-slate-900/90 px-3 py-1.5 text-[11px] font-bold text-white border border-white/15 hover:bg-slate-800 disabled:opacity-60 cursor-pointer"
                  >
                    <Activity className="h-3.5 w-3.5" />
                    Kích hoạt kịch bản này
                  </button>
                </div>
              ))}
            </div>
          </div>

          {/* Quick Jump Tabs for Closing Demo */}
          <div className="flex flex-wrap items-center justify-between gap-2 rounded-xl border border-slate-800 bg-slate-900/60 p-3 text-xs">
            <div className="flex items-center gap-2 text-slate-300">
              <Layers className="h-4 w-4 text-sky-400" />
              <span>Điều hướng nhanh các màn hình chốt hạ Nhóm 7–9:</span>
            </div>
            <div className="flex flex-wrap gap-2">
              <button
                type="button"
                onClick={() => {
                  onClose();
                  void navigate({ to: "/vitals" });
                }}
                className="inline-flex items-center gap-1 rounded-md border border-slate-700 bg-slate-800 px-2.5 py-1 text-[11px] font-semibold hover:bg-slate-700 cursor-pointer"
              >
                <Activity className="h-3 w-3 text-emerald-400" />
                Watch 5 /vitals
              </button>
              <button
                type="button"
                onClick={() => {
                  onClose();
                  void navigate({ to: "/mci" });
                }}
                className="inline-flex items-center gap-1 rounded-md border border-slate-700 bg-slate-800 px-2.5 py-1 text-[11px] font-semibold hover:bg-slate-700 cursor-pointer"
              >
                <AlertOctagon className="h-3 w-3 text-rose-400" />
                MCI START /mci
              </button>
              <button
                type="button"
                onClick={() => {
                  onClose();
                  void navigate({ to: "/audit" });
                }}
                className="inline-flex items-center gap-1 rounded-md border border-slate-700 bg-slate-800 px-2.5 py-1 text-[11px] font-semibold hover:bg-slate-700 cursor-pointer"
              >
                <ShieldAlert className="h-3 w-3 text-amber-400" />
                Bàn giao ca SHA-256 /audit
              </button>
            </div>
          </div>
        </div>
      </div>
    </div>
  );
}
