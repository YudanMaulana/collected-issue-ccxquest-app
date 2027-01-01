import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'core/theme.dart';
import 'repositories/issue_repository.dart';
import 'screens/pin_screen.dart';
import 'screens/dashboard_screen.dart';
import 'screens/issue_list_screen.dart';
import 'screens/incomplete_issues_screen.dart';
import 'screens/ai_chat_screen.dart';

import 'repositories/http_issue_repository.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // ==========================================
  // SERVER DATABASE & STORAGE MANDIRI (SQLite + Express.js)
  // Alamat URL Wifi lokal laptop Anda (Port 5001)
  // ==========================================
  final IssueRepository repository = HttpIssueRepository(
    baseUrl: 'https://server.choclatosxquest.web.id/api',
  );

  runApp(MyApp(repository: repository));
}

class MyApp extends StatelessWidget {
  final IssueRepository repository;
  const MyApp({super.key, required this.repository});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Collected Issue App',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkTheme,
      home: MainAuthGateway(repository: repository),
    );
  }
}

class MainAuthGateway extends StatefulWidget {
  final IssueRepository repository;
  const MainAuthGateway({super.key, required this.repository});

  @override
  State<MainAuthGateway> createState() => _MainAuthGatewayState();
}

class _MainAuthGatewayState extends State<MainAuthGateway> {
  bool _unlocked = false;
  int _currentIndex = 0;
  bool? _apiConnected;
  Timer? _apiCheckTimer;

  late List<Widget> _screens;

  @override
  void initState() {
    super.initState();
    _screens = [
      DashboardScreen(repository: widget.repository),
      IssueListScreen(repository: widget.repository),
      IncompleteIssuesScreen(repository: widget.repository),
    ];
    _checkApiConnection();
    _apiCheckTimer = Timer.periodic(const Duration(seconds: 15), (timer) {
      _checkApiConnection();
    });
  }

  @override
  void dispose() {
    _apiCheckTimer?.cancel();
    super.dispose();
  }

