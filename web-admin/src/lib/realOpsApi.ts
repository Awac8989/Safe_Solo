import { API_BASE_URL, getStoredAdminToken } from "@/lib/api";

async function adminRequest<T>(path: string, init?: RequestInit): Promise<T> {
  const token = getStoredAdminToken();
  const response = await fetch(`${API_BASE_URL}${path}`, {
    headers: {
      "Content-Type": "application/json",
      "x-api-key": "default-public-api-key-123",
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
      ...(init?.headers || {}),
    },
    ...init,
  });
  const data = await response.json().catch(() => null);
  if (!response.ok) {
    throw new Error(data?.error || data?.message || `Request failed: ${response.status}`);
  }
  return data as T;
}

// 1. Proactive Monitor (Live Journeys + Safety Timers + At-Risk Check-ins)
export type ProactiveJourneyItem = {
  id: string;
  userId: string;
  userName: string;
  userPhone: string;
  destinationLabel: string;
  travelMode: "WALKING" | "MOTORBIKE" | "BICYCLE" | "CAR_TAXI" | string;
  rideInfo: {
    licensePlate: string;
    transportProvider: string;
    driverOrCompanionName: string;
    vehicleColor: string;
    note: string;
  };
  status: "IN_TRANSIT" | "ARRIVED_SAFE" | "OVERDUE_ALARM" | "CANCELLED" | string;
  startedAt: string | null;
  expectedArrivalAt: string | null;
  lastPingAt: string | null;
  minutesRemaining: number | null;
  batteryLevel: number | null;
  currentLocation: { lat: number; lng: number } | null;
  shareToken: string | null;
  deviationAlertTriggered: boolean;
  anomalyReason: string;
  escalatedIncidentId: string | null;
};

export type ProactiveTimerItem = {
  id: string;
  userId: string;
  userName: string;
  userPhone: string;
  contextType: "VISITOR_REPAIR" | "APARTMENT_VIEWING" | "FIRST_DATE" | "SOLO_HOME" | "OTHER" | string;
  contextNote: string;
  addressLabel: string;
  location: { lat: number; lng: number } | null;
  durationMinutes: number;
  startedAt: string | null;
  expiresAt: string | null;
  closedAt: string | null;
  minutesRemaining: number | null;
  status: "ACTIVE" | "SAFE_CLOSED" | "DURESS_TRIGGERED" | "OVERDUE_SOS" | "CANCELLED" | string;
  escalatedIncidentId: string | null;
  escalatedShareToken: string | null;
};

export type CheckinAtRiskItem = {
  userId: string;
  fullName: string;
  phone: string;
  personaType?: string;
  personaLabel?: string;
  checkinMode?: "SCHEDULED" | "INTERVAL" | string;
  checkinScheduleTimes?: string[];
  checkinStage?: "REMINDER" | "WELFARE_CHECK" | "ESCALATED_SOS" | "VAULT_72H" | "SAFE" | string;
  overdueMinutes?: number;
  welfareThresholdMinutes?: number;
  sosThresholdMinutes?: number;
  currentStatus: string;
  lastCheckInAt: string | null;
  lastActivityAt?: string | null;
  nextCheckinDeadline: string | null;
  minutesToDeadline: number | null;
  timerIntervalMinutes: number;
  emergencyContactsCount: number;
};

export type ProactiveMonitorResponse = {
  summary: {
    activeJourneys: number;
    overdueJourneys: number;
    activeTimers: number;
    overdueTimers: number;
    checkinsAtRisk: number;
    welfareCheckCount?: number;
    escalatedCheckinCount?: number;
  };
  journeys: ProactiveJourneyItem[];
  safetyTimers: ProactiveTimerItem[];
  checkinsAtRisk: CheckinAtRiskItem[];
};

export const fetchProactiveMonitor = () =>
  adminRequest<{ success: true; data: ProactiveMonitorResponse }>("/admin/proactive-monitor");

export const adminVerifyUserSafeApi = (userId: string, note?: string) =>
  adminRequest<{
    success: true;
    data: {
      userId: string;
      fullName: string;
      currentStatus: string;
      checkinStage: string;
      nextDeadline: string | null;
      verifiedBy: string;
      note: string;
    };
  }>(`/admin/users/${encodeURIComponent(userId)}/verify-safe`, {
    method: "POST",
    body: JSON.stringify({ note: note || "" }),
  });

