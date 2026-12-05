// Version management: compatibility checks and changelog (parsed from CHANGELOG.md,
// so the changelog only lives in one place).

import { existsSync, readFileSync } from "node:fs";
import type { SystemInfo } from "../config/games.ts";
import { compareVersions, isValidVersion } from "./semver.ts";

export interface ChangelogEntry {
  version: string;
  date: string | null;
  changes: string[];
}

export interface VersionInfo {
  current: string;
  minimumSupported: string;
  status: SystemInfo["status"];
  client?: { version: string; compatible: boolean; updateAvailable: boolean };
  changelog: ChangelogEntry[];
}

/** Parses "## [1.0.0] - 2026-12-05" sections with "- item" bullet lines. */
export function parseChangelog(markdown: string): ChangelogEntry[] {
  const entries: ChangelogEntry[] = [];
  let current: ChangelogEntry | null = null;
  for (const line of markdown.split(/\r?\n/)) {
    const head = /^##\s+\[?(\d+\.\d+\.\d+)\]?(?:\s*-\s*(\S+))?/.exec(line);
    if (head) {
      current = { version: head[1], date: head[2] ?? null, changes: [] };
      entries.push(current);
      continue;
    }
    const item = /^\s*[-*]\s+(.+)$/.exec(line);
    if (current && item) current.changes.push(item[1].trim());
  }
  return entries;
}

export function loadChangelog(path: string): ChangelogEntry[] {
  return existsSync(path) ? parseChangelog(readFileSync(path, "utf8")) : [];
}

export function isCompatible(system: SystemInfo, clientVersion: string): boolean {
  return isValidVersion(clientVersion) && compareVersions(clientVersion, system.minimumSupportedVersion) >= 0;
}

export function versionInfo(system: SystemInfo, changelog: ChangelogEntry[], clientVersion?: string): VersionInfo {
  const info: VersionInfo = {
    current: system.version,
    minimumSupported: system.minimumSupportedVersion,
    status: system.status,
    changelog: changelog.slice(0, 5),
  };
  if (clientVersion !== undefined) {
    info.client = {
      version: clientVersion,
      compatible: isCompatible(system, clientVersion),
      updateAvailable: compareVersions(clientVersion, system.version) < 0,
    };
  }
  return info;
}
