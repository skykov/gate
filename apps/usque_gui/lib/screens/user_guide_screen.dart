import 'dart:async';

import 'package:flutter/material.dart';

import '../services/remote_content.dart';
import '../state/app_controller.dart';
import '../widgets/common.dart';

/// Structured, scrollable manual. The text lives in data rather than widgets so
/// sections can grow without touching layout code.
class UserGuideScreen extends StatefulWidget {
  const UserGuideScreen({required this.controller, super.key});

  final AppController controller;

  @override
  State<UserGuideScreen> createState() => _UserGuideScreenState();
}

class _UserGuideScreenState extends State<UserGuideScreen> {
  List<_Section> _sections = _kUserGuide;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  /// Shows the shipped manual immediately, then swaps in the downloaded copy
  /// when one is cached. The fetch itself runs in the background so a slow or
  /// missing server never delays the page.
  Future<void> _load() async {
    final remote = RemoteContent.instance;
    await remote.restore();
    if (!mounted) {
      return;
    }
    final override = _sectionsFromRemote(remote.guide);
    if (override != null) {
      setState(() => _sections = override);
    }
    unawaited(remote.refresh());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SubPage(
      title: RemoteContent.instance.string('guide.title') ?? '使用文档',
      backLabel: widget.controller.strings.get('back'),
      subtitle:
          RemoteContent.instance.string('guide.subtitle') ??
          'Gate 全部功能的操作说明与排障思路',
      child: PanelStack(
        children: <Widget>[
          for (final section in _sections)
            ContentGroup(
              title: section.title,
              children: <Widget>[
                for (final block in section.blocks)
                  _block(theme, block),
              ],
            ),
        ],
      ),
    );
  }

  Widget _block(ThemeData theme, _Block block) => switch (block) {
    _Para(:final text) => ContentSection(
      child: Text(text, style: theme.textTheme.bodyMedium),
    ),
    _Bullets(:final items) => ContentSection(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          for (final item in items)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.only(top: 7, right: 8),
                    child: Container(
                      width: 4,
                      height: 4,
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(item, style: theme.textTheme.bodyMedium),
                  ),
                ],
              ),
            ),
        ],
      ),
    ),
    _Steps(:final items) => ContentSection(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          for (var i = 0; i < items.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  SizedBox(
                    width: 22,
                    child: Text(
                      '${i + 1}.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(items[i], style: theme.textTheme.bodyMedium),
                  ),
                ],
              ),
            ),
        ],
      ),
    ),
    _Terms(:final rows) => ContentSection(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          for (final row in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  SizedBox(
                    width: 96,
                    child: Text(
                      row.$1,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(row.$2, style: theme.textTheme.bodyMedium),
                  ),
                ],
              ),
            ),
        ],
      ),
    ),
    _Note(:final text, :final warn) => ContentSection(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: warn
              ? theme.colorScheme.errorContainer.withValues(alpha: 0.45)
              : theme.colorScheme.primaryContainer.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          text,
          style: theme.textTheme.bodySmall?.copyWith(
            color: warn
                ? theme.colorScheme.onErrorContainer
                : theme.colorScheme.onPrimaryContainer,
          ),
        ),
      ),
    ),
  };
}

sealed class _Block {
  const _Block();
}

class _Para extends _Block {
  const _Para(this.text);
  final String text;
}

class _Bullets extends _Block {
  const _Bullets(this.items);
  final List<String> items;
}

class _Steps extends _Block {
  const _Steps(this.items);
  final List<String> items;
}

class _Terms extends _Block {
  const _Terms(this.rows);
  final List<(String, String)> rows;
}

class _Note extends _Block {
  const _Note(this.text, {this.warn = false});
  final String text;
  final bool warn;
}

class _Section {
  const _Section(this.title, this.blocks);
  final String title;
  final List<_Block> blocks;
}

