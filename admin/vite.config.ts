import { defineConfig } from 'vite';
import react from '@vitejs/plugin-react';

// https://vite.dev/config/
export default defineConfig({
  plugins: [react()],
  // 本地跑是根路径，部署到 GitHub Pages 的项目页时用 VITE_BASE 覆盖成 /madassignment/
  base: process.env.VITE_BASE ?? '/',
  server: {
    port: 5173,
    proxy: { '/api/v1': 'http://127.0.0.1:8129' },
  },
});
