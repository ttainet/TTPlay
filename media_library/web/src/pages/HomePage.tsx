import React, { useEffect, useMemo, useState } from 'react';
import { Link } from 'react-router-dom';
import {
  ArrowRight,
  ArrowUpRight,
  Check,
  ChevronLeft,
  ChevronRight,
  Cloud,
  Cpu,
  Download,
  ExternalLink,
  FolderOpen,
  Globe,
  HardDrive,
  Laptop,
  Maximize2,
  Menu,
  Monitor,
  Music,
  Palette,
  Radio,
  Server,
  ShieldCheck,
  Smartphone,
  Sparkles,
  Subtitles,
  Tablet,
  Terminal,
  Tv,
  Users,
  Wifi,
  X,
} from 'lucide-react';
import { useApp } from '../contexts/AppContext';
import {
  HOME_CONTENT,
  type DeviceKey,
  type HomeLang,
  type InfoDocKey,
  type ShowcaseKey,
  type VisitorOS,
} from './homeContent';
import './HomePage.css';

type LinuxArch = 'x64' | 'arm64';

interface LightboxState {
  src: string;
  alt: string;
  caption: string;
  showcaseIndex?: number;
}

const RELEASE_BASE = 'https://github.com/ttainet/TTPlay/releases/latest/download';
const LANG_STORAGE_KEY = 'ttplay_home_lang';

const ADV_ICONS = {
  scrape: Sparkles,
  iptv: Radio,
  offline: HardDrive,
  party: Users,
  remote: Terminal,
  theme: Palette,
} as const;

const DEVICE_DIMENSIONS: Record<DeviceKey, { width: number; height: number }> = {
  desktop: { width: 1920, height: 1140 },
  pad: { width: 1800, height: 1251 },
  phone: { width: 786, height: 1704 },
  tv: { width: 1920, height: 1080 },
};

function resolveInitialLang(): HomeLang {
  if (typeof window === 'undefined') return 'zh';
  try {
    const param = new URLSearchParams(window.location.search).get('lang')?.toLowerCase();
    if (param === 'en' || param === 'zh') {
      window.localStorage.setItem(LANG_STORAGE_KEY, param);
      return param;
    }
    const saved = window.localStorage.getItem(LANG_STORAGE_KEY);
    if (saved === 'en' || saved === 'zh') {
      return saved;
    }
  } catch {
    // ignore storage errors
  }
  return 'zh';
}

function detectVisitorOS(): VisitorOS {
  if (typeof navigator === 'undefined') return null;
  const ua = `${navigator.userAgent} ${(navigator as { userAgentData?: { platform?: string } }).userAgentData?.platform ?? ''}`.toLowerCase();
  if (ua.includes('android')) return 'android';
  if (ua.includes('iphone') || ua.includes('ipad') || ua.includes('ipod')) return 'ios';
  if (ua.includes('windows') || ua.includes('win32') || ua.includes('win64')) return 'windows';
  if (ua.includes('mac os') || ua.includes('macintosh')) return 'macos';
  if (ua.includes('linux')) return 'linux';
  return null;
}

