import React, { useEffect, useState } from 'react';
import { Link } from 'react-router-dom';
import {
  ArrowRight,
  ArrowUpRight,
  Check,
  ChevronRight,
  Cloud,
  Cpu,
  Download,
  ExternalLink,
  FolderOpen,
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
import './HomePage.css';

type InfoDocKey = 'tv' | 'import' | 'player' | 'terms' | 'privacy' | 'contact';
type ShowcaseKey = 'home' | 'library' | 'movie' | 'player' | 'mounts' | 'iptv' | 'music';
type DeviceKey = 'desktop' | 'pad' | 'phone' | 'tv';
type LinuxArch = 'x64' | 'arm64';

interface LightboxState {
  src: string;
  alt: string;
  caption: string;
}

const RELEASE_BASE = 'https://github.com/ttainet/TTPlay/releases/latest/download';

const SHOWCASE_TABS: Array<{
  key: ShowcaseKey;
  label: string;
  routeLabel: string;
  caption: string;
  image: string;
}> = [
  {
    key: 'home',
    label: '发现首页',
    routeLabel: 'ttplay://discover · 发现首页',
    caption: '影院级宽幅推荐、跨端继续观看队列与云端同步状态一目了然。',
    image: '/landing/v3-desktop-home.webp',
  },
  {
    key: 'library',
    label: '智能海报墙',
    routeLabel: 'ttplay://libraries · 海报墙视图',
    caption: '多片源统一归档展示，内置评分、画质角标、分集进度与复合筛选。',
    image: '/landing/v3-desktop-library.webp',
  },
  {
    key: 'movie',
    label: '多版本详情',
    routeLabel: 'ttplay://media/detail · 影片详情与多源聚合',
    caption: '自动聚合同一影片的云盘原盘、局域网 NAS 与外部服务器版本，一键切换起播。',
    image: '/landing/v3-desktop-movie.webp',
  },
  {
    key: 'player',
    label: '4K 播放内核',
    routeLabel: 'ttplay://player · 原生硬解与弹幕调校',
    caption: '基于 mpv / ExoPlayer 原生解码，配备极简悬浮播控栏、弹幕控制与音轨字幕切换。',
    image: '/landing/v3-desktop-player.webp',
  },
  {
    key: 'mounts',
    label: '片源与服务器',
    routeLabel: 'ttplay://sources · 云盘挂载与服务器中心',
    caption: '集中管理九大云盘 OAuth 授权、SMB / WebDAV 挂载及 Emby / Jellyfin / Plex 服务器。',
    image: '/landing/v3-desktop-mounts.webp',
  },
  {
    key: 'iptv',
    label: 'IPTV 直播',
    routeLabel: 'ttplay://live · IPTV 与 EPG 节目单',
    caption: '支持 M3U 多源订阅、EPG 电子节目单进度条、频道收藏与多线路无缝切换。',
    image: '/landing/v3-desktop-iptv.webp',
  },
  {
    key: 'music',
    label: '无损音乐',
    routeLabel: 'ttplay://music · 独立音频空间',
    caption: '24bit/96kHz FLAC 原码播放、滚动同步歌词、无间隙队列与桌面端迷你控台。',
    image: '/landing/v3-desktop-music.webp',
  },
];

const CLOUD_DRIVES: Array<{ name: string; tag: string; icon: string }> = [
  { name: '夸克网盘', tag: '扫码 / 飞牛 FN', icon: '/landing/drives/quark.png' },
  { name: '115 网盘', tag: 'OAuth 授权直连', icon: '/landing/drives/pan115.png' },
  { name: '123 云盘', tag: '高速直链并发', icon: '/landing/drives/pan123.png' },
  { name: '阿里云盘', tag: '原画直出播放', icon: '/landing/drives/aliyun.png' },
  { name: '百度网盘', tag: '云端片库挂载', icon: '/landing/drives/baidu.png' },
  { name: '天翼云盘', tag: '扫码登录挂载', icon: '/landing/drives/pan189.png' },
  { name: '中国移动云盘', tag: 'WebView 授权', icon: '/landing/drives/pan139.png' },
  { name: '光鸭云盘', tag: '直接授权挂载', icon: '/landing/drives/guangya.png' },
  { name: 'OneDrive', tag: '个人云盘直连', icon: '/landing/drives/onedrive.png' },
];

const MEDIA_SERVERS = [
  { name: 'Plex', desc: '原生直连认证、多服务器切换、合集与 Live TV / DVR 完整支持。' },
  { name: 'Jellyfin', desc: '开源媒体服务器直连，跨库聚合搜索、分季追更与进度回传。' },
  { name: 'Emby', desc: '多节点 Emby 资源统一纳入首页继续观看与详情页多版本选择器。' },
];

const LOCAL_AND_LIVE = [
  { name: 'SMB / NAS', desc: '群晖、极空间、威联通等局域网共享千兆内网直读。' },
  { name: 'WebDAV', desc: '兼容 Alist 等标准 WebDAV 协议与自定义挂载路径。' },
  { name: '本地文件夹', desc: '支持电脑与移动设备本地目录直接扫描入库播放。' },
  { name: 'IPTV 直播源', desc: '自定义 M3U 播放列表、EPG 节目单与多线路切换。' },
];

const ADVANCED_FEATURES = [
  {
    icon: Sparkles,
    title: '智能刮削与人工纠偏',
    desc: '内置 TMDB 元数据识别、清晰度与杜比视界角标自动提取；未匹配文件集中列队，一键搜索纠正。',
  },
  {
    icon: Radio,
    title: 'IPTV 直播与 EPG 节目单',
    desc: '支持 M3U 分组检索、正在播出进度条、下档预告、频道收藏以及多条清晰度线路即时切换。',
  },
  {
    icon: HardDrive,
    title: '离线缓存与后台队列',
    desc: '支持桌面与移动端离线任务队列、暂停恢复、仅 Wi-Fi 下载策略，并在重连后自动回传观看进度。',
  },
  {
    icon: Users,
    title: 'Watch Together 同步影厅',
    desc: '基于 Open Watch Party 协议的 6 位房间码联机观影，支持自建 Relay 中继与房主控制权交接。',
  },
  {
    icon: Terminal,
    title: '跨端遥控与 ttplay:// 深度链接',
    desc: '内置 TTPlay Remote 局域网遥控器，可通过 ttplay:// 协议联动快捷指令、桌面启动器与 Home Assistant。',
  },
  {
    icon: Palette,
    title: 'OLED 纯黑与六槽主题定制',
    desc: '出厂默认 OLED 纯黑与影院深色，同时提供清透浅色与六槽自定义调色盘编辑器，设备独立持久化。',
  },
];

const DEVICE_SHOWCASES: Record<
  DeviceKey,
  {
    label: string;
    osTags: string[];
    title: string;
    desc: string;
    highlights: string[];
    images: Array<{ src: string; alt: string; label: string }>;
  }
> = {
  desktop: {
    label: '桌面端 Desktop',
    osTags: ['Windows x64 / arm64', 'macOS Universal', 'Linux x64 / arm64'],
    title: '桌面级工程效率与影院沉浸感兼得',
    desc: '固定窄/宽可折叠侧栏配合面包屑顶栏与 Ctrl+K 全局检索，单页平铺设置中心让数百项播放与解码参数触手可及。',
    highlights: [
      '固定侧边导航与子页统一面包屑返回栏，消除多层嵌套跳转迷失',
      '单页平铺设置中心，支持关键词实时过滤与左侧锚点目录联动',
      '支持窗口/全屏无缝切换、快捷键自定义与桌面强制 TV 模式',
    ],
    images: [
      {
        src: '/landing/v3-desktop-home.webp',
        alt: 'TTPlay V3 桌面端发现首页界面',
        label: 'Desktop · 1920×1140 V3 界面',
      },
    ],
  },
  pad: {
    label: '平板端 Pad',
    osTags: ['iPadOS', 'Android 平板'],
    title: 'Touch-Desktop V3 融合触控布局',
    desc: '专为大尺寸触控屏幕调校，保留桌面端高密度信息效率的同时优化触控热区、横竖屏切换与片源手势浏览。',
    highlights: [
      '横屏侧栏展开即用，竖屏智能收敛，兼顾手持与支架观影姿态',
      '详情页与选集网格同步适配触控点按，支持防剧透模糊开关',
      '支持 iPadOS / Android 平板高刷流畅滚动与外接键鼠操作',
    ],
    images: [
      {
        src: '/landing/v3-pad-home.webp',
        alt: 'TTPlay V3 平板端发现首页界面',
        label: 'Pad · Touch-Desktop V3 横屏布局',
      },
    ],
  },
  phone: {
    label: '移动端 Phone',
    osTags: ['iOS', 'Android'],
    title: '液态玻璃浮动底栏，单手从容操控',
    desc: '采用悬浮毛玻璃导航胶囊与紧凑卡片排布，支持单手快速检索、扫一扫跨端授权登录以及高铁地铁离线追剧。',
    highlights: [
      'Liquid Glass 液态玻璃浮动底栏，下滑浏览沉浸通透不遮挡海报',
      '支持手机扫码授权 TV 端与桌面端登录，免除电视输入账号密码的繁琐',
      '内置独立竖屏海报墙、字母快速索引条与移动网络下载保护',
    ],
    images: [
      {
        src: '/landing/v3-phone-home.webp',
        alt: 'TTPlay V3 手机端发现首页',
        label: 'Phone · 发现首页与液态玻璃底栏',
      },
      {
        src: '/landing/v3-phone-library.webp',
        alt: 'TTPlay V3 手机端海报墙与字母索引',
        label: 'Phone · 海报墙与复合筛选',
      },
    ],
  },
  tv: {
    label: '客厅端 TV',
    osTags: ['Android TV', 'Apple TV (tvOS)'],
    title: '专为客厅十英尺视距重构的 D-Pad 焦点系统',
    desc: '极简暗色背景让海报与高光焦点在 4K OLED 电视上格外醒目，支持遥控器、键盘与游戏手柄全链路焦点导航。',
    highlights: [
      '选中下方海报自动联动顶部剧情简介与技术规格，视线无需频繁跳跃',
      '支持应用内刷新率自适应（23.976 / 24 / 60fps）与多声道源码直通',
      '通过手机端扫码配对即刻完成云账号与云盘同步，告别电视端复杂输入',
    ],
    images: [
      {
        src: '/landing/v3-tv-home.webp',
        alt: 'TTPlay V3 客厅 TV 端发现首页',
        label: 'TV · 10-Foot 沉浸焦点视图',
      },
    ],
  },
};

const INFO_DOCS: Record<InfoDocKey, { title: string; content: string }> = {
  tv: {
    title: 'TV 版安装与扫码登录指南',
    content:
      '1. Android TV / 智能电视与机顶盒：根据设备处理器架构下载对应 APK（arm64-v8a / armeabi-v7a / x86_64），通过 U 盘或局域网传输工具安装。\n2. Apple TV（tvOS）：可参考 GitHub 仓库构建指南自行编译打包部署。\n3. 跨端扫码授权：在 TV 端打开设置顶部登录页，使用已登录的手机端 TTPlay 扫描电视屏幕二维码，即可一键完成账号同步、片源凭证与观影记录对齐。',
  },
  import: {
    title: '片源挂载与媒体库管理说明',
    content:
      '1. 云盘与本地挂载：在客户端「片源与服务器」页面点击添加挂载，支持夸克网盘（含飞牛 FN）、115、123、阿里云盘、百度网盘、天翼云盘、移动云盘、光鸭云盘、OneDrive 以及 SMB/NAS、WebDAV 与本地文件夹。\n2. 扫描与刮削：新增挂载后执行增量扫描即可自动识别影视信息、生成海报墙并提取清晰度角标；未能自动匹配的条目可在「未匹配文件」中手动搜索纠偏。\n3. 外部服务器与直播：Plex、Jellyfin 与 Emby 在「外部媒体服务器」选项卡添加，IPTV M3U 订阅与 EPG 节目单在「TV」页面管理。',
  },
  player: {
    title: '播放器内核、字幕与解码说明',
    content:
      '• 双播放内核：Windows、macOS、Linux、iOS 与 tvOS 采用高性能 mpv 内核，Android 支持 ExoPlayer 与 mpv 按需切换，4K HDR10 与 Dolby Vision 支持原画直出。\n• 字幕与弹幕：支持 ASS / SSA / SRT / PGS 内封及外挂字幕完整渲染，可在「设置 → 字幕样式」实时预览字号、描边与背景透明度，并内置弹幕加载与显示调节。\n• 并发流与硬解：内置 Rust ttplay_stream 并发调度引擎与网盘直链无感续期；若遇到高码率片源掉帧，请在「播放与解码」中确认硬件解码已开启。',
  },
  terms: {
    title: '用户服务协议',
    content:
      '感谢您使用木易云智提供的 TTPlay 智能媒体库客户端及配套服务端软件。\n\n1. 软件定位：TTPlay 是一款个人私有媒体库整理与本地/网络影音播放工具，软件本身不提供、不存储亦不分发任何影视、音频或直播节目资源内容。\n2. 合规使用：用户在使用过程中所挂载或访问的本地存储、局域网 NAS、网盘文件及第三方媒体服务，均应符合所在国家或地区的法律法规与版权规范，由用户自行承担内容合法性责任。\n3. 开源许可：TTPlay 客户端与相关组件遵循 GNU GPL-3.0 开源协议发布，二次分发与修改须遵守对应开源许可条款与商标规范。',
  },
  privacy: {
    title: '隐私保护声明',
    content:
      '木易云智严格保护用户隐私与个人数据安全：\n\n1. 本地优先存储：离线使用模式下，您的媒体库索引、文件目录结构与本地播放设置均仅保存在您自己的终端设备中。\n2. 私有化云同步：当您登录官方或自托管的 media_library 服务端时，账号凭据、加密的云盘授权信息与跨端观看进度仅用于您本人多设备之间的同步服务，绝不向第三方出售、出租或共享。\n3. 诊断日志可控：客户端错误报告与运行日志仅在您主动触发上传或显式开启诊断功能时提交。',
  },
  contact: {
    title: '联系我们与商务合作',
    content:
      '运营主体：木易云智\n企业官网：https://www.ttai.net\n产品主页：https://play.ttai.net\n技术支持与商务联系：support@ttai.net\n开源仓库：https://github.com/ttainet/TTPlay',
  },
};

export const HomePage: React.FC = () => {
  const [activeDoc, setActiveDoc] = useState<InfoDocKey | null>(null);
  const [activeShowcase, setActiveShowcase] = useState<ShowcaseKey>('home');
  const [activeDevice, setActiveDevice] = useState<DeviceKey>('desktop');
  const [capSecondTab, setCapSecondTab] = useState<'subtitle' | 'music'>('subtitle');
  const [linuxArch, setLinuxArch] = useState<LinuxArch>('x64');
  const [mobileNavOpen, setMobileNavOpen] = useState(false);
  const [lightbox, setLightbox] = useState<LightboxState | null>(null);
  const [versionText, setVersionText] = useState('2.26.49');

  useEffect(() => {
    let cancelled = false;
    fetch('/api/v1/public/bootstrap')
      .then((res) => (res.ok ? res.json() : null))
      .then((data: { version?: string } | null) => {
        if (cancelled || !data?.version) return;
        const match = data.version.trim().match(/^(\d+\.\d+\.\d+)/);
        if (match) {
          setVersionText(match[1]);
        }
      })
      .catch(() => {
        // 静默回落默认正式版本号
      });
    return () => {
      cancelled = true;
    };
  }, []);

  useEffect(() => {
    if (!activeDoc && !lightbox && !mobileNavOpen) return;
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'Escape') {
        setActiveDoc(null);
        setLightbox(null);
        setMobileNavOpen(false);
      }
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [activeDoc, lightbox, mobileNavOpen]);

  const currentShowcase =
    SHOWCASE_TABS.find((t) => t.key === activeShowcase) ?? SHOWCASE_TABS[0];
  const currentDevice = DEVICE_SHOWCASES[activeDevice];

  const openLightbox = (src: string, alt: string, caption: string) => {
    setLightbox({ src, alt, caption });
  };

  return (
    <div className="ttplay-home">
      <div className="hp-ambient" aria-hidden="true" />

      <header className="hp-header">
        <div className="hp-container hp-nav">
          <a className="hp-brand" href="#top" onClick={() => setMobileNavOpen(false)}>
            <img src="/landing/ttplay.png" alt="TTPlay 图标" />
            <span className="hp-brand-name">TTPlay</span>
            <span className="hp-brand-badge">V3</span>
          </a>

          <nav className="hp-nav-links" aria-label="主导航">
            <a href="#showcase">界面预览</a>
            <a href="#sources">片源生态</a>
            <a href="#capabilities">核心能力</a>
            <a href="#devices">全端适配</a>
            <a href="#download">客户端下载</a>
          </nav>

          <div className="hp-nav-actions">
            <a
              className="hp-nav-gh"
              href="https://github.com/ttainet/TTPlay"
              target="_blank"
              rel="noopener noreferrer"
            >
              <svg viewBox="0 0 16 16" aria-hidden="true">
                <path d="M8 0C3.58 0 0 3.58 0 8c0 3.54 2.29 6.53 5.47 7.59.4.07.55-.17.55-.38 0-.19-.01-.82-.01-1.49-2.01.37-2.53-.49-2.69-.94-.09-.23-.48-.94-.82-1.13-.28-.15-.68-.52-.01-.53.63-.01 1.08.58 1.23.82.72 1.21 1.87.87 2.33.66.07-.52.28-.87.51-1.07-1.78-.2-3.64-.89-3.64-3.95 0-.87.31-1.59.82-2.15-.08-.2-.36-1.02.08-2.12 0 0 .67-.21 2.2.82.64-.18 1.32-.27 2-.27s1.36.09 2 .27c1.53-1.04 2.2-.82 2.2-.82.44 1.1.16 1.92.08 2.12.51.56.82 1.27.82 2.15 0 3.07-1.87 3.75-3.65 3.95.29.25.54.73.54 1.48 0 1.07-.01 1.93-.01 2.2 0 .21.15.46.55.38A8.01 8.01 0 0 0 16 8c0-4.42-3.58-8-8-8Z" />
              </svg>
              <span>GitHub</span>
            </a>
            <Link className="hp-nav-login" to="/login">
              云端控制台
            </Link>
            <a className="hp-nav-cta" href="#download">
              获取客户端
            </a>
            <button
              type="button"
              className="hp-nav-menu-btn"
              aria-label={mobileNavOpen ? '关闭菜单' : '打开菜单'}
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
              <nav className="hp-mobile-links" aria-label="移动端导航">
                <a href="#showcase" onClick={() => setMobileNavOpen(false)}>界面预览</a>
                <a href="#sources" onClick={() => setMobileNavOpen(false)}>片源生态</a>
                <a href="#capabilities" onClick={() => setMobileNavOpen(false)}>核心能力</a>
                <a href="#devices" onClick={() => setMobileNavOpen(false)}>全端适配</a>
                <a href="#download" onClick={() => setMobileNavOpen(false)}>客户端下载</a>
              </nav>
              <div className="hp-mobile-actions">
                <Link
                  className="hp-btn hp-btn-secondary"
                  to="/login"
                  onClick={() => setMobileNavOpen(false)}
                >
                  登录云端控制台
                </Link>
                <a
                  className="hp-btn hp-btn-primary"
                  href="#download"
                  onClick={() => setMobileNavOpen(false)}
                >
                  下载客户端
                </a>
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
            <span>TTPlay V3 · 正式版 v{versionText}</span>
          </div>

          <h1>
            专为私有影音打造的
            <br />
            全平台原生影院系统
          </h1>

          <p className="hp-subtitle">
            一站聚合 Plex、Jellyfin、Emby、九大云盘与 NAS 局域网存储。依托 V3
            影院级界面体系、Rust 原生并发流引擎与 4K HDR 杜比视界直放能力，跨桌面、平板、手机与客厅大屏呈现一致的观影体验。
          </p>

          <div className="hp-hero-actions">
            <a className="hp-btn hp-btn-primary" href="#download">
              <Download size={17} />
              <span>下载客户端</span>
            </a>
            <Link className="hp-btn hp-btn-secondary" to="/login">
              <span>登录云端控制台</span>
              <ArrowRight size={16} />
            </Link>
            <a
              className="hp-btn hp-btn-outline"
              href="https://github.com/ttainet/TTPlay"
              target="_blank"
              rel="noopener noreferrer"
            >
              <span>开源仓库</span>
              <ArrowUpRight size={16} />
            </a>
          </div>

          {/* V3 交互展台 */}
          <div id="showcase" className="hp-showcase-wrap">
            <div className="hp-showcase-tabs" role="tablist" aria-label="TTPlay V3 界面切换">
              {SHOWCASE_TABS.map((tab) => {
                const active = tab.key === activeShowcase;
                return (
                  <button
                    key={tab.key}
                    type="button"
                    role="tab"
                    aria-selected={active}
                    className={`hp-showcase-tab${active ? ' is-active' : ''}`}
                    onClick={() => setActiveShowcase(tab.key)}
                  >
                    {tab.label}
                  </button>
                );
              })}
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
                      `TTPlay V3 ${currentShowcase.label}界面`,
                      `${currentShowcase.label} — ${currentShowcase.caption}`,
                    )
                  }
                >
                  <Maximize2 size={13} />
                  <span>放大查看</span>
                </button>
              </div>
              <div
                className="hp-window-viewport"
                role="button"
                tabIndex={0}
                aria-label={`放大查看${currentShowcase.label}截图`}
                onClick={() =>
                  openLightbox(
                    currentShowcase.image,
                    `TTPlay V3 ${currentShowcase.label}界面`,
                    `${currentShowcase.label} — ${currentShowcase.caption}`,
                  )
                }
                onKeyDown={(e) => {
                  if (e.key === 'Enter' || e.key === ' ') {
                    e.preventDefault();
                    openLightbox(
                      currentShowcase.image,
                      `TTPlay V3 ${currentShowcase.label}界面`,
                      `${currentShowcase.label} — ${currentShowcase.caption}`,
                    );
                  }
                }}
              >
                <img
                  key={currentShowcase.key}
                  src={currentShowcase.image}
                  alt={`TTPlay V3 ${currentShowcase.label}界面`}
                />
              </div>
              <div className="hp-window-caption">
                <span className="hp-caption-tag">01 · INTERFACE</span>
                <span>{currentShowcase.caption}</span>
              </div>
            </div>
          </div>

          {/* 关键指标横栏 */}
          <div className="hp-metrics-bar">
            <div className="hp-metric-item">
              <div className="hp-metric-value">7 大系统平台</div>
              <div className="hp-metric-label">Windows · macOS · Linux · iOS · iPadOS · Android · TV</div>
            </div>
            <div className="hp-metric-item">
              <div className="hp-metric-value">9+ 主流云盘</div>
              <div className="hp-metric-label">OAuth / 扫码直连挂载，服务端集中托管续期</div>
            </div>
            <div className="hp-metric-item">
              <div className="hp-metric-value">4K HDR · DV</div>
              <div className="hp-metric-label">mpv / ExoPlayer 双核原生硬解与直通音频</div>
            </div>
            <div className="hp-metric-item">
              <div className="hp-metric-value">GPL-3.0 开源</div>
              <div className="hp-metric-label">源码透明可审计，支持私有化自托管服务端</div>
            </div>
          </div>
        </section>

        {/* 3. 全域片源生态矩阵 */}
        <section id="sources" className="hp-section hp-container">
          <div className="hp-section-head">
            <span className="hp-eyebrow">02 · ECOSYSTEM</span>
            <h2>全域片源生态，打破存储孤岛</h2>
            <p>
              无论是专业媒体服务器、多款国内主流云盘，还是家庭 NAS 与本地目录，均可在同一座影库中统一刮削、检索与续播。
            </p>
          </div>

          <div className="hp-eco-grid">
            <div className="hp-eco-card">
              <div className="hp-eco-card-head">
                <div className="hp-eco-icon">
                  <Server size={18} />
                </div>
                <div>
                  <h3>主流媒体服务器</h3>
                  <span>多实例并行直连 · 跨库检索与续播合并</span>
                </div>
              </div>
              <div className="hp-server-list">
                {MEDIA_SERVERS.map((srv) => (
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
                  <h3>九大云盘原生直放</h3>
                  <span>官方 OAuth / 扫码授权 · 直链并发加速与无感续期</span>
                </div>
              </div>
              <div className="hp-drives-grid">
                {CLOUD_DRIVES.map((drive) => (
                  <div key={drive.name} className="hp-drive-item">
                    <img src={drive.icon} alt={`${drive.name}图标`} />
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
                  <h3>局域网存储、本地文件夹与直播订阅</h3>
                  <span>NAS 直读 · 标准协议挂载 · M3U / EPG 电子节目单</span>
                </div>
              </div>
              <div className="hp-local-grid">
                {LOCAL_AND_LIVE.map((item) => (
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
            <span className="hp-eyebrow">03 · CORE ENGINE</span>
            <h2>以原生工程素养，重构流畅与清晰度上限</h2>
            <p>
              底层集成 Rust 流媒体调度与双端原生渲染内核，将影院级画质、专业字幕工坊与私有云同步融为一体。
            </p>
          </div>

          <div className="hp-cap-rows">
            {/* Row 1 */}
            <div className="hp-cap-row">
              <div className="hp-cap-text">
                <div className="hp-cap-kicker">
                  <Cpu size={15} />
                  <span>TTPLAY_STREAM · 原生双核架构</span>
                </div>
                <h3>Rust 并发流调度与 4K HDR 双内核</h3>
                <p>
                  内置自研 <code>ttplay_stream</code> Rust 引擎，针对高码率原盘与网盘直链进行多线程分片预取、播放需求优先调度与凭据无感续期；桌面与 Apple 端搭载 <strong>mpv</strong>，Android 支持 <strong>ExoPlayer</strong> 与 mpv 自由切换。
                </p>
                <ul className="hp-cap-list">
                  <li>
                    <Check size={15} />
                    <span>原生硬解 HEVC / AV1 / VP9，支持 4K HDR10 与 Dolby Vision 直出</span>
                  </li>
                  <li>
                    <Check size={15} />
                    <span>支持多声道音频源码直通、帧率自适应屏幕刷新率与 Anime4K 超分着色器</span>
                  </li>
                  <li>
                    <Check size={15} />
                    <span>0.25x–8x 精细倍速、片头片尾智能跳过、画中画及外置播放器进度同步</span>
                  </li>
                </ul>
              </div>
              <div className="hp-cap-media">
                <button
                  type="button"
                  className="hp-media-frame"
                  onClick={() =>
                    openLightbox(
                      '/landing/v3-desktop-player.webp',
                      'TTPlay V3 4K HDR 播放器界面',
                      '原生硬解播放视口 · 支持实时弹幕与悬浮播控栏',
                    )
                  }
                >
                  <img src="/landing/v3-desktop-player.webp" alt="TTPlay V3 4K 播放器与弹幕效果" />
                  <span className="hp-media-zoom-pill">
                    <Maximize2 size={13} />
                    <span>预览大图</span>
                  </span>
                </button>
              </div>
            </div>

            {/* Row 2 (可切换字幕与音乐) */}
            <div className="hp-cap-row is-reverse">
              <div className="hp-cap-text">
                <div className="hp-cap-kicker">
                  {capSecondTab === 'subtitle' ? <Subtitles size={15} /> : <Music size={15} />}
                  <span>VISUAL &amp; AUDIO CRAFT · 视听工坊</span>
                </div>
                <h3>专业字幕实时预览与无损音乐空间</h3>
                <p>
                  不仅针对影视打造了覆盖 ASS / SSA / SRT / PGS 的字幕渲染与暗夜剧场实时调参工坊，更内置独立的高解析音频空间，让私藏 FLAC 母带同样拥有仪式感。
                </p>

                <div className="hp-inline-switch" role="tablist" aria-label="视听细节切换">
                  <button
                    type="button"
                    role="tab"
                    aria-selected={capSecondTab === 'subtitle'}
                    className={capSecondTab === 'subtitle' ? 'is-active' : ''}
                    onClick={() => setCapSecondTab('subtitle')}
                  >
                    <Subtitles size={14} />
                    <span>字幕实时预览</span>
                  </button>
                  <button
                    type="button"
                    role="tab"
                    aria-selected={capSecondTab === 'music'}
                    className={capSecondTab === 'music' ? 'is-active' : ''}
                    onClick={() => setCapSecondTab('music')}
                  >
                    <Music size={14} />
                    <span>无损音乐空间</span>
                  </button>
                </div>

                {capSecondTab === 'subtitle' ? (
                  <ul className="hp-cap-list">
                    <li>
                      <Check size={15} />
                      <span>字号、描边、阴影、背景透明度及位置实时同屏预览，所见即所得</span>
                    </li>
                    <li>
                      <Check size={15} />
                      <span>完整 ASS/SSA 特效排版渲染，并支持在线字幕匹配与外挂编码切换</span>
                    </li>
                    <li>
                      <Check size={15} />
                      <span>内置弹幕显示密度、不透明度与播放区域精细化调节</span>
                    </li>
                  </ul>
                ) : (
                  <ul className="hp-cap-list">
                    <li>
                      <Check size={15} />
                      <span>支持 24bit/96kHz FLAC 等原始无损与多档码率自适应串流</span>
                    </li>
                    <li>
                      <Check size={15} />
                      <span>黑胶唱片视觉与逐行同步歌词展示，支持桌面迷你播放器控制</span>
                    </li>
                    <li>
                      <Check size={15} />
                      <span>支持无缝切歌、待播队列整理、睡眠定时及离线专辑缓存</span>
                    </li>
                  </ul>
                )}
              </div>

              <div className="hp-cap-media">
                {capSecondTab === 'subtitle' ? (
                  <button
                    type="button"
                    className="hp-media-frame"
                    onClick={() =>
                      openLightbox(
                        '/landing/v3-desktop-subtitle.webp',
                        'TTPlay V3 字幕样式实时预览界面',
                        '暗夜剧场实时预览 · 调整参数即刻同步字体描边与背景效果',
                      )
                    }
                  >
                    <img src="/landing/v3-desktop-subtitle.webp" alt="TTPlay V3 字幕样式实时预览界面" />
                    <span className="hp-media-zoom-pill">
                      <Maximize2 size={13} />
                      <span>预览大图</span>
                    </span>
                  </button>
                ) : (
                  <button
                    type="button"
                    className="hp-media-frame"
                    onClick={() =>
                      openLightbox(
                        '/landing/v3-desktop-music.webp',
                        'TTPlay V3 无损音乐播放界面',
                        '独立音乐空间 · 24bit/96kHz FLAC 原码播放与同步歌词',
                      )
                    }
                  >
                    <img src="/landing/v3-desktop-music.webp" alt="TTPlay V3 无损音乐播放界面" />
                    <span className="hp-media-zoom-pill">
                      <Maximize2 size={13} />
                      <span>预览大图</span>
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
                  <span>LOCAL-FIRST &amp; MEDIA_LIBRARY</span>
                </div>
                <h3>本地优先架构与自托管云同步</h3>
                <p>
                  片库索引优先落盘本机，启动即秒开浏览；登录官方服务或私有部署的 Go + React <code>media_library</code> 服务端后，所有挂载配置、观看记录、进度续播与成员偏好自动云端对齐。
                </p>
                <ul className="hp-cap-list">
                  <li>
                    <Check size={15} />
                    <span>单页平铺设置中心，支持跨设备手机扫码一键授权登录</span>
                  </li>
                  <li>
                    <Check size={15} />
                    <span>云端安全托管网盘 OAuth 令牌，新增设备无需反复扫码绑盘</span>
                  </li>
                  <li>
                    <Check size={15} />
                    <span>配套完整 Web 管理控制台，可管理成员账号、设备在线态与日志诊断</span>
                  </li>
                </ul>
              </div>
              <div className="hp-cap-media">
                <button
                  type="button"
                  className="hp-media-frame"
                  onClick={() =>
                    openLightbox(
                      '/landing/v3-desktop-settings.webp',
                      'TTPlay V3 单页平铺设置与云同步界面',
                      '账号与工作区云端对齐 · 单页平铺结构快速定位任意设置项',
                    )
                  }
                >
                  <img src="/landing/v3-desktop-settings.webp" alt="TTPlay V3 单页平铺设置与云同步界面" />
                  <span className="hp-media-zoom-pill">
                    <Maximize2 size={13} />
                    <span>预览大图</span>
                  </span>
                </button>
              </div>
            </div>
          </div>

          {/* 六大进阶特性网格 */}
          <div className="hp-adv-grid">
            {ADVANCED_FEATURES.map((feat) => {
              const Icon = feat.icon;
              return (
                <div key={feat.title} className="hp-adv-card">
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
            <span className="hp-eyebrow">04 · MULTI-PLATFORM</span>
            <h2>四端专属设计，同源品质一脉相承</h2>
            <p>
              不止于简单的屏幕自适应，TTPlay V3 为键鼠桌面、大屏平板、单手移动端与十英尺电视遥控交互分别打磨了专属形态。
            </p>
          </div>

          <div className="hp-device-tabs" role="tablist" aria-label="终端形态切换">
            <button
              type="button"
              role="tab"
              aria-selected={activeDevice === 'desktop'}
              className={`hp-device-tab${activeDevice === 'desktop' ? ' is-active' : ''}`}
              onClick={() => setActiveDevice('desktop')}
            >
              <Monitor size={15} />
              <span>桌面端 Desktop</span>
            </button>
            <button
              type="button"
              role="tab"
              aria-selected={activeDevice === 'pad'}
              className={`hp-device-tab${activeDevice === 'pad' ? ' is-active' : ''}`}
              onClick={() => setActiveDevice('pad')}
            >
              <Tablet size={15} />
              <span>平板端 Pad</span>
            </button>
            <button
              type="button"
              role="tab"
              aria-selected={activeDevice === 'phone'}
              className={`hp-device-tab${activeDevice === 'phone' ? ' is-active' : ''}`}
              onClick={() => setActiveDevice('phone')}
            >
              <Smartphone size={15} />
              <span>移动端 Phone</span>
            </button>
            <button
              type="button"
              role="tab"
              aria-selected={activeDevice === 'tv'}
              className={`hp-device-tab${activeDevice === 'tv' ? ' is-active' : ''}`}
              onClick={() => setActiveDevice('tv')}
            >
              <Tv size={15} />
              <span>客厅端 TV</span>
            </button>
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
                  <img src={img.src} alt={img.alt} />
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
            <span className="hp-eyebrow">05 · DOWNLOADS</span>
            <h2>全平台官方客户端下载</h2>
            <p>
              所有安装包均由 GitHub Releases 官方构建产物直链分发，纯净无广告、无捆绑组件。
            </p>
          </div>

          <div className="hp-dl-grid">
            {/* Windows */}
            <div className="hp-dl-card">
              <div>
                <div className="hp-dl-card-top">
                  <div className="hp-dl-icon">
                    <Monitor size={18} />
                  </div>
                  <span className="hp-dl-arch-tag">x64 · arm64</span>
                </div>
                <h3>Windows</h3>
                <p>搭载 DirectComposition 视频合成补丁与便携自更新启动器，支持硬解 4K HDR。</p>
              </div>
              <div className="hp-dl-links">
                <a
                  className="hp-dl-btn is-primary"
                  href={`${RELEASE_BASE}/ttplay-windows-installer.exe`}
                  target="_blank"
                  rel="noopener noreferrer"
                >
                  <span>安装程序 (.exe)</span>
                  <Download size={13} />
                </a>
                <a
                  className="hp-dl-btn"
                  href={`${RELEASE_BASE}/ttplay-windows-x64-portable.7z`}
                  target="_blank"
                  rel="noopener noreferrer"
                >
                  <span>便携版 x64 (.7z)</span>
                </a>
                <a
                  className="hp-dl-btn"
                  href={`${RELEASE_BASE}/ttplay-windows-arm64-portable.7z`}
                  target="_blank"
                  rel="noopener noreferrer"
                >
                  <span>便携版 arm64 (.7z)</span>
                </a>
              </div>
            </div>

            {/* macOS */}
            <div className="hp-dl-card">
              <div>
                <div className="hp-dl-card-top">
                  <div className="hp-dl-icon">
                    <Laptop size={18} />
                  </div>
                  <span className="hp-dl-arch-tag">Universal (M / Intel)</span>
                </div>
                <h3>macOS</h3>
                <p>原生通用二进制包，支持 Apple Silicon 与 Intel 芯片、杜比视界直出及画中画。</p>
              </div>
              <div className="hp-dl-links">
                <a
                  className="hp-dl-btn is-primary"
                  href={`${RELEASE_BASE}/ttplay-macos.dmg`}
                  target="_blank"
                  rel="noopener noreferrer"
                >
                  <span>通用安装包 (.dmg)</span>
                  <Download size={13} />
                </a>
              </div>
            </div>

            {/* Android / TV */}
            <div className="hp-dl-card">
              <div>
                <div className="hp-dl-card-top">
                  <div className="hp-dl-icon">
                    <Smartphone size={18} />
                  </div>
                  <span className="hp-dl-arch-tag">手机 · 平板 · TV</span>
                </div>
                <h3>Android / Android TV</h3>
                <p>同一 APK 完整适配移动端触控、Pad 融合布局以及智能电视与机顶盒遥控器焦点操作。</p>
              </div>
              <div className="hp-dl-links">
                <a
                  className="hp-dl-btn is-primary"
                  href={`${RELEASE_BASE}/ttplay-android-arm64-v8a.apk`}
                  target="_blank"
                  rel="noopener noreferrer"
                >
                  <span>ARM64 推荐版</span>
                  <Download size={13} />
                </a>
                <a
                  className="hp-dl-btn"
                  href={`${RELEASE_BASE}/ttplay-android-armeabi-v7a.apk`}
                  target="_blank"
                  rel="noopener noreferrer"
                >
                  <span>armeabi-v7a</span>
                </a>
                <a
                  className="hp-dl-btn"
                  href={`${RELEASE_BASE}/ttplay-android-x86_64.apk`}
                  target="_blank"
                  rel="noopener noreferrer"
                >
                  <span>x86_64</span>
                </a>
              </div>
            </div>

            {/* iOS / iPadOS */}
            <div className="hp-dl-card">
              <div>
                <div className="hp-dl-card-top">
                  <div className="hp-dl-icon">
                    <Tablet size={18} />
                  </div>
                  <span className="hp-dl-arch-tag">iOS · iPadOS · tvOS</span>
                </div>
                <h3>iOS / iPadOS</h3>
                <p>提供未签名 .ipa 安装包（需自签安装）；Apple TV（tvOS）端支持通过源码构建部署。</p>
              </div>
              <div className="hp-dl-links">
                <a
                  className="hp-dl-btn is-primary"
                  href={`${RELEASE_BASE}/ttplay-ios.ipa`}
                  target="_blank"
                  rel="noopener noreferrer"
                >
                  <span>iOS 安装包 (.ipa)</span>
                  <Download size={13} />
                </a>
                <button
                  type="button"
                  className="hp-dl-btn"
                  onClick={() => setActiveDoc('tv')}
                >
                  <span>tvOS 说明</span>
                </button>
              </div>
            </div>

            {/* Linux */}
            <div className="hp-dl-card hp-dl-card-wide">
              <div>
                <div className="hp-dl-card-top">
                  <div className="hp-dl-icon">
                    <Terminal size={18} />
                  </div>
                  <div className="hp-arch-switch" role="group" aria-label="Linux 架构选择">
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
                <h3>Linux 桌面端</h3>
                <p>提供 AppImage、Flatpak（支持 Wayland 视频渲染）、Debian、RPM、Arch 与源码压缩包。</p>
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
            <span>需要获取历史版本、校验文件或私有化部署指南？</span>
            <div className="hp-dl-footer-links">
              <a
                href="https://github.com/ttainet/TTPlay/releases"
                target="_blank"
                rel="noopener noreferrer"
              >
                <span>查看 GitHub Releases 全部版本</span>
                <ChevronRight size={14} />
              </a>
              <a
                href="https://github.com/ttainet/TTPlay#building-from-source"
                target="_blank"
                rel="noopener noreferrer"
              >
                <span>服务端自托管与源码构建指南</span>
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
                <span>开源透明 · 私有化部署</span>
              </div>
              <h3>代码完全透明，媒体主权始终归你</h3>
              <p>
                TTPlay 基于开源项目{' '}
                <a
                  href="https://github.com/edde746/plezy"
                  target="_blank"
                  rel="noopener noreferrer"
                >
                  Plezy
                </a>{' '}
                二次开发，遵循 GNU GPL-3.0 协议开放源码；软件本身纯净无广告、不内置任何影视内容，并支持将{' '}
                <code>media_library</code> 服务端完全部署至您的私有服务器。
              </p>
            </div>
            <div className="hp-trust-actions">
              <Link className="hp-btn hp-btn-primary" to="/login">
                <span>进入云端控制台</span>
                <ArrowRight size={16} />
              </Link>
              <a
                className="hp-btn hp-btn-secondary"
                href="https://github.com/ttainet/TTPlay"
                target="_blank"
                rel="noopener noreferrer"
              >
                <span>访问 GitHub</span>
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
                <img src="/landing/ttplay.png" alt="TTPlay 图标" />
                <span>TTPlay</span>
              </a>
              <p className="hp-footer-desc">
                木易云智旗下全平台智能媒体库与原生影音播放器，致力于为个人与家庭提供秩序井然的私有影院体验。
              </p>
              <div className="hp-footer-socials">
                <a
                  className="hp-social-icon"
                  href="https://github.com/ttainet/TTPlay"
                  target="_blank"
                  rel="noopener noreferrer"
                  title="TTPlay GitHub 仓库"
                  aria-label="TTPlay GitHub 仓库"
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
                  title="木易云智官网"
                  aria-label="木易云智官网"
                >
                  <svg viewBox="0 0 24 24" aria-hidden="true">
                    <path d="M12 2a10 10 0 1 0 10 10A10 10 0 0 0 12 2Zm6.93 9h-3.17a15.3 15.3 0 0 0-1.1-5A8.03 8.03 0 0 1 18.93 11ZM12 4.07c.83 1.2 1.5 3.12 1.76 6.93h-3.52C10.5 7.19 11.17 5.27 12 4.07ZM9.34 6a15.3 15.3 0 0 0-1.1 5H5.07A8.03 8.03 0 0 1 9.34 6ZM5.07 13h3.17a15.3 15.3 0 0 0 1.1 5A8.03 8.03 0 0 1 5.07 13ZM12 19.93c-.83-1.2-1.5-3.12-1.76-6.93h3.52c-.26 3.81-.93 5.73-1.76 6.93ZM14.66 18a15.3 15.3 0 0 0 1.1-5h3.17a8.03 8.03 0 0 1-4.27 5Z" />
                  </svg>
                </a>
              </div>
              <div className="hp-footer-email">支持与商务邮箱：support@ttai.net</div>
            </div>

            <div className="hp-footer-col">
              <h4>产品与下载</h4>
              <ul>
                <li><a href="#download">全平台下载中心</a></li>
                <li>
                  <a
                    href={`${RELEASE_BASE}/ttplay-macos.dmg`}
                    target="_blank"
                    rel="noopener noreferrer"
                  >
                    macOS 通用版
                  </a>
                </li>
                <li>
                  <a
                    href={`${RELEASE_BASE}/ttplay-windows-installer.exe`}
                    target="_blank"
                    rel="noopener noreferrer"
                  >
                    Windows 安装版
                  </a>
                </li>
                <li><Link to="/login">媒体库控制台</Link></li>
              </ul>
            </div>

            <div className="hp-footer-col">
              <h4>使用指南</h4>
              <ul>
                <li><button type="button" onClick={() => setActiveDoc('tv')}>TV 版安装教程</button></li>
                <li><button type="button" onClick={() => setActiveDoc('import')}>片源与云盘挂载</button></li>
                <li><button type="button" onClick={() => setActiveDoc('player')}>播放器与字幕说明</button></li>
              </ul>
            </div>

            <div className="hp-footer-col">
              <h4>主体与合规</h4>
              <ul>
                <li><button type="button" onClick={() => setActiveDoc('terms')}>用户服务协议</button></li>
                <li><button type="button" onClick={() => setActiveDoc('privacy')}>隐私保护声明</button></li>
                <li><a href="https://www.ttai.net" target="_blank" rel="noopener noreferrer">关于木易云智</a></li>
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
              <span>木易云智</span>
              <span className="hp-corp-divider" />
              <span className="hp-corp-sub">TTPlay</span>
            </a>

            <div className="hp-footer-legal">
              <div className="hp-footer-legal-links">
                <a href="https://www.ttai.net" target="_blank" rel="noopener noreferrer">公司简介</a>
                <span>·</span>
                <button type="button" onClick={() => setActiveDoc('contact')}>客户服务</button>
                <span>·</span>
                <button type="button" onClick={() => setActiveDoc('terms')}>用户协议</button>
                <span>·</span>
                <button type="button" onClick={() => setActiveDoc('privacy')}>隐私政策</button>
                <span>·</span>
                <button type="button" onClick={() => setActiveDoc('contact')}>联系我们</button>
                <span>·</span>
                <button type="button" onClick={() => setActiveDoc('contact')}>商务合作</button>
                <span>·</span>
                <a
                  href="https://github.com/ttainet/TTPlay"
                  target="_blank"
                  rel="noopener noreferrer"
                >
                  GitHub 开源
                </a>
              </div>
              <div className="hp-footer-copyright">
                <span>木易云智版权所有 © 2026</span>
                <a
                  href="https://beian.miit.gov.cn/"
                  target="_blank"
                  rel="noopener noreferrer"
                >
                  鄂ICP备2026071187号-1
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
              <h3 id="hp-doc-modal-title">{INFO_DOCS[activeDoc].title}</h3>
              <button
                type="button"
                className="hp-modal-close"
                aria-label="关闭弹窗"
                onClick={() => setActiveDoc(null)}
              >
                <X size={16} />
              </button>
            </div>
            <div className="hp-modal-body">{INFO_DOCS[activeDoc].content}</div>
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
              <button
                type="button"
                className="hp-modal-close"
                aria-label="关闭大图预览"
                onClick={() => setLightbox(null)}
              >
                <X size={16} />
              </button>
            </div>
            <div className="hp-lightbox-img-wrap">
              <img src={lightbox.src} alt={lightbox.alt} />
            </div>
          </div>
        </div>
      )}
    </div>
  );
};
