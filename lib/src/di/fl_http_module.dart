/// Optional DI module helpers for common dependency-injection patterns.
///
/// Import this alongside `fl_smart_http.dart` if you want ready-made
/// integration snippets for Provider, Riverpod, GetIt, Bloc, and GetX.
///
/// All patterns below are copy-paste ready — pick ONE for your app.
///
/// ---
///
/// ## Provider
/// ```dart
/// // main.dart
/// final http = await FlSmartHttp.init(baseUrl: 'https://api.example.com');
/// runApp(Provider<IFlSmartHttp>.value(value: http, child: const MyApp()));
///
/// // widget
/// final http = context.read<IFlSmartHttp>();
/// ```
///
/// ## Riverpod
/// ```dart
/// final flHttpProvider = FutureProvider<IFlSmartHttp>((ref) async {
///   final http = await FlSmartHttp.init(baseUrl: 'https://api.example.com');
///   ref.onDispose(http.dispose);
///   return http;
/// });
/// ```
///
/// ## GetIt
/// ```dart
/// await GetIt.I.registerSingletonAsync<IFlSmartHttp>(
///   () => FlSmartHttp.init(baseUrl: 'https://api.example.com'),
/// );
/// await GetIt.I.allReady();
/// final http = GetIt.I<IFlSmartHttp>();
/// ```
///
/// ## Bloc
/// ```dart
/// BlocProvider(create: (_) => UserBloc(context.read<IFlSmartHttp>()))
/// ```
///
/// ## GetX
/// ```dart
/// Get.putAsync<IFlSmartHttp>(
///   () => FlSmartHttp.init(baseUrl: 'https://api.example.com'),
///   permanent: true,
/// );
/// ```
///
/// ## Multi-client (multiple base URLs)
/// ```dart
/// abstract class ApiClients {
///   static late final IFlSmartHttp main;
///   static late final IFlSmartHttp auth;
///
///   static Future<void> init() async {
///     main = await FlSmartHttp.init(
///       baseUrl: 'https://api.example.com',
///       config: FlHttpConfig(hiveBoxName: 'main_cache'),
///     );
///     auth = await FlSmartHttp.create(
///       baseUrl: 'https://auth.example.com',
///       config: FlHttpConfig(hiveBoxName: 'auth_cache'),
///     );
///   }
///
///   static Future<void> disposeAll() async {
///     await main.dispose();
///     await auth.dispose();
///   }
/// }
/// ```
library fl_http_module;

// This file is intentionally documentation-only.
// Import 'package:fl_smart_http/fl_smart_http.dart' for the actual API.
export '../../fl_smart_http.dart';
