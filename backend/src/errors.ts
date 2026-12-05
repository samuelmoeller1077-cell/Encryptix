// Every error the API can return. The Roblox server maps these codes to
// player-facing messages (roblox/src/shared/Messages.lua), so codes must stay stable.

export const ErrorCode = {
  INVALID_REQUEST: "INVALID_REQUEST",
  UNAUTHORIZED: "UNAUTHORIZED",
  NOT_FOUND: "NOT_FOUND",
  PAYLOAD_TOO_LARGE: "PAYLOAD_TOO_LARGE",
  RATE_LIMITED: "RATE_LIMITED",
  INVALID_KEY: "INVALID_KEY",
  KEY_EXPIRED: "KEY_EXPIRED",
  KEY_REVOKED: "KEY_REVOKED",
  DEV_KEY_IN_PRODUCTION: "DEV_KEY_IN_PRODUCTION",
  ENVIRONMENT_MISMATCH: "ENVIRONMENT_MISMATCH",
  WRONG_UNIVERSE: "WRONG_UNIVERSE",
  GAME_DISABLED: "GAME_DISABLED",
  OUTDATED_VERSION: "OUTDATED_VERSION",
  SERVICE_UNAVAILABLE: "SERVICE_UNAVAILABLE",
  INTERNAL_ERROR: "INTERNAL_ERROR",
} as const;

export type ErrorCode = (typeof ErrorCode)[keyof typeof ErrorCode];

const STATUS: Record<ErrorCode, number> = {
  INVALID_REQUEST: 400,
  UNAUTHORIZED: 401,
  NOT_FOUND: 404,
  PAYLOAD_TOO_LARGE: 413,
  RATE_LIMITED: 429,
  INVALID_KEY: 403,
  KEY_EXPIRED: 403,
  KEY_REVOKED: 403,
  DEV_KEY_IN_PRODUCTION: 403,
  ENVIRONMENT_MISMATCH: 403,
  WRONG_UNIVERSE: 403,
  GAME_DISABLED: 403,
  OUTDATED_VERSION: 426,
  SERVICE_UNAVAILABLE: 503,
  INTERNAL_ERROR: 500,
};

const DEFAULT_MESSAGE: Record<ErrorCode, string> = {
  INVALID_REQUEST: "The request is invalid.",
  UNAUTHORIZED: "Missing or invalid API key.",
  NOT_FOUND: "Not found.",
  PAYLOAD_TOO_LARGE: "The request body is too large.",
  RATE_LIMITED: "Too many requests. Try again later.",
  INVALID_KEY: "The license key is invalid.",
  KEY_EXPIRED: "The license key has expired.",
  KEY_REVOKED: "The license key has been revoked.",
  DEV_KEY_IN_PRODUCTION: "Development keys do not work in production.",
  ENVIRONMENT_MISMATCH: "The license key is not valid for this environment.",
  WRONG_UNIVERSE: "The license is not valid for this experience.",
  GAME_DISABLED: "Licensing is disabled for this experience.",
  OUTDATED_VERSION: "This Encryptix version is no longer supported.",
  SERVICE_UNAVAILABLE: "The service is temporarily unavailable.",
  INTERNAL_ERROR: "Internal server error.",
};

export class AppError extends Error {
  readonly code: ErrorCode;
  readonly status: number;
  readonly details?: Record<string, unknown>;

  constructor(code: ErrorCode, message?: string, details?: Record<string, unknown>) {
    super(message ?? DEFAULT_MESSAGE[code]);
    this.code = code;
    this.status = STATUS[code];
    this.details = details;
  }
}

export function statusFor(code: ErrorCode): number {
  return STATUS[code];
}
