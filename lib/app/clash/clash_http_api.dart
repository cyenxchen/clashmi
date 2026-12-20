// ignore_for_file: non_constant_identifier_names

import 'dart:convert';
import 'dart:io';

import 'package:clashmi/app/clash/clash_config.dart';
import 'package:clashmi/app/runtime/return_result.dart';
import 'package:clashmi/app/utils/http_utils.dart';

class ClashConfigsTun {
  bool enable = false;
  String device = "";
  String stack = "";
  //"dns-hijack": null,
  bool auto_route = false;
  bool auto_detect_interface = false;
  int file_descriptor = 0;
  void fromJson(Map<String, dynamic>? map) {
    if (map == null) {
      return;
    }
    enable = map["enable"] ?? false;
    device = map["device"] ?? "";
    stack = map["stack"] ?? "";
    auto_route = map["auto-route"] ?? false;
    auto_detect_interface = map["auto-detect-interface"] ?? false;
    file_descriptor = map["file-descriptor"] ?? 0;
  }
}

class ClashConfigs {
  int port = 0;
  int socks_port = 0;
  int redir_port = 0;
  int tproxy_port = 0;
  int mixed_port = 0;
  ClashConfigsTun tun = ClashConfigsTun();
  /*
 "tun": {
        "enable": false,
        "device": "",
        "stack": "gVisor",
        "dns-hijack": null,
        "auto-route": false,
        "auto-detect-interface": false,
        "file-descriptor": 0
    }, */
  bool allow = false;
  String bind_address = "";
  bool inbound_tfo = false;
  bool inbound_mptcp = false;
  String mode = "direct";
  bool unified_delay = false;
  String log_level = "info";
  bool ipv6 = false;
  String interface_name = "";
  int routing_mark = 0;
  /* "geox-url": {
        "geo-site": "https://github.com/MetaCubeX/meta-rules-dat/releases/download/latest/geosite.dat"
        "geo-ip": "https://github.com/MetaCubeX/meta-rules-dat/releases/download/latest/geoip.dat",
        "mmdb": "https://github.com/MetaCubeX/meta-rules-dat/releases/download/latest/geoip.metadb",
        "asn": "https://github.com/MetaCubeX/meta-rules-dat/releases/download/latest/GeoLite2-ASN.mmdb",
    },*/
  bool geo_auto_update = false;
  int geo_update_interval = 24;
  bool geodata_mode = false;
  String geodata_loader = "";
  String geosite_matcher = "";
  bool tcp_concurrent = false;
  String find_process_mode = "off";
  bool sniffing = false;
  String global_client_fingerprint = "";
  String global_ua = "";
  bool etag_support = false;
  int keep_alive_idle = 0;
  int keep_alive_interval = 30;
  bool disable_keep_alive = false;

  void fromJson(Map<String, dynamic>? map) {
    if (map == null) {
      return;
    }
    {
      port = map["port"] ?? 0;
      socks_port = map["socks-port"] ?? 0;
      redir_port = map["redir-port"] ?? 0;
      tproxy_port = map["tproxy-port"] ?? 0;
      mixed_port = map["mixed-port"] ?? 0;
      tun.fromJson(map["tun"]);
      allow = map["allow-lan"] ?? false;
      bind_address = map["bind-address"] ?? "";
      inbound_tfo = map["inbound-tfo"] ?? false;
      inbound_mptcp = map["inbound-mptcp"] ?? false;
      mode = map["mode"] ?? "";
      unified_delay = map["unified-delay"] ?? false;
      log_level = map["log-level"] ?? "";
      ipv6 = map["ipv6"] ?? false;
      interface_name = map["interface-name"] ?? "";
      routing_mark = map["routing-mark"] ?? 0;
      /* "geox-url": {
        "geo-ip": "https://github.com/MetaCubeX/meta-rules-dat/releases/download/latest/geoip.dat",
        "mmdb": "https://github.com/MetaCubeX/meta-rules-dat/releases/download/latest/geoip.metadb",
        "asn": "https://github.com/MetaCubeX/meta-rules-dat/releases/download/latest/geoip.metadb",
        "geo-site": "https://github.com/MetaCubeX/meta-rules-dat/releases/download/latest/geosite.dat"
    },*/
      geo_auto_update = map["geo-auto-update"] ?? false;
      geo_update_interval = map["geo-update-interval"] ?? 0;
      geodata_mode = map["geodata-mode"] ?? false;
      geodata_loader = map["geodata-loader"] ?? "";
      geosite_matcher = map["geosite-matcher"] ?? "";
      tcp_concurrent = map["tcp-concurrent"] ?? false;
      find_process_mode = map["find-process-mode"] ?? "";
      sniffing = map["sniffing"] ?? false;
      global_client_fingerprint = map["global-client-fingerprint"] ?? "";
      global_ua = map["global-ua"] ?? "";
      etag_support = map["etag-support"] ?? false;
      keep_alive_idle = map["keep-alive-idle"] ?? 0;
      keep_alive_interval = map["keep-alive-interval"] ?? 0;
      disable_keep_alive = map["disable-keep-alive"] ?? false;
    }
  }
}

