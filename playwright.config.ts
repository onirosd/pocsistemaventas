import { defineConfig } from '@playwright/test'

export default defineConfig({
  testDir: './tests/e2e',
  use: { baseURL: 'http://localhost:5173' },
  webServer: [
    { command: 'pnpm dev:reservas', url: 'http://localhost:5173', reuseExistingServer: true },
    { command: 'pnpm dev:ventas', url: 'http://localhost:5174', reuseExistingServer: true },
  ],
})
