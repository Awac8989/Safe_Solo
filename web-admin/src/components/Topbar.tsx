import { SidebarTrigger } from "@/components/ui/sidebar";
import { Bell, Search, ShieldAlert, X, ArrowRight, Radio, Wifi, Copy, Check, Sparkles, Cloud } from "lucide-react";
import { useEffect, useMemo, useState } from "react";
import { useQuery } from "@tanstack/react-query";
import { useNavigate } from "@tanstack/react-router";
import { useAdminAuth } from "@/context/AdminAuthContext";
import {
  fetchAdminOverview,
  fetchHealthInfo,
  filterRoutableLanIps,
  isCloudOrigin,
  resolvePublicApiUrl,
} from "@/lib/api";
import { useDemoMode } from "@/lib/demoMode";
import { canAccessPath, getRoleLabel } from "@/lib/rbac";
import { DefenseDemoModal } from "@/components/DefenseDemoModal";
import { GlobalSosBanner } from "@/components/GlobalSosBanner";

const QUICK_ROUTES = [
  { title: "Trung tâm điều phối SOS (TOC)", path: "/", keywords: "sos dieu phoi toc ban do", core: true },
  { title: "Hành trình đêm & Hẹn giờ An toàn", path: "/monitor", keywords: "hanh trinh safe ride hen gio check in", core: true },
  { title: "Phân loại Y tế & Điều phối 115", path: "/vitals", keywords: "y te cap cuu 115 triage ice spo2", core: true },
  { title: "Kho sự cố & Sổ ghi chú trực ca", path: "/incidents", keywords: "su co lich su bang chung ghi chu", core: true },
  { title: "Bản đồ hiểm họa & Geofence", path: "/hazards", keywords: "hiem hoa ngap lut geofence", core: true },
  { title: "Người dùng, Y tế ICE & Bảo hộ", path: "/users", keywords: "nguoi dung check in buoc chan guardian ice", core: true },
  { title: "Đội ngũ Hiệp sĩ cứu hộ", path: "/heroes", keywords: "hiep si doi ngu dieu dong", core: true },
  { title: "Thẩm định KYC & CCCD Hiệp sĩ", path: "/kyc", keywords: "kyc cccd van bang tham dinh", core: true },
  { title: "Phân tích dữ liệu & Cấp cứu 115", path: "/analytics", keywords: "phan tich bao cao thong ke 115", core: true },
  { title: "Hạ tầng Cloud, Kênh & Nhân sự TOC", path: "/system", keywords: "he thong azure vps cpu ram mongodb redis nhan su", core: true },
  { title: "Nhật ký kiểm toán hệ thống", path: "/audit", keywords: "audit nhat ky kiem toan sha256", core: true },
  { title: "Trạm cứu hộ SafePoint & AED", path: "/safepoints", keywords: "aed tram cuu ho totp tu so cuu", core: false },
  { title: "Ngân hàng máu SafeBlood STAT", path: "/bloodrelay", keywords: "mau safeblood cho ray hien mau", core: false },
  { title: "Thảm họa Đa nạn nhân (START Triage)", path: "/mci", keywords: "mci tham hoa start triage so tan", core: false },
  { title: "Phúc lợi & Bảo hiểm HeroShield", path: "/heroshield", keywords: "heroshield bao hiem voucher pep sbar", core: false },
  { title: "Cổng doanh nghiệp B2B", path: "/b2b", keywords: "b2b doanh nghiep lone worker iso", core: false },
  { title: "Kênh cảnh báo & Kiểm thử", path: "/omnichannel", keywords: "omnichannel telegram gmail sms", core: false },
  { title: "Doanh thu & Bệnh viện đối tác", path: "/revenue", keywords: "doanh thu vinmec fv benh vien hoa hong", core: false },
];

