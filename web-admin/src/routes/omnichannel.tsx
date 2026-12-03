import { createFileRoute } from "@tanstack/react-router";
import { useState } from "react";
import { useMutation, useQuery } from "@tanstack/react-query";
import {
  Activity,
  AlertOctagon,
  ArrowRight,
  Bot,
  CheckCircle2,
  Download,
  Mail,
  Radio,
  Send,
  Smartphone,
  Sparkles,
  Wifi,
  Zap,
} from "lucide-react";
import { Topbar } from "@/components/Topbar";
import { Tag } from "@/components/Badge";
import {
  fetchChannelHealth,
  testDispatchOmnichannel,
  type TestDispatchPayload,
  type TestDispatchResult,
} from "@/lib/api";
import { exportWorkbook } from "@/lib/excel";

export const Route = createFileRoute("/omnichannel")({
  head: () => ({
    meta: [{ title: "Kênh Cảnh Báo & Kiểm Thử - SafeSolo Admin" }],
  }),
  component: OmnichannelPage,
});

const iconMap = {
  "Telegram Bot": Send,
  "Gmail SMTP": Mail,
  "Socket.IO Realtime": Wifi,
  "Android Device SMS": Smartphone,
} as const;

const channelLabelMap: Record<string, string> = {
  "Telegram Bot": "Telegram Bot (@SFESOLOBot)",
  "Gmail SMTP": "Gmail SMTP (Google)",
  "Socket.IO Realtime": "Socket.IO Realtime (Azure)",
  "Android Device SMS": "Android Device SMS (SIM)",
};

const TEST_TEMPLATES = [
  {
    label: "Mẫu 1: Kiểm tra SOS",
    victimName: "Kiểm tra hệ thống SOS",
    phoneNumber: "",
    address: "TP. Hồ Chí Minh",
    lat: 10.7769,
    lng: 106.7009,
    emergencyType: "KIỂM TRA KÊNH CẢNH BÁO SOS",
    medicalNotes: "Kiểm tra kết nối thực tế Telegram Bot & Gmail SMTP",
  },
  {
    label: "Mẫu 2: Kiểm tra Y tế",
    victimName: "Kiểm tra cảnh báo Y tế",
    phoneNumber: "",
    address: "Quận 1, TP. Hồ Chí Minh",
    lat: 10.7745,
    lng: 106.7032,
    emergencyType: "KIỂM TRA CẢNH BÁO Y TẾ KHẨN",
    medicalNotes: "Kiểm tra gửi tọa độ GPS & thông tin liên hệ khẩn",
  },
];

