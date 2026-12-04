import { useEffect, useRef, useState } from "react";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import {
  Outlet,
  Link,
  createRootRouteWithContext,
  useNavigate,
  useRouter,
  useRouterState,
  HeadContent,
  Scripts,
} from "@tanstack/react-router";
import { BellRing, X } from "lucide-react";
import { SidebarProvider } from "@/components/ui/sidebar";
import { AppSidebar } from "@/components/AppSidebar";
import { AdminAuthProvider, useAdminAuth } from "@/context/AdminAuthContext";
import { AdminThemeProvider, useAdminTheme } from "@/context/ThemeContext";
import { AdminRealtimeProvider, useAdminRealtime } from "@/context/AdminRealtimeContext";
import { AdminLogin } from "@/components/AdminLogin";
import { GlobalCommandPalette } from "@/components/GlobalCommandPalette";
import { KeyboardShortcutsModal } from "@/components/KeyboardShortcutsModal";
import { WorkstationLockOverlay } from "@/components/WorkstationLockOverlay";
import { canAccessPath, getDefaultRouteForRole, getRoleLabel } from "@/lib/rbac";
import "../i18n";

import appCss from "../styles.css?url";

function NotFoundComponent() {
  return (
    <div className="flex min-h-screen items-center justify-center bg-background px-4">
      <div className="max-w-md text-center">
        <h1 className="text-7xl font-bold text-foreground">404</h1>
        <p className="mt-2 text-sm text-muted-foreground">Trang bạn tìm không tồn tại.</p>
        <div className="mt-6">
          <Link
            to="/"
            className="inline-flex items-center justify-center rounded-md bg-primary px-4 py-2 text-sm font-medium text-primary-foreground"
          >
            Quay về trung tâm điều phối
          </Link>
        </div>
      </div>
    </div>
  );
}

function ErrorComponent({ error, reset }: { error: Error; reset: () => void }) {
  console.error(error);
  const router = useRouter();

  return (
    <div className="flex min-h-screen items-center justify-center bg-background px-4">
      <div className="max-w-md text-center">
        <h1 className="text-xl font-semibold">Hệ thống gặp lỗi</h1>
        <p className="mt-2 text-sm text-muted-foreground">{error.message}</p>
        <button
          onClick={() => {
            router.invalidate();
            reset();
          }}
          className="mt-6 inline-flex items-center justify-center rounded-md bg-primary px-4 py-2 text-sm font-medium text-primary-foreground"
        >
          Thử lại
        </button>
      </div>
    </div>
  );
}

export const Route = createRootRouteWithContext<{ queryClient: QueryClient }>()({
  head: () => ({
    meta: [
      { charSet: "utf-8" },
      { name: "viewport", content: "width=device-width, initial-scale=1" },
      { title: "SafeSolo — Enterprise TOC Command OS" },
      {
        name: "description",
        content: "Hệ thống điều hành tác chiến khẩn cấp 115, phân tích AI & ký số văn bản SafeSolo.",
      },
    ],
    links: [
      { rel: "stylesheet", href: appCss },
      { rel: "icon", type: "image/svg+xml", href: "/favicon.svg" },
    ],
  }),
  shellComponent: RootShell,
  component: RootComponent,
  notFoundComponent: NotFoundComponent,
  errorComponent: ErrorComponent,
});

function RootShell({ children }: { children: React.ReactNode }) {
  return (
    <html lang="vi" className="dark" suppressHydrationWarning>
      <head>
        <HeadContent />
      </head>
      <body>
        {children}
        <Scripts />
      </body>
    </html>
  );
}

