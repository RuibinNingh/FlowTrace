import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/semantics.dart' show SemanticsHandle;
import 'package:flutter_localizations/flutter_localizations.dart';

import '../features/ai_access/ai_access_page.dart';
import '../features/drafts/drafts_page.dart';
import '../features/home/home_page.dart';
import '../features/settings/settings_page.dart';
import '../features/shared/account_guard.dart';
import '../features/data_tools/app_data_tools_page.dart';
import '../features/identity/account_page.dart';
import '../features/people/join_page.dart';
import '../features/diagnostics/client_diagnostics_page.dart';
import '../features/sync/sync_page.dart';
import '../features/updates/update_prompt.dart';
import '../platform/updates/client_updates.dart';
import '../platform/web/update_bridge.dart';
import '../ui/ui.dart';
import '../ui/gallery/ui_gallery_page.dart';
import '../data/people/invite_link.dart';
import '../data/preferences/preferences_scope.dart';
import '../features/protection/protection_gate.dart';
import 'app_controller.dart';
import 'app_theme.dart';

class FlowTraceApp extends StatefulWidget {
  const FlowTraceApp({required this.controller, this.updates, super.key});
  final AppController controller;
  final ClientUpdates? updates;

  @override
  State<FlowTraceApp> createState() => _FlowTraceAppState();
}

