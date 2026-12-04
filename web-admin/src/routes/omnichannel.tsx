import { createFileRoute } from "@tanstack/react-router";
import { useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import * as XLSX from "xlsx";
import {
  Activity,
  Bot,
  Check,
  CheckCircle2,
  Copy,
  Download,
  ExternalLink,
  Lock,
  Mail,
  QrCode,
  RefreshCw,
  RotateCcw,
  Send,
  ShieldAlert,
  ShieldCheck,
  Smartphone,
  Trash2,
  Wifi,
  Zap,
} from "lucide-react";
import { Topbar } from "@/components/Topbar";
import { Tag } from "@/components/Badge";
import { OfflineQrCode } from "@/components/OfflineQrCode";
import { useAdminAuth } from "@/context/AdminAuthContext";
import {
  broadcastTelegramAnnouncementApi,
  createTocTelegramBindLinkApi,
  fetchChannelHealth,
  fetchCommunicationLogs,
  fetchTelegramBotStats,
  fetchTocTelegramBindings,
  retryCommunicationLogApi,
  revokeTocTelegramBindingApi,
  runCommsTestScenarioApi,
  sendTocSlaDigestEmailApi,
} from "@/lib/api";

export const Route = createFileRoute("/omnichannel")({
  head: () => ({
    meta: [{ title: "Kênh Gmail & Telegram Bot Nghiệp Vụ - SafeSolo TOC" }],
  }),
  component: OmnichannelEnterprisePage,
});

const ROUTING_MATRIX = [
  {
    event: "Duress PIN Bí mật (P0_SILENT)",
    gmail: "CHỈ gửi Người thân + TOC (Cấm email nạn nhân, ẩn nút gọi, biểu ngữ báo 113)",
    telegram: "CHỈ gửi Người thân + TOC (Pin GPS, cấm gửi máy nạn nhân, khóa còi 100dB)",
    guardrail: "DURESS_FIREWALL",
  },
  {
    event: "SOS Khẩn cấp Y tế / Té ngã (P1)",
    gmail: "Gửi Người thân kèm Hồ sơ Y tế Nhóm 36 & 2 nút 1-Click HMAC ACK",
    telegram: "Pin GPS + Thẻ Người thân (ACK + ICE) & Thẻ Chỉ huy TOC (4 nút toc_cmd)",
    guardrail: "ACK_CANCELLABLE",
  },
  {
    event: "Tiền báo Cấp cứu Bệnh viện 115",
    gmail: "Phiếu Lâm sàng SBAR + DrugShield chống chỉ định thuốc + Link BB-115 QR",
    telegram: "Đồng bộ xác nhận bàn giao 115 tới Chỉ huy TOC",
    guardrail: "CLINICAL_SBAR",
  },
  {
    event: "Ký số Văn bản Pháp lý (6 loại)",
    gmail: "Tự động gửi văn bản ký số NĐ 30/2020 kèm link xác thực QR công khai",
    telegram: "Tự động nhắn số hiệu & nút mở xác thực QR tới Hiệp sĩ / Người dùng",
    guardrail: "HMAC_SHA256",
  },
  {
    event: "Điều phối Hiệp sĩ (Radar ML-4)",
    gmail: "Thư bổ nhiệm 6 Ngạch Nhóm 35 & Voucher HeroShield sau ca",
    telegram: "Tọa độ làm mờ Tier-1 trước nhận ca + Vòng đời ca + Nút HERO PANIC",
    guardrail: "TIER1_PRIVACY",
  },
  {
    event: "Vi phạm SLA P1 / Mở rộng Vòng 2",
    gmail: "Báo cáo Executive SLA Digest gửi SuperAdmin / Ban Điều hành",
    telegram: "Đẩy cảnh báo tự động tới Chỉ huy TOC kèm nút Mở Vòng 2 / Tiền báo 115",
    guardrail: "DEDUP_RETRY_3X",
  },
];

const TEST_SCENARIOS = [
  {
    code: "SOS_MEDICAL_115",
    label: "1. SOS Y tế Khẩn cấp (kèm 2 nút 1-Click ACK + Hồ sơ Nhóm 36)",
    desc: "Gửi Email chuẩn bệnh viện có nút xác nhận HMAC + Thẻ Telegram Người thân & TOC.",
  },
  {
    code: "DURESS_COVERT",
    label: "2. Cảnh báo Bí mật Duress PIN (Kiểm thử Tường lửa chống lộ)",
    desc: "Kiểm chứng biểu ngữ đỏ Cấm gọi nạn nhân & chặn gửi vào email nạn nhân.",
  },
  {
    code: "HOSPITAL_SBAR_115",
    label: "3. Tiền báo Lâm sàng SBAR gửi Bệnh viện 115 + DrugShield",
    desc: "Gửi mẫu SBAR chuẩn y khoa nổi bật cảnh báo Warfarin / dị ứng Penicillin + BB-115 QR.",
  },
  {
    code: "OFFICIAL_DOC",
    label: "4. Bàn giao Văn bản Ký số Hành chính (QĐ-KYC · NĐ 30/2020)",
    desc: "Gửi thông báo văn bản ký số HMAC-SHA256 kèm nút xác thực QR công khai.",
  },
  {
    code: "SLA_DIGEST",
    label: "5. Báo cáo SLA Ban Điều hành (Gmail) & Cảnh báo SLA (Telegram TOC)",
    desc: "Gửi tổng hợp chỉ số Readiness & vi phạm SLA hiện tại qua cả 2 kênh.",
  },
];

function statusTone(status: string): "success" | "warning" | "sos" | "info" {
  if (status === "ACKNOWLEDGED" || status === "DELIVERED") return "success";
  if (status === "FAILED" || status === "BLOCKED_BY_DURESS") return "sos";
  if (status === "SANDBOX" || status === "SKIPPED_DUPLICATE") return "info";
  return "warning";
}

function OmnichannelEnterprisePage() {
  const qc = useQueryClient();
  const { adminUser } = useAdminAuth();
  const isSuperAdmin = adminUser?.role === "superadmin";

  const [activeTab, setActiveTab] = useState<"setup" | "logs" | "architecture" | "testing">("setup");
  const [notice, setNotice] = useState<string | null>(null);
  const [errorMsg, setErrorMsg] = useState<string | null>(null);

  // Bind link state
  const [bindLinkData, setBindLinkData] = useState<{
    token: string;
    deepLink: string;
    expiresAt: string;
  } | null>(null);
  const [copiedBind, setCopiedBind] = useState(false);

  // Logs filter state
  const [channelFilter, setChannelFilter] = useState("ALL");
  const [roleFilter, setRoleFilter] = useState("ALL");
  const [statusFilter, setStatusFilter] = useState("ALL");

  // Testing state
  const [selectedScenario, setSelectedScenario] = useState("SOS_MEDICAL_115");
  const [testEmail, setTestEmail] = useState("");
  const [testTelegramChatId, setTestTelegramChatId] = useState("");
  const [digestEmail, setDigestEmail] = useState("");

  // Nhóm 42 Broadcast state
  const [broadcastGroup, setBroadcastGroup] = useState<"ALL_USERS" | "VERIFIED_HEROES" | "TOC_ADMINS">("ALL_USERS");
  const [broadcastTitle, setBroadcastTitle] = useState("");
  const [broadcastMessage, setBroadcastMessage] = useState("");

  const telegramStatsQuery = useQuery({
    queryKey: ["admin-telegram-bot-stats"],
    queryFn: fetchTelegramBotStats,
    refetchInterval: 20_000,
  });

  const broadcastMutation = useMutation({
    mutationFn: () =>
      broadcastTelegramAnnouncementApi({
        targetGroup: broadcastGroup,
        title: broadcastTitle.trim(),
        message: broadcastMessage.trim(),
      }),
    onSuccess: (res) => {
      setBroadcastTitle("");
      setBroadcastMessage("");
      setNotice(
        `Đã phát Thông báo Telegram Broadcast tới ${res.data.targetGroup}: ${res.data.deliveredCount}/${res.data.targetCount} thành công!`,
      );
      setTimeout(() => setNotice(null), 5500);
      void qc.invalidateQueries({ queryKey: ["admin-comms-logs"] });
    },
    onError: (err: Error) => setErrorMsg(err.message),
  });

  const channelsQuery = useQuery({
    queryKey: ["channel-health"],
    queryFn: fetchChannelHealth,
    refetchInterval: 15_000,
  });

  const bindingsQuery = useQuery({
    queryKey: ["admin-toc-telegram-bindings"],
    queryFn: fetchTocTelegramBindings,
    refetchInterval: 20_000,
  });

  const logsQuery = useQuery({
    queryKey: ["admin-comms-logs", channelFilter, roleFilter, statusFilter],
    queryFn: () =>
      fetchCommunicationLogs({
        channel: channelFilter,
        recipientRole: roleFilter,
        status: statusFilter,
        limit: 80,
      }),
    refetchInterval: 15_000,
  });

  const createBindMutation = useMutation({
    mutationFn: createTocTelegramBindLinkApi,
    onSuccess: (res) => {
      setBindLinkData(res.data);
      setNotice("Đã tạo mã QR & Deep-Link liên kết Telegram Chỉ huy TOC (hiệu lực 15 phút)!");
      setTimeout(() => setNotice(null), 5000);
    },
    onError: (err: Error) => setErrorMsg(err.message),
  });

  const revokeBindMutation = useMutation({
    mutationFn: (id: string) => revokeTocTelegramBindingApi(id),
    onSuccess: () => {
      setNotice("Đã thu hồi quyền nhận lệnh Telegram của cán bộ.");
      setTimeout(() => setNotice(null), 4000);
      void qc.invalidateQueries({ queryKey: ["admin-toc-telegram-bindings"] });
    },
    onError: (err: Error) => setErrorMsg(err.message),
  });

  const retryMutation = useMutation({
    mutationFn: (logId: string) => retryCommunicationLogApi(logId),
    onSuccess: () => {
      setNotice("Đã thực hiện gửi lại bản tin thành công!");
      setTimeout(() => setNotice(null), 4000);
      void qc.invalidateQueries({ queryKey: ["admin-comms-logs"] });
    },
    onError: (err: Error) => setErrorMsg(err.message),
  });

  const sendDigestMutation = useMutation({
    mutationFn: () => sendTocSlaDigestEmailApi(digestEmail.trim() || undefined),
    onSuccess: (res) => {
      setNotice(`Đã gửi Báo cáo SLA Ban Điều hành qua Gmail (Readiness ${res.data.readinessScore}/100)!`);
      setTimeout(() => setNotice(null), 5000);
      void qc.invalidateQueries({ queryKey: ["admin-comms-logs"] });
    },
    onError: (err: Error) => setErrorMsg(err.message),
  });

  const runScenarioMutation = useMutation({
    mutationFn: () =>
      runCommsTestScenarioApi({
        scenario: selectedScenario,
        targetEmail: testEmail.trim() || channelsQuery.data?.data.meta?.gmailAccount || undefined,
        targetTelegramChatId: testTelegramChatId.trim() || undefined,
      }),
    onSuccess: (res) => {
      setNotice(`Đã thực thi kịch bản ${res.data.scenario} (${res.data.incidentId}) — kiểm tra kết quả ở Sổ Nhật ký!`);
      setTimeout(() => setNotice(null), 5500);
      void qc.invalidateQueries({ queryKey: ["admin-comms-logs"] });
    },
    onError: (err: Error) => setErrorMsg(err.message),
  });

  const channels = channelsQuery.data?.data.channels ?? [];
  const meta = channelsQuery.data?.data.meta;
  const bindings = bindingsQuery.data?.data ?? [];
  const logsSummary = logsQuery.data?.data.summary;
  const logs = logsQuery.data?.data.logs ?? [];

  const handleExportLogsExcel = () => {
    const wb = XLSX.utils.book_new();
    const rows = logs.map((l) => ({
      ThoiGian: new Date(l.createdAt).toLocaleString("vi-VN"),
      Kenh: l.channel,
      Huong: l.direction,
      NghiepVu: l.templateType,
      VaiTro: l.recipientRole,
      DoiTuong: l.recipientMasked,
      MaCa: l.incidentId || "",
      SoVanBan: l.docNumber || "",
      TrangThai: l.status,
      DoTreMs: l.latencyMs,
      XacNhanACK: l.ackAction || "",
      NoiDung: l.subjectOrPreview,
    }));
    XLSX.utils.book_append_sheet(wb, XLSX.utils.json_to_sheet(rows), "NhatKy_TruyenTin");
    XLSX.writeFile(wb, `SafeSolo_CommunicationLog_${new Date().toISOString().slice(0, 10)}.xlsx`);
  };

  return (
    <>
      <Topbar
        title="Trung Tâm Điều Phối Gmail & Telegram Bot Nghiệp Vụ"
        subtitle="Kiến trúc 6 luồng Gmail 115 · Telegram Bot 4 vai trò 2 chiều (TOC Commander RBAC) · Tường lửa Duress & Sổ CommunicationLog"
      />

      <div className="space-y-4 p-4 pb-12">
        {notice && (
          <div className="flex items-center gap-2 rounded-xl border border-emerald-500/40 bg-emerald-500/10 px-4 py-2.5 text-xs font-semibold text-emerald-500">
            <CheckCircle2 className="h-4 w-4 shrink-0" />
            <span>{notice}</span>
          </div>
        )}
        {errorMsg && (
          <div className="rounded-xl border border-rose-500/40 bg-rose-500/10 px-4 py-2.5 text-xs font-semibold text-rose-500">
            {errorMsg}
          </div>
        )}

        {/* Top KPI Summary Strip */}
        <div className="grid grid-cols-2 sm:grid-cols-5 gap-3">
          <div className="rounded-xl border border-border bg-card p-3.5">
            <div className="text-[11px] text-muted-foreground">Tổng bản tin ghi nhận</div>
            <div className="font-mono text-2xl font-bold mt-1">{logsSummary?.total ?? 0}</div>
          </div>
          <div className="rounded-xl border border-border bg-card p-3.5">
            <div className="text-[11px] text-muted-foreground">Tỷ lệ giao thành công</div>
            <div className="font-mono text-2xl font-bold text-emerald-500 mt-1">
              {logsSummary?.deliveryRatePct ?? 100}%
            </div>
          </div>
          <div className="rounded-xl border border-border bg-card p-3.5">
            <div className="text-[11px] text-muted-foreground">Xác nhận ACK (2 chiều)</div>
            <div className="font-mono text-2xl font-bold text-sky-500 mt-1">
              {logsSummary?.acknowledged ?? 0}
            </div>
          </div>
          <div className="rounded-xl border border-border bg-card p-3.5">
            <div className="text-[11px] text-muted-foreground">Chỉ huy TOC trên Telegram</div>
            <div className="font-mono text-2xl font-bold text-primary mt-1">{bindings.length}</div>
          </div>
          <div className="rounded-xl border border-border bg-card p-3.5">
            <div className="text-[11px] text-muted-foreground">Độ trễ trung bình</div>
            <div className="font-mono text-2xl font-bold mt-1">
              {logsSummary?.avgLatencyMs ?? 0}ms
            </div>
          </div>
        </div>

        {/* Navigation Tabs */}
        <div className="flex flex-wrap items-center justify-between gap-2 border-b border-border pb-2.5">
          <div className="flex flex-wrap gap-2">
            {[
              { id: "setup", label: "Sức khỏe Kênh & Liên kết Bot TOC", icon: Bot },
              { id: "logs", label: "Sổ Nhật ký Truyền tin & ACK", icon: Activity },
              { id: "architecture", label: "Ma trận Định tuyến & Lá chắn", icon: ShieldCheck },
              { id: "testing", label: "Kiểm thử 5 Kịch bản Chuẩn 115", icon: Zap },
            ].map((tab) => (
              <button
                key={tab.id}
                type="button"
                onClick={() => setActiveTab(tab.id as typeof activeTab)}
                className={`inline-flex items-center gap-1.5 rounded-lg px-3 py-1.5 text-xs font-semibold cursor-pointer ${
                  activeTab === tab.id
                    ? "bg-primary text-primary-foreground"
                    : "border border-border bg-card text-muted-foreground hover:text-foreground"
                }`}
              >
                <tab.icon className="h-3.5 w-3.5" />
                {tab.label}
              </button>
            ))}
          </div>
          <button
            type="button"
            onClick={() => {
              void channelsQuery.refetch();
              void bindingsQuery.refetch();
              void logsQuery.refetch();
            }}
            className="inline-flex items-center gap-1.5 rounded-lg border border-border bg-card px-3 py-1.5 text-xs font-semibold hover:bg-accent cursor-pointer"
          >
            <RefreshCw className={`h-3.5 w-3.5 ${logsQuery.isFetching ? "animate-spin" : ""}`} />
            Đồng bộ
          </button>
        </div>

        {/* TAB 1: CHANNEL HEALTH & 1-TAP TOC TELEGRAM BINDING */}
        {activeTab === "setup" && (
          <div className="space-y-4">
            <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-4 gap-3">
              {channels.map((ch) => (
                <div key={ch.name} className="rounded-xl border border-border bg-card p-4 space-y-2">
                  <div className="flex items-center justify-between">
                    <span className="text-xs font-bold flex items-center gap-1.5">
                      {ch.name.includes("Gmail") ? (
                        <Mail className="h-4 w-4 text-rose-500" />
                      ) : ch.name.includes("Telegram") ? (
                        <Send className="h-4 w-4 text-sky-500" />
                      ) : ch.name.includes("Socket") ? (
                        <Wifi className="h-4 w-4 text-emerald-500" />
                      ) : (
                        <Smartphone className="h-4 w-4 text-amber-500" />
                      )}
                      {ch.name}
                    </span>
                    <Tag tone={ch.ok ? "success" : "warning"}>{ch.ok ? "SẴN SÀNG" : "CHỜ CẤU HÌNH"}</Tag>
                  </div>
                  <p className="text-[11px] text-muted-foreground">
                    {ch.vendor} · {ch.quota}
                  </p>
                </div>
              ))}
            </div>

            <div className="grid grid-cols-1 lg:grid-cols-12 gap-4">
              {/* Left: 1-Tap Deep-Link TOC Telegram Binding */}
              <div className="lg:col-span-6 rounded-xl border border-sky-500/35 bg-card p-4 space-y-3">
                <div className="flex items-center justify-between gap-2">
                  <div>
                    <h3 className="text-sm font-bold flex items-center gap-1.5">
                      <QrCode className="h-4 w-4 text-sky-500" />
                      Liên kết Telegram Chỉ Huy TOC 1-Chạm (RBAC)
                    </h3>
                    <p className="text-[11px] text-muted-foreground mt-0.5">
                      Kết nối tài khoản <strong>{adminUser?.name}</strong> ({adminUser?.badgeNumber}) với{" "}
                      <code>@{meta?.botUsername || "SFESOLOBot"}</code> để nhận cảnh báo P0/P1 &amp; bấm lệnh điều phối trực tiếp trên điện thoại.
                    </p>
                  </div>
                  <button
                    type="button"
                    disabled={createBindMutation.isPending}
                    onClick={() => createBindMutation.mutate()}
                    className="rounded-lg bg-sky-600 px-3 py-2 text-xs font-bold text-white hover:bg-sky-500 disabled:opacity-50 cursor-pointer shrink-0"
                  >
                    {createBindMutation.isPending ? "Đang tạo..." : "Tạo Mã Liên kết"}
                  </button>
                </div>

                {bindLinkData && (
                  <div className="rounded-xl border border-sky-500/30 bg-background/60 p-4 flex flex-col sm:flex-row items-center gap-4">
                    <OfflineQrCode
                      value={bindLinkData.deepLink}
                      size={132}
                      label="Quét mở Telegram Bot"
                    />
                    <div className="flex-1 min-w-0 space-y-2 text-xs">
                      <div className="font-bold text-sky-500">
                        Liên kết Deep-Link an toàn (Hiệu lực 15 phút):
                      </div>
                      <div className="rounded bg-card border border-border px-2.5 py-1.5 font-mono text-[11px] break-all">
                        {bindLinkData.deepLink}
                      </div>
                      <div className="flex flex-wrap gap-2">
                        <a
                          href={bindLinkData.deepLink}
                          target="_blank"
                          rel="noreferrer"
                          className="inline-flex items-center gap-1 rounded-md bg-sky-600 px-3 py-1.5 text-[11px] font-bold text-white hover:bg-sky-500"
                        >
                          <ExternalLink className="h-3 w-3" /> Mở Telegram &amp; Bấm Start
                        </a>
                        <button
                          type="button"
                          onClick={() => {
                            void navigator.clipboard?.writeText(bindLinkData.deepLink);
                            setCopiedBind(true);
                            setTimeout(() => setCopiedBind(false), 1800);
                          }}
                          className="inline-flex items-center gap-1 rounded-md border border-border bg-card px-2.5 py-1.5 text-[11px] font-semibold hover:bg-accent cursor-pointer"
                        >
                          {copiedBind ? <Check className="h-3 w-3 text-emerald-500" /> : <Copy className="h-3 w-3" />}
                          {copiedBind ? "Đã chép" : "Chép link"}
                        </button>
                      </div>
                    </div>
                  </div>
                )}

                <div className="border-t border-border pt-3 space-y-2">
                  <div className="text-xs font-bold">
                    Cán bộ TOC Đang Nhận Lệnh Trên Telegram ({bindings.length})
                  </div>
                  {bindings.length === 0 ? (
                    <p className="text-xs text-muted-foreground">
                      Chưa có cán bộ nào liên kết Telegram TOC. Bấm &ldquo;Tạo Mã Liên kết&rdquo; ở trên để kết nối trong 3 giây!
                    </p>
                  ) : (
                    <div className="space-y-1.5">
                      {bindings.map((b) => (
                        <div
                          key={b.id}
                          className="flex items-center justify-between gap-2 rounded-lg border border-border bg-background/50 px-3 py-2 text-xs"
                        >
                          <div className="min-w-0">
                            <div className="font-semibold truncate">
                              {b.name} <span className="font-mono text-[10px] text-primary">({b.badgeNumber})</span>
                            </div>
                            <div className="text-[10.5px] font-mono text-muted-foreground">
                              Chat ID: {b.telegramChatId} {b.telegramUsername ? `· @${b.telegramUsername}` : ""} · {b.role.toUpperCase()}
                            </div>
                          </div>
                          {isSuperAdmin && (
                            <button
                              type="button"
                              onClick={() => {
                                if (window.confirm(`Thu hồi quyền Telegram TOC của ${b.name}?`)) {
                                  revokeBindMutation.mutate(b.id);
                                }
                              }}
                              className="inline-flex items-center gap-1 rounded-md border border-rose-500/40 bg-rose-500/10 px-2 py-1 text-[10.5px] font-semibold text-rose-500 hover:bg-rose-500/20 cursor-pointer"
                            >
                              <Trash2 className="h-3 w-3" /> Thu hồi
                            </button>
                          )}
                        </div>
                      ))}
                    </div>
                  )}
                </div>
              </div>

              {/* Right: Gmail Enterprise SLA Digest & Config Overview */}
              <div className="lg:col-span-6 rounded-xl border border-border bg-card p-4 space-y-3">
                <h3 className="text-sm font-bold flex items-center gap-1.5">
                  <Mail className="h-4 w-4 text-rose-500" />
                  Hệ thống Gmail Chuẩn Nghiệp Vụ 115
                </h3>
                <div className="rounded-lg border border-border bg-background/60 p-3 text-xs space-y-1">
                  <div>
                    Tài khoản SMTP: <strong className="font-mono">{meta?.gmailAccount || "Chưa cấu hình"}</strong>
                  </div>
                  <div className="text-muted-foreground">
                    Đã bật: Inline CSS độ tương phản cao · 2 nút 1-Click HMAC ACK · Tường lửa Duress · Chống trùng 30s · Retry 3x Backoff · Tự động gửi Văn bản Ký số NĐ 30/2020.
                  </div>
                </div>

                <div className="border-t border-border pt-3 space-y-2">
                  <div className="text-xs font-bold">Gửi Báo cáo SLA &amp; Bàn Giao Ca Trực qua Gmail</div>
                  <p className="text-[11px] text-muted-foreground">
                    Tổng hợp chỉ số Sẵn sàng TOC, 3 chỉ số SLA (P1/KYC/Escrow), danh sách vi phạm và tình trạng chuỗi SHA-256.
                  </p>
                  <div className="flex gap-2">
                    <input
                      type="email"
                      value={digestEmail}
                      onChange={(e) => setDigestEmail(e.target.value)}
                      placeholder={meta?.gmailAccount || "Email nhận báo cáo Ban Điều hành..."}
                      className="flex-1 rounded-lg border border-border bg-background px-3 py-2 text-xs outline-none focus:border-primary"
                    />
                    <button
                      type="button"
                      disabled={sendDigestMutation.isPending}
                      onClick={() => sendDigestMutation.mutate()}
                      className="inline-flex items-center gap-1.5 rounded-lg bg-primary px-3.5 py-2 text-xs font-bold text-primary-foreground hover:bg-primary/90 disabled:opacity-50 cursor-pointer shrink-0"
                    >
                      <Mail className="h-3.5 w-3.5" />
                      {sendDigestMutation.isPending ? "Đang gửi..." : "Gửi SLA Digest"}
                    </button>
                  </div>
                </div>
              </div>
            </div>

            {/* Nhóm 42: Telegram Super-Bot 3.0 Ecosystem Stats & Live Broadcast */}
            <div className="grid grid-cols-1 lg:grid-cols-12 gap-4">
              <div className="lg:col-span-5 rounded-xl border border-border bg-card p-4 space-y-3">
                <div className="flex items-center justify-between gap-2">
                  <h3 className="text-sm font-bold flex items-center gap-1.5">
                    <Bot className="h-4 w-4 text-sky-500" />
                    Telegram Super-Bot 3.0 (@{telegramStatsQuery.data?.data.botUsername || "SFESOLOBot"})
                  </h3>
                  <Tag tone={telegramStatsQuery.data?.data.isConfigured ? "success" : "warning"}>
                    {telegramStatsQuery.data?.data.pollingActive ? "POLLING LIVE" : "READY"}
                  </Tag>
                </div>
                <div className="grid grid-cols-3 gap-2 text-center">
                  <div className="rounded-lg border border-border bg-background/60 p-2.5">
                    <div className="text-[10.5px] text-muted-foreground">Người dùng App</div>
                    <div className="font-mono text-lg font-bold text-sky-500">
                      {telegramStatsQuery.data?.data.linkedUsersCount ?? 0}
                    </div>
                  </div>
                  <div className="rounded-lg border border-border bg-background/60 p-2.5">
                    <div className="text-[10.5px] text-muted-foreground">Hiệp sĩ KYC</div>
                    <div className="font-mono text-lg font-bold text-emerald-500">
                      {telegramStatsQuery.data?.data.linkedHeroesCount ?? 0}
                    </div>
                  </div>
                  <div className="rounded-lg border border-border bg-background/60 p-2.5">
                    <div className="text-[10.5px] text-muted-foreground">Phiên QR 2 chiều</div>
                    <div className="font-mono text-lg font-bold text-primary">
                      {(telegramStatsQuery.data?.data.sessionStats.appQrSessionsApproved ?? 0) +
                        (telegramStatsQuery.data?.data.sessionStats.botQrClaimed ?? 0)}
                    </div>
                  </div>
                </div>
                <div className="flex items-center gap-3 rounded-lg border border-border bg-background/50 p-3">
                  <OfflineQrCode
                    value={telegramStatsQuery.data?.data.botUrl || "https://t.me/SFESOLOBot"}
                    size={88}
                    label="Mở Bot"
                  />
                  <div className="text-[11px] text-muted-foreground space-y-1">
                    <div className="font-semibold text-foreground">
                      Quét mở nhanh @{telegramStatsQuery.data?.data.botUsername || "SFESOLOBot"}
                    </div>
                    <div>
                      Hỗ trợ: Gửi ảnh PNG QR (<code>/qr</code>), Đăng nhập trực tiếp (<code>/login</code>), Tủ thuốc (<code>/meds</code>), Hồ sơ ICE (<code>/ice</code>), SoloCare AI (<code>/ask</code>), 8 công tắc Thông báo (<code>/notify</code>).
                    </div>
                  </div>
                </div>
              </div>

              <div className="lg:col-span-7 rounded-xl border border-border bg-card p-4 space-y-3">
                <div className="flex items-center justify-between gap-2">
                  <h3 className="text-sm font-bold flex items-center gap-1.5">
                    <Send className="h-4 w-4 text-primary" />
                    Phát Thông Báo Broadcast Telegram Theo Nhóm Vai Trò
                  </h3>
                  {!isSuperAdmin && <Tag tone="warning">Chỉ SuperAdmin</Tag>}
                </div>
                <div className="grid grid-cols-1 sm:grid-cols-3 gap-2">
                  <select
                    value={broadcastGroup}
                    onChange={(e) =>
                      setBroadcastGroup(e.target.value as "ALL_USERS" | "VERIFIED_HEROES" | "TOC_ADMINS")
                    }
                    className="rounded-lg border border-border bg-background px-3 py-2 text-xs"
                  >
                    <option value="ALL_USERS">Toàn bộ Người dùng đã liên kết</option>
                    <option value="VERIFIED_HEROES">Đội ngũ Hiệp sĩ KYC</option>
                    <option value="TOC_ADMINS">Ban Chỉ huy TOC</option>
                  </select>
                  <input
                    type="text"
                    value={broadcastTitle}
                    onChange={(e) => setBroadcastTitle(e.target.value)}
                    placeholder="Tiêu đề thông báo (VD: Cảnh báo mưa bão...)"
                    className="sm:col-span-2 rounded-lg border border-border bg-background px-3 py-2 text-xs outline-none focus:border-primary"
                  />
                </div>
                <textarea
                  rows={2}
                  value={broadcastMessage}
                  onChange={(e) => setBroadcastMessage(e.target.value)}
                  placeholder="Nhập nội dung thông báo cộng đồng / chỉ đạo tác chiến sẽ gửi tức thì qua Telegram..."
                  className="w-full rounded-lg border border-border bg-background px-3 py-2 text-xs outline-none focus:border-primary"
                />
                <div className="flex justify-end">
                  <button
                    type="button"
                    disabled={!isSuperAdmin || broadcastMutation.isPending || !broadcastTitle.trim() || !broadcastMessage.trim()}
                    onClick={() => broadcastMutation.mutate()}
                    className="inline-flex items-center gap-1.5 rounded-lg bg-sky-600 px-4 py-2 text-xs font-bold text-white hover:bg-sky-500 disabled:opacity-40 cursor-pointer"
                  >
                    <Send className="h-3.5 w-3.5" />
                    {broadcastMutation.isPending ? "Đang phát tin..." : "Phát Broadcast Telegram Ngay"}
                  </button>
                </div>
              </div>
            </div>
          </div>
        )}

        {/* TAB 2: COMMUNICATION LOGS & ACK TRACKER */}
        {activeTab === "logs" && (
          <div className="space-y-3">
            <div className="flex flex-wrap items-center justify-between gap-2">
              <div className="flex flex-wrap items-center gap-2">
                <select
                  value={channelFilter}
                  onChange={(e) => setChannelFilter(e.target.value)}
                  className="rounded-lg border border-border bg-card px-3 py-1.5 text-xs"
                >
                  <option value="ALL">Mọi kênh (Gmail &amp; Telegram)</option>
                  <option value="GMAIL">Chỉ Gmail SMTP</option>
                  <option value="TELEGRAM">Chỉ Telegram Bot</option>
                </select>
                <select
                  value={roleFilter}
                  onChange={(e) => setRoleFilter(e.target.value)}
                  className="rounded-lg border border-border bg-card px-3 py-1.5 text-xs"
                >
                  <option value="ALL">Mọi vai trò nhận</option>
                  <option value="GUARDIAN">Người bảo hộ</option>
                  <option value="TOC_ADMIN">Chỉ huy TOC</option>
                  <option value="HOSPITAL_115">Bệnh viện 115</option>
                  <option value="HERO">Hiệp sĩ KYC</option>
                  <option value="USER">Người dùng</option>
                </select>
                <select
                  value={statusFilter}
                  onChange={(e) => setStatusFilter(e.target.value)}
                  className="rounded-lg border border-border bg-card px-3 py-1.5 text-xs"
                >
                  <option value="ALL">Mọi trạng thái</option>
                  <option value="ACKNOWLEDGED">Đã xác nhận ACK</option>
                  <option value="DELIVERED">Đã giao (Delivered)</option>
                  <option value="FAILED">Lỗi gửi (Failed)</option>
                  <option value="BLOCKED_BY_DURESS">Chặn bởi Duress</option>
                  <option value="SANDBOX">Sandbox / Test</option>
                </select>
              </div>
              <button
                type="button"
                onClick={handleExportLogsExcel}
                disabled={logs.length === 0}
                className="inline-flex items-center gap-1.5 rounded-lg border border-emerald-500/40 bg-emerald-500/10 px-3 py-1.5 text-xs font-semibold text-emerald-500 hover:bg-emerald-500/20 disabled:opacity-50 cursor-pointer"
              >
                <Download className="h-3.5 w-3.5" /> Xuất Excel Nhật ký
              </button>
            </div>

            <div className="rounded-xl border border-border bg-card overflow-x-auto">
              <table className="w-full text-xs">
                <thead>
                  <tr className="border-b border-border bg-muted/20 text-left text-[11px] text-muted-foreground">
                    <th className="p-2.5">Thời gian</th>
                    <th className="p-2.5">Kênh / Hướng</th>
                    <th className="p-2.5">Nghiệp vụ / Vai trò</th>
                    <th className="p-2.5">Đích / Nội dung</th>
                    <th className="p-2.5 text-center">Trạng thái</th>
                    <th className="p-2.5 text-right">Độ trễ / Thao tác</th>
                  </tr>
                </thead>
                <tbody className="divide-y divide-border/60">
                  {logs.length === 0 ? (
                    <tr>
                      <td colSpan={6} className="p-8 text-center text-muted-foreground">
                        Chưa có bản ghi truyền tin nào khớp bộ lọc. Hãy chạy thử một kịch bản ở Tab 4!
                      </td>
                    </tr>
                  ) : (
                    logs.map((l) => (
                      <tr key={l.id} className="hover:bg-accent/20">
                        <td className="p-2.5 font-mono text-[10.5px] text-muted-foreground whitespace-nowrap">
                          {new Date(l.createdAt).toLocaleString("vi-VN")}
                        </td>
                        <td className="p-2.5 whitespace-nowrap">
                          <span className="font-bold text-foreground">{l.channel}</span>
                          <div className="text-[10px] font-mono text-muted-foreground">
                            {l.direction === "INBOUND_ACTION" ? "⬅ PHẢN HỒI 2 CHIỀU" : "➡ PHÁT ĐI"}
                          </div>
                        </td>
                        <td className="p-2.5">
                          <div className="font-mono font-semibold text-primary text-[11px]">{l.templateType}</div>
                          <div className="text-[10px] text-muted-foreground">{l.recipientRole}</div>
                        </td>
                        <td className="p-2.5 max-w-md">
                          <div className="font-semibold text-foreground truncate">{l.subjectOrPreview}</div>
                          <div className="text-[10px] font-mono text-muted-foreground truncate">
                            Đích: {l.recipientMasked}
                            {l.incidentId ? ` · Ca: ${l.incidentId.slice(0, 10)}` : ""}
                            {l.docNumber ? ` · VB: ${l.docNumber}` : ""}
                            {l.ackAction ? ` · ACK: ${l.ackAction}` : ""}
                          </div>
                          {l.errorMessage && (
                            <div className="text-[10px] text-rose-500 truncate">{l.errorMessage}</div>
                          )}
                        </td>
                        <td className="p-2.5 text-center">
                          <Tag tone={statusTone(l.status)}>{l.status}</Tag>
                        </td>
                        <td className="p-2.5 text-right whitespace-nowrap font-mono text-[11px]">
                          <div>{l.latencyMs}ms</div>
                          {l.canRetry && (
                            <button
                              type="button"
                              onClick={() => retryMutation.mutate(l.id)}
                              disabled={retryMutation.isPending}
                              className="mt-1 inline-flex items-center gap-1 rounded border border-amber-500/40 bg-amber-500/15 px-2 py-0.5 text-[10px] font-bold text-amber-500 hover:bg-amber-500/25 cursor-pointer"
                            >
                              <RotateCcw className="h-2.5 w-2.5" /> Gửi lại
                            </button>
                          )}
                        </td>
                      </tr>
                    ))
                  )}
                </tbody>
              </table>
            </div>
          </div>
        )}

        {/* TAB 3: BUSINESS ROUTING MATRIX & SAFETY FIREWALLS */}
        {activeTab === "architecture" && (
          <div className="space-y-4">
            <div className="grid grid-cols-1 md:grid-cols-3 gap-3">
              <div className="rounded-xl border border-rose-500/40 bg-rose-500/10 p-3.5 space-y-1">
                <div className="text-xs font-extrabold text-rose-500 flex items-center gap-1.5">
                  <Lock className="h-4 w-4" /> Tường Lửa Bí Mật (Duress Firewall)
                </div>
                <p className="text-[11px] text-muted-foreground leading-relaxed">
                  Tự động chặn tuyệt đối Gmail/Telegram gửi về hộp thư hoặc máy nạn nhân khi nhập mã Duress PIN; khóa cứng còi 100dB &amp; chuyển sang ghi âm ẩn Safe Vault.
                </p>
              </div>
              <div className="rounded-xl border border-emerald-500/40 bg-emerald-500/10 p-3.5 space-y-1">
                <div className="text-xs font-extrabold text-emerald-500 flex items-center gap-1.5">
                  <ShieldCheck className="h-4 w-4" /> Khóa Quyền &amp; Riêng Tư Tier-1
                </div>
                <p className="text-[11px] text-muted-foreground leading-relaxed">
                  Lệnh chỉ huy Telegram (`toc_cmd:`) bắt buộc xác thực RBAC từ `TocTelegramBinding`; Hiệp sĩ chỉ thấy tọa độ làm mờ Tier-1 cho tới khi xác nhận nhận ca.
                </p>
              </div>
              <div className="rounded-xl border border-sky-500/40 bg-sky-500/10 p-3.5 space-y-1">
                <div className="text-xs font-extrabold text-sky-500 flex items-center gap-1.5">
                  <ShieldAlert className="h-4 w-4" /> Chống Trùng &amp; Retry 3x Backoff
                </div>
                <p className="text-[11px] text-muted-foreground leading-relaxed">
                  Mọi bản tin đi qua `CommunicationHub` có khóa chống trùng 30–120s, tự thử lại khi lỗi mạng và dừng leo thang ngay khi Người thân bấm ACK từ Gmail hoặc Telegram.
                </p>
              </div>
            </div>

            <div className="rounded-xl border border-border bg-card overflow-x-auto">
              <table className="w-full text-xs">
                <thead>
                  <tr className="border-b border-border bg-muted/20 text-left text-[11px] text-muted-foreground">
                    <th className="p-3">Kịch bản Nghiệp vụ</th>
                    <th className="p-3">Luồng Gmail Chuẩn 115</th>
                    <th className="p-3">Luồng Telegram Bot Đa Vai Trò</th>
                    <th className="p-3 text-center">Lá chắn</th>
                  </tr>
                </thead>
                <tbody className="divide-y divide-border/60">
                  {ROUTING_MATRIX.map((row) => (
                    <tr key={row.event} className="hover:bg-accent/20">
                      <td className="p-3 font-bold text-foreground">{row.event}</td>
                      <td className="p-3 text-muted-foreground">{row.gmail}</td>
                      <td className="p-3 text-muted-foreground">{row.telegram}</td>
                      <td className="p-3 text-center">
                        <span className="rounded bg-primary/10 px-2 py-0.5 font-mono text-[10px] font-bold text-primary">
                          {row.guardrail}
                        </span>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          </div>
        )}

        {/* TAB 4: 5 BUSINESS SCENARIO LIVE TESTER */}
        {activeTab === "testing" && (
          <div className="grid grid-cols-1 lg:grid-cols-12 gap-4">
            <div className="lg:col-span-7 rounded-xl border border-border bg-card p-4 space-y-3">
              <h3 className="text-sm font-bold">Chọn 1 trong 5 Kịch bản Nghiệp vụ để Kiểm thử Thực tế</h3>
              <div className="space-y-2">
                {TEST_SCENARIOS.map((sc) => (
                  <button
                    key={sc.code}
                    type="button"
                    onClick={() => setSelectedScenario(sc.code)}
                    className={`w-full text-left rounded-xl border p-3 transition cursor-pointer ${
                      selectedScenario === sc.code
                        ? "border-primary bg-primary/10"
                        : "border-border bg-background/50 hover:bg-accent/30"
                    }`}
                  >
                    <div className="text-xs font-bold text-foreground">{sc.label}</div>
                    <div className="text-[11px] text-muted-foreground mt-0.5">{sc.desc}</div>
                  </button>
                ))}
              </div>
            </div>

            <div className="lg:col-span-5 rounded-xl border border-border bg-card p-4 space-y-3">
              <h3 className="text-sm font-bold">Đích Nhận Kiểm Thử</h3>
              <div className="space-y-2.5 text-xs">
                <div>
                  <label className="block font-semibold mb-1">Email nhận mẫu Gmail (mặc định dùng GMAIL_USER)</label>
                  <input
                    type="email"
                    value={testEmail}
                    onChange={(e) => setTestEmail(e.target.value)}
                    placeholder={meta?.gmailAccount || "vd: admin@gmail.com"}
                    className="w-full rounded-lg border border-border bg-background px-3 py-2 text-xs outline-none focus:border-primary"
                  />
                </div>
                <div>
                  <label className="block font-semibold mb-1">Telegram Chat ID Người bảo hộ (tùy chọn)</label>
                  <input
                    type="text"
                    value={testTelegramChatId}
                    onChange={(e) => setTestTelegramChatId(e.target.value)}
                    placeholder="Để trống nếu chỉ test gửi tới các TOC đã liên kết"
                    className="w-full rounded-lg border border-border bg-background px-3 py-2 text-xs font-mono outline-none focus:border-primary"
                  />
                </div>
                <button
                  type="button"
                  disabled={runScenarioMutation.isPending}
                  onClick={() => runScenarioMutation.mutate()}
                  className="w-full inline-flex items-center justify-center gap-2 rounded-lg bg-primary px-4 py-2.5 text-xs font-bold text-primary-foreground hover:bg-primary/90 disabled:opacity-50 cursor-pointer"
                >
                  <Send className="h-4 w-4" />
                  {runScenarioMutation.isPending ? "Đang phát kiểm thử..." : "Phát Kiểm Thử Kịch Bản Ngay"}
                </button>
                <p className="text-[11px] text-muted-foreground leading-relaxed">
                  Mọi kết quả gửi thử sẽ tự động ghi vào <strong>Sổ Nhật ký Truyền tin (Tab 2)</strong> để kiểm chứng độ trễ, mã SMTP/Telegram và nút 1-Click ACK!
                </p>
              </div>
            </div>
          </div>
        )}
      </div>
    </>
  );
}
