import 'aggregator_models.dart';

/// Built-in TVBox / 影视仓 VOD preset sources and categories curated from `TVBox源地址(2).pdf`.
///
/// Kept isolated from `lib/main.dart` so Android's first-party fixed-endpoint
/// security config audit (`network_security_config_test.dart`) stays untouched.
abstract final class AggregatorPresets {
  static const String defaultSourceId = 'preset-primary-multi';

  static const String _multiSubPrefix =
      'https://gh-proxy.org/https://raw.githubusercontent.com/jovian-zhibai/tvbox-sync-config/main/output/';

  /// Category 1: 已配置 · 主力聚合（多仓 / 单仓聚合）.
  static const List<AggregatorSource> primarySources = [
    AggregatorSource(
      id: 'preset-primary-multi',
      name: '点播 (多仓订阅20源)',
      url: 'https://tvbox.souljian.cn/output/multi.json',
      category: AggregatorSourceCategory.primary,
      sortOrder: 10,
      isPreset: true,
    ),
    AggregatorSource(
      id: 'preset-primary-all',
      name: '单仓聚合 (所有源合并)',
      url: 'https://tvbox.souljian.cn/output/all.json',
      category: AggregatorSourceCategory.primary,
      sortOrder: 20,
      isPreset: true,
    ),
  ];

  /// Category 2: 多仓里的 20 个点播源（按 PDF 编号顺序）.
  static const List<AggregatorSource> multiSubRepoSources = [
    AggregatorSource(
      id: 'preset-sub-01-feimao',
      name: '1. 肥猫',
      url: '${_multiSubPrefix}feimao.json',
      category: AggregatorSourceCategory.multiSubRepo,
      sortOrder: 101,
      isPreset: true,
    ),
    AggregatorSource(
      id: 'preset-sub-02-wangerxiao',
      name: '2. 王二小',
      url: '${_multiSubPrefix}wangerxiao.json',
      category: AggregatorSourceCategory.multiSubRepo,
      sortOrder: 102,
      isPreset: true,
    ),
    AggregatorSource(
      id: 'preset-sub-03-laoliubei',
      name: '3. 老刘备',
      url: '${_multiSubPrefix}laoliubei.json',
      category: AggregatorSourceCategory.multiSubRepo,
      sortOrder: 103,
      isPreset: true,
    ),
    AggregatorSource(
      id: 'preset-sub-04-xiaoma',
      name: '4. 小马',
      url: '${_multiSubPrefix}xiaoma.json',
      category: AggregatorSourceCategory.multiSubRepo,
      sortOrder: 104,
      isPreset: true,
    ),
    AggregatorSource(
      id: 'preset-sub-05-fantaiying',
      name: '5. 饭太硬',
      url: '${_multiSubPrefix}fantaiying.json',
      category: AggregatorSourceCategory.multiSubRepo,
      sortOrder: 105,
      isPreset: true,
    ),
    AggregatorSource(
      id: 'preset-sub-06-xiaohezi',
      name: '6. 小盒子单仓',
      url: '${_multiSubPrefix}xiaohezi.json',
      category: AggregatorSourceCategory.multiSubRepo,
      sortOrder: 106,
      isPreset: true,
    ),
    AggregatorSource(
      id: 'preset-sub-07-citong',
      name: '7. 刺桐娱乐',
      url: '${_multiSubPrefix}citong.json',
      category: AggregatorSourceCategory.multiSubRepo,
      sortOrder: 107,
      isPreset: true,
    ),
    AggregatorSource(
      id: 'preset-sub-08-gao-js',
      name: '8. 高天流云',
      url: '${_multiSubPrefix}gao_js.json',
      category: AggregatorSourceCategory.multiSubRepo,
      sortOrder: 108,
      isPreset: true,
    ),
    AggregatorSource(
      id: 'preset-sub-09-shiguang',
      name: '9. 拾光多仓',
      url: '${_multiSubPrefix}shiguang.json',
      category: AggregatorSourceCategory.multiSubRepo,
      sortOrder: 109,
      isPreset: true,
    ),
    AggregatorSource(
      id: 'preset-sub-10-tinghao',
      name: '10. 挺好多仓',
      url: '${_multiSubPrefix}tinghao.json',
      category: AggregatorSourceCategory.multiSubRepo,
      sortOrder: 110,
      isPreset: true,
    ),
    AggregatorSource(
      id: 'preset-sub-11-xh2-t3',
      name: '11. 小盒子多仓',
      url: '${_multiSubPrefix}xh2_t3.json',
      category: AggregatorSourceCategory.multiSubRepo,
      sortOrder: 111,
      isPreset: true,
    ),
    AggregatorSource(
      id: 'preset-sub-12-ttkx',
      name: '12. ttkx',
      url: '${_multiSubPrefix}ttkx.json',
      category: AggregatorSourceCategory.multiSubRepo,
      sortOrder: 112,
      isPreset: true,
    ),
    AggregatorSource(
      id: 'preset-sub-13-tmoom-xh',
      name: '13. tmoom xh',
      url: '${_multiSubPrefix}tmoom_xh.json',
      category: AggregatorSourceCategory.multiSubRepo,
      sortOrder: 113,
      isPreset: true,
    ),
    AggregatorSource(
      id: 'preset-sub-14-fish',
      name: '14. 小鱼',
      url: '${_multiSubPrefix}fish.json',
      category: AggregatorSourceCategory.multiSubRepo,
      sortOrder: 114,
      isPreset: true,
    ),
    AggregatorSource(
      id: 'preset-sub-15-jigedos',
      name: '15. jigedos',
      url: '${_multiSubPrefix}jigedos.json',
      category: AggregatorSourceCategory.multiSubRepo,
      sortOrder: 115,
      isPreset: true,
    ),
    AggregatorSource(
      id: 'preset-sub-16-jundie',
      name: '16. jundie',
      url: '${_multiSubPrefix}jundie_yosakoi.json',
      category: AggregatorSourceCategory.multiSubRepo,
      sortOrder: 116,
      isPreset: true,
    ),
    AggregatorSource(
      id: 'preset-sub-17-tvbox443',
      name: '17. 极简单仓',
      url: '${_multiSubPrefix}tvbox443.json',
      category: AggregatorSourceCategory.multiSubRepo,
      sortOrder: 117,
      isPreset: true,
    ),
    AggregatorSource(
      id: 'preset-sub-18-mdxgh',
      name: '18. mdxgh',
      url: '${_multiSubPrefix}mdxgh.json',
      category: AggregatorSourceCategory.multiSubRepo,
      sortOrder: 118,
      isPreset: true,
    ),
    AggregatorSource(
      id: 'preset-sub-19-hccx',
      name: '19. 何诚茶锈',
      url: '${_multiSubPrefix}hccx.json',
      category: AggregatorSourceCategory.multiSubRepo,
      sortOrder: 119,
      isPreset: true,
    ),
    AggregatorSource(
      id: 'preset-sub-20-noimank',
      name: '20. noimank',
      url: '${_multiSubPrefix}noimank.json',
      category: AggregatorSourceCategory.multiSubRepo,
      sortOrder: 120,
      isPreset: true,
    ),
  ];

