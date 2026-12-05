import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";
import tailwindcss from "@tailwindcss/vite";
import { VitePWA } from "vite-plugin-pwa";
import path from "path";

export default defineConfig({
  plugins: [
    react(),
    tailwindcss(),
    VitePWA({
      registerType: "autoUpdate",
      includeAssets: ["favicon.ico", "favicon-32x32.png", "apple-touch-icon.png"],
      manifest: {
        name: "BuoyCast",
        short_name: "BuoyCast",
        description: "WaterRower workout dashboard",
        theme_color: "#0e141d",
        background_color: "#0e141d",
        display: "standalone",
        orientation: "portrait",
        icons: [
          {
            src: "pwa-192x192.png",
            sizes: "192x192",
            type: "image/png",
          },
          {
            src: "pwa-512x512.png",
            sizes: "512x512",
            type: "image/png",
          },
          {
            src: "pwa-512x512.png",
            sizes: "512x512",
            type: "image/png",
            purpose: "any maskable",
          },
        ],
      },
      workbox: {
        globPatterns: ["**/*.{js,css,html,ico,png,svg}"],
      },
    }),
  ],
  build: {
    rollupOptions: {
      output: {
        manualChunks: {
          "vendor-react": ["react", "react-dom"],
          "vendor-recharts": ["recharts"],
          "vendor-lucide": ["lucide-react"],
        },
      },
    },
  },
  resolve: {
    alias: {
      "@": path.resolve(__dirname, "./src"),
    },
  },
  server: {
    // Keep the browser's Host header (changeOrigin: false) so the backend's
    // cross-site guard sees Origin and Host agree (src/web/guard.py).
    proxy: {
      "/api": { target: "http://localhost:8080", changeOrigin: false },
      "/ws": {
        target: "ws://localhost:8080",
        ws: true,
        changeOrigin: false,
      },
    },
  },
});
