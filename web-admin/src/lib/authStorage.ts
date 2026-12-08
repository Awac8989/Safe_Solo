/**
 * Nhóm 64 (P2-A2): Quản lý lưu trữ phiên Admin TOC tách gọn khỏi api.ts
 * (tái xuất 100% qua api.ts để giữ tương thích ngược tuyệt đối).
 */
export const ADMIN_SESSION_STORAGE_KEY = "safesolo_admin_session_v1";

export type StoredAdminSession = {
  token?: string;
  refreshToken?: string;
  [key: string]: unknown;
};

export function readStoredAdminSession(): StoredAdminSession | null {
  if (typeof window === "undefined") return null;
  try {
    const raw = window.localStorage.getItem(ADMIN_SESSION_STORAGE_KEY);
    if (!raw) return null;
    return JSON.parse(raw) as StoredAdminSession;
  } catch {
    return null;
  }
}

export function getStoredAdminToken(): string | null {
  const parsed = readStoredAdminSession();
  return typeof parsed?.token === "string" && parsed.token.trim().length > 0 ? parsed.token.trim() : null;
}

export function getStoredAdminRefreshToken(): string | null {
  const parsed = readStoredAdminSession();
  return typeof parsed?.refreshToken === "string" && parsed.refreshToken.trim().length > 0
    ? parsed.refreshToken.trim()
    : null;
}

export function updateStoredAdminTokens(token: string, refreshToken?: string | null) {
  if (typeof window === "undefined") return;
  try {
    const existing = readStoredAdminSession() || {};
    const next: StoredAdminSession = {
      ...existing,
      token,
      ...(refreshToken ? { refreshToken } : {}),
    };
    window.localStorage.setItem(ADMIN_SESSION_STORAGE_KEY, JSON.stringify(next));
  } catch { }
}
