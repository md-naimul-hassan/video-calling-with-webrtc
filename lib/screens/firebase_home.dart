import 'package:flutter/material.dart';

class FirebaseHomePage extends StatelessWidget {
  const FirebaseHomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Firebase Home'),
        backgroundColor: Colors.orange[800],
      ),
      body: Center(
        child: SingleChildScrollView(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              // Firebase logo
              Image.network(
                'https://firebase.google.com/downloads/brand-guidelines/PNG/logo-vertical.png',
                height: 120,
              ),
              const SizedBox(height: 24),
              const Text(
                'Welcome to Firebase',
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.bold,
                  color: Colors.orange,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Build and run successful apps with Firebase services.',
                style: TextStyle(fontSize: 16, color: Colors.black54),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 32),
              Wrap(
                spacing: 16,
                runSpacing: 16,
                alignment: WrapAlignment.center,
                children: [
                  _FirebaseNavButton(
                    icon: Icons.person,
                    label: 'Authentication',
                    color: Colors.blue,
                    onTap: () {},
                  ),
                  _FirebaseNavButton(
                    icon: Icons.storage,
                    label: 'Firestore',
                    color: Colors.deepPurple,
                    onTap: () {},
                  ),
                  _FirebaseNavButton(
                    icon: Icons.cloud_upload,
                    label: 'Storage',
                    color: Colors.teal,
                    onTap: () {},
                  ),
                  _FirebaseNavButton(
                    icon: Icons.functions,
                    label: 'Functions',
                    color: Colors.green,
                    onTap: () {},
                  ),
                  _FirebaseNavButton(
                    icon: Icons.web,
                    label: 'Hosting',
                    color: Colors.orange,
                    onTap: () {},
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

class _FirebaseNavButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _FirebaseNavButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          width: 140,
          height: 120,
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 40, color: color),
              const SizedBox(height: 12),
              Text(
                label,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
} 