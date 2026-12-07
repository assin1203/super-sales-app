import 'package:flutter/material.dart';

/// 皇冠图标（图片资源版）。
///
/// 矢量源在 `assets/icons/crown_*.svg`，光栅化成 512px 透明 PNG 后按各落点
/// 尺寸缩放使用；三个色调对应三种用法，见 [CrownTone]。
class CrownIcon extends StatelessWidget {
  const CrownIcon({super.key, this.size = 20, this.tone = CrownTone.gold});

  /// 正方形边长
  final double size;

  final CrownTone tone;

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      tone.assetName,
      width: size,
      height: size,
      filterQuality: FilterQuality.medium,
    );
  }
}

/// 皇冠色调：金色戴头像、深棕进贡献值胶囊、米白进金色状态徽章。
enum CrownTone {
  gold('assets/icons/crown_gold.png'),
  brown('assets/icons/crown_brown.png'),
  cream('assets/icons/crown_cream.png');

  const CrownTone(this.assetName);

  final String assetName;
}
