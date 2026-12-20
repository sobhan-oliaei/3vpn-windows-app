import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:math';

import 'package:sing_box/sing_box.dart';

import 'vpn_backend.dart';
import 'windows_config.dart';

/// Windows backend: runs the bundled `sing-box.exe` next to the app
/// executable as a child process, drives it through its Clash API and
/// stores the single subscription under `%APPDATA%\3vpn`.
///
/// TUN mode needs administrator rights; when the app is not elevated
/// it relaunches itself through UAC (the elevated instance picks up a
/// pending-connect marker and connects). System-proxy mode needs no
/// elevation and sets the WinINet proxy, restoring the previous values
/// on disconnect, exit or the next start after a crash.
class WindowsBackend implements VpnBackend {
  final _stateController = StreamController<SingBoxConnectionState>.broadcast();
  final _statsController = StreamController<SingBoxConnectionStats>.broadcast();

  SingBoxConnectionState _state = SingBoxConnectionState.initial;
  SingBoxSubscription? _subscription;
  List<SingBoxServerConfig> _servers = const [];
  String? _selectedId;
  bool _loaded = false;
  bool _initialized = false;

  Process? _core;
  Process? _probeCore;
  bool _stoppingCore = false;
  VpnConnectionMode _runningMode = VpnConnectionMode.tun;
  Map<String, dynamic>? _runningConfig;
  List<SingBoxServerConfig> _runningServers = const [];
  int _clashPort = 0;
  String _clashSecret = '';
  DateTime? _startedAt;
  Timer? _statsTimer;
  int _lastUploadTotal = 0;
  int _lastDownloadTotal = 0;
  DateTime? _lastStatsAt;
  IOSink? _logSink;
  bool? _elevatedCache;

  @override
  bool get isDesktop => true;

  // ---------------------------------------------------------------------
  // Paths
  // ---------------------------------------------------------------------

  Directory get _dataDir {
    final appData = Platform.environment['APPDATA'];
    final base =
        (appData != null && appData.isNotEmpty)
            ? appData
            : File(Platform.resolvedExecutable).parent.path;
    return Directory('$base\\3vpn');
  }

  File get _stateFile => File('${_dataDir.path}\\state.json');
  File get _configFile => File('${_dataDir.path}\\config.json');
  File get _probeConfigFile => File('${_dataDir.path}\\probe-config.json');
  File get _logFile => File('${_dataDir.path}\\core.log');
  File get _pidFile => File('${_dataDir.path}\\core.pid');
  File get _proxyBackupFile => File('${_dataDir.path}\\proxy-backup.json');
  String get _cacheFilePath => '${_dataDir.path}\\cache.db';

  String get _corePath {
    final override = Platform.environment['THREEVPN_CORE_PATH'];
    if (override != null && override.isNotEmpty) return override;
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    return '$exeDir\\sing-box.exe';
  }

  // ---------------------------------------------------------------------
  // Lifecycle
  // ---------------------------------------------------------------------

