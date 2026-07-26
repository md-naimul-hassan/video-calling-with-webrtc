/// Central signaling server used by all CallLink clients.
///
/// Change this one value so every device uses the same server.
/// Current tunnel (while cloudflared is running):
///   wss://gale-rental-heights-mouth.trycloudflare.com
///
/// Local only: ws://127.0.0.1:8080
class AppConfig {
  static const String signalingServerUrl =
      'wss://gale-rental-heights-mouth.trycloudflare.com';
}
