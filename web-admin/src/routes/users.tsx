import { createFileRoute } from "@tanstack/react-router";
import { useMemo, useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import {
  Search,
  Shield,
  Phone,
  Clock3,
  MapPinned,
  Download,
  BadgeCheck,
  ShieldCheck,
  Award,
  AlertTriangle,
  CheckCircle2,
  Hourglass,
  Send,
  Footprints,
  HeartPulse,
  Lock,
  Unlock,
  Moon,
  Users,
} from "lucide-react";
import { Topbar } from "@/components/Topbar";
import { Tag } from "@/components/Badge";
import {
  fetchAdminUsers,
  pingUserCheckin,
  escalateUserGuardian,
  resetUserStrikesApi,
  createOfficialDocumentApi,
  type AdminUser,
  type OfficialDocumentItem,
} from "@/lib/api";
import { OfficialDocumentA4Modal } from "@/components/OfficialDocumentA4Modal";
import {
  adminVerifyUserSafeApi,
  fetchUserDeepProfile,
  updateUserAccountStatusApi,
} from "@/lib/realOpsApi";
import { exportWorkbook } from "@/lib/excel";

export const Route = createFileRoute("/users")({
  head: () => ({
    meta: [{ title: "Người dùng ứng dụng - SafeSolo Admin" }],
  }),
  component: UsersPage,
});

function UsersPage() {
  const queryClient = useQueryClient();
  const [query, setQuery] = useState("");
  const [roleFilter, setRoleFilter] = useState<"ALL" | "HERO" | "USER" | "SOS" | "WARNING" | "SLEEP" | "LOCKED">("ALL");
  const [selectedUserId, setSelectedUserId] = useState<string | null>(null);
  const [actionNotice, setActionNotice] = useState<string | null>(null);
  const [lockReason, setLockReason] = useState("");
  const [issuedUserDoc, setIssuedUserDoc] = useState<OfficialDocumentItem | null>(null);

  const issueUserWellnessDocMutation = useMutation({
    mutationFn: (userId: string) =>
      createOfficialDocumentApi({
        docType: "PHIEU_CANH_BAO_Y_TE_CONG_DONG",
        refEntityId: userId,
        operatorNotes: "Lập từ Hồ sơ chuyên sâu người dùng (ML-3 & Hồ sơ Y tế Nhóm 36).",
        autoSign: true,
        dispatchToApp: true,
      }),
    onSuccess: (res) => {
      setIssuedUserDoc(res.data);
      setActionNotice(`Đã ký ban hành Phiếu Theo dõi Y tế ${res.data.docNumber} & đẩy về App!`);
      setTimeout(() => setActionNotice(null), 5000);
    },
  });

  const usersQuery = useQuery({
    queryKey: ["admin-users"],
    queryFn: fetchAdminUsers,
    refetchInterval: 15000,
  });

  const pingCheckinMutation = useMutation({
    mutationFn: (userId: string) => pingUserCheckin(userId),
    onSuccess: (res) => {
      setActionNotice(res.data.message || "Đã gửi lời nhắc check-in 1-tap qua Telegram Bot!");
      setTimeout(() => setActionNotice(null), 3500);
      void queryClient.invalidateQueries({ queryKey: ["admin-users"] });
    },
  });

  const escalateGuardianMutation = useMutation({
    mutationFn: (userId: string) => escalateUserGuardian(userId),
    onSuccess: (res) => {
      setActionNotice(res.data.message || "Đã kích hoạt báo động khẩn cấp tới danh sách Guardian!");
      setTimeout(() => setActionNotice(null), 3500);
      void queryClient.invalidateQueries({ queryKey: ["admin-users"] });
    },
  });

  const resetStrikesMutation = useMutation({
    mutationFn: (userId: string) => resetUserStrikesApi(userId),
    onSuccess: (res) => {
      setActionNotice(`Đã gỡ cờ Anti-Prank & khôi phục tín nhiệm cho ${res.data.fullName}.`);
      setTimeout(() => setActionNotice(null), 3500);
      void queryClient.invalidateQueries({ queryKey: ["admin-users"] });
    },
  });

  const accountStatusMutation = useMutation({
    mutationFn: ({ userId, isActive, reason }: { userId: string; isActive: boolean; reason: string }) =>
      updateUserAccountStatusApi(userId, { isActive, reason }),
    onSuccess: (res) => {
      setLockReason("");
      setActionNotice(
        `Đã ${res.data.isActive ? "mở khóa" : "tạm khóa"} tài khoản ${res.data.fullName} (đã ghi Audit Log).`,
      );
      setTimeout(() => setActionNotice(null), 4000);
      void queryClient.invalidateQueries({ queryKey: ["admin-users"] });
      void queryClient.invalidateQueries({ queryKey: ["admin-user-deep-profile", res.data.userId] });
    },
  });

  const verifySafeMutation = useMutation({
    mutationFn: (userId: string) =>
      adminVerifyUserSafeApi(userId, "TOC xác nhận người dùng an toàn từ hồ sơ tài khoản"),
    onSuccess: (res) => {
      setActionNotice(`Đã xác nhận ${res.data.fullName} an toàn & cập nhật mốc điểm danh kế tiếp.`);
      setTimeout(() => setActionNotice(null), 4000);
      void queryClient.invalidateQueries({ queryKey: ["admin-users"] });
      void queryClient.invalidateQueries({ queryKey: ["admin-proactive-monitor"] });
    },
  });

  const users = usersQuery.data?.data ?? [];
  const heroesCount = useMemo(() => users.filter((u) => u.role === "hero").length, [users]);
  const regularCount = useMemo(() => users.filter((u) => u.role !== "hero").length, [users]);
  const sosCount = useMemo(() => users.filter((u) => u.currentStatus === "SOS").length, [users]);
  const warningCount = useMemo(() => users.filter((u) => u.currentStatus === "WARNING").length, [users]);
  const sleepingCount = useMemo(
    () =>
      users.filter((u) => u.sleepModeUntil && new Date(u.sleepModeUntil).getTime() > Date.now()).length,
    [users],
  );
  const lockedCount = useMemo(() => users.filter((u) => u.isActive === false).length, [users]);

  const filtered = useMemo(() => {
    let result = users;
    if (roleFilter === "HERO") {
      result = result.filter((u) => u.role === "hero");
    } else if (roleFilter === "USER") {
      result = result.filter((u) => u.role !== "hero");
    } else if (roleFilter === "SOS") {
      result = result.filter((u) => u.currentStatus === "SOS");
    } else if (roleFilter === "WARNING") {
      result = result.filter((u) => u.currentStatus === "WARNING");
    } else if (roleFilter === "SLEEP") {
      result = result.filter((u) => u.sleepModeUntil && new Date(u.sleepModeUntil).getTime() > Date.now());
    } else if (roleFilter === "LOCKED") {
      result = result.filter((u) => u.isActive === false);
    }

    const q = query.trim().toLowerCase();
    if (!q) {
      return result;
    }
    return result.filter((user) => {
      const haystack = `${user.fullName} ${user.phone} ${user.currentStatus} ${user.role}`.toLowerCase();
      return haystack.includes(q);
    });
  }, [query, users, roleFilter]);

  const selected = filtered.find((item) => item.id === selectedUserId) ?? filtered[0] ?? null;

  const deepProfileQuery = useQuery({
    queryKey: ["admin-user-deep-profile", selected?.id],
    queryFn: () => fetchUserDeepProfile(selected!.id),
    enabled: Boolean(selected?.id),
  });
  const deepProfile = deepProfileQuery.data?.data ?? null;

  const handleExport = () => {
    exportWorkbook("safesolo-admin-users.xlsx", [
      {
        name: "Người dùng",
        rows: filtered.map((user) => ({
          ID: user.id,
          "Họ tên": user.fullName,
          Email: user.email,
          "Số điện thoại": user.phone,
          Nguồn: formatSource(user.source),
          "Vai trò": formatRole(user),
          "Trạng thái": formatStatus(user.currentStatus),
          "Chu kỳ check-in (phút)": user.timerIntervalMinutes,
          "Quiet hours bắt đầu": user.quietHoursStart,
          "Quiet hours kết thúc": user.quietHoursEnd,
          "False alert grace (phút)": user.falseAlertGraceMinutes,
          "Mục tiêu bước/ngày": user.dailyStepGoal ?? 6000,
          "Bước hôm nay": user.dailyStepsHistory?.[0]?.steps ?? 0,
          "Check-in cuối": user.lastCheckInAt,
          "Deadline tiếp theo": user.nextCheckinDeadline,
          "Cập nhật cuối": user.updatedAt,
          "Tạo lúc": user.createdAt,
          "Guardian / liên hệ khẩn cấp": user.emergencyContacts
            .map((contact) => `${contact.name} - ${contact.relation} - ${contact.phone}`)
            .join(" | "),
        })),
      },
    ]);
  };

  return (
    <>
      <Topbar
        title="Người dùng ứng dụng"
        subtitle="Dữ liệu người dùng & hiệp sĩ SafeSolo đồng bộ trực tiếp từ MongoDB"
      />
      <div className="p-3 pb-0">
        {actionNotice && (
          <div className="flex items-center gap-2 rounded-xl border border-sky-500/40 bg-sky-950/40 p-3 text-xs font-semibold text-sky-300 backdrop-blur animate-in fade-in slide-in-from-top-2">
            <CheckCircle2 className="h-4 w-4 text-sky-400 shrink-0" />
            {actionNotice}
          </div>
        )}
      </div>
      <div className="grid flex-1 grid-cols-1 gap-3 p-3 lg:grid-cols-[1.1fr_0.9fr]">
        <section className="overflow-hidden rounded-xl border border-border bg-card">
          <div className="flex flex-col gap-3 border-b border-border px-4 py-3 md:flex-row md:items-center md:justify-between">
            <div>
              <h2 className="text-sm font-semibold">Danh sách người dùng & Hiệp sĩ</h2>
              <p className="text-[11px] text-muted-foreground">
                Hiển thị {filtered.length} / {users.length} hồ sơ thực tế
              </p>
            </div>
            <label className="flex items-center gap-2 rounded-lg border border-border bg-background/40 px-3 py-2 text-sm">
              <Search className="h-4 w-4 text-muted-foreground" />
              <input
                value={query}
                onChange={(event) => setQuery(event.target.value)}
                placeholder="Tìm theo tên, số điện thoại, trạng thái"
                className="w-72 bg-transparent outline-none placeholder:text-muted-foreground"
              />
            </label>
            <button
              onClick={handleExport}
              className="inline-flex items-center gap-2 rounded-lg border border-border bg-background/40 px-3 py-2 text-sm font-medium hover:bg-accent"
            >
              <Download className="h-4 w-4" />
              Xuất Excel
            </button>
          </div>

          {/* Quick Filter Tabs */}
          <div className="flex flex-wrap items-center gap-2 border-b border-border bg-background/30 px-4 py-2 text-xs">
            <button
              type="button"
              onClick={() => setRoleFilter("ALL")}
              className={`rounded-md px-3 py-1.5 font-medium transition ${
                roleFilter === "ALL"
                  ? "bg-primary text-primary-foreground shadow-sm"
                  : "text-muted-foreground hover:bg-accent hover:text-foreground"
              }`}
            >
              Tất cả ({users.length})
            </button>
            <button
              type="button"
              onClick={() => setRoleFilter("HERO")}
              className={`inline-flex items-center gap-1.5 rounded-md px-3 py-1.5 font-medium transition ${
                roleFilter === "HERO"
                  ? "bg-emerald-600 text-white shadow-sm"
                  : "text-muted-foreground hover:bg-accent hover:text-foreground"
              }`}
            >
              <ShieldCheck className="h-3.5 w-3.5 text-emerald-300" />
              Hiệp sĩ đã xác minh ({heroesCount})
            </button>
            <button
              type="button"
              onClick={() => setRoleFilter("USER")}
              className={`rounded-md px-3 py-1.5 font-medium transition ${
                roleFilter === "USER"
                  ? "bg-primary text-primary-foreground shadow-sm"
                  : "text-muted-foreground hover:bg-accent hover:text-foreground"
              }`}
            >
              Người dùng cần bảo vệ ({regularCount})
            </button>
            <button
              type="button"
              onClick={() => setRoleFilter("SOS")}
              className={`rounded-md px-2.5 py-1.5 font-medium transition ${
                roleFilter === "SOS"
                  ? "bg-rose-600 text-white"
                  : "text-rose-400 hover:bg-rose-950/30"
              }`}
            >
              Đang SOS ({sosCount})
            </button>
            <button
              type="button"
              onClick={() => setRoleFilter("WARNING")}
              className={`rounded-md px-2.5 py-1.5 font-medium transition ${
                roleFilter === "WARNING"
                  ? "bg-amber-600 text-white"
                  : "text-amber-400 hover:bg-amber-950/30"
              }`}
            >
              Quá hạn ({warningCount})
            </button>
            <button
              type="button"
              onClick={() => setRoleFilter("SLEEP")}
              className={`inline-flex items-center gap-1 rounded-md px-2.5 py-1.5 font-medium transition ${
                roleFilter === "SLEEP"
                  ? "bg-indigo-600 text-white"
                  : "text-indigo-300 hover:bg-indigo-950/30"
              }`}
            >
              <Moon className="h-3 w-3" /> Ngủ ({sleepingCount})
            </button>
            <button
              type="button"
              onClick={() => setRoleFilter("LOCKED")}
              className={`inline-flex items-center gap-1 rounded-md px-2.5 py-1.5 font-medium transition ${
                roleFilter === "LOCKED"
                  ? "bg-slate-600 text-white"
                  : "text-muted-foreground hover:bg-accent"
              }`}
            >
              <Lock className="h-3 w-3" /> Đang khóa ({lockedCount})
            </button>
          </div>

          {usersQuery.isLoading ? (
            <div className="p-4 text-sm text-muted-foreground">Đang tải danh sách người dùng...</div>
          ) : usersQuery.isError ? (
            <div className="p-4 text-sm text-sos">{usersQuery.error.message}</div>
          ) : (
            <div className="overflow-x-auto">
              <table className="w-full text-sm">
                <thead className="bg-background/40 text-[11px] uppercase tracking-wider text-muted-foreground">
                  <tr>
                    <th className="px-4 py-2 text-left font-medium">Họ tên & Vai trò</th>
                    <th className="px-4 py-2 text-left font-medium">Nguồn</th>
                    <th className="px-4 py-2 text-left font-medium">Trạng thái</th>
                    <th className="px-4 py-2 text-left font-medium">Chu kỳ</th>
                    <th className="px-4 py-2 text-left font-medium">Cập nhật</th>
                  </tr>
                </thead>
                <tbody>
                  {filtered.map((user) => (
                    <tr
                      key={user.id}
                      onClick={() => setSelectedUserId(user.id)}
                      className={`cursor-pointer border-t border-border transition ${
                        selected?.id === user.id ? "bg-info/5" : "hover:bg-accent/30"
                      }`}
                    >
                      <td className="px-4 py-3">
                        <div>
                          <div className="font-medium flex items-center gap-1.5">
                            {user.fullName}
                            {user.role === "hero" && (
                              <span className="inline-flex items-center gap-0.5 rounded bg-emerald-500/10 px-1.5 py-0.5 text-[10px] font-semibold text-emerald-400">
                                <BadgeCheck className="h-3 w-3 text-emerald-400" /> Hiệp sĩ
                              </span>
                            )}
                          </div>
                          <div className="text-[10px] text-muted-foreground flex items-center gap-2 mt-0.5">
                            <span>{user.phone || "Chưa có số điện thoại"}</span>
                            {user.role === "hero" && (
                              <span className="text-amber-400 font-medium">
                                ⭐ {user.trustScore ?? 4.9} ({user.rescuesCount ?? 0} cứu hộ)
                              </span>
                            )}
                          </div>
                        </div>
                      </td>
                      <td className="px-4 py-3">
                        <Tag tone="info">{formatSource(user.source)}</Tag>
                      </td>
                      <td className="px-4 py-3">
                        <Tag tone={statusTone(user.currentStatus)}>{formatStatus(user.currentStatus)}</Tag>
                      </td>
                      <td className="px-4 py-3">
                        {user.checkinMode !== "INTERVAL" && (user.checkinScheduleTimes?.length ?? 0) > 0 ? (
                          <span className="font-mono text-xs text-sky-300">
                            {user.checkinScheduleTimes!.join(", ")}
                          </span>
                        ) : (
                          <span>{Math.round(user.timerIntervalMinutes / 60)} giờ</span>
                        )}
                        {user.checkinStage && !["SAFE", "REMINDER"].includes(user.checkinStage) && (
                          <div className="text-[10px] font-semibold text-muted-foreground mt-0.5">
                            {formatCheckinStage(user.checkinStage)}
                          </div>
                        )}
                      </td>
                      <td className="px-4 py-3 text-muted-foreground">{formatDateTime(user.updatedAt)}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </section>

        <section className="overflow-hidden rounded-xl border border-border bg-card">
          {selected ? (
            <>
              <div className="border-b border-border px-4 py-3">
                <div className="flex items-center justify-between gap-3">
                  <div>
                    <h2 className="text-sm font-semibold flex items-center gap-2">
                      {selected.fullName}
                      {selected.role === "hero" && (
                        <span className="rounded bg-emerald-500/10 px-1.5 py-0.5 text-[10px] font-bold text-emerald-400">
                          HIỆP SĨ SAFESOLO
                        </span>
                      )}
                    </h2>
                    <p className="text-[11px] text-muted-foreground">
                      {selected.id} · {formatRole(selected)}
                    </p>
                  </div>
                  <Tag tone={statusTone(selected.currentStatus)}>{formatStatus(selected.currentStatus)}</Tag>
                </div>
              </div>

              {/* Hero Specific Credentials Panel */}
              {selected.role === "hero" && (
                <div className="mx-4 mt-4 rounded-xl border border-emerald-500/30 bg-emerald-950/20 p-3.5">
                  <div className="flex items-center justify-between">
                    <div className="flex items-center gap-2 text-xs font-semibold text-emerald-400">
                      <ShieldCheck className="h-4 w-4 text-emerald-400" />
                      Hồ sơ Hiệp sĩ phản ứng nhanh (Cộng đồng)
                    </div>
                    <span className="rounded-full bg-emerald-500/20 px-2 py-0.5 text-[10px] font-bold text-emerald-300">
                      ĐÃ XÁC THỰC
                    </span>
                  </div>
                  <div className="mt-2.5 grid grid-cols-3 gap-2 text-center text-xs">
                    <div className="rounded-lg bg-background/60 p-2 border border-border/60">
                      <div className="text-[10px] text-muted-foreground">Điểm tín nhiệm</div>
                      <div className="font-bold text-amber-400 mt-0.5">⭐ {selected.trustScore ?? 4.9} / 5.0</div>
                    </div>
                    <div className="rounded-lg bg-background/60 p-2 border border-border/60">
                      <div className="text-[10px] text-muted-foreground">Cứu hộ thành công</div>
                      <div className="font-bold text-emerald-400 mt-0.5">🏆 {selected.rescuesCount ?? 0} lượt</div>
                    </div>
                    <div className="rounded-lg bg-background/60 p-2 border border-border/60">
                      <div className="text-[10px] text-muted-foreground">Xác thực CCCD</div>
                      <div className="font-bold text-sky-400 mt-0.5">
                        {selected.isKycVerified ? "Đã duyệt KYC" : "Xác minh số ĐT"}
                      </div>
                    </div>
                  </div>
                </div>
              )}

              {/* Anti-Prank Strike & Trust Governance Panel */}
              {(selected.falseAlarmStrikes ?? 0) > 0 && (
                <div
                  data-testid="user-prank-strike-panel"
                  className="mx-4 mt-4 rounded-xl border border-orange-500/40 bg-orange-950/20 p-3.5 flex items-center justify-between gap-3"
                >
                  <div className="space-y-0.5 text-xs">
                    <div className="font-bold text-orange-300">
                      Cảnh báo Anti-Prank: {selected.falseAlarmStrikes} Strike
                      {selected.isPrankWatchlisted ? " · PRANK WATCHLIST (7 ngày)" : ""}
                    </div>
                    <p className="text-[11px] text-muted-foreground">
                      Chỉ áp dụng cho phá rối cố ý đã xác minh TOC · Không khóa quyền gọi cấp cứu 115.
                    </p>
                  </div>
                  <button
                    type="button"
                    data-testid="user-reset-strikes-btn"
                    disabled={resetStrikesMutation.isPending}
                    onClick={() => resetStrikesMutation.mutate(selected.id)}
                    className="shrink-0 rounded-lg bg-emerald-600 px-3 py-1.5 text-[11px] font-bold text-white hover:bg-emerald-500 disabled:opacity-60 cursor-pointer"
                  >
                    Gỡ cờ Strike
                  </button>
                </div>
              )}

              {/* Real Daily Steps Panel (Synced from SafeSolo Phone App) */}
              <div className="mx-4 mt-4 rounded-xl border border-emerald-500/25 bg-emerald-950/15 p-3.5 space-y-2.5">
                <div className="flex items-center justify-between gap-2">
                  <div className="flex items-center gap-2 text-xs font-semibold text-emerald-400">
                    <Footprints className="h-4 w-4 text-emerald-400" />
                    Bước chân hằng ngày (App SafeSolo)
                  </div>
                  <span className="rounded-full bg-emerald-500/15 border border-emerald-500/30 px-2 py-0.5 text-[10px] font-mono font-semibold text-emerald-300">
                    Mục tiêu {(selected.dailyStepGoal || 6000).toLocaleString("vi-VN")} bước
                  </span>
                </div>
                {(() => {
                  const goal = selected.dailyStepGoal || 6000;
                  const history = selected.dailyStepsHistory ?? [];
                  const latest = history[0] ?? null;
                  const todaySteps = latest?.steps ?? 0;
                  const pct = Math.min(100, Math.round((todaySteps / Math.max(goal, 1)) * 100));
                  return (
                    <div className="space-y-2">
                      <div className="flex items-baseline justify-between text-xs">
                        <div>
                          <span className="text-base font-bold font-mono text-foreground">
                            {todaySteps.toLocaleString("vi-VN")}
                          </span>
                          <span className="text-[11px] text-muted-foreground">
                            {" "}
                            / {goal.toLocaleString("vi-VN")} bước ({pct}%)
                          </span>
                        </div>
                        {latest && (
                          <span className="text-[10px] font-mono text-muted-foreground">
                            {latest.dayKey} · {latest.source || "PHONE"}
                          </span>
                        )}
                      </div>
                      <div className="h-1.5 w-full overflow-hidden rounded-full bg-background/80">
                        <div
                          className="h-full rounded-full bg-gradient-to-r from-emerald-500 to-sky-400 transition-all"
                          style={{ width: `${pct}%` }}
                        />
                      </div>
                      {history.length > 0 ? (
                        <div className="grid grid-cols-7 gap-1 pt-1">
                          {[...history].reverse().map((day) => {
                            const barPct = Math.max(
                              8,
                              Math.min(100, Math.round((day.steps / Math.max(goal, 1)) * 100)),
                            );
                            return (
                              <div
                                key={day.dayKey}
                                title={`${day.dayKey}: ${day.steps.toLocaleString("vi-VN")} bước`}
                                className="flex flex-col items-center gap-1"
                              >
                                <div className="flex h-10 w-full items-end rounded bg-background/60 p-0.5">
                                  <div
                                    className="w-full rounded-sm bg-emerald-500/80"
                                    style={{ height: `${barPct}%` }}
                                  />
                                </div>
                                <span className="text-[9px] font-mono text-muted-foreground">
                                  {day.dayKey.slice(5)}
                                </span>
                              </div>
                            );
                          })}
                        </div>
                      ) : (
                        <p className="text-[11px] text-muted-foreground">
                          Chưa có dữ liệu bước chân đồng bộ từ ứng dụng SafeSolo.
                        </p>
                      )}
                    </div>
                  );
                })()}
              </div>

              {/* DeadMan Switch & Check-in Protection Panel */}
              <div className="mx-4 mt-4 rounded-xl border border-sky-500/30 bg-sky-950/20 p-3.5 space-y-3">
                <div className="flex items-center justify-between">
                  <div className="flex items-center gap-2 text-xs font-semibold text-sky-400">
                    <Hourglass className="h-4 w-4 text-sky-400" />
                    Bảo Vệ DeadMan Switch &amp; Điểm Danh Định Kỳ
                  </div>
                  <span
                    className={`rounded-full px-2 py-0.5 text-[10px] font-bold ${
                      selected.currentStatus === "SOS"
                        ? "bg-rose-500/30 text-rose-300 border border-rose-500/50 animate-pulse"
                        : selected.currentStatus === "WARNING"
                        ? "bg-amber-500/30 text-amber-300 border border-amber-500/40"
                        : "bg-emerald-500/20 text-emerald-300 border border-emerald-500/30"
                    }`}
                  >
                    {selected.currentStatus === "SOS"
                      ? "BÁO ĐỘNG SOS"
                      : selected.currentStatus === "WARNING"
                      ? "QUÁ HẠN CHECK-IN"
                      : "ĐANG AN TOÀN"}
                  </span>
                </div>

                <div className="grid grid-cols-2 gap-2 text-xs">
                  <div className="rounded-lg bg-background/60 p-2.5 border border-border/60">
                    <div className="text-[10px] text-muted-foreground">Lịch điểm danh &amp; Giai đoạn</div>
                    <div className="font-semibold text-foreground mt-0.5 font-mono">
                      {selected.checkinEnabled === false
                        ? "Đã tắt Check-in"
                        : selected.checkinMode !== "INTERVAL" && (selected.checkinScheduleTimes?.length ?? 0) > 0
                          ? `Cố định: ${selected.checkinScheduleTimes!.join(", ")}`
                          : `Lặp ${Math.round(selected.timerIntervalMinutes / 60)} giờ`}
                    </div>
                    <div className="text-[10px] text-sky-300 mt-0.5">
                      {formatCheckinStage(selected.checkinStage)}
                      {selected.checkinPausedUntil && new Date(selected.checkinPausedUntil).getTime() > Date.now()
                        ? ` · Tạm nghỉ đến ${formatDateTime(selected.checkinPausedUntil)}`
                        : ""}
                    </div>
                  </div>
                  <div className="rounded-lg bg-background/60 p-2.5 border border-border/60">
                    <div className="text-[10px] text-muted-foreground">Deadline tiếp theo</div>
                    <div className="font-semibold text-sky-400 mt-0.5">
                      {formatDateTime(selected.nextCheckinDeadline)}
                    </div>
                    <div className="text-[10px] text-muted-foreground mt-0.5">
                      Cuối: {formatDateTime(selected.lastCheckInAt)}
                    </div>
                  </div>
                </div>

                {/* DeadMan Actions for Dispatcher */}
                <div className="flex flex-wrap items-center gap-2 pt-1 border-t border-border/40">
                  <button
                    type="button"
                    onClick={() => verifySafeMutation.mutate(selected.id)}
                    disabled={verifySafeMutation.isPending}
                    className="flex-1 inline-flex items-center justify-center gap-1.5 rounded-lg border border-emerald-500/40 bg-emerald-500/15 hover:bg-emerald-500/25 py-2 px-2.5 text-xs font-bold text-emerald-300 transition shadow disabled:opacity-50 cursor-pointer"
                  >
                    <CheckCircle2 className="h-3.5 w-3.5" />
                    {verifySafeMutation.isPending ? "Đang xử lý..." : "Xác nhận an toàn"}
                  </button>
                  <button
                    type="button"
                    onClick={() => pingCheckinMutation.mutate(selected.id)}
                    disabled={pingCheckinMutation.isPending}
                    className="flex-1 inline-flex items-center justify-center gap-1.5 rounded-lg border border-sky-500/40 bg-sky-500/15 hover:bg-sky-500/25 py-2 px-2.5 text-xs font-bold text-sky-300 transition shadow disabled:opacity-50 cursor-pointer"
                  >
                    <Send className="h-3.5 w-3.5" />
                    {pingCheckinMutation.isPending ? "Đang gửi..." : "Gửi Nhắc 1-Tap"}
                  </button>
                  <button
                    type="button"
                    onClick={() => escalateGuardianMutation.mutate(selected.id)}
                    disabled={escalateGuardianMutation.isPending}
                    className="flex-1 inline-flex items-center justify-center gap-1.5 rounded-lg border border-rose-500/40 bg-rose-500/15 hover:bg-rose-500/25 py-2 px-2.5 text-xs font-bold text-rose-300 transition shadow disabled:opacity-50 cursor-pointer"
                  >
                    <AlertTriangle className="h-3.5 w-3.5 text-rose-400" />
                    {escalateGuardianMutation.isPending ? "Đang báo..." : "Báo Người thân"}
                  </button>
                </div>
              </div>

              {/* Deep ICE Medical Profile + Real FriendConnection Guardian Network + Account Lock Control */}
              <div className="mx-4 mt-4 space-y-3">
                {/* ICE Medical Profile */}
                <div className="rounded-xl border border-rose-500/25 bg-rose-950/10 p-3.5 space-y-2 text-xs">
                  <div className="flex items-center justify-between">
                    <span className="font-semibold text-rose-300 flex items-center gap-1.5">
                      <HeartPulse className="h-4 w-4 text-rose-400" />
                      Hồ sơ Y tế khẩn cấp ICE (MedicalProfile)
                    </span>
                    <span className="font-mono text-[10px] font-bold text-rose-300">
                      Nhóm máu: {deepProfile?.medicalProfile?.bloodType || "Chưa cập nhật"}
                    </span>
                  </div>
                  {deepProfile?.medicalProfile ? (
                    <div className="grid gap-1.5 text-[11px]">
                      <div className="flex flex-wrap gap-2">
                        {(deepProfile.medicalProfile as Record<string, unknown>).bloodTypeVerified === true && (
                          <span className="rounded bg-emerald-500/20 px-1.5 py-0.5 text-[10px] font-bold text-emerald-300">
                            ✓ Nhóm máu đã xét nghiệm
                          </span>
                        )}
                        {(deepProfile.medicalProfile as Record<string, unknown>).bmi != null && (
                          <span className="rounded bg-slate-800 px-1.5 py-0.5 text-[10px] font-mono text-slate-200">
                            BMI: {String((deepProfile.medicalProfile as Record<string, unknown>).bmi)}
                          </span>
                        )}
                        {(deepProfile.medicalProfile as Record<string, unknown>).hasEpinephrineAutoInjector === true && (
                          <span className="rounded bg-rose-500/20 px-1.5 py-0.5 text-[10px] font-bold text-rose-300">
                            Có bút tiêm chống sốc (EpiPen)
                          </span>
                        )}
                      </div>
                      <div>
                        <span className="text-muted-foreground">Dị ứng: </span>
                        <span className="font-medium text-foreground">{deepProfile.medicalProfile.allergies}</span>
                      </div>
                      <div>
                        <span className="text-muted-foreground">Bệnh nền: </span>
                        <span className="font-medium text-foreground">{deepProfile.medicalProfile.medicalConditions}</span>
                      </div>
                      {deepProfile.medicalProfile.medications && (
                        <div>
                          <span className="text-muted-foreground">Thuốc đang dùng: </span>
                          <span className="font-medium text-foreground">{deepProfile.medicalProfile.medications}</span>
                        </div>
                      )}
                      {Boolean((deepProfile.medicalProfile as Record<string, unknown>).implantedDevices) && (
                        <div>
                          <span className="text-muted-foreground">Thiết bị cấy ghép: </span>
                          <span className="font-medium text-amber-300">
                            {String((deepProfile.medicalProfile as Record<string, unknown>).implantedDevices)}
                          </span>
                        </div>
                      )}
                    </div>
                  ) : (
                    <p className="text-[11px] text-muted-foreground">Người dùng chưa khai báo hồ sơ y tế ICE.</p>
                  )}
                </div>

                {/* Nhóm 38: ML-3 Wellness Drift & 1-Click Paperwork */}
                {Boolean((deepProfile as Record<string, unknown> | undefined)?.ml3WellnessInsight) && (() => {
                  const ml3 = (deepProfile as Record<string, unknown>).ml3WellnessInsight as {
                    riskLevel?: string;
                    riskPercent?: number;
                    friendlyMessage?: string;
                    personaCluster?: { labelVi?: string };
                  };
                  return (
                    <div className="rounded-xl border border-primary/30 bg-primary/10 p-3.5 space-y-2 text-xs">
                      <div className="flex items-center justify-between gap-2">
                        <span className="font-bold text-primary">
                          Đánh giá ML-3 (Thói quen &amp; Sức khỏe 7 ngày)
                        </span>
                        <span className="rounded-full bg-card px-2 py-0.5 font-mono text-[10px] font-bold">
                          {ml3.riskLevel || "STABLE"} · {ml3.riskPercent ?? 0}%
                        </span>
                      </div>
                      <p className="text-[11px] text-muted-foreground">
                        Cụm nhịp sinh hoạt: <b className="text-foreground">{ml3.personaCluster?.labelVi || "Tiêu chuẩn"}</b>
                      </p>
                      <p className="text-[11px] text-foreground/90">{ml3.friendlyMessage}</p>
                      <button
                        type="button"
                        disabled={issueUserWellnessDocMutation.isPending}
                        onClick={() => issueUserWellnessDocMutation.mutate(selected.id)}
                        className="inline-flex items-center gap-1.5 rounded-lg bg-primary px-3 py-1.5 text-[11px] font-bold text-primary-foreground hover:bg-primary/90 cursor-pointer"
                      >
                        Lập &amp; Ký Phiếu Can thiệp Y tế (P-YT)
                      </button>
                    </div>
                  );
                })()}

                {/* Real Guardian Network (FriendConnection) */}
                <div className="rounded-xl border border-border bg-background/40 p-3.5 space-y-2 text-xs">
                  <div className="flex items-center justify-between">
                    <span className="font-semibold text-foreground flex items-center gap-1.5">
                      <Users className="h-4 w-4 text-sky-400" />
                      Vòng tròn Bảo hộ thực tế (App FriendConnection)
                    </span>
                    <span className="font-mono text-[10px] text-muted-foreground">
                      {deepProfile?.guardianNetwork.length ?? 0} kết nối
                    </span>
                  </div>
                  {(deepProfile?.guardianNetwork ?? []).length > 0 ? (
                    <div className="space-y-1.5">
                      {(deepProfile?.guardianNetwork ?? []).map((g) => (
                        <div
                          key={g.connectionId}
                          className="flex items-center justify-between gap-2 rounded-lg border border-border/60 bg-card px-2.5 py-2"
                        >
                          <div className="min-w-0">
                            <div className="font-semibold text-foreground truncate">{g.fullName}</div>
                            <div className="text-[10px] text-muted-foreground font-mono">
                              {g.relationshipType === "GUARDIAN_SOS" ? "Người bảo hộ SOS" : g.relationshipType} · {g.phone || "--"}
                            </div>
                          </div>
                          {g.phone && (
                            <a
                              href={`tel:${g.phone}`}
                              className="inline-flex items-center gap-1 rounded-md bg-emerald-600/20 border border-emerald-500/35 px-2 py-1 text-[10px] font-bold text-emerald-300 hover:bg-emerald-600/30 shrink-0"
                            >
                              <Phone className="h-3 w-3" /> Gọi
                            </a>
                          )}
                        </div>
                      ))}
                    </div>
                  ) : (
                    <p className="text-[11px] text-muted-foreground">Chưa có kết nối bạn bè / bảo hộ hai chiều trong ứng dụng.</p>
                  )}
                </div>

                {/* Account Lock / Unlock Governance */}
                <div className="rounded-xl border border-border bg-background/40 p-3.5 space-y-2 text-xs">
                  <div className="flex items-center justify-between">
                    <span className="font-semibold text-foreground flex items-center gap-1.5">
                      {selected.isActive === false ? (
                        <Lock className="h-4 w-4 text-rose-400" />
                      ) : (
                        <Unlock className="h-4 w-4 text-emerald-400" />
                      )}
                      Trạng thái tài khoản: {selected.isActive === false ? "ĐANG TẠM KHÓA" : "ĐANG HOẠT ĐỘNG"}
                    </span>
                  </div>
                  <div className="flex gap-2">
                    <input
                      type="text"
                      value={lockReason}
                      onChange={(e) => setLockReason(e.target.value)}
                      placeholder="Nhập lý do khóa / mở khóa (lưu Audit Log)..."
                      className="flex-1 rounded-lg border border-border bg-background px-2.5 py-1.5 text-xs outline-none focus:border-primary"
                    />
                    <button
                      type="button"
                      disabled={accountStatusMutation.isPending}
                      onClick={() =>
                        accountStatusMutation.mutate({
                          userId: selected.id,
                          isActive: selected.isActive === false,
                          reason: lockReason.trim(),
                        })
                      }
                      className={`inline-flex items-center gap-1 rounded-lg px-3 py-1.5 text-xs font-bold text-white cursor-pointer disabled:opacity-50 ${
                        selected.isActive === false
                          ? "bg-emerald-600 hover:bg-emerald-500"
                          : "bg-rose-600 hover:bg-rose-500"
                      }`}
                    >
                      {selected.isActive === false ? <Unlock className="h-3.5 w-3.5" /> : <Lock className="h-3.5 w-3.5" />}
                      {selected.isActive === false ? "Mở khóa" : "Tạm khóa"}
                    </button>
                  </div>
                </div>
              </div>

              <div className="grid gap-3 p-4 md:grid-cols-2">
                <InfoBox icon={Phone} label="Số điện thoại" value={selected.phone || "Chưa có"} />
                <InfoBox icon={Clock3} label="Chu kỳ check-in" value={`${Math.round(selected.timerIntervalMinutes / 60)} giờ`} />
                <InfoBox
                  icon={Shield}
                  label="Quiet hours"
                  value={`${selected.quietHoursStart} - ${selected.quietHoursEnd}`}
                />
                <InfoBox
                  icon={MapPinned}
                  label="False alert grace"
                  value={`${selected.falseAlertGraceMinutes} phút`}
                />
              </div>

              <div className="border-t border-border px-4 py-4">
                <div className="mb-3 text-xs font-semibold uppercase tracking-wider text-muted-foreground">
                  Guardian / liên hệ khẩn cấp
                </div>
                <div className="space-y-2">
                  {selected.emergencyContacts.length > 0 ? (
                    selected.emergencyContacts.map((contact) => (
                      <div
                        key={`${contact.phone}-${contact.name}`}
                        className="rounded-lg border border-border bg-background/40 px-3 py-3"
                      >
                        <div className="font-medium">{contact.name}</div>
                        <div className="text-xs text-muted-foreground">
                          {contact.relation} · {contact.phone}
                        </div>
                      </div>
                    ))
                  ) : (
                    <div className="rounded-lg border border-dashed border-border px-3 py-4 text-sm text-muted-foreground">
                      Chưa có guardian nào trên hồ sơ này.
                    </div>
                  )}
                </div>

                <div className="mt-4 grid gap-2 text-xs text-muted-foreground">
                  <div>Check-in cuối: {formatDateTime(selected.lastCheckInAt)}</div>
                  <div>Deadline tiếp theo: {formatDateTime(selected.nextCheckinDeadline)}</div>
                  <div>Tạo lúc: {formatDateTime(selected.createdAt)}</div>
                </div>
              </div>
            </>
          ) : (
            <div className="p-6 text-sm text-muted-foreground">Chưa có người dùng để hiển thị.</div>
          )}
        </section>
      </div>
      {issuedUserDoc && (
        <OfficialDocumentA4Modal
          document={issuedUserDoc}
          onClose={() => setIssuedUserDoc(null)}
        />
      )}
    </>
  );
}

function statusTone(status: string) {
  if (status === "SOS") return "sos";
  if (status === "WARNING" || status === "REMINDER") return "warning";
  return "info";
}

function formatSource(source: AdminUser["source"]) {
  if (source === "mongo") return "MongoDB";
  if (source === "sqlite") return "SQLite";
  return "Legacy Store";
}

function formatRole(user: AdminUser) {
  if (user.role === "hero") return "Hiệp sĩ";
  if (user.role === "admin") return "Quản trị viên";
  return "Người dùng";
}

function formatStatus(status: string) {
  if (status === "SAFE") return "An toàn";
  if (status === "REMINDER") return "Nhắc nhở";
  if (status === "WARNING") return "Cảnh báo";
  if (status === "SOS") return "SOS";
  return status;
}

function formatCheckinStage(stage?: string) {
  switch (stage) {
    case "SAFE":
      return "Ổn định";
    case "REMINDER":
      return "Tầng 1 · Nhắc cá nhân";
    case "WELFARE_CHECK":
      return "Tầng 2 · Chờ người thân";
    case "ESCALATED_SOS":
      return "Tầng 3 · Mất liên lạc SOS";
    case "VAULT_72H":
      return "Tầng 4 · Quá hạn 72h";
    case "PAUSED":
      return "Đang tạm nghỉ";
    case "QUIET_DEFERRED":
      return "Giờ yên tĩnh";
    case "DORMANT":
      return "Ngủ đông (>14 ngày)";
    case "DISABLED":
      return "Đã tắt Check-in";
    default:
      return "Ổn định";
  }
}

function InfoBox({
  icon: Icon,
  label,
  value,
}: {
  icon: React.ComponentType<{ className?: string }>;
  label: string;
  value: string;
}) {
  return (
    <div className="rounded-lg border border-border bg-background/40 p-3">
      <div className="flex items-center gap-2 text-[11px] uppercase tracking-wider text-muted-foreground">
        <Icon className="h-3.5 w-3.5" /> {label}
      </div>
      <div className="mt-1 text-sm font-semibold">{value}</div>
    </div>
  );
}

function formatDateTime(value: string | null | undefined) {
  if (!value) return "Không có";
  return new Date(value).toLocaleString("vi-VN");
}