export const adminEscalateCheckinSosApi = (userId: string, note?: string) =>
  adminRequest<{
    success: true;
    data: {
      userId: string;
      fullName: string;
      emergencyLogId: string | null;
      checkinStage: string;
      note: string;
    };
  }>(`/admin/users/${encodeURIComponent(userId)}/escalate-sos`, {
    method: "POST",
    body: JSON.stringify({ note: note || "" }),
  });

export const pingJourneySafety = (journeyId: string) =>
  adminRequest<{
    success: true;
    data: { journeyId: string; userId: string; userName: string; message: string; sentAt: string };
  }>(`/admin/journeys/${encodeURIComponent(journeyId)}/ping`, { method: "POST" });

// 2. Incident History & Case Management (with Operator Notes & Blackbox Evidence)
export type IncidentHistoryItem = {
  id: string;
  source: "emergency_log" | "rescue_incident";
  userId: string;
  victimName: string;
  victimPhone: string;
  type: "SOS" | "DURESS" | "MEDICAL";
  rawType: string;
  status: "OPEN" | "RESOLVED" | "CANCELLED";
  address: string;
  location: { lat: number; lng: number } | null;
  createdAt: string | null;
  resolvedAt: string | null;
  resolutionNotes: string;
  shareToken: string | null;
  evidenceCount: number;
  notesCount: number;
};

export type IncidentHistoryResponse = {
  summary: {
    total: number;
    open: number;
    resolved: number;
    cancelled: number;
  };
  items: IncidentHistoryItem[];
};

export type IncidentOperatorNote = {
  id: string;
  note: string;
  category: "VERIFY_CALL" | "DISPATCH_NOTE" | "RESOLUTION_REASON" | "HANDOVER_NOTE" | string;
  actorName: string;
  actorRole: string;
  badgeNumber: string;
  createdAt: string | null;
};

export type IncidentEvidenceItem = {
  id: string;
  triggerSource: string;
  sequenceNumber: number;
  evidenceHash: string | null;
  prevHash: string | null;
  hasPhoto: boolean;
  hasAudio: boolean;
  photoUrl: string | null;
  audioUrl: string | null;
  lat: number | null;
  lng: number | null;
  createdAt: string | null;
};

export type IncidentCaseDetail = {
  incidentId: string;
  notes: IncidentOperatorNote[];
  evidences: IncidentEvidenceItem[];
};

export const fetchIncidentHistory = (params?: { status?: string; type?: string; q?: string; limit?: number }) => {
  const sp = new URLSearchParams();
  if (params?.status) sp.set("status", params.status);
  if (params?.type) sp.set("type", params.type);
  if (params?.q) sp.set("q", params.q);
  if (params?.limit) sp.set("limit", String(params.limit));
  const qs = sp.toString();
  return adminRequest<{ success: true; data: IncidentHistoryResponse }>(
    `/admin/incidents/history${qs ? `?${qs}` : ""}`,
  );
};

export const fetchIncidentCaseDetail = (incidentId: string) =>
  adminRequest<{ success: true; data: IncidentCaseDetail }>(
    `/admin/incidents/${encodeURIComponent(incidentId)}/notes`,
  );

export const postIncidentOperatorNote = (
  incidentId: string,
  payload: { note: string; category: string },
) =>
  adminRequest<{ success: true; data: IncidentOperatorNote }>(
    `/admin/incidents/${encodeURIComponent(incidentId)}/notes`,
    {
      method: "POST",
      body: JSON.stringify(payload),
    },
  );

