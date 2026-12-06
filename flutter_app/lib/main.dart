import 'package:flutter/material.dart';

import 'models/prediction_response.dart';
import 'screens/history_screen.dart';
import 'screens/home_screen.dart';
import 'screens/welcome_screen.dart';
import 'services/api_service.dart';

void main() {
  runApp(const RiceLeafApp());
}

class RiceLeafApp extends StatelessWidget {
  final ApiService? apiService;
  final Duration stepAnimationDelay;
  final bool showWelcome;

  const RiceLeafApp({
    super.key,
    this.apiService,
    this.stepAnimationDelay = const Duration(milliseconds: 500),
    this.showWelcome = true,
  });

  @override
  Widget build(BuildContext context) {
    const seedColor = Color(0xFF1B6B44);
    final colorScheme = ColorScheme.fromSeed(
      seedColor: seedColor,
      brightness: Brightness.light,
    );

    return MaterialApp(
      title: 'RiceLeaf AI — Klasifikasi Penyakit Daun Padi',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: colorScheme,
        scaffoldBackgroundColor: const Color(0xFFF3F6F4),
        appBarTheme: const AppBarTheme(
          centerTitle: false,
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.white,
          elevation: 0,
          scrolledUnderElevation: 1,
        ),
        cardTheme: CardThemeData(
          color: Colors.white,
          elevation: 0,
          margin: EdgeInsets.zero,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: Colors.grey.shade200),
          ),
        ),
      ),
      home: showWelcome
          ? _WelcomeGate(
              apiService: apiService,
              stepAnimationDelay: stepAnimationDelay,
            )
          : MainShell(
              apiService: apiService,
              stepAnimationDelay: stepAnimationDelay,
            ),
    );
  }
}

class _WelcomeGate extends StatelessWidget {
  final ApiService? apiService;
  final Duration stepAnimationDelay;

  const _WelcomeGate({
    required this.apiService,
    required this.stepAnimationDelay,
  });

  void _openMainShell(BuildContext context) {
    Navigator.of(context).pushReplacement(
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 350),
        pageBuilder: (_, _, _) => MainShell(
          apiService: apiService,
          stepAnimationDelay: stepAnimationDelay,
        ),
        transitionsBuilder: (_, animation, _, child) {
          return FadeTransition(opacity: animation, child: child);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return WelcomeScreen(
      onGetStarted: () => _openMainShell(context),
    );
  }
}

class MainShell extends StatefulWidget {
  final ApiService? apiService;
  final Duration stepAnimationDelay;

  const MainShell({
    super.key,
    this.apiService,
    this.stepAnimationDelay = const Duration(milliseconds: 500),
  });

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  late final ApiService _apiService;
  late final bool _ownsApiService;

  int _selectedTab = 0;
  int _historyRefreshCounter = 0;
  HealthStatus? _healthStatus;
  bool _isCheckingHealth = false;

  @override
  void initState() {
    super.initState();
    _ownsApiService = widget.apiService == null;
    _apiService = widget.apiService ?? ApiService();
    _checkHealth();
  }

  @override
  void dispose() {
    if (_ownsApiService) {
      _apiService.dispose();
    }
    super.dispose();
  }

  Future<void> _checkHealth() async {
    if (!mounted) return;
    setState(() {
      _isCheckingHealth = true;
    });
    try {
      final health = await _apiService.checkHealth();
      if (!mounted) return;
      setState(() {
        _healthStatus = health;
        _isCheckingHealth = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _healthStatus = null;
        _isCheckingHealth = false;
      });
    }
  }

  Future<void> _openServerSettingsDialog() async {
    final controller = TextEditingController(text: _apiService.baseUrl);
    final updated = await showDialog<String>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: const Text('Konfigurasi Server API'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Masukkan alamat URL backend FastAPI:',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: controller,
                decoration: const InputDecoration(
                  labelText: 'Base URL',
                  hintText: 'http://10.0.2.2:8000',
                  border: OutlineInputBorder(),
                ),
                keyboardType: TextInputType.url,
              ),
              const SizedBox(height: 12),
              const Text(
                'Preset Cepat:',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  ActionChip(
                    label: const Text('Emulator (10.0.2.2)', style: TextStyle(fontSize: 12)),
                    onPressed: () => controller.text = 'http://10.0.2.2:8000',
                  ),
                  ActionChip(
                    label: const Text('Localhost (127.0.0.1)', style: TextStyle(fontSize: 12)),
                    onPressed: () => controller.text = 'http://127.0.0.1:8000',
                  ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
              child: const Text('Simpan & Uji'),
            ),
          ],
        );
      },
    );
    controller.dispose();

    if (updated != null && updated.isNotEmpty) {
      _apiService.updateBaseUrl(updated);
      await _checkHealth();
      setState(() {
        _historyRefreshCounter += 1;
      });
    }
  }

  void _onPredictionSaved() {
    setState(() {
      _historyRefreshCounter += 1;
    });
  }

  @override
  Widget build(BuildContext context) {
    final activeBadge = _healthStatus?.activeModel.displayBadge ??
        'Pipeline P1 • Ensemble Voting';

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            ClipOval(
              child: SizedBox(
                width: 34,
                height: 34,
                child: Image.asset(
                  'assets/images/app_logo.png',
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => Container(
                    color: const Color(0xFF1B6B44).withValues(alpha: 0.12),
                    child: const Icon(
                      Icons.eco_rounded,
                      color: Color(0xFF1B6B44),
                      size: 20,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'RiceLeaf AI',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17, height: 1.15),
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 1),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.auto_awesome_rounded,
                        size: 12,
                        color: Color(0xFF1B6B44),
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          activeBadge,
                          style: const TextStyle(
                            color: Color(0xFF1B6B44),
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            height: 1.1,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            onPressed: _openServerSettingsDialog,
            icon: const Icon(Icons.settings_ethernet_rounded),
            tooltip: 'Pengaturan URL Server API',
          ),
        ],
      ),
      body: IndexedStack(
        index: _selectedTab,
        children: [
          HomeScreen(
            apiService: _apiService,
            healthStatus: _healthStatus,
            isCheckingHealth: _isCheckingHealth,
            onRefreshHealth: _checkHealth,
            onOpenServerSettings: _openServerSettingsDialog,
            onPredictionSaved: _onPredictionSaved,
            onOpenHistoryTab: () {
              setState(() {
                _selectedTab = 1;
                _historyRefreshCounter += 1;
              });
            },
            stepAnimationDelay: widget.stepAnimationDelay,
          ),
          HistoryScreen(
            apiService: _apiService,
            refreshTrigger: _historyRefreshCounter,
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedTab,
        onDestinationSelected: (index) {
          setState(() {
            _selectedTab = index;
            if (index == 1) {
              _historyRefreshCounter += 1;
            }
          });
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.document_scanner_outlined),
            selectedIcon: Icon(Icons.document_scanner_rounded),
            label: 'Deteksi',
          ),
          NavigationDestination(
            icon: Icon(Icons.history_outlined),
            selectedIcon: Icon(Icons.history_rounded),
            label: 'Riwayat',
          ),
        ],
      ),
    );
  }
}
