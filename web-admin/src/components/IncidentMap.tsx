import { useEffect, useMemo, useRef, useState } from "react";
import { useQuery } from "@tanstack/react-query";
import {
  ShieldCheck,
  Building2,
  Radio,
  Layers,
  MapPin,
  HeartPulse,
  Navigation,
  Crosshair,
  AlertTriangle,
} from "lucide-react";
import { hasMapTiler, mapTilerStyleUrl } from "@/lib/maptiler";
import {
  fetchHeroRadar,
  fetchSafeHavens,
  fetchHazards,
  fetchDangerGeofences,
  type HeroRadarItem,
  type SafeHavenItem,
  type HazardItem,
  type DangerGeofenceItem,
} from "@/lib/api";
import { DangerGeofenceModal } from "@/components/DangerGeofenceModal";

type Incident = {
  id: string;
  type: "SOS" | "DURESS" | "MEDICAL";
  status: string;
  name: string;
  address: string;
  receivedAt: string;
  location?: {
    lat: number;
    lng: number;
  } | null;
  vitals?: {
    spo2?: number;
    heartRate?: number;
    device?: string;
    battery?: number;
    status?: string;
  } | null;
};

function markerColor(type: Incident["type"]) {
  if (type === "DURESS") return "#ff3ea5";
  if (type === "MEDICAL") return "#ffb347";
  return "#ff4d4f";
}

