import { mkdirSync, readFileSync, readdirSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'

// 只提取静态界面文案。电脑名、终端内容、会话和文件名均不参与翻译。
const labels = {
  '已配对的电脑': 'diagnostics.useTroubleshootDiagnostics.hosts',
  '编辑电脑': 'hostScreen.hostListActionSheetActions.editComputer',
  '移除电脑': 'home.screen.removeComputerTitle',
  '电脑名称': 'host.edit.name',
  '桌面地址': 'host.edit.address',
  '移除配对': 'host.edit.removeComputer',
  '保存修改': 'host.edit.save',
  '已是最新版本': 'settings.appUpdateSettingsRows.upToDate',
  '连接诊断': 'settings.menuItems.troubleshooting',
  '桌面 Orca 隐私政策': 'settings.menuScreen.privacyPolicy',
  '紧凑文件夹': 'settings.appearance.files.compactFolders',
  '将只有一个子文件夹的目录合并显示在同一行。': 'settings.appearance.files.compactFoldersDescription',
  '跟随系统': 'settings.appearance.theme.system',
  '跟随系统将随设备的深色或浅色设置自动切换。': 'settings.appearance.theme.description',
  '首页和账户页的用量条可显示已用或剩余比例，仅保存在本机。': 'settings.appearance.usage.description',
  '系统默认': 'settings.nativeChatText.fontSystem',
  '聊天字号': 'settings.nativeChatText.size',
  '在聊天中双指捏合可调整字号，并自动保存于此。': 'settings.nativeChatText.footer',
  '字号': 'app.terminalSettings.size',
  '终端字号': 'app.terminalSettings.size',
  '系统等宽': 'app.terminalSettings.systemMono',
  '字重': 'app.terminalSettings.weight',
  '轻': 'app.terminalSettings.weightLight',
  '正常': 'app.terminalSettings.weightRegular',
  '中等': 'app.terminalSettings.weightMedium',
  '行高': 'app.terminalSettings.lineSpacing',
  '终端快捷键': 'app.terminalSettings.keyRow',
  '离开应用时恢复桌面终端尺寸': 'app.terminalSettings.leaveAppHeading',
  '保留手机尺寸': 'app.terminalSettings.phoneSize',
  '仅在连接延迟较高时预测输入': 'app.terminalSettings.predictiveEchoAutoDetail',
  '在当前行确认回显后开始预测': 'app.terminalSettings.predictiveEchoAlwaysDetail',
  '打开链接方式': 'settings.browserSettingsScreen.openLinks',
  'Orca 桌面浏览器': 'settings.browserSettingsScreen.desktopBrowser',
  'Orca 浏览器': 'settings.browserSettingsScreen.desktopBrowser',
  '手机系统浏览器': 'settings.browserSettingsScreen.phoneBrowser',
  '从你的电脑实时传回画面': 'settings.browserSettingsScreen.desktopHint',
  '转写方式': 'settings.voiceTranscribeOn.heading',
  '电脑端': 'settings.voiceTranscribeOn.computer',
  '桌面语音转写': 'settings.voiceSettingsScreen.dictation',
  '桌面转写模型': 'settings.voiceSettingsScreen.model',
  '打开系统设置': 'settings.notificationSettingsScreen.openSettings',
  '仅在离开桌面时通知': 'notifications.notificationDeliverySection.onlyWhenAwayFromComputer',
  '仅在 Agent 需要回复时通知': 'notifications.notificationDeliverySection.onlyWhenAgentNeedsInput',
  '正在查看时静音': 'notifications.notificationDeliverySection.notWhileViewing',
  '检查客户端更新': 'settings.appUpdateSettingsRows.checkUpdates',
  '当前已是最新版本': 'settings.appUpdateSettingsRows.upToDate',
  '重新检查': 'diagnostics.troubleshootView.checkAgain',
  '配对桌面': 'home.computers.pairComputer',
  '任务': 'home.sections.tasks',
  '台式机': 'home.listHeader.computersHeading',
  '连接': 'hostScreen.hostListActionSheetActions.connect',
  '已开启': 'chat.sessionOptionCopy.on',
  '未开启': 'chat.sessionOptionCopy.off',
  '未连接': 'hostScreen.hostScreenHeader.notConnected',
  '已断开': 'connection.connectionHealth.disconnected',
  '需要重新配对': 'diagnostics.connectionDiagnosticsView.status.authFailed',
  '尚未配对电脑。': 'app.terminalSettings.noComputers',
  '快捷键': 'app.terminalSettings.keyRow',
  '点击切换': 'settings.voiceSettingsScreen.toggleMode',
  '点一下开始，再点一下停止': 'settings.voiceSettingsScreen.toggleModeHint',
  '按住说话': 'settings.voiceSettingsScreen.holdMode',
  '按住期间录音，松开结束': 'settings.voiceSettingsScreen.holdModeHint',
  '手机点按启停；电脑端按住快捷键': 'settings.voiceSettingsScreen.autoModeHint',
  '在聊天和终端中用语音替代打字输入。': 'settings.voiceSettingsScreen.dictationOffFooter',
  '正在读取桌面语音设置…': 'settings.voiceSettingsScreen.loading',
  '请先连接一台电脑，即可在手机上配置桌面语音转写模型。': 'settings.voiceSettingsScreen.connectDesktop',
  '正在检查更新…': 'settings.appUpdateSettingsRows.checking',
  '面向百倍效率开发者的开源 Agent IDE': 'settings.aboutScreen.tagline',
  '无法打开该链接，请稍后重试。': 'settings.aboutScreen.openLinkFailed'
}

const harmony = {
  '连接检查': 'Connection checks',
  '设备网络': 'Device network',
  '桌面连接': 'Desktop connection',
  '主机可达性': 'Reachability',
  'TCP 可达': 'TCP reachable',
  '系统通知权限': 'Notification permission',
  '已允许 Orca 发送通知。': 'Orca can send notifications.',
  '已配对电脑': 'Paired computers',
  '共 {{count}} 台，配对凭据均正常。': 'Valid pairings · {{count}}',
  '{{count}} 台电脑在线。': 'Online computers · {{count}}',
  '系统可能静默挂起隧道：在 Tailscale 应用内关闭再重新开启。': 'Turn Tailscale off and back on in its app to restart the tunnel.',
  '留空则使用桌面报告名称': 'Leave blank to use the computer name',
  '桌面 Orca 更新': 'Orca desktop updates',
  '当前桌面版本': 'Desktop version',
  '复制电脑上二维码下方显示的配对码': 'Copy the code below the QR code on your computer.',
  '局域网': 'LAN',
  '本机离线识别使用鸿蒙系统能力，不增加安装包体积，支持中文实时转写（单次最长 58 秒）。': 'HarmonyOS transcribes Chinese offline for up to 58 seconds at a time.',
  '当前设备未检测到系统离线语音识别能力，可连接电脑后使用桌面语音转写模型。': 'Offline recognition is unavailable. Connect to a computer to transcribe there.',
  '添加快捷键': 'Add shortcut',
  '智能快捷键': 'Smart keys',
  '根据 Agent 当前状态显示按键': 'Show keys based on agent activity',
  '内置按键': 'Built-in keys',
  '自定义': 'Custom',
  '按键组合': 'Key combination',
  '发送文本': 'Send text',
  '发送后按回车': 'Press Enter after sending',
  '按键': 'Key',
  '名称': 'Name',
  '字母、数字或符号': 'Letter, number or symbol',
  '要发送的文本': 'Text to send',
  '浏览你的议题和评审': 'Browse your issues and reviews',
  '系统已禁用': 'Blocked by system',
  '桌面事件通知': 'Desktop notifications',
  '提醒策略': 'Delivery',
  '仅测试本机通知显示，不需要连接电脑。': 'Test notifications on this device without connecting to a computer.',
  '已发送，请查看系统通知中心。': 'Sent. Check Notification Center.',
  '请先在系统设置中允许通知。': 'Allow notifications in system settings first.',
  '测试通知发送失败，请检查系统通知设置。': 'Could not send a test notification. Check system settings.',
  '当 Agent 需要你的输入或完成任务时，在此设备上接收通知（连接桌面期间有效）。': 'While connected, get notified when an agent needs input or finishes a task.',
  '通知已在系统设置中被禁用，点击开关或前往系统设置重新开启。': 'Notifications are blocked. Tap the switch or enable them in system settings.',
  '读取日志': 'Read log',
  '凭据暂不可用': 'Credentials unavailable',
  '重试清理': 'Retry cleanup',
  '1 分钟后恢复': 'Restore after 1 minute',
  '5 分钟后恢复': 'Restore after 5 minutes',
  '30 分钟后恢复': 'Restore after 30 minutes',
  '保留手机尺寸可避免 CLI 工具反复重绘。': 'Keeping the phone size avoids repeated terminal redraws.',
  '只预测已发送的单个按键，不读取输入法候选。': 'Predict only single keys sent to the host. Keyboard suggestions stay local.',
  '使用系统浏览器或其他应用打开': 'Open in the system browser or another app',
  '本机离线（中文）': 'On device (Chinese, offline)',
  '使用鸿蒙系统 CoreSpeechKit，无需联网和电脑模型': 'Use HarmonyOS CoreSpeechKit without a network or computer model.',
  '当前设备不支持系统离线语音识别': 'Offline recognition is unavailable on this device.',
  '优先使用本机离线识别，不可用时回退到电脑': 'Use offline recognition when available, otherwise use the computer.',
  '当前设备不支持系统离线识别，将使用电脑端': 'Offline recognition is unavailable. The computer will transcribe.',
  '录音上传至当前电脑，使用电脑配置的语音模型': 'Send audio to the connected computer for transcription.',
  '启用桌面语音转写': 'Enable desktop transcription',
  '刷新桌面语音模型': 'Refresh desktop models',
  '已下载到电脑': 'Downloaded',
  '未下载': 'Not downloaded',
  '已选': 'Selected',
  '选择': 'Select',
  '下载': 'Download',
  '云端模型': 'Cloud model',
  '开源许可证': 'Open source licenses',
  '查看鸿蒙版发布页': 'HarmonyOS releases',
  '发布页提供未签名的 HAP，需签名后安装。': 'Sign the HAP from the release page before installing it.',
  '暂时无法检查更新，可前往发布页查看。': 'Could not check for updates. Visit the release page.'
}

export function buildSettingsLabels(source, output) {
  const locales = join(source, 'mobile/src/i18n/locales')
  const read = file => JSON.parse(readFileSync(join(locales, file), 'utf8'))
  const zh = read('zh.json')
  const en = read('en.json')
  const value = (tree, path) => path.split('.').reduce((at, key) => at?.[key], tree)
  function add(group, path) {
    for (const [key, title] of Object.entries(group)) {
      if (typeof title === 'object') add(title, path + '.' + key)
      else if (typeof title === 'string' && !title.includes('{{')) labels[title] ??= path + '.' + key
    }
  }
  for (const path of ['common', 'settings', 'home.tabs', 'home.emptyState', 'app.terminalSettings', 'app.pairScan',
    'session.terminalLayoutSheet', 'notifications.notificationDeliverySection', 'diagnostics.troubleshootView', 'diagnostics.troubleshootCommonIssues',
    'hostScreen.hostListActionSheetActions', 'components.desktopLinkPairing', 'connection.connectionHealth']) {
    add(value(zh, path), path)
  }
  mkdirSync(output, { recursive: true })
  for (const file of readdirSync(locales).filter(name => name.endsWith('.json') && name !== 'zh.json')) {
    const locale = read(file)
    const entries = Object.entries(labels).map(([title, key]) => {
      const translated = value(locale, key) ?? value(en, key)
      if (typeof translated !== 'string' || translated.includes('{{')) throw new Error('Invalid setting label: ' + key)
      return [title, translated]
    })
    const templates = {}
    for (const path of ['diagnostics.troubleshootCommonIssues.firewallIssue', 'diagnostics.troubleshootCommonIssues.linuxFirewall',
      'diagnostics.troubleshootView.problems_one', 'diagnostics.troubleshootView.problems_other', 'home.hostCard.workspaceCount_one', 'home.hostCard.workspaceCount_other',
      'home.hostCard.activeCount', 'settings.appearance.language.systemWithCurrent']) {
      templates[path.split('.').at(-1)] = value(locale, path) ?? value(en, path)
    }
    writeFileSync(join(output, file), JSON.stringify({ ...harmony, ...Object.fromEntries(entries), ...templates }))
  }
}
