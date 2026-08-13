import 'dart:math';

/// 随机动物昵称工具
///
/// 提供「形容词 + 动物名」形式的随机昵称生成，以及昵称到动物 emoji 的映射，
/// 用于侧边栏头像与昵称展示。

/// 动物条目：emoji 与中文名一一对应
const List<({String emoji, String name})> _kAnimals = [
  (emoji: '🦊', name: '狐狸'),
  (emoji: '🐼', name: '熊猫'),
  (emoji: '🐨', name: '考拉'),
  (emoji: '🐯', name: '老虎'),
  (emoji: '🦁', name: '狮子'),
  (emoji: '🐰', name: '兔子'),
  (emoji: '🐱', name: '猫咪'),
  (emoji: '🐶', name: '小狗'),
  (emoji: '🐹', name: '仓鼠'),
  (emoji: '🦉', name: '猫头鹰'),
  (emoji: '🐧', name: '企鹅'),
  (emoji: '🐬', name: '海豚'),
  (emoji: '🦌', name: '小鹿'),
  (emoji: '🐳', name: '鲸鱼'),
  (emoji: '🦝', name: '浣熊'),
  (emoji: '🐿️', name: '松鼠'),
];

/// 昵称前缀形容词
const List<String> _kAdjectives = [
  '灵动的',
  '安静的',
  '快乐的',
  '勇敢的',
  '慵懒的',
  '机智的',
  '温柔的',
  '好奇的',
  '活泼的',
  '沉稳的',
  '优雅的',
  '呆萌的',
];

/// 默认头像 emoji（昵称未匹配到动物时使用）
const String kDefaultAvatarEmoji = '🐾';

/// 随机生成「形容词 + 动物名」昵称，如「灵动的狐狸」
String generateAnimalNickname() {
  final random = Random();
  final adjective = _kAdjectives[random.nextInt(_kAdjectives.length)];
  final animal = _kAnimals[random.nextInt(_kAnimals.length)];
  return '$adjective${animal.name}';
}

/// 根据昵称中包含的动物名返回对应 emoji，未匹配时返回 [kDefaultAvatarEmoji]
String avatarEmojiForNickname(String nickname) {
  for (final animal in _kAnimals) {
    if (nickname.contains(animal.name)) {
      return animal.emoji;
    }
  }
  return kDefaultAvatarEmoji;
}
