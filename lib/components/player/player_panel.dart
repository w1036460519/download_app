part of '../local_video_player.dart';

extension _PlayerPanel on _LocalVideoPlayerState {
  Widget _panelOverlay(BoxConstraints constraints, bool landscape) {
    final visible = _panel != null;
    const duration = Duration(milliseconds: 220);
    final radius = Radius.circular(20);
    return Stack(
      fit: StackFit.expand,
      children: [
        IgnorePointer(
          ignoring: !visible,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _hidePanel,
            child: AnimatedContainer(
              duration: duration,
              color: visible ? const Color(0x73000000) : CupertinoColors.transparent,
            ),
          ),
        ),
        Align(
          alignment: landscape ? Alignment.centerRight : Alignment.bottomCenter,
          child: IgnorePointer(
            ignoring: !visible,
            child: ExcludeSemantics(
              excluding: !visible,
              child: AnimatedSlide(
                offset: visible ? Offset.zero : (landscape ? const Offset(1, 0) : const Offset(0, 1)),
                duration: duration,
                curve: Curves.easeOutCubic,
                child: SizedBox(
                  width: landscape ? constraints.maxWidth * 0.45 : constraints.maxWidth,
                  height: landscape ? constraints.maxHeight : constraints.maxHeight * 0.48,
                  child: ClipRRect(
                    borderRadius: landscape
                        ? BorderRadius.horizontal(left: radius)
                        : BorderRadius.vertical(top: radius),
                    clipBehavior: Clip.antiAlias,
                    child: ColoredBox(
                      color: const Color(0xE6202124),
                      child: SafeArea(
                        left: !landscape,
                        top: landscape,
                        child: Listener(
                          behavior: HitTestBehavior.opaque,
                          onPointerDown: (_) => _panelTimer?.cancel(),
                          onPointerUp: (_) => _schedulePanel(),
                          onPointerCancel: (_) => _schedulePanel(),
                          child: Column(
                            children: [
                              Row(
                                children: [
                                  const SizedBox(width: 16),
                                  Expanded(
                                    child: Text(switch (_panelContent) {
                                      _Panel.playlist => '播放列表',
                                      _Panel.speed => '倍速',
                                      _Panel.settings => '更多',
                                    }, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                                  ),
                                  _iconButton(
                                    label: '关闭',
                                    onPressed: _hidePanel,
                                    icon: const Icon(CupertinoIcons.xmark),
                                  ),
                                ],
                              ),
                              Expanded(child: _buildPanelContent()),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPanelContent() => switch (_panelContent) {
    _Panel.playlist => ListView.builder(
      key: const PageStorageKey('player-playlist'),
      itemCount: widget.files.length,
      itemBuilder: (_, index) => CupertinoListTile(
        title: Text(
          widget.files[index].name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: _index == index ? AppColors(context).action : CupertinoColors.white),
        ),
        trailing: _index == index ? Icon(CupertinoIcons.play_fill, color: AppColors(context).action) : null,
        onTap: () {
          _hidePanel();
          if (_index != index || _error != null) unawaited(_load(index));
        },
      ),
    ),
    _Panel.speed => ListView(
      children: [
        for (final speed in [
          ..._LocalVideoPlayerState._speeds,
          if (!kIsWeb && Platform.isAndroid) ..._LocalVideoPlayerState._androidFasterSpeeds,
        ])
          Semantics(
            selected: speed == _speed,
            child: CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              foregroundColor: speed == _speed ? AppColors(context).action : CupertinoColors.white,
              onPressed: () => _setSpeed(speed),
              child: SizedBox(
                width: 140,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Text('${speed.toStringAsFixed(1)}x'),
                    if (speed == _speed)
                      const PositionedDirectional(end: 0, child: Icon(CupertinoIcons.checkmark, size: 18)),
                  ],
                ),
              ),
            ),
          ),
      ],
    ),
    _Panel.settings => ListView(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      children: [
        _levelSlider('音量', CupertinoIcons.speaker_2, false, _volume),
        _levelSlider('亮度', CupertinoIcons.sun_max, true, _brightness),
        CupertinoListTile(
          padding: EdgeInsets.zero,
          title: const Text('自动播放下一个'),
          subtitle: _autoPlaySaveFailed ? const Text('设置保存失败') : null,
          trailing: Semantics(
            label: '自动播放下一个',
            child: CupertinoSwitch(
              value: _autoPlayNext,
              activeTrackColor: AppColors(context).action,
              onChanged: _store == null || _savingAutoPlay ? null : _setAutoPlayNext,
            ),
          ),
        ),
      ],
    ),
  };

  Widget _levelSlider(String label, IconData icon, bool brightness, ValueNotifier<double> level) => Row(
    children: [
      Icon(icon, color: CupertinoColors.white),
      const SizedBox(width: 8),
      Text(label),
      Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: PlayerLevelSlider.listenable(
            label: label,
            level: _panel == _Panel.settings ? level : AlwaysStoppedAnimation(level.value),
            onChanged: (value) => _setLevel(brightness, value),
            onEnd: () {
              if (_levelTimer?.isActive ?? false) _writeLevel(brightness);
              _schedulePanel();
            },
          ),
        ),
      ),
    ],
  );
}
