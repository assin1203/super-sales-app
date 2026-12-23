import '../api_client.dart';
import '../models/merchant.dart';
import '../models/page_result.dart';

/// 超级展位·商家接口（`/merchants`）
///
/// - 列表/详情公开可看
/// - 提交留言需要登录（由 ApiClient 自动带 access token）
class MerchantApi {
  MerchantApi({ApiClient? client}) : _api = client ?? api;

  final ApiClient _api;

  Future<PageResult<MerchantInfo>> list({
    int pageNum = 1,
    int pageSize = 20,
    String? keyword,
  }) async {
    final kw = keyword?.trim() ?? '';
    final json = await _api.get<Map<String, dynamic>>(
      '/merchants',
      query: {
        'pageNum': '$pageNum',
        'pageSize': '$pageSize',
        if (kw.isNotEmpty) 'keyword': kw,
      },
    );
    return PageResult<MerchantInfo>.fromJson(
      json,
      MerchantInfo.fromJson,
      listKey: 'list',
    );
  }

  Future<MerchantDetail> detail(String id) async {
    final json = await _api.get<Map<String, dynamic>>('/merchants/$id');
    return MerchantDetail.fromJson(json);
  }

  Future<MerchantMessage> addMessage(String id, String content) async {
    final json = await _api.post<Map<String, dynamic>>(
      '/merchants/$id/messages',
      body: {'content': content},
    );
    return MerchantMessage.fromJson(json);
  }
}

final MerchantApi merchantApi = MerchantApi();
