import 'package:dio/dio.dart';

/// 机器人客服（ai-customer-service，LangGraph + Chroma RAG）。
///
/// 默认走线上 `https://ai.citykafei.com`；本地联调可用
/// `--dart-define=ROBOT_BASE_URL=http://<ip>:3100` 覆盖，
/// 显式注入空串则回落占位说明对话框。
const String robotBaseUrl = String.fromEnvironment(
  'ROBOT_BASE_URL',
  defaultValue: 'https://ai.citykafei.com',
);

/// 单轮问答结果（`POST /api/chat` 的 data）
class RobotChatResult {
  const RobotChatResult({
    required this.answer,
    required this.handoff,
    this.sources = const [],
  });

  /// 回答正文；知识库外问题时是「请联系管理员」固定话术
  final String answer;

  /// true = 知识库外已拒答，前端可据此提示联系管理员
  final bool handoff;

  /// 命中来源标题（回答正文末尾已带「来源：《…》」，这里仅作结构化备份）
  final List<String> sources;
}

/// 客服服务不可达 / 返回异常：message 可直接展示给用户
class RobotChatException implements Exception {
  RobotChatException(this.message);

  final String message;

  @override
  String toString() => message;
}

class RobotChatApi {
  RobotChatApi({String? baseUrl, Dio? dio})
      : _dio = dio ??
            Dio(BaseOptions(
              baseUrl: baseUrl ?? robotBaseUrl,
              // 生成链路含检索 + 大模型，收超时放宽；连超时保持短，快速失败
              connectTimeout: const Duration(seconds: 5),
              receiveTimeout: const Duration(seconds: 90),
              responseType: ResponseType.json,
            ));

  final Dio _dio;

  String get baseUrl => _dio.options.baseUrl;

  /// 单轮问答；同一 [sessionId] 在服务端共享多轮上下文
  Future<RobotChatResult> chat({
    required String sessionId,
    required String message,
  }) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>(
        '/api/chat',
        data: {'sessionId': sessionId, 'message': message},
      );
      final body = res.data;
      final code = (body?['code'] as num?)?.toInt() ?? -1;
      if (code != 0) {
        throw RobotChatException('${body?['message'] ?? '客服服务返回异常'}');
      }
      final data = body?['data'] as Map<String, dynamic>?;
      final answer = '${data?['answer'] ?? ''}';
      if (answer.isEmpty) throw RobotChatException('客服服务没有返回内容');
      final sources = (data?['sources'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => '${e['title'] ?? ''}')
          .where((t) => t.isNotEmpty)
          .toList();
      return RobotChatResult(
        answer: answer,
        handoff: data?['handoff'] == true,
        sources: sources,
      );
    } on DioException catch (e) {
      // 服务错误外壳骑在非 2xx 上（code 即状态码），dio 会先抛：
      // 优先取响应体里的 message，让用户看到服务原话
      final data = e.response?.data;
      if (data is Map && '${data['message'] ?? ''}'.isNotEmpty) {
        throw RobotChatException('${data['message']}');
      }
      throw RobotChatException(e.response == null
          ? '连不上客服服务，请确认它已在电脑上启动'
          : '客服服务响应异常（HTTP ${e.response?.statusCode}）');
    }
  }
}
