import 'package:download_app/local_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('只读取整数配置，异常值交由引擎使用默认值', () async {
    SharedPreferences.setMockInitialValues({'seed_ratio_limit': 5.0});
    final store = await LocalStore.instance;
    expect(store.getSeedRatioLimit(), isNull);
    await store.setSeedRatioLimit(7);
    expect(store.getSeedRatioLimit(), 7);

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('seed_ratio_limit', 'invalid');
    expect(store.getSeedRatioLimit(), isNull);
    await prefs.setDouble('seed_ratio_limit', 3.5);
    expect(store.getSeedRatioLimit(), isNull);
  });
}
