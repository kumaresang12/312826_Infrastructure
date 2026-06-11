/**
 * SSO identity management for healthstatus.
 *
 * Production: The ALB (Accenture ESO / Keycloak) authenticates every request
 * and injects x-amzn-oidc-data. The backend verifies the JWT and returns the
 * user identity from GET /api/auth/me.
 *
 * No tokens, no passwords, no localStorage. The ALB handles auth on every
 * request — the frontend only needs to know who the current user is.
 *
 * Local development: set LOCAL_DEV_AUTH_BYPASS=true on the backend; the
 * /api/auth/me endpoint returns a synthetic dev principal.
 */

import api from "./api";
import type { MeResponse } from "./types";

let _identity: MeResponse | null = null;
let _identityChecked = false;

/**
 * Fetch the current user identity from the backend.
 * Returns the MeResponse on success, null if unauthenticated.
 * Caches the result after the first successful call.
 */
export async function fetchIdentity(): Promise<MeResponse | null> {
  try {
    const me = await api.get<MeResponse>("/api/auth/me");
    _identity = me;
    _identityChecked = true;
    return me;
  } catch {
    _identity = null;
    _identityChecked = true;
    return null;
  }
}

export function isAuthenticated(): boolean {
  return _identity !== null;
}

/**
 * Returns true if the user has the "admin" app role.
 * Backed by Keycloak roles: sre-admin or sre-power-user grant admin.
 * sre-viewer (or no matching role) grants viewer — isAdmin() returns false.
 */
export function isAdmin(): boolean {
  return _identity?.role === "admin";
}

export function getRole(): string | null {
  return _identity?.role ?? null;
}

export function getDisplayName(): string | null {
  return _identity?.display_name ?? _identity?.email ?? _identity?.subject ?? null;
}

export function getEmail(): string | null {
  return _identity?.email ?? null;
}

export function getAuthSource(): string {
  return _identity?.auth_source ?? "none";
}

export function getIdentity(): MeResponse | null {
  return _identity;
}

export function hasChecked(): boolean {
  return _identityChecked;
}
