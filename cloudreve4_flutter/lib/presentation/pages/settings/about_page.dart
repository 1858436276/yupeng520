import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:lucide_icons/lucide_icons.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../widgets/toast_helper.dart';

// ============================================================
// 静态配置（TODO 上线前替换为真实地址 / 编号）
// ============================================================
class _Links {
  static const String repo = 'https://github.com/yupeng520/cloudreve4_flutter';
  static const String official = 'https://ntnt1.yupeng521.top/733';
  static const String email = 'qyudeng@aliyun.com';
}

class _Compliance {
  /// 工信部 App 备案号
  static const String appRecord = '渝ICP备20260808-185号-1A';

  /// 网站 ICP 备案号
  static const String icp = '渝ICP备202608802号';

  /// 软件著作权登记号
  static const String copyrightNo = '2026SR0781592';

  /// 用户协议最后更新日期
  static const String termsUpdated = '2026-12-05';

  /// 隐私政策最后更新日期
  static const String privacyUpdated = '2026-12-05';
}

class _SdkItem {
  final String name;
  final String purpose;
  final String url;

  const _SdkItem(this.name, this.purpose, this.url);
}

const List<_SdkItem> _sdkList = <_SdkItem>[
  _SdkItem(
    'Flutter / Dart Runtime',
    '跨平台运行环境与基础 UI 框架，不采集个人信息',
    'https://flutter.dev',
  ),
  _SdkItem(
    'package_info_plus',
    '读取应用版本号与构建号，用于"关于"页面展示当前版本',
    'https://pub.dev/packages/package_info_plus',
  ),
  _SdkItem(
    'shared_preferences',
    '本地保存轻量配置，不上传',
    'https://pub.dev/packages/shared_preferences',
  ),
  _SdkItem(
    'http',
    '访问您的云盘服务端接口，以及加载赞助信息',
    'https://pub.dev/packages/http',
  ),
  _SdkItem(
    'dio',
    '网络请求与文件上传下载，支持取消',
    'https://pub.dev/packages/dio',
  ),
  _SdkItem(
    'url_launcher',
    '打开外部浏览器、应用商店与协议页面',
    'https://pub.dev/packages/url_launcher',
  ),
  _SdkItem(
    'lucide_icons',
    '界面图标资源，无网络请求',
    'https://pub.dev/packages/lucide_icons',
  ),
  // TODO 若接入友盟 / Bugly / 微信 / 支付宝 / 推送等第三方 SDK，
  // 必须在此补充名称、采集信息类型、用途与隐私政策链接，
  // 否则应用商店审核与合规抽检会判定为信息不完整。
];

// ============================================================
// 赞助配置（TODO 上线前替换为真实地址）
// ============================================================
class _SponsorConfig {
  /// 支付宝收款二维码图片地址
  static const String alipayQrUrl =
      'http://ntnt1.yupeng521.top/733/1.png';

  /// 微信收款二维码图片地址
  static const String wechatQrUrl =
      'http://ntnt1.yupeng521.top/733/2.png';

  /// 已赞助名单 JSON 地址
  /// 返回格式：
  /// {"code":0,"data":{"sponsors":["张三20元","李四","热心网友"]}}
  /// 同时兼容：
  /// {"sponsors":["张三20元","李四","热心网友"]}
  static const String sponsorsUrl =
      'http://ntnt1.yupeng521.top/733/1.json';

  /// 站点源，用于构造 Referer
  static const String siteOrigin = 'https://ntnt1.yupeng521.top';
}

// ============================================================
// 赞助者模型
// ============================================================
class _Sponsor {
  final String name;

  /// 金额，0 表示未提供金额
  final double amount;

  const _Sponsor({required this.name, this.amount = 0});
}

// ============================================================
// 模拟浏览器请求头（降低被 WAF / CDN 拦截的概率）
// ============================================================
class _BrowserHeaders {
  static const String _ua =
      'Mozilla/5.0 (Linux; Android 14; Pixel 8) '
      'AppleWebKit/537.36 (KHTML, like Gecko) '
      'Chrome/131.0.0.0 Mobile Safari/537.36';

  /// 获取 JSON 数据时使用
  static Map<String, String> get json => <String, String>{
        'User-Agent': _ua,
        'Accept': 'application/json, text/plain, */*',
        'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.8',
        'Referer': '${_SponsorConfig.siteOrigin}/',
        'X-Requested-With': 'XMLHttpRequest',
        'sec-ch-ua':
            '"Chromium";v="131", "Not_A Brand";v="24", "Google Chrome";v="131"',
        'sec-ch-ua-mobile': '?1',
        'sec-ch-ua-platform': '"Android"',
        'Sec-Fetch-Dest': 'empty',
        'Sec-Fetch-Mode': 'cors',
        'Sec-Fetch-Site': 'same-origin',
      };