// 3. System Health (Azure VPS + MongoDB + Redis + Real Channels) & TOC Staff RBAC
export type SystemHealthData = {
  capturedAt: string;
  host: {
    hostname: string;
    platform: string;
    nodeVersion: string;
    uptimeSeconds: number;
    processUptimeSeconds: number;
    cpuCores: number;
    cpuModel: string;
    loadAvg1m: number;
    loadAvg5m: number;
    loadAvg15m: number;
    memoryTotalGb: number;
    memoryUsedGb: number;
    memoryUsedPercent: number;
    processRssMb: number;
    processHeapUsedMb: number;
    disk: {
      totalGb: number;
      usedGb: number;
      freeGb: number;
      usedPercent: number;
    } | null;
  };
  database: {
    connected: boolean;
    stats: {
      dbName: string;
      dataSizeMb: number;
      storageSizeMb: number;
      indexSizeMb: number;
      collectionsCount: number;
    } | null;
    collections: Array<{ name: string; label: string; count: number }>;
  };
  redis: {
    configured: boolean;
    status: string;
    latencyMs: number | null;
  };
  realtime: {
    socketConnectedClients: number;
  };
  channels: Array<{
    name: string;
    vendor: string;
    quota: string;
    success: number;
    ok: boolean;
    fallbackOrder: number;
    sent: number;
  }>;
  channelsMeta: {
    botUsername?: string;
    gmailAccount?: string;
    activePolling?: boolean;
    smtpConnected?: boolean;
  };
};

export type AdminStaffItem = {
  id: string;
  name: string;
  email: string;
  role: "superadmin" | "dispatcher" | "moderator";
  roleTitle: string;
  badgeNumber: string;
  isActive: boolean;
  source: "builtin" | "mongodb";
  lastLoginAt: string | null;
  createdAt: string | null;
};

export type AdminAuthLogItem = {
  id: string;
  actionType: string;
  email: string;
  role: string;
  badgeNumber: string;
  ip: string;
  reason: string;
  createdAt: string | null;
};

export const fetchSystemHealth = () =>
  adminRequest<{ success: true; data: SystemHealthData }>("/admin/system/health");

export const fetchAdminStaff = () =>
  adminRequest<{
    success: true;
    data: { staff: AdminStaffItem[]; recentAuthLogs: AdminAuthLogItem[] };
  }>("/admin/staff");

export const createAdminStaffApi = (payload: {
  name: string;
  email: string;
  password: string;
  role: "superadmin" | "dispatcher" | "moderator";
  roleTitle?: string;
  badgeNumber?: string;
}) =>
  adminRequest<{ success: true; data: AdminStaffItem }>("/admin/staff", {
    method: "POST",
    body: JSON.stringify(payload),
  });

export const updateAdminStaffApi = (
  staffId: string,
  payload: {
    isActive?: boolean;
    role?: "superadmin" | "dispatcher" | "moderator";
    password?: string;
    name?: string;
    roleTitle?: string;
  },
) =>
  adminRequest<{ success: true; data: AdminStaffItem }>(
    `/admin/staff/${encodeURIComponent(staffId)}`,
    {
      method: "PATCH",
      body: JSON.stringify(payload),
    },
  );

// 4. Deep User Profile (ICE Medical + Guardian Graph + Account Lock/Unlock)
export type UserDeepProfile = {
  userId: string;
  isActive: boolean;
  sleepModeUntil: string | null;
  dailyMedications: Array<{ id: string; name: string; dosage: string; timeHHmm: string }>;
  medicalProfile: {
    bloodType: string;
    allergies: string;
    medicalConditions: string;
    medications: string;
    emergencyNotes: string;
    hospitalPreference: string;
  } | null;
  guardianNetwork: Array<{
    connectionId: string;
    userId: string;
    fullName: string;
    phone: string;
    relationshipType: string;
    connectedVia: string;
    acceptedAt: string | null;
  }>;
  recentIncidents: Array<{
    id: string;
    type: string;
    isResolved: boolean;
    address: string;
    resolutionNotes: string;
    createdAt: string | null;
    resolvedAt: string | null;
  }>;
};

export const fetchUserDeepProfile = (userId: string) =>
  adminRequest<{ success: true; data: UserDeepProfile }>(
    `/admin/users/${encodeURIComponent(userId)}/profile`,
  );

export const updateUserAccountStatusApi = (
  userId: string,
  payload: { isActive: boolean; reason?: string },
) =>
  adminRequest<{
    success: true;
    data: { userId: string; fullName: string; isActive: boolean; reason: string; updatedAt: string };
  }>(`/admin/users/${encodeURIComponent(userId)}/status`, {
    method: "PATCH",
    body: JSON.stringify(payload),
  });