const List<_Section> _kUserGuide = <_Section>[
  _Section('一、Gate 是什么', <_Block>[
    _Para(
      'Gate 把几种网络出口统一到同一个界面：Cloudflare WARP（MASQUE 隧道）、WireGuard 直连，'
      '以及套在隧道之外的外部节点（链式出口，例如 VPN Gate 提供的 OpenVPN 节点）。',
    ),
    _Para(
      'VPN Gate 列表里的评分、广告 ping 和 VPN 验证结果来自定时同步的远端镜像，'
      '它们记录的是镜像探测时的状态，不等于你当前网络的实时结果。Gate 会把来源和具体时间显示出来，'
      '超过 15 分钟的远端验证会标为待复测；你可以另外发起本设备 TCP 端口检测。',
    ),
    _Steps(<String>[
      '首次启动走一遍引导：创建或登录 WARP 账号，确认系统权限。',
      '回到首页点主开关连接。第一次会弹系统 VPN 授权，Windows 还会要求安装后台服务。',
      '想换出口节点：「代理 → 链式代理」。想换接入点或参数：「配置 → 场景」。',
      '连上后观察首页的连接时长和流量；觉得慢就去「设置 → 网络质量」，它会指出是哪一段慢。',
    ]),
    _Note('Gate 不会自动登录任何第三方账号，也不会把你悄悄接进别人的代理。凭据只在本机加密保存。'),
  ]),
  _Section('二、首页怎么看', <_Block>[
    _Terms(<(String, String)>[
      ('连接环', '闭合表示已连接，断开时是开口的。环的颜色是主题色，不代表质量。'),
      ('状态', '未连接 / 连接中 / 已连接 / 出错。出错时给可执行的原因与下一步，而不是只丢一个错误码。'),
      ('出口', '流量真正从哪出去：WARP 隧道、直连节点，或链式出口的节点名与国家。'),
      ('连接时长', '本次连接持续时间。断线重连会重新计时。'),
      ('流量卡', '上下行累计值，共用一个刻度，方便看比例。'),
      ('Kill Switch', '断网保护。开启后，隧道意外断开时系统网络一并切断，避免流量走明文。'),
      ('刷新状态', '设置保存后没拿到确认回执时出现。按它重新读一次真实状态，不要反复点连接。'),
    ]),
    _Para(
      '手机端的账号入口在页头，连接环下面依次是状态、出口和连接时长，再往下是流量卡。'
      '桌面端把会话、输出、流量排成卡片，窗口变窄会自动堆叠。',
    ),
  ]),
  _Section('三、三种连接方式', <_Block>[
    _Terms(<(String, String)>[
      ('WARP 隧道', '默认方式。走 MASQUE 协议连 Cloudflare 边缘，抗封锁能力强，不需要自己的服务器。'),
      ('WireGuard 直连', '用自己的 WireGuard 节点。速度快、可控，但节点被墙就没法用。'),
      ('链式出口', '外层照旧走 WARP，内层再套一个节点（OpenVPN / WireGuard / SOCKS5 / HTTP / Proton）。'
          '出口 IP 是那个节点的，WARP 只负责把流量送到节点。'),
    ]),
    _Para('日常用 WARP 就够。需要特定国家出口、或者要绕过某些站点的地区限制时，用链式出口。'),
    _Note('链式出口是「隧道套隧道」，通常会增加耗时。挑选时结合当前网络的 TCP 检测、远端验证时间和实际连接体验，不要只看广告带宽。'),
  ]),
  _Section('四、WARP 账号', <_Block>[
    _Para(
      'Gate 支持三种账号：个人版（免费，可用端点有限）、WARP+ 订阅版（更多端点、更高优先级）、'
      'Zero Trust 团队版（需要组织名，走团队策略）。账号菜单里有刷新、重新登录和移除。',
    ),
    _Bullets(<String>[
      '添加账号：账号页 →「添加账号」，游客注册或登录都可以。',
      '导入 config.json：首次设置、添加账号、设置 WARP 账号里都有这个入口。文件只在本机解析，对话框关闭即丢弃。',
      '修复账号：账号失效时用「设置 WARP 账号」重新登录，或导入一份新的登录信息。',
      '移除账号：会明确区分「联网退出」和「仅本地移除」，不会悄悄保留登录态。',
    ]),
    _Note('导入的配置里如果有自定义端点，个人版会另存成一个绑定该账号的新场景，不会改动账号本身的端点设置。', warn: true),
  ]),
  _Section('五、配置：场景与端点订阅', <_Block>[
    _Para('「配置」页有两个标签页，管的是「怎么连」这件事。'),
    _Terms(<(String, String)>[
      ('场景', '一套完整的连接参数：接入端点、协议、DNS、MTU、链式出口。可以存多套来回切。'),
      ('用当前设置更新', '把现在的实际参数覆盖到所选场景上。'),
      ('还原场景设置', '把当前参数退回所选场景保存的那一份。'),
      ('恢复默认设置', '取消所选场景，让端点、协议、IP 偏好和出口回到默认，其它设置保留。'),
      ('端点订阅', '订阅一份 HTTPS 纯文本的接入端点清单，用来换 WARP 的接入点（不是换出口节点）。'),
    ]),
    _Para(
      '端点订阅的格式是一行一个：IPv4:端口@备注、[IPv6]:端口@备注，或域名:端口@备注。'
      '限制是最多 32 个订阅、单个文件不超过 512 KiB。拉取失败、内容不合法、超时都有各自的提示。'
      '启用后，当前场景会被标记为「已修改」，可能需要重连才生效。',
    ),
    _Note('端点订阅换的是「连 WARP 的入口」，不是「出口节点」。想换出口节点请去「代理 → 链式代理」。'),
  ]),
  _Section('六、VPN Gate 节点', <_Block>[
    _Para(
      'VPN Gate 是日本筑波大学运营的公共 VPN 中继项目，任何人都能拿到一份公开的节点列表。'
      'Gate 的列表来自一份定时同步的镜像，字段包括评分、对端 ping、广告带宽、当前会话数、国家。',
    ),
    _Steps(<String>[
      '在 VPN Gate 页先筛选国家，或直接按评分排序。',
      '先看来源时间：镜像的 VPN 验证超过 15 分钟会标为待复测，不会继续显示为当前成功。',
      '对支持 TCP 且公布真实端口的节点点「即时检测」，Gate 会从本设备当前网络路径发起 TCP 握手，记录端口可达性和耗时。',
      '「检测本页 TCP」最多检测 50 个目标，同时进行 4 个连接，每个最多等待 3 秒。结果满 1 分钟提示待重测。',
      'TCP 端口可达只说明当前网络能连到该端口，不等于完整 VPN 隧道已经验证；真正连接仍以实际握手为准。',
      '选中节点，再点底部「应用修改」保存并按需重连。',
    ]),
    _Terms(<(String, String)>[
      ('评分', '镜像根据多项指标给的相对值，越大越好。只能当参考。'),
      ('广告 ping', '节点自己在列表里声明的值，往往比实际乐观。'),
      ('远端 VPN 验证', '镜像在生成或更新列表时记录的 VPN 探测结果，带有来源时间；超过 15 分钟会标为待复测。'),
      ('即时检测', '从这台设备当前网络路径对公开 TCP 端口做握手，记录端口可达性和耗时；它不冒充完整 VPN 验证。'),
      ('会话数', '当前有多少人连着这个节点。人多时速度会掉。'),
    ]),
    _Note('公共节点随时可能下线、被墙、或者限速。远端结果和即时 TCP 检测都只是当前证据，最终以实际连接为准。'),
  ]),
  _Section('七、链式代理', <_Block>[
    _Para('链式代理决定出口。列表里是已经保存的配置，底部「应用修改」才会真正生效并触发重连。'),
    _Bullets(<String>[
      'OpenVPN：导入 .ovpn 文件，或直接粘贴配置文本。节点名、地址、协议会列在卡片上。',
      'WireGuard：填入节点提供的私钥、公钥、地址和端点。',
      'SOCKS5 / HTTP：填代理地址和认证信息。',
      'Proton：在 Proton 页登录后按需获取证书再连接。',
      '已保存的选择会标在行上，切换出口就是换这一行。',
    ]),
    _Para('导入的 OpenVPN 配置如果对端没有应答，连接会在握手阶段失败。即时 TCP 检测只帮助判断端口是否可达，完整可用性以 OpenVPN 握手为准。'),
  ]),
  _Section('八、本地代理', <_Block>[
    _Para('「代理」页可以让 Gate 在本地开一个 SOCKS5 / HTTP 代理，把其它程序的流量也导进隧道。'),
    _Bullets(<String>[
      '只听本机：默认监听回环地址，别的设备连不进来。',
      '局域网访问：打开后同一网络下的设备也能用，建议同时设置用户名和密码。',
      '未设置密码时会明确警告：能访问这个地址的任何设备都能用它。',
      '端口冲突时改一个端口，或先关掉占用它的程序。',
    ]),
    _Note('开着局域网访问又没设密码，等于把隧道借给整个网络。出门在外请关掉。', warn: true),
  ]),
  _Section('九、高级网络设置', <_Block>[
    _Para('这一页都在调传输层。改完要「应用修改」并重连才生效，页面会按顺序聚焦第一个填错的字段。'),
    _Terms(<(String, String)>[
      ('传输协议', 'MASQUE 的 HTTP/2、HTTP/3，或 CONNECT-IP、L4 TCP。被封锁时换一个协议常常立刻见效。'),
      ('多路复用连接数', '1–8。并发连接多，弱网下更稳，但更耗电、更容易被识别。默认 1。'),
      ('MTU', '单个数据包上限。填太大容易丢包，太小浪费带宽。不确定就别改。'),
      ('WARP DNS', '隧道内的 DNS，填完整的 DoH 地址。'),
      ('直连 DNS', '不走隧道的那部分流量用哪个 DNS，支持 DoH / DoT。'),
      ('端点 IP 偏好', '优先 IPv4、优先 IPv6 或自动。'),
    ]),
    _Note('不知道改什么就别改。协议和 DNS 是唯一两个「换了确实能解决问题」的选项，其余保持默认最稳。'),
  ]),
  _Section('十、分流', <_Block>[
    _Bullets(<String>[
      '直连规则：让内网、局域网和指定目标绕过隧道，避免访问路由器、NAS 时被打进 VPN。',
      '分应用代理（Android）：选择「包含」只代理列出的应用，选择「排除」则跳过它们。',
      'Kill Switch 与分流同时存在时，被排除的应用仍按系统网络走，不受保护。',
    ]),
    _Para('开了 Kill Switch 又想把某个应用排除在外，要先确认那个应用本来就不需要保护，否则会出现「以为被保护、其实走明文」。'),
  ]),
  _Section('十一、网络质量', <_Block>[
    _Para('质量页读的是本机实时采样：延迟、抖动、丢包、吞吐。分数是这几项的综合，趋势图能看出是持续劣化还是偶发抖动。'),
    _Terms(<(String, String)>[
      ('标准检查', '不发送测试流量，也不改设置，只读本地已有的观测值。'),
      ('深度检查', '会真的发测试流量，最长 15 秒，随时可以取消，不会修改你的连接设置。'),
      ('能力缺失', '引擎版本不支持时提示更新，此时仍可正常连接和断开。'),
    ]),
    _Para('分数低先看是不是链式出口的节点不行：换一个节点重测，如果立刻恢复，问题在节点而不在 Gate。'),
  ]),
  _Section('十二、诊断', <_Block>[
    _Para('诊断页把连接链路的每一段拆开检查：系统权限、后台服务、隧道握手、DNS、路由。'),
    _Bullets(<String>[
      '运行检查：只读，不修改任何设置。',
      '导出诊断包：会把端点、路径之类的敏感信息脱敏后再写出，可以放心发给别人看。',
      '错误条目通常带「下一步」：例如换协议、重新登录账号、修正标出的配置项。',
      '有些错误是「尚未确认」而不是「失败」，这时按提示刷新或重启应用再看，不要连点重试。',
    ]),
  ]),
  _Section('十三、更新', <_Block>[
    _Para('「设置 → 检查更新」走的是自己的服务器，不走 GitHub。服务器返回一份 latest.json，列出各平台的安装包地址、大小和 SHA-256。'),
    _Steps(<String>[
      '点检查更新，拿到新版本号和发布说明。',
      '下载时校验文件大小与 SHA-256，两者不一致就丢弃。',
      'Windows 版替换安装目录下的文件后自动重启；Android 版会直接拉起系统安装器。',
      '更新失败时先看是不是网络问题，再确认安装器有没有被杀毒软件拦下。',
    ]),
    _Note('Gate 只信任自己服务器返回的地址和摘要，不会从任意来源拉安装包。'),
  ]),
  _Section('十四、常见问题', <_Block>[
    _Terms(<(String, String)>[
      ('一直转圈连不上', '先换传输协议（HTTP/2 ↔ HTTP/3），再看诊断里是哪一段卡住。'),
      ('连上了但没网', '多半是 DNS：把直连 DNS 或 WARP DNS 换成完整的 DoH 地址，重连。'),
      ('速度很慢', '链式出口先换节点；没开链式就换接入端点。VPN Gate 可结合即时 TCP 检测和真实验证时间筛选，最终以连接体验为准。'),
      ('Kill Switch 打不开', '需要系统 TUN 权限。Windows 装后台服务，Android 授予 VPN 权限。'),
      ('错误提示「设置未确认」', '按页面上的「刷新状态」，它只重读不重存。'),
      ('订阅拉取失败', '订阅地址必须是 HTTPS 直链；内容不合规、超时、超过 512 KiB 各有不同提示。'),
      ('手机后台被清掉', '在系统设置里允许 Gate 常驻，并打开常驻通知，否则系统会回收 VPN 进程。'),
      ('更新装不上', 'Android 需要允许安装未知来源；Windows 确认安装目录可写、没有被安全软件锁住。'),
      ('时间不对连不上', '系统时间偏差过大会让 TLS 证书校验失败，先把时间同步好。'),
    ]),
  ]),
  _Section('十五、数据与隐私', <_Block>[
    _Bullets(<String>[
      '凭据保存在本机：Windows 用系统凭据存储，macOS 用钥匙串，Linux 用 Secret Service。',
      '「关于 → 清除全部数据」会断开连接，并永久删除账号、登录信息、设置、缓存和诊断记录，无法撤销。',
      '诊断包导出前会脱敏端点与路径，但发出去之前仍建议自己看一眼。',
      'Gate 不做遥测，不上传使用统计。',
    ]),
    _Note('清除全部数据之后，需要重新走一遍首次设置才能连接。', warn: true),
  ]),
];

