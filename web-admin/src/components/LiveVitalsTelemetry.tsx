import { Activity, AlertTriangle, HeartPulse, ShieldCheck } from "lucide-react";

interface LiveVitalsTelemetryProps {
  heartRate?: number;
  spo2?: number;
  hrvRmssd?: number;
  strokeRisk?: string;
  isAlert?: boolean;
  fallDetected?: boolean;
}

export function LiveVitalsTelemetry({
  heartRate = 0,
  spo2 = 0,
  hrvRmssd = 0,
  strokeRisk = "Chưa có dữ liệu sinh hiệu kèm SOS",
  isAlert = false,
  fallDetected = false,
}: LiveVitalsTelemetryProps) {
  const hasAnySignal = heartRate > 0 || spo2 > 0 || hrvRmssd > 0 || fallDetected;

  return (
    <div className="rounded-xl border border-slate-800 bg-slate-950/80 p-3 space-y-2.5 text-xs">
      <div className="flex items-center justify-between gap-2">
        <div className="flex items-center gap-1.5 font-bold text-slate-200">
          <Activity className={`h-3.5 w-3.5 ${isAlert ? "text-rose-400" : "text-sky-400"}`} />
          <span>TÌNH TRẠNG Y TẾ GHI NHẬN TỪ SỰ CỐ SOS</span>
        </div>
        <span
          className={`rounded px-1.5 py-0.5 text-[10px] font-mono font-bold ${
            !hasAnySignal
              ? "bg-slate-800 text-slate-400"
              : isAlert || fallDetected
                ? "bg-rose-500/20 text-rose-400 border border-rose-500/30"
                : "bg-emerald-500/15 text-emerald-400"
          }`}
        >
          {!hasAnySignal ? "KHÔNG KÈM SINH HIỆU" : isAlert || fallDetected ? "CẢNH BÁO" : "ỔN ĐỊNH"}
        </span>
      </div>

      {hasAnySignal ? (
        <div className="grid grid-cols-3 gap-2 text-center">
          <div className="rounded-lg border border-slate-800 bg-slate-900/70 p-2">
            <div className="text-[10px] text-slate-400 flex items-center justify-center gap-1">
              <HeartPulse className="h-3 w-3 text-rose-400" /> Nhịp tim
            </div>
            <div className={`text-sm font-bold font-mono mt-0.5 ${heartRate > 120 ? "text-rose-400" : "text-white"}`}>
              {heartRate > 0 ? `${heartRate} BPM` : "--"}
            </div>
          </div>
          <div className="rounded-lg border border-slate-800 bg-slate-900/70 p-2">
            <div className="text-[10px] text-slate-400">Oxy máu SpO2</div>
            <div className={`text-sm font-bold font-mono mt-0.5 ${spo2 > 0 && spo2 < 92 ? "text-rose-400" : "text-sky-400"}`}>
              {spo2 > 0 ? `${spo2}%` : "--"}
            </div>
          </div>
          <div className="rounded-lg border border-slate-800 bg-slate-900/70 p-2">
            <div className="text-[10px] text-slate-400">Phát hiện té ngã</div>
            <div className={`text-sm font-bold mt-0.5 ${fallDetected ? "text-amber-400" : "text-emerald-400"}`}>
              {fallDetected ? "CÓ" : "Không"}
            </div>
          </div>
        </div>
      ) : (
        <div className="rounded-lg border border-dashed border-slate-800 bg-slate-900/40 px-3 py-2 text-[11px] text-slate-400 flex items-center gap-2">
          <ShieldCheck className="h-4 w-4 text-slate-500 shrink-0" />
          <span>Sự cố SOS không đính kèm chỉ số sinh hiệu. Vui lòng kiểm tra vị trí GPS, hồ sơ y tế ICE và liên hệ xác minh.</span>
        </div>
      )}

      <div className="flex items-center justify-between rounded-lg border border-slate-800/80 bg-slate-900/50 px-2.5 py-1.5 text-[11px]">
        <span className="text-slate-400 flex items-center gap-1">
          <AlertTriangle className="h-3 w-3 text-amber-400 shrink-0" />
          Đánh giá ban đầu:
        </span>
        <span className={`font-semibold ${isAlert ? "text-rose-400" : "text-slate-200"}`}>{strokeRisk}</span>
      </div>
    </div>
  );
}
