import type { Server } from 'node:http';
import type { Http2SecureServer } from 'node:http2';
import { deviceDirectory } from './server/devices.ts';
import { homedir } from 'node:os';
import { join } from 'node:path';
import { defineConfig, loadEnv } from 'vite';
import { attachRooms } from './server/rooms.ts';

const host = {
  host: '0.0.0.0',
  strictPort: true,
};
export default defineConfig(({ mode }) => {
  // These variables are intentionally not VITE_ variables: they exist only in
  // this Node process. Nothing from this object is serialized in the client.
  const env = loadEnv(mode, process.cwd(), ['CITYSCAPE_', 'GEMINI_']);
  function enableRooms(
    { httpServer }: { httpServer: Server | Http2SecureServer | null },
    kind: string,
  ) {
    if (!httpServer) return;
    const options = {
      // Never put private saves under the Vite project or public root.
      awayDirectory: join(homedir(), '.local', 'state', 'cityscape', kind),
      apiKey: env.GEMINI_API_KEY,
      model: env.GEMINI_MODEL,
      deviceDirectory,
      enabled: env.CITYSCAPE_ENABLE_GEMINI === '1' && !!env.GEMINI_API_KEY && !!env.GEMINI_MODEL,
    };
    const rooms = attachRooms(httpServer, options);
    httpServer.once('close', () => rooms.close());
  }
  return {
    plugins: [
      {
        name: 'cityscape-rooms',
        configureServer: (server) => enableRooms(server, 'dev'),
        configurePreviewServer: (server) => enableRooms(server, 'preview'),
      },
    ],
    server: { ...host, port: 5186 },
    preview: { ...host, port: 4186 },
    build: { rollupOptions: { output: { manualChunks: { three: ['three'] } } } },
  };
});
