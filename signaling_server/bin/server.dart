import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_web_socket/shelf_web_socket.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

/// Simple room-based WebRTC signaling server.
///
/// Run from this directory:
///   dart pub get
///   dart run bin/server.dart
void main(List<String> args) async {
  final port = args.isNotEmpty ? int.parse(args.first) : 8080;
  final rooms = <String, Set<_Client>>{};
  final clients = <String, _Client>{};

  final handler = webSocketHandler((WebSocketChannel webSocket, String? _) {
    final peerId = _randomId();
    final client = _Client(id: peerId, socket: webSocket);
    clients[peerId] = client;

    webSocket.sink.add(jsonEncode({
      'type': 'welcome',
      'peerId': peerId,
    }));

    stdout.writeln('[$peerId] connected (${clients.length} online)');

    webSocket.stream.listen(
      (raw) {
        try {
          final message = jsonDecode(raw as String) as Map<String, dynamic>;
          _handleMessage(
            client: client,
            message: message,
            rooms: rooms,
            clients: clients,
          );
        } catch (e) {
          webSocket.sink.add(jsonEncode({
            'type': 'error',
            'message': e.toString(),
          }));
        }
      },
      onDone: () => _removeClient(client, rooms, clients),
      onError: (_) => _removeClient(client, rooms, clients),
    );
  });

  final server = await shelf_io.serve(handler, InternetAddress.anyIPv4, port);
  stdout.writeln('CallLink signaling server listening on ws://${server.address.host}:$port');
  stdout.writeln('On physical devices, use your computer LAN IP, e.g. ws://192.168.1.10:$port');
}

void _handleMessage({
  required _Client client,
  required Map<String, dynamic> message,
  required Map<String, Set<_Client>> rooms,
  required Map<String, _Client> clients,
}) {
  final type = message['type'] as String?;

  switch (type) {
    case 'join':
      final roomId = (message['roomId'] as String?)?.toUpperCase();
      if (roomId == null || roomId.isEmpty) {
        client.send({'type': 'error', 'message': 'roomId required'});
        return;
      }

      if (client.roomId != null) {
        rooms[client.roomId]?.remove(client);
      }

      final room = rooms.putIfAbsent(roomId, () => <_Client>{});
      if (room.length >= 2) {
        client.send({
          'type': 'error',
          'message': 'Room is full (max 2 participants)',
        });
        return;
      }

      client.roomId = roomId;
      room.add(client);

      final peers = rooms[roomId]!
          .where((c) => c.id != client.id)
          .map((c) => c.id)
          .toList();

      client.send({
        'type': 'peers',
        'roomId': roomId,
        'peers': peers,
      });

      for (final peer in rooms[roomId]!) {
        if (peer.id == client.id) continue;
        peer.send({
          'type': 'peer-joined',
          'peerId': client.id,
          'roomId': roomId,
        });
      }

      stdout.writeln('[${client.id}] joined room $roomId (${rooms[roomId]!.length} in room)');

    case 'offer':
    case 'answer':
    case 'candidate':
      final to = message['to'] as String?;
      if (to == null || !clients.containsKey(to)) {
        client.send({'type': 'error', 'message': 'peer not found'});
        return;
      }
      final payload = Map<String, dynamic>.from(message);
      payload['from'] = client.id;
      clients[to]!.send(payload);

    case 'leave':
      _leaveRoom(client, rooms);

    default:
      client.send({'type': 'error', 'message': 'unknown type: $type'});
  }
}

void _leaveRoom(_Client client, Map<String, Set<_Client>> rooms) {
  final roomId = client.roomId;
  if (roomId == null) return;

  rooms[roomId]?.remove(client);
  for (final peer in rooms[roomId] ?? <_Client>{}) {
    peer.send({
      'type': 'peer-left',
      'peerId': client.id,
      'roomId': roomId,
    });
  }

  if (rooms[roomId]?.isEmpty ?? false) {
    rooms.remove(roomId);
  }

  stdout.writeln('[${client.id}] left room $roomId');
  client.roomId = null;
}

void _removeClient(
  _Client client,
  Map<String, Set<_Client>> rooms,
  Map<String, _Client> clients,
) {
  _leaveRoom(client, rooms);
  clients.remove(client.id);
  stdout.writeln('[${client.id}] disconnected (${clients.length} online)');
}

String _randomId() {
  const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
  final random = Random.secure();
  return List.generate(10, (_) => chars[random.nextInt(chars.length)]).join();
}

class _Client {
  _Client({required this.id, required this.socket});

  final String id;
  final WebSocketChannel socket;
  String? roomId;

  void send(Map<String, dynamic> message) {
    socket.sink.add(jsonEncode(message));
  }
}