function LiveEventToastStack() {
  const { liveToasts, dismissToast } = useAdminRealtime();
  const navigate = useNavigate();

  if (liveToasts.length === 0) return null;

  return (
    <div className="fixed bottom-4 right-4 z-[60] flex w-80 max-w-[calc(100vw-2rem)] flex-col gap-2 pointer-events-none">
      {liveToasts.map((toast) => {
        const tone =
          toast.severity === "critical"
            ? "border-rose-500/60 bg-card text-foreground shadow-rose-950/30"
            : toast.severity === "warning"
              ? "border-amber-500/60 bg-card text-foreground"
              : toast.severity === "success"
                ? "border-emerald-500/50 bg-card text-foreground"
                : "border-sky-500/50 bg-card text-foreground";
        const accent =
          toast.severity === "critical"
            ? "text-rose-400"
            : toast.severity === "warning"
              ? "text-amber-400"
              : toast.severity === "success"
                ? "text-emerald-400"
                : "text-sky-400";

        return (
          <div
            key={toast.id}
            className={`pointer-events-auto rounded-xl border p-3 shadow-2xl backdrop-blur ${tone}`}
          >
            <div className="flex items-start gap-2.5">
              <BellRing className={`h-4 w-4 shrink-0 mt-0.5 ${accent}`} />
              <div
                className="min-w-0 flex-1 cursor-pointer"
                onClick={() => {
                  if (toast.route) {
                    void navigate({ to: toast.route });
                  }
                  dismissToast(toast.id);
                }}
              >
                <div className="text-xs font-bold leading-snug">{toast.title}</div>
                <div className="text-[11px] text-muted-foreground mt-0.5 line-clamp-2">
                  {toast.detail}
                </div>
              </div>
              <button
                type="button"
                onClick={() => dismissToast(toast.id)}
                className="rounded p-0.5 text-muted-foreground hover:bg-accent hover:text-foreground"
                aria-label="Đóng thông báo"
              >
                <X className="h-3.5 w-3.5" />
              </button>
            </div>
          </div>
        );
      })}
    </div>
  );
}

