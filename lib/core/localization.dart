import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

/// App 全局只支持简体中文
///
/// Material / Cupertino 的内置文案默认跟随平台语言：不显式配置时，
/// 输入框长按或选中文字弹出的系统菜单是英文（Copy / Paste / Select all），
/// 返回按钮提示也是 Back。App 自身文案全中文，这里统一钉成中文。
const Locale kAppLocale = Locale('zh', 'CN');

const List<Locale> kSupportedLocales = [kAppLocale];

const List<LocalizationsDelegate<dynamic>> kLocalizationsDelegates = [
  GlobalMaterialLocalizations.delegate,
  GlobalWidgetsLocalizations.delegate,
  GlobalCupertinoLocalizations.delegate,
];
