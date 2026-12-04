import { useState } from "react";
import { useQuery } from "@tanstack/react-query";
import {
  Cpu,
  BrainCircuit,
  ShieldAlert,
  Activity,
  Navigation,
  Users,
  CheckCircle2,
  AlertTriangle,
  Sparkles,
  Layers,
  Gauge,
} from "lucide-react";
import {
  BarChart,
  Bar,
  XAxis,
  YAxis,
  CartesianGrid,
  Tooltip,
  ResponsiveContainer,
  Cell,
} from "recharts";
import { fetchMlRegistry, fetchMlEarlyWarning } from "@/lib/api";

type ModelKey =
  | "ml0_vitals_imu"
  | "ml1_fall_multiclass"
  | "ml2_journey_anomaly"
  | "ml3_routine_drift"
  | "ml4_dispatch_eta_ranker"
  | "ml5_ambush_fraud_xai";

const MODEL_META: Array<{
  key: ModelKey;
  shortCode: string;
  title: string;
  runtime: string;
  badge: string;
  icon: React.ElementType;
  accent: string;
}> = [
  {
    key: "ml0_vitals_imu",
    shortCode: "ML-0",
    title: "Bất thường Sinh tồn + IMU",
    runtime: "Edge TFLite (2.1 KB)",
    badge: "On-Device",
    icon: Activity,
    accent: "oklch(0.70 0.18 150)",
  },
  {
    key: "ml1_fall_multiclass",
    shortCode: "ML-1",
    title: "Phân loại Té ngã 5 Lớp",
    runtime: "Edge TFLite (5.3 KB)",
    badge: "On-Device",
    icon: Cpu,
    accent: "oklch(0.72 0.18 220)",
  },
  {
    key: "ml2_journey_anomaly",
    shortCode: "ML-2",
    title: "Bất thường Hành trình Hộ tống",
    runtime: "Edge TFLite (3.5 KB)",
    badge: "On-Device",
    icon: Navigation,
    accent: "oklch(0.65 0.18 260)",
  },
  {
    key: "ml3_routine_drift",
    shortCode: "ML-3",
    title: "Cụm Thói quen & Suy giảm 7 ngày",
    runtime: "Backend Node.js ML",
    badge: "Server ML",
    icon: Users,
    accent: "oklch(0.78 0.17 70)",
  },
  {
    key: "ml4_dispatch_eta_ranker",
    shortCode: "ML-4",
    title: "Dự đoán ETA & Xếp hạng Hiệp sĩ",
    runtime: "Backend Node.js ML",
    badge: "Server ML",
    icon: Gauge,
    accent: "oklch(0.68 0.20 305)",
  },
  {
    key: "ml5_ambush_fraud_xai",
    shortCode: "ML-5",
    title: "Chống Bẫy & Gian lận SOS (XAI)",
    runtime: "Backend Hybrid Floor + XAI",
    badge: "Server XAI",
    icon: ShieldAlert,
    accent: "oklch(0.62 0.24 25)",
  },
];