class ClashTraffic {
  int upload = 0;
  int download = 0;
  Map<String, dynamic> toJson() => {'up': upload, 'down': download};
  void fromJson(Map<String, dynamic>? map) {
    if (map == null) {
      return;
    }

    upload = map['up'] ?? 0;
    download = map['down'] ?? 0;
  }
}

class ClashConnectionsTrack {
  String start = "";
  List<String> chains = [];
  List<String> providerChains = [];
  String rule = "";
  String rulePayload = "";

  void fromJson(Map<String, dynamic>? map) {
    if (map == null) {
      return;
    }

    start = map['start'] ?? "";
    chains = List.from(map['chains'] ?? []);
    providerChains = List.from(map['providerChains'] ?? []);
    rule = map['rule'] ?? "";
    rulePayload = map['rulePayload'] ?? "";
  }

  Map<String, dynamic> toJson() => {
    'start': start,
    'chains': chains,
    'providerChains': providerChains,
    'rule': rule,
    'rulePayload': rulePayload,
  };
}

class ClashConnections {
  num uploadTotal = 0;
  num downloadTotal = 0;
  num memory = 0;
  List<ClashConnectionsTrack> connections = [];
  Map<String, dynamic> toJson() => {
    'uploadTotal': uploadTotal,
    'downloadTotal': downloadTotal,
    'memory': memory,
    'connections': connections.map((c) => c.toJson()).toList(),
  };
  void fromJson(Map<String, dynamic>? map, bool withConnectionsList) {
    if (map == null) {
      return;
    }

    uploadTotal = map['uploadTotal'] ?? 0;
    downloadTotal = map['downloadTotal'] ?? 0;
    memory = map['memory'] ?? 0;
    if (withConnectionsList) {
      var connectionsList = map['connections'];
      if (connectionsList is List) {
        connections = connectionsList
            .map((item) => ClashConnectionsTrack()..fromJson(item))
            .toList();
      }
    }
  }
}

class ClashLog {
  String type = "";
  String payload = "";
  Map<String, dynamic> toJson() => {'type': type, 'payload': payload};
  void fromJson(Map<String, dynamic>? map) {
    if (map == null) {
      return;
    }

    type = map['type'] ?? '';
    payload = map['payload'] ?? '';
  }
}

class ClashProxiesNode {
  List<String> all = [];
  String name = "";
  String now = "";
  String type = "";
  String icon = "";
  int? delay;
  bool hidden = false;
  // Provider-only nodes are not addressable through /proxies/{name}.
  String? providerName;
  String testUrl = '';
  String expectedStatus = '';
  final Map<String, int?> delaysByUrl = {};
  final Map<String, bool> aliveByUrl = {};

  bool get isGroup => ClashProtocolType.GroupToList().contains(type);
  int? delayForUrl(String url) => url.isEmpty ? delay : delaysByUrl[url];

  bool get isVisibleGroup =>
      !hidden && ClashProtocolType.GroupToList().contains(type);

  Map<String, dynamic> toJson() => {
    'all': all,
    'name': name,
    'now': now,
    'type': type,
    'icon': icon,
    'delay': delay,
    'hidden': hidden,
  };
  void fromJson(Map<String, dynamic>? map) {
    if (map == null) {
      return;
    }

    name = map['name'] ?? "";
    now = map['now'] ?? "";
    type = map['type'] ?? "";
    icon = map['icon'] ?? "";
    all = List.from(map['all'] ?? []);
    hidden = map['hidden'] ?? false;
    testUrl = map['testUrl'] ?? '';
    expectedStatus = map['expectedStatus'] ?? '';
    delaysByUrl.clear();
    aliveByUrl.clear();
    final extra = map['extra'];
    if (extra is Map) {
      for (final entry in extra.entries) {
        final state = entry.value;
        if (state is! Map) continue;
        if (state['alive'] is bool) {
          aliveByUrl[entry.key.toString()] = state['alive'];
        }
        final history = state['history'];
        final value = history is List && history.isNotEmpty
            ? history.last['delay']
            : null;
        delaysByUrl[entry.key.toString()] =
            state['alive'] != false && value is int && value > 0 ? value : null;
      }
    }
    var history = map['history'];
    if (history is List) {
      if (history.isNotEmpty) {
        delay = history.last["delay"] as int;
        if (delay == 0) {
          delay = null;
        }
      }
    }
  }
}

