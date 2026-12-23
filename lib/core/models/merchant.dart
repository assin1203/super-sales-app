/// 超级展位·商家信息（`GET /merchants` / `GET /merchants/:id`）
class MerchantInfo {
  const MerchantInfo({
    required this.id,
    required this.name,
    this.logo = '',
    this.category = '',
    this.description = '',
    this.address = '',
    this.contactName = '',
    this.contactPhone = '',
    this.sort = 0,
  });

  final String id;
  final String name;
  final String logo;
  final String category;
  final String description;
  final String address;
  final String contactName;
  final String contactPhone;
  final int sort;

  factory MerchantInfo.fromJson(Map<String, dynamic> json) => MerchantInfo(
        id: '${json['id'] ?? ''}',
        name: (json['name'] as String?)?.trim() ?? '',
        logo: (json['logo'] as String?) ?? '',
        category: (json['category'] as String?) ?? '',
        description: (json['description'] as String?) ?? '',
        address: (json['address'] as String?) ?? '',
        contactName: (json['contactName'] as String?) ?? '',
        contactPhone: (json['contactPhone'] as String?) ?? '',
        sort: (json['sort'] as num?)?.toInt() ?? 0,
      );

  String get displayName => name.isEmpty ? '未命名商家' : name;

  /// 联系电话脱敏展示：138****1111
  String get maskedContactPhone {
    final p = contactPhone.trim();
    if (p.contains('*')) return p;
    if (p.length >= 7) {
      return '${p.substring(0, 3)}****${p.substring(p.length - 4)}';
    }
    return p;
  }

  String get displayCategory => category.trim().isEmpty ? '精选商家' : category.trim();

  String get initial {
    final text = displayName.trim();
    return text.isEmpty ? '商' : text.substring(0, 1);
  }
}

/// 商家商品（详情页展示，来自 product 表）
class MerchantProduct {
  const MerchantProduct({
    required this.id,
    required this.name,
    this.cover = '',
    this.pricePoints = '0',
    this.detail = '',
  });

  final String id;
  final String name;
  final String cover;
  final String pricePoints;
  final String detail;

  factory MerchantProduct.fromJson(Map<String, dynamic> json) => MerchantProduct(
        id: '${json['id'] ?? ''}',
        name: (json['name'] as String?)?.trim() ?? '',
        cover: (json['cover'] as String?) ?? '',
        pricePoints: '${json['pricePoints'] ?? '0'}',
        detail: (json['detail'] as String?) ?? '',
      );

  String get displayName => name.isEmpty ? '未命名商品' : name;

  String get pointsLabel {
    final value = double.tryParse(pricePoints);
    if (value == null) return pricePoints;
    return value == value.roundToDouble()
        ? value.toStringAsFixed(0)
        : value.toStringAsFixed(2);
  }
}

/// 商家留言（`GET /merchants/:id` 的最新留言 / `POST /merchants/:id/messages`）
class MerchantMessage {
  const MerchantMessage({
    required this.id,
    this.userId = '',
    required this.userName,
    required this.content,
    this.createdAt,
  });

  final String id;

  /// 留言用户 id，用于判断是否为当前登录用户自己的留言
  final String userId;
  final String userName;
  final String content;
  final DateTime? createdAt;

  factory MerchantMessage.fromJson(Map<String, dynamic> json) => MerchantMessage(
        id: '${json['id'] ?? ''}',
        userId: '${json['userId'] ?? ''}',
        userName: (json['userName'] as String?)?.trim().isNotEmpty == true
            ? json['userName'] as String
            : '匿名用户',
        content: (json['content'] as String?) ?? '',
        createdAt: DateTime.tryParse('${json['createdAt'] ?? ''}'),
      );

  String get initial {
    final text = userName.trim();
    return text.isEmpty ? '匿' : text.substring(0, 1);
  }

  /// 他人留言内容脱敏：每个字符替换为 *
  String get maskedContent =>
      List.filled(content.length, '*').join();

  MerchantMessage copyWith({String? userId}) => MerchantMessage(
        id: id,
        userId: userId ?? this.userId,
        userName: userName,
        content: content,
        createdAt: createdAt,
      );
}

/// 商家详情（基础信息 + 商品 + 最新留言）
class MerchantDetail {
  const MerchantDetail({
    required this.merchant,
    this.products = const [],
    this.messages = const [],
  });

  final MerchantInfo merchant;
  final List<MerchantProduct> products;
  final List<MerchantMessage> messages;

  factory MerchantDetail.fromJson(Map<String, dynamic> json) {
    final productsRaw = json['products'];
    final messagesRaw = json['messages'];
    return MerchantDetail(
      merchant: MerchantInfo.fromJson(json),
      products: productsRaw is List
          ? productsRaw
              .whereType<Map>()
              .map((e) => MerchantProduct.fromJson(e.cast<String, dynamic>()))
              .toList()
          : const [],
      messages: messagesRaw is List
          ? messagesRaw
              .whereType<Map>()
              .map((e) => MerchantMessage.fromJson(e.cast<String, dynamic>()))
              .toList()
          : const [],
    );
  }

  MerchantDetail copyWith({List<MerchantMessage>? messages}) => MerchantDetail(
        merchant: merchant,
        products: products,
        messages: messages ?? this.messages,
      );
}