export function Topbar({ title, subtitle }: { title: string; subtitle?: string }) {
  const [mounted, setMounted] = useState(false);
  const [time, setTime] = useState<Date | null>(null);
  const [searchOpen, setSearchOpen] = useState(false);
  const [searchTerm, setSearchTerm] = useState("");
  const [alertsOpen, setAlertsOpen] = useState(false);
  const [networkOpen, setNetworkOpen] = useState(false);
  const [defenseOpen, setDefenseOpen] = useState(false);
  const [copiedUrl, setCopiedUrl] = useState<string | null>(null);

  const { adminUser } = useAdminAuth();
  const { demoMode } = useDemoMode();
  const navigate = useNavigate();

  const overviewQuery = useQuery({
    queryKey: ["admin-overview"],
    queryFn: fetchAdminOverview,
    staleTime: 10_000,
  });

  const healthQuery = useQuery({
    queryKey: ["backend-health-urls"],
    queryFn: fetchHealthInfo,
    staleTime: 30_000,
  });

  const activeIncidents = overviewQuery.data?.data.incidents ?? [];
  const activeCount = overviewQuery.data?.data.stats.activeIncidents ?? activeIncidents.length;

  useEffect(() => {
    setMounted(true);
    setTime(new Date());
    const id = setInterval(() => setTime(new Date()), 1000);
    return () => clearInterval(id);
  }, []);

  const searchResults = useMemo(() => {
    const q = searchTerm.trim().toLowerCase();
    const matchedRoutes = QUICK_ROUTES.filter(
      (r) =>
        (r.core || demoMode) &&
        canAccessPath(adminUser?.role, r.path) &&
        (!q || r.title.toLowerCase().includes(q) || r.keywords.includes(q)),
    ).slice(0, 5);

    const matchedIncidents = q
      ? activeIncidents
          .filter(
            (inc) =>
              inc.name.toLowerCase().includes(q) ||
              inc.address.toLowerCase().includes(q) ||
              inc.nearestHospital?.name?.toLowerCase().includes(q),
          )
          .slice(0, 4)
      : [];

    return { matchedRoutes, matchedIncidents };
  }, [searchTerm, adminUser?.role, activeIncidents, demoMode]);

  const canControlDemo =
    demoMode && (adminUser?.role === "superadmin" || adminUser?.role === "dispatcher");
  const cloudMode = isCloudOrigin();
  const routableLanIps = useMemo(
    () => filterRoutableLanIps(healthQuery.data?.lanIps),
    [healthQuery.data?.lanIps],
  );
  const connectionUrls = useMemo(() => {
    if (cloudMode) {
      return [resolvePublicApiUrl(routableLanIps)];
    }
    const lanUrls = routableLanIps.map((ip) => `http://${ip}:4000/api`);
    return [...new Set([...lanUrls, "http://127.0.0.1:4000/api"])];
  }, [cloudMode, routableLanIps]);

  return (
    <>
      <header className="sticky top-0 z-40 flex h-14 items-center gap-3 border-b border-border bg-background/85 px-4 backdrop-blur">
      <SidebarTrigger />
      <div className="flex flex-col leading-tight min-w-0">
        <h1 className="text-sm font-semibold truncate">{title}</h1>
        {subtitle && <p className="text-[11px] text-muted-foreground truncate">{subtitle}</p>}
      </div>

      <div className="ml-auto flex items-center gap-3 relative">
        {/* Global Quick Search */}
        <div className="relative hidden md:block">
          <div className="flex items-center gap-2 rounded-md border border-border bg-card px-2.5 py-1 text-xs focus-within:border-primary transition-colors">
            <Search className="h-3.5 w-3.5 text-muted-foreground shrink-0" />
            <input
              type="text"
              value={searchTerm}
              onFocus={() => {
                setSearchOpen(true);
                setAlertsOpen(false);
              }}
              onChange={(e) => {
                setSearchTerm(e.target.value);
                setSearchOpen(true);
              }}
              placeholder="Tìm sự cố, người dùng, bệnh viện..."
              className="w-56 bg-transparent text-xs text-foreground outline-none placeholder:text-muted-foreground"
            />
            {searchTerm && (
              <button
                type="button"
                onClick={() => setSearchTerm("")}
                className="text-muted-foreground hover:text-foreground"
              >
                <X className="h-3 w-3" />
              </button>
            )}
          </div>

          {searchOpen && (
            <div className="absolute right-0 mt-1.5 w-80 rounded-xl border border-border bg-card p-2 shadow-2xl z-50 space-y-1.5">
              <div className="flex items-center justify-between px-2 py-1 text-[10px] font-semibold uppercase tracking-wider text-muted-foreground">
                <span>Điều hướng & Tìm nhanh</span>
                <button type="button" onClick={() => setSearchOpen(false)} className="hover:text-foreground">
                  Đóng
                </button>
              </div>
              {searchResults.matchedIncidents.length > 0 && (
                <div className="space-y-1 border-b border-border pb-1.5">
                  <div className="px-2 text-[10px] font-bold text-rose-400">SỰ CỐ ĐANG MỞ</div>
                  {searchResults.matchedIncidents.map((inc) => (
                    <button
                      key={inc.id}
                      type="button"
                      onClick={() => {
                        setSearchOpen(false);
                        void navigate({ to: "/" });
                      }}
                      className="w-full flex items-center justify-between rounded-lg px-2 py-1.5 text-left text-xs hover:bg-accent"
                    >
                      <div className="min-w-0">
                        <div className="font-semibold text-foreground truncate">{inc.name}</div>
                        <div className="text-[10px] text-muted-foreground truncate">{inc.address}</div>
                      </div>
                      <ArrowRight className="h-3.5 w-3.5 text-rose-400 shrink-0" />
                    </button>
                  ))}
                </div>
              )}
              {searchResults.matchedRoutes.map((r) => (
                <button
                  key={r.path}
                  type="button"
                  onClick={() => {
                    setSearchOpen(false);
                    setSearchTerm("");
                    void navigate({ to: r.path });
                  }}
                  className="w-full flex items-center justify-between rounded-lg px-2 py-1.5 text-left text-xs hover:bg-accent"
                >
                  <span className="truncate">{r.title}</span>
                  <span className="font-mono text-[10px] text-muted-foreground">{r.path}</span>
                </button>
              ))}
            </div>
          )}
        </div>

        <div className="font-mono text-xs text-muted-foreground" suppressHydrationWarning>
          {mounted && time ? time.toLocaleTimeString("vi-VN") : "--:--:--"}
        </div>

        {/* Presentation Console (Hidden unless demoMode is unlocked) */}
        {canControlDemo && (
          <button
            type="button"
            data-testid="topbar-defense-btn"
            onClick={() => {
              setDefenseOpen(true);
              setNetworkOpen(false);
              setAlertsOpen(false);
              setSearchOpen(false);
            }}
            className="flex items-center gap-1.5 rounded-md border border-amber-500/40 bg-amber-500/15 px-2.5 py-1 text-[11px] font-bold text-amber-300 hover:bg-amber-500/25 cursor-pointer"
            title="Bảng Điều Khiển Diễn Tập & Trình Chiếu"
          >
            <Sparkles className="h-3.5 w-3.5" />
            <span className="hidden lg:inline">Diễn tập TOC</span>
          </button>
        )}

        {/* Cloud 24/7 or LAN Backend Connection Helper */}
        <div className="relative">
          <button
            type="button"
            data-testid="topbar-network-btn"
            onClick={() => {
              setNetworkOpen((prev) => !prev);
              setAlertsOpen(false);
              setSearchOpen(false);
            }}
            className={`flex items-center gap-1.5 rounded-md border px-2 py-1 text-[11px] font-semibold cursor-pointer ${
              cloudMode
                ? "border-emerald-500/35 bg-emerald-500/10 text-emerald-400 hover:bg-emerald-500/20"
                : "border-sky-500/35 bg-sky-500/10 text-sky-400 hover:bg-sky-500/20"
            }`}
            title={cloudMode ? "Máy chủ Cloud HTTPS 24/7" : "Địa chỉ LAN kết nối ứng dụng di động"}
          >
            {cloudMode ? <Cloud className="h-3.5 w-3.5" /> : <Wifi className="h-3.5 w-3.5" />}
            <span className="hidden sm:inline font-mono">
              {cloudMode ? "Cloud 24/7" : routableLanIps[0] || "LAN IP"}
            </span>
          </button>

          {networkOpen && (
            <div className="absolute right-0 mt-1.5 w-96 rounded-xl border border-border bg-card p-3 shadow-2xl z-50 space-y-2.5">
              <div className="flex items-center justify-between border-b border-border pb-2">
                <span className="text-xs font-bold flex items-center gap-1.5 text-sky-400">
                  {cloudMode ? <Cloud className="h-4 w-4 text-emerald-400" /> : <Wifi className="h-4 w-4" />}
                  {cloudMode ? "KẾT NỐI MÁY CHỦ CLOUD (HTTPS)" : `KẾT NỐI MẠNG LAN (${routableLanIps.length} IP)`}
                </span>
                <button
                  type="button"
                  onClick={() => setNetworkOpen(false)}
                  className="text-[11px] text-muted-foreground hover:text-foreground"
                >
                  Đóng
                </button>
              </div>
              <p className="text-[11px] text-muted-foreground leading-relaxed">
                Dán URL hoặc chuỗi <code className="text-sky-400">safesolo://server?url=...</code> vào
                <strong> Cài đặt &rarr; Máy chủ Backend</strong> trên ứng dụng di động khi cần cấu hình máy chủ.
              </p>
              <div className="space-y-1.5 max-h-56 overflow-y-auto">
                {connectionUrls.map((url) => {
                  const deepLink = `safesolo://server?url=${encodeURIComponent(url)}`;
                  return (
                    <div
                      key={url}
                      className="rounded-lg border border-border/80 bg-background/60 p-2 space-y-1"
                    >
                      <div className="flex items-center justify-between gap-2 min-w-0">
                        <span className="min-w-0 flex-1 font-mono text-[11px] text-foreground truncate">{url}</span>
                        <button
                          type="button"
                          onClick={() => {
                            void navigator.clipboard?.writeText(deepLink);
                            setCopiedUrl(url);
                            setTimeout(() => setCopiedUrl(null), 1800);
                          }}
                          className="inline-flex items-center gap-1 rounded bg-sky-500/20 px-2 py-0.5 text-[10px] font-semibold text-sky-400 hover:bg-sky-500/30 shrink-0"
                        >
                          {copiedUrl === url ? <Check className="h-3 w-3" /> : <Copy className="h-3 w-3" />}
                          {copiedUrl === url ? "Đã chép" : "Chép URI"}
                        </button>
                      </div>
                      <div className="font-mono text-[9.5px] text-muted-foreground truncate">
                        {deepLink}
                      </div>
                    </div>
                  );
                })}
              </div>
            </div>
          )}
        </div>

        {/* Notifications Bell Dropdown */}
        <div className="relative">
          <button
            type="button"
            onClick={() => {
              setAlertsOpen((prev) => !prev);
              setSearchOpen(false);
            }}
            aria-label="Cảnh báo khẩn cấp"
            className="relative rounded-md border border-border p-1.5 hover:bg-accent cursor-pointer"
          >
            <Bell className="h-4 w-4" />
            {activeCount > 0 && <span className="absolute -right-1 -top-1 h-2 w-2 rounded-full bg-sos pulse-sos" />}
          </button>

          {alertsOpen && (
            <div className="absolute right-0 mt-1.5 w-80 rounded-xl border border-border bg-card p-3 shadow-2xl z-50 space-y-2">
              <div className="flex items-center justify-between border-b border-border pb-2">
                <span className="text-xs font-bold flex items-center gap-1.5 text-rose-400">
                  <ShieldAlert className="h-4 w-4" />
                  Cảnh báo khẩn cấp ({activeCount})
                </span>
                <button
                  type="button"
                  onClick={() => setAlertsOpen(false)}
                  className="text-[11px] text-muted-foreground hover:text-foreground"
                >
                  Đóng
                </button>
              </div>
              {activeIncidents.length === 0 ? (
                <p className="py-3 text-center text-xs text-muted-foreground">Không có sự cố SOS đang mở.</p>
              ) : (
                <div className="max-h-60 overflow-y-auto space-y-1.5">
                  {activeIncidents.slice(0, 5).map((inc) => (
                    <button
                      key={inc.id}
                      type="button"
                      onClick={() => {
                        setAlertsOpen(false);
                        void navigate({ to: "/" });
                      }}
                      className="w-full rounded-lg border border-border/70 bg-background/50 p-2 text-left hover:bg-accent transition"
                    >
                      <div className="flex items-center justify-between text-xs font-semibold">
                        <span className="truncate text-foreground">{inc.name}</span>
                        <span className="text-[10px] font-mono text-rose-400 shrink-0">
                          {inc.vitals?.spo2 ? `SpO2 ${inc.vitals.spo2}%` : inc.type}
                        </span>
                      </div>
                      <div className="text-[10px] text-muted-foreground truncate mt-0.5">{inc.address}</div>
                    </button>
                  ))}
                </div>
              )}
              <button
                type="button"
                onClick={() => {
                  setAlertsOpen(false);
                  void navigate({ to: "/" });
                }}
                className="w-full flex items-center justify-center gap-1.5 rounded-lg bg-rose-600/20 border border-rose-500/30 py-1.5 text-[11px] font-semibold text-rose-300 hover:bg-rose-600/30"
              >
                <Radio className="h-3.5 w-3.5" />
                Mở Bàn Điều Phối TOC
              </button>
            </div>
          )}
        </div>

        {/* Synced Operator Profile */}
        <div className="flex items-center gap-2 rounded-md border border-border bg-card px-2.5 py-1">
          <div className="h-6 w-6 rounded-full bg-gradient-to-br from-rose-500 to-sky-500 flex items-center justify-center text-[10px] font-bold text-white shrink-0">
            {adminUser?.name ? adminUser.name.charAt(0).toUpperCase() : "A"}
          </div>
          <div className="text-xs leading-tight">
            <div className="font-medium leading-none truncate max-w-[170px]">
              {adminUser?.name || "Điều phối viên TOC"}
            </div>
            <div className="text-[10px] text-muted-foreground mt-0.5 truncate max-w-[170px]">
              {getRoleLabel(adminUser?.role)} · {adminUser?.badgeNumber || "TOC-LIVE"}
            </div>
          </div>
        </div>
      </div>
    </header>
    <GlobalSosBanner />
    {canControlDemo && (
      <DefenseDemoModal open={defenseOpen} onClose={() => setDefenseOpen(false)} />
    )}
    </>
  );
}
