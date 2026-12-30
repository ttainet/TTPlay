export type HomeLang = 'zh' | 'en';
export type InfoDocKey = 'tv' | 'import' | 'player' | 'terms' | 'privacy' | 'contact';
export type ShowcaseKey = 'home' | 'library' | 'movie' | 'player' | 'mounts' | 'iptv' | 'music';
export type DeviceKey = 'desktop' | 'pad' | 'phone' | 'tv';
export type VisitorOS = 'windows' | 'macos' | 'android' | 'ios' | 'linux' | null;

export interface ShowcaseTabItem {
  key: ShowcaseKey;
  label: string;
  routeLabel: string;
  caption: string;
  image: string;
}

export interface DriveItem {
  name: string;
  tag: string;
  icon: string;
}

export interface DeviceShowcaseItem {
  label: string;
  osTags: string[];
  title: string;
  desc: string;
  highlights: string[];
  images: Array<{ src: string; alt: string; label: string }>;
}

export interface HomeCopy {
  pageTitle: string;
  htmlLang: string;
  nav: {
    showcase: string;
    sources: string;
    capabilities: string;
    devices: string;
    download: string;
    github: string;
    console: string;
    getClient: string;
    mobileConsole: string;
    mobileDownload: string;
    openMenu: string;
    closeMenu: string;
    langSwitchLabel: string;
    langSwitchText: string;
  };
  hero: {
    badgePrefix: string;
    titleLine1: string;
    titleLine2: string;
    subtitle: string;
    downloadBtn: string;
    consoleBtn: string;
    repoBtn: string;
    zoomBtn: string;
    zoomAriaPrefix: string;
    interfaceTag: string;
    metrics: Array<{ value: string; label: string }>;
  };
  showcaseTabs: ShowcaseTabItem[];
  sources: {
    eyebrow: string;
    title: string;
    subtitle: string;
    serversTitle: string;
    serversSub: string;
    servers: Array<{ name: string; desc: string }>;
    drivesTitle: string;
    drivesSub: string;
    drives: DriveItem[];
    localTitle: string;
    localSub: string;
    localItems: Array<{ name: string; desc: string }>;
  };
  capabilities: {
    eyebrow: string;
    title: string;
    subtitle: string;
    previewLarge: string;
    row1: {
      kicker: string;
      title: string;
      descBeforeCode: string;
      descCode: string;
      descMid: string;
      descBold1: string;
      descMid2: string;
      descBold2: string;
      descEnd: string;
      bullets: string[];
      alt: string;
      caption: string;
    };
    row2: {
      kicker: string;
      title: string;
      desc: string;
      tabSubtitle: string;
      tabMusic: string;
      subtitleBullets: string[];
      musicBullets: string[];
      subtitleAlt: string;
      subtitleCaption: string;
      musicAlt: string;
      musicCaption: string;
    };
    row3: {
      kicker: string;
      title: string;
      descBeforeCode: string;
      descCode: string;
      descAfterCode: string;
      bullets: string[];
      alt: string;
      caption: string;
    };
    advanced: Array<{
      id: 'scrape' | 'iptv' | 'offline' | 'party' | 'remote' | 'theme';
      title: string;
      desc: string;
    }>;
  };
  devices: {
    eyebrow: string;
    title: string;
    subtitle: string;
    items: Record<DeviceKey, DeviceShowcaseItem>;
  };
  downloads: {
    eyebrow: string;
    title: string;
    subtitle: string;
    recommendedBadge: string;
    windows: {
      title: string;
      archTag: string;
      desc: string;
      installer: string;
      portableX64: string;
      portableArm64: string;
    };
    macos: {
      title: string;
      archTag: string;
      desc: string;
      dmg: string;
    };
    android: {
      title: string;
      archTag: string;
      desc: string;
      arm64: string;
      armv7: string;
      x86_64: string;
    };
    ios: {
      title: string;
      archTag: string;
      desc: string;
      ipa: string;
      tvosBtn: string;
    };
    linux: {
      title: string;
      desc: string;
    };
    footerPrompt: string;
    allReleases: string;
    selfHostGuide: string;
  };
  trust: {
    badge: string;
    title: string;
    descBeforeLink: string;
    descLinkText: string;
    descMid: string;
    descCode: string;
    descAfterCode: string;
    consoleBtn: string;
    githubBtn: string;
  };
  footer: {
    desc: string;
    emailLabel: string;
    colProduct: string;
    colProductLinks: {
      downloads: string;
      macos: string;
      windows: string;
      console: string;
    };
    colGuide: string;
    colGuideLinks: {
      tv: string;
      import: string;
      player: string;
    };
    colCompliance: string;
    colComplianceLinks: {
      terms: string;
      privacy: string;
      aboutCorp: string;
    };
    corpName: string;
    legalLinks: {
      about: string;
      support: string;
      terms: string;
      privacy: string;
      contact: string;
      business: string;
      github: string;
    };
    copyright: string;
    icp: string;
  };
  docs: Record<InfoDocKey, { title: string; content: string }>;
  modalCloseLabel: string;
  lightboxCloseLabel: string;
  lightboxPrevLabel: string;
  lightboxNextLabel: string;
}

