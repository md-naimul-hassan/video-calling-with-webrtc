import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'signaling_service.dart';

enum CallConnectionState {
  idle,
  connecting,
  connected,
  disconnected,
  failed,
}

/// Manages local/remote media and RTCPeerConnection lifecycle.
class WebRTCService {
  WebRTCService({required this.signaling});

  final SignalingService signaling;

  final RTCVideoRenderer localRenderer = RTCVideoRenderer();
  final RTCVideoRenderer remoteRenderer = RTCVideoRenderer();

  RTCPeerConnection? _peerConnection;
  MediaStream? _localStream;
  String? _remotePeerId;

  bool isMuted = false;
  bool isCameraOff = false;
  bool isFrontCamera = true;
  CallConnectionState connectionState = CallConnectionState.idle;

  final List<RTCIceCandidate> _pendingCandidates = [];

  VoidCallback? onStateChanged;
  void Function(String message)? onError;

  static const Map<String, dynamic> _iceServers = {
    'iceServers': [
      {'urls': 'stun:stun.l.google.com:19302'},
      {'urls': 'stun:stun1.l.google.com:19302'},
      {'urls': 'stun:stun2.l.google.com:19302'},
    ],
    'sdpSemantics': 'unified-plan',
    // Reduce CPU-based quality downgrades when the device can handle HD.
    'googCpuOveruseDetection': false,
  };

  /// Stable mobile target: 720p30.
  /// High min-bitrate (4–10 Mbps) was causing congestion → 320x192 @ 0 fps.
  static const int _videoMaxBitrate = 2500000; // 2.5 Mbps
  static const int _videoMinBitrate = 400000; // 0.4 Mbps floor
  static const int _videoStartBitrate = 1200000; // 1.2 Mbps start
  static const int _videoMaxFramerate = 30;

  Timer? _qualityBoostTimer;

  Future<void> initialize() async {
    await localRenderer.initialize();
    await remoteRenderer.initialize();

    signaling.onMessage = _handleSignalingMessage;
  }

  Future<void> openUserMedia() async {
    // Prefer a realistic 720p30 capture; cascade down if the device rejects it.
    final profiles = <Map<String, int>>[
      {'w': 1280, 'h': 720, 'fps': 30},
      {'w': 960, 'h': 540, 'fps': 30},
      {'w': 640, 'h': 480, 'fps': 30},
    ];

    MediaStream? stream;

    for (final profile in profiles) {
      try {
        stream = await navigator.mediaDevices.getUserMedia({
          'audio': {
            'echoCancellation': true,
            'noiseSuppression': true,
            'autoGainControl': true,
          },
          'video': {
            'facingMode': 'user',
            'width': {'ideal': profile['w'], 'max': 1280},
            'height': {'ideal': profile['h'], 'max': 720},
            'frameRate': {'ideal': profile['fps'], 'max': 30},
          },
        });
        break;
      } catch (_) {}
    }

    stream ??= await navigator.mediaDevices.getUserMedia({
      'audio': true,
      'video': {
        'facingMode': 'user',
        'width': {'ideal': 1280},
        'height': {'ideal': 720},
        'frameRate': {'ideal': 30},
      },
    });

    _localStream = stream;

    final videoTrack = stream.getVideoTracks().firstOrNull;
    if (videoTrack != null) {
      try {
        await videoTrack.applyConstraints({
          'width': {'ideal': 1280, 'max': 1280},
          'height': {'ideal': 720, 'max': 720},
          'frameRate': {'ideal': 30, 'max': 30},
        });
      } catch (_) {}
    }

    localRenderer.srcObject = stream;
    _notify();
  }

  Future<void> joinCall(String roomId) async {
    connectionState = CallConnectionState.connecting;
    _notify();

    if (_localStream == null) {
      await openUserMedia();
    }

    signaling.joinRoom(roomId);
  }

  Future<RTCPeerConnection> _createPeerConnection() async {
    final pc = await createPeerConnection(
      _iceServers,
      {
        'mandatory': {},
        'optional': [
          {'googCpuOveruseDetection': false},
          {'DtlsSrtpKeyAgreement': true},
        ],
      },
    );

    pc.onIceCandidate = (RTCIceCandidate candidate) {
      final remoteId = _remotePeerId;
      if (remoteId == null || candidate.candidate == null) return;
      signaling.sendCandidate(
        to: remoteId,
        candidate: candidate.toMap(),
      );
    };

    pc.onTrack = (RTCTrackEvent event) {
      if (event.streams.isNotEmpty) {
        remoteRenderer.srcObject = event.streams[0];
        connectionState = CallConnectionState.connected;
        _notify();
      }
    };

    pc.onConnectionState = (RTCPeerConnectionState state) {
      switch (state) {
        case RTCPeerConnectionState.RTCPeerConnectionStateConnected:
          connectionState = CallConnectionState.connected;
          unawaited(_applyVideoQuality(pc));
          _scheduleQualityBoosts(pc);
        case RTCPeerConnectionState.RTCPeerConnectionStateFailed:
          connectionState = CallConnectionState.failed;
          _qualityBoostTimer?.cancel();
        case RTCPeerConnectionState.RTCPeerConnectionStateDisconnected:
        case RTCPeerConnectionState.RTCPeerConnectionStateClosed:
          connectionState = CallConnectionState.disconnected;
          _qualityBoostTimer?.cancel();
        default:
          break;
      }
      _notify();
    };

    final local = _localStream;
    if (local != null) {
      for (final track in local.getTracks()) {
        await pc.addTrack(track, local);
      }
    }

    await _preferHardwareVideoCodec(pc);
    await _applyVideoQuality(pc);

    return pc;
  }