export const HomePage: React.FC = () => {
  const { bootstrap } = useApp();
  const [lang, setLang] = useState<HomeLang>(resolveInitialLang);
  const [activeDoc, setActiveDoc] = useState<InfoDocKey | null>(null);
  const [activeShowcase, setActiveShowcase] = useState<ShowcaseKey>('home');
  const [activeDevice, setActiveDevice] = useState<DeviceKey>('desktop');
  const [capSecondTab, setCapSecondTab] = useState<'subtitle' | 'music'>('subtitle');
  const [linuxArch, setLinuxArch] = useState<LinuxArch>('x64');
  const [mobileNavOpen, setMobileNavOpen] = useState(false);
  const [lightbox, setLightbox] = useState<LightboxState | null>(null);

  const visitorOS = useMemo(() => detectVisitorOS(), []);
  const copy = HOME_CONTENT[lang];

  const versionText = useMemo(() => {
    const raw = bootstrap?.version?.trim();
    if (!raw) return '2.26.51';
    const match = raw.match(/^(\d+\.\d+\.\d+)/);
    return match ? match[1] : '2.26.51';
  }, [bootstrap?.version]);

  useEffect(() => {
    document.documentElement.lang = copy.htmlLang;
    document.title = copy.pageTitle;
    try {
      window.localStorage.setItem(LANG_STORAGE_KEY, lang);
    } catch {
      // ignore storage errors
    }
  }, [copy.htmlLang, copy.pageTitle, lang]);

  useEffect(() => {
    if (!activeDoc && !lightbox) return;
    const prevOverflow = document.body.style.overflow;
    document.body.style.overflow = 'hidden';
    return () => {
      document.body.style.overflow = prevOverflow;
    };
  }, [activeDoc, lightbox]);

  useEffect(() => {
    if (!activeDoc && !lightbox && !mobileNavOpen) return;
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'Escape') {
        setActiveDoc(null);
        setLightbox(null);
        setMobileNavOpen(false);
        return;
      }
      if (lightbox && typeof lightbox.showcaseIndex === 'number') {
        const tabs = copy.showcaseTabs;
        if (e.key === 'ArrowRight') {
          const nextIdx = (lightbox.showcaseIndex + 1) % tabs.length;
          const nextTab = tabs[nextIdx];
          setActiveShowcase(nextTab.key);
          setLightbox({
            src: nextTab.image,
            alt: `TTPlay V3 ${nextTab.label}`,
            caption: `${nextTab.label} — ${nextTab.caption}`,
            showcaseIndex: nextIdx,
          });
        } else if (e.key === 'ArrowLeft') {
          const prevIdx = (lightbox.showcaseIndex - 1 + tabs.length) % tabs.length;
          const prevTab = tabs[prevIdx];
          setActiveShowcase(prevTab.key);
          setLightbox({
            src: prevTab.image,
            alt: `TTPlay V3 ${prevTab.label}`,
            caption: `${prevTab.label} — ${prevTab.caption}`,
            showcaseIndex: prevIdx,
          });
        }
      }
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [activeDoc, lightbox, mobileNavOpen, copy.showcaseTabs]);

  const currentShowcaseIndex = useMemo(() => {
    const idx = copy.showcaseTabs.findIndex((t) => t.key === activeShowcase);
    return idx >= 0 ? idx : 0;
  }, [copy.showcaseTabs, activeShowcase]);

  const currentShowcase = copy.showcaseTabs[currentShowcaseIndex] ?? copy.showcaseTabs[0];
  const currentDevice = copy.devices.items[activeDevice];
  const currentDeviceDims = DEVICE_DIMENSIONS[activeDevice];

  const openLightbox = (src: string, alt: string, caption: string, showcaseIndex?: number) => {
    setLightbox({ src, alt, caption, showcaseIndex });
  };

  const stepShowcaseLightbox = (delta: number) => {
    if (!lightbox || typeof lightbox.showcaseIndex !== 'number') return;
    const tabs = copy.showcaseTabs;
    const nextIdx = (lightbox.showcaseIndex + delta + tabs.length) % tabs.length;
    const target = tabs[nextIdx];
    setActiveShowcase(target.key);
    setLightbox({
      src: target.image,
      alt: `TTPlay V3 ${target.label}`,
      caption: `${target.label} — ${target.caption}`,
      showcaseIndex: nextIdx,
    });
  };

  const toggleLang = () => {
    setLang((prev) => (prev === 'zh' ? 'en' : 'zh'));
  };

  return (
    <div className="ttplay-home">
      <div className="hp-ambient" aria-hidden="true" />

      <header className="hp-header">
        <div className="hp-container hp-nav">
          <a className="hp-brand" href="#top" onClick={() => setMobileNavOpen(false)}>
            <img
              src="/landing/ttplay-logo.webp"
              alt="TTPlay Logo"
              width={28}
              height={28}
              decoding="async"
            />
            <span className="hp-brand-name">TTPlay</span>
            <span className="hp-brand-badge">V3</span>
          </a>

          <nav className="hp-nav-links" aria-label={lang === 'zh' ? '主导航' : 'Primary Navigation'}>
            <a href="#showcase">{copy.nav.showcase}</a>
            <a href="#sources">{copy.nav.sources}</a>
            <a href="#capabilities">{copy.nav.capabilities}</a>
            <a href="#devices">{copy.nav.devices}</a>
            <a href="#download">{copy.nav.download}</a>
          </nav>

          <div className="hp-nav-actions">
            <button
              type="button"
              className="hp-lang-toggle"
              aria-label={copy.nav.langSwitchLabel}
              title={copy.nav.langSwitchLabel}
              onClick={toggleLang}
            >
              <Globe size={14} />
              <span>{copy.nav.langSwitchText}</span>
            </button>
            <a
              className="hp-nav-gh"
              href="https://github.com/ttainet/TTPlay"
              target="_blank"
              rel="noopener noreferrer"
            >
              <svg viewBox="0 0 16 16" aria-hidden="true">
                <path d="M8 0C3.58 0 0 3.58 0 8c0 3.54 2.29 6.53 5.47 7.59.4.07.55-.17.55-.38 0-.19-.01-.82-.01-1.49-2.01.37-2.53-.49-2.69-.94-.09-.23-.48-.94-.82-1.13-.28-.15-.68-.52-.01-.53.63-.01 1.08.58 1.23.82.72 1.21 1.87.87 2.33.66.07-.52.28-.87.51-1.07-1.78-.2-3.64-.89-3.64-3.95 0-.87.31-1.59.82-2.15-.08-.2-.36-1.02.08-2.12 0 0 .67-.21 2.2.82.64-.18 1.32-.27 2-.27s1.36.09 2 .27c1.53-1.04 2.2-.82 2.2-.82.44 1.1.16 1.92.08 2.12.51.56.82 1.27.82 2.15 0 3.07-1.87 3.75-3.65 3.95.29.25.54.73.54 1.48 0 1.07-.01 1.93-.01 2.2 0 .21.15.46.55.38A8.01 8.01 0 0 0 16 8c0-4.42-3.58-8-8-8Z" />
              </svg>
              <span>{copy.nav.github}</span>
            </a>
            <Link className="hp-nav-login" to="/login">
              {copy.nav.console}
            </Link>
            <a className="hp-nav-cta" href="#download">
              {copy.nav.getClient}
            </a>
            <button
              type="button"
              className="hp-nav-menu-btn"
              aria-label={mobileNavOpen ? copy.nav.closeMenu : copy.nav.openMenu}
              aria-expanded={mobileNavOpen}
              onClick={() => setMobileNavOpen((prev) => !prev)}
            >
              {mobileNavOpen ? <X size={18} /> : <Menu size={18} />}
            </button>
          </div>
        </div>

        {mobileNavOpen && (
          <div className="hp-mobile-drawer">
            <div className="hp-container hp-mobile-drawer-inner">
              <nav className="hp-mobile-links" aria-label={lang === 'zh' ? '移动端导航' : 'Mobile Navigation'}>
                <a href="#showcase" onClick={() => setMobileNavOpen(false)}>
                  {copy.nav.showcase}
                </a>
                <a href="#sources" onClick={() => setMobileNavOpen(false)}>
                  {copy.nav.sources}
                </a>
                <a href="#capabilities" onClick={() => setMobileNavOpen(false)}>
                  {copy.nav.capabilities}
                </a>
                <a href="#devices" onClick={() => setMobileNavOpen(false)}>
                  {copy.nav.devices}
                </a>
                <a href="#download" onClick={() => setMobileNavOpen(false)}>
                  {copy.nav.download}
                </a>
              </nav>
              <div className="hp-mobile-actions">
                <Link
                  className="hp-btn hp-btn-secondary"
                  to="/login"
                  onClick={() => setMobileNavOpen(false)}
                >
                  {copy.nav.mobileConsole}
                </Link>
                <a
                  className="hp-btn hp-btn-primary"
                  href="#download"
                  onClick={() => setMobileNavOpen(false)}
                >
                  {copy.nav.mobileDownload}
                </a>
              </div>
              <div className="hp-mobile-extra">
                <a
                  className="hp-btn hp-btn-outline"
                  href="https://github.com/ttainet/TTPlay"
                  target="_blank"
                  rel="noopener noreferrer"
                  onClick={() => setMobileNavOpen(false)}
                >
                  <span>GitHub</span>
                  <ArrowUpRight size={15} />
                </a>
                <button
                  type="button"
                  className="hp-btn hp-btn-outline"
                  aria-label={copy.nav.langSwitchLabel}
                  onClick={toggleLang}
                >
                  <Globe size={15} />
                  <span>{lang === 'zh' ? 'English' : '简体中文'}</span>
                </button>
              </div>
            </div>
          </div>
        )}
      </header>

      <main id="top">
        {/* 2. Hero & V3 桌面交互展台 */}
        <section className="hp-hero hp-container">
          <div className="hp-status-pill">
            <span className="hp-status-dot" aria-hidden="true" />
            <span>
              {copy.hero.badgePrefix}
              {versionText}
            </span>
          </div>

          <h1>
            {copy.hero.titleLine1}
            <br />
            {copy.hero.titleLine2}
          </h1>

          <p className="hp-subtitle">{copy.hero.subtitle}</p>

          <div className="hp-hero-actions">
            <a className="hp-btn hp-btn-primary" href="#download">
              <Download size={17} />
              <span>{copy.hero.downloadBtn}</span>
            </a>
            <Link className="hp-btn hp-btn-secondary" to="/login">
              <span>{copy.hero.consoleBtn}</span>
              <ArrowRight size={16} />
            </Link>
            <a
              className="hp-btn hp-btn-outline"
              href="https://github.com/ttainet/TTPlay"
              target="_blank"
              rel="noopener noreferrer"
            >
              <span>{copy.hero.repoBtn}</span>
              <ArrowUpRight size={16} />
            </a>
          </div>

          {/* V3 交互展台 */}
          <div id="showcase" className="hp-showcase-wrap">
            <div className="hp-showcase-tabs-wrap">
              <div className="hp-showcase-tabs" role="tablist" aria-label="TTPlay V3 UI Showcase">
                {copy.showcaseTabs.map((tab, idx) => {
                  const active = tab.key === activeShowcase;
                  return (
                    <button
                      key={tab.key}
                      type="button"
                      role="tab"
                      aria-selected={active}
                      className={`hp-showcase-tab${active ? ' is-active' : ''}`}
                      onClick={(e) => {
                        setActiveShowcase(tab.key);
                        e.currentTarget.scrollIntoView({
                          behavior: 'smooth',
                          inline: 'center',
                          block: 'nearest',
                        });
                      }}
                      data-tab-index={idx}
                    >
                      {tab.label}
                    </button>
                  );
                })}
              </div>
            </div>

            <div className="hp-window-frame">
              <div className="hp-window-bar">
                <div className="hp-window-dots" aria-hidden="true">
                  <span />
                  <span />
                  <span />
                </div>
                <div className="hp-window-address">{currentShowcase.routeLabel}</div>
                <button
                  type="button"
                  className="hp-window-zoom"
                  onClick={() =>
                    openLightbox(
                      currentShowcase.image,
                      `TTPlay V3 ${currentShowcase.label}`,
                      `${currentShowcase.label} — ${currentShowcase.caption}`,
                      currentShowcaseIndex,
                    )
                  }
                >
                  <Maximize2 size={13} />
                  <span>{copy.hero.zoomBtn}</span>
                </button>
              </div>
              <div
                className="hp-window-viewport"
                role="button"
                tabIndex={0}
                aria-label={`${copy.hero.zoomAriaPrefix} ${currentShowcase.label}`}
                onClick={() =>
                  openLightbox(
                    currentShowcase.image,
                    `TTPlay V3 ${currentShowcase.label}`,
                    `${currentShowcase.label} — ${currentShowcase.caption}`,
                    currentShowcaseIndex,
                  )
                }
                onKeyDown={(e) => {
                  if (e.key === 'Enter' || e.key === ' ') {
                    e.preventDefault();
                    openLightbox(
                      currentShowcase.image,
                      `TTPlay V3 ${currentShowcase.label}`,
                      `${currentShowcase.label} — ${currentShowcase.caption}`,
                      currentShowcaseIndex,
                    );
                  }
                }}
              >
                <img
                  key={currentShowcase.key}
                  className="hp-showcase-img"
                  src={currentShowcase.image}
                  alt={`TTPlay V3 ${currentShowcase.label}`}
                  width={1920}
                  height={1140}
                  decoding="async"
                  {...({ fetchpriority: 'high' } as React.ImgHTMLAttributes<HTMLImageElement>)}
                />
              </div>
              <div className="hp-window-caption">
                <span className="hp-caption-tag">{copy.hero.interfaceTag}</span>
                <span>{currentShowcase.caption}</span>
              </div>
            </div>
          </div>

          {/* 关键指标横栏 */}
          <div className="hp-metrics-bar">
            {copy.hero.metrics.map((metric) => (
              <div key={metric.value} className="hp-metric-item">
                <div className="hp-metric-value">{metric.value}</div>
                <div className="hp-metric-label">{metric.label}</div>
              </div>
            ))}
          </div>
        </section>

        {/* 3. 全域片源生态矩阵 */}
        <section id="sources" className="hp-section hp-container">
          <div className="hp-section-head">
            <span className="hp-eyebrow">{copy.sources.eyebrow}</span>
            <h2>{copy.sources.title}</h2>
            <p>{copy.sources.subtitle}</p>
          </div>

          <div className="hp-eco-grid">
            <div className="hp-eco-card">
              <div className="hp-eco-card-head">
                <div className="hp-eco-icon">
                  <Server size={18} />
                </div>
                <div>
                  <h3>{copy.sources.serversTitle}</h3>
                  <span>{copy.sources.serversSub}</span>
                </div>
              </div>
              <div className="hp-server-list">
                {copy.sources.servers.map((srv) => (
                  <div key={srv.name} className="hp-server-item">
                    <div className="hp-server-name">{srv.name}</div>
                    <div className="hp-server-desc">{srv.desc}</div>
                  </div>
                ))}
              </div>
            </div>

            <div className="hp-eco-card hp-eco-card-wide">
              <div className="hp-eco-card-head">
                <div className="hp-eco-icon">
                  <Cloud size={18} />
                </div>
                <div>
                  <h3>{copy.sources.drivesTitle}</h3>
                  <span>{copy.sources.drivesSub}</span>
                </div>
              </div>
              <div className="hp-drives-grid">
                {copy.sources.drives.map((drive) => (
                  <div key={drive.name} className="hp-drive-item">
                    <img
                      src={drive.icon}
                      alt={drive.name}
                      width={30}
                      height={30}
                      loading="lazy"
                      decoding="async"
                    />
                    <div className="hp-drive-meta">
                      <div className="hp-drive-name">{drive.name}</div>
                      <div className="hp-drive-tag">{drive.tag}</div>
                    </div>
                  </div>
                ))}
              </div>
            </div>

            <div className="hp-eco-card hp-eco-card-full">
              <div className="hp-eco-card-head">
                <div className="hp-eco-icon">
                  <FolderOpen size={18} />
                </div>
                <div>
                  <h3>{copy.sources.localTitle}</h3>
                  <span>{copy.sources.localSub}</span>
                </div>
              </div>
              <div className="hp-local-grid">
                {copy.sources.localItems.map((item) => (
                  <div key={item.name} className="hp-local-item">
                    <div className="hp-local-name">{item.name}</div>
                    <div className="hp-local-desc">{item.desc}</div>
                  </div>
                ))}
              </div>
            </div>
          </div>
        </section>

        {/* 4. 核心工程能力 */}
        <section id="capabilities" className="hp-section hp-container">
          <div className="hp-section-head">
            <span className="hp-eyebrow">{copy.capabilities.eyebrow}</span>
            <h2>{copy.capabilities.title}</h2>
            <p>{copy.capabilities.subtitle}</p>
          </div>

          <div className="hp-cap-rows">
            {/* Row 1 */}
            <div className="hp-cap-row">
              <div className="hp-cap-text">
                <div className="hp-cap-kicker">
                  <Cpu size={15} />
                  <span>{copy.capabilities.row1.kicker}</span>
                </div>
                <h3>{copy.capabilities.row1.title}</h3>
                <p>
                  {copy.capabilities.row1.descBeforeCode}
                  <code>{copy.capabilities.row1.descCode}</code>
                  {copy.capabilities.row1.descMid}
                  <strong>{copy.capabilities.row1.descBold1}</strong>
                  {copy.capabilities.row1.descMid2}
                  <strong>{copy.capabilities.row1.descBold2}</strong>
                  {copy.capabilities.row1.descEnd}
                </p>
                <ul className="hp-cap-list">
                  {copy.capabilities.row1.bullets.map((bullet) => (
                    <li key={bullet}>
                      <Check size={15} />
                      <span>{bullet}</span>
                    </li>
                  ))}
                </ul>
              </div>
              <div className="hp-cap-media">
                <button
                  type="button"
                  className="hp-media-frame"
                  onClick={() =>
                    openLightbox(
                      '/landing/v3-desktop-player.webp',
                      copy.capabilities.row1.alt,
                      copy.capabilities.row1.caption,
                    )
                  }
                >
                  <img
                    src="/landing/v3-desktop-player.webp"
                    alt={copy.capabilities.row1.alt}
                    width={1920}
                    height={1140}
                    loading="lazy"
                    decoding="async"
                  />
                  <span className="hp-media-zoom-pill">
                    <Maximize2 size={13} />
                    <span>{copy.capabilities.previewLarge}</span>
                  </span>
                </button>
              </div>
            </div>

            {/* Row 2 (可切换字幕与音乐) */}
            <div className="hp-cap-row is-reverse">
              <div className="hp-cap-text">
                <div className="hp-cap-kicker">
                  {capSecondTab === 'subtitle' ? <Subtitles size={15} /> : <Music size={15} />}
                  <span>{copy.capabilities.row2.kicker}</span>
                </div>
                <h3>{copy.capabilities.row2.title}</h3>
                <p>{copy.capabilities.row2.desc}</p>

                <div className="hp-inline-switch" role="tablist" aria-label="Visual & Audio Switch">
                  <button
                    type="button"
                    role="tab"
                    aria-selected={capSecondTab === 'subtitle'}
                    className={capSecondTab === 'subtitle' ? 'is-active' : ''}
                    onClick={() => setCapSecondTab('subtitle')}
                  >
                    <Subtitles size={14} />
                    <span>{copy.capabilities.row2.tabSubtitle}</span>
                  </button>
                  <button
                    type="button"
                    role="tab"
                    aria-selected={capSecondTab === 'music'}
                    className={capSecondTab === 'music' ? 'is-active' : ''}
                    onClick={() => setCapSecondTab('music')}
                  >
                    <Music size={14} />
                    <span>{copy.capabilities.row2.tabMusic}</span>
                  </button>
                </div>

                <ul className="hp-cap-list">
                  {(capSecondTab === 'subtitle'
                    ? copy.capabilities.row2.subtitleBullets
                    : copy.capabilities.row2.musicBullets
                  ).map((bullet) => (
                    <li key={bullet}>
                      <Check size={15} />
                      <span>{bullet}</span>
                    </li>
                  ))}
                </ul>
              </div>

              <div className="hp-cap-media">
                {capSecondTab === 'subtitle' ? (
                  <button
                    type="button"
                    className="hp-media-frame"
                    onClick={() =>
                      openLightbox(
                        '/landing/v3-desktop-subtitle.webp',
                        copy.capabilities.row2.subtitleAlt,
                        copy.capabilities.row2.subtitleCaption,
                      )
                    }
                  >
                    <img
                      src="/landing/v3-desktop-subtitle.webp"
                      alt={copy.capabilities.row2.subtitleAlt}
                      width={1920}
                      height={1140}
                      loading="lazy"
                      decoding="async"
                    />
                    <span className="hp-media-zoom-pill">
                      <Maximize2 size={13} />
                      <span>{copy.capabilities.previewLarge}</span>
                    </span>
                  </button>
                ) : (
                  <button
                    type="button"
                    className="hp-media-frame"
                    onClick={() =>
                      openLightbox(
                        '/landing/v3-desktop-music.webp',
                        copy.capabilities.row2.musicAlt,
                        copy.capabilities.row2.musicCaption,
                      )
                    }
                  >
                    <img
                      src="/landing/v3-desktop-music.webp"
                      alt={copy.capabilities.row2.musicAlt}
                      width={1920}
                      height={1140}
                      loading="lazy"
                      decoding="async"
                    />
                    <span className="hp-media-zoom-pill">
                      <Maximize2 size={13} />
                      <span>{copy.capabilities.previewLarge}</span>
                    </span>
                  </button>
                )}
              </div>
            </div>

            {/* Row 3 */}
            <div className="hp-cap-row">
              <div className="hp-cap-text">
                <div className="hp-cap-kicker">
                  <ShieldCheck size={15} />
                  <span>{copy.capabilities.row3.kicker}</span>
                </div>
                <h3>{copy.capabilities.row3.title}</h3>
                <p>
                  {copy.capabilities.row3.descBeforeCode}
                  <code>{copy.capabilities.row3.descCode}</code>
                  {copy.capabilities.row3.descAfterCode}
                </p>
                <ul className="hp-cap-list">
                  {copy.capabilities.row3.bullets.map((bullet) => (
                    <li key={bullet}>
                      <Check size={15} />
                      <span>{bullet}</span>
                    </li>
                  ))}
                </ul>
              </div>
              <div className="hp-cap-media">
                <button
                  type="button"
                  className="hp-media-frame"
                  onClick={() =>
                    openLightbox(
                      '/landing/v3-desktop-settings.webp',
                      copy.capabilities.row3.alt,
                      copy.capabilities.row3.caption,
                    )
                  }
                >
                  <img
                    src="/landing/v3-desktop-settings.webp"
                    alt={copy.capabilities.row3.alt}
                    width={1920}
                    height={1140}
                    loading="lazy"
                    decoding="async"
                  />
                  <span className="hp-media-zoom-pill">
                    <Maximize2 size={13} />
                    <span>{copy.capabilities.previewLarge}</span>
                  </span>
                </button>
              </div>
            </div>
          </div>

          {/* 六大进阶特性网格 */}
          <div className="hp-adv-grid">
            {copy.capabilities.advanced.map((feat) => {
              const Icon = ADV_ICONS[feat.id];
              return (
                <div key={feat.id} className="hp-adv-card">
                  <div className="hp-adv-icon">
                    <Icon size={18} />
                  </div>
                  <h4>{feat.title}</h4>
                  <p>{feat.desc}</p>
                </div>
              );
            })}
          </div>
        </section>

        {/* 5. 四端 V3 专属形态展示 */}
        <section id="devices" className="hp-section hp-container">
          <div className="hp-section-head">
            <span className="hp-eyebrow">{copy.devices.eyebrow}</span>
            <h2>{copy.devices.title}</h2>
            <p>{copy.devices.subtitle}</p>
          </div>

          <div className="hp-device-tabs" role="tablist" aria-label="Device Form Factor">
            {(
              [
                ['desktop', Monitor],
                ['pad', Tablet],
                ['phone', Smartphone],
                ['tv', Tv],
              ] as const
            ).map(([key, Icon]) => (
              <button
                key={key}
                type="button"
                role="tab"
                aria-selected={activeDevice === key}
                className={`hp-device-tab${activeDevice === key ? ' is-active' : ''}`}
                onClick={() => setActiveDevice(key)}
              >
                <Icon size={15} />
                <span>{copy.devices.items[key].label}</span>
              </button>
            ))}
          </div>

          <div className="hp-device-panel">
            <div className={`hp-device-visual${activeDevice === 'phone' ? ' is-dual-phone' : ''}`}>
              {currentDevice.images.map((img) => (
                <button
                  key={img.src}
                  type="button"
                  className="hp-device-shot"
                  onClick={() => openLightbox(img.src, img.alt, img.label)}
                >
                  <img
                    src={img.src}
                    alt={img.alt}
                    width={currentDeviceDims.width}
                    height={currentDeviceDims.height}
                    loading="lazy"
                    decoding="async"
                  />
                  <span className="hp-shot-label">{img.label}</span>
                </button>
              ))}
            </div>

            <div className="hp-device-info">
              <div className="hp-device-os-row">
                {currentDevice.osTags.map((os) => (
                  <span key={os} className="hp-os-pill">
                    {os}
                  </span>
                ))}
              </div>
              <h3>{currentDevice.title}</h3>
              <p>{currentDevice.desc}</p>
              <ul className="hp-cap-list">
                {currentDevice.highlights.map((h) => (
                  <li key={h}>
                    <Check size={15} />
                    <span>{h}</span>
                  </li>
                ))}
              </ul>
            </div>
          </div>
        </section>

        {/* 6. 全平台官方下载中心 */}
        <section id="download" className="hp-section hp-container">
          <div className="hp-section-head">
            <span className="hp-eyebrow">{copy.downloads.eyebrow}</span>
            <h2>{copy.downloads.title}</h2>
            <p>{copy.downloads.subtitle}</p>
          </div>

          <div className="hp-dl-grid">
            {/* Windows */}
            <div className={`hp-dl-card${visitorOS === 'windows' ? ' is-recommended' : ''}`}>
              <div>
                <div className="hp-dl-card-top">
                  <div className="hp-dl-icon">
                    <Monitor size={18} />
                  </div>
                  <div className="hp-dl-tags">
                    {visitorOS === 'windows' && (
                      <span className="hp-dl-rec-badge">{copy.downloads.recommendedBadge}</span>
                    )}
                    <span className="hp-dl-arch-tag">{copy.downloads.windows.archTag}</span>
                  </div>
                </div>
                <h3>{copy.downloads.windows.title}</h3>
                <p>{copy.downloads.windows.desc}</p>
              </div>
              <div className="hp-dl-links">
                <a
                  className="hp-dl-btn is-primary"
                  href={`${RELEASE_BASE}/ttplay-windows-installer.exe`}
                  target="_blank"
                  rel="noopener noreferrer"
                >
                  <span>{copy.downloads.windows.installer}</span>
                  <Download size={13} />
                </a>
                <a
                  className="hp-dl-btn"
                  href={`${RELEASE_BASE}/ttplay-windows-x64-portable.7z`}
                  target="_blank"
                  rel="noopener noreferrer"
                >
                  <span>{copy.downloads.windows.portableX64}</span>
                </a>
                <a
                  className="hp-dl-btn"
                  href={`${RELEASE_BASE}/ttplay-windows-arm64-portable.7z`}
                  target="_blank"
                  rel="noopener noreferrer"
                >
                  <span>{copy.downloads.windows.portableArm64}</span>
                </a>
              </div>
            </div>

            {/* macOS */}
            <div className={`hp-dl-card${visitorOS === 'macos' ? ' is-recommended' : ''}`}>
              <div>
                <div className="hp-dl-card-top">
                  <div className="hp-dl-icon">
                    <Laptop size={18} />
                  </div>
                  <div className="hp-dl-tags">
                    {visitorOS === 'macos' && (
                      <span className="hp-dl-rec-badge">{copy.downloads.recommendedBadge}</span>
                    )}
                    <span className="hp-dl-arch-tag">{copy.downloads.macos.archTag}</span>
                  </div>
                </div>
                <h3>{copy.downloads.macos.title}</h3>
                <p>{copy.downloads.macos.desc}</p>
              </div>
              <div className="hp-dl-links">
                <a
                  className="hp-dl-btn is-primary"
                  href={`${RELEASE_BASE}/ttplay-macos.dmg`}
                  target="_blank"
                  rel="noopener noreferrer"
                >
                  <span>{copy.downloads.macos.dmg}</span>
                  <Download size={13} />
                </a>
              </div>
            </div>

            {/* Android / TV */}
            <div className={`hp-dl-card${visitorOS === 'android' ? ' is-recommended' : ''}`}>
              <div>
                <div className="hp-dl-card-top">
                  <div className="hp-dl-icon">
                    <Smartphone size={18} />
                  </div>
                  <div className="hp-dl-tags">
                    {visitorOS === 'android' && (
                      <span className="hp-dl-rec-badge">{copy.downloads.recommendedBadge}</span>
                    )}
                    <span className="hp-dl-arch-tag">{copy.downloads.android.archTag}</span>
                  </div>
                </div>
                <h3>{copy.downloads.android.title}</h3>
                <p>{copy.downloads.android.desc}</p>
              </div>
              <div className="hp-dl-links">
                <a
                  className="hp-dl-btn is-primary"
                  href={`${RELEASE_BASE}/ttplay-android-arm64-v8a.apk`}
                  target="_blank"
                  rel="noopener noreferrer"
                >
                  <span>{copy.downloads.android.arm64}</span>
                  <Download size={13} />
                </a>
                <a
                  className="hp-dl-btn"
                  href={`${RELEASE_BASE}/ttplay-android-armeabi-v7a.apk`}
                  target="_blank"
                  rel="noopener noreferrer"
                >
                  <span>{copy.downloads.android.armv7}</span>
                </a>
                <a
                  className="hp-dl-btn"
                  href={`${RELEASE_BASE}/ttplay-android-x86_64.apk`}
                  target="_blank"
                  rel="noopener noreferrer"
                >
                  <span>{copy.downloads.android.x86_64}</span>
                </a>
              </div>
            </div>

            {/* iOS / iPadOS */}
            <div className={`hp-dl-card${visitorOS === 'ios' ? ' is-recommended' : ''}`}>
              <div>
                <div className="hp-dl-card-top">
                  <div className="hp-dl-icon">
                    <Tablet size={18} />
                  </div>
                  <div className="hp-dl-tags">
                    {visitorOS === 'ios' && (
                      <span className="hp-dl-rec-badge">{copy.downloads.recommendedBadge}</span>
                    )}
                    <span className="hp-dl-arch-tag">{copy.downloads.ios.archTag}</span>
                  </div>
                </div>
                <h3>{copy.downloads.ios.title}</h3>
                <p>{copy.downloads.ios.desc}</p>
              </div>
              <div className="hp-dl-links">
                <a
                  className="hp-dl-btn is-primary"
                  href={`${RELEASE_BASE}/ttplay-ios.ipa`}
                  target="_blank"
                  rel="noopener noreferrer"
                >
                  <span>{copy.downloads.ios.ipa}</span>
                  <Download size={13} />
                </a>
                <button
                  type="button"
                  className="hp-dl-btn"
                  onClick={() => setActiveDoc('tv')}
                >
                  <span>{copy.downloads.ios.tvosBtn}</span>
                </button>
              </div>
            </div>

            {/* Linux */}
            <div className={`hp-dl-card hp-dl-card-wide${visitorOS === 'linux' ? ' is-recommended' : ''}`}>
              <div>
                <div className="hp-dl-card-top">
                  <div className="hp-dl-icon">
                    <Terminal size={18} />
                  </div>
                  <div className="hp-dl-tags">
                    {visitorOS === 'linux' && (
                      <span className="hp-dl-rec-badge">{copy.downloads.recommendedBadge}</span>
                    )}
                    <div className="hp-arch-switch" role="group" aria-label="Linux Architecture">
                      <button
                        type="button"
                        className={linuxArch === 'x64' ? 'is-active' : ''}
                        onClick={() => setLinuxArch('x64')}
                      >
                        x64
                      </button>
                      <button
                        type="button"
                        className={linuxArch === 'arm64' ? 'is-active' : ''}
                        onClick={() => setLinuxArch('arm64')}
                      >
                        arm64
                      </button>
                    </div>
                  </div>
                </div>
                <h3>{copy.downloads.linux.title}</h3>
                <p>{copy.downloads.linux.desc}</p>
              </div>
              <div className="hp-dl-links">
                <a
                  className="hp-dl-btn is-primary"
                  href={`${RELEASE_BASE}/ttplay-linux-${linuxArch}.AppImage`}
                  target="_blank"
                  rel="noopener noreferrer"
                >
                  <span>.AppImage</span>
                  <Download size={13} />
                </a>
                <a
                  className="hp-dl-btn"
                  href={`${RELEASE_BASE}/ttplay-linux-${linuxArch}.flatpak`}
                  target="_blank"
                  rel="noopener noreferrer"
                >
                  <span>.flatpak</span>
                </a>
                <a
                  className="hp-dl-btn"
                  href={`${RELEASE_BASE}/ttplay-linux-${linuxArch}.deb`}
                  target="_blank"
                  rel="noopener noreferrer"
                >
                  <span>.deb</span>
                </a>
                <a
                  className="hp-dl-btn"
                  href={`${RELEASE_BASE}/ttplay-linux-${linuxArch}.rpm`}
                  target="_blank"
                  rel="noopener noreferrer"
                >
                  <span>.rpm</span>
                </a>
                <a
                  className="hp-dl-btn"
                  href={`${RELEASE_BASE}/ttplay-linux-${linuxArch}.pkg.tar.zst`}
                  target="_blank"
                  rel="noopener noreferrer"
                >
                  <span>.pkg.tar.zst</span>
                </a>
                <a
                  className="hp-dl-btn"
                  href={`${RELEASE_BASE}/ttplay-linux-${linuxArch}.tar.gz`}
                  target="_blank"
                  rel="noopener noreferrer"
                >
                  <span>.tar.gz</span>
                </a>
              </div>
            </div>
          </div>

          <div className="hp-dl-footer-bar">
            <span>{copy.downloads.footerPrompt}</span>
            <div className="hp-dl-footer-links">
              <a
                href="https://github.com/ttainet/TTPlay/releases"
                target="_blank"
                rel="noopener noreferrer"
              >
                <span>{copy.downloads.allReleases}</span>
                <ChevronRight size={14} />
              </a>
              <a
                href="https://github.com/ttainet/TTPlay#building-from-source"
                target="_blank"
                rel="noopener noreferrer"
              >
                <span>{copy.downloads.selfHostGuide}</span>
                <ChevronRight size={14} />
              </a>
            </div>
          </div>
        </section>

        {/* 7. 开源合规与自托管信任横幅 */}
        <section className="hp-trust-section hp-container">
          <div className="hp-trust-banner">
            <div className="hp-trust-text">
              <div className="hp-trust-badge">
                <Wifi size={14} />
                <span>{copy.trust.badge}</span>
              </div>
              <h3>{copy.trust.title}</h3>
              <p>
                {copy.trust.descBeforeLink}
                <a
                  href="https://github.com/edde746/plezy"
                  target="_blank"
                  rel="noopener noreferrer"
                >
                  {copy.trust.descLinkText}
                </a>
                {copy.trust.descMid}
                <code>{copy.trust.descCode}</code>
                {copy.trust.descAfterCode}
              </p>
            </div>
            <div className="hp-trust-actions">
              <Link className="hp-btn hp-btn-primary" to="/login">
                <span>{copy.trust.consoleBtn}</span>
                <ArrowRight size={16} />
              </Link>
              <a
                className="hp-btn hp-btn-secondary"
                href="https://github.com/ttainet/TTPlay"
                target="_blank"
                rel="noopener noreferrer"
              >
                <span>{copy.trust.githubBtn}</span>
                <ExternalLink size={15} />
              </a>
            </div>
          </div>
        </section>
      </main>

      {/* 8. 正式企业级页脚 */}
      <footer className="hp-footer">
        <div className="hp-container">
          <div className="hp-footer-top">
            <div className="hp-footer-brand">
              <a className="hp-footer-logo" href="#top">
                <img
                  src="/landing/ttplay-logo.webp"
                  alt="TTPlay Logo"
                  width={26}
                  height={26}
                  loading="lazy"
                  decoding="async"
                />
                <span>TTPlay</span>
              </a>
              <p className="hp-footer-desc">{copy.footer.desc}</p>
              <div className="hp-footer-socials">
                <a
                  className="hp-social-icon"
                  href="https://github.com/ttainet/TTPlay"
                  target="_blank"
                  rel="noopener noreferrer"
                  title="TTPlay GitHub"
                  aria-label="TTPlay GitHub"
                >
                  <svg viewBox="0 0 16 16" aria-hidden="true">
                    <path d="M8 0C3.58 0 0 3.58 0 8c0 3.54 2.29 6.53 5.47 7.59.4.07.55-.17.55-.38 0-.19-.01-.82-.01-1.49-2.01.37-2.53-.49-2.69-.94-.09-.23-.48-.94-.82-1.13-.28-.15-.68-.52-.01-.53.63-.01 1.08.58 1.23.82.72 1.21 1.87.87 2.33.66.07-.52.28-.87.51-1.07-1.78-.2-3.64-.89-3.64-3.95 0-.87.31-1.59.82-2.15-.08-.2-.36-1.02.08-2.12 0 0 .67-.21 2.2.82.64-.18 1.32-.27 2-.27s1.36.09 2 .27c1.53-1.04 2.2-.82 2.2-.82.44 1.1.16 1.92.08 2.12.51.56.82 1.27.82 2.15 0 3.07-1.87 3.75-3.65 3.95.29.25.54.73.54 1.48 0 1.07-.01 1.93-.01 2.2 0 .21.15.46.55.38A8.01 8.01 0 0 0 16 8c0-4.42-3.58-8-8-8Z" />
                  </svg>
                </a>
                <a
                  className="hp-social-icon"
                  href="https://www.ttai.net"
                  target="_blank"
                  rel="noopener noreferrer"
                  title="TTAI Official Site"
                  aria-label="TTAI Official Site"
                >
                  <svg viewBox="0 0 24 24" aria-hidden="true">
                    <path d="M12 2a10 10 0 1 0 10 10A10 10 0 0 0 12 2Zm6.93 9h-3.17a15.3 15.3 0 0 0-1.1-5A8.03 8.03 0 0 1 18.93 11ZM12 4.07c.83 1.2 1.5 3.12 1.76 6.93h-3.52C10.5 7.19 11.17 5.27 12 4.07ZM9.34 6a15.3 15.3 0 0 0-1.1 5H5.07A8.03 8.03 0 0 1 9.34 6ZM5.07 13h3.17a15.3 15.3 0 0 0 1.1 5A8.03 8.03 0 0 1 5.07 13ZM12 19.93c-.83-1.2-1.5-3.12-1.76-6.93h3.52c-.26 3.81-.93 5.73-1.76 6.93ZM14.66 18a15.3 15.3 0 0 0 1.1-5h3.17a8.03 8.03 0 0 1-4.27 5Z" />
                  </svg>
                </a>
              </div>
              <div className="hp-footer-email">{copy.footer.emailLabel}</div>
            </div>

            <div className="hp-footer-col">
              <h4>{copy.footer.colProduct}</h4>
              <ul>
                <li>
                  <a href="#download">{copy.footer.colProductLinks.downloads}</a>
                </li>
                <li>
                  <a
                    href={`${RELEASE_BASE}/ttplay-macos.dmg`}
                    target="_blank"
                    rel="noopener noreferrer"
                  >
                    {copy.footer.colProductLinks.macos}
                  </a>
                </li>
                <li>
                  <a
                    href={`${RELEASE_BASE}/ttplay-windows-installer.exe`}
                    target="_blank"
                    rel="noopener noreferrer"
                  >
                    {copy.footer.colProductLinks.windows}
                  </a>
                </li>
                <li>
                  <Link to="/login">{copy.footer.colProductLinks.console}</Link>
                </li>
              </ul>
            </div>

            <div className="hp-footer-col">
              <h4>{copy.footer.colGuide}</h4>
              <ul>
                <li>
                  <button type="button" onClick={() => setActiveDoc('tv')}>
                    {copy.footer.colGuideLinks.tv}
                  </button>
                </li>
                <li>
                  <button type="button" onClick={() => setActiveDoc('import')}>
                    {copy.footer.colGuideLinks.import}
                  </button>
                </li>
                <li>
                  <button type="button" onClick={() => setActiveDoc('player')}>
                    {copy.footer.colGuideLinks.player}
                  </button>
                </li>
              </ul>
            </div>

            <div className="hp-footer-col">
              <h4>{copy.footer.colCompliance}</h4>
              <ul>
                <li>
                  <button type="button" onClick={() => setActiveDoc('terms')}>
                    {copy.footer.colComplianceLinks.terms}
                  </button>
                </li>
                <li>
                  <button type="button" onClick={() => setActiveDoc('privacy')}>
                    {copy.footer.colComplianceLinks.privacy}
                  </button>
                </li>
                <li>
                  <a href="https://www.ttai.net" target="_blank" rel="noopener noreferrer">
                    {copy.footer.colComplianceLinks.aboutCorp}
                  </a>
                </li>
              </ul>
            </div>
          </div>

          <div className="hp-footer-bottom">
            <a
              className="hp-corp-badge"
              href="https://www.ttai.net"
              target="_blank"
              rel="noopener noreferrer"
            >
              <span>{copy.footer.corpName}</span>
              <span className="hp-corp-divider" />
              <span className="hp-corp-sub">TTPlay</span>
            </a>

            <div className="hp-footer-legal">
              <div className="hp-footer-legal-links">
                <a href="https://www.ttai.net" target="_blank" rel="noopener noreferrer">
                  {copy.footer.legalLinks.about}
                </a>
                <span>·</span>
                <button type="button" onClick={() => setActiveDoc('contact')}>
                  {copy.footer.legalLinks.support}
                </button>
                <span>·</span>
                <button type="button" onClick={() => setActiveDoc('terms')}>
                  {copy.footer.legalLinks.terms}
                </button>
                <span>·</span>
                <button type="button" onClick={() => setActiveDoc('privacy')}>
                  {copy.footer.legalLinks.privacy}
                </button>
                <span>·</span>
                <button type="button" onClick={() => setActiveDoc('contact')}>
                  {copy.footer.legalLinks.contact}
                </button>
                <span>·</span>
                <button type="button" onClick={() => setActiveDoc('contact')}>
                  {copy.footer.legalLinks.business}
                </button>
                <span>·</span>
                <a
                  href="https://github.com/ttainet/TTPlay"
                  target="_blank"
                  rel="noopener noreferrer"
                >
                  {copy.footer.legalLinks.github}
                </a>
              </div>
              <div className="hp-footer-copyright">
                <span>{copy.footer.copyright}</span>
                <a href="https://beian.miit.gov.cn/" target="_blank" rel="noopener noreferrer">
                  {copy.footer.icp}
                </a>
              </div>
            </div>
          </div>
        </div>
      </footer>

      {/* 文档与法务弹窗 */}
      {activeDoc && (
        <div
          className="hp-modal-backdrop"
          role="dialog"
          aria-modal="true"
          aria-labelledby="hp-doc-modal-title"
          onClick={() => setActiveDoc(null)}
        >
          <div className="hp-modal" onClick={(e) => e.stopPropagation()}>
            <div className="hp-modal-head">
              <h3 id="hp-doc-modal-title">{copy.docs[activeDoc].title}</h3>
              <button
                type="button"
                className="hp-modal-close"
                aria-label={copy.modalCloseLabel}
                onClick={() => setActiveDoc(null)}
              >
                <X size={16} />
              </button>
            </div>
            <div className="hp-modal-body">{copy.docs[activeDoc].content}</div>
          </div>
        </div>
      )}

      {/* 原图放大预览 Lightbox */}
      {lightbox && (
        <div
          className="hp-lightbox-backdrop"
          role="dialog"
          aria-modal="true"
          aria-label={lightbox.alt}
          onClick={() => setLightbox(null)}
        >
          <div className="hp-lightbox-inner" onClick={(e) => e.stopPropagation()}>
            <div className="hp-lightbox-bar">
              <span>{lightbox.caption}</span>
              <div className="hp-lightbox-controls">
                {typeof lightbox.showcaseIndex === 'number' && (
                  <>
                    <button
                      type="button"
                      className="hp-modal-close"
                      aria-label={copy.lightboxPrevLabel}
                      onClick={() => stepShowcaseLightbox(-1)}
                    >
                      <ChevronLeft size={16} />
                    </button>
                    <button
                      type="button"
                      className="hp-modal-close"
                      aria-label={copy.lightboxNextLabel}
                      onClick={() => stepShowcaseLightbox(1)}
                    >
                      <ChevronRight size={16} />
                    </button>
                  </>
                )}
                <button
                  type="button"
                  className="hp-modal-close"
                  aria-label={copy.lightboxCloseLabel}
                  onClick={() => setLightbox(null)}
                >
                  <X size={16} />
                </button>
              </div>
            </div>
            <div className="hp-lightbox-img-wrap">
              <img src={lightbox.src} alt={lightbox.alt} decoding="async" />
            </div>
          </div>
        </div>
      )}
    </div>
  );
};