  /// 加载二维码图片时使用
  static Map<String, String> get image => <String, String>{
        'User-Agent': _ua,
        'Accept':
            'image/avif,image/webp,image/apng,image/svg+xml,image/*,*/*;q=0.8',
        'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.8',
        'Referer': '${_SponsorConfig.siteOrigin}/',
        'sec-ch-ua':
            '"Chromium";v="131", "Not_A Brand";v="24", "Google Chrome";v="131"',
        'sec-ch-ua-mobile': '?1',
        'sec-ch-ua-platform': '"Android"',
        'Sec-Fetch-Dest': 'image',
        'Sec-Fetch-Mode': 'no-cors',
        'Sec-Fetch-Site': 'same-origin',
      };
}

// ============================================================
// 用户协议
// ============================================================
const String _termsText = '''
一、协议的接受与生效
1. 本协议是您与小白云盘（以下简称"本应用"）之间就下载、安装、使用本应用所订立的协议。
2. 您点击同意、下载安装或以任何方式使用本应用，即视为您已阅读、理解并同意接受本协议全部条款。
3. 若您不同意本协议任何内容，请立即停止使用并卸载本应用。
4. 若您为无民事行为能力人或限制民事行为能力人，应在法定监护人陪同下阅读本协议，并在监护人同意后使用本应用。

二、定义与解释
1. "本应用"指小白云盘客户端软件及其后续更新的版本。
2. "服务端"指小白云盘服务器。
3. "用户内容"指您通过本应用上传、下载、存储、分享、传输的任何文件、文本、图片、音视频及其他数据。
4. "开发者"指本应用的著作权人及运营维护方。

三、协议的范围与关系
1. 本协议仅约束您与本应用之间的权利义务关系。
2. 本应用为客户端工具软件，不提供服务器托管、数据存储或网络接入服务。您与服务端提供方之间的法律关系，由您与该提供方另行约定。
3. 本协议与您所在应用商店的规则不一致时，就该商店相关事项以商店规则为准。

四、账号与身份
1. 本应用不设独立账号体系，登录账号、密码及身份凭证均由您的服务端提供与管理。
2. 您应妥善保管账号、密码及访问令牌，不得向他人出借、转让或共享。
3. 因账号泄露、密码遗忘、凭证被窃取或未及时备份导致的损失，由您自行承担。
4. 您应确保用于登录的账号信息真实、合法，不得冒用他人身份或使用来源不明的账号。
5. 您发现账号存在异常登录或安全风险的，应立即通过服务端管理功能处理，并可联系我们协助排查。

五、授权范围
1. 开发者授予您一项个人的、非独占的、不可转让的、可撤销的许可，用于在您合法持有的设备上安装并使用本应用。
2. 该许可仅限于您自身使用，不得再许可、分发、出售或用于任何商业目的。
3. 许可自您安装本应用时生效，至您卸载本应用或本协议终止时结束。

六、使用规范
1. 您承诺不利用本应用从事任何违反法律法规的活动。
2. 您不得对本应用进行反向工程、反向编译、反向汇编，或试图获取其源代码。
3. 您不得修改、删除本应用内的任何权利声明、标识或代码。
4. 您不得利用本应用从事危害网络安全的行为，包括但不限于恶意攻击服务端、批量爬取数据、扫描漏洞、传播恶意程序。
5. 您不得通过自动化脚本、爬虫等手段对本应用或服务端造成异常负载。
6. 您不得将本应用用于商业转售、出租、出借或其他未经授权的第三方服务。

七、内容规范
1. 您不得通过本应用上传、存储、传播含有下列内容的信息：
（1）违反宪法确定的基本原则的；
（2）危害国家安全、泄露国家秘密、颠覆国家政权、破坏国家统一的；
（3）损害国家荣誉和利益的；
（4）煽动民族仇恨、民族歧视，破坏民族团结的；
（5）破坏国家宗教政策，宣扬邪教和封建迷信的；
（6）散布谣言，扰乱社会秩序，破坏社会稳定的；
（7）散布淫秽、色情、赌博、暴力、凶杀、恐怖或者教唆犯罪的；
（8）侮辱、诽谤他人，侵害他人合法权益的；
（9）含有法律、行政法规禁止的其他内容的。
2. 您不得上传、传播侵犯他人知识产权、商业秘密、肖像权、隐私权等合法权益的内容。
3. 您不得上传含有计算机病毒、木马、恶意代码或其他可能危害系统安全的文件。
4. 因您上传的内容引发的一切争议与法律责任，由您自行承担。

八、知识产权
1. 本应用的所有知识产权（包括但不限于文字、图形、图标、界面设计、代码、商标等）归开发者所有，受著作权法及其他知识产权法律法规保护。
2. 未经开发者书面许可，任何人不得擅自复制、修改、传播、演绎或用于商业用途。
3. 您对您上传的用户内容享有合法权利，本应用不主张任何所有权。
4. 为向您提供文件预览、缩略图生成等功能，本应用可能在您的设备本地临时处理用户内容，该处理不构成对内容的使用或传播。

九、用户内容与备份责任
1. 您通过本应用上传、下载、分享的内容，其合法性、真实性、准确性由您自行负责。
2. 本应用为客户端工具，不提供数据托管服务，亦不承担数据备份义务。
3. 您应自行对重要数据建立备份机制。因服务端故障、误删除、设备损坏、系统重装等造成的数据丢失，本应用不承担赔偿责任。
4. 建议您在执行批量删除、覆盖、迁移等高风险操作前，先行确认或备份。

十、服务的变更、中断与终止
1. 本应用有权根据业务需要调整、暂停或终止部分或全部功能，并将尽可能提前在应用内或以其他方式告知。
2. 因系统维护、升级、安全加固等原因导致的服务中断，本应用将尽可能减少对您的影响。
3. 若您违反本协议约定，本应用有权视情节采取限制功能、暂停服务等措施。
4. 您可随时停止使用本应用，并通过卸载方式终止本协议。

十一、版本更新
1. 本应用可能不定期发布新版本，以修复缺陷、提升安全性或增加功能。
2. 您可通过应用商店获取最新版本。建议您及时更新以获得更好的使用体验与安全保障。
3. 部分版本可能涉及不兼容的接口调整，更新前请留意更新说明。

十二、第三方链接与服务
1. 本应用可能包含指向第三方网站或服务的链接（如开源仓库、官方网站、组件文档）。
2. 该等第三方服务由其运营方独立提供并承担责任，本应用不对其内容、可用性及行为负责。
3. 建议您在使用第三方服务前，阅读其相关协议与隐私政策。

十三、免责声明
1. 本应用按"现状"提供，不对服务的绝对连续性、无差错性、及时性作出保证。
2. 因不可抗力、网络故障、设备故障、服务端配置不当、第三方服务异常等导致的数据丢失或服务中断，本应用不承担赔偿责任。
3. 本应用不对您存储或传输的数据的合法性、真实性进行审核，相关责任由您自行承担。
4. 您理解并同意，使用本应用的风险由您自行承担，包括但不限于因操作不当导致的数据损坏。

十四、责任限制
1. 在适用法律允许的最大范围内，本应用不对任何间接的、偶然的、特殊的、惩罚性的或后果性的损害承担责任。
2. 在法律允许的范围内，本应用就本协议承担的赔偿责任总额，不超过您因使用本应用而实际支付的费用。
3. 本条不排除或限制依法不能排除或限制的责任。

十五、未成年人使用
1. 若您是未满18周岁的未成年人，应在法定监护人的陪同下阅读本协议，并在监护人同意后使用本应用。
2. 监护人应对未成年人的使用行为进行指导与监督，并对其使用本应用的行为承担责任。

十六、协议的变更
1. 本协议内容可能随版本更新而调整，调整后的协议将在应用内公布。
2. 若您在协议变更后继续使用本应用，即视为接受变更后的协议。
3. 若您不同意变更内容，应停止使用并卸载本应用。

十七、法律适用与争议解决
1. 本协议的订立、执行、解释及争议解决均适用中华人民共和国法律。
2. 如双方就本协议内容发生争议，应友好协商解决；协商不成的，可向开发者所在地有管辖权的人民法院提起诉讼。
3. 争议解决期间，本协议其他条款仍应继续履行。

十八、其他条款
1. 本协议部分条款被认定无效或不可执行的，不影响其他条款的效力。
2. 本协议标题仅为方便阅读而设，不影响条款本身的含义与解释。
3. 开发者未行使或延迟行使本协议项下任何权利，不构成对该权利的放弃。
''';

