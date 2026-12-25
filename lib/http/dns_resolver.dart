import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

/// Resolves API hosts with DNS-over-UDP when the system resolver returns
/// unreachable CDN addresses.
///
/// TLS still validates the original host name; this only changes which IP
/// address the socket connects to.
abstract final class ApiDnsResolver {
  static const List<String> defaultServers = ['223.5.5.5', '119.29.29.29'];

  static const Duration _cacheTtl = Duration(minutes: 2);

  static final Map<String, _CacheEntry> _cache = {};

  static void clearCache() => _cache.clear();

  static Future<List<InternetAddress>> resolve(
    String host, {
    List<String> servers = defaultServers,
    Duration timeout = const Duration(milliseconds: 1500),
  }) async {
    final cached = _cache[host];
    if (cached != null && cached.expiresAt.isAfter(DateTime.now())) {
      return cached.addresses;
    }
    for (final server in servers) {
      try {
        final addresses = await _query(host, server, timeout);
        if (addresses.isNotEmpty) {
          _cache[host] = _CacheEntry(
            addresses,
            DateTime.now().add(_cacheTtl),
          );
          return addresses;
        }
      } catch (_) {
        // Try the next server. The caller falls back to the system resolver.
      }
    }
    return const [];
  }

  static Future<List<InternetAddress>> _query(
    String host,
    String server,
    Duration timeout,
  ) async {
    final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    final id = Random().nextInt(0xffff);
    final completer = Completer<List<InternetAddress>>();
    final subscription = socket.listen((event) {
      if (event != RawSocketEvent.read || completer.isCompleted) return;
      final datagram = socket.receive();
      if (datagram == null) return;
      final addresses = parseResponse(datagram.data, expectedId: id);
      if (addresses == null) return;
      if (addresses.isEmpty) {
        completer.completeError(
          const FormatException('DNS response contains no A record'),
        );
      } else {
        completer.complete(addresses);
      }
    });
    final timer = Timer(timeout, () {
      if (!completer.isCompleted) {
        completer.completeError(TimeoutException('DNS timeout: $server'));
      }
    });
    try {
      socket.send(_buildQuery(host, id), InternetAddress(server), 53);
      return await completer.future;
    } finally {
      timer.cancel();
      await subscription.cancel();
      socket.close();
    }
  }

  static Uint8List _buildQuery(String host, int id) {
    final builder = BytesBuilder(copy: false)
      ..addByte(id >> 8)
      ..addByte(id & 0xff)
      ..add(const [0x01, 0x00, 0x00, 0x01])
      ..add(const [0x00, 0x00, 0x00, 0x00])
      ..add(const [0x00, 0x00]);
    for (final label in host.split('.')) {
      final bytes = label.codeUnits;
      builder
        ..addByte(bytes.length)
        ..add(bytes);
    }
    builder
      ..addByte(0)
      ..add(const [0x00, 0x01, 0x00, 0x01]);
    return builder.takeBytes();
  }

  /// Parses a DNS response and returns its A records.
  ///
  /// Returns `null` when [expectedId] does not match, so unrelated datagrams
  /// can be ignored by the caller.
  static List<InternetAddress>? parseResponse(
    Uint8List data, {
    int? expectedId,
  }) {
    if (data.length < 12) return null;
    if (expectedId != null && ((data[0] << 8) | data[1]) != expectedId) {
      return null;
    }
    final flags = (data[2] << 8) | data[3];
    if ((flags & 0x0f) != 0) return const [];

    final questionCount = (data[4] << 8) | data[5];
    final answerCount = (data[6] << 8) | data[7];
    var offset = 12;
    for (var i = 0; i < questionCount; i++) {
      offset = _skipName(data, offset);
      offset += 4;
    }
    if (offset > data.length) return const [];

    final addresses = <InternetAddress>[];
    for (var i = 0; i < answerCount; i++) {
      offset = _skipName(data, offset);
      if (offset + 10 > data.length) return addresses;
      final type = (data[offset] << 8) | data[offset + 1];
      final rdLength = (data[offset + 8] << 8) | data[offset + 9];
      offset += 10;
      if (offset + rdLength > data.length) return addresses;
      if (type == 1 && rdLength == 4) {
        addresses.add(
          InternetAddress.fromRawAddress(
            Uint8List.fromList(data.sublist(offset, offset + 4)),
          ),
        );
      }
      offset += rdLength;
    }
    return addresses;
  }

  static int _skipName(Uint8List data, int offset) {
    while (offset < data.length) {
      final length = data[offset];
      if (length == 0) return offset + 1;
      if (length & 0xc0 == 0xc0) return offset + 2;
      offset += length + 1;
    }
    return offset;
  }
}

final class _CacheEntry {
  _CacheEntry(this.addresses, this.expiresAt);

  final List<InternetAddress> addresses;
  final DateTime expiresAt;
}