/// Rebuilds the manual from the downloaded bundle.
///
/// Returns null when the payload is missing or malformed, which keeps the
/// shipped manual on screen instead of an empty page.
List<_Section>? _sectionsFromRemote(Map<String, dynamic>? json) {
  if (json == null) {
    return null;
  }
  final raw = json['sections'];
  if (raw is! List || raw.isEmpty) {
    return null;
  }

  final sections = <_Section>[];
  for (final entry in raw) {
    if (entry is! Map) {
      continue;
    }
    final title = entry['title'];
    final blocks = entry['blocks'];
    if (title is! String || blocks is! List) {
      continue;
    }
    final parsed = <_Block>[];
    for (final block in blocks) {
      final value = _blockFromRemote(block);
      if (value != null) {
        parsed.add(value);
      }
    }
    if (parsed.isNotEmpty) {
      sections.add(_Section(title, parsed));
    }
  }
  return sections.isEmpty ? null : sections;
}

_Block? _blockFromRemote(Object? raw) {
  if (raw is! Map) {
    return null;
  }
  final text = raw['text'];
  switch (raw['t']) {
    case 'p':
      return text is String && text.isNotEmpty ? _Para(text) : null;
    case 'note':
      return text is String && text.isNotEmpty
          ? _Note(text, warn: raw['warn'] == true)
          : null;
    case 'ul':
      final items = _stringList(raw['items']);
      return items.isEmpty ? null : _Bullets(items);
    case 'steps':
      final items = _stringList(raw['items']);
      return items.isEmpty ? null : _Steps(items);
    case 'terms':
      final rows = <(String, String)>[];
      final items = raw['items'];
      if (items is List) {
        for (final item in items) {
          if (item is List &&
              item.length >= 2 &&
              item[0] is String &&
              item[1] is String) {
            rows.add((item[0] as String, item[1] as String));
          }
        }
      }
      return rows.isEmpty ? null : _Terms(rows);
    default:
      return null;
  }
}

List<String> _stringList(Object? raw) {
  if (raw is! List) {
    return const <String>[];
  }
  return <String>[
    for (final item in raw)
      if (item is String && item.isNotEmpty) item,
  ];
}