// ============================================================
// 隐私政策
// ============================================================
const String _privacyText = '''
一、引言
1. 本政策说明小白云盘（以下简称"本应用"）在您使用过程中如何处理相关信息，以及您享有的相关权利。
2. 我们深知个人信息对您的重要性，将按照合法、正当、必要和诚信的原则处理相关信息。
3. 请您在使用本应用前仔细阅读本政策，特别是以加粗或其他方式提示的条款。

二、适用范围
1. 本政策适用于本应用客户端软件。
2. 本政策不适用于由您自行部署或授权的服务端，也不适用于通过本应用访问的第三方网站或服务。
3. 您与服务端提供方之间的信息处理关系，适用该提供方另行公示的隐私政策。

三、我们收集的信息
1. 版本信息：应用包名、当前版本号、构建号，仅在"关于"页面本地读取并展示，不会上传至任何服务器。
2. 设备与系统信息：仅在本地用于界面适配（如屏幕尺寸、深色模式判断），不做持久化上传。
3. 日志信息：为保障软件正常运行，我们可能会在本地记录崩溃日志或操作日志，这些信息仅保存在您的设备本地。
4. 您主动填写的服务端地址、账号等信息，仅用于建立与您自有服务端的连接，不会回传至开发者服务器。
5. 本应用不收集您的姓名、手机号、通讯录、位置、相册内容、麦克风与环境音、身份证件、生物识别信息等敏感个人信息。

四、信息的收集方式与场景
1. 您首次打开"关于"页面时，本应用读取版本信息用于展示。
2. 您首次进行网络操作时，本应用使用网络权限与您填写的服务端地址建立连接。
3. 您触发下载或打开文件时，本应用使用存储读写权限保存或读取相应文件。
4. 除上述场景外，本应用不会在后台静默收集信息。

五、信息的使用目的与依据
1. 上述信息仅用于在应用内展示当前版本、完成界面适配、建立服务端连接或排查本地故障。
2. 我们不将上述信息用于广告推送、用户画像、信用评估或自动化决策。
3. 我们不会出售、出租或以其他方式向第三方提供上述信息。

六、本地存储与同类技术
1. 本应用使用设备本地存储保存必要的轻量配置（如登录态、服务端地址、界面偏好）。
2. 本应用在浏览文件时可能生成本地缓存（如缩略图、临时文件），您可在应用内清理，或在系统设置中清除应用数据。
3. 本应用不使用跨应用追踪技术，不读取其他应用的存储数据。
4. 卸载应用后，上述本地数据将被一并删除。

七、权限清单与申请时机
1. 网络访问：用于访问您的云盘服务端，在您首次进行网络操作时生效。
2. 存储读写：用于保存与打开您主动下载的文件，仅在您触发下载或打开操作时使用。
3. 剪贴板写入：仅用于您主动点击"复制"按钮时写入备案号、邮箱等内容。
4. 本应用不会申请与功能无关的权限，您可在系统设置中随时关闭已授予的权限；关闭后相关功能可能无法使用，但不影响其他功能。

八、第三方组件与 SDK
1. 本应用集成的开源组件与第三方 SDK 清单，已在"第三方 SDK 与开源组件"页面中逐项列明，包括名称、用途与官方链接。
2. 上述组件可能会根据其官方隐私政策处理必要的设备信息，建议您查阅对应链接了解详情。
3. 若后续新增涉及个人信息处理的第三方 SDK，我们将在该页面同步更新并说明其收集的信息类型。

九、委托处理、共享、转让与公开披露
1. 我们不会委托第三方处理您的个人信息。
2. 我们不会向任何第三方共享、转让您的个人信息，法律法规另有规定或经您明确同意的除外。
3. 我们不会公开披露您的个人信息。
4. 如涉及合并、收购、资产转让等情形导致信息转移，我们将要求承接方继续受本政策约束，否则将重新征得您的同意。

十、信息存储地点与期限
1. 本应用处理的信息均存储在您的设备本地，不进行跨境传输。
2. 我们仅在实现本政策所述目的所必需的期限内保留相关信息，超出期限后将在本地删除或匿名化处理。
3. 您可通过清除应用数据或卸载应用，随时删除本地保存的信息。

十一、信息安全
1. 传输过程优先采用 HTTPS 加密，降低数据在传输环节被窃取的风险。
2. 请妥善保管您的账号与密码，避免在公共设备上保存登录状态。
3. 尽管我们采取合理措施保护信息，但互联网环境并非绝对安全，请您理解并自行承担相应风险。
4. 如发生信息安全事件，我们将按法律法规要求及时告知您并采取补救措施。

十二、您的权利
1. 查阅与复制：您可在应用内查看版本信息、备案信息等内容。
2. 更正与补充：如发现信息有误，您可通过服务端管理功能或联系我们更正。
3. 删除：您可通过清除应用数据、删除本地缓存或卸载应用删除相关信息。
4. 撤回同意：您可在系统设置中撤回已授予的权限。
5. 注销与退出：本应用不设独立账号，退出登录请在服务端或应用内执行。
6. 响应时限：我们将在收到您的请求后十五个工作日内予以回复。

十三、未成年人保护
1. 若您是未满18周岁的未成年人，请在法定监护人的陪同下阅读本政策，并在监护人同意后使用本应用。
2. 我们不会主动收集未成年人的个人信息。
3. 若监护人发现未成年人在未经同意的情况下使用了本应用，可联系我们协助处理。

十四、政策更新
1. 本政策可能随版本更新而调整，调整后的政策将在应用内公布。
2. 涉及处理目的、信息类型、共享对象等重大变更的，我们将以显著方式提示。
3. 若您在政策更新后继续使用本应用，即视为接受更新后的内容。

十五、联系我们与投诉渠道
1. 如对本隐私政策有任何疑问、意见或投诉，可通过 ${_Links.email} 与我们联系。
2. 为保障安全，我们可能需要您提供必要的信息以核实身份。
3. 若您对我们的回复不满意，可向有关监管部门投诉或依法提起诉讼。

十六、其他
1. 本政策中的"我们"指本应用的开发者。
2. 本政策未尽事宜，适用《中华人民共和国个人信息保护法》《中华人民共和国网络安全法》《中华人民共和国数据安全法》等法律法规的规定。
''';