//https://yacd.haishan.me/#/proxies
//http://127.0.0.1:9090/proxies  GET application/json
class ClashProxies {
  List<ClashProxiesNode> proxies = [];

  void fromJson(Map<String, dynamic>? map) {
    if (map == null) {
      return;
    }

    proxies.clear();
    var p = map['proxies'];
    if (p is Map) {
      Set<String> toRemove = {};
      p.forEach((key, value) {
        var node = ClashProxiesNode();
        node.fromJson(value);
        if (node.type.toLowerCase() != "dns") {
          proxies.add(node);
        } else {
          toRemove.add(node.name);
        }
      });
      List<String> globalAll = [];
      for (int i = 0; i < proxies.length; ++i) {
        proxies[i].all.removeWhere((ele) => toRemove.contains(ele));
        proxies[i].delay = updateGroupDelay(proxies[i]);
        if (proxies[i].name == "GLOBAL") {
          globalAll = proxies[i].all;
        }
      }
      List<ClashProxiesNode> globalAllProxies = [];
      for (var tag in globalAll) {
        for (int i = 0; i < proxies.length; ++i) {
          if (tag == proxies[i].name) {
            globalAllProxies.add(proxies[i]);
            proxies.removeAt(i);
            break;
          }
        }
      }
      proxies.insertAll(0, globalAllProxies);
    }
  }

  void mergeProviders(Map<String, dynamic> map) {
    final providers = map['providers'];
    if (providers is! Map) {
      throw const FormatException('Invalid proxy provider response');
    }
    // Preserve existing top-level nodes; use the first provider for missing names.
    final merged = {for (final node in proxies) node.name: node};
    for (final entry in providers.entries) {
      final provider = entry.value;
      if (provider is! Map || provider['proxies'] is! List) {
        throw const FormatException('Invalid proxy provider nodes');
      }
      for (final item in provider['proxies']) {
        if (item is! Map<String, dynamic> || item['name'] is! String) {
          throw const FormatException('Invalid proxy provider node');
        }
        final node = ClashProxiesNode()..fromJson(item);
        if (node.type.toLowerCase() == 'dns') {
          continue;
        }
        node.providerName = entry.key.toString();
        merged.putIfAbsent(node.name, () => node);
      }
    }
    proxies = merged.values.toList();
    for (final node in proxies) {
      node.delay = updateGroupDelay(node);
    }
  }

  int? updateGroupDelay(ClashProxiesNode node, [Set<String>? visited]) {
    visited ??= {};
    if (!visited.add(node.name)) {
      return null;
    }
    if (node.type != ClashProtocolType.urltest.name &&
        node.type != ClashProtocolType.selector.name &&
        node.type != ClashProtocolType.fallback.name &&
        node.type != ClashProtocolType.loadBalance.name) {
      return node.delay;
    }
    if (node.now.isEmpty) {
      return node.delay;
    }
    ClashProxiesNode? nextNode;
    for (var proxy in proxies) {
      if (proxy.name == node.now) {
        nextNode = proxy;
        break;
      }
    }

    if (nextNode == null) {
      return node.delay;
    }
    if (node.testUrl.isNotEmpty) {
      return nextNode.delayForUrl(node.testUrl);
    }
    return updateGroupDelay(nextNode, visited);
  }
}

class ClashHttpApi {
  static String host = "http://127.0.0.1";
  static String wshost = "ws://127.0.0.1";
  static const int timeoutSeconds = 1;
  static int Function()? getControlPort;
  static String Function()? getSecret;

  static Map<String, String> getHeaders(String secret) {
    Map<String, String> headers = {};
    if (secret.isNotEmpty) {
      headers["Authorization"] = "Bearer $secret";
    }
    headers[HttpHeaders.contentTypeHeader] = "application/json; charset=UTF-8";
    return headers;
  }

