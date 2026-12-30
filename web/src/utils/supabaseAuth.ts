import { DEFAULT_SUPABASE_URL, DEFAULT_SUPABASE_ANON_KEY } from './supabaseTableMateSync';

export interface SupabaseAuthUser {
  id: string;
  email: string;
}

export interface SupabaseAuthSession {
  accessToken: string;
  refreshToken: string;
  expiresAt: number; // Unix timestamp in seconds
  user: SupabaseAuthUser;
}

const AUTH_STORAGE_KEY = 'tablemate_supabase_auth_v1';

export function getStoredAuthSession(): SupabaseAuthSession | null {
  try {
    const raw = localStorage.getItem(AUTH_STORAGE_KEY);
    if (!raw) return null;
    const parsed = JSON.parse(raw) as SupabaseAuthSession;
    if (!parsed?.accessToken || !parsed?.user?.id) return null;
    return parsed;
  } catch {
    return null;
  }
}

export function saveAuthSession(session: SupabaseAuthSession | null): void {
  try {
    if (!session) {
      localStorage.removeItem(AUTH_STORAGE_KEY);
    } else {
      localStorage.setItem(AUTH_STORAGE_KEY, JSON.stringify(session));
    }
  } catch {
    // Ignore storage quota / private mode errors
  }
}

function normalizeUrl(url?: string): string {
  return (url || DEFAULT_SUPABASE_URL).replace(/\/+$/, '');
}

function normalizeKey(key?: string): string {
  return (key || DEFAULT_SUPABASE_ANON_KEY).trim();
}

function parseAuthError(data: any, fallback: string): string {
  return (
    data?.msg ||
    data?.error_description ||
    data?.message ||
    data?.error ||
    fallback
  );
}

function buildSessionFromResponse(data: any): SupabaseAuthSession | null {
  const accessToken = data?.access_token;
  const refreshToken = data?.refresh_token;
  const user = data?.user;
  if (!accessToken || !user?.id) return null;
  const expiresIn = typeof data?.expires_in === 'number' ? data.expires_in : 3600;
  const expiresAt =
    typeof data?.expires_at === 'number'
      ? data.expires_at
      : Math.floor(Date.now() / 1000) + expiresIn;

  return {
    accessToken,
    refreshToken: refreshToken || '',
    expiresAt,
    user: {
      id: user.id,
      email: user.email || ''
    }
  };
}

export async function signInWithEmail(
  email: string,
  password: string,
  supabaseUrl?: string,
  supabaseAnonKey?: string
): Promise<SupabaseAuthSession> {
  const cleanUrl = normalizeUrl(supabaseUrl);
  const cleanKey = normalizeKey(supabaseAnonKey);

  const res = await fetch(`${cleanUrl}/auth/v1/token?grant_type=password`, {
    method: 'POST',
    headers: {
      apikey: cleanKey,
      'Content-Type': 'application/json'
    },
    body: JSON.stringify({
      email: email.trim().toLowerCase(),
      password
    })
  });

  const data = await res.json().catch(() => ({}));
  if (!res.ok) {
    throw new Error(parseAuthError(data, `Sign-in failed (${res.status})`));
  }

  const session = buildSessionFromResponse(data);
  if (!session) {
    throw new Error('Sign-in succeeded, but no session token was returned.');
  }

  saveAuthSession(session);
  return session;
}

export interface SignUpResult {
  session: SupabaseAuthSession | null;
  needsEmailConfirmation: boolean;
  email: string;
}

export async function signUpWithEmail(
  email: string,
  password: string,
  supabaseUrl?: string,
  supabaseAnonKey?: string
): Promise<SignUpResult> {
  const cleanUrl = normalizeUrl(supabaseUrl);
  const cleanKey = normalizeKey(supabaseAnonKey);
  const cleanEmail = email.trim().toLowerCase();

  const res = await fetch(`${cleanUrl}/auth/v1/signup`, {
    method: 'POST',
    headers: {
      apikey: cleanKey,
      'Content-Type': 'application/json'
    },
    body: JSON.stringify({
      email: cleanEmail,
      password
    })
  });

  const data = await res.json().catch(() => ({}));
  if (!res.ok) {
    throw new Error(parseAuthError(data, `Account creation failed (${res.status})`));
  }

  const session = buildSessionFromResponse(data);
  if (session) {
    saveAuthSession(session);
    return { session, needsEmailConfirmation: false, email: cleanEmail };
  }

  // Supabase may require email confirmation before issuing an active session
  return { session: null, needsEmailConfirmation: true, email: cleanEmail };
}

export async function refreshAuthSession(
  current: SupabaseAuthSession,
  supabaseUrl?: string,
  supabaseAnonKey?: string
): Promise<SupabaseAuthSession | null> {
  if (!current.refreshToken) return null;
  const cleanUrl = normalizeUrl(supabaseUrl);
  const cleanKey = normalizeKey(supabaseAnonKey);

  try {
    const res = await fetch(`${cleanUrl}/auth/v1/token?grant_type=refresh_token`, {
      method: 'POST',
      headers: {
        apikey: cleanKey,
        'Content-Type': 'application/json'
      },
      body: JSON.stringify({
        refresh_token: current.refreshToken
      })
    });

    if (!res.ok) {
      if (res.status === 400 || res.status === 401) {
        saveAuthSession(null);
      }
      return null;
    }

    const data = await res.json().catch(() => ({}));
    const refreshed = buildSessionFromResponse(data);
    if (refreshed) {
      saveAuthSession(refreshed);
      return refreshed;
    }
    return null;
  } catch {
    return current; // Keep cached session while offline
  }
}

/**
 * Returns a valid (auto-refreshed if expiring within 60s) Supabase auth session,
 * or null if the user is signed out (local-only mode).
 */
export async function getValidAuthSession(
  supabaseUrl?: string,
  supabaseAnonKey?: string
): Promise<SupabaseAuthSession | null> {
  const stored = getStoredAuthSession();
  if (!stored) return null;

  const nowSec = Math.floor(Date.now() / 1000);
  if (stored.expiresAt - nowSec > 60) {
    return stored;
  }

  const refreshed = await refreshAuthSession(stored, supabaseUrl, supabaseAnonKey);
  return refreshed;
}

export async function signOutFromSupabase(
  supabaseUrl?: string,
  supabaseAnonKey?: string
): Promise<void> {
  const stored = getStoredAuthSession();
  saveAuthSession(null);

  if (!stored?.accessToken) return;
  const cleanUrl = normalizeUrl(supabaseUrl);
  const cleanKey = normalizeKey(supabaseAnonKey);

  try {
    await fetch(`${cleanUrl}/auth/v1/logout`, {
      method: 'POST',
      headers: {
        apikey: cleanKey,
        Authorization: `Bearer ${stored.accessToken}`
      }
    });
  } catch {
    // Ignore network failures on logout
  }
}
