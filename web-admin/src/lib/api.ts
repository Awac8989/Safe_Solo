function resolveApiBaseUrl(): string {
  const configured =
    (import.meta.env.VITE_BACKEND_URL as string | undefined) ||
    (import.meta.env.VITE_API_URL as string | undefined);
  if (configured && configured.trim().length > 0) {
    return configured.trim().replace(/\/+$/, "");
  }
  if (
    typeof window !== "undefined" &&
    !["localhost", "127.0.0.1"].includes(window.location.hostname)
  ) {
    return "/api";
  }
  return "http://localhost:4000/api";
}

export const API_BASE_URL = resolveApiBaseUrl();
export const API_ORIGIN = API_BASE_URL.replace(/\/api\/?$/, "");

export function getSocketBaseUrl(): string {
  if (API_ORIGIN.startsWith("http://") || API_ORIGIN.startsWith("https://")) {
    return API_ORIGIN;
  }
  if (typeof window !== "undefined") {
    return window.location.origin;
  }
  return "http://127.0.0.1:4000";
}

export function isCloudOrigin(): boolean {
  if (typeof window === "undefined") return false;
  const host = window.location.hostname;
  return (
    window.location.protocol === "https:" ||
    (!["localhost", "127.0.0.1"].includes(host) &&
      !/^(10\.|192\.168\.|172\.(1[6-9]|2\d|3[0-1])\.)/.test(host))
  );
}

export function filterRoutableLanIps(ips?: string[] | null): string[] {
  if (!Array.isArray(ips)) return [];
  return ips.filter((ip) => {
    const trimmed = String(ip || "").trim();
    if (!trimmed) return false;
    if (trimmed.startsWith("127.")) return false;
    if (/^172\.(1[6-9]|2\d|3[0-1])\./.test(trimmed)) return false;
    return true;
  });
}

export function resolvePublicWebOrigin(lanIps?: string[] | null): string {
  if (typeof window === "undefined") {
    return "https://safesolo-102342.eastasia.cloudapp.azure.com";
  }
  if (isCloudOrigin()) {
    return window.location.origin;
  }
  const routable = filterRoutableLanIps(lanIps);
  const host = routable[0] || window.location.hostname;
  const port = window.location.port ? `:${window.location.port}` : "";
  return `${window.location.protocol}//${host}${port}`;
}

export function resolvePublicApiUrl(lanIps?: string[] | null): string {
  if (typeof window !== "undefined" && isCloudOrigin()) {
    return `${window.location.origin}/api`;
  }
  const routable = filterRoutableLanIps(lanIps);
  if (routable[0]) {
    return `http://${routable[0]}:4000/api`;
  }
  if (API_BASE_URL.startsWith("http://") || API_BASE_URL.startsWith("https://")) {
    return API_BASE_URL;
  }
  if (typeof window !== "undefined") {
    return `${window.location.origin}/api`;
  }
  return "http://localhost:4000/api";
}

export const ADMIN_SESSION_STORAGE_KEY = "safesolo_admin_session_v1";

const PUBLIC_API_KEY =
  (import.meta.env.VITE_PUBLIC_API_KEY as string | undefined)?.trim() ||
  "default-public-api-key-123";

type StoredAdminSession = {
  token?: string;
  refreshToken?: string;
  [key: string]: unknown;
};

function readStoredAdminSession(): StoredAdminSession | null {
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

function updateStoredAdminTokens(token: string, refreshToken?: string | null) {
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

let inFlightAdminRefresh: Promise<string | null> | null = null;
let lastUnauthorizedDispatchMs = 0;

async function refreshAdminSessionSingleFlight(): Promise<string | null> {
  if (inFlightAdminRefresh) return inFlightAdminRefresh;
  const refreshToken = getStoredAdminRefreshToken();
  if (!refreshToken) return null;

  inFlightAdminRefresh = (async () => {
    try {
      const resp = await fetch(`${API_BASE_URL}/admin/auth/refresh`, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "x-api-key": PUBLIC_API_KEY,
        },
        body: JSON.stringify({ refreshToken }),
      });
      if (!resp.ok) return null;
      const json = await resp.json().catch(() => null);
      const nextToken = typeof json?.data?.token === "string" ? json.data.token.trim() : "";
      const nextRefresh = typeof json?.data?.refreshToken === "string" ? json.data.refreshToken.trim() : "";
      if (!nextToken) return null;
      updateStoredAdminTokens(nextToken, nextRefresh || refreshToken);
      return nextToken;
    } catch {
      return null;
    } finally {
      inFlightAdminRefresh = null;
    }
  })();

  return inFlightAdminRefresh;
}

async function request<T>(path: string, init?: RequestInit, _isRetry = false): Promise<T> {
  const token = getStoredAdminToken();
  const response = await fetch(`${API_BASE_URL}${path}`, {
    ...init,
    headers: {
      "Content-Type": "application/json",
      "x-api-key": PUBLIC_API_KEY,
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
      ...(init?.headers || {}),
    },
  });

  const data = await response.json().catch(() => null);
  const isAuthEndpoint = path.startsWith("/admin/auth/login") || path.startsWith("/admin/auth/refresh");

  if (response.status === 401 && !isAuthEndpoint && typeof window !== "undefined") {
    if (!_isRetry && getStoredAdminRefreshToken()) {
      const freshToken = await refreshAdminSessionSingleFlight();
      if (freshToken) {
        return request<T>(path, init, true);
      }
    }
    try {
      // Nhóm 62 (P0-A7): Race-safe logout — chỉ xóa phiên nếu token đang lưu vẫn đúng là token vừa bị 401
      const currentStored = getStoredAdminToken();
      if (!currentStored || currentStored === token) {
        window.localStorage.removeItem(ADMIN_SESSION_STORAGE_KEY);
        const now = Date.now();
        if (now - lastUnauthorizedDispatchMs > 1500) {
          lastUnauthorizedDispatchMs = now;
          window.dispatchEvent(new CustomEvent("safesolo:admin-unauthorized", { detail: data }));
        }
      }
    } catch { }
  }
  if (!response.ok) {
    throw new Error(data?.error || data?.message || `Request failed: ${response.status}`);
  }

  return data as T;
}

export type AdminLoginUserPayload = {
  id: string;
  name: string;
  email: string;
  role: "superadmin" | "dispatcher" | "moderator";
  roleTitle: string;
  badgeNumber: string;
  shiftStartTime: string;
  token?: string;
  refreshToken?: string;
};

export const loginAdminPortal = async (email: string, password: string) => {
  return request<{
    success: true;
    data: {
      token: string;
      refreshToken?: string;
      expiresInSeconds: number;
      user: AdminLoginUserPayload;
    };
  }>("/admin/auth/login", {
    method: "POST",
    body: JSON.stringify({ email, password }),
  });
};

export const fetchAdminSession = async () => {
  return request<{
    success: true;
    data: {
      user: AdminLoginUserPayload;
    };
  }>("/admin/auth/me");
};

export type AdminOverviewResponse = {
  success: true;
  data: {
    stats: {
      totalUsers: number;
      monitoredUsers: number;
      activeIncidents: number;
      kycPending: number;
      heroesVerified: number;
      activeHeroPanics?: number;
      overdueHeroCheckins?: number;
      alertsToday: number;
    };
    heroPanicAlerts?: Array<{
      incidentId: string;
      victimName: string;
      heroId: string;
      heroName: string;
      heroPhone: string;
      type: "HERO_PANIC" | "CHECKIN_OVERDUE";
      reason: string;
      address: string;
      location?: { lat: number; lng: number } | null;
    }>;
    incidents: Array<{
      id: string;
      userId?: string | null;
      type: "SOS" | "DURESS" | "MEDICAL";
      severity: number;
      status: string;
      name: string;
      age: number | null;
      blood: string;
      allergies: string;
      chronicConditions?: string;
      address: string;
      microAddress?: string | null;
      district: string;
      city: string;
      x: number;
      y: number;
      receivedAt: string;
      channel: "App" | "SMS" | "Zalo" | "Telegram";
      phoneNumber: string;
      emergencyContactName: string;
      emergencyContactPhone: string;
      location?: {
        lat: number;
        lng: number;
        updatedAt?: string;
      } | null;
      vitals?: {
        spo2: number;
        heartRate: number;
        device: string;
        battery?: number;
        status?: string;
        syncTime?: string;
        hrvRmssd?: number;
        strokeRisk?: string;
        isOffWrist?: boolean;
        svmG?: number;
        steps?: number;
        fallDetected?: boolean;
        gForceWaveform?: number[];
        ppgWaveform?: number[];
        fusion?: {
          phase?: string;
          peakSvmG?: number;
          stillnessRatio?: number;
          isOffWrist?: boolean;
          ppgAnomalyReason?: string;
          confidence?: number;
          falseAlarmsBlockedCount?: number;
          rejectedReason?: string;
        } | null;
      } | null;
      hitl?: HitlTriage;
      clinicalActions?: ClinicalAction[];
      sbarHandoff?: SbarHandoff | null;
      nearbyHeroes?: NearbyHero[];
      nearestHospital?: NearestHospital;
      shareToken?: string | null;
      guardianAckStatus?: string;
      guardianEscalationStep?: number;
      guardianResponsesCount?: number;
      victimFalseAlarmStrikes?: number;
      victimPrankWatchlisted?: boolean;
      rescueStatus?: string;
      severityLevel?: string;
      duressEscalated?: boolean;
      sceneSafety?: {
        isSafe?: boolean;
        isSafeToEnter?: boolean;
        hazardType?: string;
        hazardFlags?: string[];
        notes?: string;
        safetyNotes?: string;
        assessedAt?: string;
        assessedBy?: string;
      } | null;
      handshake?: {
        code?: string | null;
        verified?: boolean;
        verifiedAt?: string | null;
        breakGlassUnlocked?: boolean;
        breakGlassReason?: string | null;
        breakGlassUnlockedAt?: string | null;
      } | null;
      hospitalPreArrival?: {
        hospitalName?: string;
        targetHospitalName?: string;
        hospitalId?: string;
        etaMinutes?: number;
        alertStatus?: string;
        dispatchedAt?: string;
      } | null;
      maxResponders?: number;
      teamResponders?: Array<{
        id?: string;
        volunteerId: string;
        name: string;
        phone?: string;
        heroTier?: string;
        heroVehicleType?: string;
        heroEquipment?: string[];
        trustScore?: number;
        responderRole: string;
        status: string;
        distanceMeters?: number | null;
        etaMinutes?: number | null;
        heroPanicActive?: boolean;
        heroPanicReason?: string;
        safetyAlertOverdue?: boolean;
      }>;
      assignedHero?: {
        volunteerId: string;
        name: string;
        phone?: string;
        heroTier?: string;
        trustScore?: number;
        responderRole: string;
        status: string;
        distanceMeters?: number | null;
        etaMinutes?: number | null;
      } | null;
    }>;
  };
};

export type ClinicalAction = {
  code: string;
  title: string;
  description: string;
  performedAt: string;
  performer: string;
  vitalImpact: string;
};

export type SbarHandoff = {
  situation: string;
  background: string;
  assessment: string;
  recommendation: string;
  ambulancePlate: string;
  paramedicName: string;
  qrVerificationHash: string;
  handedOverAt: string;
};

export type HitlTriage = {
  priority: "P1_CRITICAL" | "P2_URGENT" | "P3_MONITORING";
  priorityScore: number;
  confidence: string;
  aiSummary: string;
  recommendedAction: string;
  countdownSeconds: number;
  autoDispatchThreshold: number;
  state: "COUNTDOWN_ACTIVE" | "DISPATCHED" | "CANCELLED_FALSE_ALARM" | "PAUSED" | "AMBULANCE_DISPATCHED";
  supervisorAction?: {
    name: string;
    id: string;
    reason?: string;
    hash: string;
    tier: number;
  } | null;
  tier1Status: "COMPLETED" | "PENDING";
  tier2Status: "COMPLETED" | "PENDING_COUNTDOWN" | "CANCELLED" | "MANUAL_ONLY";
  tier3Status: "COMPLETED" | "STRICT_GATE_LOCKED";
};

export type NearbyHero = {
  name: string;
  distance: string;
  phone: string;
  trustScore: number;
  eta: string;
};

export type NearestHospital = {
  name: string;
  distance: string;
  phone: string;
  eta: string;
};

export type HitlActionPayload = {
  action:
  | "INSTANT_DISPATCH"
  | "CANCEL_FALSE_ALARM"
  | "PAUSE_COUNTDOWN"
  | "RESUME_COUNTDOWN"
  | "AUTO_DISPATCH_TIMEOUT"
  | "TIER3_AMBULANCE_DISPATCH"
  | "NEWS2_TRIAGE_APPLIED";
  reason?: string;
  supervisorName?: string;
  supervisorId?: string;
  tier?: number;
  isIntentionalPrank?: boolean;
  userId?: string;
};

export type AuditLog = {
  id: string;
  ts: string;
  actor: string;
  action: string;
  target: string;
  tone: "info" | "sos" | "warning" | "success";
  metadata?: Record<string, any>;
  hash: string;
  category: string;
};

export type KycApplicant = {
  id: string;
  userId: string;
  name: string;
  applied: string;
  status: "pending" | "approved" | "rejected" | "expired";
  isExpiringSoon?: boolean;
  match: number;
  region: string;
  phone: string;
  selfieImageUrl: string;
  frontImageUrl: string;
  backImageUrl: string;
  identityNumber: string;
  identityAddress: string;
  documentLabel: string;
  isKycVerified: boolean;
  liveness: string;
  trustScore: number;
  rescuesCount: number;
  thankYouCount: number;
  professionCategory?: "MEDICAL_NURSE" | "POLICE_SECURITY" | "FIRE_RESCUE" | "WILDERNESS_EXPLORER" | "RED_CROSS_FIRST_AID" | "UNQUALIFIED_CIVILIAN" | string;
  credentialName?: string;
  credentialNumber?: string | null;
  issuingAuthority?: string;
  workingUnit?: string;
  yearsOfExperience?: number;
  credentialImageUrl?: string | null;
  certificateImageUrl?: string | null;
  certificateNumber?: string | null;
  issuingOrganization?: string;
  certificateType?: string;
  specialtyTier?: "TIER_PARAMEDIC_MEDIC" | "TIER_POLICE_SECURITY" | "TIER_FIRE_RESCUE" | "TIER_WILDERNESS_EXPLORER" | "TIER_BLS_FIRST_AID" | "TIER_1_BLS" | "TIER_2_PHTLS" | "TIER_3_MEDIC" | "UNVERIFIED" | "NONE" | string;
  skillsList?: string[];
  expiryDate?: string | null;
  theoryExamScore?: number;
  theoryExamPassed?: boolean;
  tierGroup?: "TIER_S" | "TIER_A" | "TIER_B" | string;
  nationalIdLast4?: string;
  livenessChallenge?: {
    code?: string | null;
    poseInstruction?: string;
    submittedCode?: string | null;
  } | null;
  aiPreScreen?: {
    riskScore?: number;
    ocrExtractedName?: string;
    ocrExtractedCertNo?: string;
    nameMatch?: boolean;
    challengeCodeDetected?: boolean;
    tamperingSignals?: string[];
    recommendation?: "LIKELY_VALID" | "MANUAL_DOUBLE_CHECK" | "HIGH_FRAUD_RISK" | "NOT_ANALYZED" | string;
    summaryVi?: string;
    usedLlm?: boolean;
  } | null;
  examBreakdown?: {
    professionCategory?: string | null;
    coreDomainScore?: number;
    coreDomainTotal?: number;
    legalSafetyScore?: number;
    legalSafetyTotal?: number;
    antiFraudScore?: number;
    antiFraudTotal?: number;
    totalScore?: number;
    totalQuestions?: number;
    passThreshold?: number;
    criticalSafetyPassed?: boolean;
  } | null;
};

export type ChannelHealth = {
  name: string;
  vendor: string;
  quota: string;
  success: number;
  ok: boolean;
  fallbackOrder: number;
  sent: number;
};

export type RevenueSummary = {
  cards: {
    admobRevenue30d: number;
    unpaidCommissions: number;
    activePartners: number;
  };
  sparkline: number[];
  partners: Array<{
    name: string;
    dispatches: number;
    rate: string;
    balance: number;
    region: string;
  }>;
};

export type AdminUser = {
  id: string;
  fullName: string;
  email: string;
  phone: string;
  source: "mongo" | "sqlite" | "store";
  role: string;
  isActive?: boolean;
  sleepModeUntil?: string | null;
  personaType?: string;
  checkinEnabled?: boolean;
  checkinMode?: string;
  checkinScheduleTimes?: string[];
  checkinPausedUntil?: string | null;
  checkinPauseReason?: string;
  checkinStage?: string;
  currentStatus: string;
  timerIntervalMinutes: number;
  nextCheckinDeadline: string | null;
  lastCheckInAt: string | null;
  emergencyContacts: Array<{ name: string; phone: string; relation: string }>;
  quietHoursStart: string;
  quietHoursEnd: string;
  falseAlertGraceMinutes: number;
  trustScore?: number;
  rescuesCount?: number;
  isKycVerified?: boolean;
  falseAlarmStrikes?: number;
  prankWatchlistUntil?: string | null;
  isPrankWatchlisted?: boolean;
  heroCooldownUntil?: string | null;
  heroCooldownReason?: string;
  lastDebriefStressScore?: number | null;
  dailyStepGoal?: number;
  dailyStepsHistory?: Array<{
    dayKey: string;
    steps: number;
    distanceKm?: number;
    calories?: number;
    source?: string;
    updatedAt?: string | null;
  }>;
  createdAt: string;
  updatedAt: string;
};

export const fetchAdminOverview = async () => {
  return request<AdminOverviewResponse>("/admin/overview");
};

export const fetchAdminUsers = async () => {
  return request<{ success: true; data: AdminUser[] }>("/admin/users");
};

export const fetchAdminIncidents = async (status = "open") => {
  return request<{ success: true; data: AdminOverviewResponse["data"]["incidents"] }>(
    `/admin/incidents?status=${status}`,
  );
};

export const resolveIncident = async (incidentId: string, notes = "") => {
  return request<{ success: true; data: unknown }>(`/admin/incidents/${incidentId}/resolve`, {
    method: "PATCH",
    body: JSON.stringify({ notes }),
  });
};

