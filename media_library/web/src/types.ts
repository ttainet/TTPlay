export type AccentTheme = 'glacier' | 'neutral' | 'ember' | 'plum';
export type MetadataProvider = 'tmdb' | 'bangumi' | 'douban' | 'anilist' | 'imdb' | 'tvdb';
export type SubtitleProvider = 'xunlei' | 'assrt' | 'subdl' | 'opensubtitles';
export type DanmakuProvider = 'danmu_api';
export type MusicProvider = 'itunes' | 'deezer' | 'mb' | 'lrclib' | 'theaudiodb' | 'lastfm';

export interface BootstrapInfo {
  server_name: string;
  accent_theme: string;
  version: string;
  protocol_version: number;
  min_protocol_version: number;
  registration_mode: string;
}

export interface AdminPrincipal {
  admin_id: string;
  username: string;
  must_change_password: boolean;
  token_id: string;
  last_login_at?: number;
  last_login_ip?: string;
  expires_at: number;
}

export interface PlatformOverview {
  accounts_total: number;
  accounts_active: number;
  accounts_today: number;
  devices_total: number;
  devices_active_7d: number;
  sources_total: number;
  sources_by_kind: Record<string, number>;
  items_total: number;
  files_total: number;
  sidecar_bytes: number;
  db_bytes: number;
}

export interface DanmakuCacheStats {
  searches: number;
  comments: number;
  disk_bytes?: number;
}

export interface SubtitleCacheStats {
  searches: number;
  files: number;
  disk_bytes: number;
}

export interface MusicCacheStats {
  artists: number;
  albums: number;
  identify: number;
  searches: number;
  lyrics: number;
}

export interface CacheStats {
  works?: number;
  seasons?: number;
  people?: number;
  searches?: number;
  search?: number;
  image_files?: number;
  image_bytes?: number;
}

export interface AccountSummary {
  username: string;
  email?: string;
  status: string;
  must_change_password?: boolean;
  created_at: number;
  updated_at?: number;
  registered_ip?: string;
  last_active_at?: number;
  delete_after?: number;
  account_id: string;
  device_count: number;
  source_counts?: Record<string, number>;
  item_count: number;
  file_count: number;
  sidecar_bytes: number;
  quota_max_sources: number;
  quota_max_files: number;
  quota_max_sidecar_bytes: number;
}

export interface InviteCode {
  code: string;
  max_uses: number;
  used_count: number;
  expires_at?: number;
  note?: string;
  revoked: boolean;
  created_at: number;
}

export interface AuditLogRecord {
  id: number;
  actor_type: string;
  actor_id: string;
  account_id?: string;
  action: string;
  target_type?: string;
  target_id?: string;
  detail_json?: string;
  ip?: string;
  created_at: number;
}

export interface ServerSettings {
  server_name: string;
  accent_theme: string;
  registration_mode: string;
  min_protocol_version: number;
  tmdb_api_key_set: boolean;
  tmdb_api_key_masked: string;
  tmdb_api_base: string;
  tmdb_image_base: string;
  metadata_proxy: string;
  bangumi_enabled: boolean;
  bangumi_api_base: string;
  bangumi_token_set: boolean;
  douban_enabled: boolean;
  douban_api_base: string;
  douban_cookie_set: boolean;
  anilist_enabled: boolean;
  anilist_api_base: string;
  imdb_enabled: boolean;
  imdb_api_base: string;
  tvdb_enabled: boolean;
  tvdb_api_base: string;
  tvdb_api_key_set: boolean;
  tvdb_pin_set: boolean;
  xunlei_sub_enabled: boolean;
  xunlei_sub_api_base: string;
  assrt_enabled: boolean;
  assrt_api_base: string;
  assrt_token_set: boolean;
  assrt_token_masked?: string;
  subdl_enabled: boolean;
  subdl_api_base: string;
  subdl_api_key_set: boolean;
  subdl_api_key_masked?: string;
  opensubtitles_enabled: boolean;
  opensubtitles_api_base: string;
  opensubtitles_api_key_set: boolean;
  opensubtitles_api_key_masked?: string;
  danmu_enabled: boolean;
  danmu_api_base: string;
  danmu_token_set: boolean;
  danmu_token_masked?: string;
  danmu_preferred_platforms: string;
  danmu_timeout_sec: number;
  danmu_search_cache_hours: number;
  danmu_comment_cache_hours: number;
  danmu_max_comments: number;
  music_itunes_enabled: boolean;
  music_itunes_api_base: string;
  music_deezer_enabled: boolean;
  music_deezer_api_base: string;
  music_musicbrainz_enabled: boolean;
  music_musicbrainz_api_base: string;
  music_lrclib_enabled: boolean;
  music_lrclib_api_base: string;
  music_audiodb_enabled: boolean;
  music_audiodb_api_base: string;
  music_audiodb_api_key_set: boolean;
  music_audiodb_api_key_masked?: string;
  music_lastfm_enabled: boolean;
  music_lastfm_api_base: string;
  music_lastfm_api_key_set: boolean;
  music_lastfm_api_key_masked?: string;
  music_custom_api_base: string;
  allow_public_metadata: boolean;
  allow_fallback_metadata: boolean;
  custom_recognition_words: string;
  proxy_images: boolean;
  scraper_lang: string;
  prefer_nfo: boolean;
  source_add_policy_json?: string;
}

