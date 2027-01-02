// ignore_for_file: unused_catch_stack

import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:clashmi/app/local_services/vpn_service.dart';
import 'package:clashmi/app/modules/remote_config.dart';
import 'package:clashmi/app/modules/update_download.dart';
import 'package:clashmi/app/utils/install_referrer_utils.dart';
import 'package:clashmi/app/utils/log.dart';
import 'package:clashmi/app/utils/url_launcher_utils.dart';
import 'package:clashmi/i18n/strings.g.dart';
import 'package:clashmi/screens/dialog_utils.dart';
import 'package:clashmi/screens/theme_config.dart';
import 'package:clashmi/screens/theme_define.dart';
import 'package:clashmi/screens/widgets/framework.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

class VersionUpdateScreen extends LasyRenderingStatefulWidget {
  static RouteSettings routeSettings() {
    return const RouteSettings(name: "VersionUpdateScreen");
  }

  const VersionUpdateScreen({
    super.key,
    required this.updates,
    required this.retry,
  });

  final UpdateDownload updates;
  final Future<void> Function() retry;

  @override
  State<VersionUpdateScreen> createState() => _VersionUpdateScreenState();
}

class _VersionUpdateScreenState
    extends LasyRenderingState<VersionUpdateScreen> {
  bool _installing = false;
  bool _retrying = false;
  bool _openingBrowser = false;
  Timer? _reset;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _resetInstall);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _reset?.cancel();
    super.dispose();
  }

  void _resetInstall() {
    if (_reset == null) return;
    _reset?.cancel();
    _reset = null;
    _installing = false;
    if (mounted) setState(() {});
  }

  Future<void> _retry() async {
    if (_retrying) return;
    _retrying = true;
    setState(() {});
    try {
      await widget.retry();
    } finally {
      _retrying = false;
      if (mounted) setState(() {});
    }
  }

  String? _apkLink(UpdateStatus status) {
    if (status.notFound) return null;
    final uri = Uri.tryParse(status.target?.url.trim() ?? '');
    if (uri == null ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        !(uri.isScheme('https') || uri.isScheme('http'))) {
      return null;
    }
    return uri.toString();
  }

  Future<void> _openBrowser(UpdateTarget target) async {
    final current = widget.updates.value;
    if (_openingBrowser || current.target != target) return;
    final url = _apkLink(current) ?? RemoteConfig.kDefaultDownload;
    _openingBrowser = true;
    setState(() {});
    try {
      final error = await UrlLauncherUtils.loadUrl(
        url,
        mode: LaunchMode.externalApplication,
      );
      if (error == null || !mounted || widget.updates.value.target != target) {
        return;
      }
      final strings = Translations.of(context);
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: Text(strings.VersionUpdateScreen.openLinkFailed),
          content: SelectableText(url, textDirection: TextDirection.ltr),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(strings.meta.cancel),
            ),
            TextButton(
              onPressed: () async {
                try {
                  await Clipboard.setData(ClipboardData(text: url));
                  if (context.mounted) Navigator.pop(context);
                } on PlatformException catch (error, stack) {
                  if (context.mounted) {
                    DialogUtils.showExceptionDialog(context, error, stack);
                  }
                }
              },
              child: Text(strings.meta.copyUrl),
            ),
          ],
        ),
      );
    } finally {
      _openingBrowser = false;
      if (mounted) setState(() {});
    }
  }

  String _size(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KiB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MiB';
  }

  @override
  Widget build(BuildContext context) {
    final strings = Translations.of(context);
    final labels = strings.VersionUpdateScreen;
    return Scaffold(
      appBar: AppBar(title: Text(strings.meta.autoUpdate)),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: ValueListenableBuilder(
              valueListenable: widget.updates,
              builder: (context, status, _) {
                final target = status.target;
                if (target == null) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted &&
                        widget.updates.value.target == null &&
                        ModalRoute.of(context)?.isCurrent == true) {
                      Navigator.maybePop(context);
                    }
                  });
                  return const SizedBox.shrink();
                }
                final phase = status.phase;
                final ready = phase == UpdatePhase.ready;
                final resumable =
                    status.received > 0 &&
                    (phase == UpdatePhase.failed || phase == UpdatePhase.idle);
                final total = status.total;
                final fraction = total == null || total <= 0
                    ? null
                    : (status.received / total).clamp(0.0, 1.0);
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      ready
                          ? labels.versionReady(p: target.version)
                          : strings.meta.hasNewVersion(p: target.version),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: ThemeConfig.kFontSizeListItem,
                        fontWeight: ThemeConfig.kFontWeightListItem,
                        color: ThemeDefine.kColorBlue,
                      ),
                    ),
                    const SizedBox(height: 24),
                    if (phase == UpdatePhase.downloading || resumable) ...[
                      Text(resumable ? labels.interrupted : labels.downloading),
                      const SizedBox(height: 12),
                      if (!resumable || fraction != null)
                        LinearProgressIndicator(value: fraction),
                      const SizedBox(height: 8),
                      Text(
                        fraction == null
                            ? _size(status.received)
                            : '${(fraction * 100).floor()}%   ${_size(status.received)} / ${_size(total!)}',
                        textDirection: TextDirection.ltr,
                      ),
                      if (resumable) ...[
                        const SizedBox(height: 16),
                        ElevatedButton(
                          onPressed: _retrying ? null : _retry,
                          child: Text(labels.resumeDownload),
                        ),
                      ],
                    ] else if (phase == UpdatePhase.verifying) ...[
                      Text(labels.verifying),
                      const SizedBox(height: 12),
                      const LinearProgressIndicator(),
                    ] else if (ready)
                      ElevatedButton(
                        onPressed: _installing
                            ? null
                            : () => checkReplace(target),
                        child: Text(labels.update),
                      )
                    else ...[
                      if (phase == UpdatePhase.failed) ...[
                        Text(
                          labels.downloadFailed,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 12),
                      ],
                      ElevatedButton(
                        onPressed: _retrying ? null : _retry,
                        child: Text(
                          phase == UpdatePhase.failed
                              ? labels.retry
                              : strings.meta.download,
                        ),
                      ),
                    ],
                    if (target.extension == '.apk') ...[
                      const SizedBox(height: 16),
                      TextButton.icon(
                        icon: const Icon(Icons.open_in_new_outlined, size: 18),
                        label: Text(
                          _apkLink(status) == null
                              ? labels.openReleases
                              : labels.browserDownload,
                          textAlign: TextAlign.center,
                        ),
                        onPressed: _openingBrowser
                            ? null
                            : () => _openBrowser(target),
                      ),
                      if (phase == UpdatePhase.downloading)
                        Text(
                          labels.parallelDownloadHint,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                    ],
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Future<void> checkReplace(UpdateTarget target) async {
    if (_installing) return;
    _installing = true;
    setState(() {});
    try {
      final installer = await widget.updates.installer(target);
      if (!mounted ||
          installer == null ||
          widget.updates.value.target != target) {
        return;
      }
      if (target.extension == '.apk') {
        // The plugin's Dart wrapper discards the native launch result.
        final launched = await const MethodChannel(
          'app_installer',
        ).invokeMethod<bool>('installApk', {'apkPath': installer});
        if (launched != true) {
          widget.updates.invalidate(target);
          if (mounted && widget.updates.value.target == target) await _retry();
        } else if (mounted) {
          _reset = Timer(const Duration(seconds: 3), _resetInstall);
        }
        return;
      }
      await VPNService.stop();
      if (Platform.isWindows) {
        await launchUrl(Uri(path: installer, scheme: 'file'));
        await ServicesBinding.instance.exitApplication(AppExitType.required);
      } else if (Platform.isMacOS) {
        await launchUrl(Uri(path: installer, scheme: 'file'));
        await ServicesBinding.instance.exitApplication(AppExitType.required);
      } else if (Platform.isLinux) {
        if (!mounted) {
          return;
        }

        String? password = await DialogUtils.showPasswordInputDialog(context);
        if (password == null || password.isEmpty) {
          return;
        }
        final shell = Platform.environment['SHELL'] ?? 'bash';
        final arguments = ["-c"];
        final channelName = InstallReferrerUtils.getBuildChannelName();
        if (channelName.toLowerCase().contains("deb")) {
          arguments.add('echo "$password" | sudo -S dpkg -i "$installer"');
        } else if (channelName.toLowerCase().contains("rpm")) {
          arguments.add('echo "$password" | sudo -S rpm -i "$installer"');
        } else if (channelName.toLowerCase().contains("appimage")) {
          return;
        } else {
          arguments.add('echo "$password" | sudo -S dpkg -i "$installer"');
        }
        final result = await Process.run(shell, arguments);
        if (result.exitCode != 0) {
          if (!mounted) {
            return;
          }
          final tcontext = Translations.of(context);
          DialogUtils.showAlertDialog(
            context,
            tcontext.VersionUpdateScreen.installFailed(
              p: installer,
              code: result.exitCode,
            ),
            showCopy: true,
            showFAQ: true,
            withVersion: true,
          );
          return;
        }
        await ServicesBinding.instance.exitApplication(AppExitType.required);
      }
    } catch (err, stacktrace) {
      Log.w("VersionUpdateScreen.checkReplace exception ${err.toString()}");
      if (mounted) DialogUtils.showExceptionDialog(context, err, stacktrace);
    } finally {
      if (_reset == null) {
        _installing = false;
        if (mounted) setState(() {});
      }
    }
  }
}
