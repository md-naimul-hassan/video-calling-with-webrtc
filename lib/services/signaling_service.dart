import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;

typedef SignalingMessageHandler = void Function(Map<String, dynamic> message);

/// Socket.IO signaling client for exchanging offers, answers, and ICE candidates.
class SignalingService {
  SignalingService({required this.serverUrl});

  final String serverUrl;

  io.Socket? _socket;
  String? peerId;
  String? roomId;

  SignalingMessageHandler? onMessage;
  VoidCallback? onConnected;
  VoidCallback? onDisconnected;
  void Function(Object error)? onError;

  bool get isConnected => _socket?.connected ?? false;

  Future<void> connect() async {
    await disconnect();

    final completer = Completer<void>();

    final socket = io.io(
      serverUrl,
      io.OptionBuilder()
          .setTransports(['websocket', 'polling'])
          .disableAutoConnect()
          .enableForceNew()
          .disableReconnection()
          .setTimeout(20000)
          .build(),
    );

    _socket = socket;

    socket.onConnect((_) {
      debugPrint('[signaling] connected to $serverUrl as ${socket.id}');
      onConnected?.call();
      if (!completer.isCompleted) completer.complete();
    });

    socket.onConnectError((error) {
      final message = '${_formatSocketError(error)} (url: $serverUrl)';
      debugPrint('[signaling] connect_error: $message');
      onError?.call(message);
      if (!completer.isCompleted) {
        completer.completeError(message);
      }
    });

    socket.onDisconnect((reason) {
      debugPrint('[signaling] disconnected: $reason');
      onDisconnected?.call();
    });

    socket.onError((error) {
      debugPrint('[signaling] error: $error');
      onError?.call('${_formatSocketError(error)} (url: $serverUrl)');
    });

    socket.on('signal', (data) {
      try {
        final message = _asStringKeyedMap(data);
        if (message == null) return;
        if (message['type'] == 'welcome') {
          peerId = message['peerId'] as String?;
          debugPrint('[signaling] welcome peerId=$peerId');
        }
        onMessage?.call(message);
      } catch (e) {
        onError?.call(e);
      }
    });

    socket.connect();

    try {
      await completer.future.timeout(
        const Duration(seconds: 20),
        onTimeout: () {
          throw TimeoutException(
            'Socket.IO timed out (url: $serverUrl). '
            'Use http://127.0.0.1:3000 on simulator, '
            'or http://MAC_LAN_IP:3000 on a real iPhone.',
          );
        },
      );
    } catch (e) {
      await disconnect();
      rethrow;
    }
  }

  void registerUser(String displayName) {
    _send({'type': 'register', 'displayName': displayName});
  }

  void callUser(String peerId) {
    _send({'type': 'call-user', 'to': peerId});
  }

  void acceptCall(String callId) {
    _send({'type': 'accept-call', 'callId': callId});
  }

  void rejectCall(String callId) {
    _send({'type': 'reject-call', 'callId': callId});
  }

  void cancelCall(String callId) {
    _send({'type': 'cancel-call', 'callId': callId});
  }

  void sendChatMessage({required String to, required String text}) {
    _send({'type': 'chat-message', 'to': to, 'text': text});
  }

  void joinRoom(String room) {
    roomId = room;
    _send({'type': 'join', 'roomId': room});
  }

  void sendOffer({required String to, required Map<String, dynamic> sdp}) {
    _send({'type': 'offer', 'to': to, 'sdp': sdp});
  }

  void sendAnswer({required String to, required Map<String, dynamic> sdp}) {
    _send({'type': 'answer', 'to': to, 'sdp': sdp});
  }

  void sendCandidate({
    required String to,
    required Map<String, dynamic> candidate,
  }) {
    _send({'type': 'candidate', 'to': to, 'candidate': candidate});
  }

  void leaveRoom() {
    if (roomId == null) return;
    _send({'type': 'leave', 'roomId': roomId});
    roomId = null;
  }

  void _send(Map<String, dynamic> message) {
    final socket = _socket;
    if (socket == null || !socket.connected) {
      debugPrint('[signaling] drop ${message['type']} — not connected');
      return;
    }
    socket.emit('signal', message);
  }

  Map<String, dynamic>? _asStringKeyedMap(dynamic data) {
    if (data is Map<String, dynamic>) return data;
    if (data is Map) {
      return data.map((key, value) => MapEntry(key.toString(), value));
    }
    return null;
  }

  String _formatSocketError(dynamic error) {
    final text = error?.toString() ?? 'unknown socket error';
    if (text.contains('parser error')) {
      return 'Socket.IO parser error — restart server with: npm run restart';
    }
    return text;
  }

  Future<void> disconnect() async {
    leaveRoom();
    final socket = _socket;
    _socket = null;
    peerId = null;
    socket?.dispose();
  }
}