export interface InspectTableInfo {
  name: string;
  label: string;
  group: string;
  description: string;
  row_count: number;
  columns: string[];
  json_cols?: string[];
  pk_cols?: string[];
  deletable: boolean;
}

export interface ImageCacheSummary {
  files: number;
  bytes: number;
}

export interface ServerLogEntry {
  seq: number;
  time_ms: number;
  level: string;
  component: string;
  message: string;
}

export interface ClientLogSummary {
  id: string;
  device_name: string;
  platform: string;
  os_version: string;
  app_version: string;
  is_tv: boolean;
  source: string;
  client_ip: string;
  size_bytes: number;
  line_count: number;
  preview: string;
  created_date: string;
  created_at: number;
}

export interface ClientLogDetail extends ClientLogSummary {
  content: string;
}

export interface ClientLogListResponse {
  items: ClientLogSummary[];
  total: number;
  total_size_bytes: number;
  devices: string[];
  platforms: string[];
}

export interface UserPrincipal {
  token_id: string;
  account_id: string;
  nickname: string;
  device_id: string;
  device_class: string;
  expires_at: number;
}

export type DeviceSyncStatus = 'web' | 'synced' | 'behind' | 'never';

export interface DeviceView {
  id: string;
  account_id: string;
  device_class: string;
  platform: string;
  name: string;
  app_version: string;
  last_seen_at?: number;
  created_at: number;
  is_current_device: boolean;
  last_sync_at?: number;
  last_library_pull_at?: number;
  last_library_push_at?: number;
  last_library_revision: number;
  library_head_revision: number;
  pending_library_records: number;
  last_state_sync_at?: number;
  last_change_seq: number;
  latest_change_seq: number;
  pending_state_changes: number;
  written_records_count: number;
  written_media_count: number;
  sync_status: DeviceSyncStatus;
  active_sessions: number;
  last_ip?: string;
}

export interface OverviewAccountInfo {
  account_id: string;
  username: string;
  nickname: string;
  email?: string;
  status: string;
  created_at: number;
  last_active_at?: number;
  e2ee_enabled: boolean;
  key_wraps_count: number;
  has_recovery_key: boolean;
}

export interface OverviewLibraryStats {
  media_count: number;
  file_count: number;
  mount_count: number;
  range_count: number;
  folder_count: number;
  credential_count: number;
  iptv_count: number;
  connection_count: number;
  active_records_total: number;
  tombstone_records_total: number;
  storage_bytes: number;
  storage_bytes_by_kind: Record<string, number>;
  head_revision: number;
  last_updated_at?: number;
  last_updated_by_device_id?: string;
  last_updated_by_device_name?: string;
  quota_max_sources: number;
  quota_max_files: number;
}

export interface OverviewPersonalStateStats {
  watch_progress_total: number;
  watched_count: number;
  in_progress_count: number;
  last_played_at?: number;
  progress_updated_at?: number;
  favorites_count: number;
  favorites_updated_at?: number;
  lists_total: number;
  lists_by_kind: Record<string, number>;
  list_entries_count: number;
  lists_updated_at?: number;
  kv_count: number;
  kv_bytes: number;
  kv_namespaces: Record<string, number>;
  kv_updated_at?: number;
  latest_change_seq: number;
  last_state_updated_at?: number;
}

export interface OverviewSyncSummary {
  last_sync_at?: number;
  last_library_sync_at?: number;
  last_state_sync_at?: number;
  total_storage_bytes: number;
  devices_total: number;
  devices_client_total: number;
  devices_synced_count: number;
  devices_behind_count: number;
  devices_never_synced_count: number;
  active_sessions_count: number;
}

export interface OverviewActivityItem {
  category: 'library' | 'state';
  kind: string;
  op: 'upsert' | 'delete' | string;
  count: number;
  source_count?: number;
  bytes?: number;
  max_revision?: number;
  max_seq?: number;
  device_id?: string;
  device_name?: string;
  timestamp: number;
}

