import { useEffect, useRef, useState } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { io, type Socket } from "socket.io-client";
import { getSocketBaseUrl, getStoredAdminToken } from "@/lib/api";

export type TocLiveRescueEvent = {
  event: string;
  title: string;
  severity: "critical" | "warning" | "info" | "success";
  incidentId?: string;
  receivedAt: string;
  payload?: any;
};

const TOC_EVENTS: Array<{
  name: string;
  label: string;
  severity: TocLiveRescueEvent["severity"];
  invalidateKeys: string[][];
}> = [
  {
    name: "RADAR_INCIDENT_CREATED",
    label: "Sự cố SOS mới phát vào bàn trực TOC",
    severity: "critical",
    invalidateKeys: [["admin-overview"], ["hero-radar"]],
  },
  {
    name: "DURESS_COVERT_ESCALATION",
    label: "CẢNH BÁO P0_SILENT: Nạn nhân vừa nhập mã Duress PIN cưỡng bức!",
    severity: "critical",
    invalidateKeys: [["admin-overview"], ["audit-logs"]],
  },
  {
    name: "emergency:duress",
    label: "CẢNH BÁO BÁO ĐỘNG IM LẶNG (Duress PIN)",
    severity: "critical",
    invalidateKeys: [["admin-overview"], ["audit-logs"]],
  },
  {
    name: "SCENE_HAZARD_ALERT",
    label: "HIỆN TRƯỜNG NGUY HIỂM 3S: Hiệp sĩ yêu cầu chi viện 113/114/115!",
    severity: "critical",
    invalidateKeys: [["admin-overview"], ["audit-logs"]],
  },
  {
    name: "HERO_ACCEPTED",
    label: "Hiệp sĩ đã nhận ca cứu hộ và bắt đầu di chuyển",
    severity: "success",
    invalidateKeys: [["admin-overview"], ["hero-fleet"], ["hero-radar"]],
  },
  {
    name: "BUDDY_PAIRED",
    label: "Hiệp sĩ hỗ trợ (Slot 2 / AED) đã ghép đội cứu hộ",
    severity: "success",
    invalidateKeys: [["admin-overview"], ["hero-fleet"]],
  },
  {
    name: "HERO_ARRIVED",
    label: "Hiệp sĩ đã tiếp cận hiện trường (≤ 50m)",
    severity: "info",
    invalidateKeys: [["admin-overview"]],
  },
  {
    name: "HANDSHAKE_VERIFIED",
    label: "Đã xác thực thành công mã an toàn 2 chiều 4 chữ số",
    severity: "success",
    invalidateKeys: [["admin-overview"]],
  },
  {
    name: "BREAK_GLASS_UNLOCKED",
    label: "Hiệp sĩ đã mở khóa Break-Glass (đã ghi Audit Log)",
    severity: "warning",
    invalidateKeys: [["admin-overview"], ["audit-logs"]],
  },
  {
    name: "HERO_BACKUP_REQUESTED",
    label: "Hiệp sĩ tại hiện trường vừa yêu cầu chi viện thêm người / AED / 115",
    severity: "warning",
    invalidateKeys: [["admin-overview"], ["hero-fleet"]],
  },
  {
    name: "HERO_LOCATION_UPDATE",
    label: "Cập nhật tọa độ GPS live của Hiệp sĩ",
    severity: "info",
    invalidateKeys: [["admin-overview"]],
  },
  {
    name: "HERO_REASSIGNED",
    label: "TOC đã thu hồi và tái điều phối Hiệp sĩ",
    severity: "warning",
    invalidateKeys: [["admin-overview"], ["hero-fleet"]],
  },
  {
    name: "INCIDENT_RING_EXPANDED",
    label: "Đã mở rộng tìm kiếm Hiệp sĩ sang Vòng 2 (5 km)",
    severity: "warning",
    invalidateKeys: [["admin-overview"]],
  },
  {
    name: "INCIDENT_ESCALATED_115",
    label: "Đã leo thang 115 và gửi Pre-Arrival tới Bệnh viện tiếp nhận",
    severity: "critical",
    invalidateKeys: [["admin-overview"], ["audit-logs"]],
  },
  {
    name: "INCIDENT_HANDED_OVER",
    label: "Đã hoàn tất bàn giao SBAR 115 và đóng ca an toàn",
    severity: "success",
    invalidateKeys: [["admin-overview"], ["hero-fleet"]],
  },
  {
    name: "RADAR_INCIDENT_RESOLVED",
    label: "Sự cố đã được giải quyết / kết thúc",
    severity: "success",
    invalidateKeys: [["admin-overview"], ["hero-fleet"]],
  },
  {
    name: "hero:duty_updated",
    label: "Cập nhật trạng thái trực chiến của Hiệp sĩ",
    severity: "info",
    invalidateKeys: [["hero-fleet"], ["hero-radar"]],
  },
];

export function useTocRescueSocket(options?: {
  onCriticalEvent?: (evt: TocLiveRescueEvent) => void;
}) {
  const queryClient = useQueryClient();
  const [connected, setConnected] = useState(false);
  const [lastEvent, setLastEvent] = useState<TocLiveRescueEvent | null>(null);
  const debounceRef = useRef<number | null>(null);
  const pendingKeysRef = useRef<Set<string>>(new Set());
  const onCriticalRef = useRef(options?.onCriticalEvent);
  onCriticalRef.current = options?.onCriticalEvent;

  useEffect(() => {
    const token = getStoredAdminToken();
    if (!token) return;

    const socket: Socket = io(getSocketBaseUrl(), {
      transports: ["websocket", "polling"],
      auth: { token },
      reconnection: true,
      reconnectionAttempts: Infinity,
      reconnectionDelay: 1500,
    });

    const scheduleInvalidation = (keys: string[][]) => {
      for (const k of keys) {
        pendingKeysRef.current.add(JSON.stringify(k));
      }
      if (debounceRef.current !== null) return;
      debounceRef.current = window.setTimeout(() => {
        const snapshot = Array.from(pendingKeysRef.current);
        pendingKeysRef.current.clear();
        debounceRef.current = null;
        for (const serialized of snapshot) {
          try {
            const key = JSON.parse(serialized) as string[];
            void queryClient.invalidateQueries({ queryKey: key });
          } catch {
            // ignore malformed key
          }
        }
      }, 300);
    };

    socket.on("connect", () => {
      setConnected(true);
      socket.emit("join_admin_toc", { role: "TOC_DISPATCHER" });
    });

    socket.on("disconnect", () => {
      setConnected(false);
    });

    for (const cfg of TOC_EVENTS) {
      socket.on(cfg.name, (payload: any) => {
        scheduleInvalidation(cfg.invalidateKeys);
        // Không ghi đè thanh thông báo bởi GPS ping thường xuyên
        if (cfg.name !== "HERO_LOCATION_UPDATE") {
          const evt: TocLiveRescueEvent = {
            event: cfg.name,
            title: cfg.label,
            severity: cfg.severity,
            incidentId: payload?.incidentId || payload?.incident?.id || payload?.id,
            receivedAt: new Date().toISOString(),
            payload,
          };
          setLastEvent(evt);
          if (cfg.severity === "critical") {
            onCriticalRef.current?.(evt);
          }
        }
      });
    }

    return () => {
      if (debounceRef.current !== null) {
        window.clearTimeout(debounceRef.current);
        debounceRef.current = null;
      }
      socket.disconnect();
    };
  }, [queryClient]);

  return {
    connected,
    lastEvent,
    clearLastEvent: () => setLastEvent(null),
  };
}
