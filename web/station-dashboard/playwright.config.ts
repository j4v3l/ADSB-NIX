import { defineConfig } from '@playwright/test';
import { existsSync } from 'node:fs';

const servers = ['demo', 'project'].map((mode, i) => {
  const port = 4194 + i;
  return {
    command: 'node tests/serve.mjs ' + mode,
    url: 'http://127.0.0.1:' + port + '/dashboard/',
    env: { PORT: String(port) },
    gracefulShutdown: { signal: 'SIGTERM' as const, timeout: 3000 },
  };
});
export default defineConfig({
  testDir: './tests',
  workers: 1,
  webServer: servers,
  use: {
    baseURL: servers[0].url,
    launchOptions: {
      executablePath:
        process.env.CHROMIUM_PATH ||
        (existsSync('/usr/bin/chromium') ? '/usr/bin/chromium' : undefined),
    },
  },
});