  Future<void> _checkApiConnection() async {
    try {
      String? url;
      if (widget.repository is HttpIssueRepository) {
        url = (widget.repository as HttpIssueRepository).baseUrl;
      }
      if (url != null) {
        final uri = Uri.parse('$url/health');
        final response = await http.get(uri).timeout(const Duration(seconds: 4));
        if (response.statusCode == 200) {
          if (mounted && _apiConnected != true) {
            setState(() {
              _apiConnected = true;
            });
          }
          return;
        }
      }
    } catch (_) {}
    if (mounted && _apiConnected != false) {
      setState(() {
        _apiConnected = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_unlocked) {
      return PinScreen(
        onUnlocked: () {
          setState(() {
            _unlocked = true;
          });
        },
      );
    }

    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: Text(
          _currentIndex == 0
              ? 'DASHBOARD'
              : _currentIndex == 1
                  ? 'ISSUES RECORD'
                  : 'INCOMPLETE DATA',
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8.0),
            child: Center(
              child: Tooltip(
                message: _apiConnected == null
                    ? 'Checking API connection...'
                    : _apiConnected == true
                        ? 'API Connected'
                        : 'API Disconnected',
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: _apiConnected == null
                            ? Colors.grey
                            : _apiConnected == true
                                ? Colors.greenAccent.shade400
                                : Colors.redAccent,
                        shape: BoxShape.circle,
                        boxShadow: [
                          if (_apiConnected == true)
                            BoxShadow(
                              color: Colors.greenAccent.shade400.withValues(alpha: 0.5),
                              blurRadius: 6,
                              spreadRadius: 2,
                            ),
                          if (_apiConnected == false)
                            BoxShadow(
                              color: Colors.redAccent.withValues(alpha: 0.5),
                              blurRadius: 6,
                              spreadRadius: 2,
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      _apiConnected == null
                          ? 'Checking...'
                          : _apiConnected == true
                              ? 'ONLINE'
                              : 'OFFLINE',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: _apiConnected == null
                            ? Colors.grey
                            : _apiConnected == true
                                ? Colors.greenAccent.shade400
                                : Colors.redAccent,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            icon: const Icon(Icons.lock_open, color: AppTheme.accentYellow),
            onPressed: () {
              // Quick Lock
              setState(() {
                _unlocked = false;
                _currentIndex = 0;
              });
            },
          ),
        ],
      ),
      body: Stack(
        children: [
          IndexedStack(index: _currentIndex, children: _screens),
          Positioned(
            left: 16,
            bottom: 16,
            child: _FloatingAiIconButton(
              onPressed: () {
                final apiUrl = widget.repository is HttpIssueRepository
                    ? (widget.repository as HttpIssueRepository).baseUrl
                    : 'https://server.choclatosxquest.web.id/api';
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => AiChatScreen(
                      baseUrl: apiUrl,
                      openHistoryFirst: true,
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          border: Border(
            top: BorderSide(color: AppTheme.borderNavy, width: 1.5),
          ),
        ),
        child: BottomNavigationBar(
          backgroundColor: AppTheme.cardBg,
          selectedItemColor: AppTheme.accentYellow,
          unselectedItemColor: AppTheme.textSecondary,
          currentIndex: _currentIndex,
          type: BottomNavigationBarType.fixed,
          iconSize: 22,
          selectedLabelStyle: const TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 12,
          ),
          unselectedLabelStyle: const TextStyle(fontSize: 11),
          onTap: (index) {
            setState(() {
              _currentIndex = index;
            });
          },
          items: const [
            BottomNavigationBarItem(
              icon: Icon(Icons.dashboard_outlined),
              activeIcon: Icon(Icons.dashboard, color: AppTheme.accentYellow),
              label: 'Dashboard',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.list_alt_outlined),
              activeIcon: Icon(Icons.list_alt, color: AppTheme.accentYellow),
              label: 'Issues',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.assignment_late_outlined),
              activeIcon: Icon(Icons.assignment_late, color: AppTheme.accentYellow),
              label: 'Incomplete',
            ),
          ],
        ),
      ),
    );
  }
}

class _FloatingAiIconButton extends StatefulWidget {
  final VoidCallback onPressed;
  const _FloatingAiIconButton({required this.onPressed});

  @override
  State<_FloatingAiIconButton> createState() => _FloatingAiIconButtonState();
}

class _FloatingAiIconButtonState extends State<_FloatingAiIconButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2600),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (_, _) {
        final t = _controller.value * 2 * math.pi;
        final dx = math.sin(t) * 2.5;
        final dy = -((math.sin(t * 2) + 1) * 2.2);
        final pulse = _controller.value;
        final ringScale = 1.0 + (pulse * 0.36);
        final ringOpacity = (1.0 - pulse).clamp(0.0, 0.55);

        return Transform.translate(
          offset: Offset(dx, dy),
          child: SizedBox(
            width: 64,
            height: 64,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Transform.scale(
                  scale: ringScale,
                  child: Container(
                    width: 54,
                    height: 54,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: AppTheme.accentYellow.withValues(alpha: ringOpacity),
                        width: 2,
                      ),
                    ),
                  ),
                ),
                Material(
                  color: Colors.transparent,
                  elevation: 7,
                  shape: const CircleBorder(),
                  child: InkWell(
                    onTap: widget.onPressed,
                    customBorder: const CircleBorder(),
                    child: Container(
                      width: 54,
                      height: 54,
                      decoration: BoxDecoration(
                        color: AppTheme.cardBg,
                        shape: BoxShape.circle,
                        border: Border.all(color: AppTheme.accentYellow, width: 1.6),
                        boxShadow: [
                          BoxShadow(
                            color: AppTheme.accentYellow.withValues(alpha: 0.25),
                            blurRadius: 10,
                            spreadRadius: 1,
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.auto_awesome,
                        color: AppTheme.accentYellow,
                        size: 24,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
