/// 内置默认海报模版：后端图库为空或查询失败时兜底，保证推广页始终有海报可分享。
const String kDefaultPosterAsset = 'assets/poster/template_default.png';

/// 推广海报背景图（`GET /user/poster-bgs`，仅参与轮换、sort 升序）。
///
/// 二维码与扫码提示由客户端固定叠层，背景图只负责视觉；
/// [id] 为 `builtin` 时表示内置默认模版（[image] 是 asset 路径而非 URL）。
class PosterBg {
  const PosterBg({required this.id, required this.name, required this.image});

  final String id;
  final String name;
  final String image;

  bool get isBuiltin => id == 'builtin';

  static const PosterBg builtin = PosterBg(
    id: 'builtin',
    name: '默认模版',
    image: kDefaultPosterAsset,
  );

  factory PosterBg.fromJson(Map<String, dynamic> json) => PosterBg(
        id: '${json['id'] ?? ''}',
        name: '${json['name'] ?? ''}',
        image: '${json['image'] ?? ''}',
      );
}
