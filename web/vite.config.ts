import { defineConfig } from 'vite'
import react from '@vitejs/plugin-react'
import tailwindcss from '@tailwindcss/vite'

// /api is served by the Node functions in api/ (the same ones Vercel runs). For local dev run `vercel dev` from MyUni-Dash.
// .NET API (backend/MyUni.API) is switched off for now; to use it again, restore the proxy below (http profile, port 5186).
export default defineConfig({
  plugins: [react(), tailwindcss()],
  server: {
    port: 5183,
    strictPort: true,
    // proxy: { '/api': 'http://localhost:5186' },
  },
})
