import { defineConfig } from "vite";
import react from "@vitejs/plugin-react-swc";
import path from "path";

const SHARED_VENDOR = new Set([
  "react",
  "react-dom",
  "scheduler",
  "react-is",
  "prop-types",
  "@babel/runtime",
  "clsx",
  "lodash",
  "tiny-invariant",
  "eventemitter3",
  "dom-helpers",
  "react-transition-group",
  "fast-equals",
]);

// https://vitejs.dev/config/
export default defineConfig(({ mode }) => ({
  server: {
    host: "::",
    port: 8080,
    hmr: {
      overlay: false,
    },
  },
  plugins: [react()],
  resolve: {
    alias: {
      "@": path.resolve(__dirname, "./src"),
    },
    dedupe: [
      "react", 
      "react-dom", 
      "react/jsx-runtime",
      "@tanstack/react-query"
    ],
  },
  optimizeDeps: {
    include: ["@tanstack/react-query", "react", "react-dom", "@supabase/supabase-js"],
  },
  build: {
    rollupOptions: {
      output: {
        manualChunks(id) {
          // Unassigned shared deps get pulled into a library chunk, which the entry then loads.
          if (/commonjsHelpers|preload-helper/.test(id)) return "vendor";
          const pkg = id.match(/[\\/]node_modules[\\/]((?:@[^\\/]+[\\/])?[^\\/]+)/)?.[1].replace("\\", "/");
          if (!pkg) return;
          if (pkg === "exceljs") return "exceljs";
          if (pkg === "jspdf" || pkg === "jspdf-autotable") return "jspdf";
          if (pkg === "recharts") return "recharts";
          if (SHARED_VENDOR.has(pkg)) return "vendor";
        },
      },
    },
  },
}));
