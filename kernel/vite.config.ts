import { defineConfig } from 'vite';

export default defineConfig({
  base: './',
  publicDir: 'public',
  build: {
    outDir: 'dist-pack',
    emptyOutDir: true,
    sourcemap: false,
    target: 'es2020',
    assetsDir: 'assets',
  },
});