const ZH_COPY: HomeCopy = {
  pageTitle: 'TTPlay — 全平台智能媒体库与原生影音播放器',
  htmlLang: 'zh-CN',
  nav: {
    showcase: '界面预览',
    sources: '片源生态',
    capabilities: '核心能力',
    devices: '全端适配',
    download: '客户端下载',
    github: 'GitHub',
    console: '云端控制台',
    getClient: '获取客户端',
    mobileConsole: '登录云端控制台',
    mobileDownload: '下载客户端',
    openMenu: '打开菜单',
    closeMenu: '关闭菜单',
    langSwitchLabel: 'Switch to English',
    langSwitchText: 'EN',
  },
  hero: {
    badgePrefix: 'TTPlay V3 · 正式版 v',
    titleLine1: '专为私有影音打造的',
    titleLine2: '全平台原生影院系统',
    subtitle:
      '一站聚合 Plex、Jellyfin、Emby、九大云盘与 NAS 局域网存储。依托 V3 影院级界面体系、Rust 原生并发流引擎与 4K HDR 杜比视界直放能力，跨桌面、平板、手机与客厅大屏呈现一致的观影体验。',
    downloadBtn: '下载客户端',
    consoleBtn: '登录云端控制台',
    repoBtn: '开源仓库',
    zoomBtn: '放大查看',
    zoomAriaPrefix: '放大查看',
    interfaceTag: '01 · INTERFACE',
    metrics: [
      { value: '7 大系统平台', label: 'Windows · macOS · Linux · iOS · iPadOS · Android · TV' },
      { value: '9+ 主流云盘', label: 'OAuth / 扫码直连挂载，服务端集中托管续期' },
      { value: '4K HDR · DV', label: 'mpv / ExoPlayer 双核原生硬解与直通音频' },
      { value: 'GPL-3.0 开源', label: '源码透明可审计，支持私有化自托管服务端' },
    ],
  },
  showcaseTabs: [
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
  ],
  sources: {
    eyebrow: '02 · ECOSYSTEM',
    title: '全域片源生态，打破存储孤岛',
    subtitle:
      '无论是专业媒体服务器、多款国内主流云盘，还是家庭 NAS 与本地目录，均可在同一座影库中统一刮削、检索与续播。',
    serversTitle: '主流媒体服务器',
    serversSub: '多实例并行直连 · 跨库检索与续播合并',
    servers: [
      { name: 'Plex', desc: '原生直连认证、多服务器切换、合集与 Live TV / DVR 完整支持。' },
      { name: 'Jellyfin', desc: '开源媒体服务器直连，跨库聚合搜索、分季追更与进度回传。' },
      { name: 'Emby', desc: '多节点 Emby 资源统一纳入首页继续观看与详情页多版本选择器。' },
    ],
    drivesTitle: '九大云盘原生直放',
    drivesSub: '官方 OAuth / 扫码授权 · 直链并发加速与无感续期',
    drives: [
      { name: '夸克网盘', tag: '扫码 / 飞牛 FN', icon: '/landing/drives/quark.png' },
      { name: '115 网盘', tag: 'OAuth 授权', icon: '/landing/drives/pan115.png' },
      { name: '123 云盘', tag: '高速直链并发', icon: '/landing/drives/pan123.png' },
      { name: '阿里云盘', tag: '原画直出播放', icon: '/landing/drives/aliyun.png' },
      { name: '百度网盘', tag: '云端片库挂载', icon: '/landing/drives/baidu.png' },
      { name: '天翼云盘', tag: '扫码登录挂载', icon: '/landing/drives/pan189.png' },
      { name: '移动云盘', tag: 'WebView 授权', icon: '/landing/drives/pan139.png' },
      { name: '光鸭云盘', tag: '直接授权挂载', icon: '/landing/drives/guangya.png' },
      { name: 'OneDrive', tag: '个人云盘直连', icon: '/landing/drives/onedrive.png' },
    ],
    localTitle: '局域网存储、本地文件夹与直播订阅',
    localSub: 'NAS 直读 · 标准协议挂载 · M3U / EPG 电子节目单',
    localItems: [
      { name: 'SMB / NAS', desc: '群晖、极空间、威联通等局域网共享千兆内网直读。' },
      { name: 'WebDAV', desc: '兼容 Alist 等标准 WebDAV 协议与自定义挂载路径。' },
      { name: '本地文件夹', desc: '支持电脑与移动设备本地目录直接扫描入库播放。' },
      { name: 'IPTV 直播源', desc: '自定义 M3U 播放列表、EPG 节目单与多线路切换。' },
    ],
  },
  capabilities: {
    eyebrow: '03 · CORE ENGINE',
    title: '以原生工程素养，重构流畅与清晰度上限',
    subtitle: '底层集成 Rust 流媒体调度与双端原生渲染内核，将影院级画质、专业字幕工坊与私有云同步融为一体。',
    previewLarge: '预览大图',
    row1: {
      kicker: 'TTPLAY_STREAM · 原生双核架构',
      title: 'Rust 并发流调度与 4K HDR 双内核',
      descBeforeCode: '内置自研 ',
      descCode: 'ttplay_stream',
      descMid: ' Rust 引擎，针对高码率原盘与网盘直链进行多线程分片预取、播放需求优先调度与凭据无感续期；桌面与 Apple 端搭载 ',
      descBold1: 'mpv',
      descMid2: '，Android 支持 ',
      descBold2: 'ExoPlayer',
      descEnd: ' 与 mpv 自由切换。',
      bullets: [
        '原生硬解 HEVC / AV1 / VP9，支持 4K HDR10 与 Dolby Vision 直出',
        '支持多声道音频源码直通、帧率自适应屏幕刷新率与 Anime4K 超分着色器',
        '0.25x–8x 精细倍速、片头片尾智能跳过、画中画及外置播放器进度同步',
      ],
      alt: 'TTPlay V3 4K HDR 播放器界面',
      caption: '原生硬解播放视口 · 支持实时弹幕与悬浮播控栏',
    },
    row2: {
      kicker: 'VISUAL & AUDIO CRAFT · 视听工坊',
      title: '专业字幕实时预览与无损音乐空间',
      desc: '不仅针对影视打造了覆盖 ASS / SSA / SRT / PGS 的字幕渲染与暗夜剧场实时调参工坊，更内置独立的高解析音频空间，让私藏 FLAC 母带同样拥有仪式感。',
      tabSubtitle: '字幕实时预览',
      tabMusic: '无损音乐空间',
      subtitleBullets: [
        '字号、描边、阴影、背景透明度及位置实时同屏预览，所见即所得',
        '完整 ASS/SSA 特效排版渲染，并支持在线字幕匹配与外挂编码切换',
        '内置弹幕显示密度、不透明度与播放区域精细化调节',
      ],
      musicBullets: [
        '支持 24bit/96kHz FLAC 等原始无损与多档码率自适应串流',
        '黑胶唱片视觉与逐行同步歌词展示，支持桌面迷你播放器控制',
        '支持无缝切歌、待播队列整理、睡眠定时及离线专辑缓存',
      ],
      subtitleAlt: 'TTPlay V3 字幕样式实时预览界面',
      subtitleCaption: '暗夜剧场实时预览 · 调整参数即刻同步字体描边与背景效果',
      musicAlt: 'TTPlay V3 无损音乐播放界面',
      musicCaption: '独立音乐空间 · 24bit/96kHz FLAC 原码播放与同步歌词',
    },
    row3: {
      kicker: 'LOCAL-FIRST & MEDIA_LIBRARY',
      title: '本地优先架构与自托管云同步',
      descBeforeCode: '片库索引优先落盘本机，启动即秒开浏览；登录官方服务或私有部署的 Go + React ',
      descCode: 'media_library',
      descAfterCode: ' 服务端后，所有挂载配置、观看记录、进度续播与成员偏好自动云端对齐。',
      bullets: [
        '单页平铺设置中心，支持跨设备手机扫码一键授权登录',
        '云端安全托管网盘 OAuth 令牌，新增设备无需反复扫码绑盘',
        '配套完整 Web 管理控制台，可管理成员账号、设备在线态与日志诊断',
      ],
      alt: 'TTPlay V3 单页平铺设置与云同步界面',
      caption: '账号与工作区云端对齐 · 单页平铺结构快速定位任意设置项',
    },
    advanced: [
      {
        id: 'scrape',
        title: '智能刮削与人工纠偏',
        desc: '内置 TMDB 元数据识别、清晰度与杜比视界角标自动提取；未匹配文件集中列队，一键搜索纠正。',
      },
      {
        id: 'iptv',
        title: 'IPTV 直播与 EPG 节目单',
        desc: '支持 M3U 分组检索、正在播出进度条、下档预告、频道收藏以及多条清晰度线路即时切换。',
      },
      {
        id: 'offline',
        title: '离线缓存与后台队列',
        desc: '支持桌面与移动端离线任务队列、暂停恢复、仅 Wi-Fi 下载策略，并在重连后自动回传观看进度。',
      },
      {
        id: 'party',
        title: 'Watch Together 同步影厅',
        desc: '基于 Open Watch Party 协议的 6 位房间码联机观影，支持自建 Relay 中继与房主控制权交接。',
      },
      {
        id: 'remote',
        title: '跨端遥控与 ttplay:// 深度链接',
        desc: '内置 TTPlay Remote 局域网遥控器，可通过 ttplay:// 协议联动快捷指令、桌面启动器与 Home Assistant。',
      },
      {
        id: 'theme',
        title: 'OLED 纯黑与六槽主题定制',
        desc: '出厂默认 OLED 纯黑与影院深色，同时提供清透浅色与六槽自定义调色盘编辑器，设备独立持久化。',
      },
    ],
  },
  devices: {
    eyebrow: '04 · MULTI-PLATFORM',
    title: '四端专属设计，同源品质一脉相承',
    subtitle: '不止于简单的屏幕自适应，TTPlay V3 为键鼠桌面、大屏平板、单手移动端与十英尺电视遥控交互分别打磨了专属形态。',
    items: {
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
            label: '发现首页 · 液态底栏',
          },
          {
            src: '/landing/v3-phone-library.webp',
            alt: 'TTPlay V3 手机端海报墙与字母索引',
            label: '海报墙 · 复合筛选',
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
    },
  },
  downloads: {
    eyebrow: '05 · DOWNLOADS',
    title: '全平台官方客户端下载',
    subtitle: '所有安装包均由 GitHub Releases 官方构建产物直链分发，纯净无广告、无捆绑组件。',
    recommendedBadge: '当前系统推荐',
    windows: {
      title: 'Windows',
      archTag: 'x64 · arm64',
      desc: '搭载 DirectComposition 视频合成补丁与便携自更新启动器，支持硬解 4K HDR。',
      installer: '安装程序 (.exe)',
      portableX64: '便携版 x64 (.7z)',
      portableArm64: '便携版 arm64 (.7z)',
    },
    macos: {
      title: 'macOS',
      archTag: 'Universal (M / Intel)',
      desc: '原生通用二进制包，支持 Apple Silicon 与 Intel 芯片、杜比视界直出及画中画。',
      dmg: '通用安装包 (.dmg)',
    },
    android: {
      title: 'Android / Android TV',
      archTag: '手机 · 平板 · TV',
      desc: '同一 APK 完整适配移动端触控、Pad 融合布局以及智能电视与机顶盒遥控器焦点操作。',
      arm64: 'ARM64 推荐版',
      armv7: 'armeabi-v7a',
      x86_64: 'x86_64',
    },
    ios: {
      title: 'iOS / iPadOS',
      archTag: 'iOS · iPadOS · tvOS',
      desc: '提供未签名 .ipa 安装包（需自签安装）；Apple TV（tvOS）端支持通过源码构建部署。',
      ipa: 'iOS 安装包 (.ipa)',
      tvosBtn: 'tvOS 说明',
    },
    linux: {
      title: 'Linux 桌面端',
      desc: '提供 AppImage、Flatpak（支持 Wayland 视频渲染）、Debian、RPM、Arch 与源码压缩包。',
    },
    footerPrompt: '需要获取历史版本、校验文件或私有化部署指南？',
    allReleases: '查看 GitHub Releases 全部版本',
    selfHostGuide: '服务端自托管与源码构建指南',
  },
  trust: {
    badge: '开源透明 · 私有化部署',
    title: '代码完全透明，媒体主权始终归你',
    descBeforeLink: 'TTPlay 基于开源项目 ',
    descLinkText: 'Plezy',
    descMid: ' 二次开发，遵循 GNU GPL-3.0 协议开放源码；软件本身纯净无广告、不内置任何影视内容，并支持将 ',
    descCode: 'media_library',
    descAfterCode: ' 服务端完全部署至您的私有服务器。',
    consoleBtn: '进入云端控制台',
    githubBtn: '访问 GitHub',
  },
  footer: {
    desc: '木易云智旗下全平台智能媒体库与原生影音播放器，致力于为个人与家庭提供秩序井然的私有影院体验。',
    emailLabel: '支持与商务邮箱：support@ttai.net',
    colProduct: '产品与下载',
    colProductLinks: {
      downloads: '全平台下载中心',
      macos: 'macOS 通用版',
      windows: 'Windows 安装版',
      console: '媒体库控制台',
    },
    colGuide: '使用指南',
    colGuideLinks: {
      tv: 'TV 版安装教程',
      import: '片源与云盘挂载',
      player: '播放器与字幕说明',
    },
    colCompliance: '主体与合规',
    colComplianceLinks: {
      terms: '用户服务协议',
      privacy: '隐私保护声明',
      aboutCorp: '关于木易云智',
    },
    corpName: '木易云智',
    legalLinks: {
      about: '公司简介',
      support: '客户服务',
      terms: '用户协议',
      privacy: '隐私政策',
      contact: '联系我们',
      business: '商务合作',
      github: 'GitHub 开源',
    },
    copyright: '木易云智版权所有 © 2026',
    icp: '鄂ICP备2026071187号-1',
  },
  docs: {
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
  },
  modalCloseLabel: '关闭弹窗',
  lightboxCloseLabel: '关闭大图预览',
  lightboxPrevLabel: '上一张',
  lightboxNextLabel: '下一张',
};