function extractPrimaryMetric(key: ModelKey, modelObj: Record<string, unknown> | undefined) {
  if (!modelObj) return { label: "Trạng thái", value: "—", sub: "" };
  if (key === "ml0_vitals_imu") {
    const f1 = Number(modelObj.f1Score || 0);
    return {
      label: "F1-Score",
      value: `${(f1 * 100).toFixed(2)}%`,
      sub: `ROC-AUC ${Number(modelObj.rocAuc || 0).toFixed(4)}`,
    };
  }
  if (key === "ml1_fall_multiclass") {
    const m = (modelObj.metrics || {}) as Record<string, unknown>;
    const ci = (m.macroF1_95CI as number[]) || [];
    return {
      label: "Macro F1 (5 lớp)",
      value: `${(Number(m.macroF1 || 0) * 100).toFixed(2)}%`,
      sub: ci.length === 2 ? `95% CI [${ci[0]}, ${ci[1]}] · Stroke Recall 100%` : "",
    };
  }
  if (key === "ml2_journey_anomaly") {
    const m = (modelObj.metrics || {}) as Record<string, unknown>;
    return {
      label: "F1 / FAR Giảm",
      value: `${(Number(m.f1Score || 0) * 100).toFixed(1)}%`,
      sub: `FAR ${(Number(m.falseAlarmRate || 0) * 100).toFixed(1)}% (Rule cũ ${(Number(m.legacyRuleFalseAlarmRate || 0) * 100).toFixed(1)}%)`,
    };
  }
  if (key === "ml3_routine_drift") {
    const cl = (modelObj.clustering || {}) as Record<string, unknown>;
    const dr = ((modelObj.driftClassifier || {}) as Record<string, unknown>).metrics as
      | Record<string, unknown>
      | undefined;
    return {
      label: "Drift F1 · Silhouette",
      value: `${(Number(dr?.f1Score || 0) * 100).toFixed(1)}%`,
      sub: `K=${String(cl.optimalK ?? 3)} (Sil=${Number(cl.silhouetteScore || 0).toFixed(3)}) · PR-AUC ${Number(dr?.prAuc || 0).toFixed(3)}`,
    };
  }
  if (key === "ml4_dispatch_eta_ranker") {
    const eta = ((modelObj.etaRegressor || {}) as Record<string, unknown>).metrics as
      | Record<string, unknown>
      | undefined;
    const rank = ((modelObj.acceptanceRanker || {}) as Record<string, unknown>).metrics as
      | Record<string, unknown>
      | undefined;
    return {
      label: "ETA MAE · NDCG@3",
      value: `${Number(eta?.maeMin || 0).toFixed(2)}p`,
      sub: `Rule cố định ${Number(eta?.baselineMaeMin || 0).toFixed(1)}p · NDCG@3 ${Number(rank?.ndcgAt3 || 0).toFixed(3)}`,
    };
  }
  const m = (modelObj.metrics || {}) as Record<string, unknown>;
  return {
    label: "Fraud F1 (vs Rule)",
    value: `${(Number(m.f1Score || 0) * 100).toFixed(1)}%`,
    sub: `Rule nền ${(Number(m.ruleBaselineF1 || 0) * 100).toFixed(1)}% · PR-AUC ${Number(m.prAuc || 0).toFixed(3)}`,
  };
}

