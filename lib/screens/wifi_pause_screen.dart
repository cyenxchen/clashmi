import 'package:clashmi/i18n/fork_network_location.dart';
import 'package:clashmi/i18n/wifi_pause.dart';
import 'package:clashmi/screens/fork_network_location_screen.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

class WifiPauseScreen extends StatefulWidget {
  const WifiPauseScreen({super.key});

  @override
  State<WifiPauseScreen> createState() => _WifiPauseScreenState();
}

class _WifiPauseScreenState extends State<WifiPauseScreen>
    with WidgetsBindingObserver {
  static const _channel = MethodChannel('clashmi_vpn_service');
  Map<String, dynamic>? _data;
  bool _busy = false;
  bool _error = false;
  bool _foreground = false;
  bool _background = false;
  bool _locationEnabled = false;
  bool _denied = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  Future<void> _location([String method = 'networkLocationStatus']) async {
    final status = await _channel.invokeMapMethod<String, bool>(method);
    _foreground = status?['foreground'] == true;
    _background = status?['background'] == true;
    _locationEnabled = status?['locationEnabled'] == true;
    if (_foreground) _denied = false;
  }

  Future<bool> _confirm(String title, String message, String action) async {
    final cancel = MaterialLocalizations.of(context).cancelButtonLabel;
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(title),
            content: Text(message),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(cancel),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(action),
              ),
            ],
          ),
        ) ==
        true;
  }

  Future<bool> _requestAccess() async {
    final text = WifiPauseText.of(context);
    final location = ForkNetworkLocationText.of(context);
    await _location();
    if (!mounted) return false;
    if (!_foreground) {
      await _location('requestNetworkLocationForeground');
      _denied = !_foreground;
      if (!mounted || _denied) return false;
    }
    if (!_background) {
      final proceed = await _confirm(
        location.background,
        text.backgroundHelp,
        location.requestBackground,
      );
      if (!mounted || !proceed) return false;
      await _location('requestNetworkLocationBackground');
      if (!mounted || !_foreground || !_background) return false;
    }
    if (!_locationEnabled) {
      final proceed = await _confirm(
        location.title,
        text.systemLocationHelp,
        text.openLocation,
      );
      if (!mounted || !proceed) return false;
      await _location('openSystemLocationSettings');
    }
    return mounted && _foreground && _background && _locationEnabled;
  }

  Future<void> _load([Map<String, dynamic>? change]) async {
    if (_busy || !mounted) return;
    setState(() => _busy = true);
    try {
      if (change?['enabled'] == true && !await _requestAccess()) {
        if (!mounted) return;
        change = null;
      }
      final result = await _channel.invokeMapMethod<String, dynamic>(
        change == null ? 'wifiPauseSettings' : 'saveWifiPause',
        change == null
            ? null
            : {
                'enabled': _data!['enabled'],
                'ssids': _data!['ssids'],
                'delay': _data!['delay'],
                ...change,
              },
      );
      await _location();
      _error = result == null;
      _data = result;
    } on Exception {
      _error = true;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addCurrent(String? displayed) async {
    await _load();
    if (!mounted ||
        _error ||
        displayed == null ||
        _data?['current'] != displayed) {
      return;
    }
    final names = (_data!['ssids'] as List).cast<String>();
    if (!names.contains(displayed)) {
      await _load({
        'ssids': [...names, displayed],
      });
    }
  }

  Future<void> _add(List<String> names) async {
    final text = WifiPauseText.of(context);
    final labels = MaterialLocalizations.of(context);
    String input = '';
    final ssid = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, refresh) {
          final valid =
              input.trim().isNotEmpty &&
              !names.contains(input) &&
              input != '<unknown ssid>';
          return AlertDialog(
            title: Text(text.add),
            content: TextField(
              autofocus: true,
              decoration: const InputDecoration(labelText: 'SSID'),
              onChanged: (value) => refresh(() => input = value),
              onSubmitted: (_) {
                if (valid) Navigator.pop(context, input);
              },
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(labels.cancelButtonLabel),
              ),
              FilledButton(
                onPressed: valid ? () => Navigator.pop(context, input) : null,
                child: Text(labels.okButtonLabel),
              ),
            ],
          );
        },
      ),
    );
    if (ssid != null) {
      await _load({
        'ssids': [...names, ssid],
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = WifiPauseText.of(context);
    final location = ForkNetworkLocationText.of(context);
    final names = (_data?['ssids'] as List? ?? const []).cast<String>();
    final current = _data?['current'] as String?;
    final delay = _data?['delay'] as int? ?? 3;
    return Scaffold(
      appBar: AppBar(
        title: Text(text.title),
        actions: [
          IconButton(
            onPressed: _busy ? null : () => _load(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          children: [
            if (_busy && _data == null) const LinearProgressIndicator(),
            if (_error) ListTile(title: Text(location.error)),
            if (_data != null) ...[
              SwitchListTile(
                title: Text(text.title),
                subtitle: Text(text.help),
                value: _data!['enabled'] == true,
                onChanged: _busy
                    ? null
                    : (enabled) => _load({'enabled': enabled}),
              ),
              if (_data!['alwaysOn'] == true)
                ListTile(title: Text(text.blocked)),
              ListTile(
                leading: const Icon(Icons.location_on_outlined),
                title: Text(location.title),
                subtitle: Text(
                  _denied
                      ? text.preciseHelp
                      : !_background
                      ? location.backgroundHelp
                      : !_locationEnabled
                      ? text.systemLocationHelp
                      : location.granted,
                ),
                trailing: const Icon(Icons.chevron_right),
                enabled: !_busy,
                onTap: () async {
                  if (_foreground && _background && !_locationEnabled) {
                    try {
                      await _channel.invokeMethod<void>(
                        'openSystemLocationSettings',
                      );
                      await _load();
                    } on Exception {
                      if (mounted) setState(() => _error = true);
                    }
                    return;
                  }
                  await Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => const ForkNetworkLocationScreen(),
                    ),
                  );
                  await _load();
                },
              ),
              ListTile(
                title: Text(text.delay),
                trailing: DropdownButton<int>(
                  value: delay,
                  items: [
                    for (final d in {0, 3, 5, 10, delay})
                      DropdownMenuItem(value: d, child: Text('$d')),
                  ],
                  onChanged: _busy
                      ? null
                      : (value) {
                          if (value != null) _load({'delay': value});
                        },
                ),
              ),
              const Divider(),
              for (final name in names)
                ListTile(
                  leading: const Icon(Icons.wifi),
                  title: Text(name),
                  trailing: IconButton(
                    tooltip: MaterialLocalizations.of(
                      context,
                    ).deleteButtonTooltip,
                    icon: const Icon(Icons.delete_outline),
                    onPressed: _busy
                        ? null
                        : () => _load({
                            'ssids': names.where((s) => s != name).toList(),
                          }),
                  ),
                ),
              ListTile(
                leading: const Icon(Icons.add_circle_outline),
                title: Text(text.addCurrent),
                subtitle: Text(current ?? text.unavailable),
                enabled: !_busy && current != null && !names.contains(current),
                onTap: () => _addCurrent(current),
              ),
              ListTile(
                leading: const Icon(Icons.add),
                title: Text(text.add),
                onTap: _busy ? null : () => _add(names),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