  @override
  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    await _dataDir.create(recursive: true);
    await _loadState();
    await _killOrphanCore();
    await _restoreSystemProxyIfBackedUp();
    final pending = _pendingConnect;
    if (pending != null) {
      _pendingConnect = null;
      await _saveState();
      if (await _isElevated()) {
        // The elevated relaunch: connect without asking again.
        unawaited(() async {
          try {
            await connect(
              _servers,
              selectedId: pending.selectedId,
              mode: pending.mode,
            );
          } catch (e) {
            _emitState(
              SingBoxConnectionState(
                status: SingBoxConnectionStatus.disconnected,
                error: e.toString(),
              ),
            );
          }
        }());
      }
    }
  }

  ({String selectedId, VpnConnectionMode mode})? _pendingConnect;

  Future<void> _loadState() async {
    if (_loaded) return;
    _loaded = true;
    try {
      if (!await _stateFile.exists()) return;
      final decoded = jsonDecode(await _stateFile.readAsString());
      if (decoded is! Map) return;
      final sub = decoded['subscription'];
      _subscription = sub is Map ? SingBoxSubscription.fromMap(sub) : null;
      final servers = decoded['servers'];
      _servers =
          servers is List
              ? [
                for (final s in servers)
                  if (s is Map) SingBoxServerConfig.fromMap(s),
              ]
              : const [];
      _selectedId = decoded['selectedId'] as String?;
      final pending = decoded['pendingConnect'];
      if (pending is Map && pending['selectedId'] is String) {
        _pendingConnect = (
          selectedId: pending['selectedId'] as String,
          mode:
              pending['mode'] == 'systemProxy'
                  ? VpnConnectionMode.systemProxy
                  : VpnConnectionMode.tun,
        );
      }
    } catch (_) {
      // A corrupt state file must not brick the app; start empty.
      _subscription = null;
      _servers = const [];
      _selectedId = null;
    }
  }

  Future<void> _saveState() async {
    await _dataDir.create(recursive: true);
    final data = <String, dynamic>{
      'subscription': _subscription?.toMap(),
      'servers': [for (final s in _servers) s.toMap()],
      'selectedId': _selectedId,
      'pendingConnect':
          _pendingConnect == null
              ? null
              : {
                'selectedId': _pendingConnect!.selectedId,
                'mode': _pendingConnect!.mode.name,
              },
    };
    final tmp = File('${_stateFile.path}.tmp');
    await tmp.writeAsString(jsonEncode(data), flush: true);
    await tmp.rename(_stateFile.path);
  }

  @override
  Stream<SingBoxConnectionState> get connectionStates =>
      _stateController.stream;

  @override
  Stream<SingBoxConnectionStats> get connectionStats => _statsController.stream;

  @override
  SingBoxConnectionState get currentState => _state;

  void _emitState(SingBoxConnectionState state) {
    _state = state;
    if (!_stateController.isClosed) _stateController.add(state);
  }

  // ---------------------------------------------------------------------
  // Subscription storage
  // ---------------------------------------------------------------------

  @override
  Future<List<SingBoxSubscription>> getSubscriptions() async {
    await _loadState();
    return [if (_subscription != null) _subscription!];
  }

  @override
  Future<SingBoxSubscription?> getSubscription(String id) async {
    await _loadState();
    return _subscription?.id == id ? _subscription : null;
  }

  @override
  Future<SingBoxSubscription> addSubscription(
    String url, {
    required String userAgent,
    required Map<String, String> headers,
    required Duration updateInterval,
  }) async {
    await _loadState();
    final id = 'sub-${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';
    final draft = SingBoxSubscription(
      id: id,
      name: '',
      url: url.trim(),
      userAgent: userAgent,
      headers: headers,
      autoUpdate: true,
      updateInterval: updateInterval,
    );
    final result = await _download(draft);
    _subscription = result.subscription;
    _servers = result.servers;
    _selectedId = _servers.isEmpty ? null : _servers.first.id;
    await _saveState();
    return _subscription!;
  }

  @override
  Future<SingBoxSubscription> updateSubscription(String id) async {
    await _loadState();
    final current = _subscription;
    if (current == null || current.id != id) {
      throw SingBoxSubscriptionException('No subscription with id $id');
    }
    try {
      final result = await _download(current);
      _subscription = result.subscription;
      _servers = result.servers;
      if (_selectedId == null || !_servers.any((s) => s.id == _selectedId)) {
        _selectedId = _servers.isEmpty ? null : _servers.first.id;
      }
      await _saveState();
      return _subscription!;
    } catch (e) {
      _subscription = current.copyWith(lastError: e.toString());
      await _saveState();
      rethrow;
    }
  }

  @override
  Future<void> removeSubscription(String id) async {
    await _loadState();
    if (_subscription?.id != id) return;
    _subscription = null;
    _servers = const [];
    _selectedId = null;
    await _saveState();
  }

  @override
  Future<void> editSubscription(SingBoxSubscription subscription) async {
    await _loadState();
    if (_subscription?.id != subscription.id) return;
    _subscription = subscription;
    await _saveState();
  }

  @override
  Future<List<SingBoxServerConfig>> getServerConfigs() async {
    await _loadState();
    return _servers;
  }

  @override
  Future<SingBoxServerConfig?> getActiveServerConfig() async {
    await _loadState();
    for (final server in _servers) {
      if (server.id == _selectedId) return server;
    }
    return null;
  }

  @override
  Future<void> setActiveServerConfig(String? id) async {
    await _loadState();
    _selectedId = id;
    await _saveState();
  }

  /// Downloads [draft]'s URL and parses it with the plugin's pure-Dart
  /// toolkit, mirroring the Android plugin's loader (30s timeout,
  /// 16MB cap, provider headers) plus slim-core protocol filtering.
  Future<
    ({SingBoxSubscription subscription, List<SingBoxServerConfig> servers})
  >
  _download(SingBoxSubscription draft) async {
    final uri = Uri.tryParse(draft.url);
    if (uri == null || !uri.hasAuthority) {
      throw SingBoxSubscriptionException(
        'Invalid URL: ${draft.url}',
        url: draft.url,
      );
    }
    final client =
        HttpClient()..connectionTimeout = const Duration(seconds: 30);
    final String body;
    final SubscriptionMeta meta;
    try {
      final response = await () async {
        final request = await client.getUrl(uri);
        request.headers.set(
          HttpHeaders.userAgentHeader,
          draft.userAgent ?? '3vpn (Windows)',
        );
        request.headers.set(HttpHeaders.acceptHeader, '*/*');
        draft.headers.forEach(request.headers.set);
        final response = await request.close();
        if (response.statusCode < 200 || response.statusCode >= 300) {
          await response.drain<void>();
          throw SingBoxSubscriptionException(
            'HTTP ${response.statusCode} ${response.reasonPhrase}'.trim(),
            url: draft.url,
            statusCode: response.statusCode,
          );
        }
        final bytes = <int>[];
        await for (final chunk in response) {
          bytes.addAll(chunk);
          if (bytes.length > 16 * 1024 * 1024) {
            throw SingBoxSubscriptionException(
              'The response is larger than 16 MB',
              url: draft.url,
            );
          }
        }
        return (
          bytes: bytes,
          meta: parseSubscriptionMeta((name) => response.headers.value(name)),
        );
      }().timeout(const Duration(seconds: 30));
      body = utf8.decode(response.bytes, allowMalformed: true);
      meta = response.meta;
    } on SingBoxSubscriptionException {
      rethrow;
    } on TimeoutException {
      throw SingBoxSubscriptionException(
        'Timed out after 30 s',
        url: draft.url,
      );
    } on IOException catch (e) {
      throw SingBoxSubscriptionException('$e', url: draft.url);
    } finally {
      client.close(force: true);
    }
    if (body.trim().isEmpty) {
      throw SingBoxSubscriptionException(
        'The subscription is empty',
        url: draft.url,
      );
    }

    final outbounds = SingBoxShareLink.parseSubscription(
      body,
      core: SingBoxCore.lx,
    );
    if (outbounds.isEmpty) {
      throw SingBoxSubscriptionException(
        'No supported servers found',
        url: draft.url,
      );
    }
    final supported =
        outbounds.where((o) => isSupportedBySlimCore(o.type)).toList();
    if (supported.isEmpty) {
      throw const VpnUserException(allServersUnsupportedMessage);
    }
    final previous = {for (final s in _servers) s.id: s};
    final servers = [
      for (final outbound in supported)
        SingBoxServerConfig.fromOutbound(
          outbound.json,
          id: '${draft.id}/${outbound.tag}',
          name: outbound.name ?? outbound.tag,
          link: outbound.link,
          subscriptionId: draft.id,
        ).copyWith(enabled: previous['${draft.id}/${outbound.tag}']?.enabled),
    ];
    final name =
        draft.name.trim().isNotEmpty ? draft.name : (meta.name ?? uri.host);
    final subscription = SingBoxSubscription(
      id: draft.id,
      name: name,
      url: draft.url,
      userAgent: draft.userAgent,
      headers: draft.headers,
      autoUpdate: draft.autoUpdate,
      updateInterval: draft.updateInterval,
      providerUpdateInterval: meta.updateInterval,
      lastUpdated: DateTime.now(),
      serverCount: servers.length,
      upload: meta.upload,
      download: meta.download,
      total: meta.total,
      expire: meta.expire,
      webPageUrl: meta.webPageUrl,
      supportUrl: meta.supportUrl,
      announce: meta.announce,
    );
    return (subscription: subscription, servers: servers);
  }

  // ---------------------------------------------------------------------
  // Connection
  // ---------------------------------------------------------------------

  @override
  Future<void> connect(
    List<SingBoxServerConfig> servers, {
    required String selectedId,
    required VpnConnectionMode mode,
  }) async {
    await _loadState();
    if (_core != null) await disconnect();
    final usable =
        servers
            .where(
              (s) =>
                  s.enabled &&
                  s.outbound != null &&
                  isSupportedBySlimCore(s.protocol),
            )
            .toList();
    if (usable.isEmpty) {
      throw const VpnUserException(allServersUnsupportedMessage);
    }

    if (mode == VpnConnectionMode.tun && !await _isElevated()) {
      // Relaunch the whole app elevated; the new instance connects via
      // the pending marker. This process exits on success.
      _pendingConnect = (selectedId: selectedId, mode: mode);
      await _saveState();
      await _relaunchElevated();
      throw const VpnUserException(
        'برای اتصال کامل (TUN) اجازه‌ی مدیر سیستم لازم است و داده نشد. '
        'می‌توانید از تنظیمات، حالت «پروکسی سیستمی» را انتخاب کنید.',
      );
    }

    _emitState(
      const SingBoxConnectionState(status: SingBoxConnectionStatus.connecting),
    );
    try {
      final ports = await _freeLoopbackPorts(2);
      _clashPort = ports[0];
      _clashSecret = _randomHex(16);
      final proxyPort = mode == VpnConnectionMode.systemProxy ? ports[1] : 0;
      final config = buildWindowsConfig(
        servers: usable,
        selectedId: selectedId,
        mode: mode,
        clashPort: _clashPort,
        clashSecret: _clashSecret,
        cacheFilePath: _cacheFilePath,
        proxyPort: proxyPort,
      );
      await _dataDir.create(recursive: true);
      await _configFile.writeAsString(jsonEncode(config), flush: true);
      await _checkConfig(_configFile);

      _runningConfig = config;
      _runningServers = usable;
      _runningMode = mode;
      _stoppingCore = false;
      _core = await _startCore(_configFile);
      await _pidFile.writeAsString('${_core!.pid}', flush: true);
      _watchCoreExit(_core!);
      await _waitForClashApi();

      if (mode == VpnConnectionMode.systemProxy) {
        await _setSystemProxy(proxyPort);
      }
      _startedAt = DateTime.now();
      _lastUploadTotal = 0;
      _lastDownloadTotal = 0;
      _lastStatsAt = null;
      _emitState(
        SingBoxConnectionState(
          status: SingBoxConnectionStatus.connected,
          startedAt: _startedAt,
        ),
      );
      _startStatsPolling();
    } catch (e) {
      await _teardownCore(restoreProxy: true);
      _emitState(
        SingBoxConnectionState(
          status: SingBoxConnectionStatus.disconnected,
          error: e.toString(),
        ),
      );
      rethrow;
    }
  }

  @override
  Future<void> disconnect() async {
    if (_core == null &&
        _state.status == SingBoxConnectionStatus.disconnected) {
      return;
    }
    _emitState(
      const SingBoxConnectionState(
        status: SingBoxConnectionStatus.disconnecting,
      ),
    );
    await _teardownCore(restoreProxy: true);
    _emitState(SingBoxConnectionState.initial);
    if (!_statsController.isClosed) {
      _statsController.add(SingBoxConnectionStats.empty);
    }
  }

  Future<void> _teardownCore({required bool restoreProxy}) async {
    _statsTimer?.cancel();
    _statsTimer = null;
    final core = _core;
    _core = null;
    _stoppingCore = true;
    if (core != null) {
      core.kill();
      try {
        await core.exitCode.timeout(const Duration(seconds: 5));
      } on TimeoutException {
        await Process.run('taskkill', ['/PID', '${core.pid}', '/F']);
      }
    }
    _runningConfig = null;
    _runningServers = const [];
    _startedAt = null;
    try {
      if (await _pidFile.exists()) await _pidFile.delete();
    } catch (_) {}
    if (restoreProxy) await _restoreSystemProxyIfBackedUp();
    await _logSink?.flush();
  }

  void _watchCoreExit(Process core) {
    unawaited(
      core.exitCode.then((code) async {
        if (_stoppingCore || !identical(_core, core)) return;
        _core = null;
        _statsTimer?.cancel();
        _statsTimer = null;
        _runningConfig = null;
        _startedAt = null;
        await _restoreSystemProxyIfBackedUp();
        _emitState(
          SingBoxConnectionState(
            status: SingBoxConnectionStatus.disconnected,
            error:
                'هسته‌ی VPN به‌طور غیرمنتظره متوقف شد (کد $code). '
                'دوباره تلاش کنید؛ اگر تکرار شد، اشتراک را به‌روزرسانی کنید.',
          ),
        );
        if (!_statsController.isClosed) {
          _statsController.add(SingBoxConnectionStats.empty);
        }
      }),
    );
  }

  Future<void> _checkConfig(File configFile) async {
    if (!await File(_corePath).exists()) {
      throw const VpnUserException(
        'فایل هسته‌ی VPN (sing-box.exe) پیدا نشد. برنامه را دوباره نصب کنید.',
      );
    }
    final result = await Process.run(_corePath, [
      'check',
      '-c',
      configFile.path,
    ]).timeout(const Duration(seconds: 20));
    if (result.exitCode != 0) {
      throw SingBoxConfigException(
        'sing-box check failed: ${result.stderr}'.trim(),
      );
    }
  }

  Future<Process> _startCore(File configFile) async {
    final process = await Process.start(_corePath, [
      'run',
      '-c',
      configFile.path,
      '-D',
      _dataDir.path,
    ], workingDirectory: _dataDir.path);
    _logSink ??= _logFile.openWrite(mode: FileMode.append);
    final sink = _logSink!;
    sink.writeln(
      '--- 3vpn core start ${DateTime.now().toIso8601String()} '
      'config=${configFile.path}',
    );
    process.stdout.listen(sink.add, onError: (_) {});
    process.stderr.listen(sink.add, onError: (_) {});
    return process;
  }

  Future<void> _waitForClashApi() async {
    final deadline = DateTime.now().add(const Duration(seconds: 15));
    while (DateTime.now().isBefore(deadline)) {
      if (_core == null) break;
      try {
        final version = await _clashRequest('GET', '/version');
        if (version != null) return;
      } catch (_) {
        // Not up yet.
      }
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    throw const VpnUserException(
      'اتصال برقرار نشد؛ هسته‌ی VPN پاسخ نداد. دوباره تلاش کنید یا '
      'حالت پروکسی سیستمی را از تنظیمات انتخاب کنید.',
    );
  }

  Future<dynamic> _clashRequest(
    String method,
    String path, {
    Map<String, dynamic>? body,
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 3);
    try {
      final request = await client.openUrl(
        method,
        Uri.parse('http://127.0.0.1:$_clashPort$path'),
      );
      request.headers.set(
        HttpHeaders.authorizationHeader,
        'Bearer $_clashSecret',
      );
      if (body != null) {
        request.headers.contentType = ContentType.json;
        request.write(jsonEncode(body));
      }
      final response = await request.close().timeout(
        const Duration(seconds: 5),
      );
      final text = await response.transform(utf8.decoder).join();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException(
          'Clash API $method $path -> ${response.statusCode}',
        );
      }
      return text.trim().isEmpty ? null : jsonDecode(text);
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<void> selectOutbound(String groupTag, String outboundTag) async {
    if (_core == null) throw StateError('not connected');
    await _clashRequest(
      'PUT',
      '/proxies/${Uri.encodeComponent(groupTag)}',
      body: {'name': outboundTag},
    );
  }

  void _startStatsPolling() {
    _statsTimer?.cancel();
    _statsTimer = Timer.periodic(const Duration(seconds: 1), (_) async {
      if (_core == null) return;
      try {
        final data = await _clashRequest('GET', '/connections');
        if (data is! Map) return;
        final uploadTotal = (data['uploadTotal'] as num?)?.toInt() ?? 0;
        final downloadTotal = (data['downloadTotal'] as num?)?.toInt() ?? 0;
        final connections = data['connections'];
        final now = DateTime.now();
        var uploadSpeed = 0;
        var downloadSpeed = 0;
        final lastAt = _lastStatsAt;
        if (lastAt != null) {
          final seconds = now.difference(lastAt).inMilliseconds / 1000;
          if (seconds > 0) {
            uploadSpeed = max(
              0,
              ((uploadTotal - _lastUploadTotal) / seconds).round(),
            );
            downloadSpeed = max(
              0,
              ((downloadTotal - _lastDownloadTotal) / seconds).round(),
            );
          }
        }
        _lastUploadTotal = uploadTotal;
        _lastDownloadTotal = downloadTotal;
        _lastStatsAt = now;
        if (!_statsController.isClosed) {
          _statsController.add(
            SingBoxConnectionStats(
              uploadSpeed: uploadSpeed,
              downloadSpeed: downloadSpeed,
              uploadTotal: uploadTotal,
              downloadTotal: downloadTotal,
              connectionsIn: connections is List ? connections.length : 0,
              trafficAvailable: true,
              duration:
                  _startedAt == null
                      ? Duration.zero
                      : now.difference(_startedAt!),
            ),
          );
        }
      } catch (_) {
        // A missed poll is not fatal; the next tick retries.
      }
    });
  }

  // ---------------------------------------------------------------------
  // Real through-tunnel ping
  // ---------------------------------------------------------------------

  @override
  Stream<SingBoxPingResult> pingServers(
    List<SingBoxServerConfig> servers, {
    required int concurrency,
    required Duration timeout,
  }) {
    final controller = StreamController<SingBoxPingResult>();
    unawaited(() async {
      try {
        final usable =
            servers
                .where(
                  (s) =>
                      s.enabled &&
                      s.outbound != null &&
                      isSupportedBySlimCore(s.protocol),
                )
                .toList();
        // Servers the slim core cannot run are reported as failed
        // (red, no number) rather than silently dropped.
        for (final server in servers) {
          if (!usable.contains(server)) {
            controller.add(
              SingBoxPingResult.failure(
                'unsupported protocol',
                serverId: server.id,
              ),
            );
          }
        }
        if (usable.isEmpty) return;

        final url = Uri.parse(windowsUrlTestUrl);
        final targets = <SingBoxServerConfig, ({String address, int port})>{};
        var temporaryCore = false;
        if (_core != null &&
            _runningMode == VpnConnectionMode.tun &&
            _runningConfig != null) {
          // Connected through TUN: probe routes inside the running
          // config forward each server to the test host.
          final probe = SingBoxConfigBuilder.probeTargets(_runningConfig!);
          for (final server in usable) {
            final tag = tagForServer(_runningServers, server);
            final target = probe[tag];
            if (target != null) {
              targets[server] = (address: target.address, port: target.port);
            }
          }
        }
        if (targets.length < usable.length) {
          // Disconnected or system-proxy mode: a temporary probe core
          // without TUN. (While TUN is up this must not be used: its
          // traffic would re-enter the tunnel and double the number.)
          final ports = await _freeLoopbackPorts(usable.length);
          final config = buildWindowsProbeConfig(servers: usable, ports: ports);
          await _dataDir.create(recursive: true);
          await _probeConfigFile.writeAsString(jsonEncode(config), flush: true);
          await _checkConfig(_probeConfigFile);
          _probeCore = await _startCore(_probeConfigFile);
          temporaryCore = true;
          for (var i = 0; i < usable.length; i++) {
            targets[usable[i]] = (address: '127.0.0.1', port: ports[i]);
          }
          await _waitForPorts(ports);
        }

        var index = 0;
        Future<void> worker() async {
          while (index < usable.length) {
            final server = usable[index++];
            final target = targets[server];
            if (target == null) {
              controller.add(
                SingBoxPingResult.failure(
                  'no probe route',
                  serverId: server.id,
                ),
              );
              continue;
            }
            try {
              final result = await _measureHttpHead(
                target.address,
                target.port,
                url,
                timeout: timeout,
              );
              controller.add(
                SingBoxPingResult(
                  ping: result.milliseconds,
                  success: true,
                  serverId: server.id,
                  statusCode: result.statusCode,
                  url: windowsUrlTestUrl,
                ),
              );
            } catch (e) {
              controller.add(
                SingBoxPingResult.failure('$e', serverId: server.id),
              );
            }
          }
        }

        await Future.wait([
          for (var i = 0; i < max(1, concurrency); i++) worker(),
        ]);
        if (temporaryCore) {
          final probe = _probeCore;
          _probeCore = null;
          probe?.kill();
        }
      } catch (e) {
        for (final server in servers) {
          controller.add(SingBoxPingResult.failure('$e', serverId: server.id));
        }
        final probe = _probeCore;
        _probeCore = null;
        probe?.kill();
      } finally {
        await controller.close();
      }
    }());
    return controller.stream;
  }

  Future<void> _waitForPorts(List<int> ports) async {
    final deadline = DateTime.now().add(const Duration(seconds: 5));
    for (final port in ports) {
      while (true) {
        try {
          final socket = await Socket.connect(
            '127.0.0.1',
            port,
            timeout: const Duration(milliseconds: 300),
          );
          socket.destroy();
          break;
        } catch (_) {
          if (DateTime.now().isAfter(deadline)) return;
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      }
    }
  }

  /// HTTP HEAD through a probe route; time until response headers.
  /// (Same measurement as the Android plugin's proxyHead.)
  Future<({int milliseconds, int statusCode})> _measureHttpHead(
    String address,
    int port,
    Uri url, {
    required Duration timeout,
  }) async {
    final stopwatch = Stopwatch()..start();
    Duration left() {
      final remaining = timeout - stopwatch.elapsed;
      return remaining.isNegative ? Duration.zero : remaining;
    }

    var socket = await Socket.connect(address, port, timeout: timeout);
    socket.done.ignore();
    try {
      if (url.scheme == 'https') {
        socket = await SecureSocket.secure(
          socket,
          host: url.host,
        ).timeout(left());
        socket.done.ignore();
      }
      final path = url.path.isEmpty ? '/' : url.path;
      final target = url.hasQuery ? '$path?${url.query}' : path;
      final host = url.hasPort ? '${url.host}:${url.port}' : url.host;
      socket.add(
        ascii.encode(
          'HEAD $target HTTP/1.1\r\n'
          'Host: $host\r\n'
          'User-Agent: 3vpn\r\n'
          'Accept: */*\r\n'
          'Connection: close\r\n\r\n',
        ),
      );
      final statusCode = await _readHttpStatus(socket).timeout(left());
      return (
        milliseconds: stopwatch.elapsedMilliseconds,
        statusCode: statusCode,
      );
    } finally {
      socket.destroy();
    }
  }

  Future<int> _readHttpStatus(Stream<List<int>> socket) async {
    final bytes = <int>[];
    await for (final chunk in socket) {
      bytes.addAll(chunk);
      final end = _indexOfHeaderEnd(bytes);
      if (end >= 0) {
        final statusLine =
            latin1.decode(bytes.sublist(0, end)).split('\r\n')[0];
        final match = RegExp(
          r'^HTTP/\d(?:\.\d)? (\d{3})',
        ).firstMatch(statusLine);
        if (match == null) {
          throw FormatException('Not an HTTP response: $statusLine');
        }
        return int.parse(match.group(1)!);
      }
      if (bytes.length > 64 * 1024) {
        throw const FormatException('The response headers are too long');
      }
    }
    throw const SocketException('The connection was closed before a response');
  }

  int _indexOfHeaderEnd(List<int> bytes) {
    for (var i = 0; i + 3 < bytes.length; i++) {
      if (bytes[i] == 13 &&
          bytes[i + 1] == 10 &&
          bytes[i + 2] == 13 &&
          bytes[i + 3] == 10) {
        return i;
      }
    }
    return -1;
  }

  Future<List<int>> _freeLoopbackPorts(int count) async {
    final sockets = <ServerSocket>[];
    try {
      for (var i = 0; i < count; i++) {
        sockets.add(await ServerSocket.bind(InternetAddress.loopbackIPv4, 0));
      }
      return [for (final socket in sockets) socket.port];
    } finally {
      for (final socket in sockets) {
        await socket.close();
      }
    }
  }

  String _randomHex(int bytes) {
    final random = Random.secure();
    return List.generate(
      bytes,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  // ---------------------------------------------------------------------
  // Elevation (UAC)
  // ---------------------------------------------------------------------

  Future<bool> _isElevated() async {
    if (_elevatedCache != null) return _elevatedCache!;
    try {
      final result = await Process.run('powershell', [
        '-NoProfile',
        '-NonInteractive',
        '-Command',
        '[bool]([Security.Principal.WindowsPrincipal]'
            '[Security.Principal.WindowsIdentity]::GetCurrent())'
            '.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)',
      ]).timeout(const Duration(seconds: 15));
      _elevatedCache = result.stdout.toString().trim() == 'True';
    } catch (_) {
      _elevatedCache = false;
    }
    return _elevatedCache!;
  }

  /// Relaunches this app elevated and exits. Returns only when the
  /// user declined the UAC prompt (or launching failed).
  Future<void> _relaunchElevated() async {
    final exe = Platform.resolvedExecutable;
    String quote(String value) => "'${value.replaceAll("'", "''")}'";
    final result = await Process.run('powershell', [
      '-NoProfile',
      '-NonInteractive',
      '-Command',
      'Start-Process -FilePath ${quote(exe)} '
          "-ArgumentList '--connect' -Verb RunAs",
    ]).timeout(const Duration(seconds: 60));
    if (result.exitCode == 0) {
      // The elevated instance owns the tunnel now; this one must go so
      // only one instance (and one core) exists.
      await _logSink?.flush();
      exit(0);
    }
    _pendingConnect = null;
    await _saveState();
  }

  // ---------------------------------------------------------------------
  // Orphan core cleanup
  // ---------------------------------------------------------------------

  Future<void> _killOrphanCore() async {
    try {
      if (!await _pidFile.exists()) return;
      final pid = int.tryParse((await _pidFile.readAsString()).trim());
      await _pidFile.delete();
      if (pid == null || pid <= 0) return;
      final check = await Process.run('tasklist', [
        '/FI',
        'PID eq $pid',
        '/FO',
        'CSV',
        '/NH',
      ]);
      if (check.stdout.toString().toLowerCase().contains('sing-box.exe')) {
        await Process.run('taskkill', ['/PID', '$pid', '/F']);
      }
    } catch (_) {
      // Best effort only.
    }
  }

  // ---------------------------------------------------------------------
  // System proxy (WinINet registry)
  // ---------------------------------------------------------------------

  static const _internetSettingsKey =
      r'HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings';
  static const _proxyValueNames = [
    'ProxyEnable',
    'ProxyServer',
    'ProxyOverride',
    'AutoConfigURL',
  ];

  Future<Map<String, String?>> _readProxyValues() async {
    final values = <String, String?>{};
    for (final name in _proxyValueNames) {
      values[name] = await _regQuery(_internetSettingsKey, name);
    }
    return values;
  }

  Future<void> _setSystemProxy(int port) async {
    if (!await _proxyBackupFile.exists()) {
      final previous = await _readProxyValues();
      await _proxyBackupFile.writeAsString(jsonEncode(previous), flush: true);
    }
    await _regAdd(_internetSettingsKey, 'ProxyEnable', 'REG_DWORD', '1');
    await _regAdd(
      _internetSettingsKey,
      'ProxyServer',
      'REG_SZ',
      '127.0.0.1:$port',
    );
    await _regAdd(
      _internetSettingsKey,
      'ProxyOverride',
      'REG_SZ',
      '<local>;localhost;127.*',
    );
    await _regDelete(_internetSettingsKey, 'AutoConfigURL');
    _refreshWinInetProxy();
  }

  Future<void> _restoreSystemProxyIfBackedUp() async {
    try {
      if (!await _proxyBackupFile.exists()) return;
      final decoded = jsonDecode(await _proxyBackupFile.readAsString());
      if (decoded is Map) {
        for (final name in _proxyValueNames) {
          final value = decoded[name];
          if (value is String && value.isNotEmpty) {
            final type = name == 'ProxyEnable' ? 'REG_DWORD' : 'REG_SZ';
            await _regAdd(_internetSettingsKey, name, type, value);
          } else {
            await _regDelete(_internetSettingsKey, name);
          }
        }
        _refreshWinInetProxy();
      }
      await _proxyBackupFile.delete();
    } catch (_) {
      // Keep the backup file so the next start can retry.
    }
  }

  /// Tells WinINet (browsers etc.) that the proxy settings changed.
  void _refreshWinInetProxy() {
    try {
      final wininet = DynamicLibrary.open('wininet.dll');
      final internetSetOption = wininet.lookupFunction<
        Int32 Function(Pointer<Void>, Uint32, Pointer<Void>, Uint32),
        int Function(Pointer<Void>, int, Pointer<Void>, int)
      >('InternetSetOptionW');
      const settingsChanged = 39; // INTERNET_OPTION_SETTINGS_CHANGED
      const refresh = 37; // INTERNET_OPTION_REFRESH
      internetSetOption(nullptr, settingsChanged, nullptr, 0);
      internetSetOption(nullptr, refresh, nullptr, 0);
    } catch (_) {
      // Registry values are already correct; apps pick them up on
      // their next start even without the refresh broadcast.
    }
  }

  // ---------------------------------------------------------------------
  // Autostart + misc
  // ---------------------------------------------------------------------

  @override
  Future<void> setAutoStart(bool enabled) async {
    const runKey = r'HKCU\Software\Microsoft\Windows\CurrentVersion\Run';
    if (enabled) {
      await _regAdd(
        runKey,
        '3vpn',
        'REG_SZ',
        '"${Platform.resolvedExecutable}" --minimized',
      );
    } else {
      await _regDelete(runKey, '3vpn');
    }
  }

  @override
  Future<void> requestNotificationPermission() async {}

  @override
  Future<void> openVpnSettings() async {}

  @override
  Future<void> dispose() async {
    await disconnect();
    _probeCore?.kill();
    await _logSink?.close();
    await _stateController.close();
    await _statsController.close();
  }

  // ---------------------------------------------------------------------
  // Registry helpers (reg.exe)
  // ---------------------------------------------------------------------

  Future<String?> _regQuery(String key, String name) async {
    final result = await Process.run('reg', ['query', key, '/v', name]);
    if (result.exitCode != 0) return null;
    for (final line in result.stdout.toString().split('\n')) {
      final match = RegExp(
        '^\\s*${RegExp.escape(name)}\\s+REG_\\w+\\s+(.*?)\\s*\$',
      ).firstMatch(line);
      if (match != null) {
        var value = match.group(1)!.trim();
        if (value.startsWith('0x')) {
          value = '${int.tryParse(value.substring(2), radix: 16) ?? 0}';
        }
        return value;
      }
    }
    return null;
  }

  Future<void> _regAdd(
    String key,
    String name,
    String type,
    String value,
  ) async {
    await Process.run('reg', [
      'add',
      key,
      '/v',
      name,
      '/t',
      type,
      '/d',
      value,
      '/f',
    ]);
  }

  Future<void> _regDelete(String key, String name) async {
    await Process.run('reg', ['delete', key, '/v', name, '/f']);
  }
}
