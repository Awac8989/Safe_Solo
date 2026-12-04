import { SidebarTrigger } from "@/components/ui/sidebar";
import {
  Bell,
  Search,
  ShieldAlert,
  Radio,
  Wifi,
  Copy,
  Check,
  Sparkles,
  Cloud,
  Sun,
  Moon,
  Keyboard,
  Lock,
  Users,
  Activity,
} from "lucide-react";
import { useEffect, useMemo, useState } from "react";
import { useQuery } from "@tanstack/react-query";
import { useNavigate } from "@tanstack/react-router";
import { useAdminAuth } from "@/context/AdminAuthContext";
import { useAdminTheme } from "@/context/ThemeContext";
import { useAdminRealtime } from "@/context/AdminRealtimeContext";
import {
  fetchAdminOverview,
  fetchHealthInfo,
  filterRoutableLanIps,
  isCloudOrigin,
  resolvePublicApiUrl,
} from "@/lib/api";
import { useDemoMode } from "@/lib/demoMode";
import { getRoleLabel, type AdminRole } from "@/lib/rbac";
import { DefenseDemoModal } from "@/components/DefenseDemoModal";
import { GlobalSosBanner } from "@/components/GlobalSosBanner";

export function Topbar({ title, subtitle }: { title: string; subtitle?: string }) {
  const [mounted, setMounted] = useState(false);
  const [time, setTime] = useState<Date | null>(null);
  const [alertsOpen, setAlertsOpen] = useState(false);
  const [networkOpen, setNetworkOpen] = useState(false);
  const [rosterOpen, setRosterOpen] = useState(false);
  const [defenseOpen, setDefenseOpen] = useState(false);
  const [copiedUrl, setCopiedUrl] = useState<string | null>(null);

  const { adminUser } = useAdminAuth();
  const { theme, toggleTheme } = useAdminTheme();
  const { connected, latencyMs, onlineOperators, caseClaims } = useAdminRealtime();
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

  const closeAllPopovers = () => {
    setAlertsOpen(false);
    setNetworkOpen(false);
    setRosterOpen(false);
  };

  return (
    <>
      <header className="sticky top-0 z-40 flex h-14 items-center gap-2.5 border-b border-border bg-background/90 px-4 backdrop-blur">
        <SidebarTrigger />
        <div className="flex flex-col leading-tight min-w-0">
          <h1 className="text-sm font-semibold truncate">{title}</h1>
          {subtitle && <p className="text-[11px] text-muted-foreground truncate">{subtitle}</p>}
        </div>

        <div className="ml-auto flex items-center gap-2 relative">
          {/* Global Command Palette Trigger (Ctrl+K) */}
          <button
            type="button"
            data-testid="topbar-cmd-palette-btn"
            onClick={() => {
              closeAllPopovers();
              window.dispatchEvent(new CustomEvent("safesolo:open-cmd-palette"));
            }}
            className="hidden md:flex items-center gap-2 rounded-md border border-border bg-card px-2.5 py-1.5 text-xs text-muted-foreground hover:border-primary/60 hover:text-foreground transition-colors cursor-pointer"
            title="Mở Bảng Lệnh Toàn cục & Tìm kiếm liên thông (Ctrl+K)"
          >
            <Search className="h-3.5 w-3.5 shrink-0" />
            <span className="w-40 text-left truncate">Tìm SOS, User, Văn bản...</span>
            <kbd className="rounded border border-border bg-muted px-1.5 py-0.5 font-mono text-[10px] font-semibold text-foreground">
              Ctrl K
            </kbd>
          </button>

          {/* Real-time WebSocket Status + Live Shift Roster */}
          <div className="relative">
            <button
              type="button"
              data-testid="topbar-ws-roster-btn"
              onClick={() => {
                setRosterOpen((prev) => !prev);
                setAlertsOpen(false);
                setNetworkOpen(false);
              }}
              className={`flex items-center gap-1.5 rounded-md border px-2 py-1 text-[11px] font-semibold cursor-pointer transition-colors ${
                connected
                  ? "border-emerald-500/35 bg-emerald-500/10 text-emerald-500 hover:bg-emerald-500/20"
                  : "border-amber-500/35 bg-amber-500/10 text-amber-500 hover:bg-amber-500/20"
              }`}
              title="Trạng thái Socket.IO Thời gian thực & Danh sách Ca trực đang Online"
            >
              <span
                className={`h-2 w-2 rounded-full ${
                  connected ? "bg-emerald-500 animate-pulse" : "bg-amber-500"
                }`}
              />
              <span className="hidden xl:inline font-mono">
                {connected ? `LIVE${latencyMs != null ? ` ${latencyMs}ms` : ""}` : "RECONNECT"}
              </span>
              <span className="inline-flex items-center gap-0.5 border-l border-current/25 pl-1.5 font-mono">
                <Users className="h-3 w-3" />
                {Math.max(1, onlineOperators.length)}
              </span>
            </button>

            {rosterOpen && (
              <div className="absolute right-0 mt-1.5 w-80 rounded-xl border border-border bg-card p-3 shadow-2xl z-50 space-y-2.5">
                <div className="flex items-center justify-between border-b border-border pb-2">
                  <span className="text-xs font-bold flex items-center gap-1.5 text-emerald-500">
                    <Activity className="h-4 w-4" />
                    Ca trực TOC Đang Online ({onlineOperators.length})
                  </span>
                  <button
                    type="button"
                    onClick={() => setRosterOpen(false)}
                    className="text-[11px] text-muted-foreground hover:text-foreground"
                  >
                    Đóng
                  </button>
                </div>
                <div className="text-[11px] text-muted-foreground flex items-center justify-between">
                  <span>Socket.IO Bus: {connected ? "Đã kết nối" : "Đang kết nối lại..."}</span>
                  <span className="font-mono">{latencyMs != null ? `${latencyMs} ms` : "--"}</span>
                </div>
                <div className="max-h-52 overflow-y-auto space-y-1.5">
                  {onlineOperators.length === 0 ? (
                    <div className="text-xs text-muted-foreground py-2 text-center">
                      Đang đồng bộ danh sách trực ca...
                    </div>
                  ) : (
                    onlineOperators.map((op) => (
                      <div
                        key={op.socketId}
                        className="rounded-lg border border-border/80 bg-background/60 px-2.5 py-2 flex items-center justify-between gap-2"
                      >
                        <div className="min-w-0">
                          <div className="text-xs font-semibold truncate text-foreground">
                            {op.name}
                          </div>
                          <div className="text-[10px] text-muted-foreground font-mono truncate">
                            {op.badgeNumber} · {getRoleLabel(op.role as AdminRole)}
                          </div>
                        </div>
                        <span className="shrink-0 rounded bg-primary/10 px-1.5 py-0.5 font-mono text-[10px] text-primary">
                          {op.currentPath || "/"}
                        </span>
                      </div>
                    ))
                  )}
                </div>
                <div className="border-t border-border pt-2 text-[10.5px] text-muted-foreground flex items-center justify-between">
                  <span>Hồ sơ đang khóa chống đè:</span>
                  <span className="font-mono font-bold text-foreground">{caseClaims.length} ca</span>
                </div>
              </div>
            )}
          </div>

          <div className="hidden lg:block font-mono text-xs text-muted-foreground" suppressHydrationWarning>
            {mounted && time ? time.toLocaleTimeString("vi-VN") : "--:--:--"}
          </div>

          {/* Presentation Console (Hidden unless demoMode is unlocked) */}
          {canControlDemo && (
            <button
              type="button"
              data-testid="topbar-defense-btn"
              onClick={() => {
                setDefenseOpen(true);
                closeAllPopovers();
              }}
              className="flex items-center gap-1.5 rounded-md border border-amber-500/40 bg-amber-500/15 px-2.5 py-1 text-[11px] font-bold text-amber-500 hover:bg-amber-500/25 cursor-pointer"
              title="Bảng Điều Khiển Diễn Tập & Trình Chiếu"
            >
              <Sparkles className="h-3.5 w-3.5" />
              <span className="hidden xl:inline">Diễn tập TOC</span>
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
                setRosterOpen(false);
              }}
              className={`flex items-center gap-1.5 rounded-md border px-2 py-1 text-[11px] font-semibold cursor-pointer ${
                cloudMode
                  ? "border-emerald-500/35 bg-emerald-500/10 text-emerald-500 hover:bg-emerald-500/20"
                  : "border-sky-500/35 bg-sky-500/10 text-sky-500 hover:bg-sky-500/20"
              }`}
              title={cloudMode ? "Máy chủ Cloud HTTPS 24/7" : "Địa chỉ LAN kết nối ứng dụng di động"}
            >
              {cloudMode ? <Cloud className="h-3.5 w-3.5" /> : <Wifi className="h-3.5 w-3.5" />}
              <span className="hidden xl:inline font-mono">
                {cloudMode ? "Cloud 24/7" : routableLanIps[0] || "LAN IP"}
              </span>
            </button>

            {networkOpen && (
              <div className="absolute right-0 mt-1.5 w-96 rounded-xl border border-border bg-card p-3 shadow-2xl z-50 space-y-2.5">
                <div className="flex items-center justify-between border-b border-border pb-2">
                  <span className="text-xs font-bold flex items-center gap-1.5 text-sky-500">
                    {cloudMode ? <Cloud className="h-4 w-4 text-emerald-500" /> : <Wifi className="h-4 w-4" />}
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
                  Dán URL hoặc chuỗi <code className="text-sky-500">safesolo://server?url=...</code> vào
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
                            className="inline-flex items-center gap-1 rounded bg-sky-500/20 px-2 py-0.5 text-[10px] font-semibold text-sky-500 hover:bg-sky-500/30 shrink-0"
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

          {/* Enterprise Dual Theme Toggle (Alt+T) */}
          <button
            type="button"
            data-testid="topbar-theme-btn"
            onClick={toggleTheme}
            title={theme === "dark" ? "Chuyển sang Chế độ Văn phòng Sáng (Alt+T)" : "Chuyển sang Chế độ Phòng trực Tối (Alt+T)"}
            aria-label="Chuyển đổi giao diện Sáng/Tối"
            className="rounded-md border border-border p-1.5 hover:bg-accent cursor-pointer text-muted-foreground hover:text-foreground"
          >
            {theme === "dark" ? <Sun className="h-4 w-4 text-amber-400" /> : <Moon className="h-4 w-4 text-sky-600" />}
          </button>

          {/* Keyboard Shortcuts (?) */}
          <button
            type="button"
            data-testid="topbar-shortcuts-btn"
            onClick={() => {
              closeAllPopovers();
              window.dispatchEvent(new CustomEvent("safesolo:open-shortcuts"));
            }}
            title="Bảng phím tắt điều hành (?)"
            aria-label="Phím tắt điều hành"
            className="hidden sm:inline-flex rounded-md border border-border p-1.5 hover:bg-accent cursor-pointer text-muted-foreground hover:text-foreground"
          >
            <Keyboard className="h-4 w-4" />
          </button>

          {/* ISO 27001 Workstation Lock (Alt+L) */}
          <button
            type="button"
            data-testid="topbar-lock-btn"
            onClick={() => {
              closeAllPopovers();
              window.dispatchEvent(new CustomEvent("safesolo:lock-workstation"));
            }}
            title="Khóa màn hình tạm thời ISO 27001 (Alt+L)"
            aria-label="Khóa màn hình ca trực"
            className="rounded-md border border-amber-500/35 bg-amber-500/10 p-1.5 text-amber-500 hover:bg-amber-500/20 cursor-pointer"
          >
            <Lock className="h-4 w-4" />
          </button>

          {/* Notifications Bell Dropdown */}
          <div className="relative">
            <button
              type="button"
              onClick={() => {
                setAlertsOpen((prev) => !prev);
                setNetworkOpen(false);
                setRosterOpen(false);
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
                  <span className="text-xs font-bold flex items-center gap-1.5 text-rose-500">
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
                          <span className="text-[10px] font-mono text-rose-500 shrink-0">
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
                  className="w-full flex items-center justify-center gap-1.5 rounded-lg bg-rose-600/20 border border-rose-500/30 py-1.5 text-[11px] font-semibold text-rose-500 hover:bg-rose-600/30"
                >
                  <Radio className="h-3.5 w-3.5" />
                  Mở Bàn Điều Phối TOC
                </button>
              </div>
            )}
          </div>

          {/* Synced Operator Profile */}
          <div className="hidden sm:flex items-center gap-2 rounded-md border border-border bg-card px-2.5 py-1">
            <div className="h-6 w-6 rounded-full bg-gradient-to-br from-rose-500 to-sky-500 flex items-center justify-center text-[10px] font-bold text-white shrink-0">
              {adminUser?.name ? adminUser.name.charAt(0).toUpperCase() : "A"}
            </div>
            <div className="text-xs leading-tight">
              <div className="font-medium leading-none truncate max-w-[140px]">
                {adminUser?.name || "Điều phối viên TOC"}
              </div>
              <div className="text-[10px] text-muted-foreground mt-0.5 truncate max-w-[140px]">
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