export interface AccountOverview {
  account: OverviewAccountInfo;
  library: OverviewLibraryStats;
  personal_state: OverviewPersonalStateStats;
  sync: OverviewSyncSummary;
  devices: DeviceView[];
  recent_activity: OverviewActivityItem[];
}

export interface SessionView {
  token_id: string;
  account_id: string;
  device_id: string;
  device_name?: string;
  device_class?: string;
  ip?: string;
  created_at: number;
  last_used_at: number;
  expires_at: number;
  is_current_session: boolean;
}

export interface UserAuthResult {
  ticket_expires_at?: number;
  access_token?: string;
  token_id?: string;
  expires_at?: number;
  must_change_password?: boolean;
  principal?: UserPrincipal;
}

export interface CrashStats {
  total_events: number;
  events_24h: number;
  total_issues: number;
  native_events: number;
  symbolicated_events: number;
  total_symbols: number;
  total_bytes: number;
}

export interface CrashConfig {
  project_id: string;
  ingest_key: string;
  symbol_token_set: boolean;
  symbol_token_masked: string;
  symbol_token?: string;
  retention_days: number;
  max_retained_events: number;
  stats: CrashStats;
}

export interface CrashEventSummary {
  id: string;
  event_id: string;
  fingerprint: string;
  level: string;
  sdk_platform: string;
  platform: string;
  is_tv: boolean;
  is_native: boolean;
  handled: boolean;
  release: string;
  dist: string;
  environment: string;
  app_version: string;
  os_version: string;
  device_name: string;
  title: string;
  subtitle: string;
  culprit: string;
  client_ip: string;
  symbolicated: boolean;
  symbol_debug_ids: string;
  size_bytes: number;
  occurred_at: number;
  created_date: string;
  created_at: number;
}

export interface CrashIssueGroup {
  fingerprint: string;
  title: string;
  subtitle: string;
  culprit: string;
  level: string;
  platform: string;
  is_native: boolean;
  handled: boolean;
  symbolicated: boolean;
  event_count: number;
  device_count: number;
  first_seen_at: number;
  last_seen_at: number;
  latest_event_id: string;
  latest_release: string;
  latest_device: string;
}

export interface CrashStackFrame {
  function?: string;
  raw_function?: string;
  filename?: string;
  abs_path?: string;
  module?: string;
  package?: string;
  platform?: string;
  lineno?: number;
  colno?: number;
  in_app?: boolean;
  instruction_addr?: string;
  image_addr?: string;
  addr_mode?: string;
  symbolicated?: boolean;
}

export interface CrashException {
  type: string;
  value?: string;
  module?: string;
  mechanism_type?: string;
  handled?: boolean;
  frames?: CrashStackFrame[];
}

export interface CrashThread {
  id?: string;
  name?: string;
  crashed?: boolean;
  current?: boolean;
  frames?: CrashStackFrame[];
}

export interface CrashBreadcrumb {
  timestamp?: number;
  type?: string;
  category?: string;
  level?: string;
  message?: string;
  data?: Record<string, unknown>;
}

export interface CrashDebugImage {
  type?: string;
  debug_id?: string;
  code_id?: string;
  code_file?: string;
  image_addr?: string;
  image_size?: number;
  arch?: string;
}

export interface CrashAttachmentSummary {
  filename: string;
  content_type?: string;
  size_bytes: number;
}

export interface CrashParsedEvent {
  event_id: string;
  level: string;
  sdk_platform?: string;
  platform: string;
  is_tv: boolean;
  is_native: boolean;
  handled: boolean;
  release?: string;
  dist?: string;
  environment?: string;
  app_version?: string;
  os_version?: string;
  device_name?: string;
  title: string;
  subtitle?: string;
  culprit?: string;
  occurred_at: number;
  fingerprint: string;
  exceptions?: CrashException[];
  threads?: CrashThread[];
  breadcrumbs?: CrashBreadcrumb[];
  tags?: Record<string, string>;
  contexts?: Record<string, unknown>;
  debug_images?: CrashDebugImage[];
  attachments?: CrashAttachmentSummary[];
  symbolicated: boolean;
  symbol_debug_ids?: string[];
}

export interface CrashEventDetail extends CrashEventSummary {
  parsed: CrashParsedEvent;
  raw_event: string;
}

export interface CrashSymbolRecord {
  id: string;
  release: string;
  dist: string;
  platform: string;
  arch: string;
  kind: string;
  debug_id: string;
  code_id: string;
  filename: string;
  sha256: string;
  size_bytes: number;
  created_at: number;
}

export interface CrashIssueListResponse {
  items: CrashIssueGroup[];
  total: number;
  platforms: string[];
  releases: string[];
}

export interface CrashEventListResponse {
  items: CrashEventSummary[];
  total: number;
  total_size_bytes: number;
  platforms: string[];
  releases: string[];
}
