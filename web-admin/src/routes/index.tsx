import { createFileRoute } from "@tanstack/react-router";
import { useEffect, useMemo, useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import {
  Activity,
  AlertTriangle,
  Ambulance,
  ArrowLeft,
  BellRing,
  Check,
  CheckCircle2,
  Clock,
  Compass,
  Copy,
  Download,
  Droplet,
  ExternalLink,
  FileText,
  HeartPulse,
  Keyboard,
  KeyRound,
  Lock,
  MapPin,
  Maximize2,
  Minimize2,
  Pause,
  PhoneCall,
  Play,
  QrCode,
  Radio,
  RefreshCw,
  Search,
  ShieldAlert,
  ShieldCheck,
  Sparkles,
  Stethoscope,
  Users,
  Volume2,
  VolumeX,
  X,
  Zap,
  Brain,
  ChevronRight,
  Shield,
  FileCheck,
} from "lucide-react";
import { Tag } from "@/components/Badge";
import { IncidentMap } from "@/components/IncidentMap";
import { Topbar } from "@/components/Topbar";
import { LiveVitalsTelemetry } from "@/components/LiveVitalsTelemetry";
import { DispatchCommsConsole } from "@/components/DispatchCommsConsole";
import { IncidentDossierModal } from "@/components/IncidentDossierModal";
import { IncidentPlaybackModal } from "@/components/IncidentPlaybackModal";
import { AiIncidentCopilotDrawer } from "@/components/AiIncidentCopilotDrawer";
import { News2ClinicalTriageModal } from "@/components/News2ClinicalTriageModal";
import { OfflineQrCode } from "@/components/OfflineQrCode";
import { OfficialDocumentA4Modal } from "@/components/OfficialDocumentA4Modal";
import { CaseClaimLockBanner } from "@/components/CaseClaimLockBanner";
import {
  fetchAdminOverview,
  fetchHealthInfo,
  openVaultBreakGlassApi,
  resolveIncident,
  resolvePublicWebOrigin,
  submitHitlAction,
  runClinicalSop,
  createOfficialDocumentApi,
  dispatchHeroesToIncidentApi,
  reassignHeroApi,
  escalateIncident115Api,
  fetchIncidentSbarBrief,
  type LiveSbarBriefData,
  type OfficialDocumentItem,
} from "@/lib/api";
import type { BreakGlassVaultResult, HitlActionPayload } from "@/lib/api";
import { exportWorkbook } from "@/lib/excel";
import { audioAlarm } from "@/lib/audioAlarm";
import { useAdminAuth } from "@/context/AdminAuthContext";

export const Route = createFileRoute("/")({
  head: () => ({
    meta: [
      { title: "Trung tâm điều phối TOC - SafeSolo" },
      { name: "description", content: "Bản đồ SOS và điều phối sự cố theo thời gian thực." },
    ],
  }),
  component: DispatchCenter,
});

function timeAgo(value: string) {
  const d = new Date(value);
  const s = Math.floor((Date.now() - d.getTime()) / 1000);
  if (s < 60) return `${s}s trước`;
  const m = Math.floor(s / 60);
  if (m < 60) return `${m}p trước`;
  return `${Math.floor(m / 60)}h trước`;
}

function formatIncidentType(type: "SOS" | "DURESS" | "MEDICAL") {
  if (type === "DURESS") return "Báo động im lặng";
  if (type === "MEDICAL") return "Cấp cứu Y tế";
  return "SOS Khẩn cấp";
}

function DispatchCenter() {
  const queryClient = useQueryClient();
  const { adminUser } = useAdminAuth();
  const operatorName = adminUser?.name || "Điều phối viên TOC";
  const [selectedId, setSelectedId] = useState<string | null>(null);
  const [isDrawerOpen, setIsDrawerOpen] = useState(false);
  const [activeTab, setActiveTab] = useState<"overview" | "clinical" | "heroes">("overview");
  const [filterType, setFilterType] = useState<"ALL" | "P1" | "MEDICAL">("ALL");
  const [searchQuery, setSearchQuery] = useState("");
  const [muted, setMuted] = useState(true);
  const [isFullscreen, setIsFullscreen] = useState(false);
  const [isAutoPilot, setIsAutoPilot] = useState(false);

  // Modals for deep-dive workflows
  const [showFalseAlarmModal, setShowFalseAlarmModal] = useState(false);
  const [falseAlarmReason, setFalseAlarmReason] = useState("Nạn nhân bấm nhầm");
  const [isIntentionalPrank, setIsIntentionalPrank] = useState(false);
  const [breakGlassReason, setBreakGlassReason] = useState("Mở cửa căn hộ tiếp cận nạn nhân P1 trong 4 Phút Vàng (Điều 23 BLHS)");
  const [breakGlassResult, setBreakGlassResult] = useState<BreakGlassVaultResult | null>(null);
  const [breakGlassError, setBreakGlassError] = useState<string | null>(null);
  const [showAmbulanceModal, setShowAmbulanceModal] = useState(false);
  const [supervisorCode, setSupervisorCode] = useState("SUP-0137");
  const [showDossierModal, setShowDossierModal] = useState(false);
  const [showPlaybackModal, setShowPlaybackModal] = useState(false);
  const [showAiCopilotDrawer, setShowAiCopilotDrawer] = useState(false);
  const [showNews2Modal, setShowNews2Modal] = useState(false);
  const [showDrawerShareQr, setShowDrawerShareQr] = useState(false);
  const [copiedTrackUrl, setCopiedTrackUrl] = useState(false);
  const [issuedDispatchDoc, setIssuedDispatchDoc] = useState<OfficialDocumentItem | null>(null);
  const [tocNotice, setTocNotice] = useState<{ type: "success" | "warning" | "error"; message: string } | null>(null);
  const [mobilePanelOpen, setMobilePanelOpen] = useState(false);
  const clearLastEvent = () => setTocNotice(null);

  const dispatchHeroMutation = useMutation({
    mutationFn: ({ incidentId, expandToRing2 }: { incidentId: string; expandToRing2?: boolean }) =>
      dispatchHeroesToIncidentApi(incidentId, { expandToRing2 }),
    onSuccess: (res, vars) => {
      setTocNotice({
        type: "success",
        message: vars.expandToRing2
          ? `Đã mở rộng Vòng 2 (5km) & phát lệnh tới ${res.data?.dispatchedCount ?? 0} Hiệp sĩ!`
          : `Đã phát lệnh điều phối tới ${res.data?.dispatchedCount ?? 0} Hiệp sĩ KYC gần nhất!`,
      });
      void queryClient.invalidateQueries({ queryKey: ["admin-overview"] });
    },
    onError: (err: Error) => setTocNotice({ type: "error", message: `Lỗi điều phối Hiệp sĩ: ${err.message}` }),
  });

  const reassignHeroMutation = useMutation({
    mutationFn: ({ incidentId, volunteerId, reason }: { incidentId: string; volunteerId: string; reason: string }) =>
      reassignHeroApi(incidentId, { volunteerId, reason }),
    onSuccess: () => {
      setTocNotice({
        type: "warning",
        message: "Đã thu hồi ca Hiệp sĩ & tái phát lệnh tới ứng viên kế tiếp trong hàng đợi ML-4.",
      });
      void queryClient.invalidateQueries({ queryKey: ["admin-overview"] });
    },
    onError: (err: Error) => setTocNotice({ type: "error", message: `Lỗi thu hồi ca: ${err.message}` }),
  });

  const escalate115Mutation = useMutation({
    mutationFn: ({ incidentId, reason }: { incidentId: string; reason?: string }) =>
      escalateIncident115Api(incidentId, { reason, supervisorCode: adminUser?.badgeNumber || supervisorCode }),
    onSuccess: (res) => {
      setTocNotice({
        type: "warning",
        message: `Đã chuyển tuyến Cấp cứu 115 (${res.data?.recommendedHospital?.name || "Bệnh viện gần nhất"})!`,
      });
      void queryClient.invalidateQueries({ queryKey: ["admin-overview"] });
    },
    onError: (err: Error) => setTocNotice({ type: "error", message: `Lỗi chuyển tuyến 115: ${err.message}` }),
  });

  const issueDispatchDocMutation = useMutation({
    mutationFn: ({ incidentId, docType }: { incidentId: string; docType: string }) =>
      createOfficialDocumentApi({
        docType,
        refEntityId: incidentId,
        operatorNotes: `Lập trực tiếp từ Bàn Tác chiến TOC bởi ${operatorName}.`,
        autoSign: true,
        dispatchToApp: true,
      }),
    onSuccess: (res) => {
      setIssuedDispatchDoc(res.data);
    },
  });

  const healthQuery = useQuery({
    queryKey: ["backend-health-urls"],
    queryFn: fetchHealthInfo,
    staleTime: 30_000,
  });

  const overviewQuery = useQuery({
    queryKey: ["admin-overview"],
    queryFn: fetchAdminOverview,
    refetchInterval: 10000,
  });

  const incidents = overviewQuery.data?.data.incidents ?? [];
  const stats = overviewQuery.data?.data.stats;

  const selected = useMemo(
    () => incidents.find((incident) => incident.id === selectedId) ?? null,
    [incidents, selectedId],
  );

  // Countdown timer for HITL Ring Expansion
  const initialSeconds = selected?.hitl?.countdownSeconds ?? 30;
  const [timeLeft, setTimeLeft] = useState<number>(initialSeconds);
  const [isPaused, setIsPaused] = useState<boolean>(selected?.hitl?.state === "PAUSED");
  const [showSbarModal, setShowSbarModal] = useState(false);
  const [sbarData, setSbarData] = useState<LiveSbarBriefData | null>(null);
  const [sbarLoading, setSbarLoading] = useState(false);
  const [sbarError, setSbarError] = useState<string | null>(null);
  const [copiedSbar, setCopiedSbar] = useState(false);

  const handleOpenSbarModal = async (incidentId: string) => {
    setShowSbarModal(true);
    setSbarLoading(true);
    setSbarError(null);
    setCopiedSbar(false);
    try {
      const res = await fetchIncidentSbarBrief(incidentId, "115");
      setSbarData(res.data);
    } catch (err: any) {
      setSbarError(err?.message || "Không thể tải bản tin SBAR 115.");
    } finally {
      setSbarLoading(false);
    }
  };

  useEffect(() => {
    setTimeLeft(initialSeconds);
    setIsPaused(selected?.hitl?.state === "PAUSED");
    setShowDrawerShareQr(false);
    setBreakGlassResult(null);
    setBreakGlassError(null);
    setIsIntentionalPrank(false);
  }, [selected?.id, initialSeconds, selected?.hitl?.state]);

  const breakGlassMutation = useMutation({
    mutationFn: ({ incidentId, reason }: { incidentId: string; reason: string }) =>
      openVaultBreakGlassApi(incidentId, reason),
    onSuccess: (res) => {
      setBreakGlassResult(res.data);
      setBreakGlassError(null);
    },
    onError: (err: Error) => {
      setBreakGlassResult(null);
      setBreakGlassError(err.message);
    },
  });

  const currentState = selected?.hitl?.state || "COUNTDOWN_ACTIVE";
  const isCountdownActive = currentState === "COUNTDOWN_ACTIVE" && !isPaused && timeLeft > 0;
  const isDispatched = currentState === "DISPATCHED" || currentState === "AMBULANCE_DISPATCHED";
  const isCancelled = currentState === "CANCELLED_FALSE_ALARM";

  const resolveMutation = useMutation({
    mutationFn: (incidentId: string) => resolveIncident(incidentId, "Đã xử lý từ trung tâm điều phối"),
    onSuccess: async () => {
      setIsDrawerOpen(false);
      setSelectedId(null);
      await queryClient.invalidateQueries({ queryKey: ["admin-overview"] });
    },
  });

  const hitlMutation = useMutation({
    mutationFn: ({ incidentId, payload }: { incidentId: string; payload: HitlActionPayload }) =>
      submitHitlAction(incidentId, payload),
    onSuccess: async () => {
      await queryClient.invalidateQueries({ queryKey: ["admin-overview"] });
      await queryClient.invalidateQueries({ queryKey: ["audit-logs"] });
    },
  });

  const clinicalSopMutation = useMutation({
    mutationFn: (incidentId: string) => runClinicalSop(incidentId),
    onSuccess: async () => {
      await queryClient.invalidateQueries({ queryKey: ["admin-overview"] });
      await queryClient.invalidateQueries({ queryKey: ["audit-logs"] });
    },
  });

  // Countdown tick
  useEffect(() => {
    if (!isCountdownActive || !selected) return;

    const timer = setInterval(() => {
      setTimeLeft((prev) => {
        if (prev <= 1) {
          clearInterval(timer);
          void hitlMutation.mutate({
            incidentId: selected.id,
            payload: {
              action: "AUTO_DISPATCH_TIMEOUT",
              supervisorName: "Hệ thống Fail-Safe SafeSolo",
              tier: 2,
            },
          });
          return 0;
        }
        return prev - 1;
      });
    }, 1000);

    return () => clearInterval(timer);
  }, [isCountdownActive, selected, hitlMutation]);

  // Audio Alarm Automation
  useEffect(() => {
    audioAlarm.setMuted(muted);
    const hasActiveP1 = incidents.some(
      (inc) =>
        inc.hitl?.priority === "P1_CRITICAL" &&
        inc.hitl?.state !== "DISPATCHED" &&
        inc.hitl?.state !== "CANCELLED_FALSE_ALARM" &&
        inc.status === "ACTIVE",
    );

    if (hasActiveP1 && !muted) {
      audioAlarm.playP1Siren();
    } else {
      audioAlarm.stop();
    }
  }, [incidents, muted]);

  // Keyboard Hotkeys
  useEffect(() => {
    const handleKeyDown = (e: KeyboardEvent) => {
      if (
        document.activeElement?.tagName === "INPUT" ||
        document.activeElement?.tagName === "TEXTAREA" ||
        document.activeElement?.tagName === "SELECT"
      ) {
        return;
      }

      if (e.code === "Space") {
        e.preventDefault();
        if (selected && selected.hitl?.state !== "DISPATCHED" && selected.hitl?.state !== "CANCELLED_FALSE_ALARM") {
          hitlMutation.mutate({
            incidentId: selected.id,
            payload: {
              action: "INSTANT_DISPATCH",
              supervisorName: operatorName,
              tier: 2,
            },
          });
        }
      } else if (e.key === "p" || e.key === "P") {
        e.preventDefault();
        if (selected) {
          const paused = selected.hitl?.state === "PAUSED";
          hitlMutation.mutate({
            incidentId: selected.id,
            payload: {
              action: paused ? "RESUME_COUNTDOWN" : "PAUSE_COUNTDOWN",
              supervisorName: operatorName,
              tier: 2,
            },
          });
        }
      } else if (e.code === "Escape") {
        e.preventDefault();
        setIsDrawerOpen(false);
        setMobilePanelOpen(false);
      } else if (e.key === "1" && incidents[0]) {
        setSelectedId(incidents[0].id);
        setIsDrawerOpen(true);
      } else if (e.key === "2" && incidents[1]) {
        setSelectedId(incidents[1].id);
        setIsDrawerOpen(true);
      } else if (e.key === "3" && incidents[2]) {
        setSelectedId(incidents[2].id);
        setIsDrawerOpen(true);
      } else if (e.key === "m" || e.key === "M") {
        setMuted((prev) => {
          const next = !prev;
          audioAlarm.setMuted(next);
          return next;
        });
      }
    };

    window.addEventListener("keydown", handleKeyDown);
    return () => window.removeEventListener("keydown", handleKeyDown);
  }, [selected, incidents, hitlMutation]);

  // Auto-Pilot execution
  useEffect(() => {
    if (!isAutoPilot || incidents.length === 0) return;

    incidents.forEach((inc) => {
      if (inc.hitl?.state === "COUNTDOWN_ACTIVE" && inc.status === "ACTIVE") {
        hitlMutation.mutate({
          incidentId: inc.id,
          payload: {
            action: "INSTANT_DISPATCH",
            supervisorName: "SafeSolo AI Auto-Pilot",
            tier: 2,
          },
        });
      }
    });
  }, [incidents, isAutoPilot, hitlMutation]);

  const toggleFullscreen = () => {
    if (!document.fullscreenElement) {
      document.documentElement.requestFullscreen().then(() => setIsFullscreen(true)).catch(() => { });
    } else {
      document.exitFullscreen().then(() => setIsFullscreen(false)).catch(() => { });
    }
  };

  const handleExport = () => {
    exportWorkbook("safesolo-admin-dispatch.xlsx", [
      {
        name: "Thống kê",
        rows: stats
          ? [
            {
              "Tổng người dùng": stats.totalUsers,
              "Người dùng theo dõi": stats.monitoredUsers,
              "Sự cố đang mở": stats.activeIncidents,
              "KYC chờ duyệt": stats.kycPending,
              "Hiệp sĩ đã xác minh": stats.heroesVerified,
              "Cảnh báo hôm nay": stats.alertsToday,
            },
          ]
          : [],
      },
      {
        name: "Sự cố",
        rows: incidents.map((incident) => ({
          ID: incident.id,
          Loại: formatIncidentType(incident.type),
          "Mức độ": incident.severity,
          "Trạng thái": incident.status,
          "Người gặp sự cố": incident.name,
          Tuổi: incident.age,
          "Nhóm máu": incident.blood,
          "Dị ứng": incident.allergies,
          "Địa chỉ": incident.address,
          "Quận huyện": incident.district,
          "Thành phố": incident.city,
          Kênh: incident.channel,
          "SĐT user": incident.phoneNumber,
          "Liên hệ khẩn cấp": incident.emergencyContactName,
          "SĐT liên hệ": incident.emergencyContactPhone,
          "Thời gian nhận": incident.receivedAt,
        })),
      },
    ]);
  };

  // Filtered incidents
  const filteredIncidents = useMemo(() => {
    return incidents.filter((inc) => {
      if (filterType === "P1" && inc.hitl?.priority !== "P1_CRITICAL") return false;
      if (filterType === "MEDICAL" && inc.type !== "MEDICAL") return false;
      if (searchQuery.trim()) {
        const q = searchQuery.toLowerCase();
        return (
          inc.name.toLowerCase().includes(q) ||
          inc.address.toLowerCase().includes(q) ||
          inc.id.toLowerCase().includes(q)
        );
      }
      return true;
    });
  }, [incidents, filterType, searchQuery]);

  const progressPercentage = Math.min(100, Math.max(0, (timeLeft / (selected?.hitl?.autoDispatchThreshold || 30)) * 100));

  return (
    <div className="flex h-screen flex-col bg-background text-foreground antialiased overflow-hidden">
      {/* 1. TOPBAR CHUẨN */}
      <Topbar title="Trung tâm Điều phối Khẩn cấp (TOC)" subtitle="Phòng trực ban cứu nạn 24/7 · Mạng lưới SafeSolo" />

      {/* 2. COMMAND STRIP GỌN GÀNG, TRỰC QUAN (HỖ TRỢ LIGHT & DARK MODE) */}
      <div className="flex flex-wrap items-center justify-between gap-2.5 border-b border-border bg-card/85 px-4 py-2 backdrop-blur-md">
        {/* Trái: Trạng thái kết nối tinh gọn */}
        <div className="flex items-center gap-2 text-xs">
          <div className="flex items-center gap-1.5 rounded-full bg-emerald-500/15 px-2.5 py-0.5 text-emerald-600 dark:text-emerald-400 border border-emerald-500/30 font-medium">
            <span className="h-2 w-2 rounded-full bg-emerald-500 dark:bg-emerald-400 animate-pulse" />
            <span>Trực ban TOC</span>
          </div>
          <span className="text-muted-foreground font-medium">Trưởng ca: {operatorName}</span>
          <span className="text-border">|</span>
          <span className="font-mono tabular-nums text-muted-foreground text-xs">Độ trễ: 12ms</span>
        </div>

        {/* Giữa: 4 Chỉ số KPI Tinh Giản (Micro Stat Pills) */}
        <div className="hidden lg:flex items-center gap-1.5 rounded-lg border border-border bg-muted/60 p-1 text-xs">
          <div className="flex items-center gap-1.5 px-2.5 py-0.5 rounded text-rose-600 dark:text-rose-300 font-semibold">
            <span className="h-1.5 w-1.5 rounded-full bg-rose-500" />
            <span>Sự cố mở:</span>
            <strong className="font-mono tabular-nums font-bold text-foreground">{stats?.activeIncidents ?? incidents.length}</strong>
          </div>
          <div className="h-3 w-px bg-border" />
          <div className="flex items-center gap-1.5 px-2.5 py-0.5 rounded text-emerald-700 dark:text-emerald-300 font-medium">
            <ShieldCheck className="h-3.5 w-3.5 text-emerald-600 dark:text-emerald-400" />
            <span>Hiệp sĩ:</span>
            <strong className="font-mono tabular-nums font-bold text-foreground">{stats?.heroesVerified ?? 12}</strong>
          </div>
          <div className="h-3 w-px bg-border" />
          <div className="flex items-center gap-1.5 px-2.5 py-0.5 rounded text-foreground/80 font-medium">
            <Users className="h-3.5 w-3.5 text-sky-600 dark:text-sky-400" />
            <span>Người dùng:</span>
            <strong className="font-mono tabular-nums font-bold text-foreground">{stats?.totalUsers ?? 1420}</strong>
          </div>
          <div className="h-3 w-px bg-border" />
          <div className="flex items-center gap-1.5 px-2.5 py-0.5 rounded text-amber-700 dark:text-amber-300 font-medium">
            <BellRing className="h-3.5 w-3.5 text-amber-600 dark:text-amber-400" />
            <span>Cảnh báo 24h:</span>
            <strong className="font-mono tabular-nums font-bold text-foreground">{stats?.alertsToday ?? 8}</strong>
          </div>
        </div>

        {/* Phải: Quick Action Controls */}
        <div className="flex items-center gap-2">
          {/* Mobile Incident Queue Toggle (< md) */}
          <button
            type="button"
            onClick={() => setMobilePanelOpen((v) => !v)}
            aria-expanded={mobilePanelOpen}
            className="md:hidden inline-flex items-center gap-1.5 rounded-lg border border-border bg-card px-2.5 py-1 text-xs font-semibold text-foreground hover:bg-accent transition"
          >
            <BellRing className="h-3.5 w-3.5 text-rose-500" />
            <span>Hàng đợi ({incidents.length})</span>
          </button>

          {/* Toggle Auto-Pilot AI */}
          <button
            type="button"
            onClick={() => setIsAutoPilot(!isAutoPilot)}
            className={`inline-flex items-center gap-1.5 rounded-lg border px-2.5 py-1 text-xs font-semibold transition ${isAutoPilot
              ? "border-emerald-500/40 bg-emerald-500/15 text-emerald-700 dark:text-emerald-300 shadow-sm"
              : "border-border bg-card hover:bg-accent text-foreground"
              }`}
          >
            <Sparkles className={`h-3.5 w-3.5 ${isAutoPilot ? "text-emerald-600 dark:text-emerald-400" : "text-amber-500"}`} />
            <span>Auto-Pilot AI: {isAutoPilot ? "BẬT" : "TẮT"}</span>
          </button>

          {/* Toggle Còi báo */}
          <button
            type="button"
            onClick={() => {
              const next = !muted;
              setMuted(next);
              audioAlarm.setMuted(next);
            }}
            className={`inline-flex items-center gap-1.5 rounded-lg border px-2.5 py-1 text-xs font-semibold transition ${muted
              ? "border-border bg-card hover:bg-accent text-muted-foreground"
              : "border-rose-500/40 bg-rose-500/15 text-rose-600 dark:text-rose-300 animate-pulse"
              }`}
          >
            {muted ? <VolumeX className="h-3.5 w-3.5" /> : <Volume2 className="h-3.5 w-3.5" />}
            <span>{muted ? "Còi: TẮT" : "Còi: BẬT"}</span>
          </button>

          {/* Xuất Excel */}
          <button
            type="button"
            onClick={handleExport}
            className="hidden sm:inline-flex items-center gap-1.5 rounded-lg border border-border bg-card px-2.5 py-1 text-xs font-semibold hover:bg-accent text-foreground transition"
          >
            <Download className="h-3.5 w-3.5" />
            <span>Xuất Excel</span>
          </button>

          {/* Toàn màn hình */}
          <button
            type="button"
            onClick={toggleFullscreen}
            aria-label="Toàn màn hình"
            className="inline-flex items-center justify-center rounded-lg border border-border bg-card p-1.5 text-muted-foreground hover:bg-accent hover:text-foreground transition"
            title="Toàn màn hình"
          >
            {isFullscreen ? <Minimize2 className="h-3.5 w-3.5" /> : <Maximize2 className="h-3.5 w-3.5" />}
          </button>
        </div>
      </div>

      {/* 2.5 NHÓM 31 — PRIORITY 0 GLOBAL HERO-IN-DANGER BANNER (HERO PANIC / OVERDUE 5M CHECK-IN) */}
      {(overviewQuery.data?.data?.heroPanicAlerts && overviewQuery.data.data.heroPanicAlerts.length > 0) && (
        <div
          data-testid="toc-hero-panic-p0-banner"
          className="border-b-2 border-rose-500 bg-rose-950/90 px-4 py-2.5 text-xs text-rose-100 flex flex-wrap items-center justify-between gap-3 animate-pulse"
        >
          <div className="flex items-center gap-2.5 min-w-0">
            <AlertTriangle className="h-5 w-5 text-rose-400 shrink-0" />
            <div className="min-w-0">
              <div className="font-black text-rose-200 uppercase tracking-wide">
                🆘 PRIORITY 0 · HIỆP SĨ CẦN HỖ TRỢ KHẨN CẤP ({overviewQuery.data.data.heroPanicAlerts.length} CẢNH BÁO)
              </div>
              <div className="text-[11px] text-rose-100/90 truncate">
                {overviewQuery.data.data.heroPanicAlerts
                  .map((a) => `${a.heroName} (${a.heroPhone || "--"}) — ${a.type === "HERO_PANIC" ? "HERO PANIC" : "QUÁ HẠN CHECK-IN 5P"}: ${a.reason}`)
                  .join(" | ")}
              </div>
            </div>
          </div>
          <div className="flex items-center gap-2 shrink-0">
            <button
              type="button"
              onClick={() => {
                const firstAlert = overviewQuery.data?.data?.heroPanicAlerts?.[0];
                if (firstAlert?.incidentId) {
                  setSelectedId(firstAlert.incidentId);
                  setIsDrawerOpen(true);
                }
              }}
              className="rounded-lg bg-rose-600 px-3 py-1.5 text-[11px] font-black text-white hover:bg-rose-500 cursor-pointer"
            >
              MỞ CA CỨU HIỆP SĨ NGAY
            </button>
          </div>
        </div>
      )}

      {/* 3. WORKSPACE SPLIT VIEW: BẢN ĐỒ LÀM TRỌNG TÂM + SIDE PANEL TINH GỌN */}
      <div className="flex-1 flex min-h-0 relative overflow-hidden">
        {/* CỘT TRÁI: BẢN ĐỒ RADAR KHÔNG GIAN (CHIẾM ĐA SỐ MÀN HÌNH) */}
        <div className="flex-1 relative h-full">
          <IncidentMap
            incidents={incidents}
            selectedId={selectedId}
            onSelect={(incidentId) => {
              setSelectedId(incidentId);
              setIsDrawerOpen(true);
            }}
          />

          {/* Floating Minimalist Hotkey Legend (Không choáng chỗ đáy màn hình) */}
          <div className="absolute bottom-3 left-3 z-20 hidden md:flex items-center gap-2 rounded-lg border border-border bg-card/90 px-3 py-1.5 text-xs text-muted-foreground backdrop-blur-md shadow-lg">
            <Keyboard className="h-3.5 w-3.5 text-sky-500 dark:text-sky-400" />
            <span>
              <kbd className="rounded bg-muted px-1 py-0.5 font-mono text-xs text-foreground">SPACE</kbd> Duyệt ·{" "}
              <kbd className="rounded bg-muted px-1 py-0.5 font-mono text-xs text-foreground">P</kbd> Tạm dừng ·{" "}
              <kbd className="rounded bg-muted px-1 py-0.5 font-mono text-xs text-foreground">ESC</kbd> Đóng ·{" "}
              <kbd className="rounded bg-muted px-1 py-0.5 font-mono text-xs text-foreground">M</kbd> Còi
            </span>
          </div>
        </div>

        {/* CỘT PHẢI: DRAWER TÁC CHIẾN / HÀNG ĐỢI SỰ CỐ (RESPONSIVE MOBILE OVERLAY + DESKTOP SPLIT) */}
        <aside
          aria-label="Hàng đợi và điều phối sự cố"
          className={`${mobilePanelOpen || (isDrawerOpen && selected) ? "fixed inset-x-0 bottom-0 top-14 flex" : "hidden"} md:static md:inset-auto md:flex flex-col border-l border-border bg-card/95 backdrop-blur-md transition-all duration-200 z-30 shadow-2xl ${isDrawerOpen && selected ? "w-full md:w-[440px] xl:w-[480px]" : "w-full md:w-[360px] xl:w-[390px]"
            }`}
        >
          {/* TRƯỜNG HỢP 1: KHI ĐANG MỞ CHI TIẾT CA SỰ CỐ (ACTIVE INCIDENT DRAWER) */}
          {isDrawerOpen && selected ? (
            <div className="flex flex-col h-full min-h-0">
              {/* Header Drawer */}
              <div className="flex items-center justify-between border-b border-border px-4 py-3 bg-card">
                <div className="flex items-center gap-2.5">
                  <button
                    type="button"
                    onClick={() => {
                      setIsDrawerOpen(false);
                      setMobilePanelOpen(false);
                    }}
                    aria-label="Quay lại danh sách"
                    className="rounded-md border border-border p-1 text-muted-foreground hover:bg-accent hover:text-foreground transition"
                    title="Quay lại danh sách"
                  >
                    <ArrowLeft className="h-4 w-4" />
                  </button>
                  <div>
                    <div className="flex items-center gap-2">
                      <span className="font-bold text-foreground text-sm truncate max-w-[190px]">
                        {selected.name}
                      </span>
                      <span
                        className={`rounded px-1.5 py-0.5 text-xs font-black uppercase tracking-wider ${selected.hitl?.priority === "P1_CRITICAL"
                          ? "bg-rose-500/20 text-rose-600 dark:text-rose-400 border border-rose-500/30"
                          : selected.type === "DURESS"
                            ? "bg-purple-500/20 text-purple-300 border border-purple-500/30"
                            : "bg-amber-500/20 text-amber-300 border border-amber-500/30"
                          }`}
                      >
                        {selected.hitl?.priority === "P1_CRITICAL" ? "P1 CẤP CỨU" : formatIncidentType(selected.type)}
                      </span>
                      {selected.victimPrankWatchlisted && (
                        <span
                          data-testid="drawer-prank-watchlist-badge"
                          className="rounded px-1.5 py-0.2 text-[9px] font-black uppercase bg-orange-500/20 text-orange-300 border border-orange-500/40"
                        >
                          WATCHLIST ({selected.victimFalseAlarmStrikes ?? 3} STRIKE)
                        </span>
                      )}
                    </div>
                    <p className="text-[11px] text-slate-400 truncate max-w-[240px]">
                      {selected.address}
                    </p>
                  </div>
                </div>

                <button
                  onClick={() => setIsDrawerOpen(false)}
                  className="rounded-md p-1.5 text-slate-400 hover:bg-slate-800 hover:text-slate-200"
                >
                  <X className="h-4 w-4" />
                </button>
              </div>

              {/* Sub-Tabs Điều Hướng Chuyên Sâu (3 Tab Gọn Gàng, Chống Rối Mắt) */}
              <div className="grid grid-cols-3 border-b border-slate-800 bg-slate-950/60 p-1 text-xs font-semibold text-center">
                <button
                  onClick={() => setActiveTab("overview")}
                  className={`flex items-center justify-center gap-1.5 py-1.5 rounded-md transition ${activeTab === "overview"
                    ? "bg-slate-800 text-white shadow-sm font-bold"
                    : "text-slate-400 hover:text-slate-200"
                    }`}
                >
                  <FileText className="h-3.5 w-3.5 text-sky-400" />
                  <span>Tổng quan</span>
                </button>
                <button
                  onClick={() => setActiveTab("clinical")}
                  className={`flex items-center justify-center gap-1.5 py-1.5 rounded-md transition ${activeTab === "clinical"
                    ? "bg-slate-800 text-white shadow-sm font-bold"
                    : "text-slate-400 hover:text-slate-200"
                    }`}
                >
                  <Stethoscope className="h-3.5 w-3.5 text-emerald-400" />
                  <span>Sơ cứu & 115</span>
                </button>
                <button
                  onClick={() => setActiveTab("heroes")}
                  className={`flex items-center justify-center gap-1.5 py-1.5 rounded-md transition ${activeTab === "heroes"
                    ? "bg-slate-800 text-white shadow-sm font-bold"
                    : "text-slate-400 hover:text-slate-200"
                    }`}
                >
                  <ShieldCheck className="h-3.5 w-3.5 text-amber-400" />
                  <span>Hiệp sĩ & Gọi</span>
                </button>
              </div>

              {/* TAB CONTENT (CUỘN RIÊNG, KHÔNG RỐI MẮT) */}
              <div className="flex-1 overflow-y-auto p-4 space-y-3.5">
                {/* TAB 1: TỔNG QUAN NẠN NHÂN & ĐIỀU PHỐI */}
                {activeTab === "overview" && (
                  <div className="space-y-3">
                    {/* Thông báo phản hồi lệnh TOC thời gian thực */}
                    {tocNotice && (
                      <div
                        className={`flex items-start justify-between gap-2 rounded-xl border p-2.5 text-[11px] font-medium ${tocNotice.type === "error"
                          ? "border-rose-500/40 bg-rose-950/40 text-rose-200"
                          : tocNotice.type === "warning"
                            ? "border-amber-500/40 bg-amber-950/40 text-amber-200"
                            : "border-emerald-500/40 bg-emerald-950/40 text-emerald-200"
                          }`}
                      >
                        <span>{tocNotice.message}</span>
                        <button
                          type="button"
                          onClick={() => {
                            setTocNotice(null);
                            clearLastEvent();
                          }}
                          className="shrink-0 text-slate-400 hover:text-white"
                        >
                          <X className="h-3.5 w-3.5" />
                        </button>
                      </div>
                    )}

                    {/* CẢNH BÁO ĐỎ P0_SILENT DURESS — TUYỆT ĐỐI KHÔNG GỌI LẠI CHO NẠN NHÂN */}
                    {(selected.duressEscalated || selected.severityLevel === "P0_SILENT" || selected.type === "DURESS") && (
                      <div
                        data-testid="toc-duress-silent-banner"
                        className="rounded-xl border-2 border-rose-500 bg-rose-950/70 p-3 space-y-1.5 shadow-lg shadow-rose-950/50"
                      >
                        <div className="flex items-center gap-2 text-xs font-black text-rose-200 uppercase tracking-wide">
                          <ShieldAlert className="h-4 w-4 text-rose-400 animate-pulse shrink-0" />
                          <span>P0_SILENT · BÁO ĐỘNG CƯỠNG BỨC IM LẶNG</span>
                        </div>
                        <p className="text-[11px] text-rose-100 leading-relaxed">
                          <strong>TUYỆT ĐỐI KHÔNG GỌI ĐIỆN THOẠI / NHẮN TIN CÔNG KHAI CHO NẠN NHÂN!</strong> Nạn nhân có thể đang bị khống chế. Hệ thống đã ẩn Hiệp sĩ dân sự — chỉ điều động lực lượng chuyên trách (113) &amp; theo dõi âm thầm.
                        </p>
                      </div>
                    )}

                    {/* CẢNH BÁO ĐỎ HIỆN TRƯỜNG NGUY HIỂM 3S (SCENE_HAZARD_HOLD) */}
                    {(selected.rescueStatus === "SCENE_HAZARD_HOLD" ||
                      selected.sceneSafety?.isSafeToEnter === false ||
                      selected.sceneSafety?.isSafe === false) && (
                        <div
                          data-testid="toc-scene-hazard-banner"
                          className="rounded-xl border-2 border-orange-500 bg-orange-950/70 p-3 space-y-1.5"
                        >
                          <div className="flex items-center justify-between gap-2 text-xs font-black text-orange-200 uppercase">
                            <span className="flex items-center gap-1.5">
                              <AlertTriangle className="h-4 w-4 text-orange-400 animate-pulse shrink-0" />
                              <span>GIỮ KHOẢNG CÁCH AN TOÀN 3S (SCENE_HAZARD_HOLD)</span>
                            </span>
                            <span className="rounded bg-orange-500/20 px-1.5 py-0.5 text-[9px] font-mono">
                              {selected.sceneSafety?.hazardFlags?.join(", ") || selected.sceneSafety?.hazardType || "HAZARD"}
                            </span>
                          </div>
                          <p className="text-[11px] text-orange-100 leading-relaxed">
                            Hiệp sĩ báo hiện trường có nguy cơ mất an toàn ({selected.sceneSafety?.safetyNotes || selected.sceneSafety?.notes || "Cháy nổ / Điện giật / Bạo lực"}). Yêu cầu điều động ngay 113 / 114 / 115 chuyên trách!
                          </p>
                        </div>
                      )}

                    {/* CẢNH BÁO CA ĐÃ CHUYỂN 115 + PRE-ARRIVAL BỆNH VIỆN */}
                    {(selected.rescueStatus === "ESCALATED_115" ||
                      selected.hospitalPreArrival?.targetHospitalName ||
                      selected.hospitalPreArrival?.hospitalName) && (
                        <div className="rounded-xl border border-amber-500/40 bg-amber-950/30 p-2.5 text-[11px] text-amber-200 flex items-center justify-between gap-2">
                          <div className="flex items-center gap-2">
                            <Ambulance className="h-4 w-4 text-amber-400 shrink-0" />
                            <div>
                              <div className="font-bold">ĐÃ LEO THANG 115 &amp; PRE-ARRIVAL BỆNH VIỆN</div>
                              <div className="text-[10px] text-amber-300/90">
                                {selected.hospitalPreArrival?.targetHospitalName ||
                                  selected.hospitalPreArrival?.hospitalName ||
                                  selected.nearestHospital?.name ||
                                  "Trung tâm Cấp cứu 115"}
                                {selected.hospitalPreArrival?.etaMinutes ? ` · ETA ${selected.hospitalPreArrival.etaMinutes}p` : ""}
                              </div>
                            </div>
                          </div>
                          <span className="rounded bg-amber-500/20 px-1.5 py-0.5 font-mono text-[9px] font-bold">
                            {selected.rescueStatus || "ESCALATED_115"}
                          </span>
                        </div>
                      )}

                    {/* Bảng điều khiển Thực chiến TOC (Điều động Hiệp sĩ / Mở Vòng 2 / Chuyển 115) */}
                    <div className="rounded-xl border border-sky-500/30 bg-slate-950/85 p-3 space-y-2">
                      <div className="flex items-center justify-between text-[11px] font-bold text-sky-300">
                        <span className="flex items-center gap-1.5">
                          <Radio className="h-3.5 w-3.5 text-sky-400" />
                          ĐIỀU PHỐI THỰC CHIẾN TOC (MONGODB + FCM WAKE)
                        </span>
                        <span className="font-mono text-[9px] text-slate-400">
                          {selected.rescueStatus || selected.status}
                        </span>
                      </div>
                      <div className="grid grid-cols-3 gap-1.5 text-[10.5px] font-bold">
                        <button
                          type="button"
                          disabled={dispatchHeroMutation.isPending || selected.duressEscalated}
                          onClick={() => dispatchHeroMutation.mutate({ incidentId: selected.id })}
                          className="rounded-lg border border-emerald-500/40 bg-emerald-500/15 px-2 py-1.5 text-emerald-300 hover:bg-emerald-500/25 disabled:opacity-40 cursor-pointer"
                          title={selected.duressEscalated ? "P0_SILENT: Không phái Hiệp sĩ dân sự" : "Phát lệnh đánh thức Hiệp sĩ KYC gần nhất"}
                        >
                          Điều Hiệp sĩ
                        </button>
                        <button
                          type="button"
                          disabled={dispatchHeroMutation.isPending || selected.duressEscalated}
                          onClick={() => dispatchHeroMutation.mutate({ incidentId: selected.id, expandToRing2: true })}
                          className="rounded-lg border border-sky-500/40 bg-sky-500/15 px-2 py-1.5 text-sky-300 hover:bg-sky-500/25 disabled:opacity-40 cursor-pointer"
                        >
                          Mở Vòng 2 (5km)
                        </button>
                        <button
                          type="button"
                          disabled={escalate115Mutation.isPending}
                          onClick={() => setShowAmbulanceModal(true)}
                          className="rounded-lg border border-amber-500/40 bg-amber-500/15 px-2 py-1.5 text-amber-300 hover:bg-amber-500/25 disabled:opacity-40 cursor-pointer"
                        >
                          Leo thang 115
                        </button>
                      </div>
                    </div>

                    {/* Khóa chống đè thời gian thực giữa các Điều phối viên (Nhóm 39) */}
                    <CaseClaimLockBanner entityType="INCIDENT" entityId={selected.id} />

                    {/* Trạng thái Xác thực An toàn 2 chiều (4-digit Handshake) & Đội hình Hiệp sĩ thực tế */}
                    {(selected.handshake || (selected.teamResponders && selected.teamResponders.length > 0)) && (
                      <div className="rounded-xl border border-emerald-500/25 bg-emerald-950/15 p-3 space-y-2 text-xs">
                        <div className="flex items-center justify-between gap-2">
                          <span className="flex items-center gap-1.5 font-bold text-emerald-300">
                            <KeyRound className="h-3.5 w-3.5 text-emerald-400" />
                            ĐỘI HÌNH HIỆP SĨ &amp; MÃ AN TOÀN 2 CHIỀU
                          </span>
                          <span
                            className={`rounded px-1.5 py-0.5 font-mono text-[9px] font-bold border ${selected.handshake?.verified
                              ? "bg-emerald-500/20 border-emerald-500/40 text-emerald-300"
                              : selected.handshake?.breakGlassUnlocked
                                ? "bg-amber-500/20 border-amber-500/40 text-amber-300"
                                : "bg-slate-800 border-slate-700 text-slate-300"
                              }`}
                          >
                            {selected.handshake?.verified
                              ? "✓ ĐÃ KHỚP MÃ 4 SỐ"
                              : selected.handshake?.breakGlassUnlocked
                                ? "🔓 BREAK-GLASS UNLOCKED"
                                : "CHỜ KHỚP MÃ 4 SỐ"}
                          </span>
                        </div>

                        {selected.teamResponders && selected.teamResponders.length > 0 ? (
                          <div className="space-y-1.5">
                            {selected.teamResponders.map((resp) => {
                              const respId = resp.volunteerId || resp.id || resp.name;
                              return (
                                <div
                                  key={respId}
                                  className="flex items-center justify-between gap-2 rounded-lg border border-slate-800 bg-slate-900/80 p-2 text-[11px]"
                                >
                                  <div className="min-w-0">
                                    <div className="font-bold text-slate-100 flex items-center gap-1.5 truncate">
                                      <span>{resp.name}</span>
                                      <span className="rounded bg-sky-500/20 px-1.5 py-0.5 text-[9px] font-mono text-sky-300">
                                        {resp.responderRole === "PRIMARY_RESPONDER"
                                          ? "CHÍNH (SLOT 1)"
                                          : resp.responderRole === "SUPPORT_AED_GUIDE"
                                            ? "HỖ TRỢ / AED (SLOT 2)"
                                            : "CHI VIỆN"}
                                      </span>
                                      {resp.heroPanicActive && (
                                        <span className="rounded bg-rose-600 px-1.5 py-0.5 text-[9px] font-black text-white">
                                          🆘 PANIC
                                        </span>
                                      )}
                                    </div>
                                    <div className="text-[10px] text-slate-400 font-mono">
                                      {resp.status} · {resp.etaMinutes != null ? `ETA ${resp.etaMinutes}p` : "Đang cập nhật GPS"}
                                    </div>
                                  </div>
                                  <button
                                    type="button"
                                    disabled={reassignHeroMutation.isPending}
                                    onClick={() =>
                                      reassignHeroMutation.mutate({
                                        incidentId: selected.id,
                                        volunteerId: respId,
                                        reason: "TOC chủ động thu hồi & tái điều phối Hiệp sĩ dự phòng",
                                      })
                                    }
                                    className="shrink-0 inline-flex items-center gap-1 rounded border border-rose-500/40 bg-rose-500/15 px-2 py-1 text-[10px] font-bold text-rose-300 hover:bg-rose-500/25 cursor-pointer"
                                    title="Thu hồi ca của Hiệp sĩ này và phát lệnh sang Hiệp sĩ khác"
                                  >
                                    <RefreshCw className="h-3 w-3" />
                                    Thu hồi
                                  </button>
                                </div>
                              );
                            })}
                          </div>
                        ) : (
                          <div className="text-[11px] text-slate-400">
                            Chưa có Hiệp sĩ nào xác nhận nhận ca. Nhấn &ldquo;Điều Hiệp sĩ&rdquo; hoặc &ldquo;Mở Vòng 2&rdquo; để phát lệnh.
                          </div>
                        )}
                      </div>
                    )}

                    {/* Thẻ đếm ngược điều phối mở rộng vòng 1 -> 2 -> 3 */}
                    <div className="rounded-xl border border-slate-800 bg-slate-950/80 p-3 space-y-2">
                      <div className="flex items-center justify-between text-xs">
                        <div className="flex items-center gap-1.5 font-semibold text-slate-300">
                          <Clock className={`h-4 w-4 ${isCountdownActive ? "text-emerald-400 animate-spin" : "text-slate-500"}`} />
                          <span>
                            {isCancelled
                              ? "Đã hủy ca (Báo động giả)"
                              : isDispatched
                                ? "✅ Đã điều phối tiếp cận"
                                : isPaused
                                  ? "Đang tạm dừng đếm ngược"
                                  : `Tự động mở Vòng 2 sau: ${timeLeft}s`}
                          </span>
                        </div>
                        {!isDispatched && !isCancelled && (
                          <button
                            onClick={() => {
                              const action = isPaused ? "RESUME_COUNTDOWN" : "PAUSE_COUNTDOWN";
                              setIsPaused(!isPaused);
                              hitlMutation.mutate({ incidentId: selected.id, payload: { action } });
                            }}
                            className="inline-flex items-center gap-1 rounded bg-slate-800 px-2 py-0.5 text-[10px] font-bold text-slate-300 hover:bg-slate-700"
                          >
                            {isPaused ? <Play className="h-3 w-3" /> : <Pause className="h-3 w-3" />}
                            {isPaused ? "Tiếp tục" : "Tạm dừng"}
                          </button>
                        )}
                      </div>

                      {!isCancelled && (
                        <div className="h-1.5 w-full overflow-hidden rounded-full bg-slate-800">
                          <div
                            className="h-full bg-gradient-to-r from-sky-500 to-emerald-500 transition-all duration-1000"
                            style={{ width: `${progressPercentage}%` }}
                          />
                        </div>
                      )}
                    </div>

                    {/* Thẻ Hồ sơ Nạn nhân I.C.E */}
                    <div className="rounded-xl border border-slate-800 bg-slate-950/60 p-3.5 space-y-2.5">
                      <div className="flex items-center justify-between text-xs font-bold text-slate-300 border-b border-slate-800/80 pb-1.5">
                        <span className="flex items-center gap-1.5">
                          <Users className="h-3.5 w-3.5 text-sky-400" />
                          HỒ SƠ Y TẾ KHẨN CẤP I.C.E
                        </span>
                        <span className="font-mono text-slate-400 text-[10px]">ID: {selected.id}</span>
                      </div>
                      <div className="grid grid-cols-3 gap-2 text-center text-xs">
                        <div className="rounded-lg border border-slate-800/80 bg-slate-900/60 p-2">
                          <div className="text-[10px] text-slate-400">Nhóm máu</div>
                          <div className="font-bold text-rose-400 text-sm mt-0.5">{selected.blood || "Chưa rõ"}</div>
                        </div>
                        <div className="rounded-lg border border-slate-800/80 bg-slate-900/60 p-2">
                          <div className="text-[10px] text-slate-400">Dị ứng</div>
                          <div className="font-semibold text-amber-300 text-xs mt-0.5 truncate">{selected.allergies || "Không"}</div>
                        </div>
                        <div className="rounded-lg border border-slate-800/80 bg-slate-900/60 p-2">
                          <div className="text-[10px] text-slate-400">Tuổi</div>
                          <div className="font-bold text-slate-200 text-sm mt-0.5">{selected.age ? `${selected.age}t` : "--"}</div>
                        </div>
                      </div>
                      <div className="text-[11px] text-slate-300 flex items-center justify-between pt-1">
                        <span>Người bảo trợ: <strong>{selected.emergencyContactName || "Gia đình"}</strong></span>
                        <a
                          href={`tel:${selected.emergencyContactPhone}`}
                          className="font-mono text-sky-400 hover:underline flex items-center gap-1"
                        >
                          <PhoneCall className="h-3 w-3" />
                          {selected.emergencyContactPhone || "Chưa cập nhật"}
                        </a>
                      </div>
                    </div>

                    {/* Thẻ Vi Địa Chỉ & Lệnh Can Thiệp Điều 23 BLHS */}
                    <div className="rounded-xl border border-sky-500/20 bg-sky-950/15 p-3 space-y-2 text-xs">
                      <div className="flex items-center justify-between font-bold text-sky-300">
                        <span className="flex items-center gap-1.5">
                          <MapPin className="h-3.5 w-3.5 text-sky-400" />
                          ĐỊA CHỈ HIỆN TRƯỜNG & LỆNH CAN THIỆP
                        </span>
                        <span className="rounded bg-sky-500/20 px-1.5 py-0.5 text-[9px] font-mono font-bold text-sky-300">
                          ĐIỀU 23 BLHS
                        </span>
                      </div>
                      <p className="text-[11px] text-slate-300">
                        {selected.microAddress ? (
                          <>Chi tiết: <strong>{selected.microAddress}</strong></>
                        ) : (
                          <>Vị trí GPS: <strong>{selected.address}</strong></>
                        )}
                      </p>
                      <p className="text-[10px] text-slate-400 leading-relaxed">
                        Căn cứ Điều 23 BLHS 2015 & Điều 87 Luật KCB 2023: Cấp quyền Hiệp sĩ tiếp cận khẩn cấp để tiến hành hồi sức tim phổi CPR trong 4 phút vàng.
                      </p>
                    </div>

                    {/* Thẻ AI Triage Recommendation + Công cụ Tác chiến nhanh */}
                    <div className="rounded-xl border border-slate-800 bg-slate-950/60 p-3 space-y-2 text-xs">
                      <div className="flex items-center gap-1.5 font-bold text-amber-300">
                        <Sparkles className="h-3.5 w-3.5 text-amber-400" />
                        <span>Đề xuất phân loại AI Triage</span>
                      </div>
                      <p className="text-[11px] text-slate-300 leading-relaxed">
                        {selected.hitl?.aiSummary || "Nghi ngờ ngừng tim / đột quỵ ngoại viện kèm bất động kéo dài. Cần hiệp sĩ có chứng chỉ CPR/AED tiếp cận ngay."}
                      </p>
                      <div className="text-[10px] text-emerald-400 font-semibold">
                        Khuyến nghị: {selected.hitl?.recommendedAction || "Phái cử 2 Hiệp sĩ Vòng 1 và thông báo sẵn sàng cho kíp xe 115 lân cận."}
                      </div>
                      <div className="grid grid-cols-3 gap-2 pt-1">
                        <button
                          type="button"
                          onClick={() => setShowNews2Modal(true)}
                          className="rounded-lg border border-rose-500/30 bg-rose-500/10 px-2 py-1.5 text-xs font-semibold text-rose-300 hover:bg-rose-500/20 flex items-center justify-center gap-1 cursor-pointer"
                        >
                          <Stethoscope className="h-3.5 w-3.5 shrink-0" />
                          <span>NEWS2</span>
                        </button>
                        <button
                          type="button"
                          onClick={() => setShowAiCopilotDrawer(true)}
                          className="rounded-lg border border-sky-500/30 bg-sky-500/10 px-2 py-1.5 text-xs font-semibold text-sky-300 hover:bg-sky-500/20 flex items-center justify-center gap-1 cursor-pointer"
                        >
                          <Brain className="h-3.5 w-3.5 shrink-0" />
                          <span>Copilot</span>
                        </button>
                        <button
                          type="button"
                          data-testid="drawer-open-sbar-btn"
                          onClick={() => void handleOpenSbarModal(String(selected.id))}
                          className="rounded-lg border border-amber-500/35 bg-amber-500/15 px-2 py-1.5 text-xs font-semibold text-amber-200 hover:bg-amber-500/25 flex items-center justify-center gap-1 cursor-pointer"
                        >
                          <FileText className="h-3.5 w-3.5 shrink-0" />
                          <span>SBAR 115</span>
                        </button>
                      </div>
                    </div>

                    {/* Thẻ Cổng Theo Dõi Công Khai & Guardian 1-Tap ACK (/track/:token) */}
                    {selected.shareToken && (() => {
                      const lanTrackUrl = `${resolvePublicWebOrigin(healthQuery.data?.lanIps)}/track/${selected.shareToken}`;
                      const ack = selected.guardianAckStatus || "PENDING";
                      const ackBadge =
                        ack === "ACK_EN_ROUTE"
                          ? "bg-emerald-500/20 text-emerald-300 border-emerald-500/35"
                          : ack === "ACK_CALLING"
                            ? "bg-cyan-500/20 text-cyan-200 border-cyan-500/40"
                            : ack === "ACK_NEED_115"
                              ? "bg-rose-500/20 text-rose-300 border-rose-500/35"
                              : ack === "ACK_SAFE"
                                ? "bg-sky-500/20 text-sky-300 border-sky-500/35"
                                : "bg-amber-500/20 text-amber-300 border-amber-500/35";
                      const ackDisplay =
                        ack === "ACK_CALLING"
                          ? "ĐANG GỌI"
                          : ack === "ACK_EN_ROUTE"
                            ? "ĐANG TỚI"
                            : ack === "ACK_NEED_115"
                              ? "ĐÃ BÁO 115"
                              : ack === "ACK_SAFE"
                                ? "ĐÃ XÁC NHẬN"
                                : `CHỜ ACK · B${selected.guardianEscalationStep ?? 1}/3`;
                      const omnichannel = Array.isArray(selected.omnichannelReport)
                        ? selected.omnichannelReport.filter((c) => {
                            const n = String(c?.name || "").toLowerCase();
                            return !n.includes("zalo") && !n.includes("voice auto");
                          })
                        : [];

                      return (
                        <div
                          data-testid="drawer-public-track-card"
                          className="rounded-xl border border-rose-500/25 bg-rose-950/15 p-3 space-y-2 text-xs"
                        >
                          <div className="flex items-center justify-between gap-2">
                            <span className="flex items-center gap-1.5 font-bold text-rose-300">
                              <QrCode className="h-3.5 w-3.5 text-rose-400" />
                              CỔNG CÔNG KHAI &amp; NGƯỜI THÂN
                            </span>
                            <span className={`rounded border px-2 py-0.5 font-mono text-xs font-bold ${ackBadge}`}>
                              {ackDisplay}
                            </span>
                          </div>
                          {omnichannel.length > 0 && (
                            <div className="flex flex-wrap gap-1.5 pt-0.5">
                              {omnichannel.map((ch, idx) => {
                                const st = String(ch.status || "").toUpperCase();
                                const ok = st === "DELIVERED" || st === "SENT" || st === "QUEUED";
                                return (
                                  <span
                                    key={`${ch.name}-${idx}`}
                                    className={`inline-flex items-center gap-1 rounded-full border px-2 py-0.5 text-xs font-semibold ${
                                      ok
                                        ? "border-emerald-500/40 bg-emerald-500/15 text-emerald-200"
                                        : "border-amber-500/35 bg-amber-500/10 text-amber-200"
                                    }`}
                                  >
                                    {ok ? <CheckCircle2 className="h-3 w-3" /> : <Clock className="h-3 w-3" />}
                                    {ch.name.replace("Guardian ", "").replace(" (Tắt App)", "")}
                                  </span>
                                );
                              })}
                            </div>
                          )}
                          <div className="font-mono text-[10px] text-slate-300 truncate">
                            /track/{selected.shareToken}
                          </div>
                          <div className="grid grid-cols-3 gap-1.5">
                            <a
                              href={`/track/${selected.shareToken}`}
                              target="_blank"
                              rel="noreferrer"
                              className="inline-flex items-center justify-center gap-1 rounded-md border border-rose-500/35 bg-rose-500/15 py-1.5 text-[10px] font-bold text-rose-200 hover:bg-rose-500/25"
                            >
                              <ExternalLink className="h-3 w-3" />
                              Mở /track
                            </a>
                            <button
                              type="button"
                              onClick={() => {
                                void navigator.clipboard?.writeText(lanTrackUrl);
                                setCopiedTrackUrl(true);
                                setTimeout(() => setCopiedTrackUrl(false), 1600);
                              }}
                              className="inline-flex items-center justify-center gap-1 rounded-md border border-slate-700 bg-slate-800/80 py-1.5 text-[10px] font-bold text-slate-200 hover:bg-slate-700 cursor-pointer"
                            >
                              {copiedTrackUrl ? <Check className="h-3 w-3 text-emerald-400" /> : <Copy className="h-3 w-3" />}
                              {copiedTrackUrl ? "Đã chép" : "Chép LAN"}
                            </button>
                            <button
                              type="button"
                              data-testid="drawer-toggle-qr-btn"
                              onClick={() => setShowDrawerShareQr((prev) => !prev)}
                              className="inline-flex items-center justify-center gap-1 rounded-md border border-sky-500/35 bg-sky-500/15 py-1.5 text-[10px] font-bold text-sky-200 hover:bg-sky-500/25 cursor-pointer"
                            >
                              <QrCode className="h-3 w-3" />
                              {showDrawerShareQr ? "Ẩn QR" : "QR Quét"}
                            </button>
                          </div>
                          {showDrawerShareQr && (
                            <div className="flex flex-col items-center gap-1.5 pt-2 border-t border-slate-800">
                              <OfflineQrCode value={lanTrackUrl} size={136} label="Quét mở /track/:token" />
                              <span className="font-mono text-[9.5px] text-sky-300 break-all text-center">
                                {lanTrackUrl}
                              </span>
                            </div>
                          )}
                        </div>
                      );
                    })()}

                    {/* Nhóm 10: Két Tiếp Cận Căn Hộ & Thú Cưng Break-Glass (Zero-Trust) */}
                    <div
                      data-testid="drawer-break-glass-card"
                      className="rounded-xl border border-amber-500/30 bg-amber-950/15 p-3 space-y-2 text-xs"
                    >
                      <div className="flex items-center justify-between gap-2">
                        <span className="flex items-center gap-1.5 font-bold text-amber-300">
                          <Lock className="h-3.5 w-3.5 text-amber-400" />
                          KÉT BREAK-GLASS (MỞ CỬA &amp; THÚ CƯNG)
                        </span>
                        <span className="rounded bg-amber-500/20 px-1.5 py-0.5 font-mono text-[9px] font-bold text-amber-200">
                          AES-256 · TỰ KHÓA 2H
                        </span>
                      </div>
                      {!breakGlassResult ? (
                        <div className="space-y-2">
                          <input
                            type="text"
                            value={breakGlassReason}
                            onChange={(e) => setBreakGlassReason(e.target.value)}
                            placeholder="Nhập lý do tác chiến (ghi Audit Log)..."
                            className="w-full rounded-lg border border-slate-700 bg-slate-950 px-2.5 py-1.5 text-[11px] text-slate-100 outline-none focus:border-amber-500"
                          />
                          <button
                            type="button"
                            data-testid="drawer-break-glass-btn"
                            disabled={breakGlassMutation.isPending}
                            onClick={() =>
                              breakGlassMutation.mutate({
                                incidentId: selected.id,
                                reason: breakGlassReason,
                              })
                            }
                            className="w-full inline-flex items-center justify-center gap-1.5 rounded-lg bg-amber-600/90 hover:bg-amber-500 py-1.5 text-[11px] font-extrabold text-slate-950 disabled:opacity-60 cursor-pointer"
                          >
                            <Lock className="h-3.5 w-3.5" />
                            {breakGlassMutation.isPending
                              ? "Đang giải mã AES-256..."
                              : "Mở Két Break-Glass (Ghi Vết Điều 23 BLHS)"}
                          </button>
                          {breakGlassError && (
                            <p className="text-[10px] text-rose-300">{breakGlassError}</p>
                          )}
                        </div>
                      ) : (
                        <div
                          data-testid="drawer-break-glass-unlocked"
                          className="rounded-lg border border-emerald-500/35 bg-slate-950/85 p-2.5 space-y-1.5 text-[11px]"
                        >
                          <div className="flex items-center justify-between text-emerald-300 font-bold">
                            <span>✅ Đã giải mã phần tiếp cận căn hộ</span>
                            <span className="font-mono text-[9px] text-amber-300">
                              Hết hạn: {new Date(breakGlassResult.expiresAt).toLocaleTimeString("vi-VN")}
                            </span>
                          </div>
                          <div>
                            🔑 Mã cửa tạm:{" "}
                            <strong className="font-mono text-amber-300">
                              {breakGlassResult.homeAccess.temporaryDoorCode || "Chưa cài đặt"}
                            </strong>
                          </div>
                          <div>
                            🗝️ Chìa dự phòng:{" "}
                            <strong className="text-slate-100">
                              {breakGlassResult.homeAccess.spareKeyLocation || "Liên hệ BQL"}
                            </strong>{" "}
                            {breakGlassResult.homeAccess.buildingManagementPhone && (
                              <span className="font-mono text-sky-300">
                                ({breakGlassResult.homeAccess.buildingManagementPhone})
                              </span>
                            )}
                          </div>
                          {breakGlassResult.petCare?.hasPets && (
                            <div>
                              🐾 Thú cưng (<strong>{breakGlassResult.petCare.petNames}</strong>):{" "}
                              {breakGlassResult.petCare.feedingInstructions}
                            </div>
                          )}
                          {breakGlassResult.utilitiesChecklist?.gasValveLocation && (
                            <div>
                              🔥 Van gas / Cầu dao:{" "}
                              <strong className="text-slate-200">
                                {breakGlassResult.utilitiesChecklist.gasValveLocation}
                              </strong>
                            </div>
                          )}
                          <div className="text-[9.5px] text-slate-400 border-t border-slate-800 pt-1">
                            Đã ghi Audit Log #{breakGlassResult.accessLogsCount} · Mật khẩu/tài sản cá nhân vẫn khóa kín.
                          </div>
                        </div>
                      )}
                    </div>
                  </div>
                )}

                {/* TAB 2: SINH TỒN & QUY TRÌNH LÂM SÀNG SBAR */}
                {activeTab === "clinical" && (
                  <div className="space-y-3">
                    {/* Tóm tắt thông tin y tế & sinh hiệu kèm theo báo cáo SOS */}
                    <LiveVitalsTelemetry
                      heartRate={selected.vitals?.heartRate ?? 0}
                      spo2={selected.vitals?.spo2 ?? 0}
                      hrvRmssd={selected.vitals?.hrvRmssd ?? 0}
                      strokeRisk={selected.vitals?.strokeRisk ?? "Chưa có dữ liệu sinh hiệu kèm SOS"}
                      isAlert={Boolean(selected.vitals?.spo2 && selected.vitals.spo2 > 0 && selected.vitals.spo2 < 92)}
                      fallDetected={Boolean(selected.vitals?.fallDetected)}
                    />

                    {/* Tiến trình cứu hộ 4 bước */}
                    <div className="rounded-xl border border-slate-800 bg-slate-950/60 p-3 space-y-2">
                      <div className="text-xs font-bold text-slate-300 flex items-center justify-between">
                        <span>TIẾN TRÌNH CỨU HỘ 4 BƯỚC</span>
                        <span className="text-[10px] text-emerald-400 font-mono">
                          {selected.clinicalActions?.length ? "BƯỚC 3-4 / 4" : isDispatched ? "BƯỚC 2 / 4" : "BƯỚC 1 / 4"}
                        </span>
                      </div>
                      <div className="grid grid-cols-4 gap-1.5 text-center text-[10px] font-semibold">
                        <div className="rounded bg-rose-500/20 border border-rose-500/30 p-1.5 text-rose-300">
                          1. Phát SOS
                        </div>
                        <div className={`rounded p-1.5 border transition ${isDispatched ? "bg-emerald-500/20 border-emerald-500/30 text-emerald-300" : "bg-slate-900 border-slate-800 text-slate-500"}`}>
                          2. Nhận ca
                        </div>
                        <div className={`rounded p-1.5 border transition ${selected.clinicalActions?.length ? "bg-emerald-500/20 border-emerald-500/30 text-emerald-300" : isDispatched ? "bg-sky-500/20 border-sky-500/30 text-sky-300" : "bg-slate-900 border-slate-800 text-slate-500"}`}>
                          3. Sơ cứu
                        </div>
                        <div className={`rounded p-1.5 border transition ${selected.sbarHandoff ? "bg-indigo-500/20 border-indigo-500/30 text-indigo-300" : "bg-slate-900 border-slate-800 text-slate-500"}`}>
                          4. Giao 115
                        </div>
                      </div>
                    </div>

                    {/* Công cụ Y Khoa & Điều xe 115 (Tier 3 Gate) */}
                    <div className="grid grid-cols-3 gap-2 text-xs">
                      <button
                        type="button"
                        onClick={() => setShowNews2Modal(true)}
                        className="rounded-lg border border-rose-500/30 bg-rose-500/10 p-2 text-rose-300 hover:bg-rose-500/20 font-semibold text-center flex items-center justify-center gap-1 cursor-pointer"
                      >
                        <Stethoscope className="h-3.5 w-3.5 shrink-0" />
                        <span>NEWS2</span>
                      </button>
                      <button
                        type="button"
                        onClick={() => setShowAiCopilotDrawer(true)}
                        className="rounded-lg border border-sky-500/30 bg-sky-500/10 p-2 text-sky-300 hover:bg-sky-500/20 font-semibold text-center flex items-center justify-center gap-1 cursor-pointer"
                      >
                        <Brain className="h-3.5 w-3.5 shrink-0" />
                        <span>AI SOP</span>
                      </button>
                      <button
                        type="button"
                        onClick={() => setShowAmbulanceModal(true)}
                        className="rounded-lg border border-amber-500/30 bg-amber-500/10 p-2 text-amber-300 hover:bg-amber-500/20 font-semibold text-center flex items-center justify-center gap-1 cursor-pointer"
                      >
                        <Ambulance className="h-3.5 w-3.5 shrink-0" />
                        <span>Điều 115</span>
                      </button>
                    </div>

                    {/* Nút Kích hoạt Sơ cứu & SBAR nếu chưa chạy */}
                    {!selected.clinicalActions?.length && isDispatched && (
                      <button
                        onClick={() => clinicalSopMutation.mutate(selected.id)}
                        disabled={clinicalSopMutation.isPending}
                        className="w-full flex items-center justify-center gap-2 rounded-xl bg-gradient-to-r from-sky-600 to-emerald-600 px-4 py-2.5 text-xs font-bold text-white shadow-md hover:opacity-95 transition"
                      >
                        <Zap className="h-4 w-4" />
                        {clinicalSopMutation.isPending ? "Đang xử lý..." : "KÍCH HOẠT QUY TRÌNH LÂM SÀNG & SBAR 115"}
                      </button>
                    )}

                    {/* Nhật ký thao tác sơ cứu lâm sàng */}
                    {selected.clinicalActions && selected.clinicalActions.length > 0 && (
                      <div className="rounded-xl border border-emerald-500/20 bg-emerald-950/10 p-3 space-y-2 text-xs">
                        <div className="font-bold text-emerald-400 flex items-center gap-1.5 border-b border-emerald-500/20 pb-1.5">
                          <CheckCircle2 className="h-3.5 w-3.5" />
                          NHẬT KÝ SƠ CỨU LÂM SÀNG (SOP 2.1)
                        </div>
                        <div className="space-y-1.5">
                          {selected.clinicalActions.map((act, idx) => (
                            <div key={idx} className="rounded-lg bg-slate-900/80 border border-slate-800 p-2 text-[11px] space-y-0.5">
                              <div className="font-bold text-slate-200 flex justify-between">
                                <span>{idx + 1}. {act.title}</span>
                                <span className="font-mono text-slate-400 text-[10px]">{act.performer}</span>
                              </div>
                              <p className="text-slate-400 text-[10px]">{act.description}</p>
                              <div className="text-[10px] text-emerald-400 font-medium">✓ {act.vitalImpact}</div>
                            </div>
                          ))}
                        </div>
                      </div>
                    )}

                    {/* Biên bản SBAR Bàn giao 115 */}
                    {selected.sbarHandoff && (
                      <div className="rounded-xl border border-indigo-500/30 bg-indigo-950/20 p-3 space-y-2 text-xs">
                        <div className="flex items-center justify-between font-bold text-indigo-300 border-b border-indigo-500/20 pb-1.5">
                          <span className="flex items-center gap-1.5">
                            <FileText className="h-3.5 w-3.5 text-indigo-400" />
                            BIÊN BẢN BÀN GIAO SBAR CHO 115
                          </span>
                          <span className="font-mono text-[10px] text-indigo-300">Xe: {selected.sbarHandoff.ambulancePlate}</span>
                        </div>
                        <div className="grid grid-cols-2 gap-1.5 text-[10px]">
                          <div className="p-1.5 rounded bg-slate-900/80 border border-slate-800">
                            <strong className="text-rose-400">S:</strong> {selected.sbarHandoff.situation}
                          </div>
                          <div className="p-1.5 rounded bg-slate-900/80 border border-slate-800">
                            <strong className="text-amber-400">B:</strong> {selected.sbarHandoff.background}
                          </div>
                          <div className="p-1.5 rounded bg-slate-900/80 border border-slate-800">
                            <strong className="text-emerald-400">A:</strong> {selected.sbarHandoff.assessment}
                          </div>
                          <div className="p-1.5 rounded bg-slate-900/80 border border-slate-800">
                            <strong className="text-sky-400">R:</strong> {selected.sbarHandoff.recommendation}
                          </div>
                        </div>
                        <div className="flex items-center justify-between pt-1 text-[10px] text-slate-400 font-mono">
                          <span>BS. {selected.sbarHandoff.paramedicName}</span>
                          <span className="text-emerald-400 flex items-center gap-1">
                            <QrCode className="h-3 w-3" /> EMR QR VERIFIED
                          </span>
                        </div>
                      </div>
                    )}
                  </div>
                )}

                {/* TAB 3: HIỆP SĨ & ĐÀM THOẠI (NHÓM 38: ML-4 ETA/RANKER + ML-5 XAI + QUYẾT GIẤY TỜ) */}
                {activeTab === "heroes" && (
                  <div className="space-y-3">
                    {/* Nhóm 38: Cảnh báo Nghi bẫy & Giải thích XAI (ML-5) */}
                    {Boolean((selected as unknown as { mlAssessment?: { ambushRiskScore?: number; ambushLevel?: string; xaiTopDrivers?: Array<{ labelVi?: string }> } }).mlAssessment) && (() => {
                      const ml = (selected as unknown as {
                        mlAssessment?: {
                          ambushRiskScore?: number;
                          ambushLevel?: string;
                          enforceBuddyPair?: boolean;
                          xaiTopDrivers?: Array<{ labelVi?: string; feature?: string }>;
                        };
                      }).mlAssessment!;
                      const score = Number(ml.ambushRiskScore || 0);
                      const high = score >= 60;
                      return (
                        <div className={`rounded-xl border p-3 text-xs space-y-1.5 ${high
                          ? "border-rose-500/40 bg-rose-950/30 text-rose-200"
                          : "border-emerald-500/30 bg-emerald-950/20 text-emerald-200"
                          }`}>
                          <div className="flex items-center justify-between font-bold">
                            <span className="flex items-center gap-1.5">
                              <Brain className="h-3.5 w-3.5" />
                              ML-5 An ninh SOS &amp; Chống bẫy
                            </span>
                            <span className="font-mono">
                              {score}/100 ({ml.ambushLevel || "LOW"})
                            </span>
                          </div>
                          {ml.enforceBuddyPair && (
                            <p className="text-[11px] font-semibold text-amber-300">
                              🔒 Sàn An toàn cứng: Bắt buộc đi theo cặp Buddy-Pair 2 Hiệp sĩ, chặn Tier B đơn lẻ.
                            </p>
                          )}
                          {Array.isArray(ml.xaiTopDrivers) && ml.xaiTopDrivers.length > 0 && (
                            <p className="text-[10px] opacity-90">
                              XAI: {ml.xaiTopDrivers.slice(0, 2).map((d) => d.labelVi || d.feature).join(" · ")}
                            </p>
                          )}
                        </div>
                      );
                    })()}

                    {/* Danh sách Hiệp sĩ lân cận xếp hạng bởi ML-4 */}
                    <div className="rounded-xl border border-slate-800 bg-slate-950/60 p-3 space-y-2 text-xs">
                      <div className="flex items-center justify-between font-bold text-slate-300 border-b border-slate-800 pb-1.5">
                        <span className="flex items-center gap-1.5">
                          <ShieldCheck className="h-3.5 w-3.5 text-emerald-400" />
                          HIỆP SĨ LÂN CẬN XẾP HẠNG ML-4 ({selected.nearbyHeroes?.length || 0})
                        </span>
                        <span className="text-[10px] text-sky-400 font-mono">ETA &amp; ACCEPT RANKER</span>
                      </div>
                      <div className="space-y-2">
                        {selected.nearbyHeroes && selected.nearbyHeroes.length > 0 ? (
                          selected.nearbyHeroes.map((hero, idx) => {
                            const mlHero = hero as unknown as {
                              name: string;
                              phone: string;
                              distance: string;
                              eta: string;
                              trustScore: number;
                              predictedEtaMin?: number;
                              acceptProbability?: number;
                              mlDispatchScore?: number;
                              dispatchReasonVi?: string;
                            };
                            return (
                              <div key={idx} className="flex items-center justify-between gap-2 rounded-lg bg-slate-900/80 border border-slate-800 p-2.5 text-xs">
                                <div className="min-w-0">
                                  <div className="font-bold text-slate-200 flex items-center gap-1.5">
                                    <span>{mlHero.name}</span>
                                    {mlHero.mlDispatchScore != null && (
                                      <span className="rounded bg-sky-500/20 px-1.5 py-0.5 text-[9px] font-mono text-sky-300">
                                        ML {mlHero.mlDispatchScore}/100
                                      </span>
                                    )}
                                  </div>
                                  <div className="text-[10px] text-slate-400 mt-0.5">
                                    📞 {mlHero.phone || "Đã che"} · Cách: <strong className="text-slate-200">{mlHero.distance}</strong>
                                    {mlHero.acceptProbability != null && (
                                      <> · Sẵn sàng <strong className="text-emerald-300">{Math.round(mlHero.acceptProbability * 100)}%</strong></>
                                    )}
                                  </div>
                                  {mlHero.dispatchReasonVi && (
                                    <div className="text-[10px] text-sky-400/90 mt-0.5 truncate">
                                      {mlHero.dispatchReasonVi}
                                    </div>
                                  )}
                                </div>
                                <div className="text-right shrink-0">
                                  <div className="text-xs font-bold text-emerald-400">
                                    {mlHero.predictedEtaMin != null ? `~${mlHero.predictedEtaMin}p` : mlHero.eta}
                                  </div>
                                  <div className="text-[10px] text-amber-400 font-mono">⭐ {mlHero.trustScore}</div>
                                </div>
                              </div>
                            );
                          })
                        ) : (
                          <div className="rounded-lg bg-slate-900/80 border border-slate-800 p-3 text-center text-xs text-slate-400">
                            Đang quét Radar tìm Hiệp sĩ KYC khả dụng trong bán kính 4.5 km...
                          </div>
                        )}
                      </div>
                    </div>

                    {/* Bàn đàm thoại 1-chạm */}
                    <DispatchCommsConsole
                      incidentId={selected.id}
                      victimName={selected.name}
                      victimPhone={selected.phoneNumber}
                      guardianName={selected.emergencyContactName}
                      guardianPhone={selected.emergencyContactPhone}
                      heroName={selected.nearbyHeroes?.[0]?.name}
                      heroPhone={selected.nearbyHeroes?.[0]?.phone}
                    />

                    {/* Nút mở các công cụ chuyên sâu & Quyết giấy tờ 1 chạm */}
                    <div className="grid grid-cols-2 gap-2 text-xs pt-1">
                      <button
                        onClick={() => setShowDossierModal(true)}
                        className="rounded-lg border border-slate-800 bg-slate-900 p-2 text-slate-300 hover:bg-slate-800 font-medium text-center flex items-center justify-center gap-1.5 cursor-pointer"
                      >
                        <FileCheck className="h-3.5 w-3.5 text-sky-400" />
                        <span>Hồ sơ Bằng chứng</span>
                      </button>
                      <button
                        onClick={() => setShowPlaybackModal(true)}
                        className="rounded-lg border border-slate-800 bg-slate-900 p-2 text-slate-300 hover:bg-slate-800 font-medium text-center flex items-center justify-center gap-1.5 cursor-pointer"
                      >
                        <Compass className="h-3.5 w-3.5 text-emerald-400" />
                        <span>Phát lại Playback</span>
                      </button>
                      <button
                        disabled={issueDispatchDocMutation.isPending}
                        onClick={() =>
                          issueDispatchDocMutation.mutate({
                            incidentId: String(selected.id),
                            docType: "BIEN_BAN_BAN_GIAO_115",
                          })
                        }
                        className="rounded-lg border border-sky-500/40 bg-sky-500/15 p-2 text-sky-300 hover:bg-sky-500/25 font-semibold text-center flex items-center justify-center gap-1.5 cursor-pointer"
                      >
                        <FileText className="h-3.5 w-3.5" />
                        <span>Ký Phiếu 115 (A4)</span>
                      </button>
                      <button
                        disabled={issueDispatchDocMutation.isPending}
                        onClick={() =>
                          issueDispatchDocMutation.mutate({
                            incidentId: String(selected.id),
                            docType: "BIEN_BAN_XU_LY_GIAN_LAN_SOS",
                          })
                        }
                        className="rounded-lg border border-rose-500/40 bg-rose-500/15 p-2 text-rose-300 hover:bg-rose-500/25 font-semibold text-center flex items-center justify-center gap-1.5 cursor-pointer"
                      >
                        <ShieldAlert className="h-3.5 w-3.5" />
                        <span>Biên bản Nghi bẫy</span>
                      </button>
                    </div>
                  </div>
                )}
              </div>

              {/* STICKY BOTTOM ACTION BAR (RÕ RÀNG, DỨT KHOÁT, CHỐNG RỐI MẮT) */}
              <div className="border-t border-slate-800 bg-slate-950 p-3 space-y-2">
                <div className="flex gap-2">
                  {!isDispatched && !isCancelled ? (
                    <button
                      onClick={() =>
                        hitlMutation.mutate({
                          incidentId: selected.id,
                          payload: {
                            action: "INSTANT_DISPATCH",
                            supervisorName: operatorName,
                            tier: 2,
                          },
                        })
                      }
                      disabled={hitlMutation.isPending}
                      className="flex-1 flex items-center justify-center gap-2 rounded-xl bg-emerald-600 px-4 py-3 text-xs font-bold text-white shadow-lg hover:bg-emerald-500 transition disabled:opacity-50"
                    >
                      <Zap className="h-4 w-4" />
                      <span>{hitlMutation.isPending ? "Đang điều phối..." : "ĐIỀU PHỐI HIỆP SĨ NGAY"}</span>
                    </button>
                  ) : (
                    <button
                      onClick={() => resolveMutation.mutate(selected.id)}
                      disabled={resolveMutation.isPending}
                      className="flex-1 flex items-center justify-center gap-2 rounded-xl bg-emerald-600 px-4 py-3 text-xs font-bold text-white shadow-lg hover:bg-emerald-500 transition disabled:opacity-50"
                    >
                      <CheckCircle2 className="h-4 w-4" />
                      <span>{resolveMutation.isPending ? "Đang lưu..." : "ĐÃ CỨU & ĐÓNG CA HOÀN TẤT"}</span>
                    </button>
                  )}

                  <button
                    onClick={() => setShowFalseAlarmModal(true)}
                    disabled={hitlMutation.isPending || isCancelled}
                    className="rounded-xl border border-rose-500/30 bg-rose-500/10 px-3.5 py-3 text-xs font-bold text-rose-400 hover:bg-rose-500/20 transition disabled:opacity-50"
                    title="Báo động giả / Hủy ca"
                  >
                    Báo động giả
                  </button>
                </div>
              </div>
            </div>
          ) : (
            /* TRƯỜNG HỢP 2: DANH SÁCH HÀNG ĐỢI SỰ CỐ (KHI CHƯA CHỌN CA CỤ THỂ) */
            <div className="flex flex-col h-full min-h-0">
              {/* Header Queue */}
              <div className="p-3 border-b border-slate-800 space-y-2">
                <div className="flex items-center justify-between">
                  <h2 className="font-bold text-slate-100 text-sm flex items-center gap-2">
                    <Radio className="h-4 w-4 text-rose-500" />
                    <span>Hàng đợi cứu hộ</span>
                  </h2>
                  <span className="rounded-full bg-slate-800 px-2 py-0.5 font-mono text-xs font-bold text-slate-300">
                    {filteredIncidents.length} ca
                  </span>
                </div>

                {/* Search bar mini */}
                <div className="relative">
                  <Search className="h-3.5 w-3.5 text-slate-500 absolute left-2.5 top-2.5" />
                  <input
                    type="text"
                    value={searchQuery}
                    onChange={(e) => setSearchQuery(e.target.value)}
                    placeholder="Tìm tên nạn nhân, địa chỉ..."
                    className="w-full rounded-lg border border-slate-800 bg-slate-950/80 pl-8 pr-3 py-1.5 text-xs text-slate-200 placeholder-slate-500 focus:outline-none focus:border-slate-700"
                  />
                </div>

                {/* Filter pills */}
                <div className="flex gap-1.5 pt-0.5 text-[11px] font-semibold">
                  <button
                    onClick={() => setFilterType("ALL")}
                    className={`flex-1 py-1 rounded-md transition ${filterType === "ALL" ? "bg-slate-800 text-white" : "text-slate-400 hover:bg-slate-900"
                      }`}
                  >
                    Tất cả
                  </button>
                  <button
                    onClick={() => setFilterType("P1")}
                    className={`flex-1 py-1 rounded-md transition ${filterType === "P1" ? "bg-rose-500/20 text-rose-400 border border-rose-500/30 font-bold" : "text-slate-400 hover:bg-slate-900"
                      }`}
                  >
                    P1 Nguy kịch
                  </button>
                  <button
                    onClick={() => setFilterType("MEDICAL")}
                    className={`flex-1 py-1 rounded-md transition ${filterType === "MEDICAL" ? "bg-amber-500/20 text-amber-300 border border-amber-500/30" : "text-slate-400 hover:bg-slate-900"
                      }`}
                  >
                    Y tế SOS
                  </button>
                </div>
              </div>

              {/* Danh sách các ca sự cố phẳng, thoáng mắt */}
              <div className="flex-1 overflow-y-auto p-2.5 space-y-2">
                {overviewQuery.isLoading ? (
                  <div className="p-8 text-center text-xs text-slate-500">Đang tải dữ liệu radar...</div>
                ) : filteredIncidents.length === 0 ? (
                  <div className="p-8 text-center text-xs text-slate-500">Không có sự cố nào phù hợp bộ lọc.</div>
                ) : (
                  filteredIncidents.map((inc) => {
                    const isP1 = inc.hitl?.priority === "P1_CRITICAL";
                    return (
                      <div
                        key={inc.id}
                        onClick={() => {
                          setSelectedId(inc.id);
                          setIsDrawerOpen(true);
                        }}
                        className={`group relative rounded-xl border p-3 cursor-pointer transition-all ${selectedId === inc.id
                          ? "border-sky-500/50 bg-sky-950/20 shadow-md"
                          : "border-slate-800/80 bg-slate-950/60 hover:border-slate-700 hover:bg-slate-900/60"
                          }`}
                      >
                        <div className="flex items-center justify-between">
                          <div className="flex items-center gap-1.5">
                            <span
                              className={`rounded px-1.5 py-0.5 text-[9px] font-black uppercase tracking-wider ${isP1
                                ? "bg-rose-500/20 text-rose-400 border border-rose-500/30"
                                : inc.type === "DURESS"
                                  ? "bg-purple-500/20 text-purple-300 border border-purple-500/30"
                                  : "bg-amber-500/20 text-amber-300 border border-amber-500/30"
                                }`}
                            >
                              {isP1 ? "P1 · Nguy kịch" : formatIncidentType(inc.type)}
                            </span>
                            <span className="text-[10px] text-slate-500 font-mono">qua {inc.channel}</span>
                          </div>
                          <span className="font-mono text-[10px] text-slate-400">{timeAgo(inc.receivedAt)}</span>
                        </div>

                        <div className="mt-2 flex items-center justify-between">
                          <div className="font-bold text-slate-200 text-sm group-hover:text-white transition">
                            {inc.name}
                          </div>
                          <ChevronRight className="h-4 w-4 text-slate-600 group-hover:text-slate-300 transition" />
                        </div>

                        <div className="mt-1 flex items-center gap-1 text-[11px] text-slate-400 truncate">
                          <MapPin className="h-3 w-3 shrink-0 text-slate-500" />
                          <span className="truncate">{inc.address}</span>
                        </div>
                      </div>
                    );
                  })
                )}
              </div>
            </div>
          )}
        </aside>
      </div>

      {/* 4. MODALS TIỆN ÍCH DÀNH CHO NGHIỆM THU ĐỒ ÁN */}
      {/* Modal Hủy Báo Động Giả */}
      {showFalseAlarmModal && selected && (
        <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/75 p-4 backdrop-blur-sm">
          <div className="w-full max-w-md rounded-2xl border border-slate-800 bg-slate-900 p-5 shadow-2xl space-y-4">
            <div className="flex items-center gap-3 text-rose-400 font-bold text-base">
              <AlertTriangle className="h-5 w-5" />
              <span>Xác nhận Hủy / Báo động giả</span>
            </div>
            <p className="text-xs text-slate-400">
              Vui lòng chọn lý do hủy ca cứu hộ của nạn nhân <strong>{selected.name}</strong>:
            </p>
            <div className="space-y-2 text-xs">
              {["Nạn nhân bấm nhầm", "Báo động kiểm thử hệ thống", "Đã liên hệ người thân an toàn", "Trẻ em nghịch máy"].map((reason) => (
                <label key={reason} className="flex items-center gap-2 p-2 rounded-lg border border-slate-800 hover:bg-slate-800 cursor-pointer">
                  <input
                    type="radio"
                    name="reason"
                    checked={falseAlarmReason === reason}
                    onChange={() => setFalseAlarmReason(reason)}
                    className="accent-rose-500"
                  />
                  <span>{reason}</span>
                </label>
              ))}
              <label className="mt-2 flex items-start gap-2.5 rounded-lg border border-orange-500/35 bg-orange-950/20 p-2.5 cursor-pointer">
                <input
                  type="checkbox"
                  data-testid="prank-strike-checkbox"
                  checked={isIntentionalPrank}
                  onChange={(e) => setIsIntentionalPrank(e.target.checked)}
                  className="mt-0.5 accent-orange-500"
                />
                <span className="text-[11px] leading-relaxed text-orange-200">
                  <strong>Đánh dấu phá rối cố ý (+1 Anti-Prank Strike)</strong>
                  <br />
                  <span className="text-slate-400">
                    Bỏ trống = 0 lỗi (tai nạn/rơi máy vô ý). Đủ 3 lần cố ý sẽ bật Watchlist (không chặn quyền gọi 115).
                  </span>
                </span>
              </label>
            </div>
            <div className="flex justify-end gap-2 pt-2">
              <button
                onClick={() => setShowFalseAlarmModal(false)}
                className="px-3 py-1.5 rounded-lg border border-slate-700 text-xs font-semibold text-slate-300 hover:bg-slate-800"
              >
                Hủy bỏ
              </button>
              <button
                onClick={async () => {
                  setShowFalseAlarmModal(false);
                  await hitlMutation.mutateAsync({
                    incidentId: selected.id,
                    payload: {
                      action: "CANCEL_FALSE_ALARM",
                      reason: falseAlarmReason,
                      supervisorName: operatorName,
                      tier: 1,
                      isIntentionalPrank,
                      userId: selected.userId || undefined,
                    },
                  });
                  setIsIntentionalPrank(false);
                }}
                className="px-4 py-1.5 rounded-lg bg-rose-600 text-xs font-bold text-white hover:bg-rose-500 shadow"
              >
                Xác nhận Hủy ca
              </button>
            </div>
          </div>
        </div>
      )}

      {/* Modal Điều Phối Xe Cấp Cứu 115 (Tier 3 Strict Gate) */}
      {showAmbulanceModal && selected && (
        <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/75 p-4 backdrop-blur-sm">
          <div className="w-full max-w-md rounded-2xl border border-amber-500/30 bg-slate-900 p-5 shadow-2xl space-y-4">
            <div className="flex items-center gap-3 text-amber-400 font-bold text-base">
              <Ambulance className="h-5 w-5" />
              <span>Lệnh Điều Xe Cấp Cứu 115 (Tier 3 Gate)</span>
            </div>
            <p className="text-xs text-slate-300 leading-relaxed">
              Xác nhận xuất xe cứu thương tới hiện trường nạn nhân <strong>{selected.name}</strong> tại{" "}
              <span className="text-sky-300">{selected.address}</span> (BV gần nhất: {selected.nearestHospital?.name || "BV Chợ Rẫy"}).
            </p>
            <div>
              <label className="block text-[11px] font-semibold text-slate-400 mb-1">
                Mã chữ ký điều phối viên trưởng ca
              </label>
              <input
                type="text"
                value={supervisorCode}
                onChange={(e) => setSupervisorCode(e.target.value)}
                className="w-full rounded-lg border border-slate-700 bg-slate-950 px-3 py-2 text-xs text-white font-mono outline-none focus:border-amber-500"
              />
            </div>
            <div className="flex justify-end gap-2 pt-2">
              <button
                type="button"
                onClick={() => setShowAmbulanceModal(false)}
                className="px-3 py-1.5 rounded-lg border border-slate-700 text-xs font-semibold text-slate-300 hover:bg-slate-800"
              >
                Đóng
              </button>
              <button
                type="button"
                onClick={async () => {
                  setShowAmbulanceModal(false);
                  await hitlMutation.mutateAsync({
                    incidentId: selected.id,
                    payload: {
                      action: "TIER3_AMBULANCE_DISPATCH",
                      supervisorName: operatorName,
                      supervisorId: supervisorCode,
                      reason: `Xuất xe 115 tới ${selected.nearestHospital?.name || "BV Tuyến đầu"}`,
                      tier: 3,
                    },
                  });
                }}
                className="px-4 py-1.5 rounded-lg bg-amber-600 text-xs font-bold text-white hover:bg-amber-500 shadow"
              >
                Ký & Điều Xe 115 Ngay
              </button>
            </div>
          </div>
        </div>
      )}

      {/* Modal Dossier */}
      {showDossierModal && selected && (
        <IncidentDossierModal incidentId={String(selected.id)} onClose={() => setShowDossierModal(false)} />
      )}

      {/* Modal Playback */}
      {showPlaybackModal && selected && (
        <IncidentPlaybackModal incidentId={String(selected.id)} onClose={() => setShowPlaybackModal(false)} />
      )}

      {/* AI Copilot Drawer */}
      {showAiCopilotDrawer && selected && (
        <AiIncidentCopilotDrawer incidentId={String(selected.id)} onClose={() => setShowAiCopilotDrawer(false)} />
      )}

      {/* NEWS2 Modal */}
      {showNews2Modal && selected && (
        <News2ClinicalTriageModal
          isOpen={showNews2Modal}
          onClose={() => setShowNews2Modal(false)}
          incidentName={selected.name}
          incidentId={String(selected.id)}
          initialHeartRate={selected.vitals?.heartRate}
          initialSpo2={selected.vitals?.spo2}
          onApplyTriageToDispatch={(score, riskLevel, actionPlan) => {
            setShowNews2Modal(false);
            hitlMutation.mutate({
              incidentId: String(selected.id),
              payload: {
                action: "NEWS2_TRIAGE_APPLIED",
                reason: `NEWS2=${score} (${riskLevel}): ${actionPlan}`,
                supervisorName: operatorName,
                supervisorId: adminUser?.badgeNumber || supervisorCode,
                tier: score >= 7 ? 3 : 2,
              },
            });
          }}
        />
      )}
      {/* Nhóm 66: Modal Bản tin Bàn giao SBAR 115 chuẩn ARIA */}
      {showSbarModal && selected && (
        <div
          role="dialog"
          aria-modal="true"
          aria-labelledby="toc-sbar-modal-title"
          className="fixed inset-0 z-50 flex items-center justify-center bg-slate-950/80 p-4 backdrop-blur-sm"
        >
          <div className="w-full max-w-xl rounded-2xl border border-amber-500/40 bg-slate-900 p-5 shadow-2xl space-y-4">
            <div className="flex items-center justify-between gap-2">
              <h2
                id="toc-sbar-modal-title"
                className="flex items-center gap-2 text-base font-bold text-amber-300"
              >
                <FileText className="h-4 w-4" />
                Bản tin Bàn giao Cấp cứu SBAR 115 · {selected.name}
              </h2>
              <button
                type="button"
                aria-label="Đóng bản tin SBAR 115"
                onClick={() => setShowSbarModal(false)}
                className="rounded-lg p-1.5 text-slate-400 hover:bg-slate-800 hover:text-white cursor-pointer"
              >
                <X className="h-4 w-4" />
              </button>
            </div>
            {sbarLoading ? (
              <div className="rounded-xl border border-slate-800 bg-slate-950 p-4 text-sm text-slate-300">
                Đang tổng hợp sinh hiệu Watch 5, hồ sơ y tế &amp; tọa độ GPS...
              </div>
            ) : sbarError ? (
              <div className="rounded-xl border border-rose-500/40 bg-rose-950/30 p-4 text-sm text-rose-200">
                {sbarError}
              </div>
            ) : sbarData ? (
              <div className="space-y-3">
                <div className="rounded-xl border border-slate-700 bg-slate-950 p-4 text-sm leading-relaxed text-slate-100 whitespace-pre-wrap">
                  {sbarData.radioScript30s}
                </div>
                {sbarData.tocSummaryVi && (
                  <div className="rounded-lg border border-sky-500/30 bg-sky-950/30 px-3 py-2 text-xs text-sky-200">
                    <span className="font-bold">TOC: </span>
                    {sbarData.tocSummaryVi}
                  </div>
                )}
                <div className="flex items-center justify-end gap-2">
                  <button
                    type="button"
                    onClick={() => {
                      void navigator.clipboard?.writeText(sbarData.radioScript30s);
                      setCopiedSbar(true);
                      setTimeout(() => setCopiedSbar(false), 1800);
                    }}
                    className="inline-flex items-center gap-1.5 rounded-lg border border-amber-500/40 bg-amber-500/15 px-3.5 py-2 text-xs font-bold text-amber-200 hover:bg-amber-500/25 cursor-pointer"
                  >
                    {copiedSbar ? <Check className="h-3.5 w-3.5 text-emerald-400" /> : <Copy className="h-3.5 w-3.5" />}
                    {copiedSbar ? "Đã sao chép SBAR" : "Sao chép đọc cho 115"}
                  </button>
                  <button
                    type="button"
                    onClick={() => setShowSbarModal(false)}
                    className="rounded-lg bg-slate-800 px-3.5 py-2 text-xs font-bold text-slate-200 hover:bg-slate-700 cursor-pointer"
                  >
                    Đóng
                  </button>
                </div>
              </div>
            ) : null}
          </div>
        </div>
      )}
      {/* Nhóm 38: Bản in A4 Văn bản Ký số */}
      {issuedDispatchDoc && (
        <OfficialDocumentA4Modal
          document={issuedDispatchDoc}
          onClose={() => setIssuedDispatchDoc(null)}
        />
      )}
    </div>
  );
}
