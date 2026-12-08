import React, { createContext, useCallback, useContext, useEffect, useRef, useState } from "react";
import { io, type Socket } from "socket.io-client";
import { useQueryClient } from "@tanstack/react-query";
import { useRouterState } from "@tanstack/react-router";
import { useAdminAuth } from "@/context/AdminAuthContext";
import { getSocketBaseUrl, getStoredAdminToken } from "@/lib/api";

export interface OnlineTocOperator {
  socketId: string;
  id: string;
  name: string;
  email: string;
  role: string;
  roleTitle: string;
  badgeNumber: string;
  currentPath: string;
  connectedAt: string;
}

export interface ActiveCaseClaim {
  caseKey: string;
  entityType: string;
  entityId: string;
  operatorId: string;
  operatorName: string;
  operatorRole: string;
  badgeNumber: string;
  socketId: string | null;
  claimedAt: string;
  expiresAt: number;
}

export interface LiveTocToast {
  id: string;
  severity: "critical" | "warning" | "info" | "success";
  title: string;
  detail: string;
  route?: string;
  createdAt: string;
}

export interface ClaimActionResult {
  ok: boolean;
  reason?: string;
  claim?: ActiveCaseClaim;
  claimedBy?: ActiveCaseClaim;
}

interface AdminRealtimeContextValue {
  connected: boolean;
  latencyMs: number | null;
  onlineOperators: OnlineTocOperator[];
  caseClaims: ActiveCaseClaim[];
  liveToasts: LiveTocToast[];
  soundMuted: boolean;
  toggleSoundMuted: () => void;
  dismissToast: (id: string) => void;
  claimCase: (
    entityType: "INCIDENT" | "KYC" | "DECISION",
    entityId: string,
    forceTakeover?: boolean,
  ) => Promise<ClaimActionResult>;
  releaseCase: (
    entityType: "INCIDENT" | "KYC" | "DECISION",
    entityId: string,
  ) => Promise<{ ok: boolean; reason?: string }>;
  getClaimFor: (
    entityType: "INCIDENT" | "KYC" | "DECISION",
    entityId: string | undefined | null,
  ) => ActiveCaseClaim | null;
}

const AdminRealtimeContext = createContext<AdminRealtimeContextValue | undefined>(undefined);

function formatLiveEventToToast(eventType: string, payload: Record<string, unknown>): LiveTocToast {
  const id = `${Date.now()}-${Math.random().toString(36).slice(2, 7)}`;
  const createdAt = new Date().toISOString();
  switch (eventType) {
    case "NEW_SOS_ALERT":
    case "EMERGENCY_SOS":
    case "RADAR_INCIDENT_CREATED":
      return {
        id,
        severity: "critical",
        title: "Cảnh báo SOS thời gian thực",
        detail: String(payload.victimName || payload.name || payload.message || "Vừa phát sinh tín hiệu khẩn cấp mới trên bản đồ TOC"),
        route: "/",
        createdAt,
      };
    case "HERO_PANIC":
      return {
        id,
        severity: "critical",
        title: "Hiệp sĩ kích hoạt Panic khẩn!",
        detail: String(payload.heroName || payload.message || "Hiệp sĩ đang gặp nguy hiểm tại hiện trường"),
        route: "/",
        createdAt,
      };
    case "DOCUMENT_SIGNED":
    case "toc:document_signed":
      return {
        id,
        severity: "success",
        title: `Đã ký số văn bản ${String(payload.docNumber || "")}`.trim(),
        detail: String(payload.title || "Văn bản pháp lý đã được đóng dấu SHA-256 & lưu kho"),
        route: "/documents",
        createdAt,
      };
    case "DECISION_EXECUTED":
    case "toc:decision_executed":
      return {
        id,
        severity: "info",
        title: "Phán đoán AI đã được phê duyệt",
        detail: `Hành động ${String(payload.action || "EXECUTE")} — bởi ${String(payload.operatorName || payload.updatedBy || "TOC")}`,
        route: "/decisions",
        createdAt,
      };
    case "POLICY_UPDATED":
    case "toc:policy_updated":
      return {
        id,
        severity: "warning",
        title: `Cập nhật Chính sách AI v${String(payload.version || "")}`,
        detail: String(payload.changeReason || `Đã cập nhật ${String(payload.diffCount ?? "")} ngưỡng tác chiến TOC`),
        route: "/system",
        createdAt,
      };
    case "KYC_SUBMITTED":
      return {
        id,
        severity: "info",
        title: "Hồ sơ KYC Hiệp sĩ mới",
        detail: String(payload.name || "Có hồ sơ đăng ký Hiệp sĩ chờ thẩm định"),
        route: "/kyc",
        createdAt,
      };
    default:
      return {
        id,
        severity: "info",
        title: `Sự kiện TOC: ${eventType}`,
        detail: String(payload.message || "Dữ liệu tác chiến vừa được đồng bộ thời gian thực"),
        createdAt,
      };
  }
}

