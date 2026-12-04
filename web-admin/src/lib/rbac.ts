export type AdminRole = "superadmin" | "dispatcher" | "moderator";

const ROLE_ROUTES: Record<AdminRole, string[]> = {
  superadmin: [
    "/",
    "/executive",
    "/decisions",
    "/documents",
    "/monitor",
    "/incidents",
    "/system",
    "/safepoints",
    "/bloodrelay",
    "/hazards",
    "/vitals",
    "/mci",
    "/heroes",
    "/heroshield",
    "/b2b",
    "/kyc",
    "/analytics",
    "/users",
    "/omnichannel",
    "/security-ops",
    "/revenue",
    "/audit",
  ],
  dispatcher: [
    "/",
    "/executive",
    "/decisions",
    "/documents",
    "/monitor",
    "/incidents",
    "/safepoints",
    "/bloodrelay",
    "/hazards",
    "/vitals",
    "/mci",
    "/heroes",
    "/users",
    "/omnichannel",
    "/security-ops",
    "/audit",
  ],
  moderator: [
    "/kyc",
    "/decisions",
    "/documents",
    "/incidents",
    "/heroshield",
    "/heroes",
    "/users",
    "/hazards",
    "/audit",
    "/",
  ],
};

export function canAccessPath(role: AdminRole | undefined, pathname: string): boolean {
  if (!role) return false;
  const allowed = ROLE_ROUTES[role] || ROLE_ROUTES.dispatcher;
  const normalized = pathname === "" ? "/" : pathname;
  return allowed.includes(normalized);
}

export function getDefaultRouteForRole(role: AdminRole | undefined): string {
  if (role === "moderator") return "/kyc";
  return "/";
}

export function getRoleLabel(role: AdminRole | undefined): string {
  if (role === "superadmin") return "SUPER ADMIN";
  if (role === "dispatcher") return "115 TOC";
  if (role === "moderator") return "KYC MOD";
  return "TOC";
}
