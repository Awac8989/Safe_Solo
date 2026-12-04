import { useRef } from "react";
import { Link, useRouterState } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";
import {
  Radio,
  Users,
  Network,
  DollarSign,
  ScrollText,
  ShieldAlert,
  Smartphone,
  AlertTriangle,
  HeartPulse,
  Briefcase,
  ShieldCheck,
  LogOut,
  BarChart3,
  Compass,
  Droplets,
  Scale,
  Globe,
  ExternalLink,
  Layers,
  EyeOff,
  Navigation,
  ClipboardList,
  Server,
  BrainCircuit,
  FileSignature,
  Gauge,
  Shield,
} from "lucide-react";
import { useAdminAuth } from "@/context/AdminAuthContext";
import { fetchWorkloadBadges, isCloudOrigin } from "@/lib/api";
import { useDemoMode } from "@/lib/demoMode";
import { canAccessPath } from "@/lib/rbac";
import {
  Sidebar,
  SidebarContent,
  SidebarGroup,
  SidebarGroupContent,
  SidebarGroupLabel,
  SidebarHeader,
  SidebarFooter,
  SidebarMenu,
  SidebarMenuButton,
  SidebarMenuItem,
  useSidebar,
} from "@/components/ui/sidebar";

const operationItems = [
  { title: "Ban Điều hành & SLA", url: "/executive", icon: Gauge },
  { title: "Trung tâm điều phối", url: "/", icon: Radio },
  { title: "Phán đoán & Dữ liệu AI", url: "/decisions", icon: BrainCircuit },
  { title: "Hành trình & Hẹn giờ", url: "/monitor", icon: Navigation },
  { title: "Phân loại Y tế & 115", url: "/vitals", icon: HeartPulse },
  { title: "Kho sự cố & Hồ sơ", url: "/incidents", icon: ClipboardList },
];

const peopleAndFleetItems = [
  { title: "Người dùng & Bảo hộ", url: "/users", icon: Smartphone },
  { title: "Đội ngũ hiệp sĩ", url: "/heroes", icon: ShieldCheck },
  { title: "Thẩm định KYC", url: "/kyc", icon: Users },
  { title: "Phúc lợi HeroShield", url: "/heroshield", icon: Scale },
  { title: "Bản đồ hiểm họa", url: "/hazards", icon: AlertTriangle },
];

const reportAndAuditItems = [
  { title: "Quyết định & Hồ sơ Pháp lý", url: "/documents", icon: FileSignature },
  { title: "Kênh Gmail & Telegram Bot", url: "/omnichannel", icon: Network },
  { title: "Kiến trúc, Bảo mật & AI", url: "/security-ops", icon: Shield },
  { title: "Phân tích & Cấp cứu 115", url: "/analytics", icon: BarChart3 },
  { title: "Hạ tầng, Nhân sự & Policy", url: "/system", icon: Server },
  { title: "Nhật ký hệ thống", url: "/audit", icon: ScrollText },
];

const extendedDemoItems = [
  { title: "Trạm cứu hộ SafePoint", url: "/safepoints", icon: Compass },
  { title: "Thảm họa Đa nạn nhân", url: "/mci", icon: Layers },
  { title: "Ngân hàng máu SafeBlood", url: "/bloodrelay", icon: Droplets },
  { title: "Cổng doanh nghiệp B2B", url: "/b2b", icon: Briefcase },
  { title: "Doanh thu & Đối tác", url: "/revenue", icon: DollarSign },
];

