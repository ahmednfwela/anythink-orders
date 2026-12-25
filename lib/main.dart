import 'package:material_ui/material_ui.dart';

import 'src/anythink/client.dart';
import 'src/anythink/session.dart';
import 'src/ui/orders_page.dart';
import 'src/ui/sign_in_page.dart';

const _apiUrl = String.fromEnvironment(
  'ANYTHINK_API_URL',
  defaultValue: 'https://api.uk01-lon.anythink.cloud',
);
const _projectId = String.fromEnvironment(
  'ANYTHINK_PROJECT_ID',
  defaultValue: '85425686',
);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final client = AnythinkClient(
    apiUrl: Uri.parse(_apiUrl),
    projectId: _projectId,
    store: SecureSessionStore('anythink_session_$_projectId'),
  );
  await client.restore();
  runApp(OrdersApp(client: client));
}

class OrdersApp extends StatelessWidget {
  const OrdersApp({required this.client, super.key});

  final AnythinkClient client;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: client.session,
    builder: (context, session, _) => MaterialApp(
      // A new navigator, so no dialog stays open after the session ends.
      key: ValueKey(session == null),
      title: 'Orders',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: const Color(0xFFF97316)),
      darkTheme: ThemeData(
        colorSchemeSeed: const Color(0xFFF97316),
        brightness: Brightness.dark,
      ),
      home: session == null
          ? SignInPage(client: client)
          : OrdersPage(client: client),
    ),
  );
}
