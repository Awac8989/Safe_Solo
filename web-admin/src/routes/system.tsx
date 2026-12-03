import { createFileRoute } from "@tanstack/react-router";
import { useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import {
  Activity,
  CheckCircle2,
  Cpu,
  Database,
  HardDrive,
  KeyRound,
  Lock,
  Mail,
  RefreshCw,
  Send,
  Server,
  ShieldCheck,
  Smartphone,
  Unlock,
  UserPlus,
  Users,
  Wifi,
  Zap,
} from "lucide-react";
import { Topbar } from "@/components/Topbar";
import { Tag } from "@/components/Badge";
import { testDispatchOmnichannel } from "@/lib/api";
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
  const [activeTab, setActiveTab] = useState<"infra" | "channels" | "staff">("infra");
  const [notice, setNotice] = useState<string | null>(null);
  const [errorMsg, setErrorMsg] = useState<string | null>(null);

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
          </div>
          <button
            type="button"
            onClick={() => {
              void healthQuery.refetch();
              if (activeTab === "staff") void staffQuery.refetch();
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
      </div>
    </>
  );
}