export function IncidentMap({
  incidents,
  selectedId,
  onSelect,
}: {
  incidents: Incident[];
  selectedId: string | null;
  onSelect: (incidentId: string) => void;
}) {
  const [showHeroes, setShowHeroes] = useState(true);
  const [showSafeHavens, setShowSafeHavens] = useState(true);
  const [showHazards, setShowHazards] = useState(true);
  const [showGeofences, setShowGeofences] = useState(true);
  const [showGeofenceModal, setShowGeofenceModal] = useState(false);
  const [showDistanceLines, setShowDistanceLines] = useState(true);
  const [hoveredEntity, setHoveredEntity] = useState<any>(null);

  const containerRef = useRef<HTMLDivElement | null>(null);
  const mapRef = useRef<any>(null);
  const maplibreRef = useRef<any>(null);
  const markersRef = useRef<Map<string, { marker: any; fingerprint: string }>>(new Map());

  // Fetch real-time heroes, safe havens, community hazards, and danger geofences
  const heroesQuery = useQuery({
    queryKey: ["hero-radar"],
    queryFn: fetchHeroRadar,
    refetchInterval: 5000,
  });

  const safeHavensQuery = useQuery({
    queryKey: ["safe-havens"],
    queryFn: fetchSafeHavens,
  });

  const hazardsQuery = useQuery({
    queryKey: ["hazards-radar"],
    queryFn: fetchHazards,
    refetchInterval: 15000,
  });

  const geofencesQuery = useQuery({
    queryKey: ["danger-geofences"],
    queryFn: fetchDangerGeofences,
    refetchInterval: 15000,
  });

  const heroes = heroesQuery.data?.data ?? [];
  const safeHavens = safeHavensQuery.data?.data ?? [];
  const hazards = hazardsQuery.data?.data?.hazards ?? [];
  const geofences = geofencesQuery.data?.data?.geofences ?? [];

  const locatedIncidents = useMemo(
    () =>
      incidents.filter(
        (incident) =>
          typeof incident.location?.lat === "number" &&
          typeof incident.location?.lng === "number",
      ),
    [incidents],
  );

  const selectedIncident = useMemo(
    () => incidents.find((i) => i.id === selectedId) || locatedIncidents[0] || null,
    [incidents, selectedId, locatedIncidents],
  );

  // MapLibre GL effect if MapTiler is configured
  useEffect(() => {
    if (!containerRef.current || !hasMapTiler || mapRef.current) {
      return;
    }

    let cancelled = false;

    const boot = async () => {
      const maplibregl = await import("maplibre-gl");
      if (cancelled || !containerRef.current) return;
      maplibreRef.current = maplibregl;

      const map = new maplibregl.Map({
        container: containerRef.current,
        style: mapTilerStyleUrl,
        center: [106.6822, 10.7626],
        zoom: 13,
        attributionControl: false,
      });

      map.addControl(new maplibregl.NavigationControl({ visualizePitch: true }), "top-right");
      mapRef.current = map;
    };

    void boot();

    return () => {
      cancelled = true;
      markersRef.current.forEach(({ marker }) => marker.remove());
      markersRef.current.clear();
      if (mapRef.current) {
        mapRef.current.remove();
        mapRef.current = null;
      }
    };
  }, []);

  // Update MapLibre markers via keyed diffing (reuses DOM & calls setLngLat when unchanged)
  useEffect(() => {
    const map = mapRef.current;
    const maplibregl = maplibreRef.current;
    if (!map || !maplibregl) return;

    const nextKeys = new Set<string>();
    const upsertMarker = (
      key: string,
      fingerprint: string,
      lngLat: [number, number],
      buildEl: () => HTMLElement,
    ) => {
      nextKeys.add(key);
      const existing = markersRef.current.get(key);
      if (existing && existing.fingerprint === fingerprint) {
        existing.marker.setLngLat(lngLat);
        return;
      }
      if (existing) {
        existing.marker.remove();
      }
      const el = buildEl();
      const marker = new maplibregl.Marker({ element: el, anchor: "center" })
        .setLngLat(lngLat)
        .addTo(map);
      markersRef.current.set(key, { marker, fingerprint });
    };

    // 1. Add / Diff Incident Markers (High-Visibility Pulsing Victim HUD)
    for (const incident of locatedIncidents) {
      const isSelected = selectedId === incident.id;
      const hasRecovered =
        (incident.vitals?.spo2 && incident.vitals.spo2 >= 95) ||
        (incident as any).clinicalActions?.length > 0;
      const fp = `inc|${isSelected ? 1 : 0}|${hasRecovered ? 1 : 0}|${incident.name || ""}|${incident.type || ""}|${incident.vitals?.spo2 ?? ""}`;

      upsertMarker(
        `inc:${incident.id}`,
        fp,
        [incident.location!.lng, incident.location!.lat],
        () => {
          const el = document.createElement("div");
          el.className = "relative flex flex-col items-center justify-center cursor-pointer select-none";
          el.style.transform = "translate(-50%, -50%)";

          const banner = document.createElement("div");
          banner.className = `whitespace-nowrap rounded-md px-2 py-0.5 text-[10px] font-black shadow-xl flex items-center gap-1.5 backdrop-blur-md mb-1.5 transition-all ${
            hasRecovered
              ? "bg-emerald-950/95 text-emerald-300 border border-emerald-400 z-30 ring-2 ring-emerald-500/50"
              : isSelected
              ? "bg-rose-600 text-white border-2 border-white scale-110 z-30 ring-2 ring-sky-400"
              : "bg-[#0f172a]/95 text-rose-300 border border-rose-500/80 z-20"
          }`;
          // Safe DOM API (createElement + textContent) to prevent DOM XSS from untrusted incident.name / vitals
          const iconSpan = document.createElement("span");
          if (hasRecovered) {
            iconSpan.textContent = "🩺";
            banner.appendChild(iconSpan);
            banner.appendChild(
              document.createTextNode(` [ĐÃ SƠ CỨU & 115] ${String(incident.name || "")} · `),
            );
            const spo2Span = document.createElement("span");
            spo2Span.className = "text-emerald-300 font-black";
            spo2Span.textContent = `SpO2 ${incident.vitals?.spo2 || 96}%`;
            banner.appendChild(spo2Span);
          } else {
            iconSpan.className = "animate-pulse";
            iconSpan.textContent = "🚨";
            banner.appendChild(iconSpan);
            const labelPrefix = incident.type === "MEDICAL" ? "Y TẾ KHẨN" : "SOS";
            banner.appendChild(
              document.createTextNode(` [${labelPrefix}] ${String(incident.name || "")}`),
            );
            if (incident.vitals?.spo2) {
              const spo2Span = document.createElement("span");
              spo2Span.className = "text-amber-300 font-bold";
              spo2Span.textContent = ` · SpO2 ${incident.vitals.spo2}%`;
              banner.appendChild(spo2Span);
            }
          }
          el.appendChild(banner);

          const core = document.createElement("div");
          core.className = "relative flex items-center justify-center";

          const ring1 = document.createElement("span");
          ring1.className = "absolute h-12 w-12 rounded-full bg-rose-500/40 animate-ping";
          core.appendChild(ring1);

          const ring2 = document.createElement("span");
          ring2.className = "absolute h-8 w-8 rounded-full border-2 border-rose-400/80 bg-rose-500/20";
          core.appendChild(ring2);

          const centerBtn = document.createElement("button");
          centerBtn.type = "button";
          centerBtn.className = `relative flex h-8 w-8 items-center justify-center rounded-full border-2 border-white shadow-[0_0_15px_rgba(244,63,94,0.8)] font-black text-[11px] text-white transition-transform ${
            isSelected ? "ring-4 ring-sky-400 scale-125" : ""
          }`;
          centerBtn.style.backgroundColor = markerColor(incident.type);
          centerBtn.textContent = "SOS";
          core.appendChild(centerBtn);

          el.appendChild(core);
          el.addEventListener("click", () => onSelect(incident.id));
          return el;
        },
      );
    }

    // 2. Add / Diff Hero Radar Markers
    if (showHeroes) {
      for (const hero of heroes) {
        if (!hero.location || typeof hero.location.lng !== "number" || typeof hero.location.lat !== "number") {
          continue;
        }
        const isDispatched = Boolean(
          hero.isDispatched || (hero as any).status === "ON_SCENE" || (hero as any).status === "DISPATCHED",
        );
        const isArrived = Boolean(hero.isArrived || (hero as any).status === "ON_SCENE");
        const distLabel = (hero as any).distanceMeters ?? "gần";
        const heroKey = `hero:${String((hero as any).id || (hero as any)._id || hero.name)}`;
        const fp = `hero|${isDispatched ? 1 : 0}|${isArrived ? 1 : 0}|${hero.name || ""}|${distLabel}|${hero.trustScore ?? ""}|${hero.statusLabel || ""}`;

        upsertMarker(heroKey, fp, [hero.location.lng, hero.location.lat], () => {
          const el = document.createElement("div");
          el.className = "relative flex flex-col items-center justify-center cursor-pointer select-none";
          el.style.transform = "translate(-50%, -50%)";

          if (isDispatched) {
            const banner = document.createElement("div");
            banner.className = `whitespace-nowrap rounded-md px-2 py-0.5 text-[10px] font-black shadow-2xl flex items-center gap-1 backdrop-blur-md mb-1 animate-pulse border ${
              isArrived
                ? "bg-emerald-950/95 text-emerald-300 border-emerald-400"
                : "bg-sky-950/95 text-sky-300 border-sky-400"
            }`;
            const heroIcon = document.createElement("span");
            if (isArrived) {
              heroIcon.textContent = "🩺";
              banner.appendChild(heroIcon);
              banner.appendChild(
                document.createTextNode(
                  ` [HIỆP SĨ ĐÃ ĐẾN] ${String(hero.name || "")} · Đang ép tim CPR & Garô`,
                ),
              );
            } else {
              heroIcon.textContent = "🏃";
              banner.appendChild(heroIcon);
              banner.appendChild(
                document.createTextNode(
                  ` [HIỆP SĨ CẤP CỨU] ${String(hero.name || "")} · Đang chạy tới (${distLabel}m)`,
                ),
              );
            }
            el.appendChild(banner);
          }

          const core = document.createElement("div");
          core.className = "relative flex items-center justify-center";

          if (isDispatched) {
            const pingRing = document.createElement("span");
            pingRing.className = `absolute h-10 w-10 rounded-full animate-ping ${
              isArrived ? "bg-emerald-400/50" : "bg-sky-400/50"
            }`;
            core.appendChild(pingRing);
          }

          const dot = document.createElement("div");
          dot.className = `flex items-center justify-center rounded-full border-2 border-white shadow-xl text-white font-bold transition-all ${
            isDispatched
              ? "h-7 w-7 text-xs bg-emerald-500 ring-4 ring-emerald-400/60 scale-110"
              : "h-4 w-4 bg-emerald-600 border-emerald-200"
          }`;
          dot.title = `${hero.name} (Hiệp sĩ - ⭐${hero.trustScore}) - ${hero.statusLabel || "Sẵn sàng"}`;
          dot.textContent = isDispatched ? (isArrived ? "🩺" : "🏃") : "";
          core.appendChild(dot);

          el.appendChild(core);
          return el;
        });
      }
    }

    // 3. Add / Diff Safe Haven Markers
    if (showSafeHavens) {
      for (const haven of safeHavens) {
        if (!haven.location || typeof haven.location.lng !== "number" || typeof haven.location.lat !== "number") {
          continue;
        }
        const havenKey = `haven:${String((haven as any).id || (haven as any)._id || haven.name)}`;
        const fp = `haven|${haven.type}|${haven.name}|${haven.typeLabel || ""}`;

        upsertMarker(havenKey, fp, [haven.location.lng, haven.location.lat], () => {
          const el = document.createElement("div");
          el.className = `flex h-4 w-4 -translate-x-1/2 -translate-y-1/2 items-center justify-center rounded-full border border-white text-[9px] font-bold text-white shadow ${
            haven.type === "HOSPITAL" ? "bg-rose-600" : haven.type === "POLICE" ? "bg-blue-600" : "bg-amber-600"
          }`;
          el.textContent = haven.type === "HOSPITAL" ? "+" : haven.type === "POLICE" ? "P" : "K";
          el.title = `${haven.name} (${haven.typeLabel})`;
          return el;
        });
      }
    }

    // 4. Add / Diff Community Hazard Markers
    if (showHazards) {
      for (const hazard of hazards) {
        if (!hazard.lat || !hazard.lng) continue;
        const hazardKey = `hazard:${String((hazard as any).id || (hazard as any)._id || `${hazard.lat},${hazard.lng}`)}`;
        const fp = `hazard|${hazard.status}|${hazard.title}|${hazard.confirmCount}`;

        upsertMarker(hazardKey, fp, [hazard.lng, hazard.lat], () => {
          const el = document.createElement("div");
          el.className =
            "relative flex h-5 w-5 -translate-x-1/2 -translate-y-1/2 items-center justify-center rounded-full border-2 border-amber-300 bg-amber-600 text-white shadow-lg cursor-pointer";
          el.title = `[HIỂM HỌA] ${hazard.title} (${hazard.address}) - ${hazard.confirmCount} xác nhận`;

          const iconSpan = document.createElement("span");
          iconSpan.className = "text-[10px] font-bold";
          iconSpan.textContent = "⚠";
          el.appendChild(iconSpan);

          if (hazard.status === "ACTIVE") {
            const pulse = document.createElement("span");
            pulse.className = "absolute -inset-1 rounded-full border border-amber-400 opacity-60 animate-ping";
            el.appendChild(pulse);
          }
          return el;
        });
      }
    }

    // Remove markers that are no longer present in active layers
    for (const [key, entry] of markersRef.current.entries()) {
      if (!nextKeys.has(key)) {
        entry.marker.remove();
        markersRef.current.delete(key);
      }
    }
  }, [locatedIncidents, heroes, safeHavens, hazards, showHeroes, showSafeHavens, showHazards, selectedId, onSelect]);

  // Auto Fly-To Selected Incident
  useEffect(() => {
    const map = mapRef.current;
    if (!map || !selectedIncident?.location) return;
    const { lng, lat } = selectedIncident.location;
    if (typeof lng === "number" && typeof lat === "number") {
      map.flyTo({
        center: [lng, lat],
        zoom: 15.2,
        speed: 1.2,
        curve: 1.3,
        essential: true,
      });
    }
  }, [selectedIncident]);

  // Center coordinate reference: District 5 / District 1 in HCMC
  const centerLat = 10.7680;
  const centerLng = 106.6850;
  const scale = 3200; // coordinate projection multiplier

  const project = (lat: number, lng: number) => {
    // 50% is center of container
    const x = 50 + (lng - centerLng) * scale;
    const y = 50 - (lat - centerLat) * (scale * 1.05);
    return {
      x: Math.max(5, Math.min(95, x)),
      y: Math.max(5, Math.min(95, y)),
    };
  };

  return (
    <div className="relative h-full min-h-[440px] w-full overflow-hidden rounded-xl bg-[#090e1a] border border-border/80 text-foreground">
      {/* 1. Tactical Layer Controls */}
      <div className="absolute left-3 top-3 z-20 flex flex-wrap items-center gap-1.5 rounded-lg border border-border/70 bg-card/90 p-1.5 text-xs shadow-lg backdrop-blur">
        <span className="flex items-center gap-1 font-bold text-sky-400 px-1 text-[11px]">
          <Layers className="h-3.5 w-3.5" /> RADAR
        </span>
        <button
          onClick={() => setShowHeroes((v) => !v)}
          className={`inline-flex items-center gap-1 rounded px-2 py-1 text-[11px] font-medium transition ${
            showHeroes ? "bg-emerald-600 text-white font-bold" : "text-muted-foreground hover:bg-accent"
          }`}
        >
          <ShieldCheck className="h-3 w-3" /> Hiệp sĩ ({heroes.length})
        </button>
        <button
          onClick={() => setShowSafeHavens((v) => !v)}
          className={`inline-flex items-center gap-1 rounded px-2 py-1 text-[11px] font-medium transition ${
            showSafeHavens ? "bg-sky-600 text-white font-bold" : "text-muted-foreground hover:bg-accent"
          }`}
        >
          <Building2 className="h-3 w-3" /> Trạm An Toàn ({safeHavens.length})
        </button>
        <button
          onClick={() => setShowHazards((v) => !v)}
          className={`inline-flex items-center gap-1 rounded px-2 py-1 text-[11px] font-medium transition ${
            showHazards ? "bg-amber-600 text-white font-bold" : "text-muted-foreground hover:bg-accent"
          }`}
        >
          <AlertTriangle className="h-3 w-3" /> Hiểm họa ({hazards.length})
        </button>
        <button
          onClick={() => setShowGeofences((v) => !v)}
          className={`inline-flex items-center gap-1 rounded px-2 py-1 text-[11px] font-medium transition ${
            showGeofences ? "bg-rose-600 text-white font-bold" : "text-muted-foreground hover:bg-accent"
          }`}
        >
          <Radio className="h-3 w-3" /> Vùng Nguy Hiểm ({geofences.filter((g) => g.status === "ACTIVE").length})
        </button>
        <button
          onClick={() => setShowGeofenceModal(true)}
          className="inline-flex items-center gap-1 rounded border border-rose-500/40 bg-rose-500/10 px-2 py-1 text-[11px] font-bold text-rose-300 hover:bg-rose-500/20 transition"
          title="Mở bảng quản trị và vẽ Vùng Nguy Hiểm Động"
        >
          + Geofence
        </button>
        <button
          onClick={() => setShowDistanceLines((v) => !v)}
          className={`inline-flex items-center gap-1 rounded px-2 py-1 text-[11px] font-medium transition ${
            showDistanceLines ? "bg-primary text-primary-foreground font-bold" : "text-muted-foreground hover:bg-accent"
          }`}
        >
          <Crosshair className="h-3 w-3" /> Cự ly tiếp cận
        </button>
      </div>

      {/* 2. Map Render */}
      {hasMapTiler ? (
        <div ref={containerRef} className="h-full min-h-[440px] w-full" />
      ) : (
        /* Standalone High-Tech Tactical Emergency Radar Grid */
        <div className="relative h-full min-h-[440px] w-full flex items-center justify-center select-none overflow-hidden">
          {/* Radar Circles & Grid lines */}
          <svg className="absolute inset-0 h-full w-full pointer-events-none opacity-40">
            {/* Concentric rings */}
            <circle cx="50%" cy="50%" r="80" fill="none" stroke="#0284c7" strokeWidth="1" strokeDasharray="3 3" />
            <circle cx="50%" cy="50%" r="160" fill="none" stroke="#0284c7" strokeWidth="1" strokeDasharray="4 4" />
            <circle cx="50%" cy="50%" r="240" fill="none" stroke="#0284c7" strokeWidth="1" />
            <circle cx="50%" cy="50%" r="340" fill="none" stroke="#0284c7" strokeWidth="1" strokeDasharray="6 6" />

            {/* Crosshairs */}
            <line x1="0" y1="50%" x2="100%" y2="50%" stroke="#0284c7" strokeWidth="1" strokeDasharray="2 2" />
            <line x1="50%" y1="0" x2="50%" y2="100%" stroke="#0284c7" strokeWidth="1" strokeDasharray="2 2" />

            {/* Distance Lines from Selected Incident to Heroes */}
            {showDistanceLines && selectedIncident && selectedIncident.location && showHeroes && (
              <>
                {heroes.slice(0, 4).map((hero, i) => {
                  const p1 = project(selectedIncident.location!.lat, selectedIncident.location!.lng);
                  const p2 = project(hero.location.lat, hero.location.lng);
                  return (
                    <line
                      key={i}
                      x1={`${p1.x}%`}
                      y1={`${p1.y}%`}
                      x2={`${p2.x}%`}
                      y2={`${p2.y}%`}
                      stroke="#10b981"
                      strokeWidth="1.5"
                      strokeDasharray="4 4"
                      className="animate-pulse"
                    />
                  );
                })}
              </>
            )}
          </svg>

          {/* Rotating Radar Sweep Line */}
          <div className="absolute inset-0 pointer-events-none flex items-center justify-center">
            <div className="h-[680px] w-[680px] rounded-full border border-sky-500/10 relative">
              <div
                className="absolute inset-0 rounded-full"
                style={{
                  background: "conic-gradient(from 0deg at 50% 50%, rgba(14, 165, 233, 0.15) 0deg, rgba(14, 165, 233, 0) 60deg, transparent 360deg)",
                  animation: "spin 6s linear infinite",
                }}
              />
            </div>
          </div>

          {/* Radar Overlay Coordinates Labels */}
          <div className="absolute bottom-3 left-3 text-[10px] font-mono text-sky-400/80 bg-background/80 px-2 py-1 rounded border border-border/50">
            <div>KHU VỰC: TP. HỒ CHÍ MINH (Q.1, Q.3, Q.5, PHÚ NHUẬN)</div>
            <div>TỌA ĐỘ TRUNG TÂM: 10.7680° N, 106.6850° E</div>
          </div>

          {/* 3. Render Incident Markers */}
          {locatedIncidents.map((incident) => {
            const { x, y } = project(incident.location!.lat, incident.location!.lng);
            const isSelected = incident.id === selectedId;
            return (
              <button
                key={incident.id}
                onClick={() => onSelect(incident.id)}
                onMouseEnter={() => setHoveredEntity({ ...incident, kind: "INCIDENT" })}
                onMouseLeave={() => setHoveredEntity(null)}
                style={{ left: `${x}%`, top: `${y}%` }}
                className={`absolute -translate-x-1/2 -translate-y-1/2 z-30 flex items-center justify-center transition-transform hover:scale-125 ${
                  isSelected ? "scale-125" : ""
                }`}
              >
                <div
                  className="relative flex h-6 w-6 items-center justify-center rounded-full border-2 border-white shadow-xl"
                  style={{ backgroundColor: markerColor(incident.type) }}
                >
                  <span
                    className="absolute inset-0 rounded-full animate-ping opacity-75"
                    style={{ backgroundColor: markerColor(incident.type) }}
                  />
                  <span className="relative block h-2 w-2 rounded-full bg-white" />
                </div>
              </button>
            );
          })}

          {/* 4. Render Hero Markers */}
          {showHeroes &&
            heroes.map((hero) => {
              const { x, y } = project(hero.location.lat, hero.location.lng);
              const isAvailable = hero.status === "AVAILABLE";
              return (
                <div
                  key={hero.id}
                  onMouseEnter={() => setHoveredEntity({ ...hero, kind: "HERO" })}
                  onMouseLeave={() => setHoveredEntity(null)}
                  style={{ left: `${x}%`, top: `${y}%` }}
                  className="absolute -translate-x-1/2 -translate-y-1/2 z-20 cursor-pointer transition-transform hover:scale-125"
                >
                  <div
                    className={`relative flex h-5 w-5 items-center justify-center rounded-full border border-white text-[10px] shadow-lg ${
                      isAvailable ? "bg-emerald-500 text-white" : "bg-amber-500 text-black"
                    }`}
                  >
                    <ShieldCheck className="h-3 w-3" />
                    {isAvailable && (
                      <span className="absolute -inset-1 rounded-full border border-emerald-400 opacity-60 animate-ping" />
                    )}
                  </div>
                </div>
              );
            })}

          {/* 5. Render Safe Haven Markers */}
          {showSafeHavens &&
            safeHavens.map((haven) => {
              const { x, y } = project(haven.location.lat, haven.location.lng);
              return (
                <div
                  key={haven.id}
                  onMouseEnter={() => setHoveredEntity({ ...haven, kind: "HAVEN" })}
                  onMouseLeave={() => setHoveredEntity(null)}
                  style={{ left: `${x}%`, top: `${y}%` }}
                  className="absolute -translate-x-1/2 -translate-y-1/2 z-15 cursor-pointer transition-transform hover:scale-125"
                >
                  <div
                    className={`flex h-4 w-4 items-center justify-center rounded-full border border-white font-bold text-[9px] text-white shadow ${
                      haven.type === "HOSPITAL"
                        ? "bg-rose-600"
                        : haven.type === "POLICE"
                        ? "bg-blue-600"
                        : "bg-amber-600"
                    }`}
                  >
                    {haven.type === "HOSPITAL" ? "+" : haven.type === "POLICE" ? "P" : "24"}
                  </div>
                </div>
              );
            })}

          {/* Hover Tooltip Card */}
          {hoveredEntity && (
            <div className="absolute top-14 left-4 z-40 max-w-xs rounded-xl border border-border/80 bg-card/95 p-3 text-xs shadow-2xl backdrop-blur">
              {hoveredEntity.kind === "INCIDENT" && (
                <div>
                  <div className="font-bold text-rose-400 flex items-center gap-1">
                    <Radio className="h-3.5 w-3.5" /> SỰ CỐ: {hoveredEntity.name}
                  </div>
                  <div className="text-[11px] text-muted-foreground mt-0.5">{hoveredEntity.address}</div>
                  <div className="mt-1 flex items-center gap-2 font-mono text-[10px]">
                    <span>Loại: <strong>{hoveredEntity.type}</strong></span>
                    <span>SpO2: <strong className="text-sky-400">{hoveredEntity.vitals?.spo2 ?? 91}%</strong></span>
                    <span>BPM: <strong className="text-rose-400">{hoveredEntity.vitals?.heartRate ?? 124}</strong></span>
                  </div>
                </div>
              )}

              {hoveredEntity.kind === "HERO" && (
                <div>
                  <div className="font-bold text-emerald-400 flex items-center gap-1">
                    <ShieldCheck className="h-3.5 w-3.5" /> {hoveredEntity.name}
                    <span className="rounded bg-emerald-500/20 px-1 py-0.2 text-[9px] text-emerald-300">
                      {hoveredEntity.statusLabel}
                    </span>
                  </div>
                  <div className="text-[10px] text-muted-foreground mt-0.5">📞 SĐT: {hoveredEntity.phone}</div>
                  <div className="mt-1 flex items-center gap-2 font-mono text-[10px]">
                    <span className="text-amber-400 font-bold">⭐ {hoveredEntity.trustScore}</span>
                    <span className="text-emerald-400">🏆 {hoveredEntity.rescuesCount} cứu hộ</span>
                    <span>🔋 {hoveredEntity.battery}%</span>
                  </div>
                  <div className="mt-1 text-[10px] text-sky-300">
                    Trang bị: {hoveredEntity.equipment?.[0]}
                  </div>
                </div>
              )}

              {hoveredEntity.kind === "HAVEN" && (
                <div>
                  <div className="font-bold text-sky-400 flex items-center gap-1">
                    <Building2 className="h-3.5 w-3.5" /> {hoveredEntity.name}
                  </div>
                  <div className="text-[11px] text-muted-foreground mt-0.5">{hoveredEntity.address}</div>
                  <div className="mt-1 text-[10px] text-sky-300">
                    Chuyên trách: {hoveredEntity.specialty}
                  </div>
                </div>
              )}

              {hoveredEntity.kind === "GEOFENCE" && (
                <div>
                  <div className="font-bold text-rose-400 flex items-center gap-1">
                    <Radio className="h-3.5 w-3.5 animate-pulse" /> VÙNG NGUY HIỂM: {hoveredEntity.name}
                  </div>
                  <div className="text-[11px] text-muted-foreground mt-0.5">{hoveredEntity.address}</div>
                  <div className="mt-1 flex items-center gap-2 font-mono text-[10px]">
                    <span>Bán kính: <strong>{hoveredEntity.radiusMeters}m</strong></span>
                    <span>Mức độ: <strong className="text-rose-400">{hoveredEntity.severity}</strong></span>
                  </div>
                  <div className="mt-1 text-[10px] text-sky-300">
                    👥 <strong>{hoveredEntity.activePeopleCount} người</strong> đang có mặt trong vùng
                  </div>
                  <div className="mt-0.5 text-[10px] italic text-muted-foreground">
                    "{hoveredEntity.description}"
                  </div>
                </div>
              )}
            </div>
          )}

          {/* 6. Render Dynamic Danger Geofence Zones */}
          {showGeofences &&
            geofences
              .filter((geo) => geo.status === "ACTIVE")
              .map((geo) => {
                const { x, y } = project(geo.center.lat, geo.center.lng);
                const rPx = Math.max(36, Math.min(160, Math.round((geo.radiusMeters / 1000) * 130)));
                const isCritical = geo.severity === "CRITICAL";

                return (
                  <div
                    key={geo.id}
                    onMouseEnter={() => setHoveredEntity({ ...geo, kind: "GEOFENCE" })}
                    onMouseLeave={() => setHoveredEntity(null)}
                    style={{
                      left: `${x}%`,
                      top: `${y}%`,
                      width: `${rPx * 2}px`,
                      height: `${rPx * 2}px`,
                    }}
                    className="absolute -translate-x-1/2 -translate-y-1/2 z-10 pointer-events-auto cursor-pointer rounded-full flex items-center justify-center transition-transform hover:scale-105"
                  >
                    <div
                      className={`absolute inset-0 rounded-full animate-ping opacity-20 ${
                        isCritical ? "bg-rose-500" : "bg-amber-500"
                      }`}
                    />
                    <div
                      className={`absolute inset-0 rounded-full border-2 border-dashed ${
                        isCritical
                          ? "border-rose-500/80 bg-rose-950/25 shadow-[0_0_25px_rgba(244,63,94,0.35)]"
                          : "border-amber-500/80 bg-amber-950/25 shadow-[0_0_25px_rgba(245,158,11,0.35)]"
                      }`}
                    />
                    <div className="relative z-10 flex flex-col items-center pointer-events-none">
                      <span
                        className={`rounded px-1.5 py-0.5 text-[9px] font-mono font-bold uppercase shadow backdrop-blur ${
                          isCritical ? "bg-rose-600/90 text-white" : "bg-amber-600/90 text-black"
                        }`}
                      >
                        ⚠️ {geo.name.slice(0, 16)}...
                      </span>
                      <span className="text-[9px] font-bold text-white/90 bg-black/70 px-1 rounded mt-0.5">
                        👥 {geo.activePeopleCount} người ({geo.radiusMeters}m)
                      </span>
                    </div>
                  </div>
                );
              })}
        </div>
      )}

      {/* Danger Geofence Setup Modal */}
      {showGeofenceModal && (
        <DangerGeofenceModal
          onClose={() => setShowGeofenceModal(false)}
          defaultCoordinates={{ lat: centerLat, lng: centerLng }}
        />
      )}
    </div>
  );
}
