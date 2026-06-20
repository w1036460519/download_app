import 'package:flutter/material.dart';

/// Material Design 风格的下载管理器主页(参考示例)
/// 
/// 此页面展示如何使用纯 Material 组件实现下载管理功能
class MaterialDownloadManagerPage extends StatefulWidget {
  const MaterialDownloadManagerPage({super.key});

  @override
  State<MaterialDownloadManagerPage> createState() => _MaterialDownloadManagerPageState();
}

class _MaterialDownloadManagerPageState extends State<MaterialDownloadManagerPage> {
  int _selectedIndex = 0;

  final List<String> _filterLabels = ['全部', '下载中', '已暂停', '已完成'];
  final List<IconData> _filterIcons = [
    Icons.list,
    Icons.download,
    Icons.pause,
    Icons.check_circle,
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('下载管理器'),
        elevation: 0,
        backgroundColor: Theme.of(context).colorScheme.surface,
        foregroundColor: Theme.of(context).colorScheme.onSurface,
      ),
      body: Row(
        children: [
          // 左侧边栏
          NavigationRail(
            selectedIndex: _selectedIndex,
            onDestinationSelected: (index) {
              setState(() => _selectedIndex = index);
            },
            labelType: NavigationRailLabelType.all,
            destinations: List.generate(
              _filterLabels.length,
              (index) => NavigationRailDestination(
                icon: Icon(_filterIcons[index]),
                label: Text(_filterLabels[index]),
              ),
            ),
          ),
          const VerticalDivider(thickness: 1, width: 1),
          
          // 主内容区
          Expanded(
            child: _buildMainContent(),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _showAddTaskDialog,
        tooltip: '添加下载任务',
        child: const Icon(Icons.add),
      ),
    );
  }

  Widget _buildMainContent() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.cloud_download_outlined,
            size: 80,
            color: Colors.grey.shade400,
          ),
          const SizedBox(height: 16),
          Text(
            '暂无下载任务',
            style: TextStyle(
              fontSize: 16,
              color: Colors.grey.shade600,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '点击右下角 + 按钮添加任务',
            style: TextStyle(
              fontSize: 14,
              color: Colors.grey.shade500,
            ),
          ),
        ],
      ),
    );
  }

  void _showAddTaskDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('添加下载任务'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.link),
              title: const Text('磁力链接'),
              subtitle: const Text('magnet:?xt=urn:btih:...'),
              onTap: () {
                Navigator.pop(context);
                _showMagnetInputDialog();
              },
            ),
            ListTile(
              leading: const Icon(Icons.file_open),
              title: const Text('Torrent 文件'),
              subtitle: const Text('选择 .torrent 文件'),
              onTap: () {
                Navigator.pop(context);
                // TODO: 实现文件选择
              },
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
        ],
      ),
    );
  }

  void _showMagnetInputDialog() {
    final controller = TextEditingController();
    
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('输入磁力链接'),
        content: TextField(
          controller: controller,
          decoration: InputDecoration(
            hintText: 'magnet:?xt=urn:btih:...',
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          maxLines: 3,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          ElevatedButton(
            onPressed: () {
              if (controller.text.isNotEmpty) {
                // TODO: 处理磁力链接
                Navigator.pop(context);
              }
            },
            child: const Text('确定'),
          ),
        ],
      ),
    );
  }
}