  /// Category 3: 备用单源（原始地址）.
  static const List<AggregatorSource> backupRawSources = [
    AggregatorSource(
      id: 'preset-raw-feimao',
      name: '肥猫（原始）',
      url: 'http://肥猫.net/tv',
      category: AggregatorSourceCategory.backupRaw,
      sortOrder: 201,
      isPreset: true,
    ),
    AggregatorSource(
      id: 'preset-raw-wangerxiao',
      name: '王二小（原始）',
      url: 'https://d.kstore.dev/download/9280/wex.json',
      category: AggregatorSourceCategory.backupRaw,
      sortOrder: 202,
      isPreset: true,
    ),
    AggregatorSource(
      id: 'preset-raw-laoliubei',
      name: '老刘备（原始）',
      url: 'https://raw.liucn.cc/box/m.json',
      category: AggregatorSourceCategory.backupRaw,
      sortOrder: 203,
      isPreset: true,
    ),
    AggregatorSource(
      id: 'preset-raw-xiaoma',
      name: '小马（原始）',
      url: 'https://szyyds.cn/tv/x.json',
      category: AggregatorSourceCategory.backupRaw,
      sortOrder: 204,
      isPreset: true,
    ),
    AggregatorSource(
      id: 'preset-raw-fantaiying',
      name: '饭太硬（原始）',
      url: 'http://www.饭太硬.net/tv',
      category: AggregatorSourceCategory.backupRaw,
      sortOrder: 205,
      isPreset: true,
    ),
    AggregatorSource(
      id: 'preset-raw-xiaohezi',
      name: '小盒子单仓（原始）',
      url: 'http://xhztv.top/xhz',
      category: AggregatorSourceCategory.backupRaw,
      sortOrder: 206,
      isPreset: true,
    ),
    AggregatorSource(
      id: 'preset-raw-4k-xiaohezi',
      name: '4K小盒子',
      url: 'http://xhztv.top/4k.json',
      category: AggregatorSourceCategory.backupRaw,
      sortOrder: 207,
      isPreset: true,
    ),
  ];

  /// Optional live TV URLs listed in the PDF for quick reference / import into IPTV.
  static const List<({String name, String url})> pdfLivePresets = [
    (name: 'TVBox 直播（165频道 M3U）', url: 'https://cdn.jsdelivr.net/gh/junhong044/tvbox-ysc-config@main/output/live.m3u'),
    (name: 'TVBox 直播（165频道 TXT）', url: 'https://cdn.jsdelivr.net/gh/junhong044/tvbox-ysc-config@main/output/live.txt'),
    (name: 'IPTV-org CN 直播源', url: 'https://iptv-org.github.io/iptv/countries/cn.m3u'),
  ];

  static final List<AggregatorSource> all = List<AggregatorSource>.unmodifiable([
    ...primarySources,
    ...multiSubRepoSources,
    ...backupRawSources,
  ]);
}
