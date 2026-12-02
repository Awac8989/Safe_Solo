import { createFileRoute } from "@tanstack/react-router";
import { useEffect, useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import {
  ShieldCheck,
  HeartHandshake,
  Lock,
  BellRing,
  CheckCircle2,
  AlertTriangle,
  Phone,
  User,
} from "lucide-react";
import {
  fetchPublicGuardianInvite,
  acceptPublicGuardianInviteApi,
} from "@/lib/api";

export const Route = createFileRoute("/invite/$code")({
  head: () => ({
    meta: [{ title: "Lời Mời Người Bảo Hộ An Tâm - SafeSolo" }],
  }),
  component: PublicGuardianInvitePage,
});

function PublicGuardianInvitePage() {
  const { code } = Route.useParams();
  const queryClient = useQueryClient();

  const [guardianName, setGuardianName] = useState("");
  const [guardianPhone, setGuardianPhone] = useState("");
  const [relation, setRelation] = useState("Người thân");
  const [errorMessage, setErrorMessage] = useState<string | null>(null);
  const [verifiedData, setVerifiedData] = useState<{
    guardianName: string;
    guardianPhone: string;
    relation: string;
    verifiedAt: string;
  } | null>(null);

  const inviteQuery = useQuery({
    queryKey: ["public-guardian-invite", code],
    queryFn: () => fetchPublicGuardianInvite(code),
    retry: 1,
  });

  const invite = inviteQuery.data?.data;

  useEffect(() => {
    if (invite?.relationHint) {
      setRelation(invite.relationHint);
    }
  }, [invite?.relationHint]);

  const acceptMutation = useMutation({
    mutationFn: () =>
      acceptPublicGuardianInviteApi(code, {
        name: guardianName.trim(),
        phone: guardianPhone.trim(),
        relation: relation.trim() || "Người thân",
      }),
    onSuccess: (res) => {
      setErrorMessage(null);
      setVerifiedData({
        guardianName: res.data.guardianName,
        guardianPhone: res.data.guardianPhone,
        relation: res.data.relation,
        verifiedAt: res.data.verifiedAt,
      });
      void queryClient.invalidateQueries({ queryKey: ["public-guardian-invite", code] });
    },
    onError: (err: Error) => {
      setErrorMessage(err.message || "Không thể xác nhận lời mời");
    },
  });

  if (inviteQuery.isLoading) {
    return (
      <div className="min-h-screen bg-[#070d19] text-slate-100 flex items-center justify-center p-6">
        <div className="max-w-md w-full rounded-2xl border border-slate-800 bg-slate-900/80 p-8 text-center space-y-3">
          <HeartHandshake className="h-10 w-10 text-emerald-400 mx-auto animate-pulse" />
          <p className="text-sm font-medium text-slate-300">Đang tải lời mời Người Bảo Hộ SafeSolo...</p>
        </div>
      </div>
    );
  }

  if (inviteQuery.isError || !invite) {
    return (
      <div className="min-h-screen bg-[#070d19] text-slate-100 flex items-center justify-center p-6">
        <div className="max-w-md w-full rounded-2xl border border-rose-500/30 bg-slate-900/90 p-7 text-center space-y-3">
          <AlertTriangle className="h-10 w-10 text-rose-400 mx-auto" />
          <h1 className="text-lg font-bold text-rose-300">Liên kết mời không hợp lệ hoặc đã hết hạn</h1>
          <p className="text-xs text-slate-400">
            {(inviteQuery.error as Error | null)?.message ||
              "Vui lòng nhờ người thân tạo lại đường dẫn mời mới trong ứng dụng SafeSolo."}
          </p>
        </div>
      </div>
    );
  }

  const isAccepted = invite.status === "ACCEPTED" || Boolean(verifiedData);
  const isExpired = invite.status === "EXPIRED" || invite.status === "REVOKED";

  return (
    <div className="min-h-screen bg-[#070d19] text-slate-100 py-8 px-4">
      <div className="max-w-lg mx-auto space-y-4">
        {/* Header */}
        <div className="rounded-2xl border border-emerald-500/30 bg-gradient-to-br from-emerald-950/60 via-slate-900 to-slate-900 p-5 shadow-xl">
          <div className="flex items-center justify-between gap-3">
            <div className="flex items-center gap-2.5">
              <div className="h-10 w-10 rounded-xl bg-emerald-500/20 border border-emerald-400/40 flex items-center justify-center">
                <ShieldCheck className="h-6 w-6 text-emerald-400" />
              </div>
              <div>
                <div className="text-xs font-extrabold tracking-wider uppercase text-emerald-300">
                  SAFESOLO · VÒNG TRÒN BÌNH AN
                </div>
                <div className="text-[11px] text-slate-400">
                  Xác nhận miễn đăng nhập · Bảo vệ người thân sống 1 mình
                </div>
              </div>
            </div>
            <span
              data-testid="invite-status-badge"
              className={`rounded-full px-2.5 py-1 text-[10px] font-bold border ${
                isAccepted
                  ? "bg-emerald-500/20 text-emerald-300 border-emerald-500/40"
                  : isExpired
                  ? "bg-rose-500/20 text-rose-300 border-rose-500/40"
                  : "bg-sky-500/20 text-sky-300 border-sky-500/40"
              }`}
            >
              {isAccepted ? "ĐÃ XÁC MINH" : isExpired ? "HẾT HẠN" : "CHỜ XÁC NHẬN"}
            </span>
          </div>

          <div className="mt-4 pt-4 border-t border-slate-800/80 space-y-1.5">
            <h1 className="text-xl font-extrabold text-white leading-snug">
              <span className="text-emerald-400">{invite.inviterName}</span> mời bạn làm Người Bảo Hộ An Tâm
            </h1>
            <p className="text-xs text-slate-300 leading-relaxed">
              {invite.customNote ||
                `Khi bạn xác nhận, hệ thống SafeSolo sẽ ưu tiên gửi thông báo khẩn cấp, liên kết theo dõi chuyến đi đêm và báo cáo bình an hằng tuần của ${invite.inviterName} đến bạn.`}
            </p>
          </div>
        </div>

        {/* Privacy Guarantee */}
        <div className="rounded-2xl border border-slate-800 bg-slate-900/75 p-4 space-y-2.5">
          <div className="flex items-start gap-2.5 text-xs text-slate-300">
            <Lock className="h-4 w-4 text-sky-400 shrink-0 mt-0.5" />
            <div>
              <strong className="text-sky-300">Cam kết tôn trọng quyền riêng tư:</strong>{" "}
              {invite.privacyGuarantee}
            </div>
          </div>
          <div className="flex items-start gap-2.5 text-xs text-slate-300">
            <BellRing className="h-4 w-4 text-amber-400 shrink-0 mt-0.5" />
            <div>
              <strong className="text-amber-300">Cảnh báo đa kênh 0 độ trễ:</strong> Khi có SOS thật hoặc quá hạn Dead-Man, bạn nhận link định vị trực tiếp + nút xác nhận 1 chạm không cần cài app.
            </div>
          </div>
        </div>

        {/* Accept Form or Verified Card */}
        {isAccepted ? (
          <div
            data-testid="invite-verified-card"
            className="rounded-2xl border border-emerald-500/40 bg-emerald-950/35 p-6 text-center space-y-3 shadow-lg"
          >
            <CheckCircle2 className="h-12 w-12 text-emerald-400 mx-auto" />
            <h2 className="text-lg font-extrabold text-emerald-300">
              Đã trở thành Người Bảo Hộ Đã Xác Minh!
            </h2>
            <p className="text-xs text-slate-300 leading-relaxed">
              <strong>{verifiedData?.guardianName || invite.acceptedByName || "Người thân"}</strong> đã được kết nối vào vòng bảo vệ của{" "}
              <strong>{invite.inviterName}</strong>. Ứng dụng SafeSolo của {invite.inviterName} đã nhận trạng thái xác minh ngay lập tức.
            </p>
            <div className="inline-flex items-center gap-2 rounded-full bg-emerald-500/15 border border-emerald-500/30 px-3 py-1 text-[11px] font-mono text-emerald-200">
              MÃ XÁC NHẬN: {invite.inviteCode} · VERIFIED
            </div>
          </div>
        ) : isExpired ? (
          <div className="rounded-2xl border border-rose-500/30 bg-rose-950/25 p-5 text-center text-xs text-rose-300">
            Lời mời này đã hết hạn sau 7 ngày. Vui lòng nhờ {invite.inviterName} gửi lại link mời mới từ ứng dụng SafeSolo.
          </div>
        ) : (
          <form
            onSubmit={(e) => {
              e.preventDefault();
              acceptMutation.mutate();
            }}
            className="rounded-2xl border border-slate-800 bg-slate-900/90 p-5 space-y-4 shadow-xl"
          >
            <div className="text-sm font-bold text-white">Xác nhận thông tin Người Bảo Hộ</div>

            <div className="space-y-1.5">
              <label className="text-xs font-medium text-slate-300 flex items-center gap-1.5">
                <User className="h-3.5 w-3.5 text-emerald-400" />
                Họ và tên của bạn
              </label>
              <input
                type="text"
                required
                data-testid="invite-name-input"
                value={guardianName}
                onChange={(e) => setGuardianName(e.target.value)}
                placeholder="VD: Mẹ Trần Thị Mai"
                className="w-full rounded-xl border border-slate-700 bg-slate-950 px-3.5 py-2.5 text-sm text-white outline-none focus:border-emerald-500"
              />
            </div>

            <div className="space-y-1.5">
              <label className="text-xs font-medium text-slate-300 flex items-center gap-1.5">
                <Phone className="h-3.5 w-3.5 text-emerald-400" />
                Số điện thoại nhận SMS / cuộc gọi khẩn cấp
              </label>
              <input
                type="tel"
                required
                data-testid="invite-phone-input"
                value={guardianPhone}
                onChange={(e) => setGuardianPhone(e.target.value)}
                placeholder="VD: 0901112222"
                className="w-full rounded-xl border border-slate-700 bg-slate-950 px-3.5 py-2.5 text-sm text-white outline-none focus:border-emerald-500"
              />
            </div>

            <div className="space-y-1.5">
              <label className="text-xs font-medium text-slate-300">Mối quan hệ với {invite.inviterName}</label>
              <select
                data-testid="invite-relation-select"
                value={relation}
                onChange={(e) => setRelation(e.target.value)}
                className="w-full rounded-xl border border-slate-700 bg-slate-950 px-3.5 py-2.5 text-sm text-white outline-none focus:border-emerald-500"
              >
                <option value="Bố / Mẹ">Bố / Mẹ</option>
                <option value="Vợ / Chồng">Vợ / Chồng</option>
                <option value="Anh / Chị / Em">Anh / Chị / Em</option>
                <option value="Bạn thân">Bạn thân</option>
                <option value="Người thân">Người thân</option>
              </select>
            </div>

            {errorMessage && (
              <div className="rounded-xl border border-rose-500/40 bg-rose-950/30 px-3 py-2 text-xs text-rose-300">
                {errorMessage}
              </div>
            )}

            <button
              type="submit"
              data-testid="invite-accept-btn"
              disabled={acceptMutation.isPending}
              className="w-full inline-flex items-center justify-center gap-2 rounded-xl bg-emerald-600 hover:bg-emerald-500 py-3 text-sm font-extrabold text-white shadow-lg transition disabled:opacity-60 cursor-pointer"
            >
              <ShieldCheck className="h-4 w-4" />
              {acceptMutation.isPending
                ? "Đang xác nhận bảo vệ..."
                : "Xác nhận làm Người Bảo Hộ An Tâm"}
            </button>
          </form>
        )}
      </div>
    </div>
  );
}
