import { createFileRoute } from "@tanstack/react-router";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { useState } from "react";
import {
  AlertTriangle,
  Battery,
  Car,
  CheckCircle2,
  Clock,
  ExternalLink,
  Lock,
  MapPin,
  Navigation,
  ShieldAlert,
  ShieldCheck,
  UserCheck,
} from "lucide-react";
import {
  escalatePublicJourneyApi,
  fetchPublicJourneyTracking,
} from "@/lib/api";

export const Route = createFileRoute("/journey/$token")({
  head: () => ({
    meta: [{ title: "Hộ Tống Hành Trình Đêm - SafeSolo" }],
  }),
  component: PublicSafeRideJourneyPage,
});

function formatRemaining(seconds: number): string {
  const s = Math.max(0, Math.floor(seconds));
  const mins = Math.floor(s / 60);
  const secs = s % 60;
  return `${String(mins).padStart(2, "0")}:${String(secs).padStart(2, "0")}`;
}

function PublicSafeRideJourneyPage() {
  const { token } = Route.useParams();
  const queryClient = useQueryClient();
  const [guardianName, setGuardianName] = useState("Người thân theo dõi");
  const [reason, setReason] = useState("Quá giờ ETA / Mất liên lạc trên chuyến đi đêm");
  const [escalationMessage, setEscalationMessage] = useState<string | null>(null);

  const journeyQuery = useQuery({
    queryKey: ["public-journey-track", token],
    queryFn: () => fetchPublicJourneyTracking(token),
    refetchInterval: 6000,
    retry: 1,
  });

  const escalateMutation = useMutation({
    mutationFn: () => escalatePublicJourneyApi(token, { guardianName, reason }),
    onSuccess: async (res) => {
      setEscalationMessage(
        `Đã kích hoạt SOS P1 khẩn cấp! Mã theo dõi cứu hộ: /track/${res.data.sosShareToken}`,
      );
      await queryClient.invalidateQueries({ queryKey: ["public-journey-track", token] });
    },
    onError: (err: Error) => {
      setEscalationMessage(`Lỗi: ${err.message}`);
    },
  });

  const data = journeyQuery.data?.data;

  return (
    <div className="min-h-screen bg-slate-950 text-slate-100 flex flex-col items-center px-4 py-6">
      <div className="w-full max-w-lg space-y-4">
        {/* Header Brand */}
        <div className="flex items-center justify-between rounded-2xl border border-slate-800 bg-slate-900/90 px-4 py-3 shadow-lg">
          <div className="flex items-center gap-2.5">
            <div className="flex h-9 w-9 items-center justify-center rounded-xl bg-sky-500/20 border border-sky-500/40 text-sky-400">
              <Navigation className="h-5 w-5" />
            </div>
            <div>
              <div className="text-xs font-extrabold tracking-wide text-white">
                SAFESOLO · HỘ TỐNG HÀNH TRÌNH CÔNG KHAI
              </div>
              <div className="text-[11px] text-slate-400">
                Miễn đăng nhập · Tự động khóa GPS khi về đến nơi an toàn
              </div>
            </div>
          </div>
          {data && (
            <span
              data-testid="journey-status-badge"
              className={`rounded-full px-2.5 py-1 text-[10px] font-black uppercase ${
                data.status === "ARRIVED_SAFE"
                  ? "bg-emerald-500/20 text-emerald-300 border border-emerald-500/40"
                  : data.status === "OVERDUE_ALARM"
                  ? "bg-rose-500/25 text-rose-300 border border-rose-500/50 animate-pulse"
                  : "bg-sky-500/20 text-sky-300 border border-sky-500/40"
              }`}
            >
              {data.status === "ARRIVED_SAFE"
                ? "ĐÃ VỀ AN TOÀN"
                : data.status === "OVERDUE_ALARM"
                ? "BÁO ĐỘNG QUÁ GIỜ"
                : "ĐANG DI CHUYỂN"}
            </span>
          )}
        </div>

        {journeyQuery.isLoading && (
          <div className="rounded-2xl border border-slate-800 bg-slate-900 p-8 text-center text-sm text-slate-400">
            Đang tải dữ liệu hành trình thời gian thực...
          </div>
        )}

        {journeyQuery.isError && (
          <div className="rounded-2xl border border-rose-500/40 bg-rose-950/30 p-6 text-center space-y-2">
            <AlertTriangle className="mx-auto h-8 w-8 text-rose-400" />
            <h2 className="text-sm font-bold text-rose-300">Không tìm thấy chuyến đi</h2>
            <p className="text-xs text-slate-300">{(journeyQuery.error as Error).message}</p>
          </div>
        )}

        {data && (
          <>
            {/* Privacy Auto-Lock Notice when Arrived Safe */}
            {data.isLocked ? (
              <div
                data-testid="journey-privacy-locked-card"
                className="rounded-2xl border border-emerald-500/40 bg-emerald-950/25 p-5 text-center space-y-2.5"
              >
                <div className="mx-auto flex h-12 w-12 items-center justify-center rounded-full bg-emerald-500/20 text-emerald-300">
                  <Lock className="h-6 w-6" />
                </div>
                <h2 className="text-base font-extrabold text-emerald-300">
                  {data.userName} đã đến nơi an toàn!
                </h2>
                <p className="text-xs text-slate-300 leading-relaxed">
                  {data.privacyNotice ||
                    "Tọa độ GPS và lộ trình chi tiết đã tự động khóa ẩn để bảo vệ quyền riêng tư."}
                </p>
              </div>
            ) : (
              <>
                {/* Main Journey Summary */}
                <div className="rounded-2xl border border-slate-800 bg-slate-900/90 p-4 space-y-3">
                  <div className="flex items-start justify-between gap-2">
                    <div>
                      <div className="text-[11px] text-slate-400">Người đang di chuyển</div>
                      <div className="text-lg font-extrabold text-white">{data.userName}</div>
                      <div className="mt-0.5 flex items-center gap-1.5 text-xs text-sky-300">
                        <MapPin className="h-3.5 w-3.5 shrink-0" />
                        <span>Điểm đến: {data.destinationLabel}</span>
                      </div>
                    </div>
                    <div className="rounded-xl border border-slate-700 bg-slate-950 px-3 py-2 text-right">
                      <div className="text-[10px] text-slate-400 flex items-center justify-end gap-1">
                        <Clock className="h-3 w-3 text-sky-400" />
                        Còn lại ETA
                      </div>
                      <div className="font-mono text-lg font-black text-sky-300">
                        {formatRemaining(data.remainingSeconds)}
                      </div>
                    </div>
                  </div>

                  {/* Safe Ride / License Plate Box */}
                  {(data.rideInfo?.licensePlate ||
                    data.rideInfo?.transportProvider ||
                    data.rideInfo?.driverOrCompanionName) && (
                    <div
                      data-testid="journey-ride-info-card"
                      className="rounded-xl border border-amber-500/35 bg-amber-950/20 p-3 space-y-1.5"
                    >
                      <div className="flex items-center justify-between">
                        <span className="flex items-center gap-1.5 text-[11px] font-bold text-amber-300">
                          <Car className="h-4 w-4 text-amber-400" />
                          THÔNG TIN PHƯƠNG TIỆN / NGƯỜI ĐỒNG HÀNH
                        </span>
                        {data.rideInfo.transportProvider && (
                          <span className="rounded bg-amber-500/20 px-1.5 py-0.5 text-[10px] font-bold text-amber-200">
                            {data.rideInfo.transportProvider}
                          </span>
                        )}
                      </div>
                      {data.rideInfo.licensePlate && (
                        <div className="inline-block rounded-lg border-2 border-amber-300/70 bg-white px-3 py-1 font-mono text-base font-black tracking-wider text-slate-950">
                          {data.rideInfo.licensePlate}
                        </div>
                      )}
                      <div className="grid grid-cols-2 gap-2 pt-1 text-[11px] text-slate-300">
                        {data.rideInfo.driverOrCompanionName && (
                          <div>
                            Tài xế / Bạn đồng hành:{" "}
                            <strong className="text-white">{data.rideInfo.driverOrCompanionName}</strong>
                          </div>
                        )}
                        {data.rideInfo.vehicleColor && (
                          <div>
                            Màu / Loại xe: <strong className="text-white">{data.rideInfo.vehicleColor}</strong>
                          </div>
                        )}
                      </div>
                      {data.rideInfo.note && (
                        <div className="text-[11px] text-slate-400">Ghi chú: {data.rideInfo.note}</div>
                      )}
                    </div>
                  )}

                  {/* Anomaly Warning */}
                  {data.deviationAlertTriggered && (
                    <div className="rounded-xl border border-rose-500/45 bg-rose-950/35 p-3 text-xs text-rose-200 flex items-start gap-2">
                      <AlertTriangle className="h-4 w-4 text-rose-400 shrink-0 mt-0.5" />
                      <div>
                        <div className="font-bold text-rose-300">Cảnh báo bất thường hành trình!</div>
                        <p className="mt-0.5 text-[11px]">
                          {data.anomalyReason || "Phát hiện lệch tuyến > 300m hoặc dừng bất thường."}
                        </p>
                      </div>
                    </div>
                  )}

                  {/* Telemetry Grid */}
                  <div className="grid grid-cols-3 gap-2 text-center text-xs">
                    <div className="rounded-lg border border-slate-800 bg-slate-950/70 p-2">
                      <div className="text-[10px] text-slate-400">Điểm an toàn</div>
                      <div className="font-bold text-emerald-400 mt-0.5">{data.safeRouteScore}/100</div>
                    </div>
                    <div className="rounded-lg border border-slate-800 bg-slate-950/70 p-2">
                      <div className="text-[10px] text-slate-400 flex items-center justify-center gap-1">
                        <Battery className="h-3 w-3" /> Pin ĐT
                      </div>
                      <div className="font-bold text-slate-100 mt-0.5">
                        {data.batteryLevel != null ? `${data.batteryLevel}%` : "--"}
                      </div>
                    </div>
                    <div className="rounded-lg border border-slate-800 bg-slate-950/70 p-2">
                      <div className="text-[10px] text-slate-400">Tọa độ GPS</div>
                      <div className="font-mono text-[10px] text-sky-300 mt-1 truncate">
                        {data.currentLat != null && data.currentLng != null
                          ? `${data.currentLat.toFixed(4)}, ${data.currentLng.toFixed(4)}`
                          : "Đang định vị"}
                      </div>
                    </div>
                  </div>

                  {data.currentLat != null && data.currentLng != null && (
                    <a
                      href={`https://www.google.com/maps?q=${data.currentLat},${data.currentLng}`}
                      target="_blank"
                      rel="noreferrer"
                      className="w-full inline-flex items-center justify-center gap-1.5 rounded-xl border border-sky-500/35 bg-sky-500/15 py-2.5 text-xs font-bold text-sky-200 hover:bg-sky-500/25"
                    >
                      <ExternalLink className="h-4 w-4" />
                      Mở Vị Trí Hiện Tại Trên Google Maps
                    </a>
                  )}
                </div>

                {/* Guardian Emergency Escalation Box */}
                <div className="rounded-2xl border border-rose-500/35 bg-slate-900/90 p-4 space-y-3">
                  <div className="flex items-center gap-2 text-xs font-extrabold text-rose-300">
                    <ShieldAlert className="h-4 w-4 text-rose-400" />
                    <span>QUYỀN BẢO VỆ CỦA NGƯỜI THÂN (KÍCH HOẠT SOS HỘ)</span>
                  </div>
                  <p className="text-[11px] text-slate-300 leading-relaxed">
                    Nếu người đi quá giờ ETA, lệch lộ trình hoặc không nghe máy, người thân có thể phát lệnh{" "}
                    <strong>SOS P1 khẩn cấp kèm biển số xe &amp; tọa độ</strong> thẳng về Trung tâm Điều phối 115.
                  </p>

                  {data.escalatedShareToken ? (
                    <div className="rounded-xl border border-rose-500/50 bg-rose-950/40 p-3 space-y-2 text-xs">
                      <div className="flex items-center gap-1.5 font-bold text-rose-200">
                        <CheckCircle2 className="h-4 w-4 text-rose-400" />
                        Đã chuyển sang Ca Cấp Cứu SOS P1!
                      </div>
                      <a
                        href={`/track/${data.escalatedShareToken}`}
                        data-testid="journey-escalated-sos-link"
                        className="w-full inline-flex items-center justify-center gap-1.5 rounded-lg bg-rose-600 py-2 text-xs font-bold text-white hover:bg-rose-500"
                      >
                        <ExternalLink className="h-3.5 w-3.5" />
                        Mở Cổng Cứu Hộ /track/{data.escalatedShareToken}
                      </a>
                    </div>
                  ) : (
                    <div className="space-y-2">
                      <div className="grid grid-cols-1 gap-2 sm:grid-cols-2">
                        <input
                          type="text"
                          value={guardianName}
                          onChange={(e) => setGuardianName(e.target.value)}
                          placeholder="Tên người thân..."
                          className="rounded-lg border border-slate-700 bg-slate-950 px-3 py-2 text-xs text-white outline-none focus:border-rose-500"
                        />
                        <input
                          type="text"
                          value={reason}
                          onChange={(e) => setReason(e.target.value)}
                          placeholder="Lý do nghi ngờ..."
                          className="rounded-lg border border-slate-700 bg-slate-950 px-3 py-2 text-xs text-white outline-none focus:border-rose-500"
                        />
                      </div>
                      <button
                        type="button"
                        data-testid="journey-escalate-sos-btn"
                        disabled={escalateMutation.isPending}
                        onClick={() => escalateMutation.mutate()}
                        className="w-full inline-flex items-center justify-center gap-2 rounded-xl bg-rose-600 py-2.5 text-xs font-extrabold text-white shadow hover:bg-rose-500 disabled:opacity-60 cursor-pointer"
                      >
                        <ShieldAlert className="h-4 w-4" />
                        {escalateMutation.isPending
                          ? "Đang phát SOS khẩn cấp..."
                          : "🚨 QUÁ GIỜ / MẤT LIÊN LẠC — BÁO ĐỘNG SOS HỘ"}
                      </button>
                    </div>
                  )}

                  {escalationMessage && (
                    <div className="rounded-lg border border-amber-500/35 bg-amber-950/30 px-3 py-2 text-[11px] text-amber-200">
                      {escalationMessage}
                    </div>
                  )}
                </div>
              </>
            )}

            <div className="flex items-center justify-center gap-1.5 text-[11px] text-slate-500 pt-1">
              <ShieldCheck className="h-3.5 w-3.5 text-emerald-500" />
              <span>SafeSolo Privacy-First Escort · Tự động khóa tọa độ khi hoàn tất</span>
            </div>
          </>
        )}
      </div>
    </div>
  );
}
