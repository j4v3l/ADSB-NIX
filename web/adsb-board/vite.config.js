import { defineConfig } from "vite";
import tailwindcss from "@tailwindcss/vite";

const adsbdbProxyTarget = process.env.ADSB_BOARD_ADSBDB_PROXY || "http://127.0.0.1:30888";
const readsbProxyTarget = process.env.ADSB_BOARD_READSB_PROXY;

export default defineConfig({
  base: "./",
  plugins: [tailwindcss()],
  server: {
    proxy: {
      ...(adsbdbProxyTarget
        ? {
            "/adsbdb": {
              target: adsbdbProxyTarget,
              changeOrigin: true,
              rewrite: (path) => path.replace(/^\/adsbdb/, ""),
            },
          }
        : {}),
      ...(readsbProxyTarget
        ? {
            "/readsb": {
              target: readsbProxyTarget,
              changeOrigin: true,
              rewrite: (path) => path.replace(/^\/readsb/, ""),
            },
          }
        : {}),
    },
  },
});
