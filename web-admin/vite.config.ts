// @lovable.dev/vite-tanstack-config already includes the following — do NOT add them manually
// or the app will break with duplicate plugins:
//   - tanstackStart, viteReact, tailwindcss, tsConfigPaths, cloudflare (build-only),
//     componentTagger (dev-only), VITE_* env injection, @ path alias, React/TanStack dedupe,
//     error logger plugins, and sandbox detection (port/host/strictPort).
// You can pass additional config via defineConfig({ vite: { ... } }) if needed.
import { defineConfig } from "@lovable.dev/vite-tanstack-config";

const buildTarget = process.env.VITE_BUILD_TARGET || process.env.BUILD_TARGET || "";
const isStaticSpa = ["azure-spa", "aws-spa", "spa"].includes(buildTarget);
const isNodeServer = ["azure-node", "aws-node", "node"].includes(buildTarget);

// Redirect TanStack Start's bundled server entry to src/server.ts (our SSR error wrapper).
// @cloudflare/vite-plugin builds from this — wrangler.jsonc main alone is insufficient.
// When VITE_BUILD_TARGET=azure-spa, build static SPA (dist/client/index.html) for Azure Static Web Apps & Nginx.
export default defineConfig({
  cloudflare: isStaticSpa || isNodeServer ? false : undefined,
  tanstackStart: {
    server: { entry: "server" },
    ...(isStaticSpa
      ? {
        spa: {
          enabled: true,
          prerender: {
            outputPath: "/index",
          },
        },
      }
      : {}),
  },
  vite: {
    server: {
      port: 5173,
      host: true,
      proxy: {
        "/uploads": {
          target: "http://127.0.0.1:4000",
          changeOrigin: true,
        },
      },
    },
  },
});
