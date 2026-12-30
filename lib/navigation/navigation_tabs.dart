import 'package:flutter/material.dart';
import 'package:ttplay/widgets/app_icon.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../i18n/strings.g.dart';
import '../utils/platform_detector.dart';

/// Navigation tab identifiers
enum NavigationTabId { discover, servers, explore, libraries, music, liveTv, search, iptv, aggregator, downloads, settings }

/// Represents a navigation tab with its configuration
class NavigationTab {
  final NavigationTabId id;
  final bool onlineOnly;
  final IconData icon;
  final String Function() getLabel;

  const NavigationTab({required this.id, required this.onlineOnly, required this.icon, required this.getLabel});

  /// A bottom-bar destination whose label is pinned to one line.
  ///
  /// [NavigationDestination] paints a bare [Text] that fills the destination's
  /// share of the bar with no horizontal padding, so a long localized label or
  /// an enlarged system font wraps and the wrapped destination's icon rides up
  /// out of line with its siblings (#2316, #2281). The clamp has to sit here,
  /// on the destination: [NavigationBar]'s own [Material] reinstalls the
  /// ambient text style, so a [DefaultTextStyle] wrapped around the whole bar
  /// never reaches the labels. [NavigationLabelScale] shrinks the text so the
  /// full word usually still fits before this ellipsis applies.
  Widget toDestination() {
    return DefaultTextStyle.merge(
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.ellipsis,
      child: NavigationDestination(
        icon: AppIcon(icon, fill: 1),
        selectedIcon: AppIcon(icon, fill: 1),
        label: getLabel(),
      ),
    );
  }

  /// Get tabs filtered by offline mode and feature availability
  static List<NavigationTab> getVisibleTabs({
    required bool isOffline,
    bool hasLiveTv = false,
    bool hasExplore = false,
    bool hasIptv = false,
    bool hasAggregator = false,
    bool hasMusic = true,
  }) {
    return allNavigationTabs.where((tab) {
      if (isOffline && tab.onlineOnly) return false;
      if (tab.id == NavigationTabId.music && !hasMusic) return false;
      if (tab.id == NavigationTabId.liveTv && !hasLiveTv) return false;
      if (tab.id == NavigationTabId.explore && !hasExplore) return false;
      if (tab.id == NavigationTabId.iptv && !hasIptv) return false;
      if (tab.id == NavigationTabId.aggregator && !hasAggregator) return false;
      if (tab.id == NavigationTabId.downloads && !PlatformDetector.supportsDownloads()) return false;
      return true;
    }).toList();
  }

  /// Get phone-specific tabs: fixed 5 online tabs (`媒体库 / 服务器 / TV / 搜索 / 设置`),
  /// or offline subset (`下载 / TV / 设置`).
  static List<NavigationTab> getPhoneVisibleTabs({required bool isOffline}) {
    if (isOffline) {
      return const [
        NavigationTab(
          id: NavigationTabId.downloads,
          onlineOnly: false,
          icon: Symbols.download_rounded,
          getLabel: _getDownloadsLabel,
        ),
        NavigationTab(
          id: NavigationTabId.iptv,
          onlineOnly: false,
          icon: Symbols.live_tv_rounded,
          getLabel: _getTvLabel,
        ),
        NavigationTab(
          id: NavigationTabId.settings,
          onlineOnly: false,
          icon: Symbols.settings_rounded,
          getLabel: _getSettingsLabel,
        ),
      ];
    }
    return phoneNavigationTabs;
  }

  /// Resolve which tab the phone layout should open to on launch.
  static NavigationTabId resolvePhoneDefaultTab({required bool isOffline, required NavigationTabId? preferredStartup}) {
    final tabs = getPhoneVisibleTabs(isOffline: isOffline);
    if (isOffline && tabs.any((t) => t.id == NavigationTabId.downloads)) {
      return NavigationTabId.downloads;
    }
    if (preferredStartup != null && tabs.any((t) => t.id == preferredStartup)) {
      return preferredStartup;
    }
    return NavigationTabId.discover;
  }

  /// Resolve which tab the app should open to on launch.
  ///
  /// Offline mode prefers Downloads when available. Online, honours the user's
  /// [preferredStartup] section when it is currently visible, otherwise falls
  /// back to the first visible tab (Home).
  static NavigationTabId resolveDefaultTab({
    required bool isOffline,
    required bool hasLiveTv,
    bool hasExplore = false,
    bool hasIptv = false,
    bool hasAggregator = false,
    bool hasMusic = true,
    required NavigationTabId? preferredStartup,
  }) {
    final tabs = getVisibleTabs(
      isOffline: isOffline,
      hasLiveTv: hasLiveTv,
      hasExplore: hasExplore,
      hasIptv: hasIptv,
      hasAggregator: hasAggregator,
      hasMusic: hasMusic,
    );
    if (isOffline && tabs.any((t) => t.id == NavigationTabId.downloads)) {
      return NavigationTabId.downloads;
    }
    if (preferredStartup != null && tabs.any((t) => t.id == preferredStartup)) {
      return preferredStartup;
    }
    return tabs.first.id;
  }
}