export function AppSidebar() {
  const { state } = useSidebar();
  const collapsed = state === "collapsed";
  const path = useRouterState({ select: (s) => s.location.pathname });
  const { adminUser, logout } = useAdminAuth();
  const { demoMode, setDemoMode, toggleDemoMode } = useDemoMode();
  const tapHistoryRef = useRef<number[]>([]);

  const badgesQuery = useQuery({
    queryKey: ["admin-workload-badges"],
    queryFn: fetchWorkloadBadges,
    staleTime: 10_000,
    refetchInterval: 20_000,
  });
  const badges = badgesQuery.data?.data;

  const getBadgeForUrl = (url: string): { count: number; tone: string } | null => {
    if (!badges) return null;
    if (url === "/" && badges.activeSos > 0) {
      return { count: badges.activeSos, tone: "bg-rose-500/20 text-rose-500 border-rose-500/40" };
    }
    if (url === "/executive" && badges.slaBreaches > 0) {
      return { count: badges.slaBreaches, tone: "bg-amber-500/20 text-amber-500 border-amber-500/40" };
    }
    if (url === "/decisions" && badges.pendingDecisions > 0) {
      return { count: badges.pendingDecisions, tone: "bg-sky-500/20 text-sky-500 border-sky-500/40" };
    }
    if (url === "/kyc" && badges.pendingKyc > 0) {
      return { count: badges.pendingKyc, tone: "bg-amber-500/20 text-amber-500 border-amber-500/40" };
    }
    if (url === "/heroes" && badges.pendingEscrow > 0) {
      return { count: badges.pendingEscrow, tone: "bg-violet-500/20 text-violet-500 border-violet-500/40" };
    }
    if (url === "/documents" && badges.signedDocuments > 0) {
      return { count: badges.signedDocuments, tone: "bg-emerald-500/15 text-emerald-500 border-emerald-500/35" };
    }
    return null;
  };

  const handleSecretLogoTap = () => {
    const now = Date.now();
    tapHistoryRef.current = [...tapHistoryRef.current.filter((t) => now - t < 2500), now];
    if (tapHistoryRef.current.length >= 5) {
      tapHistoryRef.current = [];
      toggleDemoMode();
    }
  };

  const cloudMode = isCloudOrigin();

  const renderMenuItems = (items: typeof operationItems) =>
    items
      .filter((item) => canAccessPath(adminUser?.role, item.url))
      .map((item) => {
        const badge = getBadgeForUrl(item.url);
        return (
          <SidebarMenuItem key={item.url}>
            <SidebarMenuButton asChild isActive={path === item.url}>
              <Link to={item.url} className="flex items-center gap-2">
                <item.icon className="h-4 w-4 shrink-0" />
                {!collapsed && <span className="truncate">{item.title}</span>}
                {!collapsed && badge && (
                  <span
                    className={`ml-auto rounded-full border px-1.5 py-0.2 font-mono text-[10px] font-bold leading-4 ${badge.tone}`}
                  >
                    {badge.count > 99 ? "99+" : badge.count}
                  </span>
                )}
              </Link>
            </SidebarMenuButton>
          </SidebarMenuItem>
        );
      });

  return (
    <Sidebar collapsible="icon">
      <SidebarHeader className="border-b border-sidebar-border">
        <div
          onClick={handleSecretLogoTap}
          className="flex items-center gap-2.5 px-3 py-3 select-none cursor-default"
        >
          <div className="flex h-8 w-8 items-center justify-center rounded-lg bg-rose-500/10 text-rose-500 border border-rose-500/20">
            <ShieldAlert className="h-4 w-4" />
          </div>
          {!collapsed && (
            <div className="flex flex-col leading-tight">
              <span className="text-sm font-bold tracking-wide text-foreground">SafeSolo</span>
              <span className="text-[10px] uppercase tracking-wider text-muted-foreground font-medium">
                Enterprise TOC OS
              </span>
            </div>
          )}
        </div>
      </SidebarHeader>
      <SidebarContent>
        {/* Group 1: Tác chiến khẩn cấp */}
        <SidebarGroup>
          <SidebarGroupLabel>Tác chiến &amp; Chỉ huy</SidebarGroupLabel>
          <SidebarGroupContent>
            <SidebarMenu>{renderMenuItems(operationItems)}</SidebarMenu>
          </SidebarGroupContent>
        </SidebarGroup>

        {/* Group 2: Người dùng & Lực lượng */}
        <SidebarGroup>
          <SidebarGroupLabel>Người dùng &amp; Lực lượng</SidebarGroupLabel>
          <SidebarGroupContent>
            <SidebarMenu>{renderMenuItems(peopleAndFleetItems)}</SidebarMenu>
          </SidebarGroupContent>
        </SidebarGroup>

        {/* Group 3: Thống kê & Kiểm toán */}
        <SidebarGroup>
          <SidebarGroupLabel>Pháp lý, Policy &amp; Kiểm toán</SidebarGroupLabel>
          <SidebarGroupContent>
            <SidebarMenu>{renderMenuItems(reportAndAuditItems)}</SidebarMenu>
          </SidebarGroupContent>
        </SidebarGroup>

        {/* Hidden Extended & Showcase Groups (only visible when demoMode is enabled) */}
        {demoMode && (
          <>
            <SidebarGroup>
              <SidebarGroupLabel>Mở rộng &amp; Diễn tập</SidebarGroupLabel>
              <SidebarGroupContent>
                <SidebarMenu>{renderMenuItems(extendedDemoItems)}</SidebarMenu>
              </SidebarGroupContent>
            </SidebarGroup>

            <SidebarGroup>
              <SidebarGroupLabel>Tài liệu &amp; Trình chiếu</SidebarGroupLabel>
              <SidebarGroupContent>
                <SidebarMenu>
                  <SidebarMenuItem>
                    <SidebarMenuButton asChild>
                      <a
                        href="https://awac8989.github.io/Safe_Solo/"
                        target="_blank"
                        rel="noopener noreferrer"
                        className="flex items-center gap-2 text-rose-500 hover:text-rose-400"
                      >
                        <Globe className="h-4 w-4 text-rose-500" />
                        {!collapsed && <span>Cổng Showcase Đề Tài</span>}
                        {!collapsed && <ExternalLink className="h-3 w-3 ml-auto opacity-70" />}
                      </a>
                    </SidebarMenuButton>
                  </SidebarMenuItem>
                  <SidebarMenuItem>
                    <SidebarMenuButton asChild>
                      <a
                        href="https://awac8989.github.io/Safe_Solo/SLIDE_THUYET_TRINH_BAO_VE_KHOA_LUAN_SAFESOLO.html"
                        target="_blank"
                        rel="noopener noreferrer"
                        className="flex items-center gap-2 text-cyan-500 hover:text-cyan-400"
                      >
                        <ScrollText className="h-4 w-4 text-cyan-500" />
                        {!collapsed && <span>Slide Bảo Vệ F11</span>}
                        {!collapsed && <ExternalLink className="h-3 w-3 ml-auto opacity-70" />}
                      </a>
                    </SidebarMenuButton>
                  </SidebarMenuItem>
                </SidebarMenu>
              </SidebarGroupContent>
            </SidebarGroup>
          </>
        )}
      </SidebarContent>
      <SidebarFooter className="border-t border-sidebar-border p-2 space-y-2">
        {!collapsed ? (
          <div className="space-y-2">
            {demoMode && (
              <button
                type="button"
                onClick={() => setDemoMode(false)}
                className="w-full flex items-center justify-center gap-1.5 py-1.5 px-2 rounded-md bg-amber-500/15 hover:bg-amber-500/25 border border-amber-500/35 text-amber-500 text-[11px] font-semibold transition-colors cursor-pointer"
              >
                <EyeOff className="h-3 w-3" />
                Ẩn công cụ trình diễn
              </button>
            )}
            {adminUser && (
              <div className="p-2.5 rounded-lg bg-card border border-border text-xs">
                <div className="flex items-center justify-between gap-1 mb-1">
                  <span className="font-semibold text-foreground truncate max-w-[130px]">
                    {adminUser.name}
                  </span>
                  <span className="text-[9px] font-mono px-1 py-0.5 rounded bg-rose-500/15 text-rose-500 border border-rose-500/35 uppercase">
                    {adminUser.role === "superadmin" ? "SUPER" : adminUser.role === "dispatcher" ? "115 TOC" : "KYC MOD"}
                  </span>
                </div>
                <div className="text-[10px] text-muted-foreground truncate mb-2">
                  Ca trực từ: {adminUser.shiftStartTime}
                </div>
                <button
                  type="button"
                  onClick={() => {
                    if (window.confirm("Bạn có chắc chắn muốn kết thúc ca trực và đăng xuất khỏi cổng TOC?")) {
                      logout();
                    }
                  }}
                  className="w-full flex items-center justify-center gap-1.5 py-1.5 px-2 rounded-md bg-rose-500/10 hover:bg-rose-500/20 border border-rose-500/30 text-rose-500 text-[11px] font-medium transition-colors cursor-pointer"
                >
                  <LogOut className="h-3 w-3" />
                  Đăng xuất ca trực
                </button>
              </div>
            )}
            <div className="px-1 text-[10px] text-muted-foreground flex items-center gap-1.5">
              <span className="h-2 w-2 rounded-full bg-emerald-500 shrink-0" />
              <span>{cloudMode ? "Cloud 24/7 sẵn sàng (HTTPS)" : "Máy chủ TOC sẵn sàng"}</span>
            </div>
          </div>
        ) : (
          <div className="flex flex-col items-center gap-2">
            <button
              type="button"
              onClick={logout}
              title="Đăng xuất ca trực"
              className="p-2 rounded-md hover:bg-rose-500/15 text-rose-500 cursor-pointer"
            >
              <LogOut className="h-4 w-4" />
            </button>
          </div>
        )}
      </SidebarFooter>
    </Sidebar>
  );
}
