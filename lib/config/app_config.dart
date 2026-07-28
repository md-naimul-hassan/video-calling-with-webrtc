/// Central signaling server used by all CallLink clients.
///
/// Socket.IO expects http(s) URLs (ws/wss are auto-normalized in the client).
/// Simulator: http://127.0.0.1:3000
/// Real iPhone (same Wi‑Fi): http://YOUR_MAC_LAN_IP:3000
class AppConfig {
  static const String signalingServerUrl = 'http://127.0.0.1:3000';
}