  static Future<ReturnResult<ClashConfigs>> getConfigs() async {
    String secret = getSecret?.call() ?? "";
    Map<String, String> headers = getHeaders(secret);

    var result = await HttpUtils.httpGetRequest(
      "$host:${getControlPort?.call()}/configs",
      null,
      headers,
      const Duration(seconds: timeoutSeconds),
      null,
      null,
    );
    if (result.error != null) {
      return ReturnResult(error: result.error);
    }
    try {
      var decodedResponse = jsonDecode(result.data!.item2);
      ClashConfigs configs = ClashConfigs();
      configs.fromJson(decodedResponse);
      return ReturnResult(data: configs);
    } catch (err) {
      return ReturnResult(error: ReturnResultError(err.toString()));
    }
  }

  static Future<ReturnResult<int>> getDelay(
    String node, {
    String? providerName,
    String expectedStatus = '',
    String url = "https://www.gstatic.com",
    Duration timeout = const Duration(seconds: 5),
  }) async {
    String secret = getSecret?.call() ?? "";
    Map<String, String> headers = getHeaders(secret);

    final encodeNode = Uri.encodeComponent(node);
    final encodeUrl = Uri.encodeComponent(url);
    final encodeExpected = Uri.encodeComponent(expectedStatus);
    final path = providerName == null
        ? '/proxies/$encodeNode/delay'
        : '/providers/proxies/${Uri.encodeComponent(providerName)}/$encodeNode/healthcheck';
    var result = await HttpUtils.httpGetRequest(
      "$host:${getControlPort?.call()}$path?url=$encodeUrl&timeout=${timeout.inMilliseconds}&expected=$encodeExpected",
      null,
      headers,
      timeout + const Duration(seconds: timeoutSeconds),
      null,
      null,
    );
    if (result.error != null) {
      return ReturnResult(error: result.error);
    }
    try {
      var decodedResponse = jsonDecode(result.data!.item2);
      int? delay = decodedResponse["delay"];
      String? err = decodedResponse["message"];
      if (err != null) {
        return ReturnResult(error: ReturnResultError(err));
      }
      return ReturnResult(data: delay);
    } catch (err) {
      return ReturnResult(error: ReturnResultError(err.toString()));
    }
  }

  static Future<ReturnResult<List<ClashProxiesNode>>> getProxies() async {
    final port = getControlPort?.call();
    if (port == null || port == 0) {
      return ReturnResult(
        error: ReturnResultError('Proxy controller unavailable'),
      );
    }
    String secret = getSecret?.call() ?? "";
    Map<String, String> headers = getHeaders(secret);

    var result = await HttpUtils.httpGetRequest(
      "$host:$port/proxies",
      null,
      headers,
      const Duration(seconds: timeoutSeconds),
      null,
      null,
    );
    if (result.error != null) {
      return ReturnResult(error: result.error);
    }
    try {
      var decodedResponse = jsonDecode(result.data!.item2);
      ClashProxies proxies = ClashProxies();
      if (decodedResponse is! Map<String, dynamic> ||
          decodedResponse['proxies'] is! Map) {
        throw const FormatException('Invalid proxy response');
      }
      proxies.fromJson(decodedResponse);
      final providerResult = await HttpUtils.httpGetRequest(
        "$host:$port/providers/proxies",
        null,
        headers,
        const Duration(seconds: timeoutSeconds),
        null,
        null,
      );
      if (providerResult.error != null) {
        return ReturnResult(data: proxies.proxies, error: providerResult.error);
      }
      try {
        proxies.mergeProviders(jsonDecode(providerResult.data!.item2));
      } catch (err) {
        return ReturnResult(
          data: proxies.proxies,
          error: ReturnResultError(err.toString()),
        );
      }
      return ReturnResult(data: proxies.proxies);
    } catch (err) {
      return ReturnResult(error: ReturnResultError(err.toString()));
    }
  }

  static List<ClashProxiesNode> getNowChain(
    List<ClashProxiesNode> proxies,
    ClashProxiesNode node,
    String mode,
  ) {
    if (node.all.isEmpty) {
      return [node];
    }
    for (var proxy in proxies) {
      if (proxy.name == node.now) {
        List<ClashProxiesNode> nodes = getNowChain(proxies, proxy, mode);
        node.delay ??= proxy.delay;
        // Follow hidden groups to the selected node without using their
        // names as the rule-mode preview label.
        if (mode != ClashConfigsMode.rule.name || !node.hidden) {
          nodes.add(node);
        }
        return nodes;
      }
    }

    return [node];
  }

