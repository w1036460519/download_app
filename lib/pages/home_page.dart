import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:download_app/pages/home_compact_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  @override
  Widget build(BuildContext context) {
    return HomeCompactPage();
  }
}