class _FlowTraceAppState extends State<FlowTraceApp>
    with WidgetsBindingObserver {
  SemanticsHandle? _webSemantics;
  void Function()? _removeUpdateBridge;
  final _navigation = _UpdateNavigation();
  UpdatePrompts? _prompts;
  DateTime? _synced;
  AppController get controller => widget.controller;

  void _afterSync() {
    final synced = controller.autoSync.lastSynced;
    if (synced == _synced) return;
    _synced = synced;
    checkShellAfterSync();
  }

  Future<bool> _prepare() {
    FocusManager.instance.primaryFocus?.unfocus();
    final revision = _navigation.revision;
    return controller.prepareForUpdate(
      _navigation.routes,
      navigationCurrent: () => mounted && _navigation.revision == revision,
    );
  }

  /// 地址里带着邀请打开的：先正常进应用，再把邀请放在最上面。
  void _openInvite() {
    final code = controller.invite.value, context = _navigation.navigator;
    if (code == null ||
        context == null ||
        controller.loading ||
        controller.startupError != null ||
        controller.identity == null) {
      return;
    }
    controller.invite.value = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) openInvite(context.context, controller, code: code);
    });
  }

  @override
  Future<bool> didPushRouteInformation(RouteInformation information) async {
    final uri = information.uri;
    final code = inviteInRoute(
      uri.path.startsWith('/join/') ? uri.path : '/${uri.fragment}',
    );
    if (code == null) return false;
    controller.invite.value = code;
    return true;
  }

  @override
  void initState() {
    super.initState();
    // Before the app's own observer, so an invitation is not taken for a page.
    WidgetsBinding.instance.addObserver(this);
    controller.addListener(_openInvite);
    controller.invite.addListener(_openInvite);
    controller.invite.value = inviteInRoute(
      WidgetsBinding.instance.platformDispatcher.defaultRouteName,
    );
    // Keep Web semantics enabled from the first frame so accessible controls
    // and DOM text editing use a consistent mode through identity changes and
    // route transitions. The app owns and releases this request explicitly.
    if (kIsWeb) {
      _webSemantics = WidgetsBinding.instance.ensureSemantics();
      _removeUpdateBridge = registerShellUpdateBarrier(
        prepare: _prepare,
        resume: () => controller.resumeAfterUpdate(),
      );
      controller.autoSync.addListener(_afterSync);
    } else if (widget.updates != null) {
      _prompts = UpdatePrompts(
        client: widget.updates!,
        app: controller,
        prepare: _prepare,
        context: (manual) {
          final routes = _navigation.routes;
          if (routes.isEmpty ||
              (manual
                  ? routes.last.settings.name != '/settings'
                  : routes.length != 1)) {
            return null;
          }
          return _navigation.navigator?.overlay?.context;
        },
      );
      _navigation.onChanged = _prompts!.schedule;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    controller.removeListener(_openInvite);
    controller.invite.removeListener(_openInvite);
    _prompts?.dispose();
    _removeUpdateBridge?.call();
    controller.autoSync.removeListener(_afterSync);
    controller.resumeAfterUpdate();
    _webSemantics?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppPreferencesScope(
    controller: controller.preferences,
    child: AnimatedBuilder(
      animation: controller,
      builder: (context, _) => MaterialApp(
        title: '流迹 FlowTrace',
        debugShowCheckedModeBanner: false,
        locale: const Locale('zh', 'CN'),
        supportedLocales: const [Locale('zh', 'CN'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        themeMode: controller.themeMode,
        navigatorObservers: [_navigation],
        builder: (context, child) => ListenableBuilder(
          listenable: controller.labs,
          // Pages with a blue top ask for white status bar icons themselves;
          // everywhere else they follow the theme.
          builder: (context, page) => AnnotatedRegion<SystemUiOverlayStyle>(
            value: Theme.of(context).brightness == Brightness.dark
                ? SystemUiOverlayStyle.light
                : SystemUiOverlayStyle.dark,
            child: FtGlassHost(
              enabled: controller.labs.glass,
              steady: controller.labs.steady,
              child: page!,
            ),
          ),
          child: AppProtectionGate(
            controller: controller.protection,
            child: Stack(
              children: [
                AbsorbPointer(
                  absorbing: controller.preparingUpdate,
                  child: ExcludeFocus(
                    excluding: controller.preparingUpdate,
                    child: child ?? const SizedBox.shrink(),
                  ),
                ),
                if (controller.preparingUpdate) ...[
                  ModalBarrier(dismissible: false, color: context.ft.scrim),
                  Center(
                    child: Material(
                      color: context.ft.surface,
                      borderRadius: BorderRadius.circular(FlowRadius.dialog),
                      child: Padding(
                        padding: const EdgeInsets.all(FlowSpace.x6),
                        child: Text('正在保存草稿并准备更新…', style: FlowText.body),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        // An invitation in the address never becomes a route of its own, so
        // the code does not stay in the address bar.
        onGenerateInitialRoutes: (name) => [
          MaterialPageRoute<void>(
            settings: const RouteSettings(name: Navigator.defaultRouteName),
            builder: _home,
          ),
          if (_routes[name] case final page?)
            MaterialPageRoute<void>(
              settings: RouteSettings(name: name),
              builder: page,
            ),
        ],
        routes: {Navigator.defaultRouteName: _home, ..._routes},
      ),
    ),
  );

  Widget _home(BuildContext context) => AnimatedBuilder(
    animation: controller,
    builder: (context, _) => controller.loading
        ? const Scaffold(body: Center(child: CircularProgressIndicator()))
        : controller.startupError != null
        ? Scaffold(
            appBar: AppBar(title: const Text('流迹')),
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(controller.startupError!, textAlign: TextAlign.center),
                    const SizedBox(height: 20),
                    FilledButton(
                      onPressed: controller.initialize,
                      child: const Text('重试'),
                    ),
                  ],
                ),
              ),
            ),
          )
        : controller.space!.verified
        ? HomePage(
            key: ValueKey(controller.space!.id),
            app: controller,
            space: controller.space!,
          )
        : DraftsPage(controller: controller),
  );

  Map<String, WidgetBuilder> get _routes => {
    '/diagnostics': (_) {
      final captured = controller.space;
      return AnimatedBuilder(
        animation: controller,
        builder: (context, _) {
          if (captured == null ||
              !captured.verified ||
              controller.space?.id != captured.id) {
            return Scaffold(
              appBar: AppBar(title: const Text('本机诊断')),
              body: const Center(child: Text('登录账号后查看对应的本机诊断记录。')),
            );
          }
          return ClientDiagnosticsPage(
            diagnostics: controller.diagnostics,
            space: captured,
            isCurrent: () => controller.space?.id == captured.id,
          );
        },
      );
    },
    '/ui-gallery': (_) => const UiGalleryPage(),
    '/settings': (_) => SettingsPage(
      controller: controller,
      updates: _prompts,
      preferences: controller.preferences,
      protection: controller.protection,
    ),
    if (controller.identity != null)
      '/data-tools': (_) => AppDataToolsPage(app: controller),
    if (controller.identity != null)
      '/ai-access': (context) {
        final book = ModalRoute.of(context)?.settings.arguments;
        return AccountGuard(
          app: controller,
          title: '连接 AI',
          builder: (_) => AiAccessPage(
            app: controller,
            bookId: book is String ? book : null,
          ),
        );
      },
    if (controller.identity != null)
      '/account': (_) => AccountPage(app: controller),
    if (controller.identity != null)
      '/sync': (_) => SyncPage(app: controller, engine: controller.syncEngine),
  };
}

final class _UpdateNavigation extends NavigatorObserver {
  final routes = <Route<dynamic>>[];
  VoidCallback? onChanged;
  int revision = 0;
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    ++revision;
    routes.add(route);
    onChanged?.call();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    ++revision;
    routes.remove(route);
    onChanged?.call();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    ++revision;
    routes.remove(route);
    onChanged?.call();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    ++revision;
    onChanged?.call();
    final index = oldRoute == null ? -1 : routes.indexOf(oldRoute);
    if (index >= 0) {
      if (newRoute == null) {
        routes.removeAt(index);
      } else {
        routes[index] = newRoute;
      }
    }
  }
}
