import { createFileRoute } from "@tanstack/react-router";
import { useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import {
  BatteryCharging,
  CheckCircle2,
  Coins,
  Download,
  Flame,
  HeartHandshake,
  MapPin,
  Medal,
  MessageSquare,
  Navigation,
  Phone,
  Radio,
  Search,
  Send,
  Shield,
  ShieldAlert,
  ShieldCheck,
  Sparkles,
  Star,
  Stethoscope,
  Volume2,
  X,
  Zap,
  Ban,
  PowerOff,
  RotateCcw,
} from "lucide-react";
import { Topbar } from "@/components/Topbar";
import { Tag } from "@/components/Badge";
import {
  fetchHeroFleet,
  disburseHeroBounty,
  sendHeroDirectMessage,
  updateHeroGovernanceApi,
  type HeroFleetItem,
  type HeroGovernanceAction,
} from "@/lib/api";
import { useTocRescueSocket } from "@/hooks/useTocRescueSocket";
import { exportWorkbook } from "@/lib/excel";

export const Route = createFileRoute("/heroes")({
  head: () => ({ meta: [{ title: "Quản trị Đội Hiệp sĩ & Quỹ Thưởng - SafeSolo Admin" }] }),
  component: HeroFleetPage,
});

function HeroFleetPage() {
  const queryClient = useQueryClient();
  const [search, setSearch] = useState("");
  const [statusFilter, setStatusFilter] = useState<string>("ALL");
  const [bountyModalHero, setBountyModalHero] = useState<HeroFleetItem | null>(null);
  const [bountyAmount, setBountyAmount] = useState(200000);
  const [bountyReason, setBountyReason] = useState("Hỗ trợ xăng xe & chi phí sơ cứu tại chỗ");

  // Direct Message & Dispatch modal
  const [dispatchModalHero, setDispatchModalHero] = useState<HeroFleetItem | null>(null);
  const [dispatchMessageInput, setDispatchMessageInput] = useState(
    "🚨 LỆNH KHẨN: Tiếp cận ngay hiện trường sự cố tại địa bàn, hỗ trợ sơ cứu và bảo vệ hiện trường!"
  );
  const [dispatchUrgency, setDispatchUrgency] = useState<"NORMAL" | "HIGH">("HIGH");

  // Nhóm 29: Modal Quản trị Quyền Hiệp sĩ (chỉ khóa quyền trực cứu hộ, KHÔNG khóa quyền gọi SOS của user)
  const [governanceHero, setGovernanceHero] = useState<HeroFleetItem | null>(null);
  const [governanceDays, setGovernanceDays] = useState(7);
  const [governanceReason, setGovernanceReason] = useState(
    "Tạm ngưng quyền trực Hiệp sĩ để xác minh phản ánh nghiệp vụ (không ảnh hưởng quyền SOS cá nhân)."
  );

  const [notice, setNotice] = useState<string | null>(null);

  useTocRescueSocket();

  const fleetQuery = useQuery({
    queryKey: ["hero-fleet"],
    queryFn: fetchHeroFleet,
    refetchInterval: 10000,
  });

  const bountyMutation = useMutation({
    mutationFn: ({ heroId, amount, reason }: { heroId: string; amount: number; reason: string }) =>
      disburseHeroBounty(heroId, amount, reason),
    onSuccess: (_, vars) => {
      setBountyModalHero(null);
      setNotice(`Đã giải ngân thành công ${vars.amount.toLocaleString("vi-VN")}đ và bắn thông báo Telegram tới Hiệp sĩ!`);
      setTimeout(() => setNotice(null), 4000);
      void queryClient.invalidateQueries({ queryKey: ["hero-fleet"] });
    },
  });

  const messageMutation = useMutation({
    mutationFn: ({ heroId, message, urgency }: { heroId: string; message: string; urgency: "NORMAL" | "HIGH" }) =>
      sendHeroDirectMessage(heroId, message, urgency),
    onSuccess: (res) => {
      setDispatchModalHero(null);
      setNotice(`Đã gửi lệnh điều động tác chiến tức thì qua Telegram tới ${res.data?.heroName || "Hiệp sĩ"}!`);
      setTimeout(() => setNotice(null), 4000);
    },
    onError: (err: any) => {
      setNotice(`Lỗi gửi tin: ${err.message}`);
    },
  });

  const governanceMutation = useMutation({
    mutationFn: ({
      heroId,
      action,
      reason,
      days,
    }: {
      heroId: string;
      action: HeroGovernanceAction;
      reason?: string;
      days?: number;
    }) => updateHeroGovernanceApi(heroId, { action, reason, days }),
    onSuccess: (res) => {
      setGovernanceHero(null);
      const label =
        res.data.action === "SUSPEND_HERO"
          ? "Đã tạm đình chỉ quyền Hiệp sĩ (user vẫn gọi SOS bình thường)"
          : res.data.action === "UNSUSPEND_HERO"
          ? "Đã khôi phục quyền Hiệp sĩ"
          : res.data.action === "FORCE_OFFLINE"
          ? "Đã ép tắt trạng thái trực chiến của Hiệp sĩ"
          : "Đã gỡ thời gian nghỉ hồi phục (Cooldown)";
      setNotice(`${label} · Đã ghi Audit Log TOC.`);
      setTimeout(() => setNotice(null), 5000);
      void queryClient.invalidateQueries({ queryKey: ["hero-fleet"] });
      void queryClient.invalidateQueries({ queryKey: ["hero-radar"] });
    },
    onError: (err: Error) => {
      setNotice(`Lỗi quản trị Hiệp sĩ: ${err.message}`);
    },
  });

  const data = fleetQuery.data?.data;
  const fleet = data?.fleet ?? [];
  const stats = data?.stats;
  const inventory = data?.safeHavensInventory ?? [];

  const filteredFleet = fleet.filter((hero) => {
    const matchesSearch =
      hero.name.toLowerCase().includes(search.toLowerCase()) ||
      hero.phone.toLowerCase().includes(search.toLowerCase()) ||
      hero.zone.toLowerCase().includes(search.toLowerCase());
    const matchesStatus = statusFilter === "ALL" || hero.status === statusFilter;
    return matchesSearch && matchesStatus;
  });

  const handleExport = () => {
    exportWorkbook("safesolo-hero-fleet-report.xlsx", [
      {
        name: "Lực lượng Hiệp sĩ",
        rows: fleet.map((h) => ({
          "Họ và tên": h.name,
          SĐT: h.phone,
          "Điểm tin cậy": h.trustScore,
          "Số ca cứu hộ": h.rescuesCount,
          "Trạng thái": h.status,
          "Khu vực tuần tra": h.zone,
          "Thời gian tiếp cận (ETA)": h.responseEta,
          "Pin thiết bị (%)": h.battery,
          "Trang bị mang theo": h.equippedGear.join(", "),
        })),
      },
      {
        name: "Kho trang thiết bị Trạm An Toàn",
        rows: inventory.map((inv) => ({
          "Trạm an toàn": inv.name,
          "Máy sốc tim AED": inv.aedStatus,
          "Bình oxy": inv.oxygenStatus,
          "Hộp sơ cứu": inv.firstAidKit,
        })),
      },
    ]);
  };

  return (
    <>
      <Topbar
        title="Quản Trị Lực Lượng Hiệp Sĩ & Quỹ Cứu Trợ (Hero Fleet & Logistics)"
        subtitle="Phân công trực chiến, gửi lệnh tác chiến qua Telegram và giải ngân trợ cấp y tế"
      />
      <div className="space-y-4 p-4 pb-16">
        {/* Notice Toast */}
        {notice && (
          <div className="flex items-center gap-2 rounded-xl border border-emerald-500/40 bg-emerald-950/40 p-3 text-xs font-semibold text-emerald-300 backdrop-blur animate-in fade-in slide-in-from-top-2">
            <CheckCircle2 className="h-4 w-4 text-emerald-400 shrink-0" />
            <span>{notice}</span>
          </div>
        )}

        {/* Live Telegram Duty Banner */}
        <div className="rounded-xl border border-primary/30 bg-gradient-to-r from-primary/10 via-card to-card p-3.5 shadow-sm flex flex-col md:flex-row items-start md:items-center justify-between gap-3 text-xs">
          <div className="flex items-center gap-3">
            <div className="p-2.5 rounded-xl bg-primary/20 text-primary shrink-0">
              <Radio className="h-5 w-5 animate-pulse" />
            </div>
            <div>
              <div className="flex items-center gap-2">
                <span className="font-bold text-foreground">Kênh Điều Động & Trực Chiến Telegram Thời Gian Thực</span>
                <span className="px-2 py-0.5 rounded-full text-[10px] font-semibold bg-emerald-500/15 text-emerald-400 border border-emerald-500/30">
                  @SFESOLOBot Connected
                </span>
              </div>
              <p className="text-[11px] text-muted-foreground mt-0.5">
                Hiệp sĩ tại hiện trường nhận lệnh tác chiến, bấm nhận ca và báo cáo hoàn tất trực tiếp qua bot Telegram. Admin có thể gửi chỉ đạo điều động khẩn cấp trực tiếp từ bàn chỉ huy.
              </p>
            </div>
          </div>
          <div className="flex items-center gap-2 shrink-0">
            <span className="text-[11px] font-mono px-2.5 py-1 rounded bg-muted/60 text-muted-foreground border border-border">
              Phản ứng nhanh &lt; 3 phút
            </span>
          </div>
        </div>

        {/* 1. Fleet Metric Cards Grid */}
        <div className="grid grid-cols-2 gap-3 sm:grid-cols-3 lg:grid-cols-6">
          <div className="rounded-xl border border-border bg-card p-3 shadow-sm">
            <div className="text-[11px] font-medium text-muted-foreground">Tổng Hiệp sĩ chính thức</div>
            <div className="mt-1 text-2xl font-bold">{stats?.totalHeroes ?? 0}</div>
            <div className="text-[10px] text-muted-foreground mt-0.5">Đã xác minh KYC CCCD</div>
          </div>

          <div className="rounded-xl border border-emerald-500/30 bg-emerald-950/15 p-3 shadow-sm">
            <div className="text-[11px] font-medium text-emerald-400">Trực chiến sẵn sàng</div>
            <div className="mt-1 text-2xl font-bold text-emerald-400">{stats?.onDutyCount ?? 0}</div>
            <div className="text-[10px] text-muted-foreground mt-0.5">Bán kính tiếp cận &lt;1km</div>
          </div>

          <div className="rounded-xl border border-amber-500/30 bg-amber-950/15 p-3 shadow-sm">
            <div className="text-[11px] font-medium text-amber-400">Đang làm nhiệm vụ</div>
            <div className="mt-1 text-2xl font-bold text-amber-400">{stats?.onMissionCount ?? 0}</div>
            <div className="text-[10px] text-muted-foreground mt-0.5">Hỗ trợ nạn nhân tại chỗ</div>
          </div>

          <div className="rounded-xl border border-sky-500/30 bg-sky-950/15 p-3 shadow-sm">
            <div className="text-[11px] font-medium text-sky-400">Ca cứu hộ hoàn tất</div>
            <div className="mt-1 text-2xl font-bold text-sky-400">{stats?.totalRescuesThisMonth ?? 0}</div>
            <div className="text-[10px] text-muted-foreground mt-0.5">Ghi nhận thực từ MongoDB</div>
          </div>

          <div className="rounded-xl border border-rose-500/30 bg-rose-950/15 p-3 shadow-sm">
            <div className="text-[11px] font-medium text-rose-400">Đang tạm đình chỉ</div>
            <div className="mt-1 text-2xl font-bold text-rose-400 font-mono">{stats?.suspendedCount ?? 0}</div>
            <div className="text-[10px] text-muted-foreground mt-0.5">Quyền SOS cá nhân giữ nguyên</div>
          </div>

          <div className="rounded-xl border border-amber-500/30 bg-amber-950/15 p-3 shadow-sm">
            <div className="text-[11px] font-medium text-amber-400">Quỹ hỗ trợ cứu trợ</div>
            <div className="mt-1 text-lg font-bold font-mono text-amber-300">
              {(stats?.bountyFundPoolVND ?? 0).toLocaleString("vi-VN")}đ
            </div>
            <div className="text-[10px] text-muted-foreground mt-0.5">Đã giải ngân: {(stats?.bountyDisbursedThisMonthVND ?? 0).toLocaleString("vi-VN")}đ</div>
          </div>
        </div>

        {/* 2. Control Bar */}
        <div className="flex flex-wrap items-center justify-between gap-3 rounded-xl border border-border bg-card p-3 shadow-sm">
          <div className="flex flex-wrap items-center gap-2">
            <div className="relative w-64">
              <Search className="absolute left-2.5 top-2.5 h-3.5 w-3.5 text-muted-foreground" />
              <input
                type="text"
                value={search}
                onChange={(e) => setSearch(e.target.value)}
                placeholder="Tìm hiệp sĩ, số điện thoại, khu vực..."
                className="h-8 w-full rounded-md border border-border bg-background pl-8 pr-3 text-xs outline-none focus:border-primary"
              />
            </div>
            <select
              value={statusFilter}
              onChange={(e) => setStatusFilter(e.target.value)}
              className="h-8 rounded-md border border-border bg-background px-2.5 text-xs outline-none"
            >
              <option value="ALL">Tất cả trạng thái trực</option>
              <option value="ON_DUTY">Đang trực chiến (On-Duty)</option>
              <option value="ON_MISSION">Đang cứu hộ (On-Mission)</option>
              <option value="COOLING_DOWN">Đang nghỉ hồi phục tâm lý (Cooldown)</option>
              <option value="OFF_DUTY">Đang ngoại tuyến (Off-Duty)</option>
              <option value="SUSPENDED">Đang tạm đình chỉ quyền Hiệp sĩ</option>
            </select>
          </div>

          <button
            onClick={handleExport}
            className="inline-flex items-center gap-1.5 rounded-lg border border-border bg-background px-3 py-1.5 text-xs font-semibold hover:bg-accent transition"
          >
            <Download className="h-3.5 w-3.5" /> Xuất Báo Cáo Hậu Cần
          </button>
        </div>

        {/* 3. Hero Fleet Cards Grid */}
        <div className="grid grid-cols-1 gap-4 md:grid-cols-2 xl:grid-cols-3">
          {filteredFleet.map((hero) => {
            const isOnMission = hero.status === "ON_MISSION";
            const isCoolingDown = hero.status === "COOLING_DOWN";
            const isSuspended = hero.status === "SUSPENDED" || Boolean(hero.isSuspended);
            const isOffDuty = hero.status === "OFF_DUTY";

            return (
              <div
                key={hero.id}
                className={`rounded-2xl border p-4 shadow-sm transition hover:border-primary/40 ${
                  isSuspended
                    ? "border-rose-500/50 bg-gradient-to-b from-rose-950/25 to-card"
                    : isOnMission
                    ? "border-amber-500/50 bg-gradient-to-b from-amber-950/15 to-card"
                    : isCoolingDown
                    ? "border-purple-500/45 bg-gradient-to-b from-purple-950/20 to-card"
                    : isOffDuty
                    ? "border-border/70 bg-card/70 opacity-85"
                    : "border-border bg-card"
                }`}
              >
                {/* Header Row */}
                <div className="flex items-center justify-between gap-2 border-b border-border/50 pb-2.5">
                  <div className="flex items-center gap-2">
                    <div className="flex h-8 w-8 items-center justify-center rounded-full bg-emerald-600 text-white font-bold text-xs shadow">
                      {hero.name.charAt(0)}
                    </div>
                    <div>
                      <h4 className="text-sm font-bold text-foreground leading-tight flex items-center gap-1">
                        {hero.name}
                        <ShieldCheck className="h-3.5 w-3.5 text-emerald-400" />
                      </h4>
                      <div className="text-[10px] text-muted-foreground font-mono flex items-center gap-2">
                        <span>{hero.phone}</span>
                        <span>·</span>
                        <span className="text-amber-400 font-bold flex items-center gap-0.5">
                          <Star className="h-3 w-3 fill-amber-400" /> {hero.trustScore}
                        </span>
                      </div>
                    </div>
                  </div>

                  <span
                    className={`rounded-full px-2 py-0.5 text-[10px] font-bold ${
                      isSuspended
                        ? "bg-rose-500/20 text-rose-300 border border-rose-500/40"
                        : isOnMission
                        ? "bg-amber-500/20 text-amber-400 border border-amber-500/30 animate-pulse"
                        : isCoolingDown
                        ? "bg-purple-500/20 text-purple-300 border border-purple-500/40"
                        : isOffDuty
                        ? "bg-slate-700/40 text-slate-300 border border-slate-600/40"
                        : "bg-emerald-500/10 text-emerald-400 border border-emerald-500/20"
                    }`}
                  >
                    {isSuspended
                      ? "🚫 TẠM ĐÌNH CHỈ"
                      : isOnMission
                      ? "ĐANG CỨU HỘ"
                      : isCoolingDown
                      ? "🧘 NGHỈ HỒI PHỤC"
                      : isOffDuty
                      ? "NGOẠI TUYẾN"
                      : "TRỰC CHIẾN SẴN SÀNG"}
                  </span>
                </div>
                {isSuspended && (
                  <div className="mt-2 rounded-lg border border-rose-500/35 bg-rose-950/30 px-2.5 py-1.5 text-[10.5px] text-rose-200">
                    <strong>Đình chỉ đến:</strong>{" "}
                    {hero.heroSuspendedUntil ? new Date(hero.heroSuspendedUntil).toLocaleDateString("vi-VN") : "Chờ xét"} ·{" "}
                    {hero.heroSuspensionReason || "Tạm khóa quyền trực Hiệp sĩ"} (Strikes: {hero.heroStrikes ?? 0})
                  </div>
                )}
                {isCoolingDown && hero.heroCooldownReason && (
                  <div className="mt-2 rounded-lg border border-purple-500/30 bg-purple-950/25 px-2.5 py-1.5 text-[10.5px] text-purple-200">
                    {hero.heroCooldownReason}
                  </div>
                )}

                {/* Details */}
                <div className="mt-3 space-y-2 text-xs">
                  <div className="flex items-center justify-between text-[11px]">
                    <span className="text-muted-foreground flex items-center gap-1">
                      <MapPin className="h-3 w-3 text-rose-400" /> Địa bàn:
                    </span>
                    <strong className="text-foreground">{hero.zone}</strong>
                  </div>

                  <div className="flex items-center justify-between text-[11px]">
                    <span className="text-muted-foreground flex items-center gap-1">
                      <Medal className="h-3 w-3 text-sky-400" /> Thành tích cứu hộ:
                    </span>
                    <strong className="text-foreground">{hero.rescuesCount} ca thành công</strong>
                  </div>

                  <div className="flex items-center justify-between text-[11px]">
                    <span className="text-muted-foreground flex items-center gap-1">
                      <BatteryCharging className="h-3 w-3 text-emerald-400" /> Pin thiết bị:
                    </span>
                    <span className="font-mono text-emerald-400 font-semibold">{hero.battery}% · ETA {hero.responseEta}</span>
                  </div>

                  {/* Equipped Gear Chips */}
                  <div className="pt-1">
                    <div className="text-[10px] text-muted-foreground font-semibold mb-1">Trang bị sẵn sàng:</div>
                    <div className="flex flex-wrap gap-1">
                      {hero.equippedGear.map((gear, i) => (
                        <span
                          key={i}
                          className="rounded bg-background border border-border px-1.5 py-0.5 text-[9px] text-muted-foreground"
                        >
                          {gear}
                        </span>
                      ))}
                    </div>
                  </div>
                </div>

                {/* Action Buttons: Message, Governance, HeroShield & Disburse Bounty */}
                <div className="mt-3.5 border-t border-border/50 pt-2.5 flex flex-wrap items-center justify-between gap-1.5">
                  <div className="flex items-center gap-1.5">
                    <button
                      onClick={() => setDispatchModalHero(hero)}
                      className="inline-flex items-center gap-1 rounded-lg border border-primary/40 bg-primary/10 px-2.5 py-1 text-xs font-semibold text-primary hover:bg-primary/20 transition shadow-sm"
                      title="Gửi lệnh điều động trực tiếp tới Telegram của Hiệp sĩ"
                    >
                      <Send className="h-3 w-3" /> Điều Động
                    </button>
                    <button
                      onClick={() => setGovernanceHero(hero)}
                      className="inline-flex items-center gap-1 rounded-lg border border-rose-500/35 bg-rose-500/10 px-2 py-1 text-xs font-semibold text-rose-300 hover:bg-rose-500/20 transition"
                      title="Quản trị riêng quyền Hiệp sĩ (Đình chỉ / Ép tắt trực / Gỡ Cooldown)"
                    >
                      <Ban className="h-3 w-3" /> Quản trị
                    </button>
                  </div>

                  <div className="flex items-center gap-1.5 shrink-0">
                    <a
                      href={`/heroshield`}
                      className="inline-flex items-center gap-1 rounded-lg border border-border bg-background px-2 py-1 text-xs font-semibold text-muted-foreground hover:text-foreground hover:bg-muted transition"
                    >
                      <ShieldCheck className="h-3 w-3 text-blue-400" /> HeroShield
                    </a>
                    <button
                      onClick={() => setBountyModalHero(hero)}
                      className="inline-flex items-center gap-1 rounded-lg bg-emerald-600/90 px-2.5 py-1 text-xs font-bold text-white hover:bg-emerald-500 transition shadow"
                    >
                      <Coins className="h-3 w-3" /> Trợ Cấp
                    </button>
                  </div>
                </div>
              </div>
            );
          })}
        </div>

        {/* 4. Safe Havens Logistics & Emergency Medical Equipment Table */}
        <div className="rounded-xl border border-border bg-card shadow-sm overflow-hidden mt-6">
          <div className="border-b border-border p-3">
            <h3 className="text-sm font-bold text-foreground flex items-center gap-2">
              <Stethoscope className="h-4 w-4 text-rose-400" />
              Kiểm Định Hậu Cần & Trang Thiết Bị Y Tế Tại Trạm An Toàn (Safe Havens Logistics)
            </h3>
            <p className="text-[11px] text-muted-foreground">
              Theo dõi tình trạng máy sốc tim ngoài lồng ngực tự động (AED), bình oxy và túi sơ cứu đa năng
            </p>
          </div>

          <div className="overflow-x-auto">
            <table className="w-full text-left text-xs">
              <thead className="border-b border-border bg-muted/40 font-semibold text-muted-foreground">
                <tr>
                  <th className="p-3">Điểm Trạm An Toàn</th>
                  <th className="p-3">Máy sốc tim AED tự động</th>
                  <th className="p-3">Bình Oxy Y Tế</th>
                  <th className="p-3">Túi / Hộp sơ cứu hiện trường</th>
                  <th className="p-3">Tình trạng kiểm định</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-border/60">
                {inventory.map((inv, idx) => (
                  <tr key={idx} className="hover:bg-accent/30 transition">
                    <td className="p-3 font-semibold text-foreground flex items-center gap-2">
                      <div className="h-2 w-2 rounded-full bg-emerald-500" />
                      {inv.name}
                    </td>
                    <td className="p-3 font-mono font-semibold text-sky-400">{inv.aedStatus}</td>
                    <td className="p-3 font-mono text-muted-foreground">{inv.oxygenStatus}</td>
                    <td className="p-3 text-foreground/90">{inv.firstAidKit}</td>
                    <td className="p-3">
                      <span className="rounded bg-emerald-500/10 text-emerald-400 border border-emerald-500/20 px-2 py-0.5 text-[10px] font-bold">
                        ĐÃ KIỂM ĐỊNH ĐẠT CHUẨN
                      </span>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </div>

        {/* 5. Direct Dispatch Message Modal */}
        {dispatchModalHero && (
          <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/70 p-4 backdrop-blur-sm">
            <div className="w-full max-w-lg rounded-2xl border border-primary/40 bg-card p-6 shadow-2xl space-y-4 animate-in zoom-in-95">
              <div className="flex items-center justify-between border-b border-border/60 pb-3">
                <div className="flex items-center gap-2 text-primary font-bold text-sm">
                  <Send className="h-4 w-4" /> Bắn Lệnh Điều Động Tác Chiến Telegram
                </div>
                <button onClick={() => setDispatchModalHero(null)} className="rounded p-1 text-muted-foreground hover:bg-accent">
                  <X className="h-4 w-4" />
                </button>
              </div>

              <div className="space-y-3 text-xs">
                <div className="rounded-xl bg-muted/40 p-3 border border-border/60 flex items-center justify-between">
                  <div>
                    <div className="font-bold text-foreground text-sm">{dispatchModalHero.name}</div>
                    <div className="text-muted-foreground text-[11px]">{dispatchModalHero.phone} · Địa bàn: {dispatchModalHero.zone}</div>
                  </div>
                  <span className="text-[10px] px-2 py-0.5 rounded bg-primary/10 text-primary font-mono font-semibold">
                    Telegram: @SFESOLOBot
                  </span>
                </div>

                <div>
                  <label className="font-semibold block mb-1">Mức độ khẩn cấp tác chiến</label>
                  <select
                    value={dispatchUrgency}
                    onChange={(e) => setDispatchUrgency(e.target.value as "NORMAL" | "HIGH")}
                    className="w-full h-8 rounded-lg border border-border bg-background px-3 text-xs font-semibold"
                  >
                    <option value="HIGH">🚨 KHẨN CẤP (Báo động tức thì P1/P2)</option>
                    <option value="NORMAL">📢 THÔNG BÁO ĐIỀU ĐỘNG TIÊU CHUẨN</option>
                  </select>
                </div>

                <div>
                  <label className="font-semibold block mb-1">Lệnh mẫu nhanh:</label>
                  <div className="space-y-1">
                    {[
                      "🚨 LỆNH KHẨN: Tiếp cận ngay hiện trường vụ tai nạn giao thông tại địa bàn, hỗ trợ cố định nẹp cổ và băng ép cầm máu!",
                      "🚑 HỖ TRỢ AED: Ghé Trạm SafePoint gần nhất lấy máy sốc tim mang đến nhà nạn nhân đang ngừng tuần hoàn!",
                      "🩸 SAFEBLOOD STAT: Di chuyển khẩn cấp tới Bệnh viện Chợ Rẫy tiếp nhận ca hiến máu cấp cứu (Luồng Fast-Track)!",
                      "🧭 ĐIỀU ĐỘNG: Hộ tống người già neo đơn đi lạc về nhà an toàn.",
                    ].map((preset, idx) => (
                      <button
                        key={idx}
                        type="button"
                        onClick={() => setDispatchMessageInput(preset)}
                        className="w-full text-left p-1.5 rounded border border-border/60 hover:bg-muted/50 text-[11px] text-muted-foreground hover:text-foreground transition truncate"
                      >
                        • {preset}
                      </button>
                    ))}
                  </div>
                </div>

                <div>
                  <label className="font-semibold block mb-1">Nội dung chỉ đạo chi tiết:</label>
                  <textarea
                    rows={3}
                    value={dispatchMessageInput}
                    onChange={(e) => setDispatchMessageInput(e.target.value)}
                    className="w-full rounded-lg border border-border bg-background p-2 text-xs focus:outline-none focus:ring-1 focus:ring-primary"
                  />
                </div>
              </div>

              <div className="flex items-center justify-end gap-2 border-t border-border/60 pt-3">
                <button
                  onClick={() => setDispatchModalHero(null)}
                  className="rounded-lg px-3 py-1.5 text-xs font-semibold hover:bg-accent transition"
                >
                  Hủy
                </button>
                <button
                  onClick={() =>
                    messageMutation.mutate({
                      heroId: dispatchModalHero.id,
                      message: dispatchMessageInput,
                      urgency: dispatchUrgency,
                    })
                  }
                  disabled={messageMutation.isPending}
                  className="rounded-lg bg-primary px-4 py-1.5 text-xs font-bold text-primary-foreground shadow hover:bg-primary/90 disabled:opacity-50 transition flex items-center gap-1.5"
                >
                  <Send className="h-3.5 w-3.5" />
                  {messageMutation.isPending ? "Đang phát lệnh..." : "Bắn Lệnh Telegram"}
                </button>
              </div>
            </div>
          </div>
        )}

        {/* 6. Bounty Disbursement Modal */}
        {bountyModalHero && (
          <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/70 p-4 backdrop-blur-sm">
            <div className="w-full max-w-md rounded-2xl border border-border bg-card p-6 shadow-2xl space-y-4 animate-in zoom-in-95">
              <div className="flex items-center justify-between border-b border-border/60 pb-3">
                <div className="flex items-center gap-2 text-emerald-400 font-bold text-sm">
                  <Coins className="h-4 w-4" /> Giải Ngân Quỹ Cứu Hộ Cho Hiệp Sĩ
                </div>
                <button onClick={() => setBountyModalHero(null)} className="rounded p-1 text-muted-foreground hover:bg-accent">
                  <X className="h-4 w-4" />
                </button>
              </div>

              <div className="space-y-3 text-xs">
                <div className="rounded-xl bg-muted/40 p-3 border border-border/60">
                  <div className="font-bold text-foreground text-sm">{bountyModalHero.name}</div>
                  <div className="text-muted-foreground text-[11px]">{bountyModalHero.phone} · Địa bàn: {bountyModalHero.zone}</div>
                </div>

                <div>
                  <label className="font-semibold block mb-1">Mức hỗ trợ đề xuất (VNĐ)</label>
                  <select
                    value={bountyAmount}
                    onChange={(e) => setBountyAmount(Number(e.target.value))}
                    className="w-full h-9 rounded-lg border border-border bg-background px-3 outline-none font-mono font-bold text-foreground"
                  >
                    <option value={100000}>100.000 VNĐ (Hỗ trợ xăng xe tuần tra đêm)</option>
                    <option value={200000}>200.000 VNĐ (Hỗ trợ xăng xe + sơ cứu nạn nhân tại chỗ)</option>
                    <option value={500000}>500.000 VNĐ (Khen thưởng ca cứu hộ hiểm nghèo xuất sắc)</option>
                    <option value={1000000}>1.000.000 VNĐ (Trang cấp trọn bộ đồ sơ cứu cao cấp)</option>
                  </select>
                </div>

                <div>
                  <label className="font-semibold block mb-1">Lý do giải ngân & Ghi chú kiểm toán</label>
                  <input
                    type="text"
                    value={bountyReason}
                    onChange={(e) => setBountyReason(e.target.value)}
                    className="w-full h-8 rounded-lg border border-border bg-background px-3 outline-none focus:border-primary"
                  />
                </div>
              </div>

              <div className="flex items-center justify-end gap-2 border-t border-border/60 pt-3">
                <button
                  onClick={() => setBountyModalHero(null)}
                  className="rounded-lg px-3 py-1.5 text-xs font-semibold hover:bg-accent transition"
                >
                  Hủy
                </button>
                <button
                  onClick={() =>
                    bountyMutation.mutate({
                      heroId: bountyModalHero.id,
                      amount: bountyAmount,
                      reason: bountyReason,
                    })
                  }
                  disabled={bountyMutation.isPending}
                  className="rounded-lg bg-emerald-600 px-4 py-1.5 text-xs font-bold text-white shadow hover:bg-emerald-500 disabled:opacity-50 transition"
                >
                  Xác Nhận Chuyển Khoản Trợ Cấp
                </button>
              </div>
            </div>
          </div>
        )}
        {/* 7. Hero Governance Modal (Nhóm 29: Chỉ khóa quyền Hiệp sĩ, giữ nguyên quyền SOS của User) */}
        {governanceHero && (
          <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/75 p-4 backdrop-blur-sm">
            <div className="w-full max-w-md rounded-2xl border border-rose-500/40 bg-card p-6 shadow-2xl space-y-4">
              <div className="flex items-center justify-between border-b border-border/60 pb-3">
                <div className="flex items-center gap-2 text-rose-400 font-bold text-sm">
                  <ShieldAlert className="h-4 w-4" /> Quản Trị Quyền Hiệp Sĩ (Hero-Only)
                </div>
                <button
                  onClick={() => setGovernanceHero(null)}
                  className="rounded p-1 text-muted-foreground hover:bg-accent"
                >
                  <X className="h-4 w-4" />
                </button>
              </div>

              <div className="space-y-3 text-xs">
                <div className="rounded-xl bg-muted/40 p-3 border border-border/60">
                  <div className="font-bold text-foreground text-sm">{governanceHero.name}</div>
                  <div className="text-muted-foreground text-[11px]">
                    Trạng thái: <strong>{governanceHero.status}</strong> · Strikes: {governanceHero.heroStrikes ?? 0}
                  </div>
                  <div className="text-[10.5px] text-emerald-400 mt-1">
                    ⚖️ Nguyên tắc cứu sinh: Đình chỉ quyền Hiệp sĩ KHÔNG BAO GIỜ khóa tài khoản hoặc chặn quyền gọi SOS/115 cá nhân của người dùng.
                  </div>
                </div>

                <div>
                  <label className="font-semibold block mb-1">Số ngày tạm đình chỉ quyền trực</label>
                  <select
                    value={governanceDays}
                    onChange={(e) => setGovernanceDays(Number(e.target.value))}
                    className="w-full h-8 rounded-lg border border-border bg-background px-3 text-xs font-semibold"
                  >
                    <option value={3}>3 ngày (Cảnh cáo nhẹ)</option>
                    <option value={7}>7 ngày (Xác minh sự cố / Phản ánh)</option>
                    <option value={30}>30 ngày (Vi phạm quy chuẩn sơ cứu)</option>
                    <option value={90}>90 ngày (Đình chỉ dài hạn)</option>
                  </select>
                </div>

                <div>
                  <label className="font-semibold block mb-1">Lý do kỷ luật / Audit Log</label>
                  <textarea
                    rows={2}
                    value={governanceReason}
                    onChange={(e) => setGovernanceReason(e.target.value)}
                    className="w-full rounded-lg border border-border bg-background p-2 text-xs"
                  />
                </div>

                <div className="grid grid-cols-2 gap-2 pt-1">
                  {governanceHero.status === "SUSPENDED" || governanceHero.isSuspended ? (
                    <button
                      type="button"
                      disabled={governanceMutation.isPending}
                      onClick={() =>
                        governanceMutation.mutate({
                          heroId: governanceHero.id,
                          action: "UNSUSPEND_HERO",
                          reason: governanceReason,
                        })
                      }
                      className="col-span-2 inline-flex items-center justify-center gap-1.5 rounded-lg bg-emerald-600 px-3 py-2 text-xs font-bold text-white hover:bg-emerald-500 disabled:opacity-50"
                    >
                      <RotateCcw className="h-3.5 w-3.5" /> Khôi Phục Quyền Hiệp Sĩ
                    </button>
                  ) : (
                    <button
                      type="button"
                      disabled={governanceMutation.isPending}
                      onClick={() =>
                        governanceMutation.mutate({
                          heroId: governanceHero.id,
                          action: "SUSPEND_HERO",
                          days: governanceDays,
                          reason: governanceReason,
                        })
                      }
                      className="col-span-2 inline-flex items-center justify-center gap-1.5 rounded-lg bg-rose-600 px-3 py-2 text-xs font-bold text-white hover:bg-rose-500 disabled:opacity-50"
                    >
                      <Ban className="h-3.5 w-3.5" /> Tạm Đình Chỉ Quyền Hiệp Sĩ ({governanceDays} ngày)
                    </button>
                  )}

                  <button
                    type="button"
                    disabled={governanceMutation.isPending}
                    onClick={() =>
                      governanceMutation.mutate({
                        heroId: governanceHero.id,
                        action: "FORCE_OFFLINE",
                        reason: governanceReason,
                      })
                    }
                    className="inline-flex items-center justify-center gap-1 rounded-lg border border-amber-500/40 bg-amber-500/10 px-2.5 py-1.5 text-xs font-semibold text-amber-300 hover:bg-amber-500/20"
                  >
                    <PowerOff className="h-3.5 w-3.5" /> Ép Tắt Trực
                  </button>

                  <button
                    type="button"
                    disabled={governanceMutation.isPending}
                    onClick={() =>
                      governanceMutation.mutate({
                        heroId: governanceHero.id,
                        action: "CLEAR_COOLDOWN",
                        reason: governanceReason,
                      })
                    }
                    className="inline-flex items-center justify-center gap-1 rounded-lg border border-sky-500/40 bg-sky-500/10 px-2.5 py-1.5 text-xs font-semibold text-sky-300 hover:bg-sky-500/20"
                  >
                    <RotateCcw className="h-3.5 w-3.5" /> Gỡ Cooldown
                  </button>
                </div>
              </div>
            </div>
          </div>
        )}
      </div>
    </>
  );
}
