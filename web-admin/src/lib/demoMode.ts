import { useEffect, useState } from "react";

const STORAGE_KEY = "safesolo_admin_demo_mode";
const DEMO_MODE_EVENT = "safesolo:demo-mode-changed";

export function getDemoMode(): boolean {
  if (typeof window === "undefined") return false;
  try {
    return window.localStorage.getItem(STORAGE_KEY) === "true";
  } catch {
    return false;
  }
}

export function setDemoMode(enabled: boolean): void {
  if (typeof window === "undefined") return;
  try {
    window.localStorage.setItem(STORAGE_KEY, enabled ? "true" : "false");
  } catch {
    // ignore storage errors
  }
  window.dispatchEvent(new CustomEvent<boolean>(DEMO_MODE_EVENT, { detail: enabled }));
}

export function toggleDemoMode(): boolean {
  const next = !getDemoMode();
  setDemoMode(next);
  return next;
}

let keydownBound = false;

function ensureGlobalShortcut() {
  if (typeof window === "undefined" || keydownBound) return;
  keydownBound = true;
  window.addEventListener("keydown", (e: KeyboardEvent) => {
    if ((e.ctrlKey || e.metaKey) && e.shiftKey && e.key.toLowerCase() === "d") {
      e.preventDefault();
      toggleDemoMode();
    }
  });
}

/**
 * Hidden presentation/demo mode hook:
 * - Default is FALSE so the Web Admin behaves 100% like a clean production TOC.
 * - Press Ctrl+Shift+D anywhere (or tap the SafeSolo logo 5 times) to toggle.
 */
export function useDemoMode() {
  const [demoMode, setLocalDemoMode] = useState<boolean>(false);

  useEffect(() => {
    ensureGlobalShortcut();
    setLocalDemoMode(getDemoMode());

    const onCustomEvent = (e: Event) => {
      const detail = (e as CustomEvent<boolean>).detail;
      setLocalDemoMode(typeof detail === "boolean" ? detail : getDemoMode());
    };

    const onStorage = (e: StorageEvent) => {
      if (e.key === STORAGE_KEY) {
        setLocalDemoMode(e.newValue === "true");
      }
    };

    window.addEventListener(DEMO_MODE_EVENT, onCustomEvent);
    window.addEventListener("storage", onStorage);
    return () => {
      window.removeEventListener(DEMO_MODE_EVENT, onCustomEvent);
      window.removeEventListener("storage", onStorage);
    };
  }, []);

  return {
    demoMode,
    setDemoMode,
    toggleDemoMode,
  };
}