  static Future<ReturnResult<List<ClashProxiesNode>>> getNowProxy(
    String mode,
  ) async {
    if (mode.isEmpty) {
      return ReturnResult(data: null);
    }
    final result = await getProxies();
    if (result.error != null) {
      return ReturnResult(error: result.error);
    }
    if (result.data!.isEmpty) {
      return ReturnResult(data: null);
    }
    return ReturnResult(data: getProxyPreview(result.data!, mode));
  }

  static List<ClashProxiesNode> getProxyPreview(
    List<ClashProxiesNode> proxies,
    String mode,
  ) {
    if (mode == ClashConfigsMode.direct.name) {
      for (final proxy in proxies) {
        if (proxy.type == ClashProtocolType.direct.name) {
          return [proxy];
        }
      }
    } else if (mode == ClashConfigsMode.global.name) {
      for (final proxy in proxies) {
        if (proxy.name == "GLOBAL") {
          return getNowChain(proxies, proxy, mode);
        }
      }
    } else {
      // Rule mode has no single exit. Preview the first visible rule group.
      for (final proxy in proxies) {
        if (proxy.name != "GLOBAL" && proxy.isVisibleGroup) {
          return getNowChain(proxies, proxy, mode);
        }
      }
    }
    return [];
  }

  static Future<ReturnResultError?> setProxiesNode(
    String group,
    String node,
  ) async {
    String secret = getSecret?.call() ?? "";
    Map<String, String> headers = getHeaders(secret);

    final encodeGroup = Uri.encodeComponent(group);
    var body = JsonEncoder().convert({"name": node});
    var result = await HttpUtils.httpPutRequest(
      "$host:${getControlPort?.call()}/proxies/$encodeGroup",
      null,
      headers,
      body,
      const Duration(seconds: timeoutSeconds),
      null,
      null,
      null,
    );

    return result.error;
  }

  static Future<ReturnResult<List<String>>> dnsQuery(
    String domain, {
    String queryType = "A",
  }) async {
    String secret = getSecret?.call() ?? "";
    Map<String, String> headers = getHeaders(secret);
    var result = await HttpUtils.httpGetRequest(
      "$host:${getControlPort?.call()}/dns/query?name=$domain&type=$queryType",
      null,
      headers,
      const Duration(seconds: timeoutSeconds),
      null,
      null,
    );
    if (result.error != null) {
      return ReturnResult(error: result.error);
    }
    try {
      var decodedResponse = jsonDecode(result.data!.item2);
      final answer = decodedResponse["Answer"];
      List<String> ips = [];
      if (answer is List) {
        for (var item in answer) {
          String data = item["data"] ?? "";
          if (data.isNotEmpty) {
            ips.add(data);
          }
        }
        return ReturnResult(data: ips);
      }

      return ReturnResult(data: ips);
    } catch (err) {
      return ReturnResult(error: ReturnResultError(err.toString()));
    }
  }

  static Future<ReturnResultError?> setConfigsMode(String mode) async {
    return await setConfigs({"mode": mode});
  }

  static Future<ReturnResultError?> setConfigsTunEnable(bool enable) async {
    return await setConfigs({
      "tun": {"enable": enable},
    });
  }

  static Future<ReturnResultError?> setConfigs(
    Map<String, dynamic> object,
  ) async {
    String secret = getSecret?.call() ?? "";
    Map<String, String> headers = getHeaders(secret);

    var body = JsonEncoder().convert(object);
    var result = await HttpUtils.httpPatchRequest(
      "$host:${getControlPort?.call()}/configs",
      null,
      headers,
      body,
      const Duration(seconds: 2),
      null,
      null,
    );

    return result.error;
  }

  static String convertTrafficToStringDouble(num? value, {num kb = 1024}) {
    if (value == null || value < 0) {
      return "";
    }
    num kKB = kb;
    num kMB = kb * kKB;
    num kGB = kb * kMB;
    num kTB = kb * kGB;
    num kPB = kb * kTB;
    if (value >= kPB) {
      return "${(value / kPB).toStringAsFixed(1)} PB";
    }
    if (value >= kTB) {
      return "${(value / kTB).toStringAsFixed(1)} TB";
    }
    if (value >= kGB) {
      return "${(value / kGB).toStringAsFixed(1)} GB";
    }
    if (value >= kMB) {
      return "${(value / kMB).toStringAsFixed(1)} MB";
    }
    if (value >= kKB) {
      return "${(value / kKB).toStringAsFixed(1)} KB";
    }
    return "$value B";
  }
}
