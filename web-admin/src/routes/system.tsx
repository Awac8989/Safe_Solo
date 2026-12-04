import { createFileRoute } from "@tanstack/react-router";
import { useEffect, useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import {
  Activity,
  CheckCircle2,
  Cpu,
  Database,
  HardDrive,
  History,
  KeyRound,
  Lock,
  Mail,
  RefreshCw,
  RotateCcw,
  Save,
  Send,
  Server,
  ShieldAlert,
  ShieldCheck,
  SlidersHorizontal,
  Smartphone,
  Unlock,
  UserPlus,
  Users,
  Wifi,
  Zap,
} from "lucide-react";
import { Topbar } from "@/components/Topbar";
import { Tag } from "@/components/Badge";
import { useAdminAuth } from "@/context/AdminAuthContext";
import {
  fetchTocPolicies,
  resetTocPoliciesApi,
  testDispatchOmnichannel,
  updateTocPoliciesApi,
} from "@/lib/api";
import {
  createAdminStaffApi,
  fetchAdminStaff,
  fetchSystemHealth,
  updateAdminStaffApi,
} from "@/lib/realOpsApi";

export const Route = createFileRoute("/system")({
  head: () => ({
    meta: [{ title: "Hạ Tầng Cloud & Nhân Sự TOC - SafeSolo Admin" }],
  }),
  component: SystemOpsPage,
});

function formatUptime(sec: number) {
  const days = Math.floor(sec / 86400);
  const hours = Math.floor((sec % 86400) / 3600);
  const mins = Math.floor((sec % 3600) / 60);
  if (days > 0) return `${days} ngày ${hours}g ${mins}p`;
  return `${hours}g ${mins}p`;
}

function SystemOpsPage() {
  const queryClient = useQueryClient();
  const { adminUser } = useAdminAuth();
  const isSuperAdmin = adminUser?.role === "superadmin";
  const [activeTab, setActiveTab] = useState<"infra" | "channels" | "staff" | "policies">("infra");
  const [notice, setNotice] = useState<string | null>(null);
  const [errorMsg, setErrorMsg] = useState<string | null>(null);

  // Dynamic Policy state (Nhóm 39)
  const [policyDraft, setPolicyDraft] = useState<Record<string, number | boolean>>({});
  const [policyReason, setPolicyReason] = useState("");

  // Quick real channel test state
  const [testEmail, setTestEmail] = useState("");
  const [testResult, setTestResult] = useState<Array<{ channel: string; status: string; latencyMs: number; detail: string }> | null>(null);

  // Create Staff form state
  const [newName, setNewName] = useState("");
  const [newEmail, setNewEmail] = useState("");
  const [newPassword, setNewPassword] = useState("");
  const [newRole, setNewRole] = useState<"superadmin" | "dispatcher" | "moderator">("dispatcher");
  const [newBadge, setNewBadge] = useState("");

  const healthQuery = useQuery({
    queryKey: ["admin-system-health"],
    queryFn: fetchSystemHealth,
    refetchInterval: 15_000,
  });

  const staffQuery = useQuery({
    queryKey: ["admin-staff-list"],
    queryFn: fetchAdminStaff,
    enabled: activeTab === "staff",
  });

  const policiesQuery = useQuery({
    queryKey: ["admin-toc-policies"],
    queryFn: fetchTocPolicies,
    enabled: activeTab === "policies",
  });

  useEffect(() => {
    const activeSettings = policiesQuery.data?.data.activePolicy.settings;
    if (activeSettings) {
      setPolicyDraft({ ...activeSettings });
    }
  }, [policiesQuery.data?.data.activePolicy.version]);

  const savePoliciesMutation = useMutation({
    mutationFn: () =>
      updateTocPoliciesApi(
        policyDraft,
        policyReason.trim() || "Điều chỉnh ngưỡng vận hành TOC",
      ),
    onSuccess: (res) => {
      const diffs = res.data.diffEntries.length;
      setPolicyReason("");
      setNotice(
        `Đã lưu Chính sách AI phiên bản v${res.data.activePolicy.version} (${diffs} tham số thay đổi) và kích hoạt tức thì!`,
      );
      setTimeout(() => setNotice(null), 5000);
      void queryClient.invalidateQueries({ queryKey: ["admin-toc-policies"] });
      void queryClient.invalidateQueries({ queryKey: ["admin-executive-summary"] });
    },
    onError: (err: Error) => {
      setErrorMsg(err.message);
      setTimeout(() => setErrorMsg(null), 5000);
    },
  });

  const resetPoliciesMutation = useMutation({
    mutationFn: () => resetTocPoliciesApi(),
    onSuccess: (res) => {
      setNotice(`Đã khôi phục toàn bộ ngưỡng AI về Chuẩn 115 (v${res.data.activePolicy.version}).`);
      setTimeout(() => setNotice(null), 4500);
      void queryClient.invalidateQueries({ queryKey: ["admin-toc-policies"] });
    },
    onError: (err: Error) => {
      setErrorMsg(err.message);
      setTimeout(() => setErrorMsg(null), 5000);
    },
  });

  const testChannelMutation = useMutation({
    mutationFn: () =>
      testDispatchOmnichannel({
        victimName: "Kiểm tra kết nối Hệ thống TOC",
        phoneNumber: "",
        targetEmail: testEmail.trim() || healthQuery.data?.data.channelsMeta?.gmailAccount || "",
        address: "Azure Cloud VPS (East Asia)",
        lat: 10.7769,
        lng: 106.7009,
        emergencyType: "SYSTEM_HEALTH_CHECK",
        medicalNotes: "Kiểm tra kết nối định kỳ Telegram Bot & Gmail SMTP từ trang /system",
      }),
    onSuccess: (res) => {
      setTestResult(res.data.channels);
      setNotice(`Đã hoàn tất kiểm thử kênh thực tế (${res.data.testLogId}).`);
      setTimeout(() => setNotice(null), 4000);
    },
    onError: (err: Error) => {
      setErrorMsg(err.message);
      setTimeout(() => setErrorMsg(null), 4000);
    },
  });

  const createStaffMutation = useMutation({
    mutationFn: () =>
      createAdminStaffApi({
        name: newName.trim(),
        email: newEmail.trim(),
        password: newPassword,
        role: newRole,
        badgeNumber: newBadge.trim() || undefined,
      }),
    onSuccess: (res) => {
      setNewName("");
      setNewEmail("");
      setNewPassword("");
      setNewBadge("");
      setNotice(`Đã tạo nhân sự TOC ${res.data.email} (${res.data.role}).`);
      setTimeout(() => setNotice(null), 4000);
      void queryClient.invalidateQueries({ queryKey: ["admin-staff-list"] });
    },
    onError: (err: Error) => {
      setErrorMsg(err.message);
      setTimeout(() => setErrorMsg(null), 4000);
    },
  });

  const toggleStaffMutation = useMutation({
    mutationFn: ({ id, isActive }: { id: string; isActive: boolean }) =>
      updateAdminStaffApi(id, { isActive }),
    onSuccess: (res) => {
      setNotice(`Đã ${res.data.isActive ? "mở khóa" : "tạm khóa"} tài khoản ${res.data.email}.`);
      setTimeout(() => setNotice(null), 3500);
      void queryClient.invalidateQueries({ queryKey: ["admin-staff-list"] });
    },
    onError: (err: Error) => {
      setErrorMsg(err.message);
      setTimeout(() => setErrorMsg(null), 4000);
    },
  });

  const health = healthQuery.data?.data;
  const staffList = staffQuery.data?.data.staff ?? [];
  const authLogs = staffQuery.data?.data.recentAuthLogs ?? [];

  return (
    <>
      <Topbar
        title="Hạ Tầng Cloud, Kênh Cảnh Báo & Nhân Sự TOC"
        subtitle="Giám sát tài nguyên thật máy chủ Azure VPS, MongoDB, Redis, 4 kênh cảnh báo và phân quyền nhân sự trực ca"
      />
      <div className="space-y-4 p-4 pb-12">
        {notice && (
          <div className="flex items-center gap-2 rounded-xl border border-emerald-500/40 bg-emerald-950/30 px-3.5 py-2.5 text-xs font-semibold text-emerald-300">
            <CheckCircle2 className="h-4 w-4 text-emerald-400 shrink-0" />
            <span>{notice}</span>
          </div>
        )}
        {errorMsg && (
          <div className="rounded-xl border border-rose-500/40 bg-rose-950/30 px-3.5 py-2.5 text-xs font-semibold text-rose-300">
            {errorMsg}
          </div>
        )}

        {/* Navigation Tabs */}
        <div className="flex flex-wrap items-center justify-between gap-2 border-b border-border pb-2.5">
          <div className="flex flex-wrap items-center gap-2">
            <button
              type="button"
              onClick={() => setActiveTab("infra")}
              className={`inline-flex items-center gap-1.5 rounded-lg px-3 py-1.5 text-xs font-semibold cursor-pointer ${
                activeTab === "infra"
                  ? "bg-primary text-primary-foreground"
                  : "border border-border bg-card text-muted-foreground hover:text-foreground"
              }`}
            >
              <Server className="h-3.5 w-3.5" /> Hạ tầng Azure &amp; Database
            </button>
            <button
              type="button"
              onClick={() => setActiveTab("channels")}
              className={`inline-flex items-center gap-1.5 rounded-lg px-3 py-1.5 text-xs font-semibold cursor-pointer ${
                activeTab === "channels"
                  ? "bg-primary text-primary-foreground"
                  : "border border-border bg-card text-muted-foreground hover:text-foreground"
              }`}
            >
              <Zap className="h-3.5 w-3.5" /> Kênh cảnh báo thực tế
            </button>
            <button
              type="button"
              onClick={() => setActiveTab("staff")}
              className={`inline-flex items-center gap-1.5 rounded-lg px-3 py-1.5 text-xs font-semibold cursor-pointer ${
                activeTab === "staff"
                  ? "bg-primary text-primary-foreground"
                  : "border border-border bg-card text-muted-foreground hover:text-foreground"
              }`}
            >
              <Users className="h-3.5 w-3.5" /> Nhân sự ca trực &amp; RBAC
            </button>
            <button
              type="button"
              data-testid="system-tab-policies"
              onClick={() => setActiveTab("policies")}
              className={`inline-flex items-center gap-1.5 rounded-lg px-3 py-1.5 text-xs font-semibold cursor-pointer ${
                activeTab === "policies"
                  ? "bg-primary text-primary-foreground"
                  : "border border-border bg-card text-muted-foreground hover:text-foreground"
              }`}
            >
              <SlidersHorizontal className="h-3.5 w-3.5" /> Chính sách &amp; Ngưỡng AI
            </button>
          </div>
          <button
            type="button"
            onClick={() => {
              void healthQuery.refetch();
              if (activeTab === "staff") void staffQuery.refetch();
              if (activeTab === "policies") void policiesQuery.refetch();
            }}
            className="inline-flex items-center gap-1.5 rounded-lg border border-border bg-card px-3 py-1.5 text-xs font-semibold hover:bg-accent cursor-pointer"
          >
            <RefreshCw className={`h-3.5 w-3.5 ${healthQuery.isFetching ? "animate-spin" : ""}`} />
            Cập nhật ngay
          </button>
        </div>

        {/* TAB 1: INFRASTRUCTURE & DATABASE */}
        {activeTab === "infra" && (
          <div className="space-y-4">
            {healthQuery.isLoading || !health ? (
              <div className="rounded-xl border border-border bg-card p-10 text-center text-xs text-muted-foreground">
                Đang đọc thông số phần cứng thật từ máy chủ Azure VPS...
              </div>
            ) : (
              <>
                <div className="grid gap-3 sm:grid-cols-2 xl:grid-cols-4">
                  {/* CPU */}
                  <div className="rounded-xl border border-border bg-card p-4 space-y-2">
                    <div className="flex items-center justify-between text-xs text-muted-foreground">
                      <span>CPU Máy chủ</span>
                      <Cpu className="h-4 w-4 text-sky-400" />
                    </div>
                    <div className="text-2xl font-bold font-mono text-foreground">
                      {health.host.cpuCores} vCPU
                    </div>
                    <div className="text-[11px] text-muted-foreground font-mono">
                      Load avg: {health.host.loadAvg1m} / {health.host.loadAvg5m} / {health.host.loadAvg15m}
                    </div>
                    <div className="text-[10px] text-muted-foreground truncate">{health.host.cpuModel}</div>
                  </div>

                  {/* RAM */}
                  <div className="rounded-xl border border-border bg-card p-4 space-y-2">
                    <div className="flex items-center justify-between text-xs text-muted-foreground">
                      <span>Bộ nhớ RAM (Host)</span>
                      <Activity className="h-4 w-4 text-emerald-400" />
                    </div>
                    <div className="text-2xl font-bold font-mono text-foreground">
                      {health.host.memoryUsedGb} / {health.host.memoryTotalGb} GB
                    </div>
                    <div className="h-1.5 w-full rounded-full bg-muted overflow-hidden">
                      <div
                        className={`h-full ${health.host.memoryUsedPercent > 85 ? "bg-rose-500" : "bg-emerald-500"}`}
                        style={{ width: `${Math.min(100, health.host.memoryUsedPercent)}%` }}
                      />
                    </div>
                    <div className="text-[10px] text-muted-foreground font-mono">
                      Backend Node RSS: {health.host.processRssMb} MB · Heap: {health.host.processHeapUsedMb} MB
                    </div>
                  </div>

                  {/* Disk */}
                  <div className="rounded-xl border border-border bg-card p-4 space-y-2">
                    <div className="flex items-center justify-between text-xs text-muted-foreground">
                      <span>Ổ đĩa SSD</span>
                      <HardDrive className="h-4 w-4 text-amber-400" />
                    </div>
                    <div className="text-2xl font-bold font-mono text-foreground">
                      {health.host.disk ? `${health.host.disk.usedGb} / ${health.host.disk.totalGb} GB` : "--"}
                    </div>
                    {health.host.disk && (
                      <div className="h-1.5 w-full rounded-full bg-muted overflow-hidden">
                        <div
                          className={`h-full ${health.host.disk.usedPercent > 85 ? "bg-rose-500" : "bg-amber-500"}`}
                          style={{ width: `${Math.min(100, health.host.disk.usedPercent)}%` }}
                        />
                      </div>
                    )}
                    <div className="text-[10px] text-muted-foreground font-mono">
                      Còn trống: {health.host.disk ? `${health.host.disk.freeGb} GB` : "--"} · Uptime:{" "}
                      {formatUptime(health.host.uptimeSeconds)}
                    </div>
                  </div>

                  {/* Redis + Socket.IO */}
                  <div className="rounded-xl border border-border bg-card p-4 space-y-2">
                    <div className="flex items-center justify-between text-xs text-muted-foreground">
                      <span>Redis &amp; Realtime Socket</span>
                      <Wifi className="h-4 w-4 text-emerald-400" />
                    </div>
                    <div className="flex items-center gap-2">
                      <Tag tone={health.redis.status === "READY" ? "success" : "warning"}>
                        Redis: {health.redis.status}
                      </Tag>
                      {health.redis.latencyMs != null && (
                        <span className="text-[11px] font-mono text-emerald-400">{health.redis.latencyMs}ms</span>
                      )}
                    </div>
                    <div className="text-xs font-mono text-foreground pt-1">
                      Socket.IO đang kết nối: <strong>{health.realtime.socketConnectedClients}</strong>
                    </div>
                    <div className="text-[10px] text-muted-foreground font-mono">
                      Node {health.host.nodeVersion} · {health.host.hostname}
                    </div>
                  </div>
                </div>

                {/* MongoDB Real Collections Table */}
                <div className="rounded-xl border border-border bg-card p-4 space-y-3">
                  <div className="flex flex-wrap items-center justify-between gap-2">
                    <div className="flex items-center gap-2">
                      <Database className="h-4 w-4 text-emerald-400" />
                      <h3 className="text-sm font-bold text-foreground">
                        Cơ Sở Dữ Liệu MongoDB ({health.database.stats?.dbName || "Safesolo"})
                      </h3>
                      <Tag tone={health.database.connected ? "success" : "sos"}>
                        {health.database.connected ? "ĐÃ KẾT NỐI" : "MẤT KẾT NỐI"}
                      </Tag>
                    </div>
                    {health.database.stats && (
                      <div className="text-xs font-mono text-muted-foreground">
                        Dữ liệu: <strong className="text-foreground">{health.database.stats.dataSizeMb} MB</strong> · Lưu trữ:{" "}
                        <strong className="text-foreground">{health.database.stats.storageSizeMb} MB</strong> · Index:{" "}
                        <strong className="text-foreground">{health.database.stats.indexSizeMb} MB</strong>
                      </div>
                    )}
                  </div>

                  <div className="grid gap-2 sm:grid-cols-2 lg:grid-cols-5">
                    {health.database.collections.map((col) => (
                      <div
                        key={col.name}
                        className="rounded-lg border border-border/70 bg-background/60 p-2.5 flex flex-col justify-between"
                      >
                        <div className="text-[11px] text-muted-foreground truncate">{col.label}</div>
                        <div className="mt-1 flex items-baseline justify-between">
                          <span className="text-lg font-bold font-mono text-foreground">
                            {col.count.toLocaleString("vi-VN")}
                          </span>
                          <span className="text-[10px] font-mono text-muted-foreground">{col.name}</span>
                        </div>
                      </div>
                    ))}
                  </div>
                </div>
              </>
            )}
          </div>
        )}

        {/* TAB 2: REAL CHANNELS & LIVE TEST */}
        {activeTab === "channels" && (
          <div className="space-y-4">
            <div className="grid gap-3 md:grid-cols-2 xl:grid-cols-4">
              {(health?.channels ?? []).map((ch) => (
                <div key={ch.name} className="rounded-xl border border-border bg-card p-4 space-y-2.5">
                  <div className="flex items-center justify-between">
                    <div className="flex items-center gap-2 font-bold text-xs text-foreground">
                      {ch.name === "Telegram Bot" ? (
                        <Send className="h-4 w-4 text-sky-400" />
                      ) : ch.name === "Gmail SMTP" ? (
                        <Mail className="h-4 w-4 text-amber-400" />
                      ) : ch.name === "Socket.IO Realtime" ? (
                        <Wifi className="h-4 w-4 text-emerald-400" />
                      ) : (
                        <Smartphone className="h-4 w-4 text-purple-400" />
                      )}
                      {ch.name}
                    </div>
                    <Tag tone={ch.ok ? "success" : "sos"}>{ch.ok ? "Sẵn sàng" : "Chưa cấu hình"}</Tag>
                  </div>
                  <div className="text-[11px] text-muted-foreground">{ch.vendor}</div>
                  <div className="text-[11px] font-mono text-muted-foreground">Hạn mức: {ch.quota}</div>
                </div>
              ))}
            </div>

            <div className="rounded-xl border border-border bg-card p-4 space-y-3">
              <h3 className="text-sm font-bold text-foreground">Kiểm thử gửi cảnh báo thực tế (Telegram Bot + Gmail SMTP)</h3>
              <div className="flex flex-wrap items-center gap-2">
                <input
                  type="email"
                  value={testEmail}
                  onChange={(e) => setTestEmail(e.target.value)}
                  placeholder={health?.channelsMeta?.gmailAccount || "Nhập email nhận tin kiểm thử..."}
                  className="w-72 rounded-lg border border-border bg-background px-3 py-2 text-xs outline-none focus:border-primary"
                />
                <button
                  type="button"
                  disabled={testChannelMutation.isPending}
                  onClick={() => testChannelMutation.mutate()}
                  className="inline-flex items-center gap-1.5 rounded-lg bg-primary px-4 py-2 text-xs font-bold text-primary-foreground hover:bg-primary/90 cursor-pointer disabled:opacity-60"
                >
                  <Zap className="h-3.5 w-3.5" />
                  {testChannelMutation.isPending ? "Đang gửi..." : "Gửi tin kiểm tra thực tế"}
                </button>
              </div>
              {testResult && (
                <div className="grid gap-2 sm:grid-cols-2 pt-1">
                  {testResult.map((r) => (
                    <div key={r.channel} className="rounded-lg border border-border bg-background/60 p-3 text-xs space-y-1">
                      <div className="flex items-center justify-between font-bold">
                        <span>{r.channel}</span>
                        <Tag tone={r.status === "DELIVERED" ? "success" : "sos"}>{r.status}</Tag>
                      </div>
                      <div className="text-[11px] text-muted-foreground flex justify-between">
                        <span className="truncate">{r.detail}</span>
                        <span className="font-mono text-emerald-400">{r.latencyMs}ms</span>
                      </div>
                    </div>
                  ))}
                </div>
              )}
            </div>
          </div>
        )}

        {/* TAB 3: TOC STAFF RBAC MANAGEMENT */}
        {activeTab === "staff" && (
          <div className="grid gap-4 lg:grid-cols-12">
            {/* Left: Staff List + Create Form */}
            <div className="lg:col-span-7 space-y-4">
              <div className="rounded-xl border border-border bg-card p-4 space-y-3">
                <div className="flex items-center gap-2 text-sm font-bold text-foreground">
                  <UserPlus className="h-4 w-4 text-sky-400" />
                  Tạo tài khoản Nhân sự Trực ca TOC (Lưu MongoDB)
                </div>
                <div className="grid gap-2.5 sm:grid-cols-2">
                  <input
                    type="text"
                    value={newName}
                    onChange={(e) => setNewName(e.target.value)}
                    placeholder="Họ và tên nhân sự..."
                    className="rounded-lg border border-border bg-background px-3 py-2 text-xs outline-none focus:border-primary"
                  />
                  <input
                    type="email"
                    value={newEmail}
                    onChange={(e) => setNewEmail(e.target.value)}
                    placeholder="Email đăng nhập (@safesolo.vn)..."
                    className="rounded-lg border border-border bg-background px-3 py-2 text-xs font-mono outline-none focus:border-primary"
                  />
                  <input
                    type="password"
                    value={newPassword}
                    onChange={(e) => setNewPassword(e.target.value)}
                    placeholder="Mật khẩu (>= 6 ký tự)..."
                    className="rounded-lg border border-border bg-background px-3 py-2 text-xs font-mono outline-none focus:border-primary"
                  />
                  <div className="flex gap-2">
                    <select
                      value={newRole}
                      onChange={(e) => setNewRole(e.target.value as typeof newRole)}
                      className="flex-1 rounded-lg border border-border bg-background px-2.5 py-2 text-xs outline-none"
                    >
                      <option value="dispatcher">Điều phối 115 (Dispatcher)</option>
                      <option value="moderator">Kiểm duyệt KYC (Moderator)</option>
                      <option value="superadmin">Quản trị hệ thống (Super Admin)</option>
                    </select>
                    <input
                      type="text"
                      value={newBadge}
                      onChange={(e) => setNewBadge(e.target.value)}
                      placeholder="Mã hiệu"
                      className="w-24 rounded-lg border border-border bg-background px-2.5 py-2 text-xs font-mono outline-none"
                    />
                  </div>
                </div>
                <div className="flex justify-end">
                  <button
                    type="button"
                    disabled={!newName.trim() || !newEmail.trim() || newPassword.length < 6 || createStaffMutation.isPending}
                    onClick={() => createStaffMutation.mutate()}
                    className="inline-flex items-center gap-1.5 rounded-lg bg-emerald-600 hover:bg-emerald-500 px-4 py-2 text-xs font-bold text-white disabled:opacity-50 cursor-pointer"
                  >
                    <ShieldCheck className="h-3.5 w-3.5" />
                    {createStaffMutation.isPending ? "Đang tạo..." : "Tạo tài khoản nhân sự"}
                  </button>
                </div>
              </div>

              <div className="overflow-hidden rounded-xl border border-border bg-card">
                <table className="w-full text-left text-xs">
                  <thead className="border-b border-border bg-muted/30 text-[11px] uppercase text-muted-foreground">
                    <tr>
                      <th className="px-3.5 py-2.5">Nhân sự</th>
                      <th className="px-3.5 py-2.5">Vai trò</th>
                      <th className="px-3.5 py-2.5">Trạng thái</th>
                      <th className="px-3.5 py-2.5 text-right">Quản lý</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y divide-border/60">
                    {staffList.map((s) => (
                      <tr key={s.id} className="hover:bg-accent/30">
                        <td className="px-3.5 py-2.5">
                          <div className="font-semibold text-foreground">{s.name}</div>
                          <div className="text-[10px] font-mono text-muted-foreground">
                            {s.email} · {s.badgeNumber}
                          </div>
                        </td>
                        <td className="px-3.5 py-2.5">
                          <Tag tone={s.role === "superadmin" ? "sos" : s.role === "dispatcher" ? "info" : "warning"}>
                            {s.role.toUpperCase()}
                          </Tag>
                        </td>
                        <td className="px-3.5 py-2.5">
                          <Tag tone={s.isActive ? "success" : "sos"}>
                            {s.isActive ? "Hoạt động" : "Đã khóa"}
                          </Tag>
                        </td>
                        <td className="px-3.5 py-2.5 text-right">
                          {s.source === "builtin" ? (
                            <span className="text-[10px] font-mono text-muted-foreground">Mặc định hệ thống</span>
                          ) : (
                            <button
                              type="button"
                              disabled={toggleStaffMutation.isPending}
                              onClick={() => toggleStaffMutation.mutate({ id: s.id, isActive: !s.isActive })}
                              className={`inline-flex items-center gap-1 rounded-md px-2.5 py-1 text-[11px] font-semibold cursor-pointer ${
                                s.isActive
                                  ? "border border-rose-500/40 bg-rose-500/15 text-rose-300 hover:bg-rose-500/25"
                                  : "border border-emerald-500/40 bg-emerald-500/15 text-emerald-300 hover:bg-emerald-500/25"
                              }`}
                            >
                              {s.isActive ? <Lock className="h-3 w-3" /> : <Unlock className="h-3 w-3" />}
                              {s.isActive ? "Khóa" : "Mở khóa"}
                            </button>
                          )}
                        </td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            </div>

            {/* Right: Recent Admin Auth Audit Log */}
            <div className="lg:col-span-5 rounded-xl border border-border bg-card p-4 space-y-3">
              <div className="flex items-center gap-2 text-sm font-bold text-foreground">
                <KeyRound className="h-4 w-4 text-amber-400" />
                Nhật ký Đăng nhập Cổng TOC gần nhất
              </div>
              <div className="space-y-2 max-h-[55vh] overflow-y-auto">
                {authLogs.length === 0 ? (
                  <p className="text-xs text-muted-foreground">Chưa có bản ghi đăng nhập nào.</p>
                ) : (
                  authLogs.map((log) => (
                    <div
                      key={log.id}
                      className="rounded-lg border border-border/70 bg-background/60 p-2.5 text-xs space-y-1"
                    >
                      <div className="flex items-center justify-between gap-2">
                        <span className="font-mono font-semibold text-foreground truncate">{log.email || "--"}</span>
                        <Tag tone={log.actionType === "ADMIN_TOC_LOGIN_SUCCESS" ? "success" : "sos"}>
                          {log.actionType === "ADMIN_TOC_LOGIN_SUCCESS" ? "THÀNH CÔNG" : "THẤT BẠI"}
                        </Tag>
                      </div>
                      <div className="flex items-center justify-between text-[10px] text-muted-foreground font-mono">
                        <span>IP: {log.ip || "--"}</span>
                        <span>{log.createdAt ? new Date(log.createdAt).toLocaleString("vi-VN") : "--"}</span>
                      </div>
                    </div>
                  ))
                )}
              </div>
            </div>
          </div>
        )}

        {/* TAB 4: DYNAMIC POLICY & AI THRESHOLD CONTROL CENTER (Nhóm 39) */}
        {activeTab === "policies" && (
          <div className="space-y-4">
            {/* Locked Safety Invariants Banner */}
            <div className="rounded-xl border border-emerald-500/35 bg-emerald-500/10 p-4 space-y-2">
              <div className="flex items-center justify-between gap-2">
                <div className="flex items-center gap-2 text-xs font-bold text-emerald-500">
                  <ShieldCheck className="h-4 w-4" />
                  4 BẤT BIẾN AN TOÀN KHÓA CỨNG (KHÔNG THỂ TẮT BẰNG CHÍNH SÁCH ĐỘNG)
                </div>
                <span className="font-mono text-[11px] font-bold text-emerald-500">
                  Policy v{policiesQuery.data?.data.activePolicy.version ?? 1}
                </span>
              </div>
              <div className="grid grid-cols-1 sm:grid-cols-2 gap-2">
                {(policiesQuery.data?.data.lockedInvariants ?? []).map((inv) => (
                  <div
                    key={inv.code}
                    className="flex items-center gap-2 rounded-lg border border-emerald-500/25 bg-card/80 px-2.5 py-1.5 text-[11px]"
                  >
                    <Lock className="h-3.5 w-3.5 text-emerald-500 shrink-0" />
                    <span className="font-medium text-foreground">{inv.labelVi}</span>
                  </div>
                ))}
              </div>
            </div>

            {!isSuperAdmin && (
              <div className="rounded-xl border border-amber-500/35 bg-amber-500/10 px-4 py-2.5 text-xs text-amber-500 flex items-center gap-2">
                <ShieldAlert className="h-4 w-4 shrink-0" />
                Chỉ tài khoản Tổng Chỉ huy (SuperAdmin) mới có quyền chỉnh sửa ngưỡng tác chiến AI &amp; SLA. Bạn đang ở chế độ chỉ đọc.
              </div>
            )}

            <div className="grid grid-cols-1 lg:grid-cols-12 gap-4">
              {/* Left: Dynamic Parameters Form */}
              <div className="lg:col-span-7 rounded-xl border border-border bg-card p-4 space-y-4">
                <div className="flex items-center justify-between border-b border-border pb-2.5">
                  <div>
                    <h3 className="text-sm font-bold text-foreground">
                      Thông số Ngưỡng AI &amp; SLA Đang Áp dụng Thời gian thực
                    </h3>
                    <p className="text-[11px] text-muted-foreground">
                      Mọi thay đổi được kiểm biên an toàn (Min–Max), phát sóng Socket tới toàn TOC và ghi nhật ký Diff.
                    </p>
                  </div>
                  {isSuperAdmin && (
                    <button
                      type="button"
                      onClick={() => {
                        if (window.confirm("Khôi phục toàn bộ ngưỡng AI & SLA về Chuẩn 115 mặc định?")) {
                          resetPoliciesMutation.mutate();
                        }
                      }}
                      disabled={resetPoliciesMutation.isPending}
                      className="inline-flex items-center gap-1.5 rounded-lg border border-amber-500/40 bg-amber-500/10 px-2.5 py-1.5 text-[11px] font-semibold text-amber-500 hover:bg-amber-500/20 cursor-pointer shrink-0"
                    >
                      <RotateCcw className="h-3.5 w-3.5" />
                      Chuẩn 115
                    </button>
                  )}
                </div>

                <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
                  {Object.entries(policiesQuery.data?.data.bounds ?? {}).map(([field, meta]) => {
                    const currentVal = policyDraft[field] ?? meta.default;
                    const isBool = meta.type === "boolean";

                    return (
                      <div
                        key={field}
                        className="rounded-lg border border-border/80 bg-background/50 p-3 space-y-1.5"
                      >
                        <div className="flex items-start justify-between gap-2">
                          <label className="text-xs font-semibold text-foreground leading-snug">
                            {meta.labelVi}
                          </label>
                          <span className="font-mono text-[10px] text-muted-foreground shrink-0">
                            {isBool ? "Bật/Tắt" : `${meta.min}–${meta.max}`}
                          </span>
                        </div>

                        {isBool ? (
                          <button
                            type="button"
                            disabled={!isSuperAdmin}
                            onClick={() =>
                              setPolicyDraft((prev) => ({ ...prev, [field]: !Boolean(currentVal) }))
                            }
                            className={`w-full rounded-md border px-2.5 py-1.5 text-xs font-bold cursor-pointer disabled:opacity-60 ${
                              currentVal
                                ? "border-emerald-500/40 bg-emerald-500/15 text-emerald-500"
                                : "border-border bg-muted text-muted-foreground"
                            }`}
                          >
                            {currentVal ? "ĐANG BẬT (ENABLED)" : "ĐANG TẮT (DISABLED)"}
                          </button>
                        ) : (
                          <input
                            type="number"
                            disabled={!isSuperAdmin}
                            min={meta.min}
                            max={meta.max}
                            step={
                              typeof meta.default === "number" && !Number.isInteger(meta.default)
                                ? 0.05
                                : 1
                            }
                            value={typeof currentVal === "number" ? currentVal : Number(meta.default)}
                            onChange={(e) => {
                              const parsed = Number(e.target.value);
                              if (!Number.isNaN(parsed)) {
                                setPolicyDraft((prev) => ({ ...prev, [field]: parsed }));
                              }
                            }}
                            className="w-full rounded-md border border-border bg-card px-2.5 py-1.5 font-mono text-xs text-foreground outline-none focus:border-primary disabled:opacity-60"
                          />
                        )}
                        <div className="text-[10px] text-muted-foreground font-mono">
                          Mặc định 115: {String(meta.default)}
                        </div>
                      </div>
                    );
                  })}
                </div>

                {isSuperAdmin && (
                  <div className="border-t border-border pt-3 space-y-2.5">
                    <input
                      type="text"
                      value={policyReason}
                      onChange={(e) => setPolicyReason(e.target.value)}
                      placeholder="Nhập lý do điều chỉnh chính sách (VD: Cao điểm bão đêm, siết ngưỡng gian lận)..."
                      className="w-full rounded-lg border border-border bg-background px-3 py-2 text-xs text-foreground outline-none focus:border-primary"
                    />
                    <button
                      type="button"
                      disabled={savePoliciesMutation.isPending}
                      onClick={() => savePoliciesMutation.mutate()}
                      className="w-full inline-flex items-center justify-center gap-2 rounded-lg bg-primary px-4 py-2.5 text-xs font-bold text-primary-foreground hover:bg-primary/90 disabled:opacity-50 cursor-pointer"
                    >
                      <Save className="h-4 w-4" />
                      {savePoliciesMutation.isPending
                        ? "Đang kiểm biên & lưu..."
                        : "Lưu & Áp dụng Tức thì (Ghi Diff Audit)"}
                    </button>
                  </div>
                )}
              </div>

              {/* Right: Policy Version Diff History */}
              <div className="lg:col-span-5 rounded-xl border border-border bg-card p-4 space-y-3">
                <div className="flex items-center gap-2 text-sm font-bold text-foreground">
                  <History className="h-4 w-4 text-sky-500" />
                  Lịch sử Thay đổi Chính sách (Before &rarr; After Diff)
                </div>
                <div className="space-y-2.5 max-h-[65vh] overflow-y-auto">
                  {(policiesQuery.data?.data.history ?? []).length === 0 ? (
                    <p className="text-xs text-muted-foreground">
                      Đang sử dụng bộ thông số Chuẩn 115 mặc định (chưa có lịch sử chỉnh sửa).
                    </p>
                  ) : (
                    (policiesQuery.data?.data.history ?? []).map((item) => (
                      <div
                        key={item.id}
                        className="rounded-lg border border-border/80 bg-background/60 p-3 text-xs space-y-1.5"
                      >
                        <div className="flex items-center justify-between gap-2">
                          <span className="font-mono font-bold text-primary">
                            Phiên bản v{item.version}
                          </span>
                          <span className="text-[10px] font-mono text-muted-foreground">
                            {new Date(item.createdAt).toLocaleString("vi-VN")}
                          </span>
                        </div>
                        <div className="text-[11px] font-medium text-foreground">
                          {item.changeReason || "Cập nhật chính sách"}
                        </div>
                        <div className="text-[10px] text-muted-foreground">
                          Người duyệt: {item.updatedBy?.name || "SuperAdmin"} (
                          {item.updatedBy?.badgeNumber || "TOC"})
                        </div>
                        {item.diffEntries.length > 0 && (
                          <div className="space-y-1 border-t border-border/60 pt-1.5 font-mono text-[10.5px]">
                            {item.diffEntries.map((d) => (
                              <div key={d.field} className="flex items-center justify-between gap-2">
                                <span className="text-muted-foreground truncate">{d.field}</span>
                                <span className="shrink-0">
                                  <span className="text-rose-500 line-through mr-1">
                                    {String(d.before)}
                                  </span>
                                  &rarr;{" "}
                                  <span className="text-emerald-500 font-bold">
                                    {String(d.after)}
                                  </span>
                                </span>
                              </div>
                            ))}
                          </div>
                        )}
                      </div>
                    ))
                  )}
                </div>
              </div>
            </div>
          </div>
        )}
      </div>
    </>
  );
}
