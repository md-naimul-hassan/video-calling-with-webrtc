import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import '../config/app_config.dart';
import '../services/signaling_service.dart';
import 'call_screen.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, required this.displayName});

  final String displayName;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _messageController = TextEditingController();
  late final SignalingService _signaling;

  final Map<String, List<_ChatMessage>> _messages = {};
  List<_OnlineMember> _members = [];
  _OnlineMember? _selectedMember;
  _IncomingCall? _incomingCall;
  _OutgoingCall? _outgoingCall;
  Timer? _ringTimer;
  String? _statusError;
  bool _connecting = true;
  bool _openingCall = false;

  @override
  void initState() {
    super.initState();
    _signaling = SignalingService(serverUrl: AppConfig.socketUrl);
    _signaling.onMessage = _handleSignal;
    _signaling.onDisconnected = () {
      if (mounted && !_openingCall) {
        setState(() => _connecting = true);
      }
    };
    _signaling.onError = (error) {
      if (mounted) setState(() => _statusError = error.toString());
    };
    _connectLobby();
  }

  Future<void> _connectLobby() async {
    if (!mounted) return;
    setState(() {
      _connecting = true;
      _statusError = null;
    });
    try {
      await _signaling.connect();
      _signaling.registerUser(widget.displayName);
      if (mounted) setState(() => _connecting = false);
    } catch (error) {
      if (mounted) {
        setState(() {
          _connecting = false;
          _statusError = error.toString();
        });
      }
    }
  }

  void _handleSignal(Map<String, dynamic> message) {
    if (!mounted) return;
    switch (message['type']) {
      case 'online-users':
        final rawUsers = message['users'] as List<dynamic>? ?? [];
        final members =
            rawUsers
                .whereType<Map>()
                .map(
                  (item) => _OnlineMember(
                    peerId: item['peerId']?.toString() ?? '',
                    displayName: item['displayName']?.toString() ?? 'Unknown',
                  ),
                )
                .where(
                  (member) =>
                      member.peerId.isNotEmpty &&
                      member.peerId != _signaling.peerId,
                )
                .toList()
              ..sort(
                (a, b) => a.displayName.toLowerCase().compareTo(
                  b.displayName.toLowerCase(),
                ),
              );
        setState(() {
          _members = members;
          final selectedId = _selectedMember?.peerId;
          _selectedMember = selectedId == null
              ? null
              : members.cast<_OnlineMember?>().firstWhere(
                  (member) => member?.peerId == selectedId,
                  orElse: () => null,
                );
        });
      case 'incoming-call':
        final callId = message['callId']?.toString();
        final roomId = message['roomId']?.toString();
        if (callId == null || roomId == null) return;
        setState(() {
          _incomingCall = _IncomingCall(
            callId: callId,
            roomId: roomId,
            callerName: message['callerName']?.toString() ?? 'Unknown caller',
          );
        });
        _startRinging();
      case 'call-ringing':
        final callId = message['callId']?.toString();
        final roomId = message['roomId']?.toString();
        if (callId == null || roomId == null) return;
        setState(() {
          _outgoingCall = _OutgoingCall(
            callId: callId,
            roomId: roomId,
            displayName:
                message['displayName']?.toString() ??
                _selectedMember?.displayName ??
                'User',
          );
        });
      case 'call-accepted':
        final roomId = message['roomId']?.toString();
        if (roomId == null) return;
        final wasCaller = _outgoingCall != null;
        final remoteName =
            message['displayName']?.toString() ??
            _incomingCall?.callerName ??
            _outgoingCall?.displayName ??
            'Call';
        _stopRinging();
        _openCall(roomId, remoteName, wasCaller);
      case 'call-rejected':
      case 'call-unavailable':
      case 'call-busy':
      case 'call-cancelled':
        _stopRinging();
        final text = message['message']?.toString() ?? 'Call ended';
        setState(() {
          _incomingCall = null;
          _outgoingCall = null;
        });
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(text)));
      case 'chat-message':
        final from = message['from']?.toString();
        final to = message['to']?.toString();
        final text = message['text']?.toString();
        if (from == null || to == null || text == null) return;
        final otherId = from == _signaling.peerId ? to : from;
        setState(() {
          _messages
              .putIfAbsent(otherId, () => [])
              .add(
                _ChatMessage(
                  text: text,
                  isMine: from == _signaling.peerId,
                  sentAt:
                      DateTime.tryParse(
                        message['timestamp']?.toString() ?? '',
                      ) ??
                      DateTime.now(),
                ),
              );
        });
      case 'error':
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(message['message']?.toString() ?? 'Error')),
        );
    }
  }

  void _startRinging() {
    _stopRinging();
    SystemSound.play(SystemSoundType.alert);
    HapticFeedback.vibrate();
    _ringTimer = Timer.periodic(const Duration(milliseconds: 1400), (_) {
      SystemSound.play(SystemSoundType.alert);
      HapticFeedback.vibrate();
    });
  }

  void _stopRinging() {
    _ringTimer?.cancel();
    _ringTimer = null;
  }

  Future<bool> _ensureCallPermissions() async {
    final statuses = await [Permission.camera, Permission.microphone].request();
    final granted =
        (statuses[Permission.camera]?.isGranted ?? false) &&
        (statuses[Permission.microphone]?.isGranted ?? false);
    if (!granted && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Camera and microphone permissions are required.'),
        ),
      );
    }
    return granted;
  }

  Future<void> _callMember(_OnlineMember member) async {
    if (_incomingCall != null || _outgoingCall != null) return;
    if (!await _ensureCallPermissions()) return;
    setState(() => _selectedMember = member);
    _signaling.callUser(member.peerId);
  }

  Future<void> _acceptIncomingCall() async {
    final call = _incomingCall;
    if (call == null) return;
    if (!await _ensureCallPermissions()) {
      _rejectIncomingCall();
      return;
    }
    _stopRinging();
    _signaling.acceptCall(call.callId);
  }

  void _rejectIncomingCall() {
    final call = _incomingCall;
    if (call == null) return;
    _stopRinging();
    _signaling.rejectCall(call.callId);
    setState(() => _incomingCall = null);
  }

  void _cancelOutgoingCall() {
    final call = _outgoingCall;
    if (call == null) return;
    _signaling.cancelCall(call.callId);
    setState(() => _outgoingCall = null);
  }

  Future<void> _openCall(
    String roomId,
    String remoteName,
    bool isCaller,
  ) async {
    if (_openingCall) return;
    _openingCall = true;
    setState(() {
      _incomingCall = null;
      _outgoingCall = null;
    });
    await _signaling.disconnect();
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CallScreen(
          displayName: remoteName,
          roomId: roomId,
          isCaller: isCaller,
        ),
      ),
    );
    _openingCall = false;
    if (mounted) await _connectLobby();
  }

  void _sendMessage() {
    final member = _selectedMember;
    final text = _messageController.text.trim();
    if (member == null || text.isEmpty) return;
    _signaling.sendChatMessage(to: member.peerId, text: text);
    _messageController.clear();
  }

  @override
  void dispose() {
    _stopRinging();
    _messageController.dispose();
    _signaling.onMessage = null;
    _signaling.onDisconnected = null;
    _signaling.onError = null;
    _signaling.disconnect();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF071018),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0C202A),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.displayName),
            Text(
              _connecting
                  ? 'Connecting…'
                  : '${_members.length} contact${_members.length == 1 ? '' : 's'} online',
              style: const TextStyle(
                color: Color(0xFF8BA5AF),
                fontSize: 12,
                fontWeight: FontWeight.w400,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            onPressed: _connecting ? null : _connectLobby,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: Stack(
        children: [
          Column(
            children: [
              if (_statusError != null)
                MaterialBanner(
                  content: Text(_statusError!),
                  actions: [
                    TextButton(
                      onPressed: _connectLobby,
                      child: const Text('RETRY'),
                    ),
                  ],
                ),
              _OnlineMembers(
                members: _members,
                selected: _selectedMember,
                onSelect: (member) => setState(() => _selectedMember = member),
                onCall: (member) => _callMember(member),
              ),
              const Divider(height: 1),
              Expanded(child: _buildConversation()),
            ],
          ),
          if (_incomingCall != null)
            _IncomingCallOverlay(
              call: _incomingCall!,
              onAccept: _acceptIncomingCall,
              onReject: _rejectIncomingCall,
            ),
          if (_outgoingCall != null)
            _OutgoingCallOverlay(
              call: _outgoingCall!,
              onCancel: _cancelOutgoingCall,
            ),
        ],
      ),
    );
  }

  Widget _buildConversation() {
    final member = _selectedMember;
    if (member == null) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.forum_outlined, size: 64, color: Color(0xFF45606B)),
            SizedBox(height: 16),
            Text(
              'Select an online contact',
              style: TextStyle(color: Color(0xFF8BA5AF), fontSize: 16),
            ),
          ],
        ),
      );
    }

    final messages = _messages[member.peerId] ?? const <_ChatMessage>[];
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          color: const Color(0xFF0A1921),
          child: Row(
            children: [
              _Avatar(name: member.displayName, radius: 20),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      member.displayName,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const Text(
                      'Online',
                      style: TextStyle(color: Color(0xFF2DD4BF), fontSize: 12),
                    ),
                  ],
                ),
              ),
              IconButton.filled(
                onPressed: () => _callMember(member),
                icon: const Icon(Icons.videocam_rounded),
              ),
            ],
          ),
        ),
        Expanded(
          child: messages.isEmpty
              ? const Center(
                  child: Text(
                    'Say hello 👋',
                    style: TextStyle(color: Color(0xFF627D87)),
                  ),
                )
              : ListView.builder(
                  reverse: true,
                  padding: const EdgeInsets.all(16),
                  itemCount: messages.length,
                  itemBuilder: (context, index) {
                    final message = messages[messages.length - index - 1];
                    return _MessageBubble(message: message);
                  },
                ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _messageController,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _sendMessage(),
                    decoration: InputDecoration(
                      hintText: 'Message ${member.displayName}',
                      filled: true,
                      fillColor: const Color(0xFF102731),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  onPressed: _sendMessage,
                  icon: const Icon(Icons.send_rounded),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _OnlineMembers extends StatelessWidget {
  const _OnlineMembers({
    required this.members,
    required this.selected,
    required this.onSelect,
    required this.onCall,
  });

  final List<_OnlineMember> members;
  final _OnlineMember? selected;
  final ValueChanged<_OnlineMember> onSelect;
  final ValueChanged<_OnlineMember> onCall;

  @override
  Widget build(BuildContext context) {
    if (members.isEmpty) {
      return const SizedBox(
        height: 92,
        child: Center(
          child: Text(
            'No other members online',
            style: TextStyle(color: Color(0xFF718A94)),
          ),
        ),
      );
    }
    return SizedBox(
      height: 112,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        scrollDirection: Axis.horizontal,
        itemCount: members.length,
        separatorBuilder: (_, _) => const SizedBox(width: 14),
        itemBuilder: (context, index) {
          final member = members[index];
          return InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => onSelect(member),
            child: Container(
              width: 76,
              padding: const EdgeInsets.symmetric(vertical: 6),
              decoration: BoxDecoration(
                color: selected?.peerId == member.peerId
                    ? const Color(0xFF123A3C)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                children: [
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      _Avatar(name: member.displayName, radius: 25),
                      const Positioned(
                        right: -1,
                        bottom: -1,
                        child: CircleAvatar(
                          radius: 6,
                          backgroundColor: Color(0xFF071018),
                          child: CircleAvatar(
                            radius: 4,
                            backgroundColor: Color(0xFF22C55E),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text(
                    member.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _IncomingCallOverlay extends StatelessWidget {
  const _IncomingCallOverlay({
    required this.call,
    required this.onAccept,
    required this.onReject,
  });

  final _IncomingCall call;
  final VoidCallback onAccept;
  final VoidCallback onReject;

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: ColoredBox(
        color: const Color(0xF207141B),
        child: SafeArea(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Text(
                'Incoming video call',
                style: TextStyle(color: Color(0xFF9AB1BA), fontSize: 16),
              ),
              const SizedBox(height: 28),
              _Avatar(name: call.callerName, radius: 56),
              const SizedBox(height: 20),
              Text(
                call.callerName,
                style: const TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 70),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _CallAction(
                    color: const Color(0xFFEF4444),
                    icon: Icons.call_end_rounded,
                    label: 'Decline',
                    onTap: onReject,
                  ),
                  _CallAction(
                    color: const Color(0xFF22C55E),
                    icon: Icons.videocam_rounded,
                    label: 'Accept',
                    onTap: onAccept,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OutgoingCallOverlay extends StatelessWidget {
  const _OutgoingCallOverlay({required this.call, required this.onCancel});

  final _OutgoingCall call;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: ColoredBox(
        color: const Color(0xF207141B),
        child: SafeArea(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Text(
                'Calling…',
                style: TextStyle(color: Color(0xFF9AB1BA), fontSize: 16),
              ),
              const SizedBox(height: 28),
              _Avatar(name: call.displayName, radius: 56),
              const SizedBox(height: 20),
              Text(
                call.displayName,
                style: const TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 70),
              _CallAction(
                color: const Color(0xFFEF4444),
                icon: Icons.call_end_rounded,
                label: 'Cancel',
                onTap: onCancel,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CallAction extends StatelessWidget {
  const _CallAction({
    required this.color,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final Color color;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        IconButton.filled(
          onPressed: onTap,
          style: IconButton.styleFrom(
            backgroundColor: color,
            minimumSize: const Size(66, 66),
          ),
          icon: Icon(icon, size: 30),
        ),
        const SizedBox(height: 8),
        Text(label),
      ],
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.name, required this.radius});

  final String name;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return CircleAvatar(
      radius: radius,
      backgroundColor: const Color(0xFF1C4B50),
      child: Text(
        name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase(),
        style: TextStyle(
          color: const Color(0xFF5EEAD4),
          fontSize: radius * 0.75,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({required this.message});

  final _ChatMessage message;

  @override
  Widget build(BuildContext context) {
    final time =
        '${message.sentAt.hour.toString().padLeft(2, '0')}:'
        '${message.sentAt.minute.toString().padLeft(2, '0')}';
    return Align(
      alignment: message.isMine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.fromLTRB(14, 9, 10, 7),
        constraints: const BoxConstraints(maxWidth: 300),
        decoration: BoxDecoration(
          color: message.isMine
              ? const Color(0xFF125C55)
              : const Color(0xFF172A33),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Flexible(child: Text(message.text)),
            const SizedBox(width: 8),
            Text(
              time,
              style: const TextStyle(color: Color(0xFF91A5AC), fontSize: 10),
            ),
          ],
        ),
      ),
    );
  }
}

class _OnlineMember {
  const _OnlineMember({required this.peerId, required this.displayName});

  final String peerId;
  final String displayName;
}

class _ChatMessage {
  const _ChatMessage({
    required this.text,
    required this.isMine,
    required this.sentAt,
  });

  final String text;
  final bool isMine;
  final DateTime sentAt;
}

class _IncomingCall {
  const _IncomingCall({
    required this.callId,
    required this.roomId,
    required this.callerName,
  });

  final String callId;
  final String roomId;
  final String callerName;
}

class _OutgoingCall {
  const _OutgoingCall({
    required this.callId,
    required this.roomId,
    required this.displayName,
  });

  final String callId;
  final String roomId;
  final String displayName;
}
