// Minimal semantic-version helpers (MAJOR.MINOR.PATCH only, no pre-release tags).

const PATTERN = /^(\d{1,4})\.(\d{1,4})\.(\d{1,4})$/;

export function isValidVersion(v: string): boolean {
  return PATTERN.test(v);
}

/** Returns -1 if a < b, 0 if equal, 1 if a > b. Throws on invalid input. */
export function compareVersions(a: string, b: string): number {
  const pa = PATTERN.exec(a);
  const pb = PATTERN.exec(b);
  if (!pa || !pb) throw new Error(`Invalid version: ${!pa ? a : b}`);
  for (let i = 1; i <= 3; i++) {
    const d = Number(pa[i]) - Number(pb[i]);
    if (d !== 0) return d < 0 ? -1 : 1;
  }
  return 0;
}