export const submitHitlAction = async (incidentId: string, payload: HitlActionPayload) => {
  return request<{
    success: true;
    data: {
      incidentId: string;
      state: string;
      action: string;
      supervisorName: string;
      hash: string;
      timestamp: string;
      actionDescription: string;
    };
  }>(`/admin/incidents/${incidentId}/hitl-action`, {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export const runClinicalSop = async (
  incidentId: string,
  payload?: { heroName?: string; heroPhone?: string },
) => {
  return request<{
    success: true;
    incidentId: string;
    clinicalActions: ClinicalAction[];
    sbarHandoff: SbarHandoff;
    vitalsAfterRescue: {
      spo2: number;
      heartRate: number;
      status: string;
    };
    timestamp: string;
  }>(`/admin/incidents/${incidentId}/run-clinical-sop`, {
    method: "POST",
    body: JSON.stringify(payload || {}),
  });
};

export const fetchIncidentSmsLogs = async (incidentId: string) => {
  return request<{ success: true; data: unknown[] }>(`/admin/incidents/${incidentId}/sms-logs`);
};

export const fetchAuditLogs = async (params?: { q?: string; category?: string }) => {
  const query = new URLSearchParams();
  if (params?.q) query.set("q", params.q);
  if (params?.category) query.set("category", params.category);
  return request<{ success: true; data: AuditLog[] }>(
    `/admin/audit${query.toString() ? `?${query.toString()}` : ""}`,
  );
};

export const fetchKycQueue = async () => {
  return request<{ success: true; data: KycApplicant[] }>("/admin/kyc");
};

export const updateKycStatus = async (
  documentId: string,
  action: "APPROVE" | "REJECT",
  options?:
    | string
    | {
        tier?: string;
        reason?: string;
        enforceTierSChecklist?: boolean;
        autoIssueDocument?: boolean;
        adminVerificationChecklist?: {
          idAndSelfieMatched: boolean;
          credentialVerified: boolean;
          unitConfirmed: boolean;
          aiFlagsReviewed: boolean;
        };
      },
) => {
  const payload =
    typeof options === "string"
      ? { action, tier: options }
      : {
          action,
          tier: options?.tier,
          reason: options?.reason,
          enforceTierSChecklist: options?.enforceTierSChecklist,
          autoIssueDocument: options?.autoIssueDocument,
          adminVerificationChecklist: options?.adminVerificationChecklist,
        };
  return request<{ success: true; data: unknown }>(`/admin/kyc/${documentId}`, {
    method: "PATCH",
    body: JSON.stringify(payload),
  });
};

export const fetchChannelHealth = async () => {
  return request<{
    success: true;
    data: {
      channels: ChannelHealth[];
      policy: Array<{ step: number; name: string; tone: string }>;
      meta?: {
        botUsername?: string;
        gmailAccount?: string;
        activePolling?: boolean;
        smtpConnected?: boolean;
      };
    };
  }>("/admin/channels");
};

export type TestDispatchPayload = {
  victimName: string;
  phoneNumber: string;
  targetEmail: string;
  address: string;
  lat: number;
  lng: number;
  emergencyType: string;
  medicalNotes: string;
};

export type TestDispatchResult = {
  success: true;
  data: {
    success: boolean;
    testLogId: string;
    dispatchedAt: string;
    channels: Array<{
      channel: string;
      vendor: string;
      status: "DELIVERED" | "FAILED" | "QUEUED" | "NOT_CONFIGURED";
      latencyMs: number;
      detail: string;
    }>;
  };
};

export const testDispatchOmnichannel = async (payload: TestDispatchPayload) => {
  return request<TestDispatchResult>("/admin/channels/test-dispatch", {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export const fetchRevenueSummary = async () => {
  return request<{ success: true; data: RevenueSummary }>("/admin/revenue");
};

export const settlePartnerCommission = async (payload: {
  partnerName: string;
  amount: number;
  bankAccount: string;
  bankName: string;
  beneficiaryName: string;
  note: string;
}) => {
  return request<{
    success: true;
    data: {
      settlementId: string;
      partnerName: string;
      amount: number;
      bankAccount: string;
      bankName: string;
      beneficiaryName: string;
      settledAt: string;
      status: string;
      message: string;
    };
  }>("/admin/revenue/settle-partner", {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export const pingB2BWorker = async (payload: {
  workerName: string;
  enterpriseCode: string;
  post: string;
}) => {
  return request<{
    success: true;
    data: {
      workerName: string;
      enterpriseCode: string;
      telegramStatus: string;
      timestamp: string;
      message: string;
    };
  }>("/admin/b2b/ping-worker", {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export function resolveAssetUrl(value?: string | null) {
  if (!value) {
    return "";
  }
  if (
    value.startsWith("http://") ||
    value.startsWith("https://") ||
    value.startsWith("data:")
  ) {
    return value;
  }
  if (value.startsWith("/")) {
    return `${API_ORIGIN}${value}`;
  }
  return `${API_ORIGIN}/${value}`;
}

export const sendDeviceSignal = async (
  userId: string,
  signalType: string,
  payload: Record<string, unknown>,
) => {
  return request<{ message: string; action: string }>(`/users/${userId}/device-signals`, {
    method: "POST",
    body: JSON.stringify({ signalType, payload }),
  });
};

export type HeroRadarItem = {
  id: string;
  name: string;
  phone: string;
  role: string;
  status: "AVAILABLE" | "BUSY" | "OFF_DUTY";
  statusLabel: string;
  trustScore: number;
  rescuesCount: number;
  battery: number;
  location: {
    lat: number;
    lng: number;
    district?: string;
  };
  equipment: string[];
  skills: string[];
  lastSeenAt: string;
  isDispatched?: boolean;
  isArrived?: boolean;
};

export type SafeHavenItem = {
  id: string;
  name: string;
  type: "HOSPITAL" | "POLICE" | "CONVENIENCE";
  typeLabel: string;
  phone: string;
  address: string;
  location: {
    lat: number;
    lng: number;
  };
  available247: boolean;
  specialty: string;
};

export type ThankYouNoteItem = {
  id: string;
  victimName: string;
  heroName: string;
  heroId?: string;
  rating: number;
  message: string;
  date: string;
  tags: string[];
};

export type IncidentDossier = {
  dossierId: string;
  incidentId: string;
  generatedAt: string;
  legalVerificationHash: string;
  jurisdiction: string;
  incidentType: string;
  severity: number;
  victim: {
    name: string;
    phone: string;
    bloodType: string;
    allergies: string;
    approxLocation: string;
    exactGps?: { lat: number; lng: number };
    emergencyContact?: {
      name: string;
      phone: string;
    };
  };
  vitalsTelemetry: {
    device: string;
    heartRate: number;
    spo2: number;
    hrvRmssd: number;
    battery: number;
    strokeRisk: string;
    fallDetected: boolean;
  };
  timeline: Array<{
    time: string;
    event: string;
  }>;
  assignedHeroes: NearbyHero[];
  handoffRecord?: {
    ambulancePlate: string;
    paramedicName: string;
    handedOverAt: string;
    qrVerificationHash: string;
    notes: string;
    proofImageUrl?: string;
    cprCyclesCount?: number;
    patientStatusOnTransfer?: string;
  };
  evidenceChain?: {
    verified: boolean;
    totalRecords: number;
    validRecords: number;
    brokenAtSequence?: number | null;
    items: Array<{
      id: string;
      sequenceNumber: number;
      triggerSource: string;
      prevHash: string;
      evidenceHash: string;
      serverHmac?: string | null;
      hasPhoto: boolean;
      hasAudio: boolean;
      photoUrl?: string | null;
      audioUrl?: string | null;
      lat?: number | null;
      lng?: number | null;
      hashValid: boolean;
      createdAt: string;
    }>;
  };
  goodSamaritanCertificates?: Array<{
    certificateCode: string;
    heroId: string;
    heroName?: string;
    responderRole?: string;
    signatureHash?: string;
    issuedAt?: string;
  }>;
  heroShieldCheckins?: Array<{
    heroId: string;
    status: string;
    at: string;
  }>;
  supervisorSignature: {
    supervisorName: string;
    supervisorId: string;
    digitalSeal: string;
    auditStandard: string;
  };
};

export const fetchHeroRadar = async () => {
  return request<{ success: true; data: HeroRadarItem[] }>("/admin/heroes/radar");
};

export const fetchSafeHavens = async () => {
  return request<{ success: true; data: SafeHavenItem[] }>("/admin/safe-havens");
};

export const fetchThankYouNotes = async () => {
  return request<{ success: true; data: ThankYouNoteItem[] }>("/admin/thank-you-notes");
};

export const fetchIncidentDossier = async (incidentId: string) => {
  return request<{ success: true; data: IncidentDossier }>(`/admin/incidents/${incidentId}/dossier`);
};

export type HazardItem = {
  id: string;
  title: string;
  description: string;
  category: "DARK_ROAD" | "SUSPICIOUS_PERSON" | "ROAD_HAZARD" | "FLOODING" | "ACCIDENT" | "OTHER";
  lat: number;
  lng: number;
  address: string;
  status: "ACTIVE" | "RESOLVED" | "EXPIRED";
  authorName: string;
  confirmCount: number;
  resolvedCount: number;
  timemarkPhotoUrl?: string;
  timemarkMeta?: {
    timestamp: string;
    lat: number;
    lng: number;
    address: string;
    hash?: string;
    device?: string;
  } | null;
  severity?: "P1_CRITICAL" | "P2_URGENT" | "P3_SUPPORT";
  victimCount?: string;
  victimCondition?: string;
  reportedByPhone?: string;
  createdAt: string;
};

export type HazardsResponse = {
  success: true;
  data: {
    hazards: HazardItem[];
    stats: {
      total: number;
      active: number;
      resolved: number;
      darkRoads: number;
      floodings: number;
      accidents: number;
      suspicious: number;
    };
  };
};

export const fetchHazards = async () => {
  return request<HazardsResponse>("/admin/hazards");
};

export const verifyHazard = async (hazardId: string, action: "VERIFY" | "RESOLVE") => {
  return request<{ success: true; data: any }>(`/admin/hazards/${hazardId}/verify`, {
    method: "PATCH",
    body: JSON.stringify({ action }),
  });
};

export const createHazard = async (payload: Partial<HazardItem>) => {
  return request<{ success: true; data: any }>("/admin/hazards", {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export type MultiVictimVitalsItem = {
  incidentId: string;
  userId?: string | null;
  victimName: string;
  victimPhone: string;
  age: number | null;
  blood: string;
  priority: "P1_CRITICAL" | "P2_URGENT" | "P3_MONITORING";
  severity: number;
  status: string;
  address: string;
  location?: { lat: number; lng: number } | null;
  receivedAt: string;
  vitals: {
    heartRate: number;
    spo2: number;
    hrvRmssd: number;
    strokeRisk: string;
    fallDetected: boolean;
    isOffWrist?: boolean;
    isOnline?: boolean;
    svmG?: number;
    steps?: number;
    battery: number;
    device: string;
    watchPaired?: boolean;
    watchDeviceId?: string | null;
    status: string;
    syncTime: string;
  };
  iceProfile?: {
    bloodGroup: string;
    allergies: string;
    chronicDiseases: string;
    bhytNumber: string;
    cccdNumber: string;
    safeTagNfcId: string;
    primaryGuardian: {
      name: string;
      phone: string;
      relation: string;
    };
    secondaryGuardian?: {
      name: string;
      phone: string;
      relation: string;
    } | null;
  };
};

export const fetchMultiVictimVitals = async () => {
  return request<{ success: true; data: MultiVictimVitalsItem[] }>("/admin/vitals/active");
};

export const instantDispatchVictim = async (
  incidentId: string,
  payload: {
    ambulanceUnit: string;
    dispatchNotes: string;
    targetSop: string;
    broadcastChannels: string[];
  }
) => {
  return request<{
    success: true;
    data: {
      dispatchId: string;
      dispatchedAt: string;
      telegramStatus: string;
      watchNotification?: string;
      sbarSummary: string;
    };
  }>(`/admin/vitals/${incidentId}/instant-dispatch`, {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export const pingUserCheckin = async (userId: string, reason?: string) => {
  return request<{
    success: true;
    data: {
      userId: string;
      userName: string;
      telegramStatus: string;
      message: string;
      timestamp: string;
    };
  }>(`/admin/users/${userId}/ping-checkin`, {
    method: "POST",
    body: JSON.stringify({ reason }),
  });
};

export const escalateUserGuardian = async (userId: string, reason?: string) => {
  return request<{
    success: true;
    data: {
      userId: string;
      userName: string;
      guardiansNotified: number;
      telegramStatus: string;
      message: string;
      timestamp: string;
    };
  }>(`/admin/users/${userId}/escalate-guardian`, {
    method: "POST",
    body: JSON.stringify({ reason }),
  });
};

export const broadcastHazardTelegram = async (hazardId: string, message?: string) => {
  return request<{
    success: true;
    data: {
      hazardId: string;
      telegramStatus: string;
      broadcastTimestamp: string;
    };
  }>(`/admin/hazards/${hazardId}/broadcast-telegram`, {
    method: "POST",
    body: JSON.stringify({ message }),
  });
};

export type B2BEnterprise = {
  id: string;
  name: string;
  code: string;
  industry: string;
  activeWorkers: number;
  totalWorkers: number;
  checkInInterval: number;
  complianceRate: number;
  alertsToday: number;
  contactPerson: string;
  contactPhone: string;
  servicePlan: string;
  activeShifts: Array<{
    workerName: string;
    post: string;
    deadline: string;
    status: string;
    battery: number;
  }>;
};

export type B2BOverviewResponse = {
  success: true;
  data: {
    stats: {
      totalEnterprises: number;
      totalMonitoredWorkers: number;
      averageComplianceRate: number;
      activeShiftsCount: number;
      alertsTodayCount: number;
      systemHealth: string;
    };
    enterprises: B2BEnterprise[];
  };
};

export const fetchB2BOverview = async () => {
  return request<B2BOverviewResponse>("/admin/b2b/overview");
};

export type HeroFleetItem = {
  id: string;
  name: string;
  phone: string;
  heroTier?: string;
  credentialNumber?: string;
  certificateExpiry?: string | null;
  trustScore: number;
  rescuesCount: number;
  status: "ON_DUTY" | "AVAILABLE" | "ON_MISSION" | "RESTING" | "COOLING_DOWN" | "OFF_DUTY" | "SUSPENDED" | "QUARANTINED";
  isOnlineForRescue?: boolean;
  dutyRadiusKm?: number;
  isSuspended?: boolean;
  heroSuspendedUntil?: string | null;
  heroSuspensionReason?: string;
  isQuarantined?: boolean;
  heroQuarantinedUntil?: string | null;
  heroQuarantineReason?: string;
  openReportsCount?: number;
  heroStrikes?: number;
  activeIncidentId?: string | null;
  heroCooldownUntil?: string | null;
  heroCooldownReason?: string;
  lastDebriefStressScore?: number | null;
  vehicleType?: string;
  shiftHoursActive?: number;
  maxShiftHours?: number;
  acceptanceRatePct?: number;
  medianEtaMinutes?: number | null;
  safetyComplianceScore?: number;
  ratingCount?: number;
  location: { lat: number; lng: number; district?: string };
  zone: string;
  responseEta: string;
  battery: number;
  equippedGear: string[];
  availableBountyVND: number;
  ratingStars: number;
  professionCategory?: string;
  heroRank?: string;
  heroMeritPoints?: number;
  heroCompetencyAvg?: number;
  heroBadges?: Array<{ code: string; title: string; awardedAt?: string }>;
  probationMissionsRemaining?: number;
  cmeCredits?: number;
  fraudFlagsCount?: number;
  recentFraudFlags?: Array<{ type: string; details: string; detectedAt?: string }>;
};

export type HeroFleetResponse = {
  success: true;
  data: {
    fleet: HeroFleetItem[];
    coverageDeadZones?: Array<{
      zone: string;
      heroesWithin5Km: number;
    }>;
    stats: {
      totalHeroes: number;
      onDutyCount: number;
      onMissionCount: number;
      suspendedCount?: number;
      quarantinedCount?: number;
      coolingDownCount?: number;
      totalRescuesThisMonth: number;
      averageResponseTimeMinutes: number;
      bountyFundPoolVND: number;
      bountyDisbursedThisMonthVND: number;
    };
    safeHavensInventory: Array<{
      id?: string;
      name: string;
      rawAedStatus?: string;
      isReady?: boolean;
      aedStatus: string;
      oxygenStatus: string;
      firstAidKit: string;
    }>;
  };
};

export const fetchHeroFleet = async () => {
  return request<HeroFleetResponse>("/admin/heroes/fleet");
};

export const disburseHeroBounty = async (heroId: string, amount: number, reason: string) => {
  return request<{ success: true; data: any }>(`/admin/heroes/${heroId}/bounty`, {
    method: "POST",
    body: JSON.stringify({ amount, reason }),
  });
};

export const sendHeroDirectMessage = async (
  heroId: string,
  message: string,
  urgency: "NORMAL" | "HIGH" = "NORMAL"
) => {
  return request<{ success: true; data: any }>(`/admin/heroes/${heroId}/message`, {
    method: "POST",
    body: JSON.stringify({ message, urgency }),
  });
};

// ==========================================
// P1: Incident Timeline Playback (Flight Recorder)
// ==========================================
export type PlaybackPoint = {
  relSec: number;
  timeFormatted: string;
  lat: number;
  lng: number;
  speedKmH: number;
  heartRate: number;
  spo2: number;
  gForce: number;
  decibel: number;
  eventLabel: string | null;
};

export type PlaybackMilestone = {
  time: string;
  title: string;
  desc: string;
  category: string;
};

export type IncidentPlaybackData = {
  incidentId: string;
  incidentType: string;
  victimName: string;
  deviceModel: string;
  durationSeconds: number;
  startSec: number;
  endSec: number;
  baseLocation: { lat: number; lng: number; address: string };
  blackboxHash: string;
  timelinePoints: PlaybackPoint[];
  eventMilestones: PlaybackMilestone[];
  generatedAt: string;
};

export const fetchIncidentPlayback = async (incidentId: string) => {
  return request<{ success: true; data: IncidentPlaybackData }>(`/admin/incidents/${incidentId}/playback`);
};

// ==========================================
// P2: Dynamic Danger Geofences
// ==========================================
export type DangerGeofenceItem = {
  id: string;
  name: string;
  category: "FLOODING" | "DARK_ROAD" | "ROAD_HAZARD" | "CRIME_HOTSPOT" | "CONSTRUCTION";
  severity: "CRITICAL" | "WARNING" | "ADVISORY";
  center: {
    lat: number;
    lng: number;
  };
  radiusMeters: number;
  address: string;
  status: "ACTIVE" | "INACTIVE";
  createdAt: string;
  expiresAt: string;
  activePeopleCount: number;
  broadcastCount: number;
  description: string;
};

export type DangerGeofencesResponse = {
  success: true;
  data: {
    geofences: DangerGeofenceItem[];
    stats: {
      total: number;
      active: number;
      totalMonitoredUsers: number;
      totalBroadcastsDispatched: number;
    };
  };
};

export const fetchDangerGeofences = async () => {
  return request<DangerGeofencesResponse>("/admin/geofences");
};

export const createDangerGeofence = async (payload: Partial<DangerGeofenceItem> & { durationHours?: number }) => {
  return request<{ success: true; data: DangerGeofenceItem }>("/admin/geofences", {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export const toggleDangerGeofence = async (geofenceId: string) => {
  return request<{ success: true; data: DangerGeofenceItem }>(`/admin/geofences/${geofenceId}/toggle`, {
    method: "PATCH",
  });
};

export const deleteDangerGeofence = async (geofenceId: string) => {
  return request<{ success: true; data: { success: true; removedId: string } }>(`/admin/geofences/${geofenceId}`, {
    method: "DELETE",
  });
};

export const broadcastGeofenceAlert = async (geofenceId: string, message?: string) => {
  return request<{
    success: true;
    geofenceId: string;
    geofenceName: string;
    recipientsCount: number;
    broadcastTimestamp: string;
    message: string;
  }>(`/admin/geofences/${geofenceId}/broadcast`, {
    method: "POST",
    body: JSON.stringify({ message }),
  });
};

// ==========================================
// P3: AI Incident Briefing & SOP Engine
// ==========================================
export type SopStepItem = {
  code: string;
  mode?: "AUTO_GUARDED" | "ONE_CLICK_EXECUTE" | "HARD_BLOCKED";
  label: string;
  status: "COMPLETED" | "PENDING";
  autoExecuted: boolean;
  hardBlockedSiren?: boolean;
  completedAt?: string | null;
  actor?: string | null;
  canExecute?: boolean;
  description: string;
  note?: string;
};

export type AiBriefingData = {
  incidentId: string;
  victimName: string;
  incidentType: string;
  incidentStatus?: string;
  covert?: boolean;
  playbook?: {
    code: string;
    labelVi: string;
    severityTag: string;
    goldenMinutesTarget: number;
    forbidRemoteSiren: boolean;
    forbidVictimContact: boolean;
    enforceBuddyPair: boolean;
    priorityAdviceVi: string;
  };
  credibilityScore: number;
  credibilityVerdict: string;
  riskLevel: string;
  ambushAssessment?: {
    score: number;
    enforceBuddyPair: boolean;
    xaiTopDrivers: Array<{ feature?: string; labelVi?: string; contribution?: number }>;
  };
  ml4TopCandidates?: Array<{
    id: string;
    fullName: string;
    predictedEtaMin: number;
    acceptProbability: number;
    mlDispatchScore: number;
    dispatchReasonVi?: string;
  }>;
  clinicalContraindications?: string[];
  commsStatus?: {
    totalDispatched: number;
    guardianAcked: boolean;
    guardianAckStatus: string;
    recentLogs: Array<{
      id: string;
      channel: string;
      status: string;
      templateType: string;
      recipientMasked: string;
      createdAt: string;
    }>;
  };
  nearestHospital?: { name: string; address: string; hotline115?: string } | null;
  multimodalAnalysis: {
    audio: {
      decibelPeak: number;
      detectedKeywords: string[];
      transcript: string;
      ambientStatus: string;
    };
    motion: {
      impactG: number;
      freeFallDurationMs: number;
      postImpactImmobilitySeconds: number;
      status: string;
    };
    biometrics: {
      baselineHr: number;
      peakHr: number;
      currentHr: number;
      spo2: number;
      rhythm: string;
    };
    medicalContext: {
      bloodType: string;
      allergies: string;
      chronicConditions: string;
      medications?: string;
      implantedDevices?: string;
      hasEpiPen?: boolean;
      emergencyContact: string;
    };
  };
  goldenHourPrognosis: {
    remainingMinutes: number;
    elapsedMinutes?: number;
    targetMinutes?: number;
    risk: string;
    advice: string;
  };
  sopSteps: SopStepItem[];
  generatedAt: string;
};

export const fetchAiIncidentBriefing = async (incidentId: string) => {
  return request<{ success: true; data: AiBriefingData }>(`/admin/incidents/${incidentId}/ai-briefing`);
};

export const executeSopAction = async (incidentId: string, actionCode: string, payload?: Record<string, unknown>) => {
  return request<{
    success: true;
    data: {
      incidentId: string;
      actionCode: string;
      summaryMessage: string;
      issuedDocument?: OfficialDocumentItem | null;
      updatedStep: SopStepItem;
      sopSteps: SopStepItem[];
      briefing?: AiBriefingData;
      executedAt: string;
    };
  }>(`/admin/incidents/${incidentId}/sop-action`, {
    method: "POST",
    body: JSON.stringify({ actionCode, ...(payload || {}) }),
  });
};

export const askIncidentAiCopilotApi = async (
  incidentId: string,
  payload: { question?: string; quickMode?: string },
) => {
  return request<{
    success: true;
    data: {
      mode: string;
      titleVi: string;
      answerVi: string;
      sourceEngine: string;
      answeredAt: string;
    };
  }>(`/admin/incidents/${incidentId}/ai-copilot/ask`, {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export type DisasterAlertItem = {
  id: string;
  title: string;
  description: string;
  category: "FLOODING" | "LANDSLIDE" | "CRITICAL_DANGER" | "STORM_SURGE" | "ROAD_HAZARD" | "DARK_ROAD";
  severity: "CRITICAL" | "WARNING" | "ADVISORY";
  lat: number;
  lng: number;
  radiusMeters: number;
  address: string;
  safetyAdvice: string;
  evacuationRouteTip: string;
  status: "ACTIVE" | "RESOLVED";
  issuedBy: string;
  broadcastCount: number;
  createdAt: string;
  resolvedAt?: string | null;
};

export const fetchDisasterAlerts = async () => {
  return request<{ success: true; data: DisasterAlertItem[] }>("/admin/disaster-alerts");
};

export const createDisasterAlert = async (payload: Partial<DisasterAlertItem>) => {
  return request<{ success: true; data: DisasterAlertItem }>("/admin/disaster-alerts", {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export const resolveDisasterAlert = async (id: string) => {
  return request<{ success: true; data: { alert: DisasterAlertItem } }>(`/admin/disaster-alerts/${id}/resolve`, {
    method: "PATCH",
  });
};

// ─── Analytics Dashboard ────────────────────────────────────────────────────

export type AnalyticsDashboardResponse = {
  success: true;
  data: {
    period: { days: number; generatedAt: string };
    kpis: {
      totalUsers: number;
      monitoredUsers: number;
      activeUsersToday: number;
      checkinsToday: number;
      activeIncidents: number;
      alertsToday: number;
    };
    checkinTrend: Array<{ date: string; total: number; onTime: number; late: number }>;
    checkinMethods: Array<{ method: string; count: number }>;
    incidentMetrics: {
      byType: Array<{ type: string; count: number; resolved: number }>;
      dailyTrend: Array<{ date: string; incidents: number }>;
      responseTime: {
        avgSeconds: number;
        minSeconds: number;
        maxSeconds: number;
        resolvedCount: number;
      };
    };
    escalationBreakdown: Array<{ level: string; count: number }>;
    falseAlarmRate: {
      totalIncidents: number;
      totalAlerts: number;
      resolvedCount: number;
      falseAlarmRatePercent: number;
    };
    vitalsSummary: {
      heartRate: { avg: number; min: number; max: number; readings: number } | null;
      spo2: { avg: number; min: number; max: number; readings: number } | null;
    };
  };
};

export const fetchAnalyticsDashboard = async (days = 30) => {
  return request<AnalyticsDashboardResponse>(`/admin/analytics?days=${days}`);
};

// ─── SafePoint & OpenAED Network ───────────────────────────────────────────

export type SafePointAssetItem = {
  _id: string;
  name: string;
  code: string;
  type: "AED" | "FIRST_AID_KIT" | "OXYGEN_TANK" | "TRAUMA_KIT" | "MULTI_PURPOSE_CABINET";
  status: "ACTIVE" | "MAINTENANCE" | "OFFLINE" | "IN_USE";
  rawStatus?: string;
  maintenanceReason?: string;
  usageCount?: number;
  location: {
    type: "Point";
    coordinates: [number, number]; // [lng, lat]
    address: string;
    buildingName?: string;
    floor?: string;
    accessNotes?: string;
  };
  operationalHours: {
    is24x7: boolean;
    openTime?: string;
    closeTime?: string;
  };
  hardwareState: {
    cabinetLocked: boolean;
    batteryLevelPercent: number;
    padExpiryDate?: string;
    lastInspectionDate?: string;
    cabinetDoorSensor: "CLOSED" | "OPEN";
  };
  unlockMechanism: {
    type: "TOTP_KEYPAD" | "REMOTE_RELAY" | "BLE_BEACON" | "PHYSICAL_KEY";
    totpPeriodSeconds: number;
  };
  managingOrganization?: string;
  emergencyContactPhone?: string;
};

export const fetchSafePointsNearby = async (params: {
  latitude: number;
  longitude: number;
  radiusMeters?: number;
  type?: string;
}) => {
  const query = new URLSearchParams({
    latitude: params.latitude.toString(),
    longitude: params.longitude.toString(),
    ...(params.radiusMeters ? { radiusMeters: params.radiusMeters.toString() } : {}),
    ...(params.type ? { type: params.type } : {}),
  });
  return request<{ success: true; count: number; data: SafePointAssetItem[] }>(`/safepoints/nearby?${query.toString()}`);
};

export const fetchOptimalAedWaypoint = async (params: {
  victimLat: number;
  victimLng: number;
  heroLat: number;
  heroLng: number;
}) => {
  const query = new URLSearchParams({
    victimLat: params.victimLat.toString(),
    victimLng: params.victimLng.toString(),
    heroLat: params.heroLat.toString(),
    heroLng: params.heroLng.toString(),
  });
  return request<{
    success: boolean;
    data: {
      aedStation: SafePointAssetItem;
      distanceHeroToAedMeters: number;
      distanceAedToVictimMeters: number;
      directDistanceMeters: number;
      estimatedDetourSeconds: number;
      recommendation: string;
    } | null;
  }>(`/safepoints/optimal-aed?${query.toString()}`);
};

export const requestSafePointUnlock = async (id: string, payload: {
  rescuerId: string;
  incidentId?: string;
  purpose?: string;
}) => {
  return request<{
    success: true;
    data: {
      safePointId: string;
      stationName: string;
      unlockOtp: string;
      validSeconds: number;
      expiresAt: string;
      instructions: string;
    };
  }>(`/safepoints/${id}/unlock-request`, {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export const confirmSafePointUnlock = async (id: string, payload: {
  unlockOtp: string;
  rescuerId: string;
}) => {
  return request<{ success: true; message: string; safePointId: string }>(`/safepoints/${id}/unlock-confirm`, {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

// ─── SafeBlood Urgent Relay ────────────────────────────────────────────────

export type BloodRelayItem = {
  _id: string;
  requestCode: string;
  patientId?: string;
  targetBloodGroup: "O_MINUS" | "O_PLUS" | "A_MINUS" | "A_PLUS" | "B_MINUS" | "B_PLUS" | "AB_MINUS" | "AB_PLUS";
  compatibleBloodGroups: string[];
  unitsRequired: number;
  urgencyLevel: "EXTREME_IMMEDIATE" | "URGENT_1_HOUR" | "HIGH_PRIORITY_4_HOURS";
  hospitalLocation: {
    hospitalName: string;
    address: string;
    roomOrDepartment?: string;
    contactPhone: string;
    coordinates: [number, number]; // [lng, lat]
  };
  clinicalJustification: string;
  requestedBloodType?: string;
  hospitalName?: string;
  status: "PENDING_DONORS" | "SEARCHING" | "DONORS_COMMITTED" | "IN_TRANSIT" | "DELIVERED_AND_FULFILLED" | "CANCELLED";
  matchedDonors: Array<{
    donorId: string;
    donorName?: string;
    bloodGroup: string;
    contactPhone?: string;
    committedUnits: number;
    status: "NOTIFIED" | "ACCEPTED" | "ARRIVED" | "DONATED" | "DECLINED";
    etaMinutes?: number;
    distanceKm?: number;
    fastTrackCode?: string;
  }>;
  createdAt: string;
};

export const fetchActiveBloodRelays = async (hospitalLat?: number, hospitalLng?: number) => {
  const query = new URLSearchParams({
    ...(hospitalLat !== undefined ? { hospitalLat: hospitalLat.toString() } : {}),
    ...(hospitalLng !== undefined ? { hospitalLng: hospitalLng.toString() } : {}),
  });
  const url = query.toString() ? `/blood-relay/active?${query.toString()}` : `/blood-relay/active`;
  return request<{ success: true; count: number; data: BloodRelayItem[] }>(url);
};

export const createBloodRelayRequest = async (payload: {
  targetBloodGroup: string;
  unitsRequired: number;
  urgencyLevel: string;
  hospitalLocation: {
    hospitalName: string;
    address: string;
    roomOrDepartment?: string;
    contactPhone: string;
    coordinates: [number, number];
  };
  clinicalJustification: string;
}) => {
  return request<{ success: true; message: string; data: BloodRelayItem }>(`/blood-relay/create`, {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export const acceptBloodRelayRequest = async (requestId: string, payload: {
  donorId: string;
  etaMinutes?: number;
}) => {
  return request<{ success: true; message: string; data: BloodRelayItem }>(`/blood-relay/${requestId}/accept`, {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export const fulfillBloodRelayRequest = async (requestId: string, payload: {
  donorId: string;
  hospitalStaffNote?: string;
}) => {
  return request<{ success: true; message: string; data: BloodRelayItem }>(`/blood-relay/${requestId}/fulfill`, {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export type MatchingDonor = {
  donorUserId: string;
  donorName: string;
  donorBloodType: string;
  contactPhone: string;
  distanceKm: number;
  etaMinutes: number;
  trustScore: number;
};

export const fetchMatchingBloodDonors = async (
  requestId: string,
  lat?: number,
  lng?: number,
  radius?: number
) => {
  const query = new URLSearchParams({
    ...(lat !== undefined ? { lat: lat.toString() } : {}),
    ...(lng !== undefined ? { lng: lng.toString() } : {}),
    ...(radius !== undefined ? { radius: radius.toString() } : {}),
  });
  const url = query.toString()
    ? `/blood-relay/${requestId}/donors?${query.toString()}`
    : `/blood-relay/${requestId}/donors`;
  return request<{ success: true; count: number; data: MatchingDonor[] }>(url);
};

// ─── HeroShield Welfare & Restock ──────────────────────────────────────────

export type HeroPolicyItem = {
  _id: string;
  policyNumber: string;
  heroId: string;
  incidentId: string;
  coverageType: "GOOD_SAMARITAN_STATUTORY" | "COMPREHENSIVE_FIRST_RESPONDER" | "VOLUNTEER_ACCIDENT_TIER1";
  legalShieldActive: boolean;
  statutoryLegalBasis: string;
  insuranceUnderwriter: string;
  status: "ACTIVE" | "EXPIRED" | "CLAIM_FILED" | "SETTLED";
  coverageLimits: {
    maxLegalDefenseFundVND: number;
    maxMedicalExpenseVND: number;
    maxThirdPartyLiabilityVND: number;
  };
  effectiveFrom: string;
  expiresAt: string;
};

export type RestockVoucherItem = {
  voucherCode: string;
  heroId: string;
  incidentId: string;
  sbarHandoffId?: string;
  status: "ISSUED" | "REDEEMED" | "EXPIRED";
  itemsApproved: Array<{
    itemName: string;
    quantity: number;
    unitPriceEstimateVND: number;
  }>;
  totalEstimatedValueVND: number;
  partnerPharmacyNetwork: string;
  issuedAt: string;
  expiresAt: string;
};

export type HeroCandidateOption = {
  id: string;
  name: string;
  phone: string;
  tier: string;
  trustScore: number;
  rescuesCount: number;
  walletBalance: number;
};

export type HeroShieldClaimItem = {
  _id: string;
  policyId: string;
  policyNumber: string;
  incidentId: string;
  heroId: string;
  heroName: string;
  heroPhone: string;
  heroTier: string;
  claimType: string;
  claimTypeLabel: string;
  legalBasis: string;
  estimatedLossVND: number;
  payoutAmountVND: number;
  claimStatus: "FILED" | "UNDER_REVIEW" | "APPROVED" | "PAID_OUT" | "REJECTED";
  hospitalReportUrl?: string;
  doctorDiagnosis?: string;
  filedAt: string;
  settledAt?: string | null;
};

export const fetchHeroShieldCandidates = async () => {
  return request<{ success: true; count: number; data: HeroCandidateOption[] }>(`/heroshield/heroes-list`);
};

export const fetchHeroPolicies = async (heroId: string) => {
  return request<{ success: true; count: number; data: HeroPolicyItem[] }>(`/heroshield/policies/${heroId || "ALL"}`);
};

export const fetchHeroRestockVouchers = async (heroId: string) => {
  return request<{ success: true; count: number; data: RestockVoucherItem[] }>(`/heroshield/vouchers/${heroId || "ALL"}`);
};

export const fetchHeroClaims = async (heroId?: string) => {
  return request<{ success: true; count: number; data: HeroShieldClaimItem[] }>(`/heroshield/claims/${heroId || "ALL"}`);
};

export const settleHeroClaim = async (policyId: string, payoutAmountVND: number) => {
  return request<{ success: true; message: string; data: any }>(`/heroshield/claims/${policyId}/settle`, {
    method: "POST",
    body: JSON.stringify({ payoutAmountVND }),
  });
};

export const redeemHeroRestockVoucher = async (voucherCode: string) => {
  return request<{ success: true; message: string; voucherCode: string; status: string }>(
    `/heroshield/vouchers/${voucherCode}/redeem`,
    {
      method: "POST",
    }
  );
};

export const issueRestockVoucherFromSbar = async (payload: {
  heroId: string;
  incidentId: string;
  sbarHandoffId?: string;
  consumedSuppliesNote?: string;
}) => {
  return request<{ success: true; message: string; data: RestockVoucherItem }>(`/heroshield/restock-voucher`, {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

// ─── SafeTag Offline ICE Lookup ───────────────────────────────────────────

export const lookupSafeTagPublicIce = async (tagUid: string) => {
  return request<{
    success: true;
    tagUid: string;
    securityTier: string;
    data: {
      fullName: string;
      bloodType: string;
      allergiesSummary: string;
      emergencyContacts: Array<{ name: string; phone: string; relation: string }>;
      dnrOrder: boolean;
      organDonor: boolean;
      chronicDiseasesMasked: string;
      tagStatus: string;
      complianceNote: string;
    };
  }>(`/safetags/public-ice/${tagUid}`);
};

// ─── Digital Blood Donor Certificate ──────────────────────────────────────

export type BloodDonorCertificate = {
  success: boolean;
  certificateNumber: string;
  issuedAt: string;
  donorName: string;
  bloodGroup: string;
  hospitalName: string;
  hospitalDepartment: string;
  unitsDonated: number;
  purpose: string;
  legalBasis: string;
  digitalSeal: {
    issuer: string;
    verified: boolean;
    blockchainProofHash: string;
  };
};

export const fetchBloodDonorCertificate = async (requestId: string, donorId: string) => {
  return request<BloodDonorCertificate>('/blood-relay/' + requestId + '/certificate/' + donorId);
};

// ─── SBAR Protocol Public QR Verification ─────────────────────────────────

export type SbarHandoffVerification = {
  success: boolean;
  data: {
    status: string;
    standard: string;
    incidentId: string;
    verificationHash: string;
    victim: {
      name: string;
      bloodType?: string;
      allergies?: string;
    };
    volunteer: {
      name: string;
      phone: string;
    } | null;
    clinicalVitals: {
      avpu: string;
      tourniquetTimeApplied: string | null;
      cprCycles: number;
      aedShockDelivered: boolean;
    };
    sbarDossier: {
      situation: string;
      background: string;
      assessment: string;
      recommendation: string;
      ambulancePlate: string;
      paramedicName: string;
      handedOverAt: string;
      notes?: string;
      proofImageUrl?: string;
    };
    legalProtection: {
      decree: string;
      immunityClause: string;
    };
  };
};

export const verifySbarHandoffPublic = async (hash: string) => {
  return request<SbarHandoffVerification>('/radar/sbar-verify/' + hash);
};

export const resolveSafePointTamper = async (id: string, notes?: string) => {
  return request<{ success: true; message: string }>(`/safepoints/${id}/tamper-resolve`, {
    method: "POST",
    body: JSON.stringify({ resolutionNotes: notes }),
  });
};

export const fetchAedFleetHealth = async () => {
  return request<{
    success: true;
    data: {
      totalStations: number;
      readyStations: number;
      inUseStations: number;
      maintenanceStations: number;
      tamperAlertStations: number;
      lowBatteryStations: number;
      operationalReadinessPercent: number;
    };
  }>("/safepoints/fleet-health");
};

export const declareMciIncident = async (incidentId: string, payload: { dispatcherName: string; estimatedCasualties: number; incidentNotes?: string }) => {
  return request<{ success: true; isMCI: boolean; casualtyCounts: { red: number; yellow: number; green: number; black: number } }>(`/emergencies/${incidentId}/mci-declare`, {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export const connectDoctorTeleFirstAid = async (payload: { incidentId: string; doctorProfile: { doctorId: string; doctorName: string; hospitalName: string } }) => {
  return request<{ success: true; sessionId: string; videoStreamUrl: string; status: string }>("/radar/tele-consult/doctor-join", {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export const issueVerbalMedicalOrderApi = async (payload: { incidentId: string; orderData: { orderText: string; dosageOrAction: string; issuedBy: string } }) => {
  return request<{ success: true; orderIndex: number; orderText: string; status: string }>("/radar/tele-consult/issue-order", {
    method: "POST",
    body: JSON.stringify(payload),
  });
};


export const fetchOxygenStation = async (lat = 10.7769, lng = 106.7009) => {
  return request<{
    success: true;
    data: {
      station: unknown;
      distanceMeters: number;
      oxygenPressureBar: number;
      capacityLiters: number;
      isReady: boolean;
      protocolGuidance: string;
    };
  }>("/safepoints/oxygen/locate", {
    method: "POST",
    body: JSON.stringify({ lat, lng }),
  });
};

export const fetchEpiPenStation = async (lat = 10.7769, lng = 106.7009) => {
  return request<{
    success: true;
    data: {
      station: unknown;
      distanceMeters: number;
      doseMg: number;
      isAvailable: boolean;
      recommendation: string;
    };
  }>("/safepoints/epipen/locate", {
    method: "POST",
    body: JSON.stringify({ lat, lng }),
  });
};

export const fetchTraumaHospitals = async () => {
  return request<{ success: true; count: number; data: unknown[] }>("/hospitals");
};

export const recommendTraumaHospital = async (incidentId: string, condition = "POLYTRAUMA") => {
  return request<{
    success: true;
    data: {
      conditionCategory: string;
      recommendedHospital: {
        hospitalCode: string;
        hospitalName: string;
        distanceKm: number;
        etaMinutes: number;
        matchScore: number;
        emergencyDepartmentStatus: { availableIcuBeds: number; status: string };
      };
      triageDecisionRationale: string;
    };
  }>(`/hospitals/recommend/${incidentId}?condition=${condition}`);
};

export const notifyTraumaHospitalPreArrival = async (
  incidentId: string,
  payload: { hospitalCode: string; etaMinutes: number; chiefComplaint: string },
) => {
  return request<{ success: true; hospitalCode: string; hospitalName: string; etaMinutes: number }>(
    `/hospitals/pre-arrival/${incidentId}`,
    {
      method: "POST",
      body: JSON.stringify(payload),
    },
  );
};

export const recordDrowningCareApi = async (
  incidentId: string,
  payload: { submersionMinutes: number; waterType: string; fiveInitialRescueBreathsGiven: boolean },
) => {
  return request<{ success: true; waterType: string; fiveInitialRescueBreathsGiven: boolean; pathophysiologyGuidance: string }>(
    `/emergencies/${incidentId}/drowning-care`,
    {
      method: "POST",
      body: JSON.stringify(payload),
    },
  );
};

export const initiateSecondaryDrowningWatchdogApi = async (incidentId: string) => {
  return request<{ success: true; monitoringActive: boolean; message: string }>(
    `/emergencies/${incidentId}/secondary-drowning/initiate`,
    {
      method: "POST",
      body: JSON.stringify({}),
    },
  );
};

export const treatHeatstrokeApi = async (
  incidentId: string,
  payload: { initialCoreTempCelsius: number; currentCoreTempCelsius: number; isExertional: boolean },
) => {
  return request<{ success: true; classification: string; targetTempReached: boolean; clinicalOutcome: string }>(
    `/emergencies/${incidentId}/heatstroke-care`,
    {
      method: "POST",
      body: JSON.stringify(payload),
    },
  );
};

export const evaluateFastEdStrokeApi = async (
  incidentId: string,
  payload: { lastKnownWellMinutesAgo: number; facialPalsy: number; armWeakness: number; speechChanges: number; eyeDeviation: number; denialNeglect: number },
) => {
  return request<{ success: true; isLargeVesselOcclusionRisk: boolean; strokeCodeRedActive: boolean; fastEdScore: { totalScore: number } }>(
    `/emergencies/${incidentId}/stroke-fasted`,
    {
      method: "POST",
      body: JSON.stringify(payload),
    },
  );
};

export const locateHeatstrokeStation = async (lat = 10.7769, lng = 106.7009) => {
  return request<{
    success: true;
    data: {
      station: unknown;
      distanceMeters: number;
      icePacksAvailable: boolean;
      icePacksCount: number;
      oralElectrolytesPackets: number;
    };
  }>("/safepoints/heatstroke/locate", {
    method: "POST",
    body: JSON.stringify({ lat, lng }),
  });
};


// ==================== PHÂN HỆ 22: SAFETAG OTP & PARAMEDIC BYPASS ====================

export const requestSafeTagOtpApi = async (tagCode: string) => {
  return request<{
    success: true;
    tagCode: string;
    maskedPhone: string;
    expiresAt: string;
    message: string;
  }>(`/safetags/request-otp/${tagCode}`, {
    method: "POST",
  });
};

export const verifySafeTagOtpApi = async (tagCode: string, otp: string) => {
  return request<{
    success: true;
    tagCode: string;
    accessTier: string;
    victim: unknown;
    fullMedicalHistory: unknown;
    digitalSignature: string;
  }>(`/safetags/verify-otp/${tagCode}`, {
    method: "POST",
    body: JSON.stringify({ otp }),
  });
};

export const emergencyBypassSafeTagApi = async (
  tagCode: string,
  payload: {
    paramedicLicense: string;
    clinicalJustification: string;
    paramedicId?: string;
    emergencyIncidentId?: string;
  },
) => {
  return request<{
    success: true;
    tagCode: string;
    accessMode: string;
    paramedicLicense: string;
    victim: unknown;
    fullMedicalHistory: unknown;
    guardianNotified: boolean;
  }>(`/safetags/emergency-bypass/${tagCode}`, {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

// ==================== PHÂN HỆ 23: BẢN ĐỒ CỨU HỘ LỤT LỘI & NGẬP NƯỚC ====================

export const fetchFloodZonesApi = async () => {
  return request<{
    success: true;
    count: number;
    data: Array<{
      zoneCode: string;
      zoneName: string;
      currentWaterDepthCm: number;
      passabilityStatus: string;
      electrocutionRisk: boolean;
      activeWarnings: string[];
    }>;
  }>("/flood/zones");
};

export const updateFloodDepthApi = async (
  zoneCode: string,
  payload: {
    depthCm: number;
    tideState?: string;
    electrocutionRisk?: boolean;
    groundTransformerSubmerged?: boolean;
  },
) => {
  return request<{
    success: true;
    data: unknown;
  }>(`/flood/zones/${zoneCode}/depth`, {
    method: "PATCH",
    body: JSON.stringify(payload),
  });
};

export const calculateFloodSafeRouteApi = async (payload: {
  origin: { lat: number; lng: number };
  destination: { lat: number; lng: number };
  vehicleType?: string;
}) => {
  return request<{
    success: true;
    isDirectPassable: boolean;
    detourRecommended: boolean;
    detourPenaltyMinutes: number;
    maxEncounteredDepthCm: number;
    blockedZones: Array<{
      zoneCode: string;
      zoneName: string;
      waterDepthCm: number;
      reason: string;
    }>;
    safeCorridorGuidance: string;
  }>("/flood/route/safe-plan", {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export const triggerFloodSosApi = async (payload: {
  userId: string;
  lat: number;
  lng: number;
  indoorWaterDepthCm?: number;
  electrocutionHazard?: boolean;
}) => {
  return request<{
    success: true;
    incidentId: string;
    category: string;
    evnGridShutdownNoticeDispatched: boolean;
    safetyInstructionsForVictim: string[];
  }>("/flood/sos", {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

// ==================== PHÂN HỆ 24: CẤP CỨU THẢM HỌA & START TRIAGE ====================

export const declareMciApi = async (payload: {
  title: string;
  incidentType?: string;
  address?: string;
  initialVictimEstimate?: number;
  lat?: number;
  lng?: number;
}) => {
  return request<{
    success: true;
    data: MciIncident;
  }>("/mci/declare", {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export const performStartTriageApi = async (
  mciId: string,
  assessmentData: {
    victimTagId: string;
    canWalk?: boolean;
    spontaneousBreathing?: boolean;
    airwayRepositioned?: boolean;
    breathsAfterAirwayOpen?: boolean;
    respiratoryRate?: number;
    capillaryRefillSec?: number;
    radialPulsePresent?: boolean;
    canFollowSimpleCommands?: boolean;
  },
) => {
  return request<{
    success: true;
    data: {
      mciCode: string;
      victimTagId: string;
      triageCategory: "RED" | "YELLOW" | "GREEN" | "BLACK";
      priorityRank: number;
      triageRationale: string;
      colorHex: string;
      immediateFirstAidAction: string;
      casualtyTally: MciIncident["casualtyTally"];
    };
  }>(`/mci/${mciId}/triage`, {
    method: "POST",
    body: JSON.stringify({ assessmentData }),
  });
};

export const autoBalanceMciEvacuationApi = async (mciId: string) => {
  return request<{
    success: true;
    data: {
      mciCode: string;
      status: string;
      totalEvacuatedCount: number;
      evacuationAssignments: Array<{
        victimTagId: string;
        triageCategory: string;
        hospitalCode: string;
        hospitalName: string;
      }>;
    };
  }>(`/mci/${mciId}/balance-evacuation`, {
    method: "POST",
  });
};


// ==================== PHÂN HỆ 25: CẤP CỨU RẮN CẮN ĐỘC (SNAKEBITE TRIAGE) ====================

export const recordSnakebiteCareApi = async (
  incidentId: string,
  payload: {
    biteLocation?: string;
    snakeFamily?: "ELAPIDAE_NEUROTOXIC" | "VIPERIDAE_HEMOTOXIC" | "UNKNOWN";
    pressureImmobilizationApplied?: boolean;
    systemicSymptoms?: Record<string, boolean>;
  },
) => {
  return request<{
    success: true;
    snakeFamily: string;
    isNeurotoxic: boolean;
    isHemotoxic: boolean;
    pressureImmobilizationApplied: boolean;
    firstAidGuidance: string;
    antivenomType: string;
    recommendedDestination: string;
  }>(`/emergencies/${incidentId}/snakebite-care`, {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export const locateAntivenomHospitalApi = async (payload: {
  lat?: number;
  lng?: number;
  antivenomType?: string;
}) => {
  return request<{
    success: true;
    antivenomType: string;
    hospitalCode: string;
    hospitalName: string;
    vialsAvailable: number;
    distanceMeters: number;
    etaMinutes: number;
    clinicalGuidance: string;
  }>("/hospitals/antivenom/locate", {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

// ==================== PHÂN HỆ 26: SƠ CỨU BỎNG NHIỆT & CÔNG THỨC PARKLAND ====================

export const recordBurnCareApi = async (
  incidentId: string,
  payload: {
    burnEtiology?: string;
    tbsaPercentage: number;
    burnDegree?: string;
    waterIrrigation20MinApplied?: boolean;
    patientWeightKg?: number;
    inhalationInjurySuspected?: boolean;
  },
) => {
  return request<{
    success: true;
    burnEtiology: string;
    tbsaPercentage: number;
    burnDegree: string;
    isSevereBurn: boolean;
    waterIrrigation20MinApplied: boolean;
    inhalationInjurySuspected: boolean;
    parklandFormula: {
      patientWeightKg: number;
      totalFluid24hMl: number;
      first8hFluidRateMlPerHour: number;
    };
    clinicalActionDirectives: string[];
  }>(`/emergencies/${incidentId}/burn-care`, {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export const locateBurnCenterApi = async (payload: { lat?: number; lng?: number }) => {
  return request<{
    success: true;
    hospitalCode: string;
    hospitalName: string;
    availableBurnBeds: number;
    distanceMeters: number;
    etaMinutes: number;
    preHospitalAdvice: string;
  }>("/hospitals/burn-center/locate", {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

// ==================== PHÂN HỆ 27: HỘI CHỨNG VÙI LẤP & SẬP ĐỔ CÔNG TRÌNH ====================

export const manageCrushSyndromeApi = async (
  incidentId: string,
  payload: {
    trappedStructure?: string;
    trappedMuscleGroup?: string;
    compressionDurationMinutes?: number;
    ivHydrationPreExtricationStarted?: boolean;
    provisionalTourniquetAppliedBeforeLifting?: boolean;
  },
) => {
  return request<{
    success: true;
    compressionDurationMinutes: number;
    crushSyndromeRisk: string;
    ivHydrationPreExtricationStarted: boolean;
    reperfusionCardiacArrestPrevented: boolean;
    usarRescueDirective: string;
  }>(`/emergencies/${incidentId}/crush-care`, {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

// ==================== PHÂN HỆ 28: CHẤN THƯƠNG NGỰC HỞ & TRÀN KHÍ MÀNG PHỔI ÁP LỰC ====================

export const recordChestTraumaApi = async (
  incidentId: string,
  payload: {
    hasSuckingChestWound?: boolean;
    ventedChestSealApplied?: boolean;
    chestSealBurped?: boolean;
    tensionPneumothoraxSuspected?: boolean;
    needleDecompressionPerformed?: boolean;
    needleInsertionSite?: string;
    needleGauge?: string;
    airHissDecompressionConfirmed?: boolean;
  },
) => {
  return request<{
    success: true;
    hemodynamicStabilized: boolean;
    needleDecompressionPerformed: boolean;
    airHissDecompressionConfirmed: boolean;
    clinicalDirectives: string[];
    guidanceMessage: string;
  }>(`/emergencies/${incidentId}/chest-trauma`, {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

// ==================== PHÂN HỆ 29: BẤT ĐỘNG CỘT SỐNG CỔ (SMR) & SỐC THẦN KINH ====================

export const recordSpinalTraumaApi = async (
  incidentId: string,
  payload: {
    mechanismHighRisk?: boolean;
    patientAge?: number;
    extremityParesthesia?: boolean;
    cervicalCollarApplied?: boolean;
    cervicalCollarSize?: string;
    manualInLineStabilizationMaintained?: boolean;
    logRollTechniqueUsed?: boolean;
    vacuumMattressSecured?: boolean;
    systolicBp?: number;
    heartRateBpm?: number;
    skinCondition?: string;
  },
) => {
  return request<{
    success: true;
    canadianCSpineRisk: string;
    cervicalCollarApplied: boolean;
    neurogenicShockSuspected: boolean;
    shockType: string;
    smrGuidance: string;
    shockDirectives: string;
  }>(`/emergencies/${incidentId}/spinal-trauma`, {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

// ==================== PHÂN HỆ 30: HẠ ĐƯỜNG HUYẾT NẶNG & HÔN MÊ TIỂU ĐƯỜNG ====================

export const recordDiabeticEmergencyApi = async (
  incidentId: string,
  payload: {
    bloodGlucoseMmolL?: number;
    bloodGlucoseMgDl?: number;
    isConscious?: boolean;
    swallowReflexIntact?: boolean;
    ruleOf15Applied?: boolean;
    glucagonOrIvDextroseAdministered?: boolean;
    medicationType?: string;
    postTreatmentGlucoseMmolL?: number;
  },
) => {
  return request<{
    success: true;
    bloodGlucoseMmolL: number;
    hypoglycemiaSeverity: string;
    oralIntakeContraindicated: boolean;
    patientConsciousnessRegained: boolean;
    firstAidDirectives: string;
  }>(`/emergencies/${incidentId}/diabetic-emergency`, {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

// ==================== PHÂN HỆ 31: HÓC DỊ VẬT ĐƯỜNG THỞ TRẺ EM (FBAO) ====================

export const recordPediatricChokingApi = async (
  incidentId: string,
  payload: {
    patientAgeMonths?: number;
    isUnconscious?: boolean;
    backBlowsAndChestThrustsApplied?: boolean;
    abdominalThrustsHeimlichApplied?: boolean;
    foreignBodyExpelled?: boolean;
    airwayClear?: boolean;
  },
) => {
  return request<{
    success: true;
    incidentId: string;
    patientAgeMonths: number;
    isInfantUnder1Year: boolean;
    abdominalThrustsContraindicatedInfant: boolean;
    blindFingerSweepProhibited: boolean;
    backBlowsAndChestThrustsApplied: boolean;
    abdominalThrustsHeimlichApplied: boolean;
    foreignBodyExpelled: boolean;
    airwayClear: boolean;
    clinicalProtocol: string;
    safetyWarnings: string[];
  }>(`/emergencies/${incidentId}/choking-fbao`, {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

// ==================== PHÂN HỆ 32: ĐỘNG KINH & CO GIẬT LIÊN TỤC (STATUS EPILEPTICUS) ====================

export const recordSeizureCareApi = async (
  incidentId: string,
  payload: {
    seizureDurationMinutes?: number;
    headProtectedWithPadding?: boolean;
    recoveryPositionPlacedPostIctal?: boolean;
    midazolamOrDiazepamAdministered?: boolean;
    convulsionCeased?: boolean;
  },
) => {
  return request<{
    success: true;
    incidentId: string;
    seizureDurationMinutes: number;
    isStatusEpilepticus: boolean;
    oralObjectInsertionContraindicated: boolean;
    physicalRestraintContraindicated: boolean;
    headProtectedWithPadding: boolean;
    recoveryPositionPlacedPostIctal: boolean;
    midazolamOrDiazepamAdministered: boolean;
    convulsionCeased: boolean;
    statusSeverity: string;
    rescueInstructions: string[];
  }>(`/emergencies/${incidentId}/seizure-care`, {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

// ==================== PHÂN HỆ 33: ĐIỆN GIẬT & AN TOÀN CAO THẾ (STEP POTENTIAL) ====================

export const recordElectricalCareApi = async (
  incidentId: string,
  payload: {
    voltageCategory?: string;
    scenePowerCutConfirmed?: boolean;
    safetyCordonMaintained10Meters?: boolean;
    stepPotentialHopExitUsed?: boolean;
    cardiacRhythmAssessed?: string;
    aedShockDelivered?: boolean;
    deepTissueBurnSuspected?: boolean;
  },
) => {
  return request<{
    success: true;
    incidentId: string;
    voltageCategory: string;
    scenePowerCutConfirmed: boolean;
    safetyCordonMaintained10Meters: boolean;
    stepPotentialHopExitUsed: boolean;
    cardiacRhythmAssessed: string;
    aedShockDelivered: boolean;
    deepTissueBurnSuspected: boolean;
    sceneSafetyDirectives: string;
    stepPotentialWarning: string;
    clinicalDirectives: string[];
  }>(`/emergencies/${incidentId}/electrical-care`, {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

// ==================== PHÂN HỆ 34: NGỘ ĐỘC KHÍ CO & KHÓI CHÁY CHUNG CƯ ====================

export const recordCoSmokeCareApi = async (
  incidentId: string,
  payload: {
    sourceCategory?: string;
    sootInNarisOrOralCavity?: boolean;
    highFlowOxygen100Applied?: boolean;
    oxygenFlowRateLpm?: number;
    estimatedHbCoPercent?: number;
    isPregnant?: boolean;
    isUnconscious?: boolean;
    cyanideAntidoteAdministered?: boolean;
    antidoteType?: string;
  },
) => {
  return request<{
    success: true;
    incidentId: string;
    sourceCategory: string;
    sootInNarisOrOralCavity: boolean;
    highFlowOxygen100Applied: boolean;
    hyperbaricOxygenIndicated: boolean;
    cyanideAntidoteAdministered: boolean;
    antidoteType: string;
    oxygenHalfLifeReduction: string;
    hbotAdvice: string;
    cyanideDirectives: string;
  }>(`/emergencies/${incidentId}/co-smoke-care`, {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

// ==================== PHÂN HỆ 35: CHẤN THƯƠNG MẮT & BỎNG HÓA CHẤT MẮT ====================

export const recordOcularTraumaCareApi = async (
  incidentId: string,
  payload: {
    injuryCategory?: string;
    immediateIrrigationPerformed?: boolean;
    irrigationDurationMinutes?: number;
    irrigationFluidVolumeMl?: number;
    measuredConjunctivalPh?: number;
    rigidEyeShieldApplied?: boolean;
  },
) => {
  return request<{
    success: true;
    incidentId: string;
    injuryCategory: string;
    immediateIrrigationPerformed: boolean;
    irrigationDurationMinutes: number;
    targetPhNeutralized: boolean;
    rigidEyeShieldApplied: boolean;
    globePressureProhibited: boolean;
    irrigationProtocol: string;
    penetratingTraumaWarnings: string[];
  }>(`/emergencies/${incidentId}/ocular-trauma`, {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

// ==================== PHÂN HỆ 36: SƠ CỨU ĐỨT LÌA CHI & BẢO QUẢN VI PHẪU ====================

export const recordAmputationCareApi = async (
  incidentId: string,
  payload: {
    amputationType?: string;
    anatomicalPart?: string;
    stumpHemostasisApplied?: boolean;
    hemostasisMethod?: string;
    amputatedPartRetrieved?: boolean;
    threeTierPreservationApplied?: boolean;
    ischemiaType?: string;
  },
) => {
  return request<{
    success: true;
    incidentId: string;
    amputationType: string;
    anatomicalPart: string;
    stumpHemostasisApplied: boolean;
    hemostasisMethod: string;
    amputatedPartRetrieved: boolean;
    threeTierPreservationApplied: boolean;
    directIceContactProhibited: boolean;
    goldenWindowHours: number;
    preservationProtocol: string;
    prohibitions: string[];
    surgicalTransportAdvice: string;
  }>(`/emergencies/${incidentId}/amputation-care`, {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export const locateEyeCenterApi = async (payload: { lat: number; lng: number }) => {
  return request<{
    success: true;
    hospitalCode: string;
    hospitalName: string;
    specialty: string;
    distanceMeters: number;
    etaMinutes: number;
    preHospitalDirectives: string;
  }>("/hospitals/eye-center/locate", {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export const locateMicrovascularCenterApi = async (payload: { lat: number; lng: number }) => {
  return request<{
    success: true;
    hospitalCode: string;
    hospitalName: string;
    specialty: string;
    distanceMeters: number;
    etaMinutes: number;
    replantationAdvice: string;
  }>("/hospitals/microvascular-center/locate", {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export const locateHyperbaricCenterApi = async (payload: { lat: number; lng: number }) => {
  return request<{
    success: true;
    hospitalCode: string;
    hospitalName: string;
    specialty: string;
    distanceMeters: number;
    etaMinutes: number;
    hbotGuidance: string;
  }>("/hospitals/hyperbaric-center/locate", {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

// ==================== PHÂN HỆ 37: CHẤN THƯƠNG BỤNG & VỠ PHÌNH ĐM CHỦ BỤNG ====================

export const recordAbdominalTraumaCareApi = async (
  incidentId: string,
  payload: {
    traumaType?: string;
    sterileMoistDressingApplied?: boolean;
    occlusiveMoistureBarrierApplied?: boolean;
    kneesFlexedPositionMaintained?: boolean;
    actualSystolicBp?: number;
    excessiveFluidAvoided?: boolean;
  },
) => {
  return request<{
    success: true;
    incidentId: string;
    traumaType: string;
    organReinsertionProhibited: boolean;
    sterileMoistDressingApplied: boolean;
    occlusiveMoistureBarrierApplied: boolean;
    kneesFlexedPositionMaintained: boolean;
    actualSystolicBp: number;
    permissiveHypotensionTargetSbp: number;
    excessiveFluidAvoided: boolean;
    eviscerationProtocol: string;
    aaaRuptureDirectives: string;
  }>(`/emergencies/${incidentId}/abdominal-trauma`, {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

// ==================== PHÂN HỆ 38: NGỘ ĐỘC THUỐC TRỪ SÂU PHOSPHO HỮU CƠ ====================

export const recordToxicologyCareApi = async (
  incidentId: string,
  payload: {
    toxinCategory?: string;
    dermalDecontaminationPerformed?: boolean;
    clothingSafelyDisposedInBags?: boolean;
    pinpointPupilsObserved?: boolean;
    bronchorrheaSecretionsSuctioned?: boolean;
    atropineAdministeredMg?: number;
    atropinizationAchieved?: boolean;
    pralidoximePamAdministeredGrams?: number;
  },
) => {
  return request<{
    success: true;
    incidentId: string;
    toxinCategory: string;
    dermalDecontaminationPerformed: boolean;
    clothingSafelyDisposedInBags: boolean;
    pinpointPupilsObserved: boolean;
    bronchorrheaSecretionsSuctioned: boolean;
    atropineAdministeredMg: number;
    atropinizationAchieved: boolean;
    pralidoximePamAdministeredGrams: number;
    toxicologyDirectives: string[];
  }>(`/emergencies/${incidentId}/toxicology-care`, {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

// ==================== PHÂN HỆ 39: VỠ KHUNG CHẬU & ĐAI KẸP CẦM MÁU ====================

export const recordPelvicTraumaCareApi = async (
  incidentId: string,
  payload: {
    fracturePattern?: string;
    pelvicBinderApplied?: boolean;
    pelvicBinderPlacementSite?: string;
    kneesAndFeetTiedTogether?: boolean;
    scoopStretcherUsed?: boolean;
  },
) => {
  return request<{
    success: true;
    incidentId: string;
    fracturePattern: string;
    repeatedPelvicRockingProhibited: boolean;
    pelvicBinderApplied: boolean;
    pelvicBinderPlacementSite: string;
    isCorrectPlacement: boolean;
    kneesAndFeetTiedTogether: boolean;
    retroperitonealBleedingRisk: string;
    scoopStretcherUsed: boolean;
    clinicalGuidance: string;
    criticalDirectives: string[];
  }>(`/emergencies/${incidentId}/pelvic-trauma`, {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export const locateToxicologyCenterApi = async (payload: { lat: number; lng: number }) => {
  return request<{
    success: true;
    hospitalCode: string;
    hospitalName: string;
    specialty: string;
    distanceMeters: number;
    etaMinutes: number;
    antidoteGuidance: string;
  }>("/hospitals/toxicology-center/locate", {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export const locateVascularCenterApi = async (payload: { lat: number; lng: number }) => {
  return request<{
    success: true;
    hospitalCode: string;
    hospitalName: string;
    specialty: string;
    distanceMeters: number;
    etaMinutes: number;
    surgicalGuidance: string;
  }>("/hospitals/vascular-center/locate", {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export const locatePelvicCenterApi = async (payload: { lat: number; lng: number }) => {
  return request<{
    success: true;
    hospitalCode: string;
    hospitalName: string;
    specialty: string;
    distanceMeters: number;
    etaMinutes: number;
    pelvicCareDirectives: string;
  }>("/hospitals/pelvic-center/locate", {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

// ==================== PHÂN HỆ 40: CHẤN THƯƠNG SỌ NÃO NẶNG & TỤT KẸT NÃO ====================

export const recordTbiCareApi = async (
  incidentId: string,
  payload: {
    gcsScore?: number;
    systolicBloodPressure?: number;
    heartRateBpm?: number;
    respiratoryPattern?: string;
    dilatedPupilDiameterMm?: number;
    headElevated30Degrees?: boolean;
    controlledHyperventilationApplied?: boolean;
    hypotensionHypoxiaPrevented?: boolean;
  },
) => {
  return request<{
    success: true;
    incidentId: string;
    gcsScore: number;
    cushingsTriadObserved: boolean;
    anisocoriaPupilDilation: boolean;
    cerebralHerniationImminent: boolean;
    headElevated30Degrees: boolean;
    controlledHyperventilationApplied: boolean;
    targetEtCo2MmHg: number;
    prophylacticHyperventilationAvoided: boolean;
    hypotensionHypoxiaPrevented: boolean;
    neurosurgeryTransferInitiated: boolean;
    clinicalDirectives: string[];
  }>(`/emergencies/${incidentId}/tbi-care`, {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export const locateNeurosurgeryCenterApi = async (payload: { lat: number; lng: number }) => {
  return request<{
    success: true;
    hospitalCode: string;
    hospitalName: string;
    specialty: string;
    distanceMeters: number;
    etaMinutes: number;
    surgicalGuidance: string;
  }>("/hospitals/neurosurgery-center/locate", {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

// ==================== PHÂN HỆ 41: SẢN PHỤ CHẤN THƯƠNG & NGỪNG TIM THAI PHỤ ====================

export const recordMaternalCareApi = async (
  incidentId: string,
  payload: {
    gestationalAgeWeeks?: number;
    manualLeftUterineDisplacementApplied?: boolean;
    cardiacArrestDurationMinutes?: number;
  },
) => {
  return request<{
    success: true;
    incidentId: string;
    gestationalAgeWeeks: number;
    uterineFundusAboveUmbilicus: boolean;
    manualLeftUterineDisplacementApplied: boolean;
    tiltWholeBodyProhibited: boolean;
    aortocavalCompressionRelieved: boolean;
    cardiacArrestDurationMinutes: number;
    perimortemCesareanIndicated: boolean;
    targetDeliveryWithin5Minutes: boolean;
    maternalFetalSpecialtyHospitalNotified: boolean;
    clinicalDirectives: string[];
  }>(`/emergencies/${incidentId}/maternal-care`, {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export const locateObstetricCenterApi = async (payload: { lat: number; lng: number }) => {
  return request<{
    success: true;
    hospitalCode: string;
    hospitalName: string;
    specialty: string;
    distanceMeters: number;
    etaMinutes: number;
    maternalGuidance: string;
  }>("/hospitals/obstetric-center/locate", {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

// ==================== PHÂN HỆ 42: TAI BIẾN LẶN BIỂN & BỆNH GIẢM ÁP KHÍ NÉN ====================

export const recordDecompressionCareApi = async (
  incidentId: string,
  payload: {
    exposureCategory?: string;
    symptomType?: string;
    highFlowOxygen100Applied?: boolean;
    oxygenFlowRateLpm?: number;
  },
) => {
  return request<{
    success: true;
    incidentId: string;
    exposureCategory: string;
    symptomType: string;
    highFlowOxygen100Applied: boolean;
    oxygenFlowRateLpm: number;
    inWaterRecompressionStrictlyProhibited: boolean;
    lowAltitudeEvacuationEnforced: boolean;
    maximumFlightAltitudeMeters: number;
    recompressionChamberIndicated: boolean;
    usNavyTable6ProtocolReady: boolean;
    clinicalDirectives: string[];
  }>(`/emergencies/${incidentId}/decompression-care`, {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export const locateRecompressionCenterApi = async (payload: { lat: number; lng: number }) => {
  return request<{
    success: true;
    hospitalCode: string;
    hospitalName: string;
    specialty: string;
    distanceMeters: number;
    etaMinutes: number;
    hyperbaricDirectives: string;
  }>("/hospitals/recompression-center/locate", {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

// ==================== PHÂN HỆ 43: SỐC MẤT MÁU NẶNG & DCR / TXA CRASH-2 / MTP 1:1:1 ====================

export const recordHemorrhagicShockCareApi = async (
  incidentId: string,
  payload: {
    shockClass?: string;
    estimatedBloodLossMl?: number;
    systolicBp?: number;
    heartRate?: number;
    injuryToTxaIntervalMinutes?: number;
    crystalloidLimitedUnder1000Ml?: boolean;
    mtpProtocol111Activated?: boolean;
  },
) => {
  return request<{
    success: true;
    incidentId: string;
    shockClass: string;
    estimatedBloodLossMl: number;
    systolicBp: number;
    heartRate: number;
    injuryToTxaIntervalMinutes: number;
    txaAdministeredWithin3Hours: boolean;
    txaContraindicatedAfter3Hours: boolean;
    txaDoseGrams: number;
    crystalloidLimitedUnder1000Ml: boolean;
    mtpProtocol111Activated: boolean;
    clinicalDirectives: string[];
  }>(`/emergencies/${incidentId}/hemorrhagic-shock`, {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export const locateTransfusionCenterApi = async (payload: { lat: number; lng: number }) => {
  return request<{
    success: true;
    hospitalCode: string;
    hospitalName: string;
    specialty: string;
    distanceMeters: number;
    etaMinutes: number;
    transfusionGuidance: string;
  }>("/hospitals/transfusion-center/locate", {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

// ==================== PHÂN HỆ 44: HẠ THÂN NHIỆT SÂU & LÀM ẤM CHỦ ĐỘNG ====================

export const recordSevereHypothermiaCareApi = async (
  incidentId: string,
  payload: {
    coreTemperatureCelsius?: number;
    gentleHandlingMaintained?: boolean;
    activeExternalCoreRewarmingApplied?: boolean;
    activeInternalRewarmingApplied?: boolean;
  },
) => {
  return request<{
    success: true;
    incidentId: string;
    coreTemperatureCelsius: number;
    hypothermiaStage: string;
    gentleHandlingMaintained: boolean;
    activeExternalCoreRewarmingApplied: boolean;
    extremityRewarmingProhibitedBeforeCore: boolean;
    rewarmingAfterdropPrevented: boolean;
    activeInternalRewarmingApplied: boolean;
    noOneDeadUntilWarmAndDeadRule: boolean;
    clinicalDirectives: string[];
  }>(`/emergencies/${incidentId}/hypothermia-rewarming`, {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export const locateHypothermiaCenterApi = async (payload: { lat: number; lng: number }) => {
  return request<{
    success: true;
    hospitalCode: string;
    hospitalName: string;
    specialty: string;
    distanceMeters: number;
    etaMinutes: number;
    ecmoGuidance: string;
  }>("/hospitals/hypothermia-center/locate", {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

// ==================== PHÂN HỆ 45: CƠN BÃO GIÁP TRẠNG & HÔN MÊ SUY GIÁP ====================

export const recordEndocrineCrisisCareApi = async (
  incidentId: string,
  payload: {
    crisisType?: string;
    burchWartofskyScore?: number;
    coreTemperatureCelsius?: number;
    heartRateBpm?: number;
    betaBlockerAdministered?: boolean;
  },
) => {
  return request<{
    success: true;
    incidentId: string;
    crisisType: string;
    burchWartofskyScore: number;
    coreTemperatureCelsius: number;
    heartRateBpm: number;
    aspirinStrictlyProhibited: boolean;
    safeCoolingMethod: string;
    betaBlockerAdministered: boolean;
    levothyroxineHydrocortisoneReady: boolean;
    clinicalDirectives: string[];
  }>(`/emergencies/${incidentId}/endocrine-crisis`, {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export const locateEndocrineCenterApi = async (payload: { lat: number; lng: number }) => {
  return request<{
    success: true;
    hospitalCode: string;
    hospitalName: string;
    specialty: string;
    distanceMeters: number;
    etaMinutes: number;
    endocrineGuidance: string;
  }>("/hospitals/endocrine-center/locate", {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

// ==================== PHÂN HỆ 46: NGỘ ĐỘC KHÍ ĐỘC CÔNG NGHIỆP H2S & CLO ====================

export const recordIndustrialGasCareApi = async (
  incidentId: string,
  payload: {
    gasType?: string;
    rescuerHasScba?: boolean;
    highFlowOxygen100Administered?: boolean;
    antidoteAdministered?: string;
    upwindEvacuationMaintained?: boolean;
  },
) => {
  return request<{
    success: true;
    incidentId: string;
    gasType: string;
    scbaEntryRequired: boolean;
    rescuerEntryBlockedWithoutScba: boolean;
    olfactoryFatigueWarningIssued: boolean;
    highFlowOxygen100Administered: boolean;
    antidoteAdministered: string;
    upwindEvacuationMaintained: boolean;
    clinicalDirectives: string[];
  }>(`/emergencies/${incidentId}/industrial-gas`, {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export const locateIndustrialToxicologyCenterApi = async (payload: { lat: number; lng: number }) => {
  return request<{
    success: true;
    hospitalCode: string;
    hospitalName: string;
    specialty: string;
    distanceMeters: number;
    etaMinutes: number;
    toxicologyGuidance: string;
  }>("/hospitals/industrial-toxicology-center/locate", {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

// ==================== PHÂN HỆ 47: SỐC TIM CẤP & PHÙ PHỔI CẤP HUYẾT ĐỘNG ====================

export const recordCardiogenicShockCareApi = async (
  incidentId: string,
  payload: {
    killipClass?: string;
    systolicBp?: number;
    cpapBiPapPositivePressureApplied?: boolean;
    cpapPressureCmH2O?: number;
    nitroglycerinAdministered?: boolean;
    pde5InhibitorOrRvInfarctionScreened?: boolean;
  },
) => {
  return request<{
    success: true;
    incidentId: string;
    killipClass: string;
    patientPositioning: string;
    cpapBiPapPositivePressureApplied: boolean;
    cpapPressureCmH2O: number;
    systolicBp: number;
    nitroglycerinAdministered: boolean;
    nitroglycerinContraindicated: boolean;
    pde5InhibitorOrRvInfarctionScreened: boolean;
    clinicalDirectives: string[];
  }>(`/emergencies/${incidentId}/cardiogenic-shock`, {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export const locateCardiogenicCenterApi = async (payload: { lat: number; lng: number }) => {
  return request<{
    success: true;
    hospitalCode: string;
    hospitalName: string;
    specialty: string;
    distanceMeters: number;
    etaMinutes: number;
    cardiologyGuidance: string;
  }>("/hospitals/cardiogenic-center/locate", {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

// ==================== PHÂN HỆ 48: SỐC NHIỄM KHUẨN & GÓI GIỜ VÀNG SEPSIS ====================

export const recordSepticShockCareApi = async (
  incidentId: string,
  payload: {
    respiratoryRatePerMin?: number;
    systolicBp?: number;
    gcsScore?: number;
    crystalloidBolusMlPerKg?: number;
    patientWeightKg?: number;
    lactateMmolL?: number;
    vasopressorNoradrenalineStarted?: boolean;
  },
) => {
  return request<{
    success: true;
    incidentId: string;
    qSofaScore: number;
    respiratoryRatePerMin: number;
    systolicBp: number;
    gcsScore: number;
    crystalloidBolusMlPerKg: number;
    totalCrystalloidInfusedMl: number;
    lactateMmolL: number;
    vasopressorNoradrenalineStarted: boolean;
    targetMeanArterialPressureMmHg: number;
    clinicalDirectives: string[];
  }>(`/emergencies/${incidentId}/septic-shock`, {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export const locateSepsisCenterApi = async (payload: { lat: number; lng: number }) => {
  return request<{
    success: true;
    hospitalCode: string;
    hospitalName: string;
    specialty: string;
    distanceMeters: number;
    etaMinutes: number;
    sepsisGuidance: string;
  }>("/hospitals/sepsis-center/locate", {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

// ==================== PHÂN HỆ 49: CHẤN THƯƠNG MẠCH MÁU GIÁP RANH & HỘI CHỨNG KHOANG ====================

export const recordJunctionalVascularCareApi = async (
  incidentId: string,
  payload: {
    injuryLocation?: string;
    hemostaticWoundPackingApplied?: boolean;
    junctionalTourniquetApplied?: boolean;
    directPressureDurationMinutes?: number;
    ischemiaTimeMinutes?: number;
    compartmentSyndromeSuspected?: boolean;
    passiveStretchPainPresent?: boolean;
    elevationProhibitedIfCompartment?: boolean;
  },
) => {
  return request<{
    success: true;
    incidentId: string;
    injuryLocation: string;
    hemostaticWoundPackingApplied: boolean;
    junctionalTourniquetApplied: boolean;
    directPressureDurationMinutes: number;
    ischemiaTimeMinutes: number;
    compartmentSyndromeSuspected: boolean;
    passiveStretchPainPresent: boolean;
    elevationProhibitedIfCompartment: boolean;
    clinicalDirectives: string[];
  }>(`/emergencies/${incidentId}/junctional-vascular`, {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export const locateVascularInterventionCenterApi = async (payload: { lat: number; lng: number }) => {
  return request<{
    success: true;
    hospitalCode: string;
    hospitalName: string;
    specialty: string;
    distanceMeters: number;
    etaMinutes: number;
    vascularGuidance: string;
  }>("/hospitals/vascular-intervention-center/locate", {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

// ==================== PHÂN HỆ 50: TĂNG THÂN NHIỆT ÁC TÍNH & HỘI CHỨNG SEROTONIN ====================

export const recordHyperthermiaSerotoninCareApi = async (
  incidentId: string,
  payload: {
    syndromeType?: string;
    hunterCriteriaClonusPresent?: boolean;
    leadPipeRigidityPresent?: boolean;
    coreTemperatureCelsius?: number;
    antidoteAdministered?: string;
    physicalRestraintsProhibited?: boolean;
    activeExternalCoolingApplied?: boolean;
  },
) => {
  return request<{
    success: true;
    incidentId: string;
    syndromeType: string;
    hunterCriteriaClonusPresent: boolean;
    leadPipeRigidityPresent: boolean;
    coreTemperatureCelsius: number;
    antidoteAdministered: string;
    physicalRestraintsProhibited: boolean;
    activeExternalCoolingApplied: boolean;
    clinicalDirectives: string[];
  }>(`/emergencies/${incidentId}/hyperthermia-serotonin`, {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export const locateDantroleneCenterApi = async (payload: { lat: number; lng: number }) => {
  return request<{
    success: true;
    hospitalCode: string;
    hospitalName: string;
    specialty: string;
    distanceMeters: number;
    etaMinutes: number;
    hyperthermiaGuidance: string;
  }>("/hospitals/dantrolene-center/locate", {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

// ==================== PHÂN HỆ 51: HỒI SINH TIM PHỔI NGOÀI CƠ THỂ TIỀN VIỆN (ECPR) ====================

export const recordEcprCareApi = async (
  incidentId: string,
  payload: {
    witnessedArrest?: boolean;
    bystanderCprStartedWithin5Min?: boolean;
    initialRhythmShockable?: boolean;
    refractoryShocksCount?: number;
    mechanicalCprDeviceActive?: boolean;
    estimatedTimeToCannulationMinutes?: number;
    ecprPreAlertAcknowledged?: boolean;
  },
) => {
  return request<{
    success: true;
    incidentId: string;
    witnessedArrest: boolean;
    bystanderCprStartedWithin5Min: boolean;
    initialRhythmShockable: boolean;
    refractoryShocksCount: number;
    mechanicalCprDeviceActive: boolean;
    estimatedTimeToCannulationMinutes: number;
    ecprPreAlertAcknowledged: boolean;
    clinicalDirectives: string[];
  }>(`/emergencies/${incidentId}/ecpr-arrest`, {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export const locateEcprCenterApi = async (payload: { lat: number; lng: number }) => {
  return request<{
    success: true;
    hospitalCode: string;
    hospitalName: string;
    specialty: string;
    distanceMeters: number;
    etaMinutes: number;
    ecprGuidance: string;
  }>("/hospitals/ecpr-center/locate", {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

// ==================== PHÂN HỆ 52: CHẤN THƯƠNG CỘT SỐNG NGỰC - THẮT LƯNG & LIỆT TỦY ====================

export const recordThoracolumbarCareApi = async (
  incidentId: string,
  payload: {
    asiaImpairmentScale?: string;
    logRoll4PersonTechniqueApplied?: boolean;
    vacuumMattressApplied?: boolean;
    rigidSpineBoardRemovedWithin30Min?: boolean;
    priapismOrSphincterLossDetected?: boolean;
    spinalShockWatchdogActive?: boolean;
  },
) => {
  return request<{
    success: true;
    incidentId: string;
    asiaImpairmentScale: string;
    logRoll4PersonTechniqueApplied: boolean;
    vacuumMattressApplied: boolean;
    rigidSpineBoardRemovedWithin30Min: boolean;
    priapismOrSphincterLossDetected: boolean;
    spinalShockWatchdogActive: boolean;
    clinicalDirectives: string[];
  }>(`/emergencies/${incidentId}/thoracolumbar-trauma`, {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export const locateSpineSurgeryCenterApi = async (payload: { lat: number; lng: number }) => {
  return request<{
    success: true;
    hospitalCode: string;
    hospitalName: string;
    specialty: string;
    distanceMeters: number;
    etaMinutes: number;
    spineGuidance: string;
  }>("/hospitals/spine-center/locate", {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

// ==================== PHÂN HỆ 53: PHÙ NÃO & PHÙ PHỔI ĐỘ CAO (HACE & HAPE) ====================

export const recordHighAltitudeCareApi = async (
  incidentId: string,
  payload: {
    altitudeMeters?: number;
    lakeLouiseScore?: number;
    immediateDescentStarted?: boolean;
    descentAltitudeMeters?: number;
    gamowHyperbaricBagApplied?: boolean;
    dexamethasoneAdministered?: boolean;
    nifedipineAdministered?: boolean;
    highFlowOxygenApplied?: boolean;
  },
) => {
  return request<{
    success: true;
    incidentId: string;
    altitudeMeters: number;
    lakeLouiseScore: number;
    immediateDescentStarted: boolean;
    descentAltitudeMeters: number;
    gamowHyperbaricBagApplied: boolean;
    dexamethasoneAdministered: boolean;
    nifedipineAdministered: boolean;
    highFlowOxygenApplied: boolean;
    clinicalDirectives: string[];
  }>(`/emergencies/${incidentId}/high-altitude`, {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export const locateAltitudeCenterApi = async (payload: { lat: number; lng: number }) => {
  return request<{
    success: true;
    hospitalCode: string;
    hospitalName: string;
    specialty: string;
    distanceMeters: number;
    etaMinutes: number;
    altitudeGuidance: string;
  }>("/hospitals/altitude-center/locate", {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

// ==================== PHÂN HỆ 54: SƠ CỨU BỎNG LẠNH & KHÍ HÓA LỎNG ====================

export const recordCryogenicFrostbiteCareApi = async (
  incidentId: string,
  payload: {
    frostbiteDegree?: string;
    rapidRewarmingWaterTempCelsius?: number;
    frictionRubbingStrictlyProhibited?: boolean;
    refreezingRiskPrevented?: boolean;
    thromboxaneInhibitorIbuprofenGiven?: boolean;
    aloeVeraSterileDressingApplied?: boolean;
  },
) => {
  return request<{
    success: true;
    incidentId: string;
    frostbiteDegree: string;
    rapidRewarmingWaterTempCelsius: number;
    frictionRubbingStrictlyProhibited: boolean;
    refreezingRiskPrevented: boolean;
    thromboxaneInhibitorIbuprofenGiven: boolean;
    aloeVeraSterileDressingApplied: boolean;
    clinicalDirectives: string[];
  }>(`/emergencies/${incidentId}/cryogenic-frostbite`, {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export const locateCryogenicCenterApi = async (payload: { lat: number; lng: number }) => {
  return request<{
    success: true;
    hospitalCode: string;
    hospitalName: string;
    specialty: string;
    distanceMeters: number;
    etaMinutes: number;
    cryogenicGuidance: string;
  }>("/hospitals/cryogenic-center/locate", {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

// ==================== PHÂN HỆ 55: VIÊM CÂN MẠC HOẠI TỬ & SỐC ĐỘC TỐ LRINEC ====================

export const recordNecrotizingFasciitisCareApi = async (
  incidentId: string,
  payload: {
    lrinecScore?: number;
    painOutOfProportion?: boolean;
    subcutaneousCrepitusPresent?: boolean;
    clindamycinToxinInhibitionGiven?: boolean;
    emergencySurgicalDebridementAlerted?: boolean;
  },
) => {
  return request<{
    success: true;
    incidentId: string;
    lrinecScore: number;
    painOutOfProportion: boolean;
    subcutaneousCrepitusPresent: boolean;
    clindamycinToxinInhibitionGiven: boolean;
    emergencySurgicalDebridementAlerted: boolean;
    clinicalDirectives: string[];
  }>(`/emergencies/${incidentId}/necrotizing-fasciitis`, {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export const locateNecrotizingCenterApi = async (payload: { lat: number; lng: number }) => {
  return request<{
    success: true;
    hospitalCode: string;
    hospitalName: string;
    specialty: string;
    distanceMeters: number;
    etaMinutes: number;
    necrotizingFasciitisGuidance: string;
  }>("/hospitals/necrotizing-center/locate", {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

// ==================== PHÂN HỆ 56: KHỐI MÁU TỤ HỐC MẮT & MỞ GÓC MẮT NGOÀI ====================

export const recordRetrobulbarHematomaCareApi = async (
  incidentId: string,
  payload: {
    rockHardProptosis?: boolean;
    relativeAfferentPupillaryDefect?: boolean;
    intraocularPressureMmHg?: number;
    ischemiaTimeMinutes?: number;
    lateralCanthotomyCantholysisPrepared?: boolean;
  },
) => {
  return request<{
    success: true;
    incidentId: string;
    rockHardProptosis: boolean;
    relativeAfferentPupillaryDefect: boolean;
    intraocularPressureMmHg: number;
    ischemiaTimeMinutes: number;
    lateralCanthotomyCantholysisPrepared: boolean;
    clinicalDirectives: string[];
  }>(`/emergencies/${incidentId}/retrobulbar-hematoma`, {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export const locateOrbitalCenterApi = async (payload: { lat: number; lng: number }) => {
  return request<{
    success: true;
    hospitalCode: string;
    hospitalName: string;
    specialty: string;
    distanceMeters: number;
    etaMinutes: number;
    orbitalGuidance: string;
  }>("/hospitals/orbital-center/locate", {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

// ==================== PHÂN HỆ 57: NGỘ ĐỘC THUỐC TÊ & NHŨ DỊCH LIPID 20% ====================

export const recordLastToxicityLipidCareApi = async (
  incidentId: string,
  payload: {
    localAnestheticAgent?: string;
    perioralNumbnessMetallicTaste?: boolean;
    seizuresOrRefractoryArrhythmia?: boolean;
    lipidEmulsion20PercentBolusGiven?: boolean;
    lipidInfusionRateMlKgMin?: number;
    vasopressinAndCalciumBlockersProhibited?: boolean;
  },
) => {
  return request<{
    success: true;
    incidentId: string;
    localAnestheticAgent: string;
    perioralNumbnessMetallicTaste: boolean;
    seizuresOrRefractoryArrhythmia: boolean;
    lipidEmulsion20PercentBolusGiven: boolean;
    lipidInfusionRateMlKgMin: number;
    vasopressinAndCalciumBlockersProhibited: boolean;
    clinicalDirectives: string[];
  }>(`/emergencies/${incidentId}/last-lipid-rescue`, {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export const locateLipidRescueCenterApi = async (payload: { lat: number; lng: number }) => {
  return request<{
    success: true;
    hospitalCode: string;
    hospitalName: string;
    specialty: string;
    distanceMeters: number;
    etaMinutes: number;
    lipidRescueGuidance: string;
  }>("/hospitals/lipid-rescue-center/locate", {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

// ==================== PHÂN HỆ 58: THUYÊN TẮC PHỔI DIỆN RỘNG & TẮC MẠCH ỐI ====================

export const recordMassivePulmonaryEmbolismCareApi = async (
  incidentId: string,
  payload: {
    wellsScore?: number;
    isAmnioticFluidEmbolism?: boolean;
    acuteRightHeartStrainSigns?: boolean;
    systemicThrombolysisIndicated?: boolean;
    cautiousFluidsUnder500Ml?: boolean;
  },
) => {
  return request<{
    success: true;
    incidentId: string;
    wellsScore: number;
    isAmnioticFluidEmbolism: boolean;
    acuteRightHeartStrainSigns: boolean;
    systemicThrombolysisIndicated: boolean;
    cautiousFluidsUnder500Ml: boolean;
    clinicalDirectives: string[];
  }>(`/emergencies/${incidentId}/massive-pulmonary-embolism`, {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export const locatePulmonaryEmbolismCenterApi = async (payload: { lat: number; lng: number }) => {
  return request<{
    success: true;
    hospitalCode: string;
    hospitalName: string;
    specialty: string;
    distanceMeters: number;
    etaMinutes: number;
    pulmonaryEmbolismGuidance: string;
  }>("/hospitals/pulmonary-embolism-center/locate", {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

// ==================== PHÂN HỆ 59: VỠ THỰC QUẢN BOERHAAVE & TRÀN KHÍ TRUNG THẤT ====================

export const recordEsophagealRuptureCareApi = async (
  incidentId: string,
  payload: {
    macklerTriadPresent?: boolean;
    hammanSignCrunchPresent?: boolean;
    strictNpoProhibitedOralIntake?: boolean;
    blindNasogastricTubeProhibited?: boolean;
    broadSpectrumAntibioticsGiven?: boolean;
  },
) => {
  return request<{
    success: true;
    incidentId: string;
    macklerTriadPresent: boolean;
    hammanSignCrunchPresent: boolean;
    strictNpoProhibitedOralIntake: boolean;
    blindNasogastricTubeProhibited: boolean;
    broadSpectrumAntibioticsGiven: boolean;
    clinicalDirectives: string[];
  }>(`/emergencies/${incidentId}/esophageal-rupture`, {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export const locateEsophagealCenterApi = async (payload: { lat: number; lng: number }) => {
  return request<{
    success: true;
    hospitalCode: string;
    hospitalName: string;
    specialty: string;
    distanceMeters: number;
    etaMinutes: number;
    esophagealSurgeryGuidance: string;
  }>("/hospitals/esophageal-center/locate", {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

// ==================== PHÂN HỆ 60: VỠ BÀNG QUANG & ĐỨT NIỆU ĐẠO PHỨC TẠP ====================

export const recordBladderUrethralTraumaCareApi = async (
  incidentId: string,
  payload: {
    bloodAtUrethralMeatus?: boolean;
    butterflyPerinealHematoma?: boolean;
    blindFoleyCatheterizationStrictlyProhibited?: boolean;
    retrogradeUrethrographyIndicated?: boolean;
    suprapubicCystostomyPrepared?: boolean;
  },
) => {
  return request<{
    success: true;
    incidentId: string;
    bloodAtUrethralMeatus: boolean;
    butterflyPerinealHematoma: boolean;
    blindFoleyCatheterizationStrictlyProhibited: boolean;
    retrogradeUrethrographyIndicated: boolean;
    suprapubicCystostomyPrepared: boolean;
    clinicalDirectives: string[];
  }>(`/emergencies/${incidentId}/bladder-urethral-trauma`, {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export const locateUrologyCenterApi = async (payload: { lat: number; lng: number }) => {
  return request<{
    success: true;
    hospitalCode: string;
    hospitalName: string;
    specialty: string;
    distanceMeters: number;
    etaMinutes: number;
    urologyTraumaGuidance: string;
  }>("/hospitals/urology-center/locate", {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export type BackendHealthInfo = {
  success: boolean;
  status: string;
  lanIps?: string[];
  networkUrls?: string[];
  environment?: string;
  uptimeSeconds?: number;
  timestamp?: string;
};

export const fetchHealthInfo = async () => {
  return request<BackendHealthInfo>("/health");
};

export type PublicTrackingData = {
  kind: "SOS_INCIDENT" | "LIVE_JOURNEY";
  id?: string;
  shareToken: string;
  status: string;
  isLocked?: boolean;
  victimName?: string;
  phoneMasked?: string | null;
  incidentType?: string;
  severityLevel?: string;
  destinationLabel?: string;
  location?: { lat: number; lng: number; approxAddress?: string } | null;
  currentLocation?: { lat: number; lng: number } | null;
  vitals?: { heartRate?: number | null; spO2?: number | null; battery?: number | null } | null;
  hero?: { name?: string; phone?: string | null; distanceMeters?: number | null; etaSeconds?: number | null; status?: string } | null;
  guardianAckStatus?: string;
  guardianEscalationStep?: number;
  guardianResponses?: Array<{
    guardianName: string;
    channel: string;
    ackStatus: string;
    note?: string;
    respondedAt?: string;
  }>;
  summary?: string;
  closedAt?: string;
  updatedAt?: string;
};

export const fetchPublicTracking = async (token: string): Promise<{ success: boolean; data: PublicTrackingData }> => {
  const res = await fetch(`${API_BASE_URL}/emergencies/track/${encodeURIComponent(token)}`, {
    headers: { "Content-Type": "application/json", "x-api-key": "default-public-api-key-123" },
  });
  const data = await res.json().catch(() => null);
  if (!res.ok) throw new Error(data?.error || data?.message || `HTTP ${res.status}`);
  return data as { success: boolean; data: PublicTrackingData };
};

export const submitPublicGuardianAck = async (
  token: string,
  payload: { guardianName: string; ackStatus: "ACK_SAFE" | "ACK_EN_ROUTE" | "ACK_NEED_115"; note?: string },
) => {
  const res = await fetch(`${API_BASE_URL}/emergencies/track/${encodeURIComponent(token)}/ack`, {
    method: "POST",
    headers: { "Content-Type": "application/json", "x-api-key": "default-public-api-key-123" },
    body: JSON.stringify({ ...payload, channel: "PUBLIC_TRACK" }),
  });
  const data = await res.json().catch(() => null);
  if (!res.ok) throw new Error(data?.error || data?.message || `HTTP ${res.status}`);
  return data;
};

export type MciVictimTag = {
  victimTagId: string;
  triageCategory: "RED" | "YELLOW" | "GREEN" | "BLACK";
  priorityRank: number;
  triageRationale?: string;
  assignedHospital?: {
    hospitalCode?: string;
    hospitalName?: string;
    etaMinutes?: number;
  };
  transportStatus?: string;
  taggedAt?: string;
};

export type MciIncident = {
  _id: string;
  mciCode: string;
  title: string;
  incidentType: "APARTMENT_FIRE" | "MULTI_VEHICLE_COLLISION" | "STRUCTURAL_COLLAPSE" | "CHEMICAL_LEAK" | "EXPLOSION" | "OTHER";
  mciLevel: string;
  status: string;
  declaredBy: string;
  location?: { coordinates?: number[]; address?: string };
  casualtyTally: {
    red: number;
    yellow: number;
    green: number;
    black: number;
    totalTagged: number;
    totalTransported: number;
  };
  victims: MciVictimTag[];
  createdAt?: string;
};

export const fetchMciIncidents = async () => {
  return request<{ success: true; data: MciIncident[] }>("/mci");
};

export type ShiftHandoverSnapshot = {
  openIncidentsCount: number;
  p1CriticalCount: number;
  unackGuardiansCount: number;
  inUseAedCount: number;
  maintenanceAedCount: number;
  pendingKycCount: number;
};

export type ShiftHandoverItem = {
  id: string;
  fromSupervisor: { id: string; name: string; badgeNumber: string; role: string };
  toSupervisorName: string;
  toSupervisorBadge: string;
  summary: ShiftHandoverSnapshot;
  notes: string;
  signedAtIso: string;
  prevHandoverHash: string;
  handoverHash: string;
  chainValid: boolean;
};

export const fetchShiftHandovers = async () => {
  return request<{
    success: true;
    data: { snapshot: ShiftHandoverSnapshot; chainVerified: boolean; items: ShiftHandoverItem[] };
  }>("/admin/shift-handovers");
};

export const createShiftHandover = async (payload: {
  toSupervisorName: string;
  toSupervisorBadge: string;
  notes: string;
}) => {
  return request<{ success: true; data: ShiftHandoverItem }>("/admin/shift-handovers", {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export const testSafePointIot = async (
  id: string,
  payload: { action: "PING_SENSOR" | "TEST_SIREN"; actorName?: string },
) => {
  return request<{
    success: true;
    data: {
      stationId: string;
      serialNumber: string;
      stationName: string;
      action: string;
      doorState: string;
      batteryPercent: number;
      latencyMs: number;
      sirenDb: number;
      lastPingAt: string;
      message: string;
    };
  }>(`/safepoints/${id}/test-iot`, {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export type DefenseScenarioKey =
  | "DURESS_BLACKBOX"
  | "GUARDIAN_ESCALATION_60S"
  | "WATCH_CLOUD_FALLBACK"
  | "MCI_MULTI_VICTIM";

export type DefenseStagePrepareResult = {
  preparedAt: string;
  seedShowcase: boolean;
  accounts: {
    victim: { id: string; fullName: string; phone: string };
    hero: { id: string; fullName: string; phone: string };
    guardian: { id: string; fullName: string; phone: string };
  };
  watchDeviceId: string;
  showcaseIncident: {
    id: string;
    shareToken: string;
    publicTrackPath: string;
    guardianAckStatus: string;
    guardianEscalationStep: number;
  } | null;
};

export const prepareDefenseStageApi = async (seedShowcase = true) => {
  return request<{ success: true; data: DefenseStagePrepareResult }>("/admin/defense-demo/prepare", {
    method: "POST",
    body: JSON.stringify({ seedShowcase }),
  });
};

export const triggerDefenseScenarioApi = async (scenario: DefenseScenarioKey) => {
  return request<{
    success: true;
    data: {
      scenario: DefenseScenarioKey;
      title: string;
      incidentId?: string | null;
      shareToken?: string | null;
      publicTrackPath?: string | null;
      evidenceHash?: string | null;
      guardianEscalationStep?: number;
      mciId?: string;
      mciCode?: string;
      casualtyTally?: { red?: number; yellow?: number; green?: number; black?: number } | null;
      vitals?: Record<string, unknown> | null;
    };
  }>("/admin/defense-demo/scenario", {
    method: "POST",
    body: JSON.stringify({ scenario }),
  });
};

// Nhóm 10: Break-Glass Solo Access Vault
export type BreakGlassVaultResult = {
  incidentId: string;
  victimId: string;
  openedAt: string;
  expiresAt: string;
  autoExpireMinutes: number;
  legalBasis: string;
  actor: { id: string; name: string; role: string };
  reason: string;
  homeAccess: {
    temporaryDoorCode?: string;
    spareKeyLocation?: string;
    buildingManagementPhone?: string;
    apartmentNotes?: string;
  };
  petCare: {
    hasPets?: boolean;
    petNames?: string;
    feedingInstructions?: string;
    vetContact?: string;
    petCaretakerPhone?: string;
  };
  utilitiesChecklist: {
    gasValveLocation?: string;
    breakerBoxLocation?: string;
    medicalInsuranceCardLocation?: string;
  };
  accessLogsCount: number;
};

export const openVaultBreakGlassApi = async (incidentId: string, reason: string) => {
  return request<{ success: true; data: BreakGlassVaultResult }>(
    `/vault/break-glass/${encodeURIComponent(incidentId)}`,
    {
      method: "POST",
      body: JSON.stringify({ reason }),
    },
  );
};

// Nhóm 11: Restock SafePoint AED & Post-Rescue Debrief
export const restockSafePointApi = async (
  stationId: string,
  payload: { batteryPercent?: number; note?: string } = {},
) => {
  return request<{
    success: true;
    message: string;
    data: { station: SafePointAssetItem; restockedAt: string; batteryPercent: number };
  }>(`/safepoints/${encodeURIComponent(stationId)}/restock`, {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

// Nhóm 12A: Reset Anti-Prank Strikes
export const resetUserStrikesApi = async (userId: string) => {
  return request<{
    success: true;
    data: { userId: string; fullName: string; previousStrikes: number; falseAlarmStrikes: number };
  }>(`/admin/users/${encodeURIComponent(userId)}/reset-strikes`, {
    method: "POST",
    body: JSON.stringify({}),
  });
};

// Nhóm 12B: Public Safe Ride / Night Journey Tracking (Zero-Login)
export type PublicJourneyTracking = {
  journeyId: string;
  shareToken: string;
  userName: string;
  destinationLabel: string;
  destinationLat: number | null;
  destinationLng: number | null;
  startedAt: string;
  expectedArrivalAt: string;
  durationMinutes: number;
  status: "IN_TRANSIT" | "ARRIVED_SAFE" | "OVERDUE_ALARM" | "CANCELLED";
  isLocked: boolean;
  privacyNotice: string | null;
  travelMode: string;
  safeRouteScore: number;
  deviationAlertTriggered: boolean;
  anomalyReason: string;
  rideInfo: {
    licensePlate: string;
    transportProvider: string;
    driverOrCompanionName: string;
    vehicleColor: string;
    note: string;
  };
  escalatedIncidentId: string | null;
  escalatedShareToken: string | null;
  remainingSeconds: number;
  currentLat: number | null;
  currentLng: number | null;
  batteryLevel: number | null;
  lastPingAt: string;
  waypoints: Array<{ lat: number; lng: number; timestamp: string }>;
};

export const fetchPublicJourneyTracking = async (shareToken: string) => {
  const res = await fetch(`${API_BASE_URL}/journeys/track/${encodeURIComponent(shareToken)}`, {
    headers: { "Content-Type": "application/json", "x-api-key": "default-public-api-key-123" },
  });
  const json = await res.json();
  if (!res.ok || !json.success) {
    throw new Error(json.error || json.message || "Không tìm thấy hành trình chia sẻ");
  }
  return json as { success: true; data: PublicJourneyTracking };
};

export const escalatePublicJourneyApi = async (
  shareToken: string,
  payload: { guardianName: string; reason: string },
) => {
  const res = await fetch(
    `${API_BASE_URL}/journeys/track/${encodeURIComponent(shareToken)}/guardian-escalate`,
    {
      method: "POST",
      headers: { "Content-Type": "application/json", "x-api-key": "default-public-api-key-123" },
      body: JSON.stringify(payload),
    },
  );
  const json = await res.json();
  if (!res.ok || !json.success) {
    throw new Error(json.error || json.message || "Không thể kích hoạt SOS hộ");
  }
  return json as {
    success: true;
    data: {
      alreadyEscalated: boolean;
      journeyId: string;
      incidentId: string;
      sosShareToken: string;
      publicTrackPath: string;
    };
  };
};

// Nhóm 15A: Public Zero-Login Guardian Invite Portal
export type PublicGuardianInvite = {
  inviteCode: string;
  inviterName: string;
  relationHint: string;
  customNote: string;
  status: "PENDING" | "ACCEPTED" | "EXPIRED" | "REVOKED";
  acceptedByName: string;
  acceptedAt: string | null;
  expiresAt: string;
  privacyGuarantee: string;
};

export const fetchPublicGuardianInvite = async (inviteCode: string) => {
  const res = await fetch(`${API_BASE_URL}/guardians/invite/${encodeURIComponent(inviteCode)}`, {
    headers: { "Content-Type": "application/json", "x-api-key": "default-public-api-key-123" },
  });
  const json = await res.json();
  if (!res.ok || !json.success) {
    throw new Error(json.error || json.message || "Không tìm thấy lời mời Người Bảo Hộ");
  }
  return json as { success: true; data: PublicGuardianInvite };
};

export const acceptPublicGuardianInviteApi = async (
  inviteCode: string,
  payload: { name: string; phone: string; relation: string },
) => {
  const res = await fetch(
    `${API_BASE_URL}/guardians/invite/${encodeURIComponent(inviteCode)}/accept`,
    {
      method: "POST",
      headers: { "Content-Type": "application/json", "x-api-key": "default-public-api-key-123" },
      body: JSON.stringify(payload),
    },
  );
  const json = await res.json();
  if (!res.ok || !json.success) {
    throw new Error(json.error || json.message || "Không thể xác nhận lời mời");
  }
  return json as {
    success: true;
    data: {
      inviteCode: string;
      status: "ACCEPTED";
      inviterName: string;
      guardianName: string;
      guardianPhone: string;
      relation: string;
      verificationStatus: "VERIFIED";
      verifiedAt: string;
      totalVerifiedGuardians: number;
    };
  };
};

// ============================================================================
// Nhóm 29: Real-Ops TOC Rescue Dispatch & Hero Governance APIs
// ============================================================================
export const dispatchHeroesToIncidentApi = async (
  incidentId: string,
  payload: { heroIds?: string[]; expandToRing2?: boolean } = {},
) => {
  return request<{
    success: true;
    data: {
      incidentId: string;
      dispatchedCount: number;
      candidates: Array<{ id: string; name?: string; distanceMeters?: number }>;
      status: string;
    };
  }>(`/admin/incidents/${encodeURIComponent(incidentId)}/dispatch-hero`, {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export const expandIncidentRingApi = async (incidentId: string) => {
  return request<{
    success: true;
    data: {
      incidentId: string;
      dispatchedCount: number;
      status: string;
    };
  }>(`/admin/incidents/${encodeURIComponent(incidentId)}/expand-ring`, {
    method: "POST",
    body: JSON.stringify({}),
  });
};

export const reassignHeroApi = async (
  incidentId: string,
  payload: { volunteerId?: string; reason?: string } = {},
) => {
  return request<{
    success: true;
    data: {
      incidentId: string;
      reassignedVolunteerId?: string | null;
      redispatchedCount: number;
      status: string;
    };
  }>(`/admin/incidents/${encodeURIComponent(incidentId)}/reassign-hero`, {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export const escalateIncident115Api = async (
  incidentId: string,
  payload: { reason?: string; supervisorCode?: string } = {},
) => {
  return request<{
    success: true;
    data: {
      incidentId: string;
      status: string;
      recommendedHospital?: { name?: string; distanceKm?: number; phone?: string } | null;
      preArrival?: any;
    };
  }>(`/admin/incidents/${encodeURIComponent(incidentId)}/escalate-115`, {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export type HeroGovernanceAction =
  | "SUSPEND_HERO"
  | "UNSUSPEND_HERO"
  | "FORCE_OFFLINE"
  | "CLEAR_COOLDOWN"
  | "CLEAR_QUARANTINE"
  | "UPDATE_TIER";

export const updateHeroGovernanceApi = async (
  heroId: string,
  payload: {
    action: HeroGovernanceAction;
    reason?: string;
    days?: number;
    heroTier?: string;
  },
) => {
  return request<{
    success: true;
    data: {
      heroId: string;
      action: string;
      isOnlineForRescue: boolean;
      heroSuspendedUntil: string | null;
      heroSuspensionReason: string;
      heroQuarantinedUntil?: string | null;
      heroQuarantineReason?: string;
      heroStrikes: number;
      heroCooldownUntil: string | null;
    };
  }>(`/admin/heroes/${encodeURIComponent(heroId)}/governance`, {
    method: "PATCH",
    body: JSON.stringify(payload),
  });
};

export type SafetyReportItem = {
  id: string;
  reportType: "VICTIM_REPORTED_HERO" | "HERO_REPORTED_FAKE_SOS";
  targetUserId: string;
  targetUserName: string;
  targetUserPhone?: string;
  heroQuarantinedUntil?: string | null;
  reporterId?: string;
  incidentId?: string;
  severity: string;
  reason: string;
  notes?: string;
  status: string;
  resolutionAction?: string;
  resolutionNotes?: string;
  createdAt: string;
};

export const fetchSafetyReports = async () => {
  return request<{
    success: true;
    data: { total: number; openCount: number; items: SafetyReportItem[] };
  }>("/admin/safety-reports");
};

export const resolveSafetyReportApi = async (
  reportId: string,
  payload: {
    action: "DISMISS" | "WARN" | "SUSPEND_7D" | "REVOKE_KYC" | "CLEAR_QUARANTINE";
    notes?: string;
  },
) => {
  return request<{ success: true; data: any }>(`/admin/safety-reports/${encodeURIComponent(reportId)}/resolve`, {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export type HeroShieldLiveSession = {
  id: string;
  incidentId: string;
  incidentType: string;
  incidentStatus: string;
  approxAddress: string;
  heroId: string;
  heroName: string;
  heroPhone: string;
  heroTier: string;
  responderRole: string;
  status: string;
  heroPanicActive: boolean;
  heroPanicAt?: string | null;
  heroPanicReason?: string;
  safetyAlertOverdue: boolean;
  safetyCheckinDueAt?: string | null;
  lastSafetyCheckinAt?: string | null;
  safetyCheckinCount: number;
};

export const fetchHeroShieldLiveSessions = async () => {
  return request<{
    success: true;
    data: {
      total: number;
      panicCount: number;
      overdueCount: number;
      sessions: HeroShieldLiveSession[];
    };
  }>("/admin/heroshield/live-sessions");
};

export type EscrowRewardItem = {
  id: string;
  heroId: string;
  heroName: string;
  heroPhone: string;
  professionCategory: string;
  heroRank: string;
  incidentId?: string | null;
  meritDelta: number;
  stipendVND: number;
  score360AtSettlement?: number | null;
  status: "ESCROW_PENDING_AUDIT" | "REJECTED_FRAUD" | "SETTLED" | string;
  collusionRiskScore: number;
  collusionFlags: string[];
  reason: string;
  escrowReleaseAt?: string | null;
  createdAt: string;
  auditedBy?: string | null;
  auditNote?: string;
};

export const fetchEscrowRewardQueue = async () => {
  return request<{ success: true; data: EscrowRewardItem[] }>("/admin/rewards/escrow-queue");
};

export const resolveEscrowRewardApi = async (
  ledgerId: string,
  payload: { action: "APPROVE_SETTLE" | "REJECT_FRAUD"; note?: string },
) => {
  return request<{ success: true; data: EscrowRewardItem }>(
    `/admin/rewards/escrow/${encodeURIComponent(ledgerId)}/resolve`,
    {
      method: "POST",
      body: JSON.stringify(payload),
    },
  );
};

export const issueHeroCivicCertificateApi = async (heroId: string) => {
  return request<{
    success: true;
    data: {
      certCode: string;
      heroName: string;
      hmacSignature: string;
      verifyUrlPath: string;
    };
  }>(`/admin/heroes/${encodeURIComponent(heroId)}/issue-certificate`, {
    method: "POST",
    body: JSON.stringify({}),
  });
};

export const submitTocClinicalAuditApi = async (
  incidentId: string,
  heroId: string,
  payload: { grade: "A" | "B" | "C" | "VIOLATION"; score?: number; notes?: string },
) => {
  return request<{ success: true; data: unknown }>(
    `/admin/evaluations/${encodeURIComponent(incidentId)}/${encodeURIComponent(heroId)}/toc-audit`,
    {
      method: "POST",
      body: JSON.stringify(payload),
    },
  );
};

// ===== Nhóm 37: Full-Stack Domain Machine Learning Suite (6 Models) =====
export type MlRegistryResponse = {
  success: true;
  loadedAt: string;
  runtimeStatus: {
    ml3RoutineDriftLoaded: boolean;
    ml4DispatchEtaLoaded: boolean;
    ml4DispatchRankerLoaded: boolean;
    ml5AmbushFraudLoaded: boolean;
    benchmarkReportLoaded: boolean;
  };
  benchmarkReport: {
    generatedAt: string;
    suiteVersion: string;
    totalModels: number;
    edgeTfliteModels: number;
    serverMlModels: number;
    methodology: {
      splitStrategy: string;
      leakagePrevention: string;
      uncertainty: string;
      explainability: string;
    };
    models: Record<string, Record<string, unknown>>;
  } | null;
};

export type MlEarlyWarningItem = {
  userId: string;
  fullName: string;
  phoneMasked?: string | null;
  accountStatus: string;
  riskProbability: number;
  riskPercent: number;
  riskLevel: "STABLE" | "WATCH" | "ATTENTION" | string;
  personaLabelVi: string;
  personaCode: string;
  friendlySummary: string;
  topSignals: Array<{
    feature: string;
    labelVi: string;
    value: number;
    contribution: number;
    direction: string;
  }>;
  evaluatedAt: string;
};

export type MlEarlyWarningResponse = {
  success: true;
  scannedUsers: number;
  attentionCount: number;
  watchCount: number;
  stableCount: number;
  watchlist: MlEarlyWarningItem[];
  generatedAt: string;
};

export const fetchMlRegistry = async () => {
  return request<MlRegistryResponse>("/ml/registry");
};

export const fetchMlEarlyWarning = async (limit = 20) => {
  return request<MlEarlyWarningResponse>(`/ml/early-warning?limit=${limit}`);
};

// ===== Nhóm 38: Data Ops & HITL Feature Store + Unified AI Decisions + Signed Official Documents =====
export type MlTelemetryItem = {
  id: string;
  modelId: string;
  modelVersion: string;
  sourceRuntime: string;
  entityType: string;
  entityId: string;
  userId?: string | null;
  subjectName?: string;
  rawFeatureSummary: Record<string, unknown>;
  dataQuality: {
    completenessPct: number;
    imputedFields: string[];
    guardsTriggered: string[];
    sanitizedOk: boolean;
  };
  predictedLabel: string;
  predictedScore: number;
  xaiTopDrivers: Array<{ feature?: string; labelVi?: string; contribution?: number }>;
  latencyMs: number;
  actualOutcome?: Record<string, unknown> | null;
  hitlStatus: "UNVERIFIED" | "CONFIRMED_TRUE" | "FALSE_POSITIVE" | "MISSED_NEGATIVE" | "ADMIN_OVERRIDE" | string;
  hitlGroundTruthLabel?: string | null;
  hitlNote?: string;
  labeledByAdminName?: string | null;
  labeledAt?: string | null;
  createdAt: string;
};

export type MlPipelineHealthResponse = {
  success: true;
  data: {
    windowDays: number;
    summary: {
      totalCollected: number;
      avgCompletenessPct: number;
      imputedRecordsCount: number;
      safetyGuardsTriggeredCount: number;
      verifiedHitlCount: number;
      unverifiedQueueCount: number;
      livePrecisionPct: number | null;
      liveEtaMaeMin: number | null;
    };
    byModel: Array<{
      modelId: string;
      totalRecords: number;
      verifiedCount: number;
      confirmedTrue: number;
      falsePositive: number;
      missedNegative: number;
      adminOverride: number;
      avgCompletenessPct: number;
      imputedCount: number;
      guardsTriggeredCount: number;
      avgLatencyMs: number;
      livePrecisionPct: number | null;
    }>;
    dailyTrend: Array<{
      date: string;
      total: number;
      verified: number;
      edge: number;
      server: number;
    }>;
    generatedAt: string;
  };
};

export type DecisionQueueItem = {
  queueId: string;
  caseType:
    | "SOS_DISPATCH"
    | "AMBUSH_FRAUD_REVIEW"
    | "KYC_APPROVAL"
    | "ESCROW_COLLUSION"
    | "WELFARE_INTERVENTION"
    | "SAFETY_REPORT"
    | string;
  refEntityType: string;
  refEntityId: string;
  subjectUserId?: string | null;
  subjectName: string;
  urgencyScore: number;
  severity: "CRITICAL" | "HIGH" | "MEDIUM" | "LOW" | string;
  createdAt: string;
  contextSummary: string;
  aiAssessment: {
    primaryModels: string[];
    recommendedAction: string;
    recommendedActionLabelVi: string;
    confidence: number;
    summaryVi: string;
    xaiTopDrivers: Array<{ feature?: string; labelVi?: string; contribution?: number }>;
    hardGuardrails: string[];
    topHeroCandidates?: Array<{
      id: string;
      fullName: string;
      predictedEtaMin: number;
      acceptProbability: number;
      mlDispatchScore: number;
      dispatchReasonVi: string;
      professionCategory?: string;
      offeredRole?: string;
    }>;
  };
  recommendedDocType: string;
};

export type OfficialDocumentItem = {
  id: string;
  docNumber: string;
  docType:
    | "BIEN_BAN_BAN_GIAO_115"
    | "QUYET_DINH_PHE_DUYET_KYC"
    | "GIAY_CHUNG_NHAN_NGHIA_HIEP"
    | "BIEN_BAN_XU_LY_GIAN_LAN_SOS"
    | "PHIEU_CANH_BAO_Y_TE_CONG_DONG"
    | "BAO_CAO_TONG_HOP_CA_TRUC_TOC"
    | string;
  title: string;
  legalBasis: string;
  status: "DRAFT" | "ISSUED_SIGNED" | "DISPATCHED_TO_APP" | "ARCHIVED" | "REVOKED" | string;
  refEntityType: string;
  refEntityId: string;
  decisionCaseId?: string | null;
  recipientUserId?: string | null;
  recipientName: string;
  recipientMaskedPhone?: string;
  structuredPayload: Record<string, unknown>;
  aiEvidenceSnapshot?: Record<string, unknown> | null;
  operatorNotes?: string;
  prevHash?: string;
  contentHash?: string | null;
  signatureHmac?: string | null;
  qrVerifyPath?: string;
  signedBy?: {
    adminId?: string | null;
    name?: string;
    role?: string;
    roleTitle?: string;
    badgeNumber?: string;
    signedAt?: string | null;
  };
  retentionYears: number;
  retentionUntil?: string | null;
  deliveryLog?: Array<{
    channel: string;
    status: string;
    deliveredAt: string;
    note?: string;
  }>;
  revokedInfo?: {
    revokedAt?: string | null;
    revokedByName?: string | null;
    reason?: string | null;
  };
  createdAt: string;
};

export const fetchMlPipelineHealth = async (days = 30) => {
  return request<MlPipelineHealthResponse>(`/admin/ml-ops/pipeline-health?days=${days}`);
};

export const fetchMlTelemetryRecords = async (params?: {
  modelId?: string;
  hitlStatus?: string;
  q?: string;
  limit?: number;
}) => {
  const qs = new URLSearchParams();
  if (params?.modelId && params.modelId !== "ALL") qs.set("modelId", params.modelId);
  if (params?.hitlStatus && params.hitlStatus !== "ALL") qs.set("hitlStatus", params.hitlStatus);
  if (params?.q) qs.set("q", params.q);
  if (params?.limit) qs.set("limit", String(params.limit));
  return request<{ success: true; count: number; data: MlTelemetryItem[] }>(
    `/admin/ml-ops/records?${qs.toString()}`,
  );
};

export const labelMlTelemetryApi = async (
  recordId: string,
  payload: { hitlStatus: string; hitlGroundTruthLabel?: string; hitlNote?: string },
) => {
  return request<{ success: true; data: MlTelemetryItem }>(
    `/admin/ml-ops/records/${encodeURIComponent(recordId)}/label`,
    {
      method: "PATCH",
      body: JSON.stringify(payload),
    },
  );
};

export const downloadMlDatasetExport = async (params: {
  modelId?: string;
  onlyVerified?: boolean;
  format?: "jsonl" | "csv";
}) => {
  const token = getStoredAdminToken();
  const qs = new URLSearchParams({
    modelId: params.modelId || "ALL",
    onlyVerified: String(Boolean(params.onlyVerified)),
    format: params.format || "jsonl",
  });
  const res = await fetch(`${API_BASE_URL}/admin/ml-ops/export?${qs.toString()}`, {
    headers: {
      "x-api-key": "default-public-api-key-123",
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
    },
  });
  if (!res.ok) throw new Error(`Xuất dataset thất bại (${res.status})`);
  const blob = await res.blob();
  const url = URL.createObjectURL(blob);
  const a = document.createElement("a");
  a.href = url;
  a.download = `safesolo-ml-dataset-${(params.modelId || "all").toLowerCase()}.${params.format || "jsonl"}`;
  a.click();
  URL.revokeObjectURL(url);
};

export const fetchDecisionQueue = async (type = "ALL") => {
  return request<{
    success: true;
    data: {
      totalPending: number;
      criticalCount: number;
      highCount: number;
      items: DecisionQueueItem[];
      generatedAt: string;
    };
  }>(`/admin/decisions/queue?type=${encodeURIComponent(type)}`);
};

export const fetchDecisionHistory = async (limit = 40) => {
  return request<{
    success: true;
    data: {
      agreementRatePct: number;
      totalDecided: number;
      items: Array<{
        id: string;
        caseCode: string;
        caseType: string;
        refEntityId: string;
        subjectName: string;
        adminDecision: {
          status: string;
          chosenAction: string;
          justification: string;
          decidedByName: string;
          decidedAt: string;
        };
        executionResult: { executedOk: boolean; summaryVi: string };
        officialDocumentNumber?: string | null;
        createdAt: string;
      }>;
    };
  }>(`/admin/decisions/history?limit=${limit}`);
};

export const executeAdminDecisionApi = async (payload: {
  caseType: string;
  refEntityId: string;
  chosenAction: string;
  acceptAiRecommendation?: boolean;
  justification?: string;
  autoIssueDocument?: boolean;
  extraParams?: Record<string, unknown>;
  aiAssessmentSnapshot?: Record<string, unknown>;
  subjectUserId?: string | null;
  subjectName?: string;
}) => {
  return request<{
    success: true;
    data: {
      decisionCase: Record<string, unknown>;
      issuedDocument: OfficialDocumentItem | null;
    };
  }>("/admin/decisions/execute", {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export const fetchOfficialDocuments = async (params?: {
  docType?: string;
  status?: string;
  q?: string;
  refEntityId?: string;
}) => {
  const qs = new URLSearchParams();
  if (params?.docType && params.docType !== "ALL") qs.set("docType", params.docType);
  if (params?.status && params.status !== "ALL") qs.set("status", params.status);
  if (params?.q) qs.set("q", params.q);
  if (params?.refEntityId) qs.set("refEntityId", params.refEntityId);
  return request<{ success: true; count: number; data: OfficialDocumentItem[] }>(
    `/admin/documents?${qs.toString()}`,
  );
};

export const fetchDocumentSources = async () => {
  return request<{
    success: true;
    data: {
      incidents: Array<{ id: string; label: string }>;
      kycDocs: Array<{ id: string; label: string }>;
      heroes: Array<{ id: string; label: string }>;
      users: Array<{ id: string; label: string }>;
    };
  }>("/admin/documents/sources");
};

export const createOfficialDocumentApi = async (payload: {
  docType: string;
  refEntityId?: string;
  title?: string;
  operatorNotes?: string;
  customPayload?: Record<string, unknown>;
  autoSign?: boolean;
  dispatchToApp?: boolean;
}) => {
  return request<{ success: true; data: OfficialDocumentItem }>("/admin/documents", {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

export const signOfficialDocumentApi = async (docId: string, dispatchToApp = true) => {
  return request<{ success: true; data: OfficialDocumentItem }>(
    `/admin/documents/${encodeURIComponent(docId)}/sign`,
    {
      method: "POST",
      body: JSON.stringify({ dispatchToApp }),
    },
  );
};

export const revokeOfficialDocumentApi = async (docId: string, reason: string) => {
  return request<{ success: true; data: OfficialDocumentItem }>(
    `/admin/documents/${encodeURIComponent(docId)}/revoke`,
    {
      method: "POST",
      body: JSON.stringify({ reason }),
    },
  );
};

export const verifyDocumentChainApi = async () => {
  return request<{
    success: true;
    data: {
      valid: boolean;
      totalSigned: number;
      checkedCount: number;
      brokenDocNumber: string | null;
      reason: string;
      checkedAt: string;
    };
  }>("/admin/documents/verify-chain");
};

export const verifyDocumentPublicApi = async (docNumber: string, sig = "") => {
  const qs = sig ? `?sig=${encodeURIComponent(sig)}` : "";
  const res = await fetch(
    `${API_BASE_URL}/public/documents/verify/${encodeURIComponent(docNumber)}${qs}`,
  );
  if (!res.ok) throw new Error(`Không thể xác thực văn bản (${res.status})`);
  return (await res.json()) as {
    success: true;
    data: {
      found: boolean;
      valid: boolean;
      status: string;
      messageVi: string;
      documentSummary?: {
        docNumber: string;
        docType: string;
        title: string;
        legalBasis: string;
        recipientName: string;
        recipientMaskedPhone: string;
        signedByName: string;
        signedByRoleTitle: string;
        signedByBadge: string;
        signedAt: string | null;
        contentHashShort: string;
        retentionYears: number;
        retentionUntil: string | null;
      };
    };
  };
};

// ===== Nhóm 39: SafeSolo Enterprise Command OS APIs =====
export type WorkloadBadges = {
  activeSos: number;
  pendingKyc: number;
  pendingEscrow: number;
  pendingDecisions: number;
  slaBreaches: number;
  signedDocuments: number;
  updatedAt: string;
};

export type ExecutiveSummary = {
  readinessScore: number;
  policyVersion: number;
  sla: {
    overallSlaScore: number;
    breachCount: number;
    metrics: {
      p1Dispatch: { labelVi: string; targetLabel: string; compliancePct: number; status: string };
      kycTurnaround: { labelVi: string; targetLabel: string; compliancePct: number; pendingCount: number; status: string };
      escrowAudit: { labelVi: string; targetLabel: string; compliancePct: number; pendingCount: number; status: string };
    };
    breaches: Array<{
      breachId: string;
      category: string;
      severity: string;
      entityType: string;
      entityId: string;
      title: string;
      elapsedLabel: string;
      targetRoute: string;
    }>;
  };
  fleetAndUsers: {
    totalActiveUsers: number;
    verifiedHeroes: number;
    activeSosCount: number;
    resolvedRecentCount: number;
  };
  mlOpsSummary: MlPipelineHealthResponse["data"]["summary"] | null;
  documentVault: {
    totalDocuments: number;
    totalSigned: number;
    chainValid: boolean;
    brokenDocNumber: string | null;
  };
  shiftPresence: {
    onlineCount: number;
    operators: Array<{
      socketId: string;
      id: string;
      name: string;
      role: string;
      roleTitle: string;
      badgeNumber: string;
      currentPath: string;
      connectedAt: string;
    }>;
    activeClaimsCount: number;
    activeClaims: Array<{
      caseKey: string;
      entityType: string;
      entityId: string;
      operatorId: string;
      operatorName: string;
      badgeNumber: string;
      claimedAt: string;
    }>;
  };
  generatedAt: string;
};

export type GlobalSearchResults = {
  incidents: Array<{ id: string; title: string; subtitle: string; route: string }>;
  users: Array<{ id: string; title: string; subtitle: string; route: string }>;
  heroes: Array<{ id: string; title: string; subtitle: string; route: string }>;
  kycDocs: Array<{ id: string; title: string; subtitle: string; route: string }>;
  documents: Array<{ id: string; docNumber: string; title: string; subtitle: string; route: string }>;
};

export type TocPolicyResponse = {
  activePolicy: {
    version: number;
    settings: Record<string, number | boolean>;
    updatedAt: string;
    updatedBy: { name: string; badgeNumber: string; role: string };
  };
  bounds: Record<
    string,
    { min?: number; max?: number; default: number | boolean; type: string; labelVi: string }
  >;
  lockedInvariants: Array<{ code: string; labelVi: string }>;
  history: Array<{
    id: string;
    version: number;
    changeReason: string;
    diffEntries: Array<{ field: string; before: unknown; after: unknown }>;
    updatedBy?: { name?: string; badgeNumber?: string };
    createdAt: string;
  }>;
};

export const fetchWorkloadBadges = async () => {
  return request<{ success: true; data: WorkloadBadges }>("/admin/workload-badges");
};

export const fetchExecutiveSummary = async () => {
  return request<{ success: true; data: ExecutiveSummary }>("/admin/executive/summary");
};

export const fetchGlobalSearch = async (q: string) => {
  return request<{ success: true; data: GlobalSearchResults }>(
    `/admin/global-search?q=${encodeURIComponent(q)}`,
  );
};

export const fetchTocPolicies = async () => {
  return request<{ success: true; data: TocPolicyResponse }>("/admin/policies");
};

export const updateTocPoliciesApi = async (
  settings: Record<string, number | boolean>,
  changeReason: string,
) => {
  return request<{
    success: true;
    data: {
      activePolicy: TocPolicyResponse["activePolicy"];
      diffEntries: Array<{ field: string; before: unknown; after: unknown }>;
    };
  }>("/admin/policies", {
    method: "PUT",
    body: JSON.stringify({ settings, changeReason }),
  });
};

export const resetTocPoliciesApi = async () => {
  return request<{ success: true; data: { activePolicy: TocPolicyResponse["activePolicy"] } }>(
    "/admin/policies/reset",
    { method: "POST", body: JSON.stringify({}) },
  );
};

export const bulkSignDocumentsApi = async (docIds: string[], dispatchToApp = true) => {
  return request<{
    success: true;
    data: { signedCount: number; failedCount: number; signed: Array<{ id: string; docNumber: string }> };
  }>("/admin/documents/bulk-sign", {
    method: "POST",
    body: JSON.stringify({ docIds, dispatchToApp }),
  });
};

export const bulkLabelTelemetryApi = async (
  recordIds: string[],
  hitlStatus: string,
  hitlNote?: string,
) => {
  return request<{
    success: true;
    data: { updatedCount: number; failedCount: number };
  }>("/admin/ml-ops/records/bulk-label", {
    method: "POST",
    body: JSON.stringify({ recordIds, hitlStatus, hitlNote }),
  });
};

export const verifyAdminUnlockApi = async (password: string) => {
  return request<{ success: true; data: { unlockedAt: string } }>("/admin/auth/verify-unlock", {
    method: "POST",
    body: JSON.stringify({ password }),
  });
};

// ===== Nhóm 40: Trung tâm Truyền thông Gmail & Telegram Bot Nghiệp vụ =====
export type CommunicationLogItem = {
  id: string;
  channel: "GMAIL" | "TELEGRAM" | "SMS" | "SOCKET";
  direction: "OUTBOUND" | "INBOUND_ACTION";
  templateType: string;
  recipientRole: string;
  recipientMasked: string;
  incidentId: string | null;
  docNumber: string | null;
  subjectOrPreview: string;
  status: string;
  retryCount: number;
  latencyMs: number;
  providerMessageId: string;
  ackAction: string | null;
  acknowledgedBy: string | null;
  acknowledgedAt: string | null;
  errorMessage: string | null;
  canRetry: boolean;
  createdAt: string;
};

export type CommunicationLogsResponse = {
  summary: {
    total: number;
    delivered: number;
    acknowledged: number;
    failed: number;
    blockedDuress: number;
    deliveryRatePct: number;
    avgLatencyMs: number;
  };
  logs: CommunicationLogItem[];
};

export type TocTelegramBindingItem = {
  id: string;
  adminId: string;
  name: string;
  email: string;
  role: string;
  badgeNumber: string;
  telegramChatId: string;
  telegramUsername: string;
  notifyP1Sos: boolean;
  notifySlaBreaches: boolean;
  notifyHeroPanic: boolean;
  linkedAt: string;
};

export const fetchCommunicationLogs = async (params?: {
  channel?: string;
  status?: string;
  recipientRole?: string;
  incidentId?: string;
  limit?: number;
}) => {
  const qs = new URLSearchParams();
  if (params?.channel && params.channel !== "ALL") qs.set("channel", params.channel);
  if (params?.status && params.status !== "ALL") qs.set("status", params.status);
  if (params?.recipientRole && params.recipientRole !== "ALL") qs.set("recipientRole", params.recipientRole);
  if (params?.incidentId) qs.set("incidentId", params.incidentId);
  if (params?.limit) qs.set("limit", String(params.limit));
  return request<{ success: true; data: CommunicationLogsResponse }>(`/admin/comms/logs?${qs.toString()}`);
};

export const retryCommunicationLogApi = async (logId: string) => {
  return request<{ success: true; data: { ok: boolean; channel: string } }>(
    `/admin/comms/logs/${encodeURIComponent(logId)}/retry`,
    { method: "POST", body: JSON.stringify({}) },
  );
};

export const createTocTelegramBindLinkApi = async () => {
  return request<{
    success: true;
    data: { token: string; deepLink: string; expiresAt: string };
  }>("/admin/comms/telegram/bind-link", { method: "POST", body: JSON.stringify({}) });
};

export const fetchTocTelegramBindings = async () => {
  return request<{ success: true; data: TocTelegramBindingItem[] }>("/admin/comms/telegram/bindings");
};

export const revokeTocTelegramBindingApi = async (bindingId: string) => {
  return request<{ success: true; data: { revoked: boolean } }>(
    `/admin/comms/telegram/bindings/${encodeURIComponent(bindingId)}`,
    { method: "DELETE" },
  );
};

export const sendTocSlaDigestEmailApi = async (to?: string) => {
  return request<{
    success: true;
    data: { result: Record<string, unknown>; readinessScore: number };
  }>("/admin/comms/gmail/send-sla-digest", {
    method: "POST",
    body: JSON.stringify({ to }),
  });
};

export const runCommsTestScenarioApi = async (payload: {
  scenario: string;
  targetEmail?: string;
  targetTelegramChatId?: string;
}) => {
  return request<{
    success: true;
    data: {
      scenario: string;
      incidentId: string;
      gmailResult: Record<string, unknown> | null;
      telegramResult: Record<string, unknown> | null;
      executedAt: string;
    };
  }>("/admin/comms/test-scenario", {
    method: "POST",
    body: JSON.stringify(payload),
  });
};

// ─── Nhóm 41: Architecture Observability, Security/PDPD & Strategic AI ───────

export type CircuitBreakerSnapshot = {
  name: string;
  labelVi: string;
  state: "CLOSED" | "OPEN" | "HALF_OPEN";
  failureThreshold: number;
  cooldownMs: number;
  remainingCooldownSec: number;
  consecutiveFailures: number;
  totalCalls: number;
  totalSuccess: number;
  totalFailures: number;
  totalShortCircuited: number;
  lastFailureAt: string | null;
  lastSuccessAt: string | null;
  lastError: string | null;
};

export type ApmSnapshot = {
  uptimeSeconds: number;
  totalRequests: number;
  reqLastMinute: number;
  error4xxCount: number;
  error5xxCount: number;
  errorRatePct: number;
  latencyMs: {
    p50: number;
    p95: number;
    p99: number;
    avg: number;
    sampleCount: number;
  };
  eventLoop: {
    currentLagMs: number;
    maxLagMs: number;
    healthy: boolean;
  };
  memoryMb: {
    rss: number;
    heapUsed: number;
    heapTotal: number;
  };
  topSlowRoutes: Array<{
    endpoint: string;
    count: number;
    errorCount: number;
    avgMs: number;
    maxMs: number;
  }>;
  generatedAt: string;
};

export type EncryptionCollectionCoverage = {
  collection: string;
  labelVi: string;
  totalRecords: number;
  totalSensitive: number;
  currentKeyEncrypted: number;
  legacyKeyEncrypted: number;
  plaintextUnencrypted: number;
  emptyNoSensitiveData: number;
  needsRotation: number;
  coveragePct: number;
  currentKeyPct: number;
};

export type AuditChainReport = {
  valid: boolean;
  mode: string;
  totalLogs: number;
  chainedCount: number;
  legacyUnchainedCount: number;
  checkedCount: number;
  latestChainSeq: number;
  latestHash: string | null;
  brokenLogId: string | null;
  brokenReason: string | null;
  checkedAt: string;
};

export type SecurityOverviewData = {
  encryptionCoverage: {
    algorithm: string;
    activeKid: string;
    keyringSize: number;
    keyringIds: string[];
    totalSensitiveRecords?: number;
    needsRotationTotal?: number;
    overallCoveragePct: number;
    overallCurrentKeyPct: number;
    collections: EncryptionCollectionCoverage[];
    measuredAt: string;
  };
  auditChain: AuditChainReport;
  threatMetrics: {
    nosqlInjectionBlocked: number;
    prototypePollutionBlocked: number;
    bruteForceLockouts: number;
    failedLoginAttempts: number;
    activeLockedKeys: number;
    policy: {
      maxFailedAttempts: number;
      windowMinutes: number;
      lockoutMinutes: number;
    };
    startedAt: string;
    recentSecurityEvents: Array<Record<string, unknown>>;
  };
  recentSecurityLogs: Array<{
    id: string;
    actionType: string;
    description: string;
    chainSeq: number | null;
    entryHashShort: string | null;
    createdAt: string;
    metadata: Record<string, unknown>;
  }>;
  pdpdSubjects: Array<{
    id: string;
    fullName: string;
    email: string;
    phoneNumber: string;
    safeId: string;
    isActive: boolean;
  }>;
  generatedAt: string;
};

export type DefenseSelfAuditResult = {
  score: number;
  maxScore: number;
  grade: string;
  passedCount: number;
  totalChecks: number;
  checks: Array<{
    id: string;
    title: string;
    category: string;
    weight: number;
    passed: boolean;
    evidence: string;
  }>;
  ranAt: string;
};

export type StrategicAiOverviewData = {
  aiSuiteSummary: {
    totalAiModelsAndEngines: number;
    edgeInferenceModels: number;
    backendInferenceModels: number;
    strategicAnalyticsEngines: number;
  };
  ai7Hotspots: {
    engineId: string;
    algorithm: string;
    totalIncidentsAnalyzed: number;
    activeOrRecentWindowCount: number;
    autoMciDetected: boolean;
    autoMciCandidates: Array<{
      clusterId: string;
      incidentCount: number;
      centerLat: number;
      centerLng: number;
      radiusMeters: number;
      dominantType: string;
      peakHourVn: string;
      sampleAddress: string;
      riskLevel: string;
      incidentIds: string[];
      recommendedActionVi: string;
    }>;
    historicalHotspots: Array<{
      clusterId: string;
      incidentCount: number;
      centerLat: number;
      centerLng: number;
      radiusMeters: number;
      dominantType: string;
      peakHourVn: string;
      sampleAddress: string;
      riskLevel: string;
      incidentIds: string[];
      recommendedActionVi: string;
    }>;
    noisePointsCount: number;
    computedAt: string;
  };
  ai8Coverage: {
    engineId: string;
    algorithm: string;
    totals: {
      geolocatedUsers: number;
      activeKycHeroesWithGps: number;
      readySafePointAssets: number;
      blindSpotUsersCount: number;
      heroCoveragePct: number;
      aedCoveragePct: number;
      avgEstimatedEtaMin: number;
    };
    topRecommendations: Array<{
      rank: number;
      zoneId: string;
      priorityType: string;
      centerLat: number;
      centerLng: number;
      affectedUsersCount: number;
      heroBlindSpotCount: number;
      aedBlindSpotCount: number;
      avgNearestHeroKm: number;
      avgNearestAedKm: number;
      projectedEtaReductionMin: number;
      impactScore: number;
      recommendationVi: string;
    }>;
    computedAt: string;
  };
  ai9Drift: {
    engineId: string;
    algorithm: string;
    summary: {
      totalModelsMonitored: number;
      stableCount: number;
      warningCount: number;
      retrainRequiredCount: number;
      totalTelemetryAnalyzed: number;
    };
    models: Array<{
      modelId: string;
      nameVi: string;
      domain: string;
      totalSamples: number;
      hitlLabeledCount: number;
      hitlFalsePositivePct: number;
      avgLatencyMs: number;
      avgCompletenessPct: number;
      psi: number;
      psiStatus: string;
      overallStatus: "STABLE" | "DRIFT_WARNING" | "RETRAIN_REQUIRED";
      baselineSource: string;
      recommendationVi: string;
    }>;
    computedAt: string;
  };
  generatedAt: string;
};

export const fetchObservabilityApm = async () => {
  return request<{
    success: true;
    data: { apm: ApmSnapshot; breakers: CircuitBreakerSnapshot[] };
  }>("/admin/observability/apm");
};

export const fetchPrometheusMetricsText = async (): Promise<string> => {
  const token = getStoredAdminToken();
  const response = await fetch(`${API_BASE_URL}/admin/observability/metrics`, {
    headers: {
      "x-api-key": "default-public-api-key-123",
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
    },
  });
  if (!response.ok) {
    throw new Error(`Không thể tải Prometheus metrics (${response.status})`);
  }
  return response.text();
};

export const controlCircuitBreakerApi = async (
  name: string,
  action: "trip" | "reset",
  reason?: string,
) => {
  return request<{
    success: true;
    data: { breaker: CircuitBreakerSnapshot; breakers: CircuitBreakerSnapshot[] };
  }>(`/admin/observability/breakers/${encodeURIComponent(name)}/action`, {
    method: "POST",
    body: JSON.stringify({ action, reason }),
  });
};

export const fetchSecurityOverview = async () => {
  return request<{ success: true; data: SecurityOverviewData }>("/admin/security/overview");
};

export const verifySystemAuditChainApi = async (limit = 300) => {
  return request<{ success: true; data: AuditChainReport }>("/admin/security/audit-chain/verify", {
    method: "POST",
    body: JSON.stringify({ limit }),
  });
};

export const rotateAesKeysApi = async (forceRefreshIv = false) => {
  return request<{
    success: true;
    data: {
      targetKid: string;
      totalRotated: number;
      rotated: { User: number; MedicalProfile: number; EmergencyMemo: number };
      failed: Array<{ collection: string; id: string; error: string }>;
      durationMs: number;
      rotatedAt: string;
    };
  }>("/admin/security/keys/rotate", {
    method: "POST",
    body: JSON.stringify({ forceRefreshIv }),
  });
};

export const exportUserPdpdPackageApi = async (userId: string) => {
  return request<{
    success: true;
    data: {
      dataPackage: Record<string, unknown>;
      integrity: {
        algorithm: string;
        sha256Digest: string;
        hmacSignature: string;
        signedAt: string;
      };
    };
  }>(`/admin/security/pdpd/export/${encodeURIComponent(userId)}`);
};

export const anonymizeUserPdpdApi = async (userId: string, reason: string) => {
  return request<{
    success: true;
    data: {
      userId: string;
      anonymizedTag: string;
      medicalProfilesDeleted: number;
      shredCertificateHash: string;
      legalBasis: string;
      completedAt: string;
    };
  }>(`/admin/security/pdpd/anonymize/${encodeURIComponent(userId)}`, {
    method: "POST",
    body: JSON.stringify({ reason }),
  });
};

export const runDefenseSelfAuditApi = async () => {
  return request<{ success: true; data: DefenseSelfAuditResult }>("/admin/security/self-audit", {
    method: "POST",
    body: JSON.stringify({}),
  });
};

export const fetchStrategicAiOverview = async () => {
  return request<{ success: true; data: StrategicAiOverviewData }>("/admin/ai-strategic/overview");
};

// ─── Nhóm 42: Telegram Super-Bot 3.0 Stats & Broadcast ─────────────────────

export type TelegramBotStatsData = {
  botUsername: string;
  botUrl: string;
  pollingActive: boolean;
  isConfigured: boolean;
  linkedUsersCount: number;
  linkedHeroesCount: number;
  linkedTocCount: number;
  totalUsersCount: number;
  sessionStats: {
    appQrSessionsCreated: number;
    appQrSessionsApproved: number;
    botQrGenerated: number;
    botQrClaimed: number;
    directBotLogins: number;
    activePendingAppSessions: number;
    activePendingBotQrs: number;
  };
  generatedAt: string;
};

export const fetchTelegramBotStats = async () => {
  return request<{ success: true; data: TelegramBotStatsData }>("/admin/comms/telegram/stats");
};

export const broadcastTelegramAnnouncementApi = async (payload: {
  targetGroup: "ALL_USERS" | "VERIFIED_HEROES" | "TOC_ADMINS";
  title: string;
  message: string;
}) => {
  return request<{
    success: true;
    data: {
      targetGroup: string;
      targetCount: number;
      deliveredCount: number;
      failedCount: number;
      sentAt: string;
    };
  }>("/admin/comms/telegram/broadcast", {
    method: "POST",
    body: JSON.stringify(payload),
  });
};



