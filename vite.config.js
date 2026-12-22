import { defineConfig } from 'vite'
import react from '@vitejs/plugin-react'

// GitHub Pages serves this repository from a subpath; Vercel and local dev stay at root.
const base = process.env.GITHUB_ACTIONS ? '/saha-kort-rezervasyon/' : '/'

// https://vite.dev/config/
export default defineConfig({
  base,
  plugins: [react()],
})
