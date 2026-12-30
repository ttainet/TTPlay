import type {
  AccountSummary,
  AdminPrincipal,
  AuditLogRecord,
  BootstrapInfo,
  CacheStats,
  ClientLogDetail,
  ClientLogListResponse,
  CrashConfig,
  CrashEventDetail,
  CrashEventListResponse,
  CrashIssueListResponse,
  CrashSymbolRecord,
  DanmakuCacheStats,
  DanmakuProvider,
  ImageCacheSummary,
  InspectTableInfo,
  InviteCode,
  MetadataProvider,
  MusicCacheStats,
  MusicProvider,
  PlatformOverview,
  ServerLogEntry,
  ServerSettings,
  SubtitleCacheStats,
  SubtitleProvider,
} from '../types';

const TOKEN_STORAGE_KEY = 'media_library_admin_token';

export function getAdminToken(): string {
  return localStorage.getItem(TOKEN_STORAGE_KEY) || '';
}

export function setAdminToken(tok: string): void {
  if (tok) {
    localStorage.setItem(TOKEN_STORAGE_KEY, tok);
  } else {
    localStorage.removeItem(TOKEN_STORAGE_KEY);
  }
}

export function formatBytes(bytes: number): string {
  if (!bytes || bytes <= 0) return '0 B';
  if (bytes < 1024) return `${bytes} B`;
  if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(1)} KB`;
  if (bytes < 1024 * 1024 * 1024) return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
  return `${(bytes / (1024 * 1024 * 1024)).toFixed(2)} GB`;
}

export function formatDateTime(ms?: number): string {
  if (!ms || ms <= 0) return '-';
  const d = new Date(ms);
  const pad = (n: number) => String(n).padStart(2, '0');
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())} ${pad(d.getHours())}:${pad(d.getMinutes())}`;
}

export function formatRelativeTime(ms?: number): string {
  if (!ms || ms <= 0) return '-';
  const diffSec = Math.floor((Date.now() - ms) / 1000);
  if (diffSec < 0) return formatDateTime(ms);
  if (diffSec < 60) return '刚刚';
  const diffMin = Math.floor(diffSec / 60);
  if (diffMin < 60) return `${diffMin} 分钟前`;
  const diffHour = Math.floor(diffMin / 60);
  if (diffHour < 24) return `${diffHour} 小时前`;
  const diffDay = Math.floor(diffHour / 24);
  if (diffDay < 30) return `${diffDay} 天前`;
  return formatDateTime(ms);
}

export class ApiError extends Error {
  status: number;
  errorCode: string;
  constructor(status: number, errorCode: string, message: string) {
    super(message);
    this.status = status;
    this.errorCode = errorCode;
  }
}

async function request<T>(path: string, opts: RequestInit = {}): Promise<T> {
  const token = getAdminToken();
  const headers: Record<string, string> = {
    Accept: 'application/json',
    ...(opts.headers as Record<string, string> | undefined),
  };
  if (opts.body && !(opts.body instanceof FormData) && !headers['Content-Type']) {
    headers['Content-Type'] = 'application/json';
  }
  if (token) {
    headers['Authorization'] = `Bearer ${token}`;
  }
  const resp = await fetch(path, { ...opts, headers });
  const text = await resp.text();
  let json: Record<string, unknown> = {};
  try {
    json = text ? (JSON.parse(text) as Record<string, unknown>) : {};
  } catch {
    json = { message: text || `HTTP ${resp.status}` };
  }
  if (!resp.ok) {
    const code = typeof json.error === 'string' ? json.error : `http_${resp.status}`;
    const msg = typeof json.message === 'string' && json.message ? json.message : `请求失败 (${resp.status})`;
    throw new ApiError(resp.status, code, msg);
  }
  return json as T;
}

