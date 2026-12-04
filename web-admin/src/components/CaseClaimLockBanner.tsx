import { useState } from "react";
import { Lock, ShieldAlert, Unlock, UserCheck } from "lucide-react";
import { useAdminAuth } from "@/context/AdminAuthContext";
import { useAdminRealtime } from "@/context/AdminRealtimeContext";

export function CaseClaimLockBanner({
  entityType,
  entityId,
}: {
  entityType: "INCIDENT" | "KYC" | "DECISION";
  entityId: string;
}) {
  const { adminUser } = useAdminAuth();
  const { connected, getClaimFor, claimCase, releaseCase } = useAdminRealtime();
  const [busy, setBusy] = useState(false);
  const [feedback, setFeedback] = useState<string | null>(null);

  const claim = getClaimFor(entityType, entityId);
  const isOwner = Boolean(claim && adminUser && claim.operatorId === adminUser.id);
  const isSuperAdmin = adminUser?.role === "superadmin";

  const handleClaim = async (forceTakeover = false) => {
    setBusy(true);
    setFeedback(null);
    const res = await claimCase(entityType, entityId, forceTakeover);
    if (!res.ok) {
      setFeedback(
        res.reason === "ALREADY_CLAIMED_BY_OTHER_OPERATOR"
          ? `Ca đang do ${res.claimedBy?.operatorName || "cán bộ khác"} tiếp nhận!`
          : "Không thể khóa ca (kiểm tra kết nối Socket.IO).",
      );
    }
    setBusy(false);
  };

  const handleRelease = async () => {
    setBusy(true);
    setFeedback(null);
    await releaseCase(entityType, entityId);
    setBusy(false);
  };

  if (claim && !isOwner) {
    return (
      <div
        data-testid="case-claim-locked-other"
        className="rounded-xl border border-amber-500/50 bg-amber-500/10 p-3 text-xs space-y-2"
      >
        <div className="flex flex-wrap items-center justify-between gap-2">
          <div className="flex items-center gap-2 text-amber-500 font-bold">
            <ShieldAlert className="h-4 w-4 shrink-0" />
            <span>
              Đang có người xử lý: {claim.operatorName} ({claim.badgeNumber})
            </span>
          </div>
          {isSuperAdmin && (
            <button
              type="button"
              disabled={busy || !connected}
              onClick={() => void handleClaim(true)}
              className="inline-flex items-center gap-1 rounded-md border border-rose-500/40 bg-rose-500/15 px-2.5 py-1 text-[11px] font-bold text-rose-500 hover:bg-rose-500/25 cursor-pointer disabled:opacity-50"
            >
              <Lock className="h-3 w-3" />
              Giành quyền chỉ huy
            </button>
          )}
        </div>
        <p className="text-[11px] text-muted-foreground">
          Khóa chống đè thời gian thực giúp ngăn 2 điều phối viên cùng phát lệnh trùng lặp trên một hồ sơ.
        </p>
        {feedback && <p className="text-[11px] text-rose-500 font-semibold">{feedback}</p>}
      </div>
    );
  }

  if (isOwner && claim) {
    return (
      <div
        data-testid="case-claim-owned"
        className="rounded-xl border border-emerald-500/40 bg-emerald-500/10 p-2.5 text-xs flex flex-wrap items-center justify-between gap-2"
      >
        <div className="flex items-center gap-2 text-emerald-500 font-semibold">
          <UserCheck className="h-4 w-4 shrink-0" />
          <span>Bạn đang giữ khóa xử lý hồ sơ này (Tự động nhả sau 15 phút hoặc khi rời ca)</span>
        </div>
        <button
          type="button"
          disabled={busy}
          onClick={() => void handleRelease()}
          className="inline-flex items-center gap-1 rounded-md border border-emerald-500/40 bg-card px-2.5 py-1 text-[11px] font-semibold text-foreground hover:bg-accent cursor-pointer disabled:opacity-50"
        >
          <Unlock className="h-3 w-3" />
          Nhả khóa
        </button>
      </div>
    );
  }

  return (
    <div
      data-testid="case-claim-unclaimed"
      className="rounded-xl border border-border bg-muted/20 p-2.5 text-xs flex flex-wrap items-center justify-between gap-2"
    >
      <div className="flex items-center gap-2 text-muted-foreground">
        <Lock className="h-3.5 w-3.5 text-primary shrink-0" />
        <span>Chưa có cán bộ khóa tiếp nhận hồ sơ này.</span>
      </div>
      <div className="flex items-center gap-2">
        {feedback && <span className="text-[11px] text-rose-500 font-medium">{feedback}</span>}
        <button
          type="button"
          disabled={busy || !connected}
          onClick={() => void handleClaim(false)}
          className="inline-flex items-center gap-1.5 rounded-md border border-primary/40 bg-primary/15 px-2.5 py-1 text-[11px] font-bold text-primary hover:bg-primary/25 cursor-pointer disabled:opacity-50"
        >
          <Lock className="h-3 w-3" />
          {busy ? "Đang khóa..." : "Tiếp nhận xử lý (Khóa chống đè)"}
        </button>
      </div>
    </div>
  );
}