function OmnichannelPage() {
  const [victimName, setVictimName] = useState("");
  const [phoneNumber, setPhoneNumber] = useState("");
  const [targetEmail, setTargetEmail] = useState("");
  const [address, setAddress] = useState("");
  const [lat, setLat] = useState(10.7769);
  const [lng, setLng] = useState(106.7009);
  const [emergencyType, setEmergencyType] = useState("");
  const [medicalNotes, setMedicalNotes] = useState("");

  const [dispatchResult, setDispatchResult] = useState<TestDispatchResult["data"] | null>(null);

  const channelsQuery = useQuery({
    queryKey: ["channel-health"],
    queryFn: fetchChannelHealth,
    refetchInterval: 12000,
  });

  const channels = channelsQuery.data?.data.channels ?? [];
  const policy = channelsQuery.data?.data.policy ?? [];
  const meta = channelsQuery.data?.data.meta;
  const onlineCount = channels.filter((c) => c.ok).length;

  const testDispatchMutation = useMutation({
    mutationFn: () => {
      const payload: TestDispatchPayload = {
        victimName: victimName.trim() || "Kiểm tra hệ thống TOC",
        phoneNumber: phoneNumber.trim(),
        targetEmail: targetEmail.trim() || meta?.gmailAccount || "",
        address: address.trim() || "TP. Hồ Chí Minh",
        lat: Number(lat),
        lng: Number(lng),
        emergencyType: emergencyType.trim() || "KIỂM TRA KÊNH CẢNH BÁO",
        medicalNotes: medicalNotes.trim(),
      };
      return testDispatchOmnichannel(payload);
    },
    onSuccess: (res) => {
      setDispatchResult(res.data);
      void channelsQuery.refetch();
    },
  });

  const applyTemplate = (index: number) => {
    const p = TEST_TEMPLATES[index];
    setVictimName(p.victimName);
    setPhoneNumber(p.phoneNumber);
    if (!targetEmail && meta?.gmailAccount) {
      setTargetEmail(meta.gmailAccount);
    }
    setAddress(p.address);
    setLat(p.lat);
    setLng(p.lng);
    setEmergencyType(p.emergencyType);
    setMedicalNotes(p.medicalNotes);
  };

  const handleExport = () => {
    exportWorkbook("safesolo-admin-channels.xlsx", [
      {
        name: "Kênh",
        rows: channels.map((channel) => ({
          Tên: channelLabelMap[channel.name] || channel.name,
          Vendor: channel.vendor,
          "Hạn mức": channel.quota,
          "Thành công phần trăm": channel.success,
          "Ổn định": channel.ok ? "Có" : "Không",
          "Thứ tự dự phòng": channel.fallbackOrder,
          "Đã gửi": channel.sent,
        })),
      },
      {
        name: "Policy",
        rows: policy.map((step) => ({
          Bước: step.step,
          Kênh: channelLabelMap[step.name] || step.name,
          Tone: step.tone,
        })),
      },
    ]);
  };

  return (
    <>
      <Topbar
        title="Kênh Cảnh Báo & Kiểm Thử Hệ Thống"
        subtitle="Giám sát trạng thái các kênh thực tế: Telegram Bot (@SFESOLOBot) · Gmail SMTP · Socket.IO Realtime · Android Device SMS"
      />

      <div className="space-y-5 p-5 overflow-y-auto">
        {/* BANNER TRẠNG THÁI KÊNH THỰC TẾ */}
        <div className="rounded-2xl border border-border bg-card p-4 shadow-sm">
          <div className="flex flex-col md:flex-row items-start md:items-center justify-between gap-4">
            <div className="flex items-center gap-3">
              <div className="p-3 rounded-xl bg-blue-500/15 text-blue-400">
                <Radio className="h-6 w-6" />
              </div>
              <div>
                <div className="flex items-center gap-2">
                  <h2 className="text-sm font-bold text-foreground">Hạ Tầng Cảnh Báo Đa Kênh SafeSolo</h2>
                  <span
                    className={`rounded-full px-2 py-0.5 text-[10px] font-bold border ${
                      onlineCount === channels.length && channels.length > 0
                        ? "bg-emerald-500/15 text-emerald-400 border-emerald-500/30"
                        : "bg-amber-500/15 text-amber-400 border-amber-500/30"
                    }`}
                  >
                    {onlineCount}/{channels.length} KÊNH HOẠT ĐỘNG
                  </span>
                </div>
                <p className="text-xs text-muted-foreground mt-0.5">
                  Hiển thị trạng thái cấu hình và kết nối thực tế trên máy chủ Backend Azure.
                </p>
              </div>
            </div>

            <div className="flex flex-wrap items-center gap-2">
              <div className="flex items-center gap-1.5 rounded-lg border border-sky-500/30 bg-sky-950/30 px-3 py-1.5 text-xs text-sky-400 font-semibold">
                <Bot className="h-4 w-4" />
                Telegram: <strong>@{meta?.botUsername || "SFESOLOBot"}</strong>
              </div>
              <div className="flex items-center gap-1.5 rounded-lg border border-amber-500/30 bg-amber-950/30 px-3 py-1.5 text-xs text-amber-400 font-semibold">
                <Mail className="h-4 w-4" />
                Gmail: <strong>{meta?.gmailAccount || "Chưa cấu hình"}</strong>
              </div>
              <button
                onClick={handleExport}
                className="inline-flex items-center gap-1.5 rounded-lg border border-border bg-background px-3 py-1.5 text-xs font-semibold hover:bg-muted"
              >
                <Download className="h-3.5 w-3.5" />
                Xuất Excel
              </button>
            </div>
          </div>
        </div>

        {/* THẺ TRẠNG THÁI 4 KÊNH THỰC TẾ */}
        <div className="grid gap-3.5 md:grid-cols-2 xl:grid-cols-4">
          {channels.map((channel) => {
            const Icon = iconMap[channel.name as keyof typeof iconMap] || Smartphone;

            return (
              <div
                key={channel.name}
                className="rounded-2xl border border-border bg-card p-4 transition-all hover:border-primary/50 shadow-sm"
              >
                <div className="flex items-start justify-between">
                  <div className="flex items-center gap-2.5">
                    <div className="flex h-10 w-10 items-center justify-center rounded-xl bg-primary/10 text-primary">
                      <Icon className="h-5 w-5" />
                    </div>
                    <div>
                      <div className="text-xs font-bold">{channelLabelMap[channel.name] || channel.name}</div>
                      <div className="text-[10px] tracking-wider text-muted-foreground">{channel.vendor}</div>
                    </div>
                  </div>
                  <span
                    className={`h-2.5 w-2.5 rounded-full ${channel.ok ? "bg-emerald-500 shadow-[0_0_8px_rgba(16,185,129,0.6)]" : "bg-rose-500 shadow-[0_0_8px_rgba(244,63,94,0.6)]"}`}
                  />
                </div>

                <div className="mt-4 space-y-2.5">
                  <div className="flex items-center justify-between text-xs">
                    <span className="text-[10px] uppercase tracking-wider text-muted-foreground">Hạn mức</span>
                    <span className="font-mono font-semibold">{channel.quota}</span>
                  </div>

                  <div>
                    <div className="flex items-center justify-between text-[10px] uppercase tracking-wider text-muted-foreground mb-1">
                      <span>Trạng thái sẵn sàng</span>
                      <span className="font-bold text-foreground">{channel.success}%</span>
                    </div>
                    <div className="h-1.5 w-full overflow-hidden rounded-full bg-muted">
                      <div
                        className={`h-full ${channel.success >= 95 ? "bg-emerald-500" : "bg-amber-500"}`}
                        style={{ width: `${channel.success}%` }}
                      />
                    </div>
                  </div>

                  <div className="pt-1 flex items-center justify-between">
                    <Tag tone={channel.ok ? "success" : "sos"}>{channel.ok ? "Sẵn sàng" : "Chưa cấu hình"}</Tag>
                    {channel.sent > 0 && (
                      <span className="text-[11px] text-muted-foreground font-mono">Log: {channel.sent}</span>
                    )}
                  </div>
                </div>
              </div>
            );
          })}
        </div>

        {/* KIỂM THỬ GỬI CẢNH BÁO THỰC TẾ (TELEGRAM BOT + GMAIL SMTP) */}
        <div className="rounded-2xl border border-red-500/30 bg-gradient-to-br from-card via-card to-red-950/10 p-5 shadow-lg">
          <div className="flex flex-col md:flex-row items-start md:items-center justify-between gap-3 border-b border-border pb-4">
            <div className="flex items-center gap-2.5">
              <div className="p-2.5 rounded-xl bg-red-500/15 text-red-500">
                <AlertOctagon className="h-6 w-6" />
              </div>
              <div>
                <h3 className="text-base font-bold text-foreground">Kiểm Thử Gửi Cảnh Báo Thực Tế</h3>
                <p className="text-xs text-muted-foreground">
                  Gửi bản tin kiểm tra trực tiếp qua Telegram Bot API (@SFESOLOBot) và Gmail SMTP để xác nhận kết nối.
                </p>
              </div>
            </div>

            <div className="flex items-center gap-1.5 bg-muted/40 p-1 rounded-xl">
              <span className="text-[11px] text-muted-foreground font-semibold px-2">Điền nhanh:</span>
              {TEST_TEMPLATES.map((p, idx) => (
                <button
                  key={p.label}
                  type="button"
                  onClick={() => applyTemplate(idx)}
                  className="px-2.5 py-1 text-xs font-semibold rounded-lg text-muted-foreground hover:text-foreground hover:bg-background/60 transition-all cursor-pointer"
                >
                  {p.label}
                </button>
              ))}
            </div>
          </div>

          <div className="grid gap-4 md:grid-cols-3 mt-4">
            <div className="space-y-3 md:col-span-2">
              <div className="grid gap-3 sm:grid-cols-2">
                <div>
                  <label className="text-xs font-medium text-muted-foreground">Tên người cần hỗ trợ</label>
                  <input
                    type="text"
                    value={victimName}
                    onChange={(e) => setVictimName(e.target.value)}
                    placeholder="Nhập họ tên..."
                    className="mt-1 w-full rounded-lg border border-border bg-background px-3 py-2 text-xs font-semibold focus:outline-none focus:ring-1 focus:ring-primary"
                  />
                </div>
                <div>
                  <label className="text-xs font-medium text-muted-foreground">Số điện thoại</label>
                  <input
                    type="text"
                    value={phoneNumber}
                    onChange={(e) => setPhoneNumber(e.target.value)}
                    placeholder="09xxxxxxxx"
                    className="mt-1 w-full rounded-lg border border-border bg-background px-3 py-2 text-xs font-mono font-semibold focus:outline-none focus:ring-1 focus:ring-primary"
                  />
                </div>
              </div>

              <div className="grid gap-3 sm:grid-cols-2">
                <div>
                  <label className="text-xs font-medium text-muted-foreground">Email nhận kiểm thử (Gmail SMTP)</label>
                  <input
                    type="email"
                    value={targetEmail}
                    onChange={(e) => setTargetEmail(e.target.value)}
                    placeholder={meta?.gmailAccount || "email@domain.com"}
                    className="mt-1 w-full rounded-lg border border-border bg-background px-3 py-2 text-xs font-semibold focus:outline-none focus:ring-1 focus:ring-primary"
                  />
                </div>
                <div>
                  <label className="text-xs font-medium text-muted-foreground">Phân loại sự cố</label>
                  <input
                    type="text"
                    value={emergencyType}
                    onChange={(e) => setEmergencyType(e.target.value)}
                    placeholder="Ví dụ: KIỂM TRA KÊNH CẢNH BÁO"
                    className="mt-1 w-full rounded-lg border border-border bg-background px-3 py-2 text-xs font-semibold focus:outline-none focus:ring-1 focus:ring-primary"
                  />
                </div>
              </div>

              <div>
                <label className="text-xs font-medium text-muted-foreground">Địa chỉ &amp; Tọa độ GPS</label>
                <div className="mt-1 flex gap-2">
                  <input
                    type="text"
                    value={address}
                    onChange={(e) => setAddress(e.target.value)}
                    placeholder="Nhập địa chỉ..."
                    className="w-full rounded-lg border border-border bg-background px-3 py-2 text-xs font-semibold focus:outline-none focus:ring-1 focus:ring-primary"
                  />
                  <input
                    type="number"
                    step="0.0001"
                    value={lat}
                    onChange={(e) => setLat(Number(e.target.value))}
                    className="w-24 rounded-lg border border-border bg-background px-2 py-2 text-xs font-mono font-semibold"
                    placeholder="Lat"
                  />
                  <input
                    type="number"
                    step="0.0001"
                    value={lng}
                    onChange={(e) => setLng(Number(e.target.value))}
                    className="w-24 rounded-lg border border-border bg-background px-2 py-2 text-xs font-mono font-semibold"
                    placeholder="Lng"
                  />
                </div>
              </div>

              <div>
                <label className="text-xs font-medium text-muted-foreground">Ghi chú y tế / Nội dung đính kèm</label>
                <input
                  type="text"
                  value={medicalNotes}
                  onChange={(e) => setMedicalNotes(e.target.value)}
                  placeholder="Ghi chú ngắn gọn (tùy chọn)..."
                  className="mt-1 w-full rounded-lg border border-border bg-background px-3 py-2 text-xs font-semibold focus:outline-none focus:ring-1 focus:ring-primary"
                />
              </div>

              <div className="pt-1 flex items-center justify-between gap-3">
                <div className="text-[11px] text-muted-foreground">
                  Gửi trực tiếp qua Telegram Bot API và Google SMTP (không tạo kết quả giả lập).
                </div>
                <button
                  id="btn-test-dispatch-all"
                  onClick={() => testDispatchMutation.mutate()}
                  disabled={testDispatchMutation.isPending}
                  className="flex items-center gap-2 rounded-xl bg-gradient-to-r from-red-600 via-rose-600 to-amber-600 hover:from-red-700 hover:to-amber-700 text-white px-5 py-2.5 text-xs font-bold shadow-lg transition-all disabled:opacity-50 shrink-0 cursor-pointer"
                >
                  <Zap className="h-4 w-4" />
                  {testDispatchMutation.isPending ? "Đang gửi..." : "GỬI KIỂM THỬ THỰC TẾ"}
                </button>
              </div>
            </div>

            {/* KẾT QUẢ PHẢN HỒI THỰC TẾ */}
            <div className="rounded-xl border border-border bg-background/80 p-4 flex flex-col justify-between">
              <div>
                <div className="flex items-center justify-between border-b border-border pb-2 mb-3">
                  <span className="text-xs font-bold text-foreground flex items-center gap-1.5">
                    <Activity className="h-3.5 w-3.5 text-primary" />
                    Kết Quả Phản Hồi Thực Tế
                  </span>
                  {dispatchResult && (
                    <span className="text-[10px] font-mono text-emerald-400 font-bold">
                      {dispatchResult.testLogId}
                    </span>
                  )}
                </div>

                {dispatchResult ? (
                  <div className="space-y-2.5">
                    {dispatchResult.channels.map((ch) => (
                      <div
                        key={ch.channel}
                        className="rounded-lg border border-border bg-card p-2.5 text-xs space-y-1"
                      >
                        <div className="flex items-center justify-between">
                          <span className="font-bold text-foreground flex items-center gap-1.5">
                            {ch.channel === "Telegram Bot" && <Send className="h-3.5 w-3.5 text-sky-400" />}
                            {ch.channel === "Gmail SMTP" && <Mail className="h-3.5 w-3.5 text-amber-400" />}
                            {ch.channel}
                          </span>
                          <Tag tone={ch.status === "DELIVERED" ? "success" : ch.status === "NOT_CONFIGURED" ? "warning" : "sos"}>
                            {ch.status}
                          </Tag>
                        </div>
                        <div className="flex items-center justify-between text-[11px] text-muted-foreground">
                          <span className="truncate max-w-[160px]">{ch.detail}</span>
                          <span className="font-mono text-emerald-400 font-bold">{ch.latencyMs}ms</span>
                        </div>
                      </div>
                    ))}
                  </div>
                ) : (
                  <div className="h-48 flex flex-col items-center justify-center text-center p-4 text-muted-foreground">
                    <Sparkles className="h-8 w-8 text-primary/40 mb-2" />
                    <p className="text-xs font-medium">Chưa có lượt kiểm thử nào</p>
                    <p className="text-[11px] text-muted-foreground mt-1">
                      Nhập thông tin và bấm nút bên trái để kiểm tra Telegram Bot &amp; Gmail SMTP.
                    </p>
                  </div>
                )}
              </div>

              {dispatchResult && (
                <div className="mt-3 pt-2 border-t border-border flex items-center justify-between text-[11px] text-muted-foreground">
                  <span>Thời điểm: {new Date(dispatchResult.dispatchedAt).toLocaleTimeString("vi-VN")}</span>
                  <span className="text-emerald-400 font-bold flex items-center gap-1">
                    <CheckCircle2 className="h-3.5 w-3.5" /> Đã ghi nhật ký
                  </span>
                </div>
              )}
            </div>
          </div>
        </div>

        {/* LUỒNG DỰ PHÒNG THỰC TẾ */}
        <div className="rounded-2xl border border-border bg-card p-5 shadow-sm">
          <div className="flex items-center justify-between">
            <div>
              <h2 className="text-sm font-bold">Thứ Tự Kênh Phát Cảnh Báo Thực Tế</h2>
              <p className="text-xs text-muted-foreground mt-0.5">
                Phối hợp song song máy chủ Azure (Telegram, Gmail, Socket.IO) và SMS trực tiếp từ SIM thiết bị Android khi mất mạng.
              </p>
            </div>
            <Tag tone="info">{policy.length} kênh thực tế</Tag>
          </div>

          <div className="mt-4 flex flex-wrap items-center gap-3">
            {policy.map((step, index) => (
              <div key={step.step} className="flex items-center gap-3">
                <div className="rounded-xl border border-border bg-background/80 px-4 py-3 text-xs font-semibold shadow-sm">
                  <div className="text-[10px] uppercase tracking-wider text-muted-foreground">
                    Kênh {step.step}
                  </div>
                  <div className="font-bold text-foreground text-sm mt-0.5">
                    {channelLabelMap[step.name] || step.name}
                  </div>
                  <div className="mt-1.5 flex items-center gap-1.5">
                    <Tag tone={step.tone as "info" | "warning" | "sos"}>
                      {step.step === 1
                        ? "Tức thì (Telegram)"
                        : step.step === 2
                          ? "Song song (Email)"
                          : step.step === 3
                            ? "Realtime (TOC)"
                            : "Offline Fallback (SIM)"}
                    </Tag>
                  </div>
                </div>
                {index < policy.length - 1 && <ArrowRight className="h-5 w-5 text-muted-foreground shrink-0" />}
              </div>
            ))}
          </div>
        </div>
      </div>
    </>
  );
}