/// Sections offered as a startup destination, in navigation order. Live TV,
/// Explore, and IPTV are listed even while unavailable: startup opens Home and
/// switches once a server or source provides them.
const startupSectionTabs = [
  NavigationTabId.discover,
  NavigationTabId.libraries,
  NavigationTabId.music,
  NavigationTabId.liveTv,
  NavigationTabId.explore,
  NavigationTabId.iptv,
  NavigationTabId.aggregator,
  NavigationTabId.search,
];

// Label getters (must be top-level for const constructor)
String _getHomeLabel() => t.common.home;
String _getServersLabel() => LocaleSettings.currentLocale.languageCode == 'zh' ? '服务器' : 'Servers';
String _getExploreLabel() => t.navigation.explore;
String _getLibrariesLabel() => t.navigation.libraries;
String _getMusicLabel() => LocaleSettings.currentLocale.languageCode == 'zh' ? '音乐' : 'Music';
String _getLiveTvLabel() => t.navigation.liveTv;
String _getIptvLabel() => 'IPTV';
String _getAggregatorLabel() => LocaleSettings.currentLocale.languageCode == 'zh' ? '聚合源' : 'VOD Hub';
String _getTvLabel() => t.liveTv.live;
String _getSearchLabel() => t.common.search;
String _getDownloadsLabel() => t.navigation.downloads;
String _getSettingsLabel() => t.common.settings;

/// Phone bottom-bar navigation tabs in fixed display order:
/// 媒体库 (`discover`) · 服务器 (`servers`) · 直播 (`iptv`) · 搜索 (`search`) · 设置 (`settings`).
const phoneNavigationTabs = [
  NavigationTab(
    id: NavigationTabId.discover,
    onlineOnly: true,
    icon: Symbols.video_library_rounded,
    getLabel: _getLibrariesLabel,
  ),
  NavigationTab(id: NavigationTabId.servers, onlineOnly: true, icon: Symbols.dns_rounded, getLabel: _getServersLabel),
  NavigationTab(id: NavigationTabId.iptv, onlineOnly: false, icon: Symbols.live_tv_rounded, getLabel: _getTvLabel),
  NavigationTab(id: NavigationTabId.search, onlineOnly: true, icon: Symbols.search_rounded, getLabel: _getSearchLabel),
  NavigationTab(
    id: NavigationTabId.settings,
    onlineOnly: false,
    icon: Symbols.settings_rounded,
    getLabel: _getSettingsLabel,
  ),
];

/// All navigation tabs in display order
const allNavigationTabs = [
  NavigationTab(id: NavigationTabId.discover, onlineOnly: true, icon: Symbols.home_rounded, getLabel: _getHomeLabel),
  NavigationTab(
    id: NavigationTabId.libraries,
    onlineOnly: true,
    icon: Symbols.video_library_rounded,
    getLabel: _getLibrariesLabel,
  ),
  NavigationTab(
    id: NavigationTabId.music,
    onlineOnly: false,
    icon: Symbols.library_music_rounded,
    getLabel: _getMusicLabel,
  ),
  NavigationTab(id: NavigationTabId.liveTv, onlineOnly: true, icon: Symbols.live_tv_rounded, getLabel: _getLiveTvLabel),
  NavigationTab(
    id: NavigationTabId.explore,
    onlineOnly: true,
    icon: Symbols.explore_rounded,
    getLabel: _getExploreLabel,
  ),
  NavigationTab(id: NavigationTabId.iptv, onlineOnly: false, icon: Symbols.live_tv_rounded, getLabel: _getIptvLabel),
  NavigationTab(
    id: NavigationTabId.aggregator,
    onlineOnly: false,
    icon: Symbols.movie_filter_rounded,
    getLabel: _getAggregatorLabel,
  ),
  NavigationTab(id: NavigationTabId.search, onlineOnly: true, icon: Symbols.search_rounded, getLabel: _getSearchLabel),
  NavigationTab(
    id: NavigationTabId.downloads,
    onlineOnly: false,
    icon: Symbols.download_rounded,
    getLabel: _getDownloadsLabel,
  ),
  NavigationTab(
    id: NavigationTabId.settings,
    onlineOnly: false,
    icon: Symbols.settings_rounded,
    getLabel: _getSettingsLabel,
  ),
];
