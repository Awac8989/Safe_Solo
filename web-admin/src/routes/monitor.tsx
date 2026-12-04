import { createFileRoute } from "@tanstack/react-router";
import { useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import {
  AlertTriangle,
  BatteryCharging,
  BellRing,
  Car,
  CheckCircle2,
  Clock,
  Compass,
  ExternalLink,
  Hourglass,
  MapPin,
  Navigation,
  Phone,
  RefreshCw,
  Send,
  ShieldAlert,
  ShieldCheck,
  Siren,
  Timer,
} from "lucide-react";
import { Topbar } from "@/components/Topbar";
import { Tag } from "@/components/Badge";
import {
  escalateUserGuardian,
  pingUserCheckin,
  fetchMlEarlyWarning,
  createOfficialDocumentApi,
  type OfficialDocumentItem,
} from "@/lib/api";
import { OfficialDocumentA4Modal } from "@/components/OfficialDocumentA4Modal";
import {
  adminEscalateCheckinSosApi,
  adminVerifyUserSafeApi,
  fetchProactiveMonitor,
  pingJourneySafety,
} from "@/lib/realOpsApi";

export const Route = createFileRoute("/monitor")({
  head: () => ({
    meta: [{ title: "Hành Trình & Hẹn Giờ An Toàn - SafeSolo TOC" }],
  }),
  component: ProactiveMonitorPage,
});

function formatTravelMode(mode: string) {
  switch (mode) {
    case "CAR_TAXI":
      return "Ô tô / Taxi / GrabCar";
    case "MOTORBIKE":
      return "Xe máy / GrabBike";
    case "BICYCLE":
      return "Xe đạp";
    default:
      return "Đi bộ";
  }
}

function formatTimerContext(ctx: string) {
  switch (ctx) {
    case "VISITOR_REPAIR":
      return "Có thợ sửa nhà / khách lạ";
    case "APARTMENT_VIEWING":
      return "Đi xem phòng trọ / nhà";
    case "FIRST_DATE":
      return "Gặp gỡ lần đầu";
    case "SOLO_HOME":
      return "Ở nhà một mình";
    default:
      return "Hẹn giờ an toàn";
  }
}

function formatRemaining(mins: number | null) {
  if (mins == null) return "--";
  if (mins < 0) return `Quá hạn ${Math.abs(mins)} phút`;
  if (mins === 0) return "Đến hạn ngay";
  if (mins < 60) return `Còn ${mins} phút`;
  const h = Math.floor(mins / 60);
  const m = mins % 60;
  return `Còn ${h}g ${m}p`;
}

function formatDateTime(iso: string | null) {
  if (!iso) return "--";
  const d = new Date(iso);
  return Number.isNaN(d.getTime()) ? "--" : d.toLocaleString("vi-VN");
}

function ProactiveMonitorPage() {
  const queryClient = useQueryClient();
  const [activeTab, setActiveTab] = useState<"journeys" | "timers" | "checkins" | "ml3_health">("journeys");
  const [notice, setNotice] = useState<string | null>(null);
  const [issuedDoc, setIssuedDoc] = useState<OfficialDocumentItem | null>(null);

  const ml3Query = useQuery({
    queryKey: ["monitor-ml3-early-warning"],
    queryFn: () => fetchMlEarlyWarning(25),
    refetchInterval: 30_000,
  });

  const issueHealthSheetMutation = useMutation({
    mutationFn: (userId: string) =>
      createOfficialDocumentApi({
        docType: "PHIEU_CANH_BAO_Y_TE_CONG_DONG",
        refEntityId: userId,
        operatorNotes: "Phát hiện dấu hiệu suy giảm sức khỏe 7 ngày từ mô hình ML-3 tại màn hình Giám sát chủ động.",
        autoSign: true,
        dispatchToApp: true,
      }),
    onSuccess: (res) => {
      setIssuedDoc(res.data);
      setNotice(`Đã lập & ký số Phiếu Can thiệp Y tế ${res.data.docNumber} và gửi về App!`);
      setTimeout(() => setNotice(null), 5000);
    },
  });

  const monitorQuery = useQuery({
    queryKey: ["admin-proactive-monitor"],
    queryFn: fetchProactiveMonitor,
    refetchInterval: 10_000,
  });

  const pingJourneyMutation = useMutation({
    mutationFn: (journeyId: string) => pingJourneySafety(journeyId),
    onSuccess: (res) => {
      setNotice(res.data.message);
      setTimeout(() => setNotice(null), 4000);
      void queryClient.invalidateQueries({ queryKey: ["admin-proactive-monitor"] });
    },
  });

  const pingCheckinMutation = useMutation({
    mutationFn: (userId: string) => pingUserCheckin(userId, "TOC nhắc xác nhận an toàn định kỳ"),
    onSuccess: (res) => {
      setNotice(res.data.message || "Đã gửi nhắc Check-in thành công.");
      setTimeout(() => setNotice(null), 4000);
      void queryClient.invalidateQueries({ queryKey: ["admin-proactive-monitor"] });
    },
  });

  const escalateMutation = useMutation({
    mutationFn: (userId: string) => escalateUserGuardian(userId),
    onSuccess: (res) => {
      setNotice(res.data.message || "Đã phát cảnh báo tới người bảo hộ.");
      setTimeout(() => setNotice(null), 4000);
    },
  });

  const verifySafeMutation = useMutation({
    mutationFn: (userId: string) =>
      adminVerifyUserSafeApi(userId, "TOC đã gọi xác minh trực tiếp — Người dùng an toàn"),
    onSuccess: (res) => {
      setNotice(`Đã xác nhận ${res.data.fullName} an toàn & dời mốc điểm danh kế tiếp.`);
      setTimeout(() => setNotice(null), 4500);
      void queryClient.invalidateQueries({ queryKey: ["admin-proactive-monitor"] });
      void queryClient.invalidateQueries({ queryKey: ["admin-users"] });
    },
  });

  const escalateSosMutation = useMutation({
    mutationFn: (userId: string) =>
      adminEscalateCheckinSosApi(userId, "TOC gọi xác minh quá hạn Check-in không liên lạc được"),
    onSuccess: (res) => {
      setNotice(`Đã nâng cấp sự cố SOS khẩn cấp cho ${res.data.fullName} — đẩy lên Bản đồ TOC!`);
      setTimeout(() => setNotice(null), 5000);
      void queryClient.invalidateQueries({ queryKey: ["admin-proactive-monitor"] });
      void queryClient.invalidateQueries({ queryKey: ["admin-incidents"] });
    },
  });

  const data = monitorQuery.data?.data;
  const summary = data?.summary ?? {
    activeJourneys: 0,
    overdueJourneys: 0,
    activeTimers: 0,
    overdueTimers: 0,
    checkinsAtRisk: 0,
    welfareCheckCount: 0,
    escalatedCheckinCount: 0,
  };
  const journeys = data?.journeys ?? [];
  const safetyTimers = data?.safetyTimers ?? [];
  const checkinsAtRisk = data?.checkinsAtRisk ?? [];

  return (
    <>
      <Topbar
        title="Phòng Ngừa Chủ Động — Hành Trình & Hẹn Giờ An Toàn"
        subtitle="Giám sát chuyến đi đêm (Safe Ride), phiên hẹn giờ an toàn và người dùng sắp quá hạn Check-in"
      />
      <div className="space-y-4 p-4 pb-12">
        {notice && (
          <div className="flex items-center gap-2 rounded-xl border border-emerald-500/40 bg-emerald-950/30 px-3.5 py-2.5 text-xs font-semibold text-emerald-300">
            <CheckCircle2 className="h-4 w-4 text-emerald-400 shrink-0" />
            <span>{notice}</span>
          </div>
        )}

        {/* Top Operational Summary KPI Cards */}
        <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-4">
          <button
            type="button"
            onClick={() => setActiveTab("journeys")}
            className={`rounded-xl border p-3.5 text-left transition cursor-pointer ${
              activeTab === "journeys" ? "border-sky-500/50 bg-sky-950/20" : "border-border bg-card hover:bg-accent/40"
            }`}
          >
            <div className="flex items-center justify-between text-xs text-muted-foreground">
              <span>Chuyến đi đang di chuyển</span>
              <Navigation className="h-4 w-4 text-sky-400" />
            </div>
            <div className="mt-1.5 flex items-baseline gap-2">
              <span className="text-2xl font-bold font-mono text-foreground">{summary.activeJourneys}</span>
              {summary.overdueJourneys > 0 && (
                <span className="rounded bg-rose-500/20 px-1.5 py-0.5 text-[10px] font-bold text-rose-400">
                  {summary.overdueJourneys} cảnh báo
                </span>
              )}
            </div>
          </button>

          <button
            type="button"
            onClick={() => setActiveTab("timers")}
            className={`rounded-xl border p-3.5 text-left transition cursor-pointer ${
              activeTab === "timers" ? "border-amber-500/50 bg-amber-950/20" : "border-border bg-card hover:bg-accent/40"
            }`}
          >
            <div className="flex items-center justify-between text-xs text-muted-foreground">
              <span>Hẹn giờ An toàn đang bật</span>
              <Timer className="h-4 w-4 text-amber-400" />
            </div>
            <div className="mt-1.5 flex items-baseline gap-2">
              <span className="text-2xl font-bold font-mono text-foreground">{summary.activeTimers}</span>
              {summary.overdueTimers > 0 && (
                <span className="rounded bg-rose-500/20 px-1.5 py-0.5 text-[10px] font-bold text-rose-400">
                  {summary.overdueTimers} quá hạn
                </span>
              )}
            </div>
          </button>

          <button
            type="button"
            onClick={() => setActiveTab("ml3_health")}
            className={`rounded-xl border p-3.5 text-left transition cursor-pointer ${
              activeTab === "ml3_health" ? "border-emerald-500/50 bg-emerald-950/20" : "border-border bg-card hover:bg-accent/40"
            }`}
          >
            <div className="flex items-center justify-between text-xs text-muted-foreground">
              <span>Cảnh báo Sức khỏe 7 ngày (ML-3)</span>
              <ShieldAlert className="h-4 w-4 text-emerald-400" />
            </div>
            <div className="mt-1.5 flex items-baseline gap-2">
              <span className="text-2xl font-bold font-mono text-foreground">
                {(ml3Query.data?.attentionCount ?? 0) + (ml3Query.data?.watchCount ?? 0)}
              </span>
              {(ml3Query.data?.attentionCount ?? 0) > 0 && (
                <span className="rounded bg-amber-500/20 px-1.5 py-0.5 text-[10px] font-bold text-amber-400">
                  {ml3Query.data?.attentionCount} cần quan tâm
                </span>
              )}
            </div>
          </button>

          <button
            type="button"
            onClick={() => setActiveTab("checkins")}
            className={`rounded-xl border p-3.5 text-left transition cursor-pointer ${
              activeTab === "checkins" ? "border-rose-500/50 bg-rose-950/20" : "border-border bg-card hover:bg-accent/40"
            }`}
          >
            <div className="flex items-center justify-between text-xs text-muted-foreground">
              <span>Check-in sắp / đã quá hạn</span>
              <Hourglass className="h-4 w-4 text-rose-400" />
            </div>
            <div className="mt-1.5 flex flex-wrap items-baseline gap-1.5">
              <span className="text-2xl font-bold font-mono text-foreground">{summary.checkinsAtRisk}</span>
              {(summary.escalatedCheckinCount ?? 0) > 0 && (
                <span className="rounded bg-rose-500/20 px-1.5 py-0.5 text-[10px] font-bold text-rose-400">
                  {summary.escalatedCheckinCount} Tầng 3 SOS
                </span>
              )}
              {(summary.welfareCheckCount ?? 0) > 0 && (
                <span className="rounded bg-amber-500/20 px-1.5 py-0.5 text-[10px] font-bold text-amber-300">
                  {summary.welfareCheckCount} Chờ người thân
                </span>
              )}
              {(summary.escalatedCheckinCount ?? 0) === 0 && (summary.welfareCheckCount ?? 0) === 0 && (
                <span className="text-[11px] text-muted-foreground">người cần lưu ý</span>
              )}
            </div>
          </button>

          <div className="rounded-xl border border-border bg-card p-3.5 flex flex-col justify-between">
            <div className="flex items-center justify-between text-xs text-muted-foreground">
              <span>Đồng bộ trực tiếp</span>
              <Compass className="h-4 w-4 text-emerald-400" />
            </div>
            <div className="mt-2 flex items-center justify-between gap-2">
              <span className="text-[11px] text-emerald-400 font-medium">Tự làm mới mỗi 10s</span>
              <button
                type="button"
                onClick={() => void monitorQuery.refetch()}
                className="inline-flex items-center gap-1 rounded-lg border border-border bg-background px-2.5 py-1 text-[11px] font-semibold hover:bg-accent cursor-pointer"
              >
                <RefreshCw className={`h-3 w-3 ${monitorQuery.isFetching ? "animate-spin" : ""}`} />
                Làm mới
              </button>
            </div>
          </div>
        </div>

        {/* Tab Strip */}
        <div className="flex flex-wrap items-center gap-2 border-b border-border pb-2.5">
          <button
            type="button"
            onClick={() => setActiveTab("journeys")}
            className={`inline-flex items-center gap-1.5 rounded-lg px-3 py-1.5 text-xs font-semibold transition cursor-pointer ${
              activeTab === "journeys"
                ? "bg-primary text-primary-foreground"
                : "bg-card border border-border text-muted-foreground hover:text-foreground"
            }`}
          >
            <Car className="h-3.5 w-3.5" />
            Hành trình Safe Ride ({journeys.length})
          </button>
          <button
            type="button"
            onClick={() => setActiveTab("timers")}
            className={`inline-flex items-center gap-1.5 rounded-lg px-3 py-1.5 text-xs font-semibold transition cursor-pointer ${
              activeTab === "timers"
                ? "bg-primary text-primary-foreground"
                : "bg-card border border-border text-muted-foreground hover:text-foreground"
            }`}
          >
            <Timer className="h-3.5 w-3.5" />
            Hẹn giờ An toàn ({safetyTimers.length})
          </button>
          <button
            type="button"
            onClick={() => setActiveTab("ml3_health")}
            className={`rounded-xl border p-3.5 text-left transition cursor-pointer ${
              activeTab === "ml3_health" ? "border-emerald-500/50 bg-emerald-950/20" : "border-border bg-card hover:bg-accent/40"
            }`}
          >
            <div className="flex items-center justify-between text-xs text-muted-foreground">
              <span>Cảnh báo Sức khỏe 7 ngày (ML-3)</span>
              <ShieldAlert className="h-4 w-4 text-emerald-400" />
            </div>
            <div className="mt-1.5 flex items-baseline gap-2">
              <span className="text-2xl font-bold font-mono text-foreground">
                {(ml3Query.data?.attentionCount ?? 0) + (ml3Query.data?.watchCount ?? 0)}
              </span>
              {(ml3Query.data?.attentionCount ?? 0) > 0 && (
                <span className="rounded bg-amber-500/20 px-1.5 py-0.5 text-[10px] font-bold text-amber-400">
                  {ml3Query.data?.attentionCount} cần quan tâm
                </span>
              )}
            </div>
          </button>

          <button
            type="button"
            onClick={() => setActiveTab("checkins")}
            className={`inline-flex items-center gap-1.5 rounded-lg px-3 py-1.5 text-xs font-semibold transition cursor-pointer ${
              activeTab === "checkins"
                ? "bg-primary text-primary-foreground"
                : "bg-card border border-border text-muted-foreground hover:text-foreground"
            }`}
          >
            <Hourglass className="h-3.5 w-3.5" />
            Check-in cần theo dõi ({checkinsAtRisk.length})
          </button>
        </div>

        {/* TAB 1: LIVE JOURNEYS */}
        {activeTab === "journeys" && (
          <div className="space-y-3">
            {journeys.length === 0 ? (
              <div className="rounded-xl border border-dashed border-border bg-card/40 p-10 text-center text-xs text-muted-foreground">
                Chưa có chuyến đi Safe Ride nào được ghi nhận. Khi người dùng bật chế độ Hộ tống chuyến đi trên ứng dụng SafeSolo, chuyến đi sẽ tự động xuất hiện tại đây.
              </div>
            ) : (
              <div className="grid gap-3 md:grid-cols-2 xl:grid-cols-3">
                {journeys.map((j) => {
                  const isAlert = j.status === "OVERDUE_ALARM" || j.deviationAlertTriggered;
                  const isActive = j.status === "IN_TRANSIT";
                  return (
                    <div
                      key={j.id}
                      className={`rounded-xl border p-4 space-y-3 bg-card ${
                        isAlert
                          ? "border-rose-500/50 bg-rose-950/15"
                          : isActive
                            ? "border-sky-500/35"
                            : "border-border opacity-85"
                      }`}
                    >
                      <div className="flex items-start justify-between gap-2">
                        <div className="min-w-0">
                          <div className="font-bold text-sm text-foreground truncate">{j.userName}</div>
                          <div className="text-[11px] font-mono text-muted-foreground">
                            {j.userPhone || j.userId.slice(0, 8)}
                          </div>
                        </div>
                        <Tag tone={isAlert ? "sos" : isActive ? "info" : "success"}>
                          {j.status === "OVERDUE_ALARM"
                            ? "QUÁ HẠN"
                            : j.status === "IN_TRANSIT"
                              ? "ĐANG DI CHUYỂN"
                              : "ĐÃ ĐẾN NƠI"}
                        </Tag>
                      </div>

                      <div className="space-y-1.5 text-xs">
                        <div className="flex items-center gap-1.5 text-foreground font-medium">
                          <MapPin className="h-3.5 w-3.5 text-rose-400 shrink-0" />
                          <span className="truncate">{j.destinationLabel}</span>
                        </div>
                        <div className="flex items-center justify-between text-[11px] text-muted-foreground">
                          <span>Phương tiện: {formatTravelMode(j.travelMode)}</span>
                          {j.batteryLevel != null && (
                            <span className="inline-flex items-center gap-1 font-mono text-emerald-400">
                              <BatteryCharging className="h-3 w-3" /> {j.batteryLevel}%
                            </span>
                          )}
                        </div>
                        {(j.rideInfo.licensePlate || j.rideInfo.transportProvider) && (
                          <div className="rounded-lg border border-border/70 bg-background/60 px-2.5 py-1.5 text-[11px] space-y-0.5">
                            <div className="font-semibold text-sky-300">
                              {j.rideInfo.transportProvider || "Phương tiện di chuyển"}
                              {j.rideInfo.licensePlate ? ` · Biển số: ${j.rideInfo.licensePlate}` : ""}
                            </div>
                            {j.rideInfo.driverOrCompanionName && (
                              <div className="text-muted-foreground">
                                Tài xế / Đồng hành: {j.rideInfo.driverOrCompanionName}
                              </div>
                            )}
                          </div>
                        )}
                        {j.deviationAlertTriggered && (
                          <div className="flex items-center gap-1.5 rounded-lg border border-rose-500/40 bg-rose-500/10 px-2.5 py-1.5 text-[11px] font-semibold text-rose-300">
                            <AlertTriangle className="h-3.5 w-3.5 shrink-0" />
                            <span>{j.anomalyReason || "Phát hiện lệch tuyến đường dự kiến"}</span>
                          </div>
                        )}
                        <div className="flex items-center justify-between text-[11px] text-muted-foreground pt-1 border-t border-border/50">
                          <span className="inline-flex items-center gap-1">
                            <Clock className="h-3 w-3" /> Dự kiến: {formatDateTime(j.expectedArrivalAt)}
                          </span>
                          {isActive && (
                            <span
                              className={`font-mono font-bold ${
                                (j.minutesRemaining ?? 0) < 0 ? "text-rose-400" : "text-sky-400"
                              }`}
                            >
                              {formatRemaining(j.minutesRemaining)}
                            </span>
                          )}
                        </div>
                      </div>

                      <div className="flex flex-wrap items-center gap-2 pt-1">
                        {j.shareToken && (
                          <a
                            href={`/journey/${j.shareToken}`}
                            target="_blank"
                            rel="noreferrer"
                            className="inline-flex items-center gap-1 rounded-lg border border-sky-500/35 bg-sky-500/15 px-2.5 py-1.5 text-[11px] font-semibold text-sky-300 hover:bg-sky-500/25"
                          >
                            <ExternalLink className="h-3 w-3" /> Theo dõi
                          </a>
                        )}
                        {(isActive || isAlert) && (
                          <button
                            type="button"
                            disabled={pingJourneyMutation.isPending}
                            onClick={() => pingJourneyMutation.mutate(j.id)}
                            className="inline-flex items-center gap-1 rounded-lg border border-emerald-500/35 bg-emerald-500/15 px-2.5 py-1.5 text-[11px] font-semibold text-emerald-300 hover:bg-emerald-500/25 cursor-pointer"
                          >
                            <Send className="h-3 w-3" /> Nhắc xác nhận
                          </button>
                        )}
                        {j.userPhone && (
                          <a
                            href={`tel:${j.userPhone}`}
                            className="ml-auto inline-flex items-center gap-1 rounded-lg border border-border bg-background px-2.5 py-1.5 text-[11px] font-semibold hover:bg-accent"
                          >
                            <Phone className="h-3 w-3" /> Gọi
                          </a>
                        )}
                      </div>
                    </div>
                  );
                })}
              </div>
            )}
          </div>
        )}

        {/* TAB 2: SAFETY TIMERS */}
        {activeTab === "timers" && (
          <div className="space-y-3">
            {safetyTimers.length === 0 ? (
              <div className="rounded-xl border border-dashed border-border bg-card/40 p-10 text-center text-xs text-muted-foreground">
                Chưa có phiên Hẹn giờ An toàn nào. Khi người dùng kích hoạt hẹn giờ (gặp thợ sửa nhà, xem phòng, hẹn hò...), hệ thống sẽ theo dõi tại đây.
              </div>
            ) : (
              <div className="overflow-x-auto rounded-xl border border-border bg-card">
                <table className="w-full text-left text-xs">
                  <thead className="border-b border-border bg-muted/30 text-[11px] uppercase text-muted-foreground">
                    <tr>
                      <th className="px-4 py-2.5">Người dùng</th>
                      <th className="px-4 py-2.5">Tình huống &amp; Ghi chú</th>
                      <th className="px-4 py-2.5">Địa điểm</th>
                      <th className="px-4 py-2.5">Trạng thái</th>
                      <th className="px-4 py-2.5">Hết hạn</th>
                      <th className="px-4 py-2.5 text-right">Thao tác</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y divide-border/60">
                    {safetyTimers.map((t) => {
                      const isDanger = t.status === "DURESS_TRIGGERED" || t.status === "OVERDUE_SOS";
                      return (
                        <tr key={t.id} className={isDanger ? "bg-rose-950/20" : "hover:bg-accent/30"}>
                          <td className="px-4 py-3">
                            <div className="font-semibold text-foreground">{t.userName}</div>
                            <div className="text-[11px] font-mono text-muted-foreground">{t.userPhone || "--"}</div>
                          </td>
                          <td className="px-4 py-3">
                            <div className="font-semibold">{formatTimerContext(t.contextType)}</div>
                            {t.contextNote && <div className="text-[11px] text-muted-foreground">{t.contextNote}</div>}
                          </td>
                          <td className="px-4 py-3 text-muted-foreground max-w-[220px] truncate">
                            {t.addressLabel || "--"}
                          </td>
                          <td className="px-4 py-3">
                            <Tag tone={isDanger ? "sos" : t.status === "ACTIVE" ? "warning" : "success"}>
                              {t.status}
                            </Tag>
                          </td>
                          <td className="px-4 py-3 font-mono text-[11px]">
                            <div>{formatDateTime(t.expiresAt)}</div>
                            {t.status === "ACTIVE" && (
                              <div className={(t.minutesRemaining ?? 0) <= 5 ? "text-rose-400 font-bold" : "text-amber-400"}>
                                {formatRemaining(t.minutesRemaining)}
                              </div>
                            )}
                          </td>
                          <td className="px-4 py-3 text-right">
                            <div className="inline-flex items-center gap-1.5">
                              {t.escalatedShareToken && (
                                <a
                                  href={`/track/${t.escalatedShareToken}`}
                                  target="_blank"
                                  rel="noreferrer"
                                  className="inline-flex items-center gap-1 rounded-md bg-rose-500/20 px-2 py-1 text-[11px] font-semibold text-rose-300 hover:bg-rose-500/30"
                                >
                                  <ExternalLink className="h-3 w-3" /> /track
                                </a>
                              )}
                              {t.userPhone && (
                                <a
                                  href={`tel:${t.userPhone}`}
                                  className="inline-flex items-center gap-1 rounded-md border border-border bg-background px-2 py-1 text-[11px] font-semibold hover:bg-accent"
                                >
                                  <Phone className="h-3 w-3" /> Gọi
                                </a>
                              )}
                            </div>
                          </td>
                        </tr>
                      );
                    })}
                  </tbody>
                </table>
              </div>
            )}
          </div>
        )}

        {/* TAB 3: CHECK-INS AT RISK */}
        {activeTab === "checkins" && (
          <div className="space-y-3">
            {checkinsAtRisk.length === 0 ? (
              <div className="rounded-xl border border-dashed border-border bg-card/40 p-10 text-center text-xs text-muted-foreground">
                Tất cả người dùng đang hoạt động đều an toàn (tài khoản đang Tạm nghỉ, trong Giờ yên tĩnh hoặc không hoạt động trên 14 ngày đã được tự động lọc bỏ để chống báo động ảo).
              </div>
            ) : (
              <div className="overflow-x-auto rounded-xl border border-border bg-card">
                <table className="w-full text-left text-xs">
                  <thead className="border-b border-border bg-muted/30 text-[11px] uppercase text-muted-foreground">
                    <tr>
                      <th className="px-4 py-2.5">Người dùng &amp; Lịch cố định</th>
                      <th className="px-4 py-2.5">Tầng xử lý (Escalation)</th>
                      <th className="px-4 py-2.5">Hoạt động / Check-in cuối</th>
                      <th className="px-4 py-2.5">Mốc hạn &amp; Ngưỡng</th>
                      <th className="px-4 py-2.5">Người bảo hộ</th>
                      <th className="px-4 py-2.5 text-right">Thao tác điều phối</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y divide-border/60">
                    {checkinsAtRisk.map((u) => {
                      const stage = u.checkinStage || "REMINDER";
                      const isEscalated = stage === "ESCALATED_SOS" || stage === "VAULT_72H" || u.currentStatus === "SOS";
                      const isWelfare = stage === "WELFARE_CHECK";
                      const stageTone = isEscalated ? "sos" : isWelfare ? "warning" : "info";
                      const stageLabel = isEscalated
                        ? "Tầng 3 · Mất liên lạc (SOS)"
                        : isWelfare
                          ? "Tầng 2 · Chờ người thân"
                          : "Tầng 1 · Nhắc cá nhân";
                      return (
                        <tr
                          key={u.userId}
                          className={isEscalated ? "bg-rose-950/20 hover:bg-rose-950/30" : "hover:bg-accent/30"}
                        >
                          <td className="px-4 py-3">
                            <div className="font-semibold text-foreground">{u.fullName}</div>
                            <div className="text-[11px] font-mono text-muted-foreground">{u.phone || "--"}</div>
                            <div className="mt-1 flex flex-wrap items-center gap-1 text-[10px]">
                              {u.personaLabel && (
                                <span className="rounded bg-slate-800 px-1.5 py-0.5 text-slate-300">
                                  {u.personaLabel}
                                </span>
                              )}
                              {u.checkinMode === "SCHEDULED" && (u.checkinScheduleTimes?.length ?? 0) > 0 && (
                                <span className="rounded bg-sky-500/15 px-1.5 py-0.5 font-mono text-sky-300">
                                  Lịch: {u.checkinScheduleTimes!.join(", ")}
                                </span>
                              )}
                            </div>
                          </td>
                          <td className="px-4 py-3">
                            <Tag tone={stageTone}>{stageLabel}</Tag>
                          </td>
                          <td className="px-4 py-3 text-muted-foreground">
                            <div>{formatDateTime(u.lastCheckInAt)}</div>
                            {u.lastActivityAt && u.lastActivityAt !== u.lastCheckInAt && (
                              <div className="text-[10px] text-emerald-400">
                                Tín hiệu gần nhất: {formatDateTime(u.lastActivityAt)}
                              </div>
                            )}
                          </td>
                          <td className="px-4 py-3 font-mono text-[11px]">
                            <div>{formatDateTime(u.nextCheckinDeadline)}</div>
                            <div
                              className={
                                (u.minutesToDeadline ?? 0) < 0 ? "text-rose-400 font-bold" : "text-amber-400"
                              }
                            >
                              {formatRemaining(u.minutesToDeadline)}
                            </div>
                            {u.welfareThresholdMinutes != null && u.sosThresholdMinutes != null && (
                              <div className="text-[10px] text-muted-foreground">
                                T2 +{u.welfareThresholdMinutes}p · T3 +{u.sosThresholdMinutes}p
                              </div>
                            )}
                          </td>
                          <td className="px-4 py-3 font-mono">{u.emergencyContactsCount} liên hệ</td>
                          <td className="px-4 py-3 text-right">
                            <div className="inline-flex flex-wrap items-center justify-end gap-1.5">
                              {u.phone && (
                                <a
                                  href={`tel:${u.phone}`}
                                  className="inline-flex items-center gap-1 rounded-md border border-border bg-background px-2 py-1 text-[11px] font-semibold hover:bg-accent"
                                >
                                  <Phone className="h-3 w-3" /> Gọi
                                </a>
                              )}
                              <button
                                type="button"
                                disabled={verifySafeMutation.isPending}
                                onClick={() => verifySafeMutation.mutate(u.userId)}
                                className="inline-flex items-center gap-1 rounded-md border border-emerald-500/40 bg-emerald-500/15 px-2.5 py-1 text-[11px] font-semibold text-emerald-300 hover:bg-emerald-500/25 cursor-pointer"
                              >
                                <ShieldCheck className="h-3 w-3" /> Xác nhận an toàn
                              </button>
                              <button
                                type="button"
                                disabled={pingCheckinMutation.isPending}
                                onClick={() => pingCheckinMutation.mutate(u.userId)}
                                className="inline-flex items-center gap-1 rounded-md border border-sky-500/35 bg-sky-500/15 px-2 py-1 text-[11px] font-semibold text-sky-300 hover:bg-sky-500/25 cursor-pointer"
                              >
                                <BellRing className="h-3 w-3" /> Nhắc
                              </button>
                              <button
                                type="button"
                                disabled={escalateMutation.isPending}
                                onClick={() => escalateMutation.mutate(u.userId)}
                                className="inline-flex items-center gap-1 rounded-md border border-amber-500/35 bg-amber-500/15 px-2 py-1 text-[11px] font-semibold text-amber-300 hover:bg-amber-500/25 cursor-pointer"
                              >
                                <ShieldAlert className="h-3 w-3" /> Báo người thân
                              </button>
                              {!isEscalated && (
                                <button
                                  type="button"
                                  disabled={escalateSosMutation.isPending}
                                  onClick={() => {
                                    if (
                                      window.confirm(
                                        `Xác nhận nâng cấp hồ sơ ${u.fullName} thành sự cố SOS khẩn cấp lên bản đồ TOC?`,
                                      )
                                    ) {
                                      escalateSosMutation.mutate(u.userId);
                                    }
                                  }}
                                  className="inline-flex items-center gap-1 rounded-md border border-rose-500/40 bg-rose-500/20 px-2 py-1 text-[11px] font-bold text-rose-300 hover:bg-rose-500/30 cursor-pointer"
                                >
                                  <Siren className="h-3 w-3" /> Nâng cấp SOS
                                </button>
                              )}
                            </div>
                          </td>
                        </tr>
                      );
                    })}
                  </tbody>
                </table>
              </div>
            )}
          </div>
        )}

        {/* TAB 4 (NHÓM 38): CẢNH BÁO SỚM SUY GIẢM SỨC KHỎE 7 NGÀY (ML-3) */}
        {activeTab === "ml3_health" && (
          <div className="rounded-xl border border-border bg-card p-4 space-y-3">
            <div className="flex flex-wrap items-center justify-between gap-2">
              <div>
                <h3 className="text-sm font-bold">
                  Danh sách Cảnh báo Sớm Người sống một mình (ML-3 K-Means &amp; 7-Day Drift)
                </h3>
                <p className="text-xs text-muted-foreground">
                  Chủ động gửi thăm hỏi, báo Người thân hoặc lập Phiếu Can thiệp Y tế ký số (P-YT) trước khi xảy ra sự cố khẩn cấp.
                </p>
              </div>
              <span className="text-xs font-mono text-muted-foreground">
                Đã quét {ml3Query.data?.scannedUsers ?? 0} hồ sơ
              </span>
            </div>
            <div className="overflow-x-auto">
              <table className="w-full text-xs">
                <thead>
                  <tr className="border-b border-border text-muted-foreground">
                    <th className="py-2 text-left">Người dùng</th>
                    <th className="py-2 text-left">Cụm nhịp sinh hoạt</th>
                    <th className="py-2 text-center">Mức ML-3</th>
                    <th className="py-2 text-left">Dấu hiệu XAI</th>
                    <th className="py-2 text-right">Can thiệp &amp; Giấy tờ</th>
                  </tr>
                </thead>
                <tbody className="divide-y divide-border/50">
                  {(ml3Query.data?.watchlist ?? []).map((u) => (
                    <tr key={u.userId} className="hover:bg-accent/20">
                      <td className="py-2.5 pr-2">
                        <p className="font-semibold">{u.fullName}</p>
                        <p className="text-[10px] font-mono text-muted-foreground">{u.phoneMasked || u.userId.slice(0, 8)}</p>
                      </td>
                      <td className="py-2.5 pr-2 text-muted-foreground">{u.personaLabelVi}</td>
                      <td className="py-2.5 text-center">
                        <span className={`inline-block rounded-full px-2 py-0.5 text-[10px] font-bold ${
                          u.riskLevel === "ATTENTION"
                            ? "bg-amber-500/20 text-amber-400"
                            : u.riskLevel === "WATCH"
                              ? "bg-sky-500/20 text-sky-400"
                              : "bg-emerald-500/15 text-emerald-400"
                        }`}>
                          {u.riskLevel} ({u.riskPercent}%)
                        </span>
                      </td>
                      <td className="py-2.5 text-muted-foreground max-w-xs truncate">
                        {u.topSignals.length > 0 ? u.topSignals.map((s) => s.labelVi).join(" · ") : u.friendlySummary}
                      </td>
                      <td className="py-2.5 text-right whitespace-nowrap">
                        <div className="inline-flex items-center gap-1.5">
                          <button
                            type="button"
                            onClick={() => pingCheckinMutation.mutate(u.userId)}
                            className="rounded-md border border-sky-500/35 bg-sky-500/15 px-2 py-1 text-[11px] font-semibold text-sky-300 hover:bg-sky-500/25 cursor-pointer"
                          >
                            Thăm hỏi
                          </button>
                          <button
                            type="button"
                            disabled={issueHealthSheetMutation.isPending}
                            onClick={() => issueHealthSheetMutation.mutate(u.userId)}
                            className="rounded-md border border-emerald-500/40 bg-emerald-500/15 px-2 py-1 text-[11px] font-bold text-emerald-300 hover:bg-emerald-500/25 cursor-pointer"
                          >
                            Lập Phiếu P-YT
                          </button>
                        </div>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          </div>
        )}
      </div>
      {issuedDoc && (
        <OfficialDocumentA4Modal document={issuedDoc} onClose={() => setIssuedDoc(null)} />
      )}
    </>
  );
}