  /// Light re-apply after connect — don't fight bandwidth estimation every second.
  void _scheduleQualityBoosts(RTCPeerConnection pc) {
    _qualityBoostTimer?.cancel();
    var tick = 0;
    _qualityBoostTimer = Timer.periodic(const Duration(seconds: 3), (timer) {
      tick++;
      unawaited(_applyVideoQuality(pc));
      if (tick >= 3) timer.cancel();
    });
  }

  /// Prefer H.264 hardware encode for stable mobile decode.
  Future<void> _preferHardwareVideoCodec(RTCPeerConnection pc) async {
    try {
      final caps = await getRtpSenderCapabilities('video');
      final codecs = caps.codecs;
      if (codecs == null || codecs.isEmpty) return;

      int rank(RTCRtpCodecCapability codec) {
        final mime = codec.mimeType.toLowerCase();
        if (mime.contains('h264')) return 0;
        if (mime.contains('vp8')) return 1;
        if (mime.contains('vp9')) return 2;
        return 9;
      }

      final ordered = [...codecs]..sort((a, b) => rank(a).compareTo(rank(b)));

      for (final transceiver in await pc.getTransceivers()) {
        if (transceiver.sender.track?.kind == 'video') {
          await transceiver.setCodecPreferences(ordered);
        }
      }
    } catch (_) {}
  }

  Future<void> _applyVideoQuality(RTCPeerConnection pc) async {
    try {
      final senders = await pc.getSenders();
      for (final sender in senders) {
        if (sender.track?.kind != 'video') continue;

        final params = sender.parameters;
        // Balanced avoids freezing at tiny resolution when the network dips.
        params.degradationPreference = RTCDegradationPreference.BALANCED;

        final encodings = params.encodings;
        if (encodings == null || encodings.isEmpty) {
          params.encodings = [
            RTCRtpEncoding(
              maxBitrate: _videoMaxBitrate,
              minBitrate: _videoMinBitrate,
              maxFramerate: _videoMaxFramerate,
              scaleResolutionDownBy: 1.0,
            ),
          ];
        } else {
          for (final encoding in encodings) {
            encoding.maxBitrate = _videoMaxBitrate;
            encoding.minBitrate = _videoMinBitrate;
            encoding.maxFramerate = _videoMaxFramerate;
            encoding.scaleResolutionDownBy = 1.0;
          }
        }

        await sender.setParameters(params);
      }
    } catch (_) {}
  }

  /// Gentle SDP bitrate hints (aggressive mins caused congestion collapse).
  String _boostSdpBitrate(String sdp) {
    final maxKbps = (_videoMaxBitrate / 1000).round();
    final minKbps = (_videoMinBitrate / 1000).round();
    final startKbps = (_videoStartBitrate / 1000).round();

    var result = sdp.replaceAllMapped(
      RegExp(r'a=fmtp:(\d+) (.*)'),
      (match) {
        final pt = match.group(1)!;
        var params = match.group(2)!;
        if (!params.contains('x-google-max-bitrate')) {
          params = '$params;'
              'x-google-min-bitrate=$minKbps;'
              'x-google-start-bitrate=$startKbps;'
              'x-google-max-bitrate=$maxKbps';
        }
        return 'a=fmtp:$pt $params';
      },
    );

    if (result.contains('b=AS:')) {
      result = result.replaceAll(RegExp(r'b=AS:\d+'), 'b=AS:$maxKbps');
    } else {
      result = result.replaceFirst('m=video', 'b=AS:$maxKbps\r\nm=video');
    }

    return result;
  }

  RTCSessionDescription _boostDescription(RTCSessionDescription desc) {
    final sdp = desc.sdp;
    if (sdp == null || sdp.isEmpty) return desc;
    return RTCSessionDescription(_boostSdpBitrate(sdp), desc.type);
  }

  Future<void> _handleSignalingMessage(Map<String, dynamic> message) async {
    final type = message['type'] as String?;

    switch (type) {
      case 'peers':
        final peers = (message['peers'] as List<dynamic>? ?? [])
            .map((e) => e.toString())
            .where((id) => id != signaling.peerId)
            .toList();
        if (peers.isNotEmpty) {
          // Existing peer in room — we create the offer.
          await _createOffer(peers.first);
        }
      case 'peer-joined':
        // Wait for the new peer to send an offer (they will see us in peers).
        break;
      case 'offer':
        await _handleOffer(message);
      case 'answer':
        await _handleAnswer(message);
      case 'candidate':
        await _handleCandidate(message);
      case 'peer-left':
        await _handlePeerLeft(message);
      case 'error':
        connectionState = CallConnectionState.failed;
        onError?.call(message['message']?.toString() ?? 'Signaling error');
        _notify();
      default:
        break;
    }
  }

