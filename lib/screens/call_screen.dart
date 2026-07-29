import 'package:first_project/config/app_config.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../services/signaling_service.dart';
import '../services/webrtc_service.dart';

class CallScreen extends StatefulWidget {
  const CallScreen({
    super.key,
    required this.displayName,
    required this.roomId,
    required this.isCaller,
  });

  final String displayName;
  final String roomId;
  final bool isCaller;

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> {
  late final SignalingService _signaling;
  late final WebRTCService _webrtc;
  String? _statusError;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _signaling = SignalingService(serverUrl: AppConfig.socketUrl);
    _webrtc = WebRTCService(signaling: _signaling);
    _webrtc.onStateChanged = () {
      if (mounted) setState(() {});
    };
    _webrtc.onError = (message) {
      if (mounted) setState(() => _statusError = message);
    };
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    try {
      await _webrtc.initialize();
      await _signaling.connect();
      await _webrtc.openUserMedia();
      await _webrtc.joinCall(widget.roomId);
      if (mounted) setState(() => _ready = true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _statusError = e.toString();
          _ready = true;
        });
      }
    }
  }

  Future<void> _hangUp() async {
    await _webrtc.hangUp();
    if (mounted) Navigator.of(context).pop();
  }

  String get _statusLabel {
    if (_statusError != null) return 'Connection failed';
    switch (_webrtc.connectionState) {
      case CallConnectionState.idle:
        return 'Preparing…';
      case CallConnectionState.connecting:
        return 'Waiting for peer…';
      case CallConnectionState.connected:
        return 'Connected';
      case CallConnectionState.disconnected:
        return 'Peer left';
      case CallConnectionState.failed:
        return 'Call failed';
    }
  }

  @override
  void dispose() {
    _webrtc.onStateChanged = null;
    _webrtc.onError = null;
    _webrtc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hasRemote = _webrtc.remoteRenderer.srcObject != null;

    return Scaffold(
      backgroundColor: const Color(0xFF071018),
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (hasRemote)
            RTCVideoView(
              _webrtc.remoteRenderer,
              objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
              filterQuality: FilterQuality.high,
            )
          else
            Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFF0F2430), Color(0xFF071018)],
                ),
              ),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!_ready ||
                        _webrtc.connectionState ==
                            CallConnectionState.connecting)
                      const CircularProgressIndicator(
                        color: Color(0xFF2DD4BF),
                      )
                    else
                      Icon(
                        _statusError != null
                            ? Icons.error_outline
                            : Icons.person_outline,
                        size: 72,
                        color: Colors.white24,
                      ),
                    const SizedBox(height: 20),
                    Text(
                      _statusLabel,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (_statusError != null) ...[
                      const SizedBox(height: 12),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 32),
                        child: Text(
                          _statusError!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.redAccent,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),

          // Top bar
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          widget.displayName,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        GestureDetector(
                          onTap: () {
                            Clipboard.setData(
                              ClipboardData(text: widget.roomId),
                            );
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Room code copied'),
                                duration: Duration(seconds: 1),
                              ),
                            );
                          },
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Room ${widget.roomId}',
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.7),
                                  fontSize: 13,
                                  letterSpacing: 1.2,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Icon(
                                Icons.copy_rounded,
                                size: 14,
                                color: Colors.white.withValues(alpha: 0.5),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: _webrtc.connectionState ==
                                    CallConnectionState.connected
                                ? const Color(0xFF2DD4BF)
                                : Colors.amber,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          _statusLabel,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Local PiP
          Positioned(
            right: 16,
            bottom: 120,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Container(
                width: 110,
                height: 160,
                color: Colors.black,
                child: _ready
                    ? RTCVideoView(
                        _webrtc.localRenderer,
                        mirror: _webrtc.isFrontCamera,
                        objectFit:
                            RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                        filterQuality: FilterQuality.medium,
                      )
                    : const ColoredBox(color: Colors.black26),
              ),
            ),
          ),

          // Controls
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _ControlButton(
                      icon: _webrtc.isMuted ? Icons.mic_off : Icons.mic,
                      label: _webrtc.isMuted ? 'Unmute' : 'Mute',
                      active: _webrtc.isMuted,
                      onTap: _webrtc.toggleMute,
                    ),
                    _ControlButton(
                      icon: _webrtc.isCameraOff
                          ? Icons.videocam_off
                          : Icons.videocam,
                      label: _webrtc.isCameraOff ? 'Cam on' : 'Cam off',
                      active: _webrtc.isCameraOff,
                      onTap: _webrtc.toggleCamera,
                    ),
                    _ControlButton(
                      icon: Icons.cameraswitch_rounded,
                      label: 'Flip',
                      onTap: _webrtc.switchCamera,
                    ),
                    _ControlButton(
                      icon: Icons.call_end_rounded,
                      label: 'End',
                      background: const Color(0xFFE11D48),
                      onTap: _hangUp,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ControlButton extends StatelessWidget {
  const _ControlButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
    this.background,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;
  final Color? background;

  @override
  Widget build(BuildContext context) {
    final bg = background ??
        (active
            ? Colors.white
            : Colors.white.withValues(alpha: 0.12));
    final fg = background != null
        ? Colors.white
        : (active ? Colors.black : Colors.white);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: bg,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(
              width: 58,
              height: 58,
              child: Icon(icon, color: fg, size: 26),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          label,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.75),
            fontSize: 12,
          ),
        ),
      ],
    );
  }
}
