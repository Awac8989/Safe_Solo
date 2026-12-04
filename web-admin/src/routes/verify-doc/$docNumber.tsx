import { createFileRoute } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";
import { CheckCircle2, Lock, ShieldAlert, ShieldCheck, FileText } from "lucide-react";
import { verifyDocumentPublicApi } from "@/lib/api";

export const Route = createFileRoute("/verify-doc/$docNumber")({
  head: () => ({
    meta: [{ title: "Xác thực Văn bản Điện tử - SafeSolo TOC" }],
  }),
  component: PublicDocumentVerifyPage,
});

function PublicDocumentVerifyPage() {
  const { docNumber } = Route.useParams();
  const sig =
    typeof window !== "undefined"
      ? new URLSearchParams(window.location.search).get("sig") || ""
      : "";

  const { data, isLoading, error } = useQuery({
    queryKey: ["public-verify-doc", docNumber, sig],
    queryFn: () => verifyDocumentPublicApi(docNumber, sig),
  });

  const result = data?.data;
  const summary = result?.documentSummary;

  return (
    <div className="min-h-screen bg-slate-950 text-slate-100 flex items-center justify-center p-4">
      <div className="w-full max-w-xl rounded-2xl border border-slate-800 bg-slate-900/90 shadow-2xl overflow-hidden">
        <div className="border-b border-slate-800 px-6 py-4 flex items-center justify-between">
          <div className="flex items-center gap-2.5">
            <div className="h-9 w-9 rounded-xl bg-primary/15 text-primary flex items-center justify-center">
              <FileText className="h-5 w-5" />
            </div>
            <div>
              <p className="text-xs font-bold uppercase tracking-wider text-slate-400">
                Cổng Xác thực Văn bản Điện tử Công khai
              </p>
              <h1 className="text-sm font-extrabold text-white">
                SafeSolo Trung tâm Điều phối Khẩn cấp (TOC 115)
              </h1>
            </div>
          </div>
          <Lock className="h-4 w-4 text-emerald-400" />
        </div>

        <div className="p-6 space-y-5">
          {isLoading ? (
            <div className="py-12 text-center text-xs text-slate-400">
              Đang kiểm chứng chữ ký số HMAC-SHA256 &amp; Chuỗi băm SHA-256...
            </div>
          ) : error || !result ? (
            <div className="rounded-xl border border-rose-500/40 bg-rose-500/10 p-5 text-center space-y-2">
              <ShieldAlert className="h-10 w-10 text-rose-400 mx-auto" />
              <p className="text-sm font-bold text-rose-300">
                Không thể kết nối máy chủ xác thực
              </p>
              <p className="text-xs text-slate-400">{(error as Error)?.message}</p>
            </div>
          ) : (
            <>
              <div
                className={`rounded-xl border p-5 text-center space-y-2 ${
                  result.valid
                    ? "border-emerald-500/40 bg-emerald-500/10"
                    : "border-rose-500/40 bg-rose-500/10"
                }`}
              >
                {result.valid ? (
                  <ShieldCheck className="h-12 w-12 text-emerald-400 mx-auto" />
                ) : (
                  <ShieldAlert className="h-12 w-12 text-rose-400 mx-auto" />
                )}
                <p
                  className={`text-sm font-extrabold uppercase ${
                    result.valid ? "text-emerald-300" : "text-rose-300"
                  }`}
                >
                  {result.valid
                    ? "VĂN BẢN HỢP LỆ — ĐÃ XÁC THỰC CHỮ KÝ SỐ"
                    : result.status === "REVOKED"
                      ? "VĂN BẢN ĐÃ BỊ THU HỒI"
                      : "KHÔNG HỢP LỆ / KHÔNG TÌM THẤY"}
                </p>
                <p className="text-xs text-slate-300">{result.messageVi}</p>
              </div>

              {summary && (
                <div className="rounded-xl border border-slate-800 bg-slate-950/70 p-4 space-y-2.5 text-xs">
                  <div className="flex justify-between gap-2 border-b border-slate-800 pb-2">
                    <span className="text-slate-400">Số hiệu văn bản</span>
                    <span className="font-mono font-bold text-sky-400">{summary.docNumber}</span>
                  </div>
                  <div className="flex justify-between gap-2 border-b border-slate-800 pb-2">
                    <span className="text-slate-400">Tiêu đề</span>
                    <span className="font-semibold text-right">{summary.title}</span>
                  </div>
                  <div className="flex justify-between gap-2 border-b border-slate-800 pb-2">
                    <span className="text-slate-400">Đối tượng liên quan</span>
                    <span className="font-semibold">
                      {summary.recipientName}{" "}
                      {summary.recipientMaskedPhone ? `(${summary.recipientMaskedPhone})` : ""}
                    </span>
                  </div>
                  <div className="flex justify-between gap-2 border-b border-slate-800 pb-2">
                    <span className="text-slate-400">Người ký duyệt</span>
                    <span className="text-right">
                      {summary.signedByName} ({summary.signedByBadge})
                    </span>
                  </div>
                  <div className="flex justify-between gap-2 border-b border-slate-800 pb-2">
                    <span className="text-slate-400">Thời điểm ký</span>
                    <span className="font-mono">
                      {summary.signedAt
                        ? new Date(summary.signedAt).toLocaleString("vi-VN")
                        : "—"}
                    </span>
                  </div>
                  <div className="flex justify-between gap-2">
                    <span className="text-slate-400">Mã băm SHA-256</span>
                    <span className="font-mono text-emerald-400">{summary.contentHashShort}</span>
                  </div>
                </div>
              )}

              <p className="text-[11px] text-center text-slate-500 flex items-center justify-center gap-1">
                <CheckCircle2 className="h-3.5 w-3.5 text-emerald-500" />
                Thông tin nhạy cảm (CCCD đầy đủ, SĐT thô, mã cửa) đã được tự động ẩn để bảo vệ quyền riêng tư.
              </p>
            </>
          )}
        </div>
      </div>
    </div>
  );
}
