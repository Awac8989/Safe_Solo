import { createFileRoute } from "@tanstack/react-router";
import { useEffect, useState } from "react";
import {
  Activity,
  CheckCircle2,
  HeartPulse,
  Lock,
  MapPin,
  PhoneCall,
  RefreshCw,
  ShieldAlert,
  ShieldCheck,
  UserCheck,
} from "lucide-react";
import {
  fetchPublicTracking,
  PublicTrackingData,
  submitPublicGuardianAck,
} from "@/lib/api";

export const Route = createFileRoute("/track/$token")({
  component: PublicTrackingPage,
});

function PublicTrackingPage() {
  const { token } = Route.useParams();
  const [data, setData] = useState<PublicTrackingData | null>(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [guardianName, setGuardianName] = useState("Người thân gia đình");
  const [note, setNote] = useState("");
  const [submitting, setSubmitting] = useState(false);
  const [ackFeedback, setAckFeedback] = useState<string | null>(null);
  const [copied115, setCopied115] = useState(false);

  const loadTracking = async () => {
    try {
      const res = await fetchPublicTracking(token);
      setData(res.data);
      setError(null);
    } catch (err) {
      setError(err instanceof Error ? err.message : "Không thể tải dữ liệu theo dõi");
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    void loadTracking();
    const timer = setInterval(() => void loadTracking(), 5000);
    return () => clearInterval(timer);
  }, [token]);

  const handleAck = async (ackStatus: "ACK_EN_ROUTE" | "ACK_NEED_115" | "ACK_SAFE") => {
    setSubmitting(true);
    try {
      await submitPublicGuardianAck(token, {
        guardianName: guardianName.trim() || "Người thân",
        ackStatus,
        note: note.trim(),
      });
      setAckFeedback(
        ackStatus === "ACK_NEED_115"
          ? "Đã gửi yêu cầu khẩn cấp tới TOC / 115!"
          : "Đã xác nhận phản hồi tới Trung tâm TOC & gia đình!",
      );
      await loadTracking();
    } catch (err) {
      setAckFeedback(err instanceof Error ? err.message : "Lỗi gửi xác nhận");
    } finally {
      setSubmitting(false);
    }
  };

  const lat = data?.location?.lat ?? data?.currentLocation?.lat;
  const lng = data?.location?.lng ?? data?.currentLocation?.lng;

  return (
    <div className="min-h-screen bg-slate-950 text-slate-100 px-4 py-6">
      <div className="mx-auto max-w-2xl space-y-4">
        <div className="flex items-center justify-between rounded-2xl border border-slate-800 bg-slate-900/90 p-4 shadow-xl">
          <div className="flex items-center gap-3">
            <div className="flex h-10 w-10 items-center justify-center rounded-xl bg-rose-500/20 text-rose-400 border border-rose-500/30">
              <ShieldAlert className="h-5 w-5" />
            </div>
            <div>
              <h1 className="text-sm font-bold text-white">CỔNG THEO DÕI KHẨN CẤP SAFESOLO</h1>
              <p className="text-[11px] text-slate-400 font-mono">
                Token công khai: {token} · Tự làm mới 5s
              </p>
            </div>
          </div>
          <button
            type="button"
            onClick={() => void loadTracking()}
            className="rounded-lg border border-slate-700 bg-slate-800 px-2.5 py-1.5 text-xs hover:bg-slate-700 inline-flex items-center gap-1"
          >
            <RefreshCw className="h-3.5 w-3.5" />
            Làm mới
          </button>
        </div>

        {loading ? (
          <div className="rounded-2xl border border-slate-800 bg-slate-900 p-8 text-center text-sm text-slate-400">
            Đang tải dữ liệu theo dõi trực tiếp...
          </div>
        ) : error ? (
          <div className="rounded-2xl border border-rose-500/40 bg-rose-950/30 p-6 text-center text-sm text-rose-300">
            {error}
          </div>
        ) : data?.isLocked ? (
          <div className="rounded-2xl border border-emerald-500/40 bg-emerald-950/20 p-6 space-y-3 text-center">
            <div className="mx-auto flex h-12 w-12 items-center justify-center rounded-full bg-emerald-500/20 text-emerald-400">
              <Lock className="h-6 w-6" />
            </div>
            <h2 className="text-base font-bold text-emerald-300">SỰ CỐ ĐÃ ĐÓNG AN TOÀN</h2>
            <p className="text-xs text-slate-300 leading-relaxed">
              {data.summary || "Ca khẩn cấp đã kết thúc. Tọa độ chi tiết đã được ẩn để bảo vệ quyền riêng tư."}
            </p>
            <div className="text-[11px] font-mono text-slate-400">
              Nạn nhân: {data.victimName} · Trạng thái: {data.status}
            </div>
          </div>
        ) : (
          <>
            <div className="rounded-2xl border border-rose-500/30 bg-slate-900/90 p-5 space-y-4">
              <div className="flex flex-wrap items-center justify-between gap-2">
                <div>
                  <span className="inline-flex items-center gap-1.5 rounded-full bg-rose-500/15 px-2.5 py-0.5 text-[11px] font-bold text-rose-400 border border-rose-500/30">
                    <Activity className="h-3.5 w-3.5" />
                    {data?.severityLevel || data?.status}
                  </span>
                  <h2 className="mt-2 text-lg font-bold text-white">
                    {data?.victimName || "Nạn nhân SafeSolo"}
                  </h2>
                  <p className="text-xs text-slate-400">
                    Sự cố: <strong className="text-slate-200">{data?.incidentType || data?.destinationLabel || "SOS"}</strong>
                    {data?.phoneMasked ? ` · SĐT: ${data.phoneMasked}` : ""}
                  </p>
                </div>
                <div className="rounded-xl border border-slate-800 bg-slate-950/70 px-3 py-2 text-right">
                  <div className="text-[10px] uppercase text-slate-400">Phản hồi người thân</div>
                  <div className="text-xs font-bold text-amber-400">
                    {data?.guardianAckStatus || "PENDING"} (Bước {data?.guardianEscalationStep ?? 1})
                  </div>
                </div>
              </div>

              {/* Thông số sinh hiệu kèm theo báo cáo SOS (nếu có) */}
              <div className="grid grid-cols-3 gap-2.5">
                <div className="rounded-xl border border-slate-800 bg-slate-950/60 p-3">
                  <div className="flex items-center gap-1 text-[11px] text-rose-400 font-semibold">
                    <HeartPulse className="h-3.5 w-3.5" /> Nhịp tim
                  </div>
                  <div className="mt-1 text-lg font-black text-white">
                    {data?.vitals?.heartRate ? data.vitals.heartRate : "--"}{" "}
                    <span className="text-xs font-normal text-slate-400">bpm</span>
                  </div>
                </div>
                <div className="rounded-xl border border-slate-800 bg-slate-950/60 p-3">
                  <div className="text-[11px] text-sky-400 font-semibold">SpO2</div>
                  <div className="mt-1 text-lg font-black text-white">
                    {data?.vitals?.spO2 ? data.vitals.spO2 : "--"}{" "}
                    <span className="text-xs font-normal text-slate-400">%</span>
                  </div>
                </div>
                <div className="rounded-xl border border-slate-800 bg-slate-950/60 p-3">
                  <div className="text-[11px] text-emerald-400 font-semibold">Pin thiết bị</div>
                  <div className="mt-1 text-lg font-black text-white">
                    {data?.vitals?.battery != null && data.vitals.battery >= 0 ? data.vitals.battery : "--"}{" "}
                    <span className="text-xs font-normal text-slate-400">%</span>
                  </div>
                </div>
              </div>

              {/* GPS Location + Maps */}
              <div className="rounded-xl border border-slate-800 bg-slate-950/70 p-3.5 flex flex-col sm:flex-row sm:items-center justify-between gap-3">
                <div className="space-y-1 min-w-0">
                  <div className="flex items-center gap-1.5 text-xs font-semibold text-sky-400">
                    <MapPin className="h-4 w-4 shrink-0" />
                    Vị trí hiện trường trực tiếp
                  </div>
                  <div className="text-xs text-slate-300 truncate">
                    {data?.location?.approxAddress || "Đang đồng bộ địa chỉ..."}
                  </div>
                  {lat != null && lng != null && (
                    <div className="text-[11px] font-mono text-slate-400">
                      GPS: {lat.toFixed(5)}, {lng.toFixed(5)}
                    </div>
                  )}
                </div>
                {lat != null && lng != null && (
                  <a
                    href={`https://www.google.com/maps?q=${lat},${lng}`}
                    target="_blank"
                    rel="noreferrer"
                    className="inline-flex items-center justify-center rounded-lg bg-sky-600 px-3.5 py-2 text-xs font-bold text-white hover:bg-sky-500 shrink-0"
                  >
                    Mở Google Maps
                  </a>
                )}
              </div>

              {/* 1-Tap 115 Emergency Handoff (Nhóm 58 P2-8) */}
              <div
                data-testid="one-tap-115-handoff"
                className="rounded-xl border border-rose-500/40 bg-rose-950/30 p-3.5 space-y-2.5"
              >
                <div className="flex items-center justify-between gap-2">
                  <div className="text-xs font-black text-rose-300 uppercase tracking-wide">
                    BÀN GIAO KHẨN TỔNG ĐÀI 115 (1-CHẠM)
                  </div>
                  <span className="rounded bg-rose-500/20 px-2 py-0.5 text-xs font-mono font-bold text-rose-200">
                    SBAR READY
                  </span>
                </div>
                <div className="grid grid-cols-1 sm:grid-cols-2 gap-2">
                  <a
                    href="tel:115"
                    className="inline-flex items-center justify-center gap-1.5 rounded-lg bg-rose-600 px-3 py-2 text-xs font-black text-white hover:bg-rose-500"
                  >
                    <PhoneCall className="h-3.5 w-3.5" />
                    Gọi Cấp cứu 115 ngay
                  </a>
                  <button
                    type="button"
                    onClick={() => {
                      const coordsText =
                        lat != null && lng != null
                          ? `${lat.toFixed(5)}, ${lng.toFixed(5)} (https://www.google.com/maps?q=${lat},${lng})`
                          : "Chưa có GPS";
                      const sbar = [
                        `[SAFESOLO 115 HANDOFF]`,
                        `Nạn nhân: ${data?.victimName || "Không rõ"}`,
                        `Sự cố: ${data?.incidentType || "SOS"} (${data?.severityLevel || data?.status || "P1"})`,
                        `Địa điểm: ${data?.location?.approxAddress || "Đang cập nhật"}`,
                        `Tọa độ: ${coordsText}`,
                        `Sinh hiệu: HR=${data?.vitals?.heartRate ?? "--"} bpm | SpO2=${data?.vitals?.spO2 ?? "--"}% | Pin=${data?.vitals?.battery ?? "--"}%`,
                      ].join("\n");
                      void navigator.clipboard?.writeText(sbar);
                      setCopied115(true);
                      window.setTimeout(() => setCopied115(false), 2500);
                    }}
                    className="inline-flex items-center justify-center gap-1.5 rounded-lg border border-rose-400/50 bg-slate-950/80 px-3 py-2 text-xs font-bold text-rose-200 hover:bg-rose-900/40 cursor-pointer"
                  >
                    <CheckCircle2 className="h-3.5 w-3.5" />
                    {copied115 ? "Đã chép tóm tắt 115!" : "Chép tóm tắt SBAR cho 115"}
                  </button>
                </div>
              </div>

              {/* Assigned Hero */}
              <div className="rounded-xl border border-emerald-500/30 bg-emerald-500/5 p-3.5 flex items-center justify-between">
                <div className="flex items-center gap-2.5">
                  <ShieldCheck className="h-5 w-5 text-emerald-400 shrink-0" />
                  <div>
                    <div className="text-xs font-bold text-emerald-300">
                      {data?.hero ? `Hiệp sĩ đang tiếp cận: ${data.hero.name}` : "Đang điều phối Hiệp sĩ & Xe 115 gần nhất"}
                    </div>
                    <div className="text-[11px] text-slate-400">
                      {data?.hero
                        ? `Cách ${data.hero.distanceMeters ?? "?"}m · ETA ~${Math.max(1, Math.round((data.hero.etaSeconds ?? 180) / 60))} phút (${data.hero.status})`
                        : "Trung tâm TOC đang quét mạng lưới cứu hộ bán kính 1.2–4.5km"}
                    </div>
                  </div>
                </div>
              </div>
            </div>

            {/* Guardian 1-Tap Closed-Loop ACK */}
            {data?.kind === "SOS_INCIDENT" && (
              <div
                data-testid="guardian-ack-panel"
                className="rounded-2xl border border-amber-500/30 bg-slate-900/90 p-5 space-y-3"
              >
                <div className="flex items-center gap-2 text-xs font-bold text-amber-400 uppercase tracking-wider">
                  <UserCheck className="h-4 w-4" />
                  XÁC NHẬN PHẢN HỒI CỦA NGƯỜI THÂN (1-CHẠM)
                </div>
                <p className="text-xs text-slate-400 leading-relaxed">
                  Xác nhận ngay giúp Trung tâm TOC dừng xoay vòng báo động khẩn cấp sang liên hệ dự phòng #2/#3 hoặc tăng mức ưu tiên xe 115.
                </p>
                <div className="grid grid-cols-1 sm:grid-cols-2 gap-2">
                  <input
                    type="text"
                    value={guardianName}
                    onChange={(e) => setGuardianName(e.target.value)}
                    placeholder="Tên người thân xác nhận"
                    className="rounded-lg border border-slate-700 bg-slate-950 px-3 py-2 text-xs text-white outline-none focus:border-amber-500"
                  />
                  <input
                    type="text"
                    value={note}
                    onChange={(e) => setNote(e.target.value)}
                    placeholder="Ghi chú ngắn cho trực ban TOC..."
                    className="rounded-lg border border-slate-700 bg-slate-950 px-3 py-2 text-xs text-white outline-none focus:border-amber-500"
                  />
                </div>
                <div className="grid grid-cols-1 sm:grid-cols-3 gap-2 pt-1">
                  <button
                    type="button"
                    data-testid="ack-en-route-btn"
                    disabled={submitting}
                    onClick={() => void handleAck("ACK_EN_ROUTE")}
                    className="rounded-xl bg-emerald-600 px-3 py-2.5 text-xs font-bold text-white hover:bg-emerald-500 disabled:opacity-50 inline-flex items-center justify-center gap-1.5 cursor-pointer"
                  >
                    <PhoneCall className="h-3.5 w-3.5" />
                    Tôi đang gọi / Đang tới
                  </button>
                  <button
                    type="button"
                    data-testid="ack-need-115-btn"
                    disabled={submitting}
                    onClick={() => void handleAck("ACK_NEED_115")}
                    className="rounded-xl bg-rose-600 px-3 py-2.5 text-xs font-bold text-white hover:bg-rose-500 disabled:opacity-50 inline-flex items-center justify-center gap-1.5 cursor-pointer"
                  >
                    <ShieldAlert className="h-3.5 w-3.5" />
                    Cần hỗ trợ 115 ngay
                  </button>
                  <button
                    type="button"
                    data-testid="ack-safe-btn"
                    disabled={submitting}
                    onClick={() => void handleAck("ACK_SAFE")}
                    className="rounded-xl border border-slate-700 bg-slate-800 px-3 py-2.5 text-xs font-bold text-slate-200 hover:bg-slate-700 disabled:opacity-50 inline-flex items-center justify-center gap-1.5 cursor-pointer"
                  >
                    <CheckCircle2 className="h-3.5 w-3.5 text-emerald-400" />
                    Đã liên lạc an toàn
                  </button>
                </div>

                {ackFeedback && (
                  <div className="rounded-lg border border-emerald-500/40 bg-emerald-500/10 px-3 py-2 text-xs text-emerald-300 font-semibold">
                    {ackFeedback}
                  </div>
                )}

                {Array.isArray(data.guardianResponses) && data.guardianResponses.length > 0 && (
                  <div className="border-t border-slate-800 pt-3 space-y-1.5">
                    <div className="text-[11px] font-semibold text-slate-400">Lịch sử phản hồi đã ghi nhận:</div>
                    {data.guardianResponses.map((r, idx) => (
                      <div key={idx} className="rounded-lg bg-slate-950/60 border border-slate-800 px-2.5 py-1.5 text-[11px] flex items-center justify-between">
                        <span>
                          <strong>{r.guardianName}</strong> ({r.channel}) — <span className="text-emerald-400 font-mono">{r.ackStatus}</span>
                        </span>
                        <span className="text-slate-500 font-mono text-[10px]">
                          {r.respondedAt ? new Date(r.respondedAt).toLocaleTimeString("vi-VN") : ""}
                        </span>
                      </div>
                    ))}
                  </div>
                )}
              </div>
            )}
          </>
        )}
      </div>
    </div>
  );
}