function AuthenticatedEnterpriseShell({ allowed, pathname }: { allowed: boolean; pathname: string }) {
  const { adminUser } = useAdminAuth();
  const { toggleTheme } = useAdminTheme();
  const navigate = useNavigate();

  const [cmdPaletteOpen, setCmdPaletteOpen] = useState(false);
  const [shortcutsOpen, setShortcutsOpen] = useState(false);
  const [workstationLocked, setWorkstationLocked] = useState(false);
  const gChordRef = useRef<number>(0);

  useEffect(() => {
    const onOpenCmd = () => setCmdPaletteOpen(true);
    const onOpenShortcuts = () => setShortcutsOpen(true);
    const onLock = () => setWorkstationLocked(true);

    window.addEventListener("safesolo:open-cmd-palette", onOpenCmd);
    window.addEventListener("safesolo:open-shortcuts", onOpenShortcuts);
    window.addEventListener("safesolo:lock-workstation", onLock);
    return () => {
      window.removeEventListener("safesolo:open-cmd-palette", onOpenCmd);
      window.removeEventListener("safesolo:open-shortcuts", onOpenShortcuts);
      window.removeEventListener("safesolo:lock-workstation", onLock);
    };
  }, []);

  useEffect(() => {
    const onKeyDown = (e: KeyboardEvent) => {
      if (workstationLocked) return;

      const key = e.key.toLowerCase();
      if ((e.ctrlKey || e.metaKey) && key === "k") {
        e.preventDefault();
        setCmdPaletteOpen((prev) => !prev);
        setShortcutsOpen(false);
        return;
      }
      if (e.altKey && key === "l") {
        e.preventDefault();
        setCmdPaletteOpen(false);
        setShortcutsOpen(false);
        setWorkstationLocked(true);
        return;
      }
      if (e.altKey && key === "t") {
        e.preventDefault();
        toggleTheme();
        return;
      }
      if (key === "escape") {
        setCmdPaletteOpen(false);
        setShortcutsOpen(false);
        return;
      }

      const tag = (e.target as HTMLElement | null)?.tagName?.toLowerCase() || "";
      const isEditable =
        tag === "input" ||
        tag === "textarea" ||
        tag === "select" ||
        Boolean((e.target as HTMLElement | null)?.isContentEditable);
      if (isEditable || e.ctrlKey || e.metaKey || e.altKey) return;

      if (e.key === "?") {
        e.preventDefault();
        setShortcutsOpen((prev) => !prev);
        return;
      }

      const now = Date.now();
      if (key === "g") {
        gChordRef.current = now;
        return;
      }
      if (now - gChordRef.current < 900) {
        gChordRef.current = 0;
        const routeMap: Record<string, string> = {
          o: "/",
          e: "/executive",
          d: "/decisions",
          v: "/documents",
          k: "/kyc",
          s: "/system",
        };
        const target = routeMap[key];
        if (target && canAccessPath(adminUser?.role, target)) {
          e.preventDefault();
          void navigate({ to: target });
        }
      }
    };

    window.addEventListener("keydown", onKeyDown);
    return () => window.removeEventListener("keydown", onKeyDown);
  }, [adminUser?.role, navigate, toggleTheme, workstationLocked]);

  return (
    <AdminRealtimeProvider>
      <SidebarProvider>
        <div className="flex min-h-screen w-full bg-background text-foreground">
          <AppSidebar />
          <div className="flex min-w-0 flex-1 flex-col">
            {allowed ? (
              <Outlet />
            ) : (
              <div className="flex flex-1 items-center justify-center p-6">
                <div className="max-w-md rounded-2xl border border-amber-500/30 bg-card p-6 text-center shadow-xl space-y-3">
                  <div className="mx-auto inline-flex rounded-full bg-amber-500/15 px-3 py-1 text-xs font-bold text-amber-400 border border-amber-500/30">
                    PHÂN QUYỀN RBAC · {getRoleLabel(adminUser?.role)}
                  </div>
                  <h2 className="text-lg font-bold text-foreground">Khu vực ngoài phạm vi ca trực</h2>
                  <p className="text-xs text-muted-foreground leading-relaxed">
                    Tài khoản <strong>{adminUser?.name}</strong> ({adminUser?.roleTitle}) không được cấp quyền truy cập phân hệ{" "}
                    <code className="font-mono text-amber-400">{pathname}</code>.
                  </p>
                  <div className="pt-2">
                    <Link
                      to={getDefaultRouteForRole(adminUser?.role)}
                      className="inline-flex items-center justify-center rounded-lg bg-primary px-4 py-2 text-xs font-semibold text-primary-foreground hover:bg-primary/90"
                    >
                      Quay về Phân hệ Chính
                    </Link>
                  </div>
                </div>
              </div>
            )}
          </div>
        </div>
      </SidebarProvider>

      <GlobalCommandPalette
        open={cmdPaletteOpen}
        onClose={() => setCmdPaletteOpen(false)}
        onLockScreen={() => setWorkstationLocked(true)}
        onOpenShortcuts={() => setShortcutsOpen(true)}
      />
      <KeyboardShortcutsModal open={shortcutsOpen} onClose={() => setShortcutsOpen(false)} />
      <WorkstationLockOverlay
        locked={workstationLocked}
        onUnlock={() => setWorkstationLocked(false)}
      />
      <LiveEventToastStack />
    </AdminRealtimeProvider>
  );
}

function AdminRootLayout() {
  const { isAuthenticated, adminUser, login } = useAdminAuth();
  const pathname = useRouterState({ select: (s) => s.location.pathname });

  if (
    pathname.startsWith("/track/") ||
    pathname.startsWith("/journey/") ||
    pathname.startsWith("/invite/") ||
    pathname.startsWith("/verify-doc/")
  ) {
    return <Outlet />;
  }

  if (!isAuthenticated) {
    return <AdminLogin onLoginSuccess={login} />;
  }

  const allowed = canAccessPath(adminUser?.role, pathname);
  return <AuthenticatedEnterpriseShell allowed={allowed} pathname={pathname} />;
}

function RootComponent() {
  const { queryClient } = Route.useRouteContext();

  return (
    <QueryClientProvider client={queryClient}>
      <AdminThemeProvider>
        <AdminAuthProvider>
          <AdminRootLayout />
        </AdminAuthProvider>
      </AdminThemeProvider>
    </QueryClientProvider>
  );
}
