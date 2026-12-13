import 'package:cupertino_ui/cupertino_ui.dart';

import '../settings_manager.dart';
import 'desktop/home_desktop_page.dart';
import 'home_compact_page.dart';

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) =>
      SettingsManager.instance.isDesktop ? const HomeDesktopPage() : const HomeCompactPage();
}
