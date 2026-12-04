import { useState } from "react";
import { Lock, LogOut, ShieldCheck, Unlock } from "lucide-react";
import { useAdminAuth } from "@/context/AdminAuthContext";
import { verifyAdminUnlockApi } from "@/lib/api";

export function WorkstationLockOverlay({
  locked,
  onUnlock,
}: {
  locked: boolean;
  onUnlock: () => void;
}) {
  const { adminUser, logout } = useAdminAuth();
  const [password, setPassword] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [loading, setLoading] = useState(false);

  if (!locked || !adminUser) return null;

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!password.trim()) return;
    setLoading(true);
    setError(null);
    try {
      await verifyAdminUnlockApi(password);
      setPassword("");
      onUnlock();
    } catch (err) {
      setError((err as Error).message || "Mật khẩu mở khóa không chính xác!");
    } finally {
      setLoading(false);
    }
  };

  return (
    <div className="fixed inset-0 z-[100] flex items-center justify-center bg-slate-950/92 backdrop-blur-xl p-4">
      <div className="w-full max-w-md rounded-2xl border border-slate-800 bg-slate-900 p-6 shadow-2xl space-y-5 text-slate-100">
        <div className="text-center space-y-2">
          <div className="mx-auto flex h-14 w-14 items-center justify-center rounded-2xl border border-amber-500/40 bg-amber-500/15 text-amber-400">
            <Lock className="h-7 w-7" />
          </div>
          <p className="text-[11px] font-mono uppercase tracking-widest text-amber-400 font-bold">
            ISO 27001 · KHÓA BÀN TRỰC TẠM THỜI
          </p>
          <h2 className="text-lg font-bold">{adminUser.name}</h2>
          <p className="text-xs text-slate-400">
            {adminUser.roleTitle} · Mã hiệu <b className="font-mono text-slate-200">{adminUser.badgeNumber}</b>
          </p>
          <p className="text-[11px] text-emerald-400 flex items-center justify-center gap-1">
            <ShieldCheck className="h-3.5 w-3.5" />
            Phiên trực &amp; kết nối Socket.IO vẫn duy trì an toàn ở nền
          </p>
        </div>

        <form onSubmit={handleSubmit} className="space-y-3">
          <div>
            <label className="block text-xs font-semibold text-slate-300 mb-1">
              Nhập mật khẩu ca trực để tiếp tục làm việc
            </label>
            <input
              type="password"
              autoFocus
              value={password}
              onChange={(e) => setPassword(e.target.value)}
              placeholder="••••••••"
              className="w-full rounded-xl border border-slate-700 bg-slate-950 px-3.5 py-2.5 text-sm text-white outline-none focus:border-primary"
            />
          </div>

          {error && (
            <p className="rounded-lg border border-rose-500/40 bg-rose-500/15 px-3 py-2 text-xs text-rose-300">
              {error}
            </p>
          )}

          <button
            type="submit"
            disabled={loading || !password.trim()}
            className="w-full inline-flex items-center justify-center gap-2 rounded-xl bg-primary py-2.5 text-xs font-bold text-primary-foreground hover:bg-primary/90 cursor-pointer disabled:opacity-50"
          >
            <Unlock className="h-4 w-4" />
            {loading ? "Đang xác thực..." : "Mở khóa Bàn trực TOC"}
          </button>
        </form>

        <div className="pt-2 border-t border-slate-800 flex justify-center">
          <button
            type="button"
            onClick={() => {
              onUnlock();
              logout();
            }}
            className="inline-flex items-center gap-1.5 text-xs text-slate-400 hover:text-rose-400 cursor-pointer"
          >
            <LogOut className="h-3.5 w-3.5" /> Chuyển tài khoản / Đăng xuất hoàn toàn
          </button>
        </div>
      </div>
    </div>
  );
}
