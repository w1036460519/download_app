import 'dart:math';

enum Zodiac {
  rat('小鼠'),
  ox('小牛'),
  tiger('老虎'),
  rabbit('兔子'),
  dragon('小龙'),
  snake('小蛇'),
  horse('小马'),
  goat('小羊'),
  monkey('猴子'),
  rooster('小鸡'),
  dog('小狗'),
  pig('小猪');

  const Zodiac(this.label);
  final String label;

  static Zodiac forName(String name) {
    for (final animal in values) {
      if (name.endsWith(animal.label)) return animal;
    }
    // 自定义名称同样稳定地匹配头像，不依赖进程随机种子。
    return values[name.runes.fold<int>(0, (n, r) => (n * 31 + r) % values.length)];
  }
}

/// 昵称前缀形容词
const List<String> _kAdjectives = ['灵动的', '安静的', '快乐的', '勇敢的', '慵懒的', '机智的', '温柔的', '好奇的', '活泼的', '沉稳的', '优雅的', '呆萌的'];

bool isGeneratedNickname(String name) {
  final display = zodiacDisplayName(name);
  return _kAdjectives.any((prefix) => display == '$prefix${Zodiac.forName(display).label}');
}

String generateAnimalNickname({Zodiac? excluding}) {
  final random = Random();
  final adjective = _kAdjectives[random.nextInt(_kAdjectives.length)];
  final animals = Zodiac.values.where((animal) => animal != excluding).toList();
  return '$adjective${animals[random.nextInt(animals.length)].label}';
}

// 旧版本自动生成的非生肖昵称只在展示时映射，保留存储值。
String zodiacDisplayName(String name) {
  const legacy = ['狐狸', '熊猫', '考拉', '狮子', '猫咪', '仓鼠', '猫头鹰', '企鹅', '海豚', '小鹿', '鲸鱼', '浣熊', '松鼠'];
  for (final prefix in _kAdjectives) {
    if (name.startsWith(prefix) && legacy.contains(name.substring(prefix.length))) {
      return '$prefix${Zodiac.forName(name).label}';
    }
  }
  return name;
}
