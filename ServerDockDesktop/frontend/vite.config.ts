import { defineConfig } from 'vite'
import { readFileSync } from 'node:fs'

export default defineConfig({
  plugins: [
    {
      name: 'serverdock-icon',
      generateBundle() {
        this.emitFile({
          type: 'asset',
          fileName: 'icon.png',
          source: readFileSync(new URL('../../docs/media/icon.png', import.meta.url)),
        })
      },
    },
  ],
  build: {
    target: ['chrome112', 'safari16.4'],
    rolldownOptions: {
      external: ['/wails/runtime.js'],
      onwarn(warning, warn) {
        // All components run in the local WebView. React Server Component directives do not apply here.
        if (warning.code === 'MODULE_LEVEL_DIRECTIVE' && warning.message.includes('use client')) return
        warn(warning)
      },
    },
  },
})