// ============================================================
// 页面
// ============================================================

/// 关于页面（独立界面）
class AboutPage extends StatefulWidget {
  const AboutPage({super.key});

  @override
  State<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<AboutPage> {
  String _appVersion = '';
  int _currentBuild = 0;
  bool _metaLoaded = false;

  // 赞助名单状态
  List<_Sponsor> _sponsors = const <_Sponsor>[];
  bool _sponsorsLoading = true;
  bool _sponsorsError = false;

  @override
  void initState() {
    super.initState();
    _initMeta();
    _loadSponsors();
  }

  // ---------------- 版本信息 ----------------
  Future<void> _initMeta() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (!mounted) return;
      setState(() {
        _appVersion = info.version;
        _currentBuild = int.tryParse(info.buildNumber) ?? 0;
        _metaLoaded = true;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _appVersion = '未知';
        _metaLoaded = true;
      });
    }
  }

  String get _versionLabel {
    if (!_metaLoaded) return '加载中…';
    if (_currentBuild > 0) return 'V$_appVersion ($_currentBuild)';
    return 'V$_appVersion';
  }

  // ---------------- 赞助名单 ----------------
  Future<void> _loadSponsors() async {
    setState(() {
      _sponsorsLoading = true;
      _sponsorsError = false;
    });
    try {
      final resp = await http
          .get(
            Uri.parse(_SponsorConfig.sponsorsUrl),
            headers: _BrowserHeaders.json,
          )
          .timeout(const Duration(seconds: 10));
      if (resp.statusCode != 200) {
        throw Exception('HTTP ${resp.statusCode}');
      }

      final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
      final list = <_Sponsor>[];

      // 兼容多种返回格式：
      // 1. {"code":0,"data":{"sponsors":[...]}}
      // 2. {"sponsors":[...]}
      dynamic root = decoded;
      if (root is Map && root['data'] is Map) {
        root = root['data'];
      }

      if (root is Map && root['sponsors'] is List) {
        for (final e in root['sponsors'] as List) {
          final sponsor = _parseSponsorItem(e);
          if (sponsor != null) list.add(sponsor);
        }
      }

      if (!mounted) return;
      setState(() {
        _sponsors = list;
        _sponsorsLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _sponsorsError = true;
        _sponsorsLoading = false;
      });
    }
  }

  /// 解析单个赞助者
  _Sponsor? _parseSponsorItem(dynamic e) {
    if (e == null) return null;

    // 对象格式：{name: "张三", amount: 20}
    if (e is Map) {
      final name = (e['name'] ??
              e['nickname'] ??
              e['user'] ??
              e['username'] ??
              '')
          .toString()
          .trim();
      final amountRaw = e['amount'] ?? e['money'] ?? e['total'] ?? 0;
      final amount = amountRaw is num
          ? amountRaw.toDouble()
          : double.tryParse(amountRaw.toString()) ?? 0;
      if (name.isEmpty) return null;
      return _Sponsor(name: name, amount: amount);
    }

    // 字符串格式："张三20元" / "李四" / "热心网友"
    final text = e.toString().trim();
    if (text.isEmpty) return null;

    final match = RegExp(r'^(.*?)(\d+(?:\.\d+)?)\s*元$').firstMatch(text);
    if (match != null) {
      final name = (match.group(1) ?? '').trim();
      final amount = double.tryParse(match.group(2) ?? '') ?? 0;
      return _Sponsor(
        name: name.isEmpty ? '匿名' : name,
        amount: amount,
      );
    }

    return _Sponsor(name: text);
  }

  /// 累计赞助金额
  double get _sponsorTotal =>
      _sponsors.fold<double>(0, (sum, e) => sum + e.amount);

  /// 金额格式化：整数不显示小数，小数保留两位
  String _formatAmount(double value) {
    if (value == value.roundToDouble()) {
      return value.toInt().toString();
    }
    return value.toStringAsFixed(2);
  }

  // ---------------- 通用工具 ----------------
  Future<void> _launchUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) {
      if (mounted) ToastHelper.error('链接无效');
      return;
    }
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && mounted) ToastHelper.error('无法打开链接');
    } catch (_) {
      if (mounted) ToastHelper.error('无法打开链接');
    }
  }

  void _copyToClipboard(String text, String label) {
    Clipboard.setData(ClipboardData(text: text));
    ToastHelper.success('$label 已复制到剪贴板');
  }

  // ---------------- 弹层 ----------------
  void _showSdkSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (ctx) {
        final scheme = Theme.of(ctx).colorScheme;
        return SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(ctx).height * 0.85,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
                  child: Row(
                    children: [
                      Icon(LucideIcons.package,
                          size: 18, color: scheme.primary),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          '第三方 SDK 与开源组件',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                  child: Text(
                    '以下为本应用实际集成的组件，均仅用于实现对应功能。',
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
                    itemCount: _sdkList.length,
                    separatorBuilder: (_, __) => Divider(
                      height: 24,
                      color: scheme.outlineVariant.withValues(alpha: 0.4),
                    ),
                    itemBuilder: (_, index) {
                      final item = _sdkList[index];
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.name,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            item.purpose,
                            style: TextStyle(
                              fontSize: 12,
                              height: 1.5,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 6),
                          InkWell(
                            onTap: () => _launchUrl(item.url),
                            child: Text(
                              item.url,
                              style: TextStyle(
                                fontSize: 12,
                                color: scheme.primary,
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showPolicySheet(String title, String content, String updated) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (ctx) {
        final scheme = Theme.of(ctx).colorScheme;
        return SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(ctx).height * 0.75,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '更新于 $updated',
                        style: TextStyle(
                          fontSize: 11,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
                    child: Text(
                      content,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.75,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // 二维码放大弹窗
  void _showSponsorQrDialog(String title, String url) {
    showDialog<void>(
      context: context,
      builder: (ctx) {
        final scheme = Theme.of(ctx).colorScheme;
        return Dialog(
          backgroundColor: scheme.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '感谢你为开发者提供动力 ❤️',
                  style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 16),
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: _buildQrImage(url, size: 260),
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('关闭'),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // ---------------- 构建 ----------------
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final cardShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: BorderSide(
        color: colorScheme.outlineVariant.withValues(alpha: 0.4),
        width: 1,
      ),
    );

    return Scaffold(
      backgroundColor: colorScheme.surface,
      appBar: AppBar(
        title: const Text('关于', style: TextStyle(fontWeight: FontWeight.w600)),
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      body: SingleChildScrollView(
        padding: EdgeInsets.only(
          top: 24,
          bottom: MediaQuery.paddingOf(context).bottom + 32,
          left: 16,
          right: 16,
        ),
        child: Column(
          children: [
            // 1. App Logo 与 基础信息
            Container(
              width: 88,
              height: 88,
              decoration: BoxDecoration(
                color: colorScheme.primaryContainer.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(22),
              ),
              child: Icon(
                LucideIcons.cloud,
                size: 44,
                color: colorScheme.primary,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              '小白云盘',
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w800,
                color: colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color:
                    colorScheme.surfaceContainerHighest.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                _versionLabel,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(height: 24),

            // 2. 产品简介
            Card(
              elevation: 0,
              margin: EdgeInsets.zero,
              color: colorScheme.surface,
              shape: cardShape,
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(LucideIcons.info,
                            size: 18, color: colorScheme.primary),
                        const SizedBox(width: 8),
                        Text(
                          '产品简介',
                          style: theme.textTheme.titleSmall
                              ?.copyWith(fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      '小白云盘是一款安全、高效、跨平台的云存储服务，'
                      '支持离线下载、在线解压、端到端加密与多端实时同步。'
                      '无论是学习资料、工作文件还是影音素材，'
                      '都能在手机、电脑、平板之间随手可取，'
                      '让你的数据安心存放、随时调用。',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.hintColor,
                        height: 1.6,
                      ),
                    ),
                    const SizedBox(height: 20),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _buildTag(theme, LucideIcons.shieldCheck, '安全加密'),
                        _buildTag(theme, LucideIcons.refreshCw, '多端同步'),
                        _buildTag(theme, LucideIcons.download, '离线下载'),
                        _buildTag(theme, LucideIcons.archive, '在线解压'),
                        _buildTag(theme, LucideIcons.share2, '灵活分享'),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),

            // 3. 开发者信息
            Card(
              elevation: 0,
              margin: EdgeInsets.zero,
              color: colorScheme.surface,
              shape: cardShape,
              child: Column(
                children: [
                  ListTile(
                    leading:
                        Icon(LucideIcons.user, color: colorScheme.primary),
                    title: const Text('开发者',
                        style: TextStyle(fontWeight: FontWeight.w500)),
                    subtitle: Text(
                      '余鹏',
                      style: TextStyle(color: theme.hintColor),
                    ),
                  ),
                  Divider(
                    height: 1,
                    indent: 56,
                    color: colorScheme.outlineVariant.withValues(alpha: 0.3),
                  ),
                  ListTile(
                    leading:
                        Icon(LucideIcons.mail, color: colorScheme.primary),
                    title: const Text('联系邮箱',
                        style: TextStyle(fontWeight: FontWeight.w500)),
                    subtitle: Text(
                      _Links.email,
                      style: TextStyle(color: theme.hintColor),
                    ),
                    trailing:
                        Icon(Icons.copy, size: 18, color: theme.hintColor),
                    onTap: () => _copyToClipboard(_Links.email, '邮箱'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // 4. 合规信息
            Card(
              elevation: 0,
              margin: EdgeInsets.zero,
              color: colorScheme.surface,
              shape: cardShape,
              child: Column(
                children: [
                  ListTile(
                    leading: Icon(LucideIcons.fileBadge,
                        color: colorScheme.primary),
                    title: const Text('应用备案号',
                        style: TextStyle(fontWeight: FontWeight.w500)),
                    subtitle: Text(
                      _Compliance.appRecord,
                      style: TextStyle(color: theme.hintColor),
                    ),
                    trailing:
                        Icon(Icons.copy, size: 18, color: theme.hintColor),
                    onTap: () =>
                        _copyToClipboard(_Compliance.appRecord, '应用备案号'),
                  ),
                  Divider(
                    height: 1,
                    indent: 56,
                    color: colorScheme.outlineVariant.withValues(alpha: 0.3),
                  ),
                  ListTile(
                    leading:
                        Icon(LucideIcons.globe2, color: colorScheme.primary),
                    title: const Text('ICP 备案号',
                        style: TextStyle(fontWeight: FontWeight.w500)),
                    subtitle: Text(
                      _Compliance.icp,
                      style: TextStyle(color: theme.hintColor),
                    ),
                    trailing:
                        Icon(Icons.copy, size: 18, color: theme.hintColor),
                    onTap: () =>
                        _copyToClipboard(_Compliance.icp, 'ICP 备案号'),
                  ),
                  Divider(
                    height: 1,
                    indent: 56,
                    color: colorScheme.outlineVariant.withValues(alpha: 0.3),
                  ),
                  ListTile(
                    leading: Icon(LucideIcons.copyright,
                        color: colorScheme.primary),
                    title: const Text('软件著作权',
                        style: TextStyle(fontWeight: FontWeight.w500)),
                    subtitle: Text(
                      _Compliance.copyrightNo,
                      style: TextStyle(color: theme.hintColor),
                    ),
                    trailing:
                        Icon(Icons.copy, size: 18, color: theme.hintColor),
                    onTap: () =>
                        _copyToClipboard(_Compliance.copyrightNo, '软件著作权'),
                  ),
                  Divider(
                    height: 1,
                    indent: 56,
                    color: colorScheme.outlineVariant.withValues(alpha: 0.3),
                  ),
                  ListTile(
                    leading:
                        Icon(LucideIcons.package, color: colorScheme.primary),
                    title: const Text('第三方 SDK 与开源组件',
                        style: TextStyle(fontWeight: FontWeight.w500)),
                    trailing:
                        const Icon(Icons.chevron_right, color: Colors.grey),
                    onTap: _showSdkSheet,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // 5. 相关链接
            Card(
              elevation: 0,
              margin: EdgeInsets.zero,
              color: colorScheme.surface,
              shape: cardShape,
              child: Column(
                children: [
                  ListTile(
                    leading:
                        Icon(LucideIcons.github, color: colorScheme.primary),
                    title: const Text('开源仓库',
                        style: TextStyle(fontWeight: FontWeight.w500)),
                    subtitle: Text(
                      'GitHub Repository',
                      style: TextStyle(color: theme.hintColor),
                    ),
                    trailing:
                        const Icon(Icons.chevron_right, color: Colors.grey),
                    onTap: () => _launchUrl(_Links.repo),
                  ),
                  Divider(
                    height: 1,
                    indent: 56,
                    color: colorScheme.outlineVariant.withValues(alpha: 0.3),
                  ),
                  ListTile(
                    leading:
                        Icon(LucideIcons.globe, color: colorScheme.primary),
                    title: const Text('官方网站',
                        style: TextStyle(fontWeight: FontWeight.w500)),
                    trailing:
                        const Icon(Icons.chevron_right, color: Colors.grey),
                    onTap: () => _launchUrl(_Links.official),
                  ),
                  Divider(
                    height: 1,
                    indent: 56,
                    color: colorScheme.outlineVariant.withValues(alpha: 0.3),
                  ),
                  ListTile(
                    leading:
                        Icon(LucideIcons.fileText, color: colorScheme.primary),
                    title: const Text('用户协议',
                        style: TextStyle(fontWeight: FontWeight.w500)),
                    trailing:
                        const Icon(Icons.chevron_right, color: Colors.grey),
                    onTap: () => _showPolicySheet(
                      '用户协议',
                      _termsText,
                      _Compliance.termsUpdated,
                    ),
                  ),
                  Divider(
                    height: 1,
                    indent: 56,
                    color: colorScheme.outlineVariant.withValues(alpha: 0.3),
                  ),
                  ListTile(
                    leading:
                        Icon(LucideIcons.shield, color: colorScheme.primary),
                    title: const Text('隐私政策',
                        style: TextStyle(fontWeight: FontWeight.w500)),
                    trailing:
                        const Icon(Icons.chevron_right, color: Colors.grey),
                    onTap: () => _showPolicySheet(
                      '隐私政策',
                      _privacyText,
                      _Compliance.privacyUpdated,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // 6. 赞助支持
            Card(
              elevation: 0,
              margin: EdgeInsets.zero,
              color: colorScheme.surface,
              shape: cardShape,
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(LucideIcons.heart,
                            size: 18, color: colorScheme.primary),
                        const SizedBox(width: 8),
                        Text(
                          '支持开发者',
                          style: theme.textTheme.titleSmall
                              ?.copyWith(fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      '小白云盘完全开源、免费使用，不设任何付费墙。'
                      '如果这个项目对你的学习或工作有所帮助，'
                      '欢迎通过支付宝或微信扫码赞助，支持开发者持续维护与更新。',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.hintColor,
                        height: 1.6,
                      ),
                    ),
                    const SizedBox(height: 20),

                    // 支付宝 + 微信 双二维码
                    LayoutBuilder(
                      builder: (ctx, constraints) {
                        final itemWidth = (constraints.maxWidth - 16) / 2;
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(
                              width: itemWidth,
                              child: _buildQrColumn(
                                theme,
                                label: '支付宝',
                                url: _SponsorConfig.alipayQrUrl,
                              ),
                            ),
                            const SizedBox(width: 16),
                            SizedBox(
                              width: itemWidth,
                              child: _buildQrColumn(
                                theme,
                                label: '微信',
                                url: _SponsorConfig.wechatQrUrl,
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 8),
                    Center(
                      child: Text(
                        '点击二维码可放大',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.hintColor.withValues(alpha: 0.7),
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),

                    // 赞助名单标题 + 累计金额
                    Row(
                      children: [
                        Icon(LucideIcons.users,
                            size: 16, color: colorScheme.primary),
                        const SizedBox(width: 6),
                        Text(
                          '赞助名单',
                          style: theme.textTheme.labelLarge
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                        const Spacer(),
                        if (!_sponsorsLoading &&
                            !_sponsorsError &&
                            _sponsors.isNotEmpty)
                          Text(
                            '累计 ¥${_formatAmount(_sponsorTotal)} · ${_sponsors.length} 人',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.hintColor,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    _buildSponsorList(theme),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 48),

            // 7. 底部版权与致谢
            Text(
              'Copyright © ${DateTime.now().year} 小白云盘\n'
              '匠心打磨 · 安全存储\n'
              'All Rights Reserved.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.hintColor.withValues(alpha: 0.6),
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // 封装特性标签
  Widget _buildTag(ThemeData theme, IconData icon, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: theme.colorScheme.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: theme.colorScheme.primary.withValues(alpha: 0.15),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: theme.colorScheme.primary),
          const SizedBox(width: 6),
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  // 二维码图片（带加载/失败兜底 + 浏览器请求头）
  Widget _buildQrImage(String url, {double? size}) {
    final scheme = Theme.of(context).colorScheme;
    final Widget image = Image.network(
      url,
      headers: _BrowserHeaders.image,
      fit: BoxFit.cover,
      loadingBuilder: (c, child, progress) {
        if (progress == null) return child;
        final total = progress.expectedTotalBytes;
        return Center(
          child: CircularProgressIndicator(
            strokeWidth: 2,
            value: total != null
                ? progress.cumulativeBytesLoaded / total
                : null,
          ),
        );
      },
      errorBuilder: (c, e, s) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(LucideIcons.image,
                size: 28, color: scheme.onSurfaceVariant),
            const SizedBox(height: 6),
            Text(
              '二维码加载失败',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
    if (size == null) return image;
    return SizedBox(width: size, height: size, child: image);
  }

  // 单个二维码 + 标签
  Widget _buildQrColumn(
    ThemeData theme, {
    required String label,
    required String url,
  }) {
    final scheme = theme.colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          onTap: () => _showSponsorQrDialog('$label 赞助', url),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: AspectRatio(
              aspectRatio: 1,
              child: _buildQrImage(url),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          label,
          style: theme.textTheme.labelMedium?.copyWith(
            color: scheme.onSurface,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }

  // 赞助名单区域
  Widget _buildSponsorList(ThemeData theme) {
    final scheme = theme.colorScheme;

    if (_sponsorsLoading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: Center(
          child: SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }

    if (_sponsorsError) {
      return InkWell(
        onTap: _loadSponsors,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              Icon(LucideIcons.refreshCw, size: 14, color: scheme.primary),
              const SizedBox(width: 6),
              Text(
                '名单加载失败，点击重试',
                style: TextStyle(fontSize: 12, color: scheme.primary),
              ),
            ],
          ),
        ),
      );
    }

    if (_sponsors.isEmpty) {
      return Text(
        '暂无赞助记录，期待你的支持',
        style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
      );
    }

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: _sponsors.map((sponsor) {
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: scheme.primary.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                sponsor.name,
                style: TextStyle(
                  fontSize: 12,
                  color: scheme.primary,
                  fontWeight: FontWeight.w500,
                ),
              ),
              if (sponsor.amount > 0) ...[
                const SizedBox(width: 4),
                Text(
                  '¥${_formatAmount(sponsor.amount)}',
                  style: TextStyle(
                    fontSize: 11,
                    color: scheme.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ],
          ),
        );
      }).toList(),
    );
  }
}