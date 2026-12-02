import { useEffect, useState } from "react";
import { generateOfflineQrDataUrl } from "@/lib/qrSvg";

export function OfflineQrCode({
  value,
  size = 164,
  label,
}: {
  value: string;
  size?: number;
  label?: string;
}) {
  const [dataUrl, setDataUrl] = useState<string>("");

  useEffect(() => {
    let active = true;
    void generateOfflineQrDataUrl(value, size)
      .then((url) => {
        if (active) setDataUrl(url);
      })
      .catch(() => {
        if (active) setDataUrl("");
      });
    return () => {
      active = false;
    };
  }, [value, size]);

  if (!dataUrl) {
    return (
      <div
        className="flex items-center justify-center rounded-lg border border-border bg-white text-[11px] font-medium text-slate-500"
        style={{ width: size, height: size }}
      >
        Đang tạo QR...
      </div>
    );
  }

  return (
    <div className="inline-flex flex-col items-center gap-1.5 rounded-xl border border-slate-700 bg-white p-2 shadow-inner">
      <img
        src={dataUrl}
        alt={label || "SafeSolo Offline QR"}
        width={size}
        height={size}
        className="block rounded"
      />
      {label && (
        <span className="max-w-[180px] truncate text-[10px] font-bold text-slate-800">
          {label}
        </span>
      )}
    </div>
  );
}
