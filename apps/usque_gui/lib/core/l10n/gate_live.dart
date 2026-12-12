// The original catalog stays intact. New copy falls back to English outside
// Chinese, just as AppStrings does for other optional feature text.
const kGateLiveEn = <String, String>{
  'gate_remote_probe': 'Remote VPN test',
  'gate_check_now': 'Check now',
  'gate_check_page': 'Check this page (TCP)',
  'gate_tcp_checking': 'Checking…',
  'gate_tcp_probe': 'Current route · TCP',
  'gate_tcp_open': 'Port reachable',
  'gate_tcp_closed': 'No TCP connection',
  'gate_tcp_expired': 'Check again',
  'gate_tcp_scope_live':
      'TCP checks use this device’s current route. A reachable port is not a verified VPN tunnel. Refreshing the list only downloads remote results.',
  'gate_remote_probe_stale':
      'Remote results expire after 15 minutes; a missing or future time is also treated as stale.',
};

const kGateLiveZhCn = <String, String>{
  'gate_remote_probe': '远端 VPN 验证',
  'gate_check_now': '即时检测',
  'gate_check_page': '检测本页 TCP',
  'gate_tcp_checking': '检测中…',
  'gate_tcp_probe': '当前网络 · TCP',
  'gate_tcp_open': '端口可达',
  'gate_tcp_closed': '未建立 TCP 连接',
  'gate_tcp_expired': '待重测',
  'gate_tcp_scope_live':
      '即时检测走本设备当前网络路径，仅确认 TCP 端口可达，完整 VPN 可用性以实际连接为准。刷新列表只拉取远端结果。',
  'gate_remote_probe_stale': '远端结果超过 15 分钟、缺少时间或时间异常时，均标记为待复测。',
};

const kGateLiveZhHant = <String, String>{
  'gate_remote_probe': '遠端 VPN 驗證',
  'gate_check_now': '即時檢測',
  'gate_check_page': '檢測本頁 TCP',
  'gate_tcp_checking': '檢測中…',
  'gate_tcp_probe': '目前網路 · TCP',
  'gate_tcp_open': '連接埠可達',
  'gate_tcp_closed': '未建立 TCP 連線',
  'gate_tcp_expired': '待重測',
  'gate_tcp_scope_live':
      '即時檢測使用本裝置目前的網路路徑，只確認 TCP 連接埠可達，完整 VPN 可用性以實際連線為準。重新整理清單只下載遠端結果。',
  'gate_remote_probe_stale': '遠端結果超過 15 分鐘、缺少時間或時間異常時，均標記為待複測。',
};
