import 'dart:async';
import 'dart:io';

import 'package:PiliPlus/http/dns_resolver.dart';

/// Custom [HttpClient.connectionFactory] for Bilibili hosts whose system DNS
/// answers are known to be unreliable on some networks.
///
/// Cached host names keep their original SNI and certificate validation; only
/// the IP address used for the socket changes.
abstract final class ApiDnsConnector {
  static const List<String> _hostSuffixes = [
    '.bilibili.com',
    '.bilibili.cn',
    '.bilibili.tv',
    '.bilivideo.com',
    '.bilivideo.cn',
    '.hdslb.com',
    '.biliapi.net',
    '.biliapi.com',
    '.biliapi.cn',
  ];

  static const Set<String> _hosts = {
    'bilibili.com',
    'bilibili.cn',
    'bilibili.tv',
    'b23.tv',
  };

  static bool isSupportedHost(String host) =>
      _hosts.contains(host) || _hostSuffixes.any(host.endsWith);

  static Future<ConnectionTask<Socket>> connectionFactory(
    Uri uri,
    String? proxyHost,
    int? proxyPort,
  ) async {
    if (proxyHost != null) {
      return Socket.startConnect(proxyHost, proxyPort ?? uri.port);
    }
    if (isSupportedHost(uri.host)) {
      final addresses = await ApiDnsResolver.resolve(uri.host);
      if (addresses.isNotEmpty) {
        try {
          return await _connectToAddresses(addresses, uri);
        } catch (_) {
          // Fall through to the system resolver below.
        }
      }
    }
    return uri.isScheme('https')
        ? SecureSocket.startConnect(uri.host, uri.port)
        : Socket.startConnect(uri.host, uri.port);
  }

  /// Races the candidate addresses at the TLS layer as well, because some
  /// broken CDN edges accept TCP connections but never complete a handshake.
  static Future<ConnectionTask<Socket>> _connectToAddresses(
    List<InternetAddress> addresses,
    Uri uri,
  ) {
    final completer = Completer<ConnectionTask<Socket>>();
    var pending = addresses.length;
    Object? lastError;
    for (final address in addresses) {
      () async {
        Socket? raw;
        try {
          raw = await Socket.connect(
            address,
            uri.port,
            timeout: const Duration(seconds: 4),
          );
          Socket socket = raw;
          if (uri.isScheme('https')) {
            socket = await SecureSocket.secure(
              raw,
              host: uri.host,
            ).timeout(const Duration(seconds: 5));
          }
          if (!completer.isCompleted) {
            completer.complete(
              ConnectionTask.fromSocket(
                Future<Socket>.value(socket),
                () {
                  try {
                    socket.destroy();
                  } catch (_) {}
                },
              ),
            );
          } else {
            try {
              socket.destroy();
            } catch (_) {}
          }
        } catch (error) {
          try {
            raw?.destroy();
          } catch (_) {}
          lastError = error;
          pending--;
          if (pending == 0 && !completer.isCompleted) {
            completer.completeError(
              lastError ?? const SocketException('Connection failed'),
            );
          }
        }
      }();
    }
    return completer.future;
  }
}
