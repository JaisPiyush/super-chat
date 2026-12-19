// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:async/async.dart';
import 'package:compose/utils/platform_infos.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:managed_configurations/managed_configurations.dart';
import 'package:matrix/matrix_api_lite/utils/logs.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AppSettings<T> {
  textMessageMaxLength<int>('textMessageMaxLength', 16384),

  /// Max lines for unselected HTML/text bubbles; 0 = unlimited (no fade).
  messagePreviewMaxLines<int>('app.compose.message_preview_max_lines', 50),
  audioRecordingNumChannels<int>('audioRecordingNumChannels', 1),
  audioRecordingAutoGain<bool>('audioRecordingAutoGain', true),
  audioRecordingEchoCancel<bool>('audioRecordingEchoCancel', false),
  audioRecordingNoiseSuppress<bool>('audioRecordingNoiseSuppress', true),
  audioRecordingBitRate<int>('audioRecordingBitRate', 64000),
  audioRecordingSamplingRate<int>('audioRecordingSamplingRate', 48000),
  showNoGoogle<bool>('app.compose.show_no_google', false),
  unifiedPushRegistered<bool>('app.compose.unifiedpush.registered', false),
  unifiedPushEndpoint<String>('app.compose.unifiedpush.endpoint', ''),
  pushNotificationsGatewayUrl<String>(
    'pushNotificationsGatewayUrl',
    'http://localhost:5001/_matrix/push/v1/notify',
  ),
  pushNotificationsPusherFormat<String>(
    'pushNotificationsPusherFormat',
    'event_id_only',
  ),
  renderHtml<bool>('app.compose.renderHtml', true),
  fontSizeFactor<double>('app.compose.font_size_factor', 1.0),
  hideRedactedEvents<bool>('app.compose.hideRedactedEvents', false),
  hideUnknownEvents<bool>('app.compose.hideUnknownEvents', true),
  autoplayImages<bool>('app.compose.autoplay_images', true),
  sendTypingNotifications<bool>('app.compose.send_typing_notifications', true),
  sendPublicReadReceipts<bool>('app.compose.send_public_read_receipts', true),
  swipeRightToLeftToReply<bool>('app.compose.swipeRightToLeftToReply', true),
  sendOnEnter<bool>('app.compose.send_on_enter', false),
  displayNavigationRail<bool>('app.compose.display_navigation_rail', false),
  shareKeysWith<String>('app.compose.share_keys_with_2', 'all'),
  noEncryptionWarningShown<bool>(
    'app.compose.no_encryption_warning_shown',
    false,
  ),
  displayChatDetailsColumn('app.compose.display_chat_details_column', false),
  // AppConfig-mirrored settings
  applicationName<String>('app.compose.application_name', 'Compose'),
  defaultHomeserver<String>(
    'app.compose.default_homeserver',
    String.fromEnvironment(
      'SUPERCHAT_HOMESERVER',
      defaultValue: 'http://192.168.1.36:8008',
    ),
  ),
  // colorSchemeSeed stored as ARGB int
  colorSchemeSeedInt<int>('app.compose.color_scheme_seed', 0xFF5625BA),
  emojiSuggestionLocale<String>('emoji_suggestion_locale', ''),
  enableSoftLogout<bool>('app.compose.enable_soft_logout', true),
  enableMatrixNativeOIDC<bool>('app.compose.enable_matrix_native_oidc', true),
  presetHomeserver<String>('app.compose.preset_homeserver', ''),
  welcomeText<String>('app.compose.welcome_text', ''),
  website<String>('app.compose.website_url', 'https://fluffychat.im'),
  logoUrl<String>(
    'app.compose.logo_url',
    'https://fluffychat.im/assets/favicon.png',
  ),
  privacyPolicy<String>(
    'app.compose.privacy_policy_url',
    'https://fluffychat.im/privacy',
  ),
  tos<String>('app.compose.tos_url', 'https://fluffychat.im/tos'),
  sendTimelineEventTimeout<int>('app.compose.send_timeline_event_timeout', 15),
  webNotificationSound<bool>('app.compose.web_notification_sound', true),
  chatFilter<String>('app.compose.chat_filter', 'allChats'),
  hideRoomsInSpaces<bool>('app.compose.hideRoomsInSpaces', false),
  showThumbnailsInTimeline<bool>('app.compose.showThumbnailsInTimeline', true),
  doubleTapToReact<bool>('app.compose.double_tap_to_react', false),
  doubleTapReaction<String>('app.compose.double_tap_reaction', '❤️'),
  benchmarksInLogs<bool>('app.compose.benchmarks_in_logs', false),
  autoSendErrorReports<bool?>('app.compose.auto_send_eror_reports', null),
  knownErrorHashes<List<String>>('app.compose.known_crash_hashes', []),
  checkForUpdates<bool>('app.compose.check_for_updates', true),
  lastUpdateCheckDate<String>('app.compose.last_update_check_date', ''),
  fallbackLiveKitInstance<String>('app.compose.fallback_live_kit_instance', ''),
  roomCreationMaxInvite<int>('app.compose.room_creation_max_invite', 10);

  final String key;
  final T _defaultValue;

  const AppSettings(this.key, this._defaultValue);

  static SharedPreferences get store => _store!;
  static SharedPreferences? _store;

  static Map<String, Object?>? _platformConfiguration;

  T get defaultValue {
    final platformConfig = _platformConfiguration?[name];
    if (platformConfig is T) return platformConfig;
    return _defaultValue;
  }

  static Future<void> reset({bool loadWebConfigFile = true}) async {
    for (final setting in AppSettings.values) {
      await AppSettings.store.remove(setting.key);
    }
    await init(loadWebConfigFile: loadWebConfigFile);
  }

  static Future<SharedPreferences> init({bool loadWebConfigFile = true}) async {
    if (AppSettings._store != null) return AppSettings.store;

    final store = AppSettings._store = await SharedPreferences.getInstance();

    // Migrate wrong datatype for fontSizeFactor
    final fontSizeFactorString = Result(
      () => store.getString(AppSettings.fontSizeFactor.key),
    ).asValue?.value;
    if (fontSizeFactorString != null) {
      Logs().i('Migrate wrong datatype for fontSizeFactor!');
      await store.remove(AppSettings.fontSizeFactor.key);
      final fontSizeFactor = double.tryParse(fontSizeFactorString);
      if (fontSizeFactor != null) {
        await store.setDouble(AppSettings.fontSizeFactor.key, fontSizeFactor);
      }
    }

    if (store.getBool(AppSettings.sendOnEnter.key) == null) {
      await store.setBool(AppSettings.sendOnEnter.key, !PlatformInfos.isMobile);
    }
    if (store.getBool(AppSettings.doubleTapToReact.key) == null) {
      await store.setBool(
        AppSettings.doubleTapToReact.key,
        PlatformInfos.isMobile,
      );
    }

    // Load configuration from config.json file or MDM:
    if (PlatformInfos.isMobile) {
      _platformConfiguration =
          await ManagedConfigurations().getManagedConfigurations;
    } else if (kIsWeb && loadWebConfigFile) {
      try {
        final configJsonString = utf8.decode(
          (await http.get(Uri.parse('config.json'))).bodyBytes,
        );
        _platformConfiguration =
            json.decode(configJsonString) as Map<String, Object?>;
      } on FormatException catch (_) {
        Logs().v('[ConfigLoader] config.json not found');
      } catch (e) {
        Logs().v('[ConfigLoader] config.json not found', e);
      }
    }

    return store;
  }
}

