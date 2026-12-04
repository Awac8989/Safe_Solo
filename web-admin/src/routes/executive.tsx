import { createFileRoute, useNavigate } from "@tanstack/react-router";
import { useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import * as XLSX from "xlsx";
import {
  Activity,
  AlertTriangle,
  ArrowRight,
  BrainCircuit,
  CheckCircle2,
  Clock,
  FileSignature,
  FileSpreadsheet,
  Gauge,
  Lock,
  Mail,
  RefreshCw,
  ShieldAlert,
  ShieldCheck,
  SlidersHorizontal,
  Users,
} from "lucide-react";
import { Topbar } from "@/components/Topbar";
import { Tag } from "@/components/Badge";
import { OfficialDocumentA4Modal } from "@/components/OfficialDocumentA4Modal";
import { useAdminRealtime } from "@/context/AdminRealtimeContext";
import {
  createOfficialDocumentApi,
  fetchExecutiveSummary,
  sendTocSlaDigestEmailApi,
  signOfficialDocumentApi,
  type OfficialDocumentItem,
} from "@/lib/api";

export const Route = createFileRoute("/executive")({
  head: () => ({
    meta: [{ title: "Tổng quan Ban Điều hành & SLA 115 - SafeSolo TOC" }],
  }),
  component: ExecutiveCommandCenterPage,
});

function slaTone(status: string): "success" | "warning" | "sos" {
  if (status === "HEALTHY" || status === "GREEN") return "success";
  if (status === "AT_RISK" || status === "AMBER") return "warning";
  return "sos";
}

function slaLabel(status: string): string {
  if (status === "HEALTHY" || status === "GREEN") return "ĐẠT CHUẨN";
  if (status === "AT_RISK" || status === "AMBER") return "CẢNH BÁO";
  return "VI PHẠM SLA";
}

function ExecutiveCommandCenterPage() {
  const navigate = useNavigate();
  const queryClient = useQueryClient();
  const { connected, latencyMs, onlineOperators, caseClaims } = useAdminRealtime();
  const [issuedReportDoc, setIssuedReportDoc] = useState<OfficialDocumentItem | null>(null);
  const [notice, setNotice] = useState<string | null>(null);

  const summaryQuery = useQuery({
    queryKey: ["admin-executive-summary"],
    queryFn: fetchExecutiveSummary,
    refetchInterval: 15_000,
  });

  const data = summaryQuery.data?.data;

  const generateShiftReportMutation = useMutation({
    mutationFn: () =>
      createOfficialDocumentApi({
        docType: "BAO_CAO_TONG_HOP_CA_TRUC_TOC",
        title: `Báo cáo Điều hành SLA & Ca trực TOC (${new Date().toLocaleDateString("vi-VN")})`,
        operatorNotes: data
          ? `Chỉ số sẵn sàng TOC: ${data.readinessScore}/100 | Tuân thủ SLA: ${data.sla.overallSlaScore}% | Vi phạm SLA đang mở: ${data.sla.breachCount} | SOS đang mở: ${data.fleetAndUsers.activeSosCount} | Văn bản đã ký: ${data.documentVault.totalSigned} (Chuỗi SHA-256: ${data.documentVault.chainValid ? "Hợp lệ" : "Cảnh báo"}).`
          : "Báo cáo tổng hợp ca trực Ban Điều hành TOC.",
        autoSign: true,
        dispatchToApp: false,
      }),
    onSuccess: (res) => {
      setIssuedReportDoc(res.data);
      setNotice(`Đã lập & ký số Biên bản Ca trực ${res.data.docNumber}!`);
      setTimeout(() => setNotice(null), 4500);
      void queryClient.invalidateQueries({ queryKey: ["admin-official-documents"] });
      void queryClient.invalidateQueries({ queryKey: ["admin-executive-summary"] });
    },
  });

  const signDocMutation = useMutation({
    mutationFn: (docId: string) => signOfficialDocumentApi(docId, false),
    onSuccess: (res) => {
      setIssuedReportDoc(res.data);
      void queryClient.invalidateQueries({ queryKey: ["admin-official-documents"] });
    },
  });

  const sendSlaEmailMutation = useMutation({
    mutationFn: () => sendTocSlaDigestEmailApi(),
    onSuccess: (res) => {
      setNotice(`Đã gửi Báo cáo SLA Ban Điều hành (${res.data.readinessScore}/100) qua Gmail!`);
      setTimeout(() => setNotice(null), 5000);
    },
  });

  const handleExportMultiSheetExcel = () => {
    if (!data) return;
    const wb = XLSX.utils.book_new();

    const overviewRows = [
      { ChiSo: "Chỉ số Sẵn sàng Tác chiến TOC (Readiness)", GiaTri: `${data.readinessScore} / 100` },
      { ChiSo: "Phiên bản Chính sách AI đang áp dụng", GiaTri: `v${data.policyVersion}` },
      { ChiSo: "Điểm tuân thủ SLA tổng hợp", GiaTri: `${data.sla.overallSlaScore}%` },
      { ChiSo: "Tổng số cảnh báo vi phạm SLA", GiaTri: data.sla.breachCount },
      { ChiSo: "SLA P1 Điều phối SOS", GiaTri: `${data.sla.metrics.p1Dispatch.compliancePct}% (${data.sla.metrics.p1Dispatch.targetLabel})` },
      { ChiSo: "SLA Thẩm định KYC", GiaTri: `${data.sla.metrics.kycTurnaround.compliancePct}% (${data.sla.metrics.kycTurnaround.pendingCount} chờ)` },
      { ChiSo: "SLA Hậu kiểm Escrow", GiaTri: `${data.sla.metrics.escrowAudit.compliancePct}% (${data.sla.metrics.escrowAudit.pendingCount} chờ)` },
      { ChiSo: "Tổng người dùng hoạt động", GiaTri: data.fleetAndUsers.totalActiveUsers },
      { ChiSo: "Hiệp sĩ đã xác thực KYC", GiaTri: data.fleetAndUsers.verifiedHeroes },
      { ChiSo: "Sự cố SOS đang mở", GiaTri: data.fleetAndUsers.activeSosCount },
      { ChiSo: "Văn bản pháp lý đã ký số", GiaTri: `${data.documentVault.totalSigned} / ${data.documentVault.totalDocuments}` },
      { ChiSo: "Trạng thái chuỗi SHA-256", GiaTri: data.documentVault.chainValid ? "TOÀN VẸN" : "CẦN KIỂM TRA" },
      { ChiSo: "Thời điểm xuất báo cáo", GiaTri: new Date().toLocaleString("vi-VN") },
    ];
    XLSX.utils.book_append_sheet(wb, XLSX.utils.json_to_sheet(overviewRows), "TongQuan_SLA");

    const breachRows =
      data.sla.breaches.length > 0
        ? data.sla.breaches.map((b) => ({
            MaCanhBao: b.breachId,
            Nhom: b.category,
            MucDo: b.severity,
            TieuDe: b.title,
            ThoiGianVuot: b.elapsedLabel,
            PhanHe: b.targetRoute,
          }))
        : [{ ThongBao: "Không có vi phạm SLA nào tại thời điểm xuất báo cáo." }];
    XLSX.utils.book_append_sheet(wb, XLSX.utils.json_to_sheet(breachRows), "ViPham_SLA");

    const liveOps = onlineOperators.length > 0 ? onlineOperators : data.shiftPresence.operators;
    const shiftRows =
      liveOps.length > 0
        ? liveOps.map((op) => ({
            HoTen: op.name,
            SoHieu: op.badgeNumber,
            VaiTro: op.role,
            ManHinhDangMo: op.currentPath,
            ThoiDiemOnline: op.connectedAt,
          }))
        : [{ ThongBao: "Chưa ghi nhận phiên Socket trực ca." }];
    XLSX.utils.book_append_sheet(wb, XLSX.utils.json_to_sheet(shiftRows), "CaTruc_Online");

    const stamp = new Date().toISOString().slice(0, 10);
    XLSX.writeFile(wb, `SafeSolo_Executive_SLA_Report_${stamp}.xlsx`);
  };

  const readiness = data?.readinessScore ?? 0;
  const readinessColor =
    readiness >= 85
      ? "text-emerald-500 border-emerald-500/40 bg-emerald-500/10"
      : readiness >= 65
        ? "text-amber-500 border-amber-500/40 bg-amber-500/10"
        : "text-rose-500 border-rose-500/40 bg-rose-500/10";

  const liveOperatorsList =
    onlineOperators.length > 0 ? onlineOperators : (data?.shiftPresence.operators ?? []);
  const liveClaimsList =
    caseClaims.length > 0 ? caseClaims : (data?.shiftPresence.activeClaims ?? []);

  return (
    <>
      <Topbar
        title="Tổng quan Ban Điều hành & SLA 115"
        subtitle="Bảng chỉ huy thời gian thực: Chỉ số sẵn sàng TOC, Giám sát SLA P1/KYC/Escrow, Sức khỏe 6 Mô hình AI & Hiện diện Ca trực"
      />

      <div className="space-y-4 p-4 pb-12">
        {notice && (
          <div className="flex items-center gap-2 rounded-xl border border-emerald-500/40 bg-emerald-500/10 px-3.5 py-2.5 text-xs font-semibold text-emerald-500">
            <CheckCircle2 className="h-4 w-4 shrink-0" />
            <span>{notice}</span>
          </div>
        )}

        {/* Executive Hero Command Strip */}
        <div className="grid grid-cols-1 gap-4 lg:grid-cols-12">
          <div className="lg:col-span-5 rounded-2xl border border-border bg-card p-5 flex items-center justify-between gap-4">
            <div className="space-y-1.5">
              <div className="inline-flex items-center gap-1.5 rounded-full border border-primary/30 bg-primary/10 px-2.5 py-0.5 text-[10px] font-bold uppercase tracking-wider text-primary">
                <Gauge className="h-3 w-3" />
                TOC Operational Readiness
              </div>
              <h2 className="text-lg font-bold text-foreground">
                Chỉ số Sẵn sàng Tác chiến 115
              </h2>
              <p className="text-xs text-muted-foreground leading-relaxed">
                Tổng hợp thời gian thực từ tuân thủ SLA, độ toàn vẹn kho ký số SHA-256 và tải hệ thống AI.
                Đang áp dụng <strong className="text-foreground">Chính sách v{data?.policyVersion ?? 1}</strong>.
              </p>
              <div className="flex flex-wrap items-center gap-2 pt-2">
                <button
                  type="button"
                  onClick={handleExportMultiSheetExcel}
                  disabled={!data}
                  className="inline-flex items-center gap-1.5 rounded-lg border border-emerald-500/40 bg-emerald-500/10 px-3 py-1.5 text-xs font-semibold text-emerald-500 hover:bg-emerald-500/20 disabled:opacity-50 cursor-pointer"
                >
                  <FileSpreadsheet className="h-3.5 w-3.5" />
                  Xuất Báo cáo Excel (3 Sheet)
                </button>
                <button
                  type="button"
                  onClick={() => generateShiftReportMutation.mutate()}
                  disabled={generateShiftReportMutation.isPending}
                  className="inline-flex items-center gap-1.5 rounded-lg bg-primary px-3 py-1.5 text-xs font-semibold text-primary-foreground hover:bg-primary/90 disabled:opacity-50 cursor-pointer"
                >
                  <FileSignature className="h-3.5 w-3.5" />
                  {generateShiftReportMutation.isPending ? "Đang lập..." : "Lập & Ký Biên bản Ca trực A4"}
                </button>
                <button
                  type="button"
                  onClick={() => sendSlaEmailMutation.mutate()}
                  disabled={sendSlaEmailMutation.isPending}
                  className="inline-flex items-center gap-1.5 rounded-lg border border-sky-500/40 bg-sky-500/10 px-3 py-1.5 text-xs font-semibold text-sky-500 hover:bg-sky-500/20 disabled:opacity-50 cursor-pointer"
                >
                  <Mail className="h-3.5 w-3.5" />
                  {sendSlaEmailMutation.isPending ? "Đang gửi..." : "Gửi SLA qua Gmail"}
                </button>
              </div>
            </div>

            <div
              className={`flex h-28 w-28 shrink-0 flex-col items-center justify-center rounded-2xl border-2 ${readinessColor}`}
            >
              <span className="font-mono text-4xl font-black leading-none">{readiness}</span>
              <span className="mt-1 text-[10px] font-bold uppercase tracking-wider opacity-80">
                / 100 điểm
              </span>
            </div>
          </div>

          {/* 4 Core KPI Tiles */}
          <div className="lg:col-span-7 grid grid-cols-2 sm:grid-cols-4 gap-3">
            <div className="rounded-xl border border-border bg-card p-4 flex flex-col justify-between">
              <div className="flex items-center justify-between text-xs text-muted-foreground">
                <span>SOS Đang mở</span>
                <ShieldAlert className="h-4 w-4 text-rose-500" />
              </div>
              <div className="mt-2 font-mono text-2xl font-bold text-foreground">
                {data?.fleetAndUsers.activeSosCount ?? 0}
              </div>
              <div className="mt-1 text-[10.5px] text-muted-foreground">
                Đã xử lý gần đây: {data?.fleetAndUsers.resolvedRecentCount ?? 0}
              </div>
            </div>

            <div className="rounded-xl border border-border bg-card p-4 flex flex-col justify-between">
              <div className="flex items-center justify-between text-xs text-muted-foreground">
                <span>Vi phạm SLA</span>
                <AlertTriangle className="h-4 w-4 text-amber-500" />
              </div>
              <div
                className={`mt-2 font-mono text-2xl font-bold ${
                  (data?.sla.breachCount ?? 0) > 0 ? "text-rose-500" : "text-emerald-500"
                }`}
              >
                {data?.sla.breachCount ?? 0}
              </div>
              <div className="mt-1 text-[10.5px] text-muted-foreground">
                Tuân thủ chung: {data?.sla.overallSlaScore ?? 100}%
              </div>
            </div>

            <div className="rounded-xl border border-border bg-card p-4 flex flex-col justify-between">
              <div className="flex items-center justify-between text-xs text-muted-foreground">
                <span>Hiệp sĩ KYC</span>
                <ShieldCheck className="h-4 w-4 text-emerald-500" />
              </div>
              <div className="mt-2 font-mono text-2xl font-bold text-foreground">
                {data?.fleetAndUsers.verifiedHeroes ?? 0}
              </div>
              <div className="mt-1 text-[10.5px] text-muted-foreground">
                Tổng người dùng: {data?.fleetAndUsers.totalActiveUsers ?? 0}
              </div>
            </div>

            <div className="rounded-xl border border-border bg-card p-4 flex flex-col justify-between">
              <div className="flex items-center justify-between text-xs text-muted-foreground">
                <span>Kho Ký số</span>
                <FileSignature className="h-4 w-4 text-sky-500" />
              </div>
              <div className="mt-2 font-mono text-2xl font-bold text-foreground">
                {data?.documentVault.totalSigned ?? 0}
              </div>
              <div className="mt-1 text-[10.5px] text-muted-foreground">
                {data?.documentVault.chainValid ? "Chuỗi SHA-256 Toàn vẹn" : "Cảnh báo chuỗi SHA-256"}
              </div>
            </div>
          </div>
        </div>

        {/* SLA Traffic Light Gauges */}
        <div className="grid grid-cols-1 gap-3 md:grid-cols-3">
          {data && (
            <>
              <div className="rounded-xl border border-border bg-card p-4 space-y-2">
                <div className="flex items-center justify-between">
                  <span className="text-xs font-bold text-foreground flex items-center gap-1.5">
                    <Clock className="h-4 w-4 text-rose-500" />
                    {data.sla.metrics.p1Dispatch.labelVi}
                  </span>
                  <Tag tone={slaTone(data.sla.metrics.p1Dispatch.status)}>
                    {slaLabel(data.sla.metrics.p1Dispatch.status)}
                  </Tag>
                </div>
                <div className="flex items-baseline justify-between">
                  <span className="font-mono text-2xl font-bold">
                    {data.sla.metrics.p1Dispatch.compliancePct}%
                  </span>
                  <span className="text-[11px] font-mono text-muted-foreground">
                    Mục tiêu: {data.sla.metrics.p1Dispatch.targetLabel}
                  </span>
                </div>
                <div className="h-2 w-full rounded-full bg-muted overflow-hidden">
                  <div
                    className="h-full rounded-full bg-emerald-500 transition-all"
                    style={{ width: `${Math.min(100, data.sla.metrics.p1Dispatch.compliancePct)}%` }}
                  />
                </div>
              </div>

              <div className="rounded-xl border border-border bg-card p-4 space-y-2">
                <div className="flex items-center justify-between">
                  <span className="text-xs font-bold text-foreground flex items-center gap-1.5">
                    <Users className="h-4 w-4 text-amber-500" />
                    {data.sla.metrics.kycTurnaround.labelVi}
                  </span>
                  <Tag tone={slaTone(data.sla.metrics.kycTurnaround.status)}>
                    {slaLabel(data.sla.metrics.kycTurnaround.status)}
                  </Tag>
                </div>
                <div className="flex items-baseline justify-between">
                  <span className="font-mono text-2xl font-bold">
                    {data.sla.metrics.kycTurnaround.compliancePct}%
                  </span>
                  <span className="text-[11px] font-mono text-muted-foreground">
                    {data.sla.metrics.kycTurnaround.pendingCount} hồ sơ chờ · {data.sla.metrics.kycTurnaround.targetLabel}
                  </span>
                </div>
                <div className="h-2 w-full rounded-full bg-muted overflow-hidden">
                  <div
                    className="h-full rounded-full bg-sky-500 transition-all"
                    style={{ width: `${Math.min(100, data.sla.metrics.kycTurnaround.compliancePct)}%` }}
                  />
                </div>
              </div>

              <div className="rounded-xl border border-border bg-card p-4 space-y-2">
                <div className="flex items-center justify-between">
                  <span className="text-xs font-bold text-foreground flex items-center gap-1.5">
                    <ShieldCheck className="h-4 w-4 text-violet-500" />
                    {data.sla.metrics.escrowAudit.labelVi}
                  </span>
                  <Tag tone={slaTone(data.sla.metrics.escrowAudit.status)}>
                    {slaLabel(data.sla.metrics.escrowAudit.status)}
                  </Tag>
                </div>
                <div className="flex items-baseline justify-between">
                  <span className="font-mono text-2xl font-bold">
                    {data.sla.metrics.escrowAudit.compliancePct}%
                  </span>
                  <span className="text-[11px] font-mono text-muted-foreground">
                    {data.sla.metrics.escrowAudit.pendingCount} ca chờ · {data.sla.metrics.escrowAudit.targetLabel}
                  </span>
                </div>
                <div className="h-2 w-full rounded-full bg-muted overflow-hidden">
                  <div
                    className="h-full rounded-full bg-violet-500 transition-all"
                    style={{ width: `${Math.min(100, data.sla.metrics.escrowAudit.compliancePct)}%` }}
                  />
                </div>
              </div>
            </>
          )}
        </div>

        {/* Lower Split: SLA Breach Action Table + Live Shift Presence & ML Health */}
        <div className="grid grid-cols-1 gap-4 lg:grid-cols-12">
          {/* Live SLA Breach Watchlist */}
          <div className="lg:col-span-7 rounded-xl border border-border bg-card p-4 space-y-3">
            <div className="flex items-center justify-between">
              <div className="flex items-center gap-2 text-sm font-bold">
                <AlertTriangle className="h-4 w-4 text-amber-500" />
                Danh sách Cảnh báo &amp; Vi phạm SLA Thời gian thực
              </div>
              <button
                type="button"
                onClick={() => void summaryQuery.refetch()}
                className="inline-flex items-center gap-1 rounded-md border border-border px-2.5 py-1 text-[11px] font-medium hover:bg-accent cursor-pointer"
              >
                <RefreshCw className={`h-3 w-3 ${summaryQuery.isFetching ? "animate-spin" : ""}`} />
                Làm mới
              </button>
            </div>

            {!data || data.sla.breaches.length === 0 ? (
              <div className="rounded-xl border border-emerald-500/30 bg-emerald-500/10 p-6 text-center space-y-1.5">
                <CheckCircle2 className="h-8 w-8 text-emerald-500 mx-auto" />
                <div className="text-sm font-bold text-emerald-500">
                  Toàn hệ thống đang đạt 100% chuẩn SLA tác chiến!
                </div>
                <p className="text-xs text-muted-foreground">
                  Không có ca SOS P1 trễ điều phối, hồ sơ KYC quá 24h hoặc Escrow chờ hậu kiểm quá 12h.
                </p>
              </div>
            ) : (
              <div className="overflow-x-auto">
                <table className="w-full text-xs">
                  <thead>
                    <tr className="border-b border-border text-left text-[11px] text-muted-foreground">
                      <th className="py-2 pr-2">Phân loại</th>
                      <th className="py-2 pr-2">Chi tiết vụ việc</th>
                      <th className="py-2 pr-2">Thời gian quá hạn</th>
                      <th className="py-2 text-right">Xử lý</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y divide-border/70">
                    {data.sla.breaches.map((b) => (
                      <tr key={b.breachId} className="hover:bg-accent/40">
                        <td className="py-2.5 pr-2">
                          <Tag tone={b.severity === "CRITICAL" ? "sos" : "warning"}>
                            {b.category}
                          </Tag>
                        </td>
                        <td className="py-2.5 pr-2 font-medium text-foreground">{b.title}</td>
                        <td className="py-2.5 pr-2 font-mono text-rose-500">{b.elapsedLabel}</td>
                        <td className="py-2.5 text-right">
                          <button
                            type="button"
                            onClick={() => void navigate({ to: b.targetRoute })}
                            className="inline-flex items-center gap-1 rounded-md bg-primary/15 px-2.5 py-1 text-[11px] font-semibold text-primary hover:bg-primary/25 cursor-pointer"
                          >
                            Mở ngay <ArrowRight className="h-3 w-3" />
                          </button>
                        </td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            )}
          </div>

          {/* Right: Live Presence + Anti-Collision Locks + Quick Policy & ML Jump */}
          <div className="lg:col-span-5 space-y-4">
            <div className="rounded-xl border border-border bg-card p-4 space-y-3">
              <div className="flex items-center justify-between">
                <div className="flex items-center gap-2 text-sm font-bold">
                  <Activity className="h-4 w-4 text-emerald-500" />
                  Ca trực TOC Online &amp; Khóa chống đè
                </div>
                <span className="font-mono text-[11px] text-emerald-500">
                  {connected ? `WS LIVE ${latencyMs ?? "--"}ms` : "OFFLINE"}
                </span>
              </div>

              <div className="space-y-1.5 max-h-40 overflow-y-auto">
                {liveOperatorsList.length === 0 ? (
                  <p className="text-xs text-muted-foreground">Đang đồng bộ danh sách nhân sự trực ca...</p>
                ) : (
                  liveOperatorsList.map((op) => (
                    <div
                      key={op.socketId}
                      className="flex items-center justify-between rounded-lg border border-border/80 bg-background/60 px-2.5 py-1.5 text-xs"
                    >
                      <div className="min-w-0">
                        <div className="font-semibold truncate">{op.name}</div>
                        <div className="text-[10px] font-mono text-muted-foreground">
                          {op.badgeNumber} · {op.role}
                        </div>
                      </div>
                      <span className="rounded bg-primary/10 px-2 py-0.5 font-mono text-[10px] text-primary">
                        {op.currentPath}
                      </span>
                    </div>
                  ))
                )}
              </div>

              <div className="border-t border-border pt-2.5 space-y-1.5">
                <div className="text-[11px] font-semibold text-muted-foreground flex items-center gap-1.5">
                  <Lock className="h-3.5 w-3.5 text-amber-500" />
                  Hồ sơ đang được khóa tiếp nhận ({liveClaimsList.length})
                </div>
                {liveClaimsList.length === 0 ? (
                  <p className="text-[11px] text-muted-foreground">
                    Chưa có hồ sơ nào bị khóa tạm thời.
                  </p>
                ) : (
                  liveClaimsList.map((c) => (
                    <div
                      key={c.caseKey}
                      className="flex items-center justify-between rounded-md border border-amber-500/30 bg-amber-500/10 px-2.5 py-1 text-[11px]"
                    >
                      <span className="font-mono font-semibold text-foreground">{c.caseKey}</span>
                      <span className="text-amber-500 font-semibold">
                        {c.operatorName} ({c.badgeNumber})
                      </span>
                    </div>
                  ))
                )}
              </div>
            </div>

            {/* ML Ops + Dynamic Policy Shortcuts */}
            <div className="rounded-xl border border-border bg-card p-4 space-y-2.5">
              <div className="text-sm font-bold flex items-center gap-2">
                <BrainCircuit className="h-4 w-4 text-sky-500" />
                Điều phối AI (6 Mô hình) &amp; Chính sách động
              </div>
              <div className="grid grid-cols-2 gap-2 text-xs">
                <div className="rounded-lg border border-border bg-background/50 p-2.5">
                  <div className="text-[10.5px] text-muted-foreground">Bản ghi Telemetry AI</div>
                  <div className="font-mono text-lg font-bold mt-0.5">
                    {data?.mlOpsSummary?.totalCollected ?? 0}
                  </div>
                </div>
                <div className="rounded-lg border border-border bg-background/50 p-2.5">
                  <div className="text-[10.5px] text-muted-foreground">Độ chính xác HITL</div>
                  <div className="font-mono text-lg font-bold text-emerald-500 mt-0.5">
                    {data?.mlOpsSummary?.livePrecisionPct != null
                      ? `${data.mlOpsSummary.livePrecisionPct}%`
                      : "--"}
                  </div>
                </div>
              </div>
              <div className="flex flex-wrap gap-2 pt-1">
                <button
                  type="button"
                  onClick={() => void navigate({ to: "/decisions" })}
                  className="flex-1 inline-flex items-center justify-center gap-1.5 rounded-lg border border-sky-500/40 bg-sky-500/10 px-3 py-2 text-xs font-semibold text-sky-500 hover:bg-sky-500/20 cursor-pointer"
                >
                  <BrainCircuit className="h-3.5 w-3.5" />
                  Hàng đợi AI
                </button>
                <button
                  type="button"
                  onClick={() => void navigate({ to: "/system" })}
                  className="flex-1 inline-flex items-center justify-center gap-1.5 rounded-lg border border-violet-500/40 bg-violet-500/10 px-3 py-2 text-xs font-semibold text-violet-500 hover:bg-violet-500/20 cursor-pointer"
                >
                  <SlidersHorizontal className="h-3.5 w-3.5" />
                  Ngưỡng AI động
                </button>
              </div>
            </div>
          </div>
        </div>
      </div>

      {issuedReportDoc && (
        <OfficialDocumentA4Modal
          document={issuedReportDoc}
          onClose={() => setIssuedReportDoc(null)}
          onSignNow={(id) => signDocMutation.mutate(id)}
          isBusy={signDocMutation.isPending}
        />
      )}
    </>
  );
}
