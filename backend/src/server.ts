// Entry point: npm start  (stop with Ctrl+C)

import { createApp } from "./app.ts";
import { bootstrap } from "./bootstrap.ts";
import { createLogger } from "./logging/logger.ts";

let runtime;
try {
  runtime = bootstrap((e) => console.error("[config] reload failed, keeping previous config:", (e as Error).message));
} catch (err) {
  console.error("\n[Encryptix] Cannot start: " + (err as Error).message + "\n");
  process.exit(1);
}

const { env, db, publicDir, games, changelog } = runtime;
const logger = createLogger({ level: env.logLevel, file: env.logFile });
const { server } = createApp({ env, db, publicDir, games, changelog, logger });

const cfg = games();
for (const g of cfg.games) {
  if (g.universeId === 0) logger.warn(`game "${g.name}" has UniverseId 0 - set the real UniverseId in roblox/src/server/Games.lua`);
}

server.on("error", (err: NodeJS.ErrnoException) => {
  logger.error(err.code === "EADDRINUSE" ? `port ${env.port} is already in use` : "server error", { error: err });
  process.exit(1);
});

server.listen(env.port, env.host, () => {
  logger.info("Encryptix backend started", {
    url: `http://${env.host}:${env.port}`,
    environment: env.environment,
    version: cfg.system.version,
    games: cfg.games.map((g) => `${g.name} (${g.universeId})`),
    panel: env.panelEnabled ? `http://${env.host}:${env.port}/` : "disabled",
  });
});

let stopping = false;
function shutdown(signal: string): void {
  if (stopping) return;
  stopping = true;
  logger.info("shutting down", { signal });
  server.close(() => {
    db.close();
    logger.info("stopped");
    process.exit(0);
  });
  server.closeAllConnections();
  setTimeout(() => process.exit(0), 3000).unref();
}
process.on("SIGINT", () => shutdown("SIGINT"));
process.on("SIGTERM", () => shutdown("SIGTERM"));
