import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'core/constants/app_colors.dart';
import 'core/database/database_helper.dart';
import 'core/network/cuscosafe_api_client.dart';
import 'features/monitoring/presentation/screens/tour_operator_map_screen.dart';
import 'features/reservas/presentation/screens/reservas_screen.dart';
import 'features/tour_guide/presentation/screens/tourist_home_screen.dart';
import 'features/tracking/data/datasources/sync_dispatcher.dart';
import 'features/tracking/presentation/services/location_tracking_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Inicialización de SQLite local
  await DatabaseHelper.instance.database;

  runApp(const CuscoSafeApp());
}

class CuscoSafeApp extends StatefulWidget {
  final LocationTrackingService? trackingService;
  final SyncDispatcher? syncDispatcher;
  final CuscosafeApiClient? apiClient;
  final bool showMapTiles;

  const CuscoSafeApp({
    super.key,
    this.trackingService,
    this.syncDispatcher,
    this.apiClient,
    this.showMapTiles = true,
  });

  @override
  State<CuscoSafeApp> createState() => _CuscoSafeAppState();
}

class _CuscoSafeAppState extends State<CuscoSafeApp> {
  int _currentRoleIndex = 0;

  @override
  Widget build(BuildContext context) {
    final CuscosafeApiClient effectiveApiClient =
        widget.apiClient ?? widget.syncDispatcher?.apiClient ?? CuscosafeApiClient();

    final List<Widget> views = <Widget>[
      TouristHomeScreen(
        showMapTiles: widget.showMapTiles,
        apiClient: effectiveApiClient,
      ),
      TourOperatorMapScreen(
        showMapTiles: widget.showMapTiles,
        apiClient: effectiveApiClient,
      ),
      ReservasScreen(
        showMapTiles: widget.showMapTiles,
        apiClient: effectiveApiClient,
      ),
    ];

    return MultiProvider(
      providers: [
        if (widget.trackingService != null)
          ChangeNotifierProvider<LocationTrackingService>.value(
            value: widget.trackingService!,
          )
        else
          ChangeNotifierProvider<LocationTrackingService>(
            create: (_) => LocationTrackingService(),
          ),
        if (widget.syncDispatcher != null)
          ChangeNotifierProvider<SyncDispatcher>.value(
            value: widget.syncDispatcher!,
          )
        else
          ChangeNotifierProvider<SyncDispatcher>(
            create: (_) => SyncDispatcher(apiClient: effectiveApiClient),
          ),
      ],
      child: MaterialApp(
        title: 'CuscoSafe - EPG YUYARIY S.A.C.',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          primaryColor: AppColors.primaryTerracotta,
          scaffoldBackgroundColor: AppColors.surfaceLight,
          colorScheme: ColorScheme.fromSeed(
            seedColor: AppColors.primaryTerracotta,
            primary: AppColors.corporateSlate,
            secondary: AppColors.primaryIncaGold,
            surface: AppColors.surfaceLight,
          ),
          appBarTheme: const AppBarTheme(
            elevation: 0,
            scrolledUnderElevation: 0,
            backgroundColor: AppColors.corporateSlate,
            foregroundColor: Colors.white,
          ),
          cardTheme: CardTheme(
            elevation: 0,
            color: AppColors.cardWhite,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: const BorderSide(color: AppColors.borderLight, width: 1),
            ),
          ),
          bottomNavigationBarTheme: const BottomNavigationBarThemeData(
            elevation: 0,
            backgroundColor: AppColors.cardWhite,
            selectedItemColor: AppColors.primaryTerracotta,
            unselectedItemColor: AppColors.offlineGrey,
            type: BottomNavigationBarType.fixed,
          ),
        ),
        home: Scaffold(
          body: IndexedStack(
            index: _currentRoleIndex,
            children: views,
          ),
          bottomNavigationBar: Container(
            decoration: const BoxDecoration(
              color: AppColors.cardWhite,
              border: Border(
                top: BorderSide(color: AppColors.borderLight, width: 1),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  decoration: const BoxDecoration(
                    color: AppColors.surfaceLight,
                    border: Border(
                      bottom: BorderSide(color: AppColors.borderLight, width: 1),
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: _currentRoleIndex == 0
                              ? AppColors.statusSafe
                              : AppColors.corporateSlate,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        _currentRoleIndex == 0
                            ? 'Vista Cliente · Turista'
                            : 'Panel de Administración · ${_currentRoleIndex == 1 ? 'Técnico' : 'Reservas'}',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                BottomNavigationBar(
                  currentIndex: _currentRoleIndex,
                  onTap: (index) => setState(() => _currentRoleIndex = index),
                  items: const <BottomNavigationBarItem>[
                    BottomNavigationBarItem(
                      icon: Icon(Icons.person_pin_circle_outlined),
                      activeIcon: Icon(Icons.person_pin_circle),
                      label: 'Turista',
                    ),
                    BottomNavigationBarItem(
                      icon: Icon(Icons.admin_panel_settings_outlined),
                      activeIcon: Icon(Icons.admin_panel_settings),
                      label: 'Admin · Técnico',
                    ),
                    BottomNavigationBarItem(
                      icon: Icon(Icons.event_note_outlined),
                      activeIcon: Icon(Icons.event_note),
                      label: 'Admin · Reservas',
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
