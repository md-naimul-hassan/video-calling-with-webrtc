import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

typedef SignalingMessageHandler = void Function(Map<String, dynamic> message);

/// WebSocket signaling client for exchanging offers, answers, and ICE candidates.
class SignalingService {
  SignalingService({required this.serverUrl});

  final String serverUrl;

  WebSocketChannel? _channel;
  StreamSubscription? _subscription;
  String? peerId;
  String? roomId;

  SignalingMessageHandler? onMessage;
  VoidCallback? onConnected;
  VoidCallback? onDisconnected;
  void Function(Object error)? onError;

  bool get isConnected => _channel != null;

  Future<void> connect() async {
    await disconnect();

    final uri = Uri.parse(serverUrl);
    _channel = WebSocketChannel.connect(uri);

    await _channel!.ready;

    _subscription = _channel!.stream.listen(
      (raw) {
        try {
          final data = jsonDecode(raw as String) as Map<String, dynamic>;
          if (data['type'] == 'welcome') {
            peerId = data['peerId'] as String?;
          }
          onMessage?.call(data);
        } catch (e) {
          onError?.call(e);
        }
      },
      onDone: () {
        onDisconnected?.call();
        _channel = null;
      },
      onError: (Object error) {
        onError?.call(error);
        onDisconnected?.call();
      },
    );

    onConnected?.call();
  }

  void joinRoom(String room) {
    roomId = room;
    _send({
      'type': 'join',
      'roomId': room,
    });
  }

  void sendOffer({
    required String to,
    required Map<String, dynamic> sdp,
  }) {
    _send({
      'type': 'offer',
      'to': to,
      'sdp': sdp,
    });
  }

  void sendAnswer({
    required String to,
    required Map<String, dynamic> sdp,
  }) {
    _send({
      'type': 'answer',
      'to': to,
      'sdp': sdp,
    });
  }

  void sendCandidate({
    required String to,
    required Map<String, dynamic> candidate,
  }) {
    _send({
      'type': 'candidate',
      'to': to,
      'candidate': candidate,
    });
  }

  void leaveRoom() {
    if (roomId == null) return;
    _send({
      'type': 'leave',
      'roomId': roomId,
    });
    roomId = null;
  }

  void _send(Map<String, dynamic> message) {
    final channel = _channel;
    if (channel == null) return;
    channel.sink.add(jsonEncode(message));
  }

  Future<void> disconnect() async {
    leaveRoom();
    await _subscription?.cancel();
    _subscription = null;
    await _channel?.sink.close();
    _channel = null;
    peerId = null;
  }
}