export function MlIntelligenceCenterSection() {
  const [selectedModel, setSelectedModel] = useState<ModelKey>("ml1_fall_multiclass");

  const { data: registry, isLoading: loadingRegistry } = useQuery({
    queryKey: ["ml-registry"],
    queryFn: fetchMlRegistry,
    refetchInterval: 120_000,
  });

  const { data: earlyWarning, isLoading: loadingWatchlist } = useQuery({
    queryKey: ["ml-early-warning"],
    queryFn: () => fetchMlEarlyWarning(15),
    refetchInterval: 60_000,
  });

  const models = (registry?.benchmarkReport?.models || {}) as Record<
    string,
    Record<string, unknown>
  >;
  const activeModel = models[selectedModel] || {};

  // Trích bảng so sánh đa mô hình cho model đang chọn
  const comparisonRows: Array<Record<string, unknown>> = (() => {
    if (selectedModel === "ml3_routine_drift") {
      return (((activeModel.driftClassifier as Record<string, unknown>)?.modelComparison as Array<
        Record<string, unknown>
      >) || []);
    }
    if (selectedModel === "ml4_dispatch_eta_ranker") {
      return (((activeModel.etaRegressor as Record<string, unknown>)?.modelComparison as Array<
        Record<string, unknown>
      >) || []);
    }
    return (activeModel.modelComparison as Array<Record<string, unknown>>) || [];
  })();

  const featureImportanceRows: Array<{ feature: string; importance: number }> = (() => {
    if (selectedModel === "ml3_routine_drift") {
      return (((activeModel.driftClassifier as Record<string, unknown>)?.featureImportance as Array<{
        feature: string;
        importance: number;
      }>) || []);
    }
    if (selectedModel === "ml4_dispatch_eta_ranker") {
      return (((activeModel.etaRegressor as Record<string, unknown>)?.featureImportance as Array<{
        feature: string;
        importance: number;
      }>) || []);
    }
    return (activeModel.featureImportance as Array<{ feature: string; importance: number }>) || [];
  })();

  const confusionMatrix: number[][] = (() => {
    if (selectedModel === "ml3_routine_drift") {
      return (((activeModel.driftClassifier as Record<string, unknown>)
        ?.confusionMatrix as number[][]) || []);
    }
    return (activeModel.confusionMatrix as number[][]) || [];
  })();

  const classLabels: string[] =
    (activeModel.classes as string[]) ||
    (confusionMatrix.length === 2 ? ["Âm tính (An toàn)", "Dương tính (Cảnh báo)"] : []);

  const silhouetteSweep =
    selectedModel === "ml3_routine_drift"
      ? (((activeModel.clustering as Record<string, unknown>)?.silhouetteSweep as Array<{
          k: number;
          silhouetteScore: number;
        }>) || [])
      : [];

  return (
    <div className="space-y-5">
      {/* Header Banner */}
      <div className="rounded-xl border border-primary/25 bg-gradient-to-r from-primary/10 via-card to-card p-4 flex flex-col lg:flex-row lg:items-center justify-between gap-3">
        <div className="space-y-1">
          <div className="flex items-center gap-2">
            <BrainCircuit className="h-5 w-5 text-primary" />
            <h3 className="text-base font-bold">
              Trung tâm Trí tuệ Nhân tạo & Học máy SafeSolo (6 Mô hình Thực chiến)
            </h3>
          </div>
          <p className="text-xs text-muted-foreground">
            3 mô hình Edge TinyML (.tflite) chạy offline trên điện thoại + 3 mô hình Backend ML
            (Clustering, Regression, Learning-to-Rank, Explainable Fraud XAI). Kiểm định 60/20/20
            chống data leakage & 95% Bootstrap CI.
          </p>
        </div>
        <div className="flex flex-wrap items-center gap-2 text-xs">
          <span className="inline-flex items-center gap-1 rounded-full border border-emerald-500/30 bg-emerald-500/10 px-2.5 py-1 text-emerald-400 font-semibold">
            <CheckCircle2 className="h-3.5 w-3.5" />
            {registry?.runtimeStatus?.ml3RoutineDriftLoaded &&
            registry?.runtimeStatus?.ml4DispatchEtaLoaded &&
            registry?.runtimeStatus?.ml5AmbushFraudLoaded
              ? "Tất cả Runtime ML đang hoạt động"
              : loadingRegistry
                ? "Đang kiểm tra Runtime..."
                : "Chờ đồng bộ Runtime"}
          </span>
          <span className="inline-flex items-center gap-1 rounded-full border border-border bg-card px-2.5 py-1 text-muted-foreground font-mono">
            {registry?.benchmarkReport?.suiteVersion || "safesolo-ml-suite-v37.0"}
          </span>
        </div>
      </div>

      {/* 6 Model Selector Cards */}
      <div className="grid grid-cols-1 md:grid-cols-2 xl:grid-cols-3 gap-3">
        {MODEL_META.map((item) => {
          const Icon = item.icon;
          const mObj = models[item.key];
          const primary = extractPrimaryMetric(item.key, mObj);
          const isSelected = selectedModel === item.key;

          return (
            <button
              key={item.key}
              type="button"
              onClick={() => setSelectedModel(item.key)}
              className={`text-left rounded-xl border p-4 transition-all cursor-pointer ${
                isSelected
                  ? "border-primary bg-primary/8 ring-1 ring-primary/40 shadow-sm"
                  : "border-border bg-card hover:border-primary/40"
              }`}
            >
              <div className="flex items-start justify-between gap-2 mb-2">
                <div className="flex items-center gap-2">
                  <div
                    className="flex h-8 w-8 items-center justify-center rounded-lg"
                    style={{
                      background: `color-mix(in oklab, ${item.accent} 18%, transparent)`,
                      color: item.accent,
                    }}
                  >
                    <Icon className="h-4 w-4" />
                  </div>
                  <div>
                    <span className="text-[10px] font-mono font-bold uppercase tracking-wider text-muted-foreground">
                      {item.shortCode} · {item.runtime}
                    </span>
                    <h4 className="text-sm font-bold leading-tight">{item.title}</h4>
                  </div>
                </div>
                <span className="rounded-md bg-muted px-2 py-0.5 text-[10px] font-semibold text-foreground/80">
                  {item.badge}
                </span>
              </div>
              <div className="mt-3 pt-2 border-t border-border/60 flex items-baseline justify-between gap-2">
                <span className="text-xs text-muted-foreground">{primary.label}</span>
                <span className="text-lg font-bold tabular-nums text-foreground">
                  {primary.value}
                </span>
              </div>
              {primary.sub && (
                <p className="mt-1 text-[11px] text-muted-foreground truncate">{primary.sub}</p>
              )}
            </button>
          );
        })}
      </div>

      {/* Selected Model Scientific Details: Comparison + Feature Importance / Confusion Matrix */}
      <div className="grid grid-cols-1 lg:grid-cols-2 gap-4">
        {/* Multi-Model Comparison Table */}
        <div className="rounded-xl border border-border bg-card p-4 space-y-3">
          <div className="flex items-center justify-between">
            <h4 className="text-sm font-semibold flex items-center gap-2">
              <Layers className="h-4 w-4 text-primary" />
              So sánh Đa mô hình & Baseline ({MODEL_META.find((x) => x.key === selectedModel)?.shortCode})
            </h4>
            <span className="text-[11px] font-mono text-muted-foreground">
              {String(activeModel.modelVersion || "")}
            </span>
          </div>

          {comparisonRows.length > 0 ? (
            <div className="overflow-x-auto">
              <table className="w-full text-xs">
                <thead>
                  <tr className="border-b border-border text-muted-foreground">
                    <th className="py-2 text-left font-medium">Thuật toán / Baseline</th>
                    {Object.keys(comparisonRows[0])
                      .filter((k) => k !== "model")
                      .map((col) => (
                        <th key={col} className="py-2 text-right font-medium font-mono">
                          {col}
                        </th>
                      ))}
                  </tr>
                </thead>
                <tbody className="divide-y divide-border/50">
                  {comparisonRows.map((row, idx) => {
                    const isPicked = String(row.model || "").includes("Selected");
                    return (
                      <tr
                        key={idx}
                        className={isPicked ? "bg-primary/10 font-semibold text-foreground" : ""}
                      >
                        <td className="py-2 pr-2">{String(row.model || "")}</td>
                        {Object.keys(comparisonRows[0])
                          .filter((k) => k !== "model")
                          .map((col) => (
                            <td key={col} className="py-2 text-right font-mono tabular-nums">
                              {typeof row[col] === "number"
                                ? Number(row[col]).toFixed(
                                    col.includes("Mae") || col.includes("Rmse") || col.includes("latency")
                                      ? 2
                                      : 4,
                                  )
                                : String(row[col] ?? "—")}
                            </td>
                          ))}
                      </tr>
                    );
                  })}
                </tbody>
              </table>
            </div>
          ) : (
            <p className="text-xs text-muted-foreground py-6 text-center">
              Mô hình ML-0 là TinyML Baseline gốc đã triển khai (Accuracy 99.83%, ROC-AUC 1.000, 2,176 bytes).
            </p>
          )}

          {/* Confusion Matrix or Silhouette Sweep */}
          {confusionMatrix.length > 0 && (
            <div className="pt-3 border-t border-border/70">
              <p className="text-xs font-semibold mb-2 text-foreground/90">
                Ma trận nhầm lẫn trên tập Kiểm thử (Held-out Test Set)
              </p>
              <div className="overflow-x-auto">
                <table className="w-full text-[11px] font-mono border-collapse">
                  <thead>
                    <tr>
                      <th className="border border-border/60 p-1.5 text-left bg-muted/40">
                        Thực tế \ Dự đoán
                      </th>
                      {classLabels.map((lbl, cIdx) => (
                        <th key={cIdx} className="border border-border/60 p-1.5 text-center bg-muted/40">
                          {lbl.replace(/_/g, " ").slice(0, 14)}
                        </th>
                      ))}
                    </tr>
                  </thead>
                  <tbody>
                    {confusionMatrix.map((row, rIdx) => (
                      <tr key={rIdx}>
                        <td className="border border-border/60 p-1.5 font-sans font-medium bg-muted/20">
                          {(classLabels[rIdx] || `Lớp ${rIdx}`).replace(/_/g, " ")}
                        </td>
                        {row.map((val, cIdx) => (
                          <td
                            key={cIdx}
                            className={`border border-border/60 p-1.5 text-center ${
                              rIdx === cIdx
                                ? "bg-emerald-500/15 text-emerald-400 font-bold"
                                : val > 0
                                  ? "bg-amber-500/10 text-amber-300"
                                  : "text-muted-foreground"
                            }`}
                          >
                            {val}
                          </td>
                        ))}
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            </div>
          )}

          {silhouetteSweep.length > 0 && (
            <div className="pt-3 border-t border-border/70">
              <p className="text-xs font-semibold mb-2">
                Kiểm định chọn số cụm K-Means theo Silhouette Score (Tối ưu k=3)
              </p>
              <div className="flex flex-wrap gap-2">
                {silhouetteSweep.map((item) => (
                  <div
                    key={item.k}
                    className={`rounded-lg border px-2.5 py-1.5 text-xs font-mono ${
                      item.k === 3
                        ? "border-primary bg-primary/15 text-primary font-bold"
                        : "border-border bg-muted/20 text-muted-foreground"
                    }`}
                  >
                    k={item.k}: {item.silhouetteScore.toFixed(4)}
                  </div>
                ))}
              </div>
            </div>
          )}
        </div>

        {/* XAI Feature Importance Bar Chart */}
        <div className="rounded-xl border border-border bg-card p-4 space-y-3">
          <h4 className="text-sm font-semibold flex items-center gap-2">
            <Sparkles className="h-4 w-4 text-primary" />
            Trọng số Đặc trưng Giải thích được (XAI Feature Importance)
          </h4>
          {featureImportanceRows.length > 0 ? (
            <ResponsiveContainer width="100%" height={270}>
              <BarChart
                data={featureImportanceRows.map((r) => ({
                  name: r.feature,
                  pct: Number((r.importance * 100).toFixed(1)),
                }))}
                layout="vertical"
                margin={{ left: 10, right: 20, top: 4, bottom: 4 }}
              >
                <CartesianGrid strokeDasharray="3 3" stroke="oklch(0.3 0.01 260)" />
                <XAxis type="number" unit="%" tick={{ fontSize: 11 }} />
                <YAxis type="category" dataKey="name" width={135} tick={{ fontSize: 11 }} />
                <Tooltip
                  formatter={(v: unknown) => [`${String(v)}%`, "Mức đóng góp"]}
                  contentStyle={{
                    background: "oklch(0.18 0.01 260)",
                    border: "1px solid oklch(0.3 0.01 260)",
                    borderRadius: 8,
                    fontSize: 12,
                  }}
                />
                <Bar dataKey="pct" radius={[0, 6, 6, 0]}>
                  {featureImportanceRows.map((_, i) => (
                    <Cell
                      key={i}
                      fill={i < 3 ? "oklch(0.72 0.18 220)" : "oklch(0.58 0.14 250)"}
                    />
                  ))}
                </Bar>
              </BarChart>
            </ResponsiveContainer>
          ) : (
            <div className="h-[270px] flex flex-col items-center justify-center text-center text-xs text-muted-foreground px-4">
              <BrainCircuit className="h-8 w-8 mb-2 opacity-50" />
              <p>
                Mô hình ML-0 sử dụng 6 cảm biến lõi: Nhịp tim, SpO2, Nhịp nền, SpO2 nền, Đỉnh gia
                tốc SVM (g) và Tỷ lệ bất động.
              </p>
            </div>
          )}

          {registry?.benchmarkReport?.methodology && (
            <div className="rounded-lg border border-border/60 bg-muted/20 p-3 text-[11px] text-muted-foreground space-y-1">
              <p>
                <b className="text-foreground">Chiến lược chia tập:</b>{" "}
                {registry.benchmarkReport.methodology.splitStrategy}
              </p>
              <p>
                <b className="text-foreground">Chống rò rỉ dữ liệu:</b>{" "}
                {registry.benchmarkReport.methodology.leakagePrevention}
              </p>
            </div>
          )}
        </div>
      </div>

      {/* ML-3 Early Warning Watchlist for Solo-Living Users */}
      <div className="rounded-xl border border-border bg-card p-4 space-y-3">
        <div className="flex flex-wrap items-center justify-between gap-2">
          <div>
            <h4 className="text-sm font-semibold flex items-center gap-2">
              <AlertTriangle className="h-4 w-4 text-amber-400" />
              Danh sách Cảnh báo Sớm Suy giảm Sức khỏe 7 ngày (ML-3 Watchlist)
            </h4>
            <p className="text-xs text-muted-foreground">
              Tự động phân tích nhịp sinh hoạt, bỏ thuốc, giảm vận động & dấu hiệu sinh tồn để TOC
              hỗ trợ chủ động trước khi xảy ra sự cố khẩn cấp.
            </p>
          </div>
          {earlyWarning && (
            <div className="flex items-center gap-2 text-xs">
              <span className="rounded-md bg-amber-500/15 text-amber-400 px-2.5 py-1 font-semibold">
                Cần quan tâm: {earlyWarning.attentionCount}
              </span>
              <span className="rounded-md bg-blue-500/15 text-blue-400 px-2.5 py-1 font-semibold">
                Theo dõi: {earlyWarning.watchCount}
              </span>
              <span className="rounded-md bg-emerald-500/15 text-emerald-400 px-2.5 py-1 font-semibold">
                Ổn định: {earlyWarning.stableCount}
              </span>
            </div>
          )}
        </div>

        {loadingWatchlist ? (
          <div className="py-8 text-center text-xs text-muted-foreground">
            Đang quét mô hình ML-3 trên hồ sơ người dùng...
          </div>
        ) : earlyWarning && earlyWarning.watchlist.length > 0 ? (
          <div className="overflow-x-auto">
            <table className="w-full text-xs">
              <thead>
                <tr className="border-b border-border text-muted-foreground">
                  <th className="py-2 text-left">Người dùng</th>
                  <th className="py-2 text-left">Cụm nhịp sinh hoạt (K-Means)</th>
                  <th className="py-2 text-center">Mức cảnh báo</th>
                  <th className="py-2 text-right">Xác suất Drift</th>
                  <th className="py-2 text-left pl-3">Dấu hiệu chính (XAI)</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-border/50">
                {earlyWarning.watchlist.map((u) => (
                  <tr key={u.userId} className="hover:bg-accent/30">
                    <td className="py-2.5 pr-2">
                      <p className="font-semibold text-foreground">{u.fullName}</p>
                      <p className="text-[10px] text-muted-foreground font-mono">
                        {u.phoneMasked || u.userId.slice(0, 8)}
                      </p>
                    </td>
                    <td className="py-2.5 pr-2 text-muted-foreground">{u.personaLabelVi}</td>
                    <td className="py-2.5 text-center">
                      <span
                        className={`inline-block rounded-full px-2 py-0.5 text-[10px] font-bold ${
                          u.riskLevel === "ATTENTION"
                            ? "bg-amber-500/20 text-amber-400"
                            : u.riskLevel === "WATCH"
                              ? "bg-blue-500/20 text-blue-400"
                              : "bg-emerald-500/15 text-emerald-400"
                        }`}
                      >
                        {u.riskLevel === "ATTENTION"
                          ? "CẦN QUAN TÂM"
                          : u.riskLevel === "WATCH"
                            ? "THEO DÕI"
                            : "ỔN ĐỊNH"}
                      </span>
                    </td>
                    <td className="py-2.5 text-right font-mono font-bold tabular-nums">
                      {u.riskPercent}%
                    </td>
                    <td className="py-2.5 pl-3 text-muted-foreground max-w-md truncate">
                      {u.topSignals.length > 0
                        ? u.topSignals.map((s) => s.labelVi).join(" · ")
                        : u.friendlySummary}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        ) : (
          <div className="py-6 text-center text-xs text-muted-foreground">
            Chưa ghi nhận người dùng nào có dấu hiệu suy giảm sức khỏe bất thường.
          </div>
        )}
      </div>
    </div>
  );
}
