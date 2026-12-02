import { createFileRoute } from "@tanstack/react-router";
import { useEffect, useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import {
  Activity,
  Ambulance,
  Flame,
  Hospital,
  Layers,
  PlusCircle,
  ShieldAlert,
  Tag as TagIcon,
} from "lucide-react";
import { Topbar } from "@/components/Topbar";
import {
  autoBalanceMciEvacuationApi,
  declareMciApi,
  fetchMciIncidents,
  MciIncident,
  performStartTriageApi,
} from "@/lib/api";

export const Route = createFileRoute("/mci")({
  head: () => ({ meta: [{ title: "Điều phối Thảm họa Đa nạn nhân (START Triage) - SafeSolo TOC" }] }),
  component: MciCommandPage,
});

const START_BADGES: Record<string, string> = {
  RED: "bg-rose-500/20 text-rose-400 border-rose-500/40",
  YELLOW: "bg-amber-500/20 text-amber-400 border-amber-500/40",
  GREEN: "bg-emerald-500/20 text-emerald-400 border-emerald-500/40",
  BLACK: "bg-slate-700/60 text-slate-300 border-slate-500/40",
};

function MciCommandPage() {
  const qc = useQueryClient();
  const [selectedMciId, setSelectedMciId] = useState<string>("");
  const [title, setTitle] = useState("Cháy chung cư mini & Ngạt khói (START Test)");
  const [incidentType, setIncidentType] = useState("APARTMENT_FIRE");
  const [address, setAddress] = useState("120 Trần Hưng Đạo, Quận 1, TP.HCM");
  const [estimate, setEstimate] = useState(14);

  const [victimTagId, setVictimTagId] = useState("TAG-001");
  const [canWalk, setCanWalk] = useState(false);
  const [spontaneousBreathing, setSpontaneousBreathing] = useState(true);
  const [airwayRepositioned, setAirwayRepositioned] = useState(false);
  const [breathsAfterAirwayOpen, setBreathsAfterAirwayOpen] = useState(false);
  const [respiratoryRate, setRespiratoryRate] = useState(34);
  const [capillaryRefillSec, setCapillaryRefillSec] = useState(2.5);
  const [radialPulsePresent, setRadialPulsePresent] = useState(true);
  const [canFollowSimpleCommands, setCanFollowSimpleCommands] = useState(false);
  const [notice, setNotice] = useState<string | null>(null);

  const mciQuery = useQuery({
    queryKey: ["mci-incidents"],
    queryFn: fetchMciIncidents,
    refetchInterval: 8000,
  });

  const incidents = mciQuery.data?.data ?? [];
  useEffect(() => {
    if (!selectedMciId && incidents.length > 0) {
      setSelectedMciId(incidents[0]._id);
    }
  }, [incidents, selectedMciId]);

  const activeMci: MciIncident | undefined =
    incidents.find((m) => m._id === selectedMciId) || incidents[0];

  const declareMutation = useMutation({
    mutationFn: () =>
      declareMciApi({
        title,
        incidentType,
        address,
        initialVictimEstimate: Number(estimate) || 10,
      }),
    onSuccess: (res) => {
      setSelectedMciId(res.data._id);
      setNotice(`Đã ban bố thảm họa ${res.data.mciCode} (${res.data.mciLevel})`);
      void qc.invalidateQueries({ queryKey: ["mci-incidents"] });
    },
  });

  const triageMutation = useMutation({
    mutationFn: () => {
      if (!activeMci) throw new Error("Hãy ban bố hoặc chọn sự cố MCI trước.");
      return performStartTriageApi(activeMci._id, {
        victimTagId: victimTagId.trim() || `TAG-${Date.now().toString().slice(-3)}`,
        canWalk,
        spontaneousBreathing,
        airwayRepositioned,
        breathsAfterAirwayOpen,
        respiratoryRate: Number(respiratoryRate) || 20,
        capillaryRefillSec: Number(capillaryRefillSec) || 1.5,
        radialPulsePresent,
        canFollowSimpleCommands,
      });
    },
    onSuccess: (res) => {
      setNotice(`Đã gắn thẻ ${res.data.victimTagId}: [${res.data.triageCategory}] — ${res.data.triageRationale}`);
      setVictimTagId(`TAG-${String((activeMci?.victims?.length ?? 0) + 2).padStart(3, "0")}`);
      void qc.invalidateQueries({ queryKey: ["mci-incidents"] });
    },
  });

  const balanceMutation = useMutation({
    mutationFn: () => {
      if (!activeMci) throw new Error("Chưa chọn sự cố MCI.");
      return autoBalanceMciEvacuationApi(activeMci._id);
    },
    onSuccess: (res) => {
      setNotice(`Đã điều phối sơ tán cân bằng tải ${res.data.totalEvacuatedCount} nạn nhân về các BV Tuyến đầu 115!`);
      void qc.invalidateQueries({ queryKey: ["mci-incidents"] });
    },
  });

  return (
    <>
      <Topbar
        title="Điều phối Thảm họa Đa nạn nhân (MCI & START Triage)"
        subtitle="Phân loại nhanh RED / YELLOW / GREEN / BLACK và cân bằng tải chuyển viện 115"
      />
      <div className="space-y-4 p-4 md:p-6">
        {notice && (
          <div className="rounded-xl border border-emerald-500/40 bg-emerald-500/10 px-4 py-2.5 text-xs font-semibold text-emerald-300">
            {notice}
          </div>
        )}

        {/* Top: Ban bố & Danh sách sự cố thảm họa */}
        <div className="grid grid-cols-1 lg:grid-cols-12 gap-4">
          <div className="lg:col-span-5 rounded-xl border border-border bg-card p-4 space-y-3">
            <div className="flex items-center gap-2 text-xs font-bold uppercase tracking-wider text-rose-400">
              <Flame className="h-4 w-4" />
              Ban bố Tình trạng Thảm họa (MCI)
            </div>
            <div className="space-y-2 text-xs">
              <input
                data-testid="mci-title-input"
                value={title}
                onChange={(e) => setTitle(e.target.value)}
                placeholder="Tên sự cố thảm họa..."
                className="w-full rounded-lg border border-border bg-background/60 px-3 py-2 text-xs outline-none focus:border-rose-500"
              />
              <div className="grid grid-cols-2 gap-2">
                <select
                  value={incidentType}
                  onChange={(e) => setIncidentType(e.target.value)}
                  className="rounded-lg border border-border bg-background/60 px-2.5 py-2 text-xs outline-none"
                >
                  <option value="APARTMENT_FIRE">Cháy chung cư / Ngạt khói</option>
                  <option value="MULTI_VEHICLE_COLLISION">Tai nạn liên hoàn</option>
                  <option value="STRUCTURAL_COLLAPSE">Sập công trình</option>
                  <option value="CHEMICAL_LEAK">Rò rỉ hóa chất</option>
                </select>
                <input
                  type="number"
                  value={estimate}
                  onChange={(e) => setEstimate(Number(e.target.value))}
                  min={2}
                  placeholder="Số nạn nhân dự kiến"
                  className="rounded-lg border border-border bg-background/60 px-3 py-2 text-xs outline-none"
                />
              </div>
              <input
                value={address}
                onChange={(e) => setAddress(e.target.value)}
                placeholder="Địa chỉ hiện trường..."
                className="w-full rounded-lg border border-border bg-background/60 px-3 py-2 text-xs outline-none"
              />
              <button
                type="button"
                data-testid="declare-mci-btn"
                disabled={declareMutation.isPending}
                onClick={() => declareMutation.mutate()}
                className="w-full inline-flex items-center justify-center gap-1.5 rounded-lg bg-rose-600 px-3 py-2 text-xs font-bold text-white hover:bg-rose-500 cursor-pointer disabled:opacity-50"
              >
                <PlusCircle className="h-4 w-4" />
                {declareMutation.isPending ? "Đang ban bố..." : "Kích hoạt Báo động Thảm họa MCI"}
              </button>
            </div>
          </div>

          <div className="lg:col-span-7 rounded-xl border border-border bg-card p-4 space-y-3">
            <div className="flex items-center justify-between">
              <div className="flex items-center gap-2 text-xs font-bold uppercase tracking-wider text-sky-400">
                <Layers className="h-4 w-4" />
                Chiến dịch Thảm họa Đang Mở ({incidents.length})
              </div>
              {activeMci && (
                <button
                  type="button"
                  data-testid="balance-mci-btn"
                  disabled={balanceMutation.isPending || activeMci.victims.length === 0}
                  onClick={() => balanceMutation.mutate()}
                  className="inline-flex items-center gap-1.5 rounded-lg bg-emerald-600 px-3 py-1.5 text-xs font-bold text-white hover:bg-emerald-500 disabled:opacity-50 cursor-pointer"
                >
                  <Hospital className="h-3.5 w-3.5" />
                  Cân bằng tải Bệnh viện 115
                </button>
              )}
            </div>

            {incidents.length === 0 ? (
              <div className="rounded-lg border border-dashed border-border p-6 text-center text-xs text-muted-foreground">
                Chưa có sự cố thảm họa MCI nào được kích hoạt. Dùng bảng bên trái để ban bố diễn tập hoặc sự cố thật.
              </div>
            ) : (
              <div className="grid grid-cols-1 sm:grid-cols-2 gap-2 max-h-48 overflow-y-auto">
                {incidents.map((mci) => (
                  <button
                    key={mci._id}
                    type="button"
                    onClick={() => setSelectedMciId(mci._id)}
                    className={`rounded-xl border p-3 text-left transition cursor-pointer ${
                      activeMci?._id === mci._id
                        ? "border-sky-500 bg-sky-500/10"
                        : "border-border bg-background/40 hover:bg-accent/40"
                    }`}
                  >
                    <div className="flex items-center justify-between text-xs font-bold">
                      <span className="truncate">{mci.mciCode}</span>
                      <span className="text-[10px] font-mono text-amber-400">{mci.status}</span>
                    </div>
                    <div className="mt-1 text-xs font-semibold truncate text-foreground">{mci.title}</div>
                    <div className="mt-1.5 flex flex-wrap gap-1.5 text-[10px] font-mono">
                      <span className="text-rose-400">RED:{mci.casualtyTally.red}</span>
                      <span className="text-amber-400">YEL:{mci.casualtyTally.yellow}</span>
                      <span className="text-emerald-400">GRN:{mci.casualtyTally.green}</span>
                      <span className="text-slate-400">BLK:{mci.casualtyTally.black}</span>
                    </div>
                  </button>
                ))}
              </div>
            )}
          </div>
        </div>

        {/* Active MCI START Triage Board */}
        {activeMci && (
          <div className="grid grid-cols-1 lg:grid-cols-12 gap-4">
            <div className="lg:col-span-5 rounded-xl border border-border bg-card p-4 space-y-3">
              <div className="flex items-center gap-2 text-xs font-bold uppercase tracking-wider text-amber-400">
                <TagIcon className="h-4 w-4" />
                Gắn Thẻ Phân Loại Nhanh START Triage · {activeMci.mciCode}
              </div>

              <div className="space-y-2.5 text-xs">
                <div>
                  <label className="block text-[11px] text-muted-foreground mb-1">Mã thẻ nạn nhân</label>
                  <input
                    data-testid="start-tag-id-input"
                    value={victimTagId}
                    onChange={(e) => setVictimTagId(e.target.value)}
                    className="w-full rounded-lg border border-border bg-background/60 px-3 py-1.5 font-mono text-xs"
                  />
                </div>
                <label className="flex items-center justify-between rounded-lg border border-border bg-background/40 px-3 py-2 cursor-pointer">
                  <span>1. Tự đi lại được (Walking Wounded)</span>
                  <input type="checkbox" checked={canWalk} onChange={(e) => setCanWalk(e.target.checked)} />
                </label>
                <label className="flex items-center justify-between rounded-lg border border-border bg-background/40 px-3 py-2 cursor-pointer">
                  <span>2. Có tự thở (Spontaneous Breathing)</span>
                  <input type="checkbox" checked={spontaneousBreathing} onChange={(e) => setSpontaneousBreathing(e.target.checked)} />
                </label>
                {!spontaneousBreathing && (
                  <div className="grid grid-cols-2 gap-2">
                    <label className="flex items-center gap-2 rounded-lg border border-border bg-background/40 px-2.5 py-2 cursor-pointer">
                      <input type="checkbox" checked={airwayRepositioned} onChange={(e) => setAirwayRepositioned(e.target.checked)} />
                      <span className="text-[11px]">Đã mở đường thở</span>
                    </label>
                    <label className="flex items-center gap-2 rounded-lg border border-border bg-background/40 px-2.5 py-2 cursor-pointer">
                      <input type="checkbox" checked={breathsAfterAirwayOpen} onChange={(e) => setBreathsAfterAirwayOpen(e.target.checked)} />
                      <span className="text-[11px]">Thở lại sau mở</span>
                    </label>
                  </div>
                )}
                <div className="grid grid-cols-2 gap-2">
                  <div>
                    <label className="block text-[11px] text-muted-foreground mb-1">Nhịp thở (lần/phút)</label>
                    <input
                      type="number"
                      value={respiratoryRate}
                      onChange={(e) => setRespiratoryRate(Number(e.target.value))}
                      className="w-full rounded-lg border border-border bg-background/60 px-2.5 py-1.5 text-xs font-mono"
                    />
                  </div>
                  <div>
                    <label className="block text-[11px] text-muted-foreground mb-1">CRT mao mạch (giây)</label>
                    <input
                      type="number"
                      step="0.5"
                      value={capillaryRefillSec}
                      onChange={(e) => setCapillaryRefillSec(Number(e.target.value))}
                      className="w-full rounded-lg border border-border bg-background/60 px-2.5 py-1.5 text-xs font-mono"
                    />
                  </div>
                </div>
                <div className="grid grid-cols-2 gap-2">
                  <label className="flex items-center gap-2 rounded-lg border border-border bg-background/40 px-2.5 py-2 cursor-pointer">
                    <input type="checkbox" checked={radialPulsePresent} onChange={(e) => setRadialPulsePresent(e.target.checked)} />
                    <span className="text-[11px]">Bắt được mạch quay</span>
                  </label>
                  <label className="flex items-center gap-2 rounded-lg border border-border bg-background/40 px-2.5 py-2 cursor-pointer">
                    <input type="checkbox" checked={canFollowSimpleCommands} onChange={(e) => setCanFollowSimpleCommands(e.target.checked)} />
                    <span className="text-[11px]">Làm theo y lệnh</span>
                  </label>
                </div>

                <button
                  type="button"
                  data-testid="submit-start-triage-btn"
                  disabled={triageMutation.isPending}
                  onClick={() => triageMutation.mutate()}
                  className="w-full inline-flex items-center justify-center gap-1.5 rounded-lg bg-amber-600 px-3 py-2 text-xs font-bold text-white hover:bg-amber-500 cursor-pointer disabled:opacity-50"
                >
                  <Activity className="h-4 w-4" />
                  {triageMutation.isPending ? "Đang tính toán START..." : "Chấm điểm & Gắn Thẻ START"}
                </button>
              </div>
            </div>

            <div className="lg:col-span-7 rounded-xl border border-border bg-card p-4 space-y-3">
              <div className="grid grid-cols-4 gap-2 text-center">
                <div className="rounded-lg border border-rose-500/30 bg-rose-500/10 p-2">
                  <div className="text-[10px] font-bold text-rose-400">RED (P1)</div>
                  <div className="text-lg font-black text-rose-300">{activeMci.casualtyTally.red}</div>
                </div>
                <div className="rounded-lg border border-amber-500/30 bg-amber-500/10 p-2">
                  <div className="text-[10px] font-bold text-amber-400">YELLOW (P2)</div>
                  <div className="text-lg font-black text-amber-300">{activeMci.casualtyTally.yellow}</div>
                </div>
                <div className="rounded-lg border border-emerald-500/30 bg-emerald-500/10 p-2">
                  <div className="text-[10px] font-bold text-emerald-400">GREEN (P3)</div>
                  <div className="text-lg font-black text-emerald-300">{activeMci.casualtyTally.green}</div>
                </div>
                <div className="rounded-lg border border-slate-600/40 bg-slate-800/40 p-2">
                  <div className="text-[10px] font-bold text-slate-400">BLACK</div>
                  <div className="text-lg font-black text-slate-300">{activeMci.casualtyTally.black}</div>
                </div>
              </div>

              <div className="space-y-2 max-h-80 overflow-y-auto">
                {activeMci.victims.length === 0 ? (
                  <div className="rounded-lg border border-dashed border-border p-6 text-center text-xs text-muted-foreground">
                    Chưa có nạn nhân nào được gắn thẻ START trong chiến dịch này.
                  </div>
                ) : (
                  activeMci.victims.map((v, i) => (
                    <div key={`${v.victimTagId}-${i}`} className="rounded-xl border border-border bg-background/50 p-3 text-xs space-y-1">
                      <div className="flex items-center justify-between gap-2">
                        <div className="flex items-center gap-2 font-bold">
                          <span className="font-mono text-foreground">{v.victimTagId}</span>
                          <span className={`px-2 py-0.5 rounded-full text-[10px] font-bold border ${START_BADGES[v.triageCategory] || ""}`}>
                            {v.triageCategory}
                          </span>
                        </div>
                        {v.assignedHospital?.hospitalName ? (
                          <span className="inline-flex items-center gap-1 text-[11px] font-semibold text-sky-400">
                            <Ambulance className="h-3.5 w-3.5" />
                            {v.assignedHospital.hospitalName} ({v.assignedHospital.etaMinutes ?? 10}p)
                          </span>
                        ) : (
                          <span className="text-[10px] text-muted-foreground font-mono">CHỜ PHÂN BỔ XE 115</span>
                        )}
                      </div>
                      <p className="text-[11px] text-muted-foreground leading-relaxed">{v.triageRationale}</p>
                    </div>
                  ))
                )}
              </div>
            </div>
          </div>
        )}
      </div>
    </>
  );
}