export interface DriveAppSettingsRecord {
  client_id: string; origin: string; fn_app: string; secret_set: boolean;
}
export const api = {
  driveApps: () => request<{ providers: Record<string, DriveAppSettingsRecord> }>('/api/admin/drive-apps'),
  saveDriveApp: (provider: string, settings: Pick<DriveAppSettingsRecord, 'client_id' | 'origin' | 'fn_app'> & { secret: string }) =>
    request<{ code: number }>(`/api/admin/drive-apps/${provider}`, { method: 'PUT', body: JSON.stringify(settings) }),
  bootstrap: () => request<BootstrapInfo>('/api/v1/public/bootstrap'),

  login: (username: string, password: string) =>
    request<{ access_token: string; admin: AdminPrincipal }>('/api/admin/auth/login', {
      method: 'POST',
      body: JSON.stringify({ username, password }),
    }),

  logout: () => request<{ code: number }>('/api/admin/auth/logout', { method: 'POST' }),

  me: () => request<{ admin: AdminPrincipal }>('/api/admin/auth/me'),

  changePassword: (old_password: string, new_password: string, new_username?: string) =>
    request<{ code: number }>('/api/admin/auth/change-password', {
      method: 'POST',
      body: JSON.stringify({ old_password, new_password, new_username: new_username || undefined }),
    }),

  overview: () =>
    request<{ overview: PlatformOverview; cache_stats?: CacheStats }>(
      '/api/admin/overview'
    ),

  listAccounts: (params: { q?: string; status?: string; limit?: number; offset?: number } = {}) => {
    const sp = new URLSearchParams();
    if (params.q) sp.set('q', params.q);
    if (params.status) sp.set('status', params.status);
    if (params.limit) sp.set('limit', String(params.limit));
    if (params.offset) sp.set('offset', String(params.offset));
    const qs = sp.toString();
    return request<{ accounts: AccountSummary[]; total: number }>(`/api/admin/accounts${qs ? `?${qs}` : ''}`);
  },

  createAccount: (payload: { username: string; password: string; email?: string }) =>
    request<{ account: AccountSummary }>('/api/admin/accounts', {
      method: 'POST',
      body: JSON.stringify(payload),
    }),

  setAccountStatus: (id: string, status: 'active' | 'disabled') =>
    request<{ code: number }>(`/api/admin/accounts/${encodeURIComponent(id)}/status`, {
      method: 'POST',
      body: JSON.stringify({ status }),
    }),

  resetAccountPassword: (id: string, new_password: string) =>
    request<{ code: number }>(`/api/admin/accounts/${encodeURIComponent(id)}/reset-password`, {
      method: 'POST',
      body: JSON.stringify({ new_password }),
    }),

  forceLogoutAccount: (id: string) =>
    request<{ code: number }>(`/api/admin/accounts/${encodeURIComponent(id)}/force-logout`, {
      method: 'POST',
    }),

  scheduleDeleteAccount: (id: string) =>
    request<{ code: number }>(`/api/admin/accounts/${encodeURIComponent(id)}`, { method: 'DELETE' }),

  restoreAccount: (id: string) =>
    request<{ code: number }>(`/api/admin/accounts/${encodeURIComponent(id)}/restore`, { method: 'POST' }),

  updateQuotas: (id: string, payload: { max_sources?: number; max_files?: number; max_sidecar_bytes?: number }) =>
    request<{ code: number }>(`/api/admin/accounts/${encodeURIComponent(id)}/quotas`, {
      method: 'PATCH',
      body: JSON.stringify(payload),
    }),

  listInvites: () => request<{ invites: InviteCode[] }>('/api/admin/invites'),

  createInvite: (payload: { max_uses?: number; expires_at?: number; note?: string }) =>
    request<{ invite: InviteCode }>('/api/admin/invites', {
      method: 'POST',
      body: JSON.stringify(payload),
    }),

  revokeInvite: (code: string) =>
    request<{ code: number }>(`/api/admin/invites/${encodeURIComponent(code)}`, { method: 'DELETE' }),

  getSettings: () => request<{ settings: ServerSettings }>('/api/admin/settings'),

  updateSettings: (patch: Record<string, unknown>) =>
    request<{ settings: ServerSettings }>('/api/admin/settings', {
      method: 'PATCH',
      body: JSON.stringify(patch),
    }),

  testTmdb: (payload: { tmdb_api_key?: string; tmdb_api_base?: string; metadata_proxy?: string }) =>
    request<{ ok: boolean; latency_ms: number }>('/api/admin/settings/test-tmdb', {
      method: 'POST',
      body: JSON.stringify(payload),
    }),

  testProvider: (payload: {
    provider: MetadataProvider | SubtitleProvider | DanmakuProvider | MusicProvider;
    api_key?: string;
    pin?: string;
    token?: string;
    cookie?: string;
    api_base?: string;
    metadata_proxy?: string;
  }) =>
    request<{ ok: boolean; latency_ms: number; message?: string }>('/api/admin/settings/test-provider', {
      method: 'POST',
      body: JSON.stringify(payload),
    }),

  clearMetaCache: (scope = 'all') =>
    request<{ deleted: number; cache_stats: CacheStats }>('/api/admin/settings/clear-cache', {
      method: 'POST',
      body: JSON.stringify({ scope }),
    }),

  danmakuStats: () => request<{ stats: DanmakuCacheStats }>('/api/admin/danmaku/stats'),

  clearDanmakuCache: (scope: 'all' | 'search' | 'comments' = 'all') =>
    request<{ deleted: number; stats: DanmakuCacheStats }>('/api/admin/danmaku/clear-cache', {
      method: 'POST',
      body: JSON.stringify({ scope }),
    }),

  subtitleStats: () => request<{ stats: SubtitleCacheStats }>('/api/admin/subtitles/stats'),

  clearSubtitleCache: (scope: 'all' | 'search' | 'files' = 'all') =>
    request<{ deleted: number; stats: SubtitleCacheStats }>('/api/admin/subtitles/clear-cache', {
      method: 'POST',
      body: JSON.stringify({ scope }),
    }),

  musicStats: () => request<{ stats: MusicCacheStats }>('/api/admin/music/stats'),

  clearMusicCache: (scope: 'all' | 'artists' | 'albums' | 'identify' | 'search' | 'lyrics' = 'all') =>
    request<{ deleted: number; stats: MusicCacheStats }>('/api/admin/music/clear-cache', {
      method: 'POST',
      body: JSON.stringify({ scope }),
    }),

  listMetadataTables: (signal?: AbortSignal) =>
    request<{
      tables: InspectTableInfo[];
      image_cache: ImageCacheSummary;
      danmaku_cache?: ImageCacheSummary;
      subtitle_cache?: ImageCacheSummary;
    }>('/api/admin/metadata/tables', { signal }),

  queryMetadataTable: (table: string, q = '', limit = 50, offset = 0, signal?: AbortSignal) => {
    const sp = new URLSearchParams({ view: 'summary', limit: String(limit), offset: String(offset) });
    if (q) sp.set('q', q);
    return request<{ table: InspectTableInfo; total: number; rows: Record<string, unknown>[] }>(
      `/api/admin/metadata/tables/${encodeURIComponent(table)}?${sp.toString()}`, { signal }
    );
  },

  getMetadataJson: (table: string, pk: Record<string, string>, column: string, signal: AbortSignal) =>
    request<{ value: string | null }>(
      `/api/admin/metadata/tables/${encodeURIComponent(table)}/row?${new URLSearchParams({ ...pk, column })}`, { signal }
    ),

  deleteMetadataRow: (table: string, pk: Record<string, string>) =>
    request<{ deleted: number }>(`/api/admin/metadata/tables/${encodeURIComponent(table)}/row`, {
      method: 'DELETE',
      body: JSON.stringify({ pk }),
    }),

  getLogs: (params: { after_seq?: number; limit?: number; level?: string; component?: string; q?: string } = {}) => {
    const sp = new URLSearchParams();
    if (params.after_seq) sp.set('after_seq', String(params.after_seq));
    if (params.limit) sp.set('limit', String(params.limit));
    if (params.level) sp.set('level', params.level);
    if (params.component) sp.set('component', params.component);
    if (params.q) sp.set('q', params.q);
    return request<{ entries: ServerLogEntry[]; latest_seq: number; log_file_path: string; file_size_bytes: number }>(
      `/api/admin/logs?${sp.toString()}`
    );
  },

  clearLogs: (truncate_file = false) =>
    request<{ ok: boolean }>('/api/admin/logs/clear', {
      method: 'POST',
      body: JSON.stringify({ truncate_file }),
    }),

  downloadLogsBlob: async () => {
    const token = getAdminToken();
    const resp = await fetch('/api/admin/logs/download', {
      headers: token ? { Authorization: `Bearer ${token}` } : {},
    });
    if (!resp.ok) throw new Error(`下载失败 (${resp.status})`);
    return resp.blob();
  },

  listClientLogs: (
    params: {
      device?: string;
      platform?: string;
      is_tv?: boolean;
      date_from?: string;
      date_to?: string;
      tz_offset?: number;
      q?: string;
      limit?: number;
      offset?: number;
    } = {}
  ) => {
    const sp = new URLSearchParams();
    if (params.device) sp.set('device', params.device);
    if (params.platform) sp.set('platform', params.platform);
    if (params.is_tv !== undefined) sp.set('is_tv', String(params.is_tv));
    if (params.date_from) sp.set('date_from', params.date_from);
    if (params.date_to) sp.set('date_to', params.date_to);
    if (params.tz_offset !== undefined) sp.set('tz_offset', String(params.tz_offset));
    if (params.q) sp.set('q', params.q);
    if (params.limit) sp.set('limit', String(params.limit));
    if (params.offset) sp.set('offset', String(params.offset));
    const qs = sp.toString();
    return request<ClientLogListResponse>(`/api/admin/client-logs${qs ? `?${qs}` : ''}`);
  },

  getClientLog: (id: string) =>
    request<{ log: ClientLogDetail }>(`/api/admin/client-logs/${encodeURIComponent(id)}`),

  downloadClientLogBlob: async (id: string) => {
    const token = getAdminToken();
    const resp = await fetch(`/api/admin/client-logs/${encodeURIComponent(id)}/download`, {
      headers: token ? { Authorization: `Bearer ${token}` } : {},
    });
    if (!resp.ok) throw new Error(`下载失败 (${resp.status})`);
    return resp.blob();
  },

  deleteClientLog: (id: string) =>
    request<{ ok: boolean }>(`/api/admin/client-logs/${encodeURIComponent(id)}`, { method: 'DELETE' }),

  pruneClientLogs: (payload: { older_than_days?: number; device?: string; all?: boolean }) =>
    request<{ deleted: number }>('/api/admin/client-logs/prune', {
      method: 'POST',
      body: JSON.stringify(payload),
    }),

  listAuditLogs: (params: { actor_type?: string; action?: string; limit?: number; offset?: number } = {}) => {
    const sp = new URLSearchParams();
    if (params.actor_type) sp.set('actor_type', params.actor_type);
    if (params.action) sp.set('action', params.action);
    if (params.limit) sp.set('limit', String(params.limit));
    if (params.offset) sp.set('offset', String(params.offset));
    return request<{ logs: AuditLogRecord[]; total: number }>(`/api/admin/audit-logs?${sp.toString()}`);
  },

  getCrashConfig: (reveal = false) =>
    request<{ config: CrashConfig }>(`/api/admin/crashes/config${reveal ? '?reveal=1' : ''}`),

  rotateCrashKeys: (target: 'ingest' | 'symbol' | 'both' = 'both') =>
    request<{ config: CrashConfig }>('/api/admin/crashes/rotate-keys', {
      method: 'POST',
      body: JSON.stringify({ target }),
    }),

  listCrashIssues: (
    params: {
      platform?: string;
      is_tv?: boolean;
      is_native?: boolean;
      release?: string;
      level?: string;
      date_from?: string;
      date_to?: string;
      tz_offset?: number;
      q?: string;
      limit?: number;
      offset?: number;
    } = {}
  ) => {
    const sp = new URLSearchParams();
    if (params.platform) sp.set('platform', params.platform);
    if (params.is_tv !== undefined) sp.set('is_tv', String(params.is_tv));
    if (params.is_native !== undefined) sp.set('is_native', String(params.is_native));
    if (params.release) sp.set('release', params.release);
    if (params.level) sp.set('level', params.level);
    if (params.date_from) sp.set('date_from', params.date_from);
    if (params.date_to) sp.set('date_to', params.date_to);
    if (params.tz_offset !== undefined) sp.set('tz_offset', String(params.tz_offset));
    if (params.q) sp.set('q', params.q);
    if (params.limit) sp.set('limit', String(params.limit));
    if (params.offset) sp.set('offset', String(params.offset));
    const qs = sp.toString();
    return request<CrashIssueListResponse>(`/api/admin/crashes/issues${qs ? `?${qs}` : ''}`);
  },

  listCrashEvents: (
    params: {
      platform?: string;
      is_tv?: boolean;
      is_native?: boolean;
      release?: string;
      level?: string;
      fingerprint?: string;
      date_from?: string;
      date_to?: string;
      tz_offset?: number;
      q?: string;
      limit?: number;
      offset?: number;
    } = {}
  ) => {
    const sp = new URLSearchParams();
    if (params.platform) sp.set('platform', params.platform);
    if (params.is_tv !== undefined) sp.set('is_tv', String(params.is_tv));
    if (params.is_native !== undefined) sp.set('is_native', String(params.is_native));
    if (params.release) sp.set('release', params.release);
    if (params.level) sp.set('level', params.level);
    if (params.fingerprint) sp.set('fingerprint', params.fingerprint);
    if (params.date_from) sp.set('date_from', params.date_from);
    if (params.date_to) sp.set('date_to', params.date_to);
    if (params.tz_offset !== undefined) sp.set('tz_offset', String(params.tz_offset));
    if (params.q) sp.set('q', params.q);
    if (params.limit) sp.set('limit', String(params.limit));
    if (params.offset) sp.set('offset', String(params.offset));
    const qs = sp.toString();
    return request<CrashEventListResponse>(`/api/admin/crashes${qs ? `?${qs}` : ''}`);
  },

  getCrashEvent: (id: string) =>
    request<{ event: CrashEventDetail }>(`/api/admin/crashes/${encodeURIComponent(id)}`),

  resymbolicateCrashEvent: (id: string) =>
    request<{ event: CrashEventDetail }>(`/api/admin/crashes/${encodeURIComponent(id)}/resymbolicate`, {
      method: 'POST',
    }),

  deleteCrashEvent: (id: string) =>
    request<{ ok: boolean }>(`/api/admin/crashes/${encodeURIComponent(id)}`, { method: 'DELETE' }),

  deleteCrashIssue: (fingerprint: string) =>
    request<{ deleted: number }>(`/api/admin/crashes/issues/${encodeURIComponent(fingerprint)}`, {
      method: 'DELETE',
    }),

  pruneCrashes: (payload: { older_than_days?: number; release?: string; fingerprint?: string; all?: boolean }) =>
    request<{ deleted: number }>('/api/admin/crashes/prune', {
      method: 'POST',
      body: JSON.stringify(payload),
    }),

  listCrashSymbols: (release?: string) => {
    const qs = release ? `?release=${encodeURIComponent(release)}` : '';
    return request<{ items: CrashSymbolRecord[] }>(`/api/admin/crash-symbols${qs}`);
  },

  uploadCrashSymbol: (formData: FormData) =>
    request<{ symbol: CrashSymbolRecord; resymbolicated: number }>('/api/admin/crash-symbols', {
      method: 'POST',
      body: formData,
    }),

  deleteCrashSymbol: (id: string) =>
    request<{ ok: boolean }>(`/api/admin/crash-symbols/${encodeURIComponent(id)}`, { method: 'DELETE' }),
};
