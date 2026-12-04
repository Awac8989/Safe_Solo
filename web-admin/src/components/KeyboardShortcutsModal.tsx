import { Keyboard, X } from "lucide-react";

const SHORTCUTS = [
  { keys: ["Ctrl", "K"], desc: "Mở Bảng Lệnh Toàn cục & Tìm kiếm liên thông (SOS / User / Văn bản)" },
  { keys: ["Alt", "L"], desc: "Khóa màn hình tạm thời chuẩn ISO 27001 (giữ nguyên phiên trực)" },
  { keys: ["Alt", "T"], desc: "Chuyển nhanh Chế độ Phòng trực Tối ↔ Văn phòng Sáng" },
  { keys: ["G", "O"], desc: "Về Trung tâm Điều phối SOS (/)" },
  { keys: ["G", "E"], desc: "Mở Tổng quan Ban Điều hành & SLA (/executive)" },
  { keys: ["G", "D"], desc: "Mở Trung tâm Phán đoán & Dữ liệu AI (/decisions)" },
  { keys: ["G", "V"], desc: "Mở Kho Quyết định & Hồ sơ Pháp lý (/documents)" },
  { keys: ["G", "K"], desc: "Mở hàng đợi Thẩm định KYC 6 Ngạch (/kyc)" },
  { keys: ["?"], desc: "Mở / Đóng bảng phím tắt điều hành này" },
  { keys: ["Esc"], desc: "Đóng hộp thoại hoặc bảng lệnh đang mở" },
];

export function KeyboardShortcutsModal({
  open,
  onClose,
}: {
  open: boolean;
  onClose: () => void;
}) {
  if (!open) return null;

  return (
    <div
      className="fixed inset-0 z-50 flex items-center justify-center bg-black/70 p-4 backdrop-blur-sm"
      onClick={onClose}
    >
      <div
        className="w-full max-w-lg rounded-2xl border border-border bg-card shadow-2xl overflow-hidden"
        onClick={(e) => e.stopPropagation()}
      >
        <div className="flex items-center justify-between border-b border-border px-5 py-3.5">
          <div className="flex items-center gap-2 text-sm font-bold">
            <Keyboard className="h-4 w-4 text-primary" />
            Phím tắt Điều hành Nhanh — SafeSolo TOC
          </div>
          <button
            type="button"
            onClick={onClose}
            className="rounded-lg p-1 text-muted-foreground hover:bg-accent cursor-pointer"
          >
            <X className="h-4 w-4" />
          </button>
        </div>
        <div className="divide-y divide-border/60 px-5 py-2">
          {SHORTCUTS.map((s, idx) => (
            <div key={idx} className="flex items-center justify-between gap-4 py-2.5 text-xs">
              <span className="text-foreground/90">{s.desc}</span>
              <div className="flex items-center gap-1 shrink-0">
                {s.keys.map((k) => (
                  <kbd
                    key={k}
                    className="rounded border border-border bg-muted px-2 py-0.5 font-mono text-[11px] font-bold text-foreground shadow-xs"
                  >
                    {k}
                  </kbd>
                ))}
              </div>
            </div>
          ))}
        </div>
      </div>
    </div>
  );
}
