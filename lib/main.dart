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
  String? _authenticatedRole;
  String? _authToken;

  Future<void> _openOperatorLoginDialog(
    BuildContext dialogContext,
    CuscosafeApiClient apiClient,
  ) async {
    final TextEditingController usernameController = TextEditingController();
    final TextEditingController passwordController = TextEditingController();
    String? errorMessage;
    bool isSubmitting = false;

    await showDialog<void>(
      context: dialogContext,
      builder: (BuildContext ctx) {
        return StatefulBuilder(
          builder: (BuildContext ctx, StateSetter setDialogState) {
            return AlertDialog(
              title: const Text('Acceso de Operador'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: usernameController,
                    decoration: const InputDecoration(
                      labelText: 'Usuario',
                      border: OutlineInputBorder(),
                    ),
                    enabled: !isSubmitting,
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: passwordController,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'Contraseña',
                      border: OutlineInputBorder(),
                    ),
                    enabled: !isSubmitting,
                  ),
                  if (errorMessage != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      errorMessage!,
                      style: const TextStyle(
                        color: AppColors.primaryTerracotta,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ],
              ),
              actions: [
                TextButton(
                  onPressed: isSubmitting ? null : () => Navigator.of(ctx).pop(),
                  child: const Text('Cancelar'),
                ),
                ElevatedButton(
                  onPressed: isSubmitting
                      ? null
                      : () async {
                          final String username = usernameController.text.trim();
                          final String password = passwordController.text;
                          if (username.isEmpty || password.isEmpty) {
                            setDialogState(() {
                              errorMessage = 'Ingresa usuario y contraseña.';
                            });
                            return;
                          }
                          setDialogState(() {
                            isSubmitting = true;
                            errorMessage = null;
                          });
                          try {
                            final Map<String, dynamic> response =
                                await apiClient.loginOperator(username, password);
                            final String? token = response['token']?.toString();
                            final String rawRole =
                                (response['role']?.toString() ?? '').toLowerCase();
                            final String? normalizedRole =
                                (rawRole == 'technician' || rawRole == 'tecnico')
                                    ? 'technician'
                                    : (rawRole == 'reservas' ? 'reservas' : null);
                            if (token == null ||
                                token.isEmpty ||
                                normalizedRole == null) {
                              setDialogState(() {
                                isSubmitting = false;
                                errorMessage = 'Respuesta de autenticación inválida.';
                              });
                              return;
                            }
                            apiClient.authToken = token;
                            if (!mounted) return;
                            setState(() {
                              _authToken = token;
                              _authenticatedRole = normalizedRole;
                            });
                            if (ctx.mounted) {
                              Navigator.of(ctx).pop();
                            }
                          } catch (e) {
                            setDialogState(() {
                              isSubmitting = false;
                              errorMessage = e.toString();
                            });
                          }
                        },
                  child: Text(isSubmitting ? 'Ingresando...' : 'Ingresar'),
                ),
              ],
            );
          },
        );
      },
    );

    usernameController.dispose();
    passwordController.dispose();
  }

  Future<void> _logoutOperator(CuscosafeApiClient apiClient) async {
    final String? token = _authToken;
    if (token != null && token.isNotEmpty) {
      try {
        await apiClient.logoutOperator(token);
      } catch (_) {
        // Ignorar error de red al cerrar sesión localmente.
      }
    }
    apiClient.authToken = null;
    if (!mounted) return;
    setState(() {
      _authToken = null;
      _authenticatedRole = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final CuscosafeApiClient effectiveApiClient =
        widget.apiClient ?? widget.syncDispatcher?.apiClient ?? CuscosafeApiClient();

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
        home: Builder(
          builder: (BuildContext homeContext) {
            if (_authenticatedRole == 'technician') {
              return TourOperatorMapScreen(
                showMapTiles: widget.showMapTiles,
                apiClient: effectiveApiClient,
                authToken: _authToken,
                onLogoutTap: () => _logoutOperator(effectiveApiClient),
              );
            }
            if (_authenticatedRole == 'reservas') {
              return ReservasScreen(
                showMapTiles: widget.showMapTiles,
                apiClient: effectiveApiClient,
                authToken: _authToken,
                onLogoutTap: () => _logoutOperator(effectiveApiClient),
              );
            }
            return TouristHomeScreen(
              showMapTiles: widget.showMapTiles,
              apiClient: effectiveApiClient,
              onOperatorLoginTap: () =>
                  _openOperatorLoginDialog(homeContext, effectiveApiClient),
            );
          },
        ),
      ),
    );
  }
}
