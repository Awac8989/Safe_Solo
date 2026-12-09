import { useNavigate, useRouterState } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";
import { ArrowRight, MapPin, Siren } from "lucide-react";
import { fetchAdminOverview } from "@/lib/api";

/**
 * Calm-when-Safe / Alert-when-SOS global banner:
 * - Completely hidden when there are 0 active SOS incidents (keeps workspace calm for 24/7 operators).
 * - Automatically surfaces across all pages when a real active SOS incident exists.
 */
export function GlobalSosBanner() {
  const navigate = useNavigate();
  const pathname = useRouterState({ select: (s) => s.location.pathname });

  const overviewQuery = useQuery({
    queryKey: ["admin-overview"],
    queryFn: fetchAdminOverview,
    staleTime: 10_000,
    refetchInterval: 10_000,
  });

  const activeIncidents = overviewQuery.data?.data.incidents ?? [];
  if (activeIncidents.length === 0 || pathname === "/") {
    return null;
  }

  const primary = activeIncidents[0];
  const unackCount = activeIncidents.filter((inc) => (inc.guardianAckStatus || "PENDING") === "PENDING").length;
  const primaryAck = primary.guardianAckStatus || "PENDING";
  const primaryStep = primary.guardianEscalationStep ?? 1;
  const ackLabel =
    primaryAck === "PENDING"
      ? `CHỜ NGƯỜI THÂN · B${primaryStep}/3`
      : primaryAck === "ACK_CALLING"
        ? "NGƯỜI THÂN ĐANG GỌI"
        : primaryAck === "ACK_EN_ROUTE"
          ? "NGƯỜI THÂN ĐANG TỚI"
          : primaryAck === "ACK_NEED_115"
            ? "NGƯỜI THÂN ĐÃ BÁO 115"
            : "NGƯỜI THÂN ĐÃ XÁC NHẬN";
  const ackChipClass =
    primaryAck === "PENDING"
      ? "bg-amber-500/25 border-amber-400/60 text-amber-200"
      : primaryAck === "ACK_NEED_115"
        ? "bg-rose-500/30 border-rose-300/60 text-rose-100"
        : "bg-emerald-500/25 border-emerald-400/60 text-emerald-200";

  return (
    <div className="border-b border-rose-500/40 bg-rose-950/75 px-4 py-2 text-xs text-rose-100 backdrop-blur">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <div className="flex items-center gap-2 min-w-0 flex-wrap">
          <span className="inline-flex h-6 w-6 items-center justify-center rounded-md bg-rose-600 text-white shrink-0">
            <Siren className="h-3.5 w-3.5" />
          </span>
          <span className="rounded bg-rose-600/85 px-1.5 py-0.5 font-mono text-xs font-bold text-white shrink-0">
            {activeIncidents.length} SOS ĐANG MỞ
          </span>
          <span className={`rounded border px-2 py-0.5 font-mono text-xs font-bold shrink-0 ${ackChipClass}`}>
            {ackLabel}
            {unackCount > 1 ? ` (${unackCount} ca chờ)` : ""}
          </span>
          <span className="font-bold text-white truncate">{primary.name}</span>
          <span className="hidden md:inline-flex items-center gap-1 text-rose-200/90 truncate">
            <MapPin className="h-3 w-3 shrink-0" />
            <span className="truncate max-w-[360px]">{primary.address}</span>
          </span>
        </div>
        <button
          type="button"
          onClick={() => void navigate({ to: "/" })}
          className="inline-flex items-center gap-1 rounded-md bg-rose-600 hover:bg-rose-500 px-3 py-1.5 text-xs font-bold text-white transition cursor-pointer shrink-0"
        >
          Mở Điều Phối Ngay
          <ArrowRight className="h-3.5 w-3.5" />
        </button>
      </div>
    </div>
  );
}