export function AdminRealtimeProvider({ children }: { children: React.ReactNode }) {
  const { isAuthenticated, adminUser } = useAdminAuth();
  const queryClient = useQueryClient();
  const pathname = useRouterState({ select: (s) => s.location.pathname });

  const socketRef = useRef<Socket | null>(null);
  const [connected, setConnected] = useState(false);
  const [latencyMs, setLatencyMs] = useState<number | null>(null);
  const [onlineOperators, setOnlineOperators] = useState<OnlineTocOperator[]>([]);
  const [caseClaims, setCaseClaims] = useState<ActiveCaseClaim[]>([]);
  const [liveToasts, setLiveToasts] = useState<LiveTocToast[]>([]);
  const [soundMuted, setSoundMuted] = useState(false);

  const dismissToast = useCallback((id: string) => {
    setLiveToasts((prev) => prev.filter((item) => item.id !== id));
  }, []);

  const pushToast = useCallback((toast: LiveTocToast) => {
    setLiveToasts((prev) => [toast, ...prev].slice(0, 4));
    window.setTimeout(() => {
      setLiveToasts((prev) => prev.filter((item) => item.id !== toast.id));
    }, 7500);
  }, []);

  const invalidateTocQueries = useCallback(
    (eventType: string) => {
      void queryClient.invalidateQueries({ queryKey: ["admin-workload-badges"] });
      void queryClient.invalidateQueries({ queryKey: ["admin-executive-summary"] });

      if (
        eventType === "NEW_SOS_ALERT" ||
        eventType === "EMERGENCY_SOS" ||
        eventType === "RADAR_INCIDENT_CREATED" ||
        eventType === "HERO_PANIC" ||
        eventType.includes("HERO") ||
        eventType.includes("DISPATCH") ||
        eventType.includes("RESCUE")
      ) {
        void queryClient.invalidateQueries({ queryKey: ["admin-overview"] });
        void queryClient.invalidateQueries({ queryKey: ["hero-radar"] });
      }
      if (eventType === "DOCUMENT_SIGNED" || eventType === "toc:document_signed") {
        void queryClient.invalidateQueries({ queryKey: ["admin-official-documents"] });
      }
      if (eventType === "DECISION_EXECUTED" || eventType === "toc:decision_executed") {
        void queryClient.invalidateQueries({ queryKey: ["admin-decisions-queue"] });
        void queryClient.invalidateQueries({ queryKey: ["admin-ml-pipeline-health"] });
      }
      if (eventType === "POLICY_UPDATED" || eventType === "toc:policy_updated") {
        void queryClient.invalidateQueries({ queryKey: ["admin-toc-policies"] });
      }
      if (eventType === "KYC_SUBMITTED") {
        void queryClient.invalidateQueries({ queryKey: ["kyc-queue"] });
      }
    },
    [queryClient],
  );

  useEffect(() => {
    if (typeof window === "undefined" || !isAuthenticated || !adminUser) {
      return;
    }

    const token = getStoredAdminToken();
    if (!token) return;

    const socket = io(getSocketBaseUrl(), {
      auth: { token, adminToken: token },
      transports: ["websocket", "polling"],
      reconnection: true,
      reconnectionDelay: 1500,
      reconnectionDelayMax: 8000,
    });
    socketRef.current = socket;

    const measurePing = () => {
      if (!socket.connected) return;
      const t0 = performance.now();
      socket.emit("toc:ping", () => {
        const dt = Math.max(1, Math.round(performance.now() - t0));
        setLatencyMs(dt);
      });
    };

    socket.on("connect", () => {
      setConnected(true);
      socket.emit("toc:update_path", { path: window.location.pathname || "/" });
      measurePing();
    });

    socket.on("disconnect", () => {
      setConnected(false);
    });

    socket.on("toc:operators_online", (data: { operators?: OnlineTocOperator[] }) => {
      if (Array.isArray(data?.operators)) {
        setOnlineOperators(data.operators);
      }
    });

    socket.on("toc:case_claims_updated", (data: { claims?: ActiveCaseClaim[] }) => {
      if (Array.isArray(data?.claims)) {
        setCaseClaims(data.claims);
      }
    });

    socket.on(
      "toc:live_event",
      (evt: { eventType?: string; payload?: Record<string, unknown> }) => {
        const type = evt?.eventType || "TOC_UPDATE";
        const payload = evt?.payload || {};
        invalidateTocQueries(type);
        pushToast(formatLiveEventToToast(type, payload));
      },
    );

    const legacyEvents = [
      "RADAR_INCIDENT_CREATED",
      "EMERGENCY_SOS",
      "HERO_PANIC",
      "NEW_SOS_ALERT",
      "KYC_SUBMITTED",
    ];
    for (const evtName of legacyEvents) {
      socket.on(evtName, (payload: Record<string, unknown> = {}) => {
        invalidateTocQueries(evtName);
        pushToast(formatLiveEventToToast(evtName, payload));
      });
    }

    const pingTimer = window.setInterval(measurePing, 25_000);

    return () => {
      window.clearInterval(pingTimer);
      socket.disconnect();
      socketRef.current = null;
      setConnected(false);
      setLatencyMs(null);
    };
  }, [isAuthenticated, adminUser, invalidateTocQueries, pushToast]);

  useEffect(() => {
    const socket = socketRef.current;
    if (socket && socket.connected && pathname) {
      socket.emit("toc:update_path", { path: pathname });
    }
  }, [pathname]);

  const claimCase = useCallback(
    (
      entityType: "INCIDENT" | "KYC" | "DECISION",
      entityId: string,
      forceTakeover = false,
    ): Promise<ClaimActionResult> => {
      return new Promise((resolve) => {
        const socket = socketRef.current;
        if (!socket || !socket.connected) {
          resolve({ ok: false, reason: "SOCKET_DISCONNECTED" });
          return;
        }
        socket.emit(
          "toc:claim_case",
          { entityType, entityId, forceTakeover },
          (res: ClaimActionResult) => {
            resolve(res || { ok: false, reason: "NO_RESPONSE" });
          },
        );
      });
    },
    [],
  );

  const releaseCase = useCallback(
    (
      entityType: "INCIDENT" | "KYC" | "DECISION",
      entityId: string,
    ): Promise<{ ok: boolean; reason?: string }> => {
      return new Promise((resolve) => {
        const socket = socketRef.current;
        if (!socket || !socket.connected) {
          resolve({ ok: false, reason: "SOCKET_DISCONNECTED" });
          return;
        }
        socket.emit(
          "toc:release_case",
          { entityType, entityId },
          (res: { ok: boolean; reason?: string }) => {
            resolve(res || { ok: false });
          },
        );
      });
    },
    [],
  );

  const getClaimFor = useCallback(
    (
      entityType: "INCIDENT" | "KYC" | "DECISION",
      entityId: string | undefined | null,
    ): ActiveCaseClaim | null => {
      if (!entityId) return null;
      const key = `${entityType.toUpperCase()}:${String(entityId)}`;
      return caseClaims.find((c) => c.caseKey === key) || null;
    },
    [caseClaims],
  );

  const toggleSoundMuted = useCallback(() => {
    setSoundMuted((prev) => !prev);
  }, []);

  return (
    <AdminRealtimeContext.Provider
      value={{
        connected,
        latencyMs,
        onlineOperators,
        caseClaims,
        liveToasts,
        soundMuted,
        toggleSoundMuted,
        dismissToast,
        claimCase,
        releaseCase,
        getClaimFor,
      }}
    >
      {children}
    </AdminRealtimeContext.Provider>
  );
}

export function useAdminRealtime(): AdminRealtimeContextValue {
  const ctx = useContext(AdminRealtimeContext);
  if (!ctx) {
    return {
      connected: false,
      latencyMs: null,
      onlineOperators: [],
      caseClaims: [],
      liveToasts: [],
      soundMuted: false,
      toggleSoundMuted: () => {},
      dismissToast: () => {},
      claimCase: async () => ({ ok: false, reason: "NO_PROVIDER" }),
      releaseCase: async () => ({ ok: false, reason: "NO_PROVIDER" }),
      getClaimFor: () => null,
    };
  }
  return ctx;
}
