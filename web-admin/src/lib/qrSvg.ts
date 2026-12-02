import QRCode from "qrcode";

/**
 * Sinh chuỗi Data URI PNG chứa mã QR hoạt động 100% offline (không gọi API ngoài),
 * tối ưu cho việc quét bằng camera điện thoại của Hội đồng & thiết bị A71/A53.
 */
export async function generateOfflineQrDataUrl(value: string, width = 180): Promise<string> {
  if (!value) return "";
  return QRCode.toDataURL(value, {
    width,
    margin: 1,
    errorCorrectionLevel: "M",
    color: {
      dark: "#0f172a",
      light: "#ffffff",
    },
  });
}