  Future<void> _createOffer(String remotePeerId) async {
    _remotePeerId = remotePeerId;
    _peerConnection ??= await _createPeerConnection();

    final offer = await _peerConnection!.createOffer({
      'offerToReceiveAudio': 1,
      'offerToReceiveVideo': 1,
    });
    final boostedOffer = _boostDescription(offer);
    await _peerConnection!.setLocalDescription(boostedOffer);

    signaling.sendOffer(
      to: remotePeerId,
      sdp: boostedOffer.toMap(),
    );
  }

  Future<void> _handleOffer(Map<String, dynamic> message) async {
    final from = message['from'] as String?;
    final sdp = message['sdp'] as Map<String, dynamic>?;
    if (from == null || sdp == null) return;

    _remotePeerId = from;
    _peerConnection ??= await _createPeerConnection();

    await _peerConnection!.setRemoteDescription(
      RTCSessionDescription(
        sdp['sdp'] as String,
        sdp['type'] as String,
      ),
    );

    await _flushPendingCandidates();

    final answer = await _peerConnection!.createAnswer({
      'offerToReceiveAudio': 1,
      'offerToReceiveVideo': 1,
    });
    final boostedAnswer = _boostDescription(answer);
    await _peerConnection!.setLocalDescription(boostedAnswer);

    signaling.sendAnswer(
      to: from,
      sdp: boostedAnswer.toMap(),
    );
  }

  Future<void> _handleAnswer(Map<String, dynamic> message) async {
    final sdp = message['sdp'] as Map<String, dynamic>?;
    if (sdp == null || _peerConnection == null) return;

    await _peerConnection!.setRemoteDescription(
      RTCSessionDescription(
        sdp['sdp'] as String,
        sdp['type'] as String,
      ),
    );

    await _flushPendingCandidates();
  }

  Future<void> _handleCandidate(Map<String, dynamic> message) async {
    final candidateMap = message['candidate'] as Map<String, dynamic>?;
    if (candidateMap == null) return;

    final candidate = RTCIceCandidate(
      candidateMap['candidate'] as String?,
      candidateMap['sdpMid'] as String?,
      candidateMap['sdpMLineIndex'] as int?,
    );

    final pc = _peerConnection;
    final remoteDesc = await pc?.getRemoteDescription();
    if (pc == null || remoteDesc == null) {
      _pendingCandidates.add(candidate);
      return;
    }

    await pc.addCandidate(candidate);
  }

  Future<void> _flushPendingCandidates() async {
    final pc = _peerConnection;
    if (pc == null) return;

    for (final candidate in _pendingCandidates) {
      await pc.addCandidate(candidate);
    }
    _pendingCandidates.clear();
  }

  Future<void> _handlePeerLeft(Map<String, dynamic> message) async {
    final peerId = message['peerId'] as String?;
    if (peerId != null && peerId == _remotePeerId) {
      remoteRenderer.srcObject = null;
      await _peerConnection?.close();
      _peerConnection = null;
      _remotePeerId = null;
      connectionState = CallConnectionState.disconnected;
      _notify();
    }
  }

  Future<void> toggleMute() async {
    isMuted = !isMuted;
    _localStream?.getAudioTracks().forEach((track) {
      track.enabled = !isMuted;
    });
    _notify();
  }

  Future<void> toggleCamera() async {
    isCameraOff = !isCameraOff;
    _localStream?.getVideoTracks().forEach((track) {
      track.enabled = !isCameraOff;
    });
    _notify();
  }

  Future<void> switchCamera() async {
    final videoTrack = _localStream?.getVideoTracks().firstOrNull;
    if (videoTrack == null) return;

    await Helper.switchCamera(videoTrack);
    isFrontCamera = !isFrontCamera;
    _notify();
  }

  Future<void> hangUp() async {
    _qualityBoostTimer?.cancel();
    _qualityBoostTimer = null;
    signaling.leaveRoom();

    for (final track in _localStream?.getTracks() ?? []) {
      await track.stop();
    }
    await _localStream?.dispose();
    _localStream = null;
    localRenderer.srcObject = null;
    remoteRenderer.srcObject = null;

    await _peerConnection?.close();
    _peerConnection = null;
    _remotePeerId = null;
    _pendingCandidates.clear();

    connectionState = CallConnectionState.idle;
    isMuted = false;
    isCameraOff = false;
    _notify();
  }

  void _notify() => onStateChanged?.call();

  Future<void> dispose() async {
    await hangUp();
    await localRenderer.dispose();
    await remoteRenderer.dispose();
    await signaling.disconnect();
  }
}
