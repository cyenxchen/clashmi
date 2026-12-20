import 'dart:async';

import 'package:after_layout/after_layout.dart';
import 'package:clashmi/app/clash/clash_http_api.dart';
import 'package:clashmi/app/modules/setting_manager.dart';
import 'package:clashmi/app/runtime/return_result.dart';
import 'package:clashmi/i18n/strings.g.dart';
import 'package:clashmi/screens/proxy_board_screen_widgets.dart';
import 'package:clashmi/screens/theme_config.dart';
import 'package:clashmi/screens/widgets/framework.dart';
import 'package:material_ui/material_ui.dart';

class ProxyBoardScreen extends LasyRenderingStatefulWidget {
  static RouteSettings routeSettings() {
    return const RouteSettings(name: "/");
  }

  const ProxyBoardScreen({super.key});

  @override
  State<ProxyBoardScreen> createState() => _ProxyBoardScreenState();
}

class _ProxyBoardScreenState extends LasyRenderingState<ProxyBoardScreen>
    with WidgetsBindingObserver, AfterLayoutMixin {
  late ProxyScreenProxiesNodeWidgetController _controller;
  late Future<ReturnResult<List<ClashProxiesNode>>> _proxiesFuture;

  @override
  void initState() {
    _proxiesFuture = ClashHttpApi.getProxies();
    _controller = ProxyScreenProxiesNodeWidgetController(
      onTesting: () {
        if (!mounted) {
          return;
        }
        setState(() {});
      },
    );
    super.initState();
  }

  @override
  FutureOr<void> afterFirstLayout(BuildContext context) async {}

  @override
  void dispose() {
    SettingManager.save();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tcontext = Translations.of(context);

    return Scaffold(
      appBar: PreferredSize(preferredSize: Size.zero, child: AppBar()),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(0, 20, 0, 0),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  InkWell(
                    onTap: () => Navigator.pop(context),
                    child: const SizedBox(
                      width: 50,
                      height: 30,
                      child: Icon(Icons.arrow_back_ios_outlined, size: 26),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      tcontext.meta.proxy,
                      textAlign: TextAlign.center,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: ThemeConfig.kFontWeightTitle,
                        fontSize: ThemeConfig.kFontSizeTitle,
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      SizedBox(
                        width: 50,
                        height: 30,
                        child: IconButton(
                          padding: EdgeInsets.zero,
                          tooltip: tcontext.meta.refresh,
                          onPressed:
                              _controller.delayTesting() == 0 &&
                                  !_controller.refreshing
                              ? refresh
                              : null,
                          icon: const Icon(Icons.refresh, size: 26),
                        ),
                      ),
                      Tooltip(
                        message: tcontext.meta.sort,
                        child: SizedBox(
                          width: 50,
                          height: 30,
                          child: InkWell(
                            child: Icon(
                              Icons.sort,
                              size: 26,
                              color: SettingManager.getConfig().ui.delayTestSort
                                  ? Colors.green
                                  : null,
                            ),
                            onTap: () {
                              SettingManager.getConfig().ui.delayTestSort =
                                  !SettingManager.getConfig().ui.delayTestSort;
                              setState(() {});
                            },
                          ),
                        ),
                      ),
                      _controller.delayTesting() != 0
                          ? Row(
                              children: [
                                SizedBox(width: 12),
                                Stack(
                                  children: [
                                    SizedBox(
                                      height: 26,
                                      width: 26,
                                      child: RepaintBoundary(
                                        child: CircularProgressIndicator(),
                                      ),
                                    ),
                                    Positioned(
                                      left: 0,
                                      top: 6,
                                      height: 20,
                                      width: 26,
                                      child: Text(
                                        _controller.delayTesting().toString(),
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize:
                                              _controller.delayTesting() > 999
                                              ? 8
                                              : 10,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                SizedBox(width: 12),
                              ],
                            )
                          : Tooltip(
                              message: tcontext.meta.latencyTest,
                              child: SizedBox(
                                width: 50,
                                height: 30,
                                child: InkWell(
                                  onTap: _controller.refreshing
                                      ? null
                                      : () {
                                          onTapTestDelay();
                                        },
                                  child: Icon(Icons.bolt_outlined, size: 26),
                                ),
                              ),
                            ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 15, 20, 0),
                  child: FutureBuilder<ReturnResult<List<ClashProxiesNode>>>(
                    future: _proxiesFuture,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting &&
                          !snapshot.hasData) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      final result = snapshot.data;
                      final data = result?.data ?? <ClashProxiesNode>[];
                      final error =
                          result?.error?.message ?? snapshot.error?.toString();
                      return Column(
                        children: [
                          if (snapshot.connectionState ==
                              ConnectionState.waiting)
                            const LinearProgressIndicator(),
                          if (error != null && data.isEmpty)
                            Padding(
                              padding: const EdgeInsets.all(12),
                              child: Text(tcontext.meta.updateFailed(p: error)),
                            ),
                          Expanded(
                            child: data.isEmpty
                                ? Center(
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(tcontext.meta.none),
                                        TextButton(
                                          onPressed: refresh,
                                          child: Text(tcontext.meta.refresh),
                                        ),
                                      ],
                                    ),
                                  )
                                : ProxyScreenProxiesNodeWidget(
                                    nodes: data,
                                    controller: _controller,
                                    errorMessage: error,
                                  ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void refresh() {
    final refreshNodes = _controller.refreshFun;
    if (refreshNodes != null) {
      refreshNodes();
      return;
    }
    _proxiesFuture = ClashHttpApi.getProxies();
    setState(() {});
  }

  Future<void> onTapTestDelay() async {
    return _controller.delayTest();
  }
}