const EN_COPY: HomeCopy = {
  pageTitle: 'TTPlay — Cross-Platform Smart Media Library & Native Player',
  htmlLang: 'en',
  nav: {
    showcase: 'Showcase',
    sources: 'Ecosystem',
    capabilities: 'Engine',
    devices: 'Devices',
    download: 'Download',
    github: 'GitHub',
    console: 'Web Console',
    getClient: 'Get TTPlay',
    mobileConsole: 'Web Console',
    mobileDownload: 'Download Client',
    openMenu: 'Open menu',
    closeMenu: 'Close menu',
    langSwitchLabel: '切换为简体中文',
    langSwitchText: '中文',
  },
  hero: {
    badgePrefix: 'TTPlay V3 · Release v',
    titleLine1: 'Native Cinema System Built for',
    titleLine2: 'Your Private Media Library',
    subtitle:
      'Unify Plex, Jellyfin, Emby, 9 cloud drives, WebDAV, and SMB/NAS in one place. Powered by the V3 cinema UI, a concurrent Rust streaming engine, and 4K HDR Dolby Vision playback across desktop, tablet, mobile, and TV.',
    downloadBtn: 'Download Client',
    consoleBtn: 'Open Web Console',
    repoBtn: 'GitHub Repo',
    zoomBtn: 'Expand',
    zoomAriaPrefix: 'Expand screenshot for',
    interfaceTag: '01 · INTERFACE',
    metrics: [
      { value: '7 Platforms', label: 'Windows · macOS · Linux · iOS · iPadOS · Android · TV' },
      { value: '9+ Cloud Drives', label: 'OAuth & QR login with server-managed token renewal' },
      { value: '4K HDR · DV', label: 'mpv / ExoPlayer hardware decoding & audio passthrough' },
      { value: 'GPL-3.0 Open', label: 'Transparent source code with self-hosted media server' },
    ],
  },
  showcaseTabs: [
    {
      key: 'home',
      label: 'Discover',
      routeLabel: 'ttplay://discover · Discover Home',
      caption: 'Cinema-grade hero spotlight, cross-source Continue Watching, and live cloud sync status.',
      image: '/landing/v3-desktop-home.webp',
    },
    {
      key: 'library',
      label: 'Poster Wall',
      routeLabel: 'ttplay://libraries · Smart Poster Wall',
      caption: 'Unified poster grid with TMDB ratings, resolution badges, episode progress, and filters.',
      image: '/landing/v3-desktop-library.webp',
    },
    {
      key: 'movie',
      label: 'Multi-Version',
      routeLabel: 'ttplay://media/detail · Multi-Source Detail',
      caption: 'Automatically merges cloud, NAS, and external server copies into one selectable title card.',
      image: '/landing/v3-desktop-movie.webp',
    },
    {
      key: 'player',
      label: '4K Player',
      routeLabel: 'ttplay://player · Native Decoding & Danmaku',
      caption: 'Native mpv / ExoPlayer playback with minimal floating controls, danmaku, and track switching.',
      image: '/landing/v3-desktop-player.webp',
    },
    {
      key: 'mounts',
      label: 'Sources Hub',
      routeLabel: 'ttplay://sources · Cloud & Server Center',
      caption: 'Manage 9 cloud OAuth mounts, SMB / WebDAV shares, and Plex / Jellyfin / Emby servers.',
      image: '/landing/v3-desktop-mounts.webp',
    },
    {
      key: 'iptv',
      label: 'IPTV & EPG',
      routeLabel: 'ttplay://live · IPTV & Program Guide',
      caption: 'M3U playlist subscriptions, EPG progress bars, channel favorites, and multi-line switching.',
      image: '/landing/v3-desktop-iptv.webp',
    },
    {
      key: 'music',
      label: 'Lossless Audio',
      routeLabel: 'ttplay://music · Dedicated Music Space',
      caption: '24bit/96kHz FLAC playback, scrolling synced lyrics, gapless queue, and desktop mini player.',
      image: '/landing/v3-desktop-music.webp',
    },
  ],
  sources: {
    eyebrow: '02 · ECOSYSTEM',
    title: 'Unified Media Sources, Zero Storage Silos',
    subtitle:
      'Connect dedicated media servers, 9 major cloud drives, home NAS shares, and local folders in one searchable library.',
    serversTitle: 'Media Servers',
    serversSub: 'Multi-instance direct links · Cross-server search & resume',
    servers: [
      { name: 'Plex', desc: 'Native auth, multi-server switching, collections, and full Live TV / DVR support.' },
      { name: 'Jellyfin', desc: 'Open-source server integration with cross-library search and progress sync.' },
      { name: 'Emby', desc: 'Unified Emby library rows in Continue Watching and multi-version selectors.' },
    ],
    drivesTitle: '9 Cloud Drives Supported Natively',
    drivesSub: 'Official OAuth / QR login · Concurrent range prefetch & silent renewal',
    drives: [
      { name: 'Quark Drive', tag: 'QR / FN Mode', icon: '/landing/drives/quark.png' },
      { name: '115 Drive', tag: 'OAuth Direct', icon: '/landing/drives/pan115.png' },
      { name: '123 Cloud', tag: 'High-Speed Stream', icon: '/landing/drives/pan123.png' },
      { name: 'Aliyun Drive', tag: 'Original Quality', icon: '/landing/drives/aliyun.png' },
      { name: 'Baidu Netdisk', tag: 'Cloud Mount', icon: '/landing/drives/baidu.png' },
      { name: 'Tianyi 189', tag: 'QR Login Mount', icon: '/landing/drives/pan189.png' },
      { name: 'Mobile 139', tag: 'WebView Auth', icon: '/landing/drives/pan139.png' },
      { name: 'Guangya', tag: 'Direct Auth', icon: '/landing/drives/guangya.png' },
      { name: 'OneDrive', tag: 'Personal Cloud', icon: '/landing/drives/onedrive.png' },
    ],
    localTitle: 'LAN Storage, Local Folders & Live TV',
    localSub: 'Direct NAS streaming · Standard protocols · M3U / EPG',
    localItems: [
      { name: 'SMB / NAS', desc: 'Direct gigabit LAN access for Synology, ZSpace, QNAP, and Samba shares.' },
      { name: 'WebDAV', desc: 'Compatible with Alist and standard WebDAV servers with custom mount paths.' },
      { name: 'Local Folders', desc: 'Scan and play local movie & show directories on desktop and mobile.' },
      { name: 'IPTV Streams', desc: 'Custom M3U playlists, EPG program guides, and instant line switching.' },
    ],
  },
  capabilities: {
    eyebrow: '03 · CORE ENGINE',
    title: 'Engineered for Fluidity, Clarity & Control',
    subtitle: 'Combines a concurrent Rust streaming core with native decoders, a live subtitle studio, and private cloud sync.',
    previewLarge: 'Expand',
    row1: {
      kicker: 'TTPLAY_STREAM · DUAL-ENGINE CORE',
      title: 'Rust Concurrent Streaming & 4K HDR Playback',
      descBeforeCode: 'Powered by the in-house ',
      descCode: 'ttplay_stream',
      descMid: ' Rust engine for multi-threaded range prefetching, demand-driven scheduling, and seamless link renewal. Uses ',
      descBold1: 'mpv',
      descMid2: ' on Desktop & Apple platforms, and switchable ',
      descBold2: 'ExoPlayer',
      descEnd: ' / mpv on Android.',
      bullets: [
        'Hardware-accelerated HEVC / AV1 / VP9 with 4K HDR10 & Dolby Vision output',
        'Multi-channel audio passthrough, refresh rate matching, and Anime4K / ArtCNN shaders',
        '0.25x–8x speed, intro/credits skip, Picture-in-Picture & external player sync',
      ],
      alt: 'TTPlay V3 4K HDR Player UI',
      caption: 'Native hardware playback · Live danmaku and minimal floating controls',
    },
    row2: {
      kicker: 'VISUAL & AUDIO CRAFT',
      title: 'Live Subtitle Studio & Lossless Music Space',
      desc: 'Fine-tune ASS / SSA / SRT / PGS subtitles in a live dark-room preview, or switch to the dedicated audio space for bit-perfect FLAC playback.',
      tabSubtitle: 'Subtitle Preview',
      tabMusic: 'Lossless Music',
      subtitleBullets: [
        'Live side-by-side preview for font size, outline, shadow, opacity, and vertical offset',
        'Full ASS/SSA styling fidelity with online subtitle search and encoding switching',
        'Granular danmaku density, opacity, and display-area customization',
      ],
      musicBullets: [
        '24bit/96kHz FLAC lossless playback with selectable 320 / 192 / 128 kbps tiers',
        'Vinyl visual mode, synced lyrics, gapless transitions, and desktop mini player',
        'Queue management, sleep timer, and offline album caching',
      ],
      subtitleAlt: 'TTPlay V3 Live Subtitle Style Preview',
      subtitleCaption: 'Dark-room live preview · Instant feedback for size, border, and backdrop',
      musicAlt: 'TTPlay V3 Lossless Music Space',
      musicCaption: 'Dedicated audio space · 24bit/96kHz FLAC & synchronized lyrics',
    },
    row3: {
      kicker: 'LOCAL-FIRST & MEDIA_LIBRARY',
      title: 'Local-First Speed & Self-Hosted Sync',
      descBeforeCode: 'Indexes persist locally for instant startup. Sign in to the official node or your own Go + React ',
      descCode: 'media_library',
      descAfterCode: ' server to align cloud mounts, watch history, progress, and preferences across every device.',
      bullets: [
        'Single-page filterable settings with E2EE QR cross-device authorization',
        'Server-managed encrypted OAuth credentials — add devices without re-linking drives',
        'Full Web admin console for accounts, active sessions, diagnostics, and crash logs',
      ],
      alt: 'TTPlay V3 Settings & Cloud Sync UI',
      caption: 'Workspace cloud alignment · Filterable single-page settings center',
    },
    advanced: [
      {
        id: 'scrape',
        title: 'Smart Scraping & Match Fix',
        desc: 'TMDB metadata matching with resolution & Dolby Vision badges; queue unmatched files for one-click manual correction.',
      },
      {
        id: 'iptv',
        title: 'IPTV & EPG Program Guide',
        desc: 'M3U group search, live progress bars, upcoming schedule preview, channel favorites, and multi-line switching.',
      },
      {
        id: 'offline',
        title: 'Offline Downloads & Queue',
        desc: 'Background queue with pause/resume, Wi-Fi-only rules, and automatic progress sync once back online.',
      },
      {
        id: 'party',
        title: 'Watch Together Sync Rooms',
        desc: '6-character room code synchronized playback via Open Watch Party, with custom relay and host handoff.',
      },
      {
        id: 'remote',
        title: 'Remote Control & Deep Links',
        desc: 'Built-in TTPlay Remote companion plus ttplay:// URIs for Apple Shortcuts, launchers, and Home Assistant.',
      },
      {
        id: 'theme',
        title: 'OLED Black & 6-Slot Theme Editor',
        desc: 'Ships with OLED pure black and cinema dark themes, plus light mode and a 6-slot custom palette editor.',
      },
    ],
  },
  devices: {
    eyebrow: '04 · MULTI-PLATFORM',
    title: 'Crafted Natively for Four Form Factors',
    subtitle: 'More than responsive scaling — TTPlay V3 tailors navigation, density, and input ergonomics for Desktop, Tablet, Phone, and TV.',
    items: {
      desktop: {
        label: 'Desktop',
        osTags: ['Windows x64 / arm64', 'macOS Universal', 'Linux x64 / arm64'],
        title: 'Desktop Precision Meets Cinema Immersion',
        desc: 'Collapsible sidebar, unified breadcrumbs, Ctrl+K global search, and a flat searchable settings hub put every control at hand.',
        highlights: [
          'Persistent sidebar with breadcrumb header eliminates nested navigation confusion',
          'Filterable single-page settings with live anchor navigation',
          'Seamless fullscreen switching, custom keybindings, and forced desktop TV mode',
        ],
        images: [
          {
            src: '/landing/v3-desktop-home.webp',
            alt: 'TTPlay V3 Desktop Discover Home',
            label: 'Desktop · 1920×1140 V3 UI',
          },
        ],
      },
      pad: {
        label: 'Tablet (Pad)',
        osTags: ['iPadOS', 'Android Tablet'],
        title: 'Touch-Desktop V3 Hybrid Layout',
        desc: 'Tuned for large touchscreens, pairing desktop information density with generous touch targets and landscape/portrait adaptability.',
        highlights: [
          'Expanded sidebar in landscape and clean compact layout in portrait',
          'Touch-friendly episode grids with optional spoiler blur protection',
          'Smooth high-refresh scrolling and full keyboard/trackpad support',
        ],
        images: [
          {
            src: '/landing/v3-pad-home.webp',
            alt: 'TTPlay V3 Tablet Discover Home',
            label: 'Pad · Touch-Desktop V3 Layout',
          },
        ],
      },
      phone: {
        label: 'Mobile (Phone)',
        osTags: ['iOS', 'Android'],
        title: 'Liquid Glass Dock for One-Handed Control',
        desc: 'Floating translucent navigation capsule, quick alphabet index, QR pairing for TV/Desktop login, and offline commute caching.',
        highlights: [
          'Floating Liquid Glass dock stays unobtrusive while browsing posters',
          'Scan QR codes on TV or Desktop to sign in without typing passwords',
          'Dedicated portrait poster wall, alphabet scrubber, and cellular download guard',
        ],
        images: [
          {
            src: '/landing/v3-phone-home.webp',
            alt: 'TTPlay V3 Mobile Discover Home',
            label: 'Discover Home',
          },
          {
            src: '/landing/v3-phone-library.webp',
            alt: 'TTPlay V3 Mobile Poster Wall',
            label: 'Poster Wall',
          },
        ],
      },
      tv: {
        label: 'Living Room TV',
        osTags: ['Android TV', 'Apple TV (tvOS)'],
        title: '10-Foot D-Pad Focus Built for OLED Screens',
        desc: 'Minimalist dark backdrop highlights artwork and focus rings, supporting TV remotes, keyboards, and gamepads end-to-end.',
        highlights: [
          'Moving focus across posters updates the top synopsis and specs without eye strain',
          'In-app refresh rate matching (23.976 / 24 / 60fps) and audio passthrough',
          'Instant mobile QR login syncs accounts and cloud drives to your TV in seconds',
        ],
        images: [
          {
            src: '/landing/v3-tv-home.webp',
            alt: 'TTPlay V3 TV Discover Home',
            label: 'TV · 10-Foot Focus Interface',
          },
        ],
      },
    },
  },
  downloads: {
    eyebrow: '05 · DOWNLOADS',
    title: 'Official Multi-Platform Downloads',
    subtitle: 'Every installer is served directly from official GitHub Releases — clean, ad-free, and open source.',
    recommendedBadge: 'Recommended for your OS',
    windows: {
      title: 'Windows',
      archTag: 'x64 · arm64',
      desc: 'Includes DirectComposition video patch, portable self-updating launcher, and 4K HDR hardware decoding.',
      installer: 'Installer (.exe)',
      portableX64: 'Portable x64 (.7z)',
      portableArm64: 'Portable arm64 (.7z)',
    },
    macos: {
      title: 'macOS',
      archTag: 'Universal (M / Intel)',
      desc: 'Universal binary for Apple Silicon & Intel with Dolby Vision output and Picture-in-Picture.',
      dmg: 'Universal DMG (.dmg)',
    },
    android: {
      title: 'Android / Android TV',
      archTag: 'Phone · Tablet · TV',
      desc: 'Single APK adapts seamlessly to phone touch, tablet hybrid UI, and Android TV remote navigation.',
      arm64: 'ARM64 Recommended',
      armv7: 'armeabi-v7a',
      x86_64: 'x86_64',
    },
    ios: {
      title: 'iOS / iPadOS',
      archTag: 'iOS · iPadOS · tvOS',
      desc: 'Unsigned .ipa package (requires self-signing); Apple TV (tvOS) can be built from source.',
      ipa: 'iOS Package (.ipa)',
      tvosBtn: 'tvOS Guide',
    },
    linux: {
      title: 'Linux Desktop',
      desc: 'Available as AppImage, Flatpak (Wayland video rendering), Debian, RPM, Arch, and tarball.',
    },
    footerPrompt: 'Looking for older releases, checksums, or self-hosting instructions?',
    allReleases: 'All GitHub Releases',
    selfHostGuide: 'Self-Hosting & Build Guide',
  },
  trust: {
    badge: 'OPEN SOURCE · SELF-HOSTABLE',
    title: 'Transparent Code. Your Media Sovereignty.',
    descBeforeLink: 'TTPlay is an open-source fork based on ',
    descLinkText: 'Plezy',
    descMid: ', released under GNU GPL-3.0. It ships ad-free with zero built-in media content, and the ',
    descCode: 'media_library',
    descAfterCode: ' backend can be self-hosted entirely on your own server.',
    consoleBtn: 'Open Web Console',
    githubBtn: 'View on GitHub',
  },
  footer: {
    desc: 'Cross-platform smart media library and native player by Muyi Cloud Intelligence (木易云智), crafted for organized private home theaters.',
    emailLabel: 'Support & Business: support@ttai.net',
    colProduct: 'Product',
    colProductLinks: {
      downloads: 'All Downloads',
      macos: 'macOS Universal',
      windows: 'Windows Installer',
      console: 'Web Console',
    },
    colGuide: 'Guides',
    colGuideLinks: {
      tv: 'TV Install & QR Login',
      import: 'Sources & Cloud Mounts',
      player: 'Player & Subtitles',
    },
    colCompliance: 'Organization',
    colComplianceLinks: {
      terms: 'Terms of Service',
      privacy: 'Privacy Policy',
      aboutCorp: 'About TTAI',
    },
    corpName: '木易云智 · TTAI',
    legalLinks: {
      about: 'Company',
      support: 'Support',
      terms: 'Terms',
      privacy: 'Privacy',
      contact: 'Contact',
      business: 'Partnerships',
      github: 'GitHub',
    },
    copyright: '© 2026 Muyi Cloud Intelligence (木易云智)',
    icp: '鄂ICP备2026071187号-1',
  },
  docs: {
    tv: {
      title: 'TV Installation & QR Login Guide',
      content:
        '1. Android TV & Boxes: Download the matching APK (arm64-v8a / armeabi-v7a / x86_64) and install via USB drive or LAN transfer.\n2. Apple TV (tvOS): Follow the Build from Source instructions on GitHub to compile and deploy.\n3. QR Pairing: Open the login screen in TV Settings and scan the QR code using TTPlay on your phone to sync accounts, cloud credentials, and watch progress instantly.',
    },
    import: {
      title: 'Sources & Media Library Management',
      content:
        '1. Cloud & Local Mounts: Open "Sources & Servers" in TTPlay to add Quark, 115, 123, Aliyun, Baidu, Tianyi 189, Mobile 139, Guangya, OneDrive, SMB/NAS, WebDAV, or local folders.\n2. Scraping & Match Fix: Run an incremental scan to fetch TMDB metadata and quality badges. Any unmatched files can be corrected in one click under Unmatched Files.\n3. Media Servers & IPTV: Add Plex, Jellyfin, or Emby under External Servers, and manage M3U playlists and EPG guides on the Live TV tab.',
    },
    player: {
      title: 'Playback Engines, Subtitles & Decoding',
      content:
        '• Dual Engines: Windows, macOS, Linux, iOS, and tvOS run on mpv; Android lets you switch between ExoPlayer and mpv with 4K HDR10 and Dolby Vision output.\n• Subtitles & Danmaku: Full ASS / SSA / SRT / PGS rendering with live dark-room preview in Settings → Subtitle Style, plus integrated danmaku controls.\n• Concurrent Streaming: Powered by the Rust ttplay_stream engine with silent link renewal. Ensure hardware decoding is enabled for high-bitrate 4K streams.',
    },
    terms: {
      title: 'Terms of Service',
      content:
        'Thank you for using TTPlay.\n\n1. Scope: TTPlay is a personal media library organizer and local/network player. The software does not host, provide, or distribute any media content.\n2. Compliance: Users are solely responsible for ensuring that all local, NAS, cloud, and third-party media sources accessed through TTPlay comply with applicable laws and copyrights.\n3. License: TTPlay is distributed under GNU GPL-3.0. Redistributions must comply with GPL-3.0 and trademark guidelines.',
    },
    privacy: {
      title: 'Privacy Policy',
      content:
        '1. Local-First: In offline mode, library indexes, directory trees, and playback settings remain strictly on your device.\n2. Self-Hosted / Cloud Sync: When signed into the official or self-hosted media_library server, credentials, encrypted drive tokens, and watch progress are used solely for cross-device sync and are never sold or shared with third parties.\n3. Opt-In Diagnostics: Crash reports and client logs are uploaded only when explicitly enabled or triggered by the user.',
    },
    contact: {
      title: 'Contact & Partnerships',
      content:
        'Operator: Muyi Cloud Intelligence (木易云智)\nCorporate Site: https://www.ttai.net\nProduct Home: https://play.ttai.net\nSupport & Business: support@ttai.net\nGitHub: https://github.com/ttainet/TTPlay',
    },
  },
  modalCloseLabel: 'Close dialog',
  lightboxCloseLabel: 'Close image preview',
  lightboxPrevLabel: 'Previous screenshot',
  lightboxNextLabel: 'Next screenshot',
};

export const HOME_CONTENT: Record<HomeLang, HomeCopy> = {
  zh: ZH_COPY,
  en: EN_COPY,
};
