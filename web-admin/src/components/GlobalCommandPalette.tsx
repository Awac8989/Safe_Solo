import { useEffect, useMemo, useState } from "react";
import { useNavigate } from "@tanstack/react-router";
import {
  ArrowRight,
  BrainCircuit,
  FileSignature,
  Gauge,
  Keyboard,
  Lock,
  Moon,
  Radio,
  Search,
  ShieldAlert,
  ShieldCheck,
  Sun,
  User,
  Users,
  X,
} from "lucide-react";
import { useAdminAuth } from "@/context/AdminAuthContext";
import { useAdminTheme } from "@/context/ThemeContext";
import { fetchGlobalSearch, type GlobalSearchResults } from "@/lib/api";
import { canAccessPath } from "@/lib/rbac";

const COMMAND_ROUTES = [
  { title: "Tổng quan Ban Điều hành & SLA", path: "/executive", keywords: "executive ban dieu hanh sla", icon: Gauge },
  { title: "Trung tâm Điều phối SOS", path: "/", keywords: "sos dieu phoi toc ban do", icon: Radio },
  { title: "Phán đoán & Dữ liệu AI (6 Mô hình)", path: "/decisions", keywords: "ai ml phan doan du lieu hitl", icon: BrainCircuit },
  { title: "Quyết định & Hồ sơ Pháp lý Ký số", path: "/documents", keywords: "van ban giay to ky so a4 qr bb-115", icon: FileSignature },
  { title: "Kênh Gmail & Telegram Bot Nghiệp vụ", path: "/omnichannel", keywords: "gmail telegram bot ack sbar kenh truyen thong", icon: Radio },
  { title: "Kiến trúc, Bảo mật PDPD & AI Chiến lược", path: "/security-ops", keywords: "bao mat apm circuit breaker aes pdpd dbscan psi self audit kien truc", icon: ShieldCheck },
  { title: "Hành trình & Hẹn giờ An toàn", path: "/monitor", keywords: "hanh trinh monitor ml3", icon: Radio },
  { title: "Kho sự cố & Hồ sơ vụ việc", path: "/incidents", keywords: "su co lich su", icon: ShieldAlert },
  { title: "Người dùng, Y tế ICE & Bảo hộ", path: "/users", keywords: "nguoi dung y te nhom mau", icon: User },
  { title: "Đội ngũ Hiệp sĩ cứu hộ", path: "/heroes", keywords: "hiep si doi ngu escrow", icon: ShieldCheck },
  { title: "Thẩm định KYC 6 Ngạch", path: "/kyc", keywords: "kyc cccd tham dinh", icon: Users },
  { title: "Phân tích 115 & Trung tâm ML", path: "/analytics", keywords: "phan tich bao cao ml", icon: Gauge },
  { title: "Hạ tầng, Nhân sự & Chính sách AI", path: "/system", keywords: "he thong chinh sach nguong policy", icon: ShieldCheck },
  { title: "Nhật ký kiểm toán SHA-256", path: "/audit", keywords: "audit nhat ky ban giao", icon: FileSignature },
];

