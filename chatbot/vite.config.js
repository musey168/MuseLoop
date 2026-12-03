import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";
const api = process.env.LOOPFORGE_API || "http://127.0.0.1:8080";
export default defineConfig({
  base: "/chatbot/",
  plugins: [react()],
  build: {
    outDir: "../web/native-chat", emptyOutDir: true,
    rollupOptions: {
      input: {
        main: new URL("./index.html", import.meta.url).pathname,
        "prompt-editor": new URL("./src/prompt-editor-entry.jsx", import.meta.url).pathname,
      },
      output: { entryFileNames: (chunk) => chunk.name === "prompt-editor" ? "prompt-editor.js" : "assets/[name]-[hash].js" },
    },
  },
  server: {
    port: 18769,
    proxy: {
      "/api": api,
      "/boot.js": api,
      "/i18n.js": api,
      "/i18n-en.js": api,
      "/mcp": api,
    },
  },
});