extension AppSettingsBoolNExtension on AppSettings<bool?> {
  bool? get value {
    final value = Result(() => AppSettings.store.getBool(key));
    final error = value.asError;
    if (error != null) {
      Logs().e(
        'Unable to fetch $key from storage. Removing entry...',
        error.error,
        error.stackTrace,
      );
    }
    return value.asValue?.value;
  }

  Future<void> setItem(bool value) => AppSettings.store.setBool(key, value);
}

extension AppSettingsBoolExtension on AppSettings<bool> {
  bool get value {
    final value = Result(() => AppSettings.store.getBool(key));
    final error = value.asError;
    if (error != null) {
      Logs().e(
        'Unable to fetch $key from storage. Removing entry...',
        error.error,
        error.stackTrace,
      );
    }
    return value.asValue?.value ?? defaultValue;
  }

  Future<void> setItem(bool value) => AppSettings.store.setBool(key, value);
}

extension AppSettingsStringExtension on AppSettings<String> {
  String get value {
    final value = Result(() => AppSettings.store.getString(key));
    final error = value.asError;
    if (error != null) {
      Logs().e(
        'Unable to fetch $key from storage. Removing entry...',
        error.error,
        error.stackTrace,
      );
    }
    return value.asValue?.value ?? defaultValue;
  }

  Future<void> setItem(String value) => AppSettings.store.setString(key, value);
}

extension AppSettingsIntExtension on AppSettings<int> {
  int get value {
    final value = Result(() => AppSettings.store.getInt(key));
    final error = value.asError;
    if (error != null) {
      Logs().e(
        'Unable to fetch $key from storage. Removing entry...',
        error.error,
        error.stackTrace,
      );
    }
    return value.asValue?.value ?? defaultValue;
  }

  Future<void> setItem(int value) => AppSettings.store.setInt(key, value);
}

extension AppSettingsDoubleExtension on AppSettings<double> {
  double get value {
    final value = Result(() => AppSettings.store.getDouble(key));
    final error = value.asError;
    if (error != null) {
      Logs().e(
        'Unable to fetch $key from storage. Removing entry...',
        error.error,
        error.stackTrace,
      );
    }
    return value.asValue?.value ?? defaultValue;
  }

  Future<void> setItem(double value) => AppSettings.store.setDouble(key, value);
}

extension AppSettingsStringListExtension on AppSettings<List<String>> {
  List<String> get value {
    final value = Result(() => AppSettings.store.getStringList(key));
    final error = value.asError;
    if (error != null) {
      Logs().e(
        'Unable to fetch $key from storage. Removing entry...',
        error.error,
        error.stackTrace,
      );
    }
    return value.asValue?.value ?? defaultValue;
  }

  Future<void> setItem(List<String> value) =>
      AppSettings.store.setStringList(key, value);
}