export function GlobalCommandPalette({
  open,
  onClose,
  onLockScreen,
  onOpenShortcuts,
}: {
  open: boolean;
  onClose: () => void;
  onLockScreen: () => void;
  onOpenShortcuts: () => void;
}) {
  const navigate = useNavigate();
  const { adminUser } = useAdminAuth();
  const { theme, toggleTheme } = useAdminTheme();
  const [query, setQuery] = useState("");
  const [results, setResults] = useState<GlobalSearchResults | null>(null);
  const [loading, setLoading] = useState(false);

  useEffect(() => {
    if (!open) {
      setQuery("");
      setResults(null);
      return;
    }
    const q = query.trim();
    if (q.length < 2) {
      setResults(null);
      return;
    }
    const timer = setTimeout(() => {
      setLoading(true);
      void fetchGlobalSearch(q)
        .then((res) => setResults(res.data))
        .catch(() => setResults(null))
        .finally(() => setLoading(false));
    }, 220);
    return () => clearTimeout(timer);
  }, [query, open]);

  const matchedRoutes = useMemo(() => {
    const q = query.trim().toLowerCase();
    return COMMAND_ROUTES.filter(
      (r) =>
        canAccessPath(adminUser?.role, r.path) &&
        (!q || r.title.toLowerCase().includes(q) || r.keywords.includes(q)),
    ).slice(0, 6);
  }, [query, adminUser?.role]);

  if (!open) return null;

  const jumpTo = (path: string) => {
    onClose();
    void navigate({ to: path as "/" });
  };

  return (
    <div
      className="fixed inset-0 z-50 flex items-start justify-center bg-black/70 pt-16 px-4 backdrop-blur-sm"
      onClick={onClose}
    >
      <div
        className="w-full max-w-2xl rounded-2xl border border-border bg-card shadow-2xl overflow-hidden"
        onClick={(e) => e.stopPropagation()}
      >
        {/* Search Input */}
        <div className="flex items-center gap-3 border-b border-border px-4 py-3">
          <Search className="h-4 w-4 text-primary shrink-0" />
          <input
            type="text"
            autoFocus
            value={query}
            onChange={(e) => setQuery(e.target.value)}
            placeholder="Tìm nhanh: Số văn bản (BB-115...), tên người dùng, SafeID, SĐT, sự cố, trang..."
            className="flex-1 bg-transparent text-sm text-foreground outline-none placeholder:text-muted-foreground"
          />
          {loading && (
            <span className="text-[11px] text-muted-foreground font-mono">Đang tìm...</span>
          )}
          <button
            type="button"
            onClick={onClose}
            className="rounded-md p-1 text-muted-foreground hover:bg-accent cursor-pointer"
          >
            <X className="h-4 w-4" />
          </button>
        </div>

        <div className="max-h-[460px] overflow-y-auto p-3 space-y-4">
          {/* Quick Enterprise Actions */}
          <div>
            <p className="px-2 pb-1.5 text-[10px] font-bold uppercase tracking-wider text-muted-foreground">
              Thao tác Nhanh (Quick Commands)
            </p>
            <div className="grid grid-cols-1 sm:grid-cols-3 gap-1.5">
              <button
                type="button"
                onClick={() => {
                  toggleTheme();
                  onClose();
                }}
                className="flex items-center gap-2 rounded-lg border border-border bg-background/60 px-3 py-2 text-xs font-medium hover:bg-accent cursor-pointer"
              >
                {theme === "dark" ? <Sun className="h-3.5 w-3.5 text-amber-400" /> : <Moon className="h-3.5 w-3.5 text-indigo-400" />}
                <span>{theme === "dark" ? "Chế độ Ban ngày Sáng" : "Chế độ Phòng trực Tối"}</span>
              </button>
              <button
                type="button"
                onClick={() => {
                  onClose();
                  onLockScreen();
                }}
                className="flex items-center gap-2 rounded-lg border border-border bg-background/60 px-3 py-2 text-xs font-medium hover:bg-accent cursor-pointer"
              >
                <Lock className="h-3.5 w-3.5 text-amber-400" />
                <span>Khóa màn hình (Alt+L)</span>
              </button>
              <button
                type="button"
                onClick={() => {
                  onClose();
                  onOpenShortcuts();
                }}
                className="flex items-center gap-2 rounded-lg border border-border bg-background/60 px-3 py-2 text-xs font-medium hover:bg-accent cursor-pointer"
              >
                <Keyboard className="h-3.5 w-3.5 text-sky-400" />
                <span>Bảng Phím tắt (?)</span>
              </button>
            </div>
          </div>

          {/* Live Cross-Entity MongoDB Results */}
          {results && (
            <>
              {results.documents.length > 0 && (
                <div>
                  <p className="px-2 pb-1 text-[10px] font-bold uppercase tracking-wider text-sky-400">
                    Văn bản Pháp lý Ký số ({results.documents.length})
                  </p>
                  <div className="space-y-1">
                    {results.documents.map((d) => (
                      <button
                        key={d.id}
                        type="button"
                        onClick={() => jumpTo(d.route)}
                        className="w-full flex items-center justify-between gap-2 rounded-lg px-2.5 py-2 text-left text-xs hover:bg-accent cursor-pointer"
                      >
                        <div className="min-w-0">
                          <p className="font-semibold text-foreground truncate">{d.title}</p>
                          <p className="text-[11px] text-muted-foreground truncate">{d.subtitle}</p>
                        </div>
                        <ArrowRight className="h-3.5 w-3.5 text-muted-foreground shrink-0" />
                      </button>
                    ))}
                  </div>
                </div>
              )}

              {results.incidents.length > 0 && (
                <div>
                  <p className="px-2 pb-1 text-[10px] font-bold uppercase tracking-wider text-rose-400">
                    Sự cố Khẩn cấp ({results.incidents.length})
                  </p>
                  <div className="space-y-1">
                    {results.incidents.map((inc) => (
                      <button
                        key={inc.id}
                        type="button"
                        onClick={() => jumpTo(inc.route)}
                        className="w-full flex items-center justify-between gap-2 rounded-lg px-2.5 py-2 text-left text-xs hover:bg-accent cursor-pointer"
                      >
                        <div className="min-w-0">
                          <p className="font-semibold text-foreground truncate">{inc.title}</p>
                          <p className="text-[11px] text-muted-foreground truncate">{inc.subtitle}</p>
                        </div>
                        <ArrowRight className="h-3.5 w-3.5 text-muted-foreground shrink-0" />
                      </button>
                    ))}
                  </div>
                </div>
              )}

              {results.users.length > 0 && (
                <div>
                  <p className="px-2 pb-1 text-[10px] font-bold uppercase tracking-wider text-emerald-400">
                    Người dùng &amp; Hiệp sĩ ({results.users.length})
                  </p>
                  <div className="space-y-1">
                    {results.users.map((u) => (
                      <button
                        key={u.id}
                        type="button"
                        onClick={() => jumpTo(u.route)}
                        className="w-full flex items-center justify-between gap-2 rounded-lg px-2.5 py-2 text-left text-xs hover:bg-accent cursor-pointer"
                      >
                        <div className="min-w-0">
                          <p className="font-semibold text-foreground truncate">{u.title}</p>
                          <p className="text-[11px] text-muted-foreground truncate">{u.subtitle}</p>
                        </div>
                        <ArrowRight className="h-3.5 w-3.5 text-muted-foreground shrink-0" />
                      </button>
                    ))}
                  </div>
                </div>
              )}
            </>
          )}

          {/* Navigation Routes */}
          <div>
            <p className="px-2 pb-1 text-[10px] font-bold uppercase tracking-wider text-muted-foreground">
              Phân hệ Quản trị TOC
            </p>
            <div className="grid grid-cols-1 sm:grid-cols-2 gap-1">
              {matchedRoutes.map((r) => {
                const Icon = r.icon;
                return (
                  <button
                    key={r.path}
                    type="button"
                    onClick={() => jumpTo(r.path)}
                    className="flex items-center justify-between gap-2 rounded-lg px-2.5 py-2 text-left text-xs hover:bg-accent cursor-pointer"
                  >
                    <span className="flex items-center gap-2 truncate font-medium">
                      <Icon className="h-3.5 w-3.5 text-primary shrink-0" />
                      <span className="truncate">{r.title}</span>
                    </span>
                    <span className="font-mono text-[10px] text-muted-foreground">{r.path}</span>
                  </button>
                );
              })}
            </div>
          </div>
        </div>
      </div>
    </div>
  );
}
