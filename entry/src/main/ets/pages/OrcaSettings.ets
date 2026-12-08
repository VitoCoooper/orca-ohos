import { OrcaTerminalKeys } from './OrcaTerminalKeys'
import { MobileSettings, VoiceModel, VoiceSetup } from '../orca/mobile'
import { ORCA_DARK_THEME, OrcaTheme } from '../theme/OrcaTheme'

interface ChoiceOption {
  value: string
  label: string
}

@Component
export struct OrcaSettings {
  @Prop settings?: MobileSettings = undefined
  @Prop fit: string = ''
  @Prop theme: OrcaTheme = ORCA_DARK_THEME
  @Prop voice?: VoiceSetup = undefined
  @Prop voiceBusy: boolean = false
  @Prop log: string = ''
  @Prop connection: string = ''
  @Prop version: string = ''
  @Prop hasDesktop: boolean = false
  @Prop section: string = ''
  onSelectSection: (section: string) => void = () => {}
  onChange: (key: string, value: string) => void = () => {}
  onSaveTerminalKeys: (value: string) => Promise<boolean> = async () => false
  onDesktopEdit: () => void = () => {}
  onReconnect: () => void = () => {}
  onFit: (value: string) => void = () => {}
  onVoiceLoad: () => void = () => {}
  onVoiceModel: (action: string, model: string) => void = () => {}
  onReadLog: () => void = () => {}
  onLink: (url: string) => void = () => {}

  private appearanceLabel(): string {
    switch (this.settings?.appearance) {
      case 'light': return '浅色'
      case 'dark': return '深色'
      default: return '跟随系统'
    }
  }

  private browserLabel(): string {
    switch (this.settings?.browser) {
      case 'orca-browser': return 'Orca 浏览器'
      case 'phone-browser': return '手机浏览器'
      default: return '每次询问'
    }
  }

  @Builder
  private sectionTitle(title: string, first: boolean = false) {
    Text(title)
      .fontSize(13)
      .fontWeight(FontWeight.Medium)
      .fontColor(this.theme.textSecondary)
      .width('100%')
      .padding({ left: 12, right: 12, top: first ? 4 : 18, bottom: 8 })
  }

  @Builder
  private menuRow(icon: Resource, label: string, value: string, divider: boolean, action: () => void, external: boolean = false) {
    Column() {
      Row({ space: 12 }) {
        SymbolGlyph(icon)
          .fontSize(20)
          .fontColor([this.theme.textSecondary])
          .width(24)
        Text(label)
          .fontSize(16)
          .fontColor(this.theme.textPrimary)
          .layoutWeight(1)
        if (value) {
          Text(value)
            .fontSize(14)
            .fontColor(this.theme.textMuted)
            .maxLines(1)
        }
        SymbolGlyph(external ? $r('sys.symbol.link') : $r('sys.symbol.chevron_right'))
          .fontSize(14)
          .fontColor([this.theme.textMuted])
      }
      .width('100%')
      .height(50)
      .padding({ left: 16, right: 14 })
      .alignItems(VerticalAlign.Center)
      .stateStyles({
        pressed: { .backgroundColor(this.theme.bgRaised) },
        normal: { .backgroundColor(Color.Transparent) }
      })
      .onClick(action)

      if (divider) {
        Divider().strokeWidth(0.5).color(this.theme.borderSubtle).margin({ left: 52 })
      }
    }
  }

  @Builder
  private radioGroup(key: string, options: ChoiceOption[], selected: string) {
    Column() {
      ForEach(options, (option: ChoiceOption, index: number) => {
        Column() {
          Row() {
            Text(option.label)
              .fontSize(15)
              .fontColor(this.theme.textPrimary)
              .layoutWeight(1)
            if (option.value === selected) {
              SymbolGlyph($r('sys.symbol.checkmark'))
                .fontSize(18)
                .fontColor([this.theme.accentBlue])
            }
          }
          .width('100%')
          .height(48)
          .padding({ left: 16, right: 16 })
          .alignItems(VerticalAlign.Center)
          .stateStyles({
            pressed: { .backgroundColor(this.theme.bgRaised) },
            normal: { .backgroundColor(Color.Transparent) }
          })
          .onClick(() => {
            if (key === 'fit') this.onFit(option.value)
            else this.onChange(key, option.value)
          })

          if (index < options.length - 1) {
            Divider().strokeWidth(0.5).color(this.theme.borderSubtle).margin({ left: 16 })
          }
        }
      }, (option: ChoiceOption) => `${option.value}:${option.value === selected}`)
    }
    .width('100%')
    .backgroundColor(this.theme.sheetGroup)
    .borderRadius(16)
    .clip(true)
  }

  @Builder
  private toggleRow(label: string, key: string, value: boolean, divider: boolean) {
    Column() {
      Row({ space: 12 }) {
        Text(label)
          .fontSize(15)
          .fontColor(this.theme.textPrimary)
          .layoutWeight(1)
        Toggle({ type: ToggleType.Switch, isOn: value })
          .selectedColor(this.theme.accentBlue)
          .onChange((next: boolean) => this.onChange(key, String(next)))
      }
      .width('100%')
      .height(50)
      .padding({ left: 16, right: 14 })
      .alignItems(VerticalAlign.Center)

      if (divider) {
        Divider().strokeWidth(0.5).color(this.theme.borderSubtle).margin({ left: 16 })
      }
    }
  }

  @Builder
  private sliderCard(label: string, key: string, min: number, max: number, value: number) {
    Column({ space: 6 }) {
      Row() {
        Text(label).fontSize(15).fontColor(this.theme.textPrimary).layoutWeight(1)
        Text(`${value} px`).fontSize(14).fontColor(this.theme.textSecondary)
      }.width('100%')
      Slider({ min, max, value, step: 1 })
        .selectedColor(this.theme.accentBlue)
        .trackColor(this.theme.bgRaised)
        .onChange((next: number, mode: SliderChangeMode) => {
          if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) this.onChange(key, String(next))
        })
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 12, bottom: 10 })
    .backgroundColor(this.theme.sheetGroup)
    .borderRadius(16)
  }

  @Builder
  private actionPill(label: string, primary: boolean, enabled: boolean, action: () => void) {
    Row() {
      Text(label)
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor(primary ? this.theme.primaryButtonFg : this.theme.textPrimary)
    }
    .height(40)
    .padding({ left: 16, right: 16 })
    .borderRadius(10)
    .backgroundColor(primary ? this.theme.primaryButtonBg : this.theme.bgRaised)
    .opacity(enabled ? 1 : 0.45)
    .justifyContent(FlexAlign.Center)
    .enabled(enabled)
    .onClick(action)
  }

  @Builder
  private rootMenu() {
    Column({ space: 16 }) {
      Column() {
        this.menuRow($r('sys.symbol.sun_max'), '外观', this.appearanceLabel(), true, () => this.onSelectSection('appearance'))
        this.menuRow($r('sys.symbol.bell'), '通知', this.settings?.notifications ? '已开启' : '未开启', true, () => this.onSelectSection('notifications'))
        this.menuRow($r('sys.symbol.mic'), '语音', '', false, () => this.onSelectSection('voice'))
      }
      .width('100%')
      .backgroundColor(this.theme.sheetGroup)
      .borderRadius(16)
      .clip(true)

      Column() {
        this.menuRow($r('sys.symbol.code_square'), '终端', this.settings ? `${this.settings.terminalSize}px` : '', true, () => this.onSelectSection('terminal'))
        this.menuRow($r('sys.symbol.message'), '聊天', this.settings ? `${this.settings.chat.size}px` : '', true, () => this.onSelectSection('chat'))
        this.menuRow($r('sys.symbol.desktop_site'), '浏览器', this.browserLabel(), false, () => this.onSelectSection('browser'))
      }
      .width('100%')
      .backgroundColor(this.theme.sheetGroup)
      .borderRadius(16)
      .clip(true)

      Column() {
        this.menuRow($r('sys.symbol.wrench_and_screwdriver'), '连接诊断', '', true, () => this.onSelectSection('troubleshoot'))
        this.menuRow($r('sys.symbol.info_circle'), '关于', this.version ? `v${this.version}` : '', true, () => this.onSelectSection('about'))
        this.menuRow($r('sys.symbol.info_shield'), '桌面 Orca 隐私政策', '', true, () => this.onLink('https://orca.dev/privacy'), true)
        this.menuRow($r('sys.symbol.questionmark_circle'), '支持', '', false, () => this.onLink('https://github.com/stablyai/orca/issues'), true)
      }
      .width('100%')
      .backgroundColor(this.theme.sheetGroup)
      .borderRadius(16)
      .clip(true)
    }
    .width('100%')
  }

  @Builder
  private appearanceView() {
    if (this.settings) {
      Column() {
        this.sectionTitle('主题', true)
        this.radioGroup('appearance', [
          { value: 'system', label: '跟随系统' },
          { value: 'light', label: '浅色' },
          { value: 'dark', label: '深色' }
        ], this.settings.appearance)

        this.sectionTitle('用量百分比')
        this.radioGroup('usageDisplay', [
          { value: 'used', label: '已用' },
          { value: 'remaining', label: '剩余' }
        ], this.settings.usageDisplay)

        this.sectionTitle('工作区语言')
        this.radioGroup('language', [
          { value: 'system', label: '跟随系统' },
          { value: 'zh', label: '简体中文' },
          { value: 'zh-Hant', label: '繁體中文' },
          { value: 'en', label: 'English' },
          { value: 'ja', label: '日本語' },
          { value: 'ko', label: '한국어' }
        ], this.settings.language)
      }.width('100%')
    }
  }

  @Builder
  private terminalView() {
    if (this.settings) {
      Column() {
        this.sectionTitle('字号', true)
        this.sliderCard('终端字号', 'terminalSize', 8, 26, this.settings.terminalSize)

        this.sectionTitle('字体')
        this.radioGroup('terminal-font', [
          { value: 'system', label: '系统等宽' },
          { value: 'menlo', label: 'Menlo' },
          { value: 'courier-new', label: 'Courier New' },
          { value: 'jetbrains-mono', label: 'JetBrains Mono' },
          { value: 'fira-code', label: 'Fira Code' },
          { value: 'geist-mono', label: 'Geist Mono' }
        ], this.settings.terminalFont.font)

        this.sectionTitle('字重')
        this.radioGroup('terminal-weight', [
          { value: '300', label: '轻' },
          { value: '400', label: '正常' },
          { value: '500', label: '中等' }
        ], String(this.settings.terminalFont.weight))

        this.sectionTitle('行高')
        this.radioGroup('terminal-lineHeight', [
          { value: '1', label: '紧凑' },
          { value: '1.15', label: '正常' },
          { value: '1.3', label: '宽松' }
        ], String(this.settings.terminalFont.lineHeight))

        this.sectionTitle('分屏布局')
        this.radioGroup('terminalSplit', [
          { value: 'auto', label: '自动' },
          { value: 'side-by-side', label: '左右分屏' },
          { value: 'stacked', label: '上下分屏' }
        ], this.settings.split)

        this.sectionTitle('快捷键')
        Column() {
          this.menuRow($r('sys.symbol.keyboard'), '终端快捷键', '', false, () => this.onSelectSection('terminal-keys'))
        }.width('100%').backgroundColor(this.theme.sheetGroup).borderRadius(16).clip(true)

        if (this.fit) {
          this.sectionTitle('恢复桌面终端尺寸')
          this.radioGroup('fit', [
            { value: 'none', label: '保留手机尺寸' },
            { value: '60000', label: '1 分钟后恢复' },
            { value: '300000', label: '5 分钟后恢复' },
            { value: '1800000', label: '30 分钟后恢复' }
          ], this.fit)
        }
      }.width('100%')
    }
  }

  @Builder
  private chatView() {
    if (this.settings) {
      Column() {
        this.sectionTitle('字号', true)
        this.sliderCard('聊天字号', 'chat-size', 11, 24, this.settings.chat.size)

        this.sectionTitle('字体')
        this.radioGroup('chat-font', [
          { value: 'system', label: '系统默认' },
          { value: 'serif', label: '衬线' },
          { value: 'mono', label: '等宽' }
        ], this.settings.chat.font)

        this.sectionTitle('行距')
        this.radioGroup('chat-lineSpacing', [
          { value: 'compact', label: '紧凑' },
          { value: 'default', label: '正常' },
          { value: 'relaxed', label: '宽松' }
        ], this.settings.chat.lineSpacing)

        this.sectionTitle('默认视图')
        Column() {
          this.toggleRow('用聊天视图打开 Agent 会话', 'defaultSessionView', this.settings.defaultSessionView === 'chat', false)
        }.width('100%').backgroundColor(this.theme.sheetGroup).borderRadius(12)
        Text('长按标签，可单独切换视图。').fontSize(12).fontColor(this.theme.textMuted)
          .width('100%').padding({ left: 16, top: 8 })
      }.width('100%')
    }
  }

  @Builder
  private browserView() {
    if (this.settings) {
      Column() {
        this.sectionTitle('打开链接方式', true)
        this.radioGroup('browser', [
          { value: 'ask', label: '每次询问' },
          { value: 'orca-browser', label: 'Orca 桌面浏览器' },
          { value: 'phone-browser', label: '手机系统浏览器' }
        ], this.settings.browser)
      }.width('100%')
    }
  }

  @Builder
  private notificationsView() {
    if (this.settings) {
      Column() {
        this.sectionTitle('桌面事件通知', true)
        Column() {
          this.toggleRow('桌面连接期间通知', 'notifications', this.settings.notifications, true)
          this.toggleRow('仅在离开桌面时通知', 'onlyWhenDesktopAway', this.settings.delivery.onlyWhenDesktopAway, true)
          this.toggleRow('仅在 Agent 需要回复时通知', 'onlyWhenAgentNeedsInput', this.settings.delivery.onlyWhenAgentNeedsInput, true)
          this.toggleRow('正在查看时静音', 'suppressWhileViewing', this.settings.delivery.suppressWhileViewing, true)
          this.toggleRow('通知声音', 'sound', this.settings.delivery.sound, false)
        }
        .width('100%')
        .backgroundColor(this.theme.sheetGroup)
        .borderRadius(16)
        .clip(true)
      }.width('100%')
    }
  }

  @Builder
  private voiceView() {
    Column({ space: 12 }) {
      if (this.hasDesktop) {
        if (this.voice) {
          Column() {
            this.toggleRow('启用桌面语音转写', 'voiceEnabled', this.voice.enabled === true, false)
          }
          .width('100%')
          .backgroundColor(this.theme.sheetGroup)
          .borderRadius(16)

          this.sectionTitle('桌面转写模型')
          Column() {
            ForEach(this.voice.models, (model: VoiceModel, index: number) => {
              Column() {
                Row({ space: 10 }) {
                  Text(model.label || model.id).fontSize(15).fontColor(this.theme.textPrimary).layoutWeight(1)
                  if (model.status === 'ready') {
                    this.actionPill(
                      this.voice?.selectedModelId === model.id ? '已选' : '选择',
                      this.voice?.selectedModelId === model.id,
                      !this.voiceBusy,
                      () => this.onVoiceModel('select', model.id)
                    )
                    if (model.provider === 'local' && this.voice?.selectedModelId !== model.id) {
                      this.actionPill('删除', false, !this.voiceBusy, () => this.onVoiceModel('delete', model.id))
                    }
                  } else if (model.provider === 'local') {
                    this.actionPill(
                      model.status === 'downloading' || model.status === 'extracting' ? '下载中' : '下载',
                      false,
                      !this.voiceBusy && model.status !== 'downloading' && model.status !== 'extracting',
                      () => this.onVoiceModel('download', model.id)
                    )
                  }
                }
                .width('100%')
                .padding({ left: 16, right: 14, top: 10, bottom: 10 })
                .alignItems(VerticalAlign.Center)

                if (index < (this.voice?.models.length ?? 0) - 1) {
                  Divider().strokeWidth(0.5).color(this.theme.borderSubtle).margin({ left: 16 })
                }
              }
            }, (model: VoiceModel) => `${model.id}:${model.status}`)
          }
          .width('100%')
          .backgroundColor(this.theme.sheetGroup)
          .borderRadius(16)
          .clip(true)
        }
        this.actionPill(this.voiceBusy ? '正在同步…' : '刷新桌面语音模型', true, !this.voiceBusy, () => this.onVoiceLoad())
      } else {
        Text('请先连接一台电脑，即可在手机上配置桌面语音转写模型。')
          .fontSize(14)
          .lineHeight(20)
          .fontColor(this.theme.textSecondary)
          .padding(16)
          .width('100%')
          .backgroundColor(this.theme.sheetGroup)
          .borderRadius(16)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  private troubleshootView() {
    Column({ space: 12 }) {
      if (this.hasDesktop) {
        Column({ space: 10 }) {
          Row() {
            Text('当前连接状态').fontSize(15).fontColor(this.theme.textSecondary).layoutWeight(1)
            Text(this.connection || '未连接').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.theme.textPrimary)
          }.width('100%')
          Row({ space: 8 }) {
            this.actionPill('重新连接', true, true, () => this.onReconnect())
            this.actionPill('编辑电脑', false, true, () => this.onDesktopEdit())
            this.actionPill('读取日志', false, true, () => this.onReadLog())
          }.width('100%')
        }
        .width('100%')
        .padding(16)
        .backgroundColor(this.theme.sheetGroup)
        .borderRadius(16)
      } else {
        Column({ space: 10 }) {
          Text('连接电脑后可查看实时链路状态并手动重连。')
            .fontSize(14)
            .fontColor(this.theme.textSecondary)
          this.actionPill('读取最近日志', false, true, () => this.onReadLog())
        }
        .width('100%')
        .padding(16)
        .backgroundColor(this.theme.sheetGroup)
        .borderRadius(16)
        .alignItems(HorizontalAlign.Start)
      }
      if (this.log) {
        Text(this.log)
          .fontColor(this.theme.textSecondary)
          .fontSize(12)
          .fontFamily('monospace')
          .copyOption(CopyOptions.LocalDevice)
          .width('100%')
          .padding(14)
          .backgroundColor(this.theme.sheetGroup)
          .borderRadius(16)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  private aboutView() {
    Column({ space: 16 }) {
      Column({ space: 6 }) {
        Text('Orca for HarmonyOS')
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.theme.textPrimary)
        Text(`非官方预览版 · 参考 Orca Android v${this.version || '1.4.281'}`)
          .fontSize(14)
          .fontColor(this.theme.textSecondary)
      }
      .width('100%')
      .padding(18)
      .backgroundColor(this.theme.sheetGroup)
      .borderRadius(16)
      .alignItems(HorizontalAlign.Start)

      Column() {
        this.menuRow($r('sys.symbol.code'), '官方源码 (MIT)', '', true, () => this.onLink('https://github.com/stablyai/orca/tree/v1.4.281'), true)
        this.menuRow($r('sys.symbol.info_shield'), '桌面 Orca 隐私政策', '', false, () => this.onLink('https://orca.dev/privacy'), true)
      }
      .width('100%')
      .backgroundColor(this.theme.sheetGroup)
      .borderRadius(16)
      .clip(true)
    }
    .width('100%')
  }

  build() {
    Scroll() {
      Column() {
        if (!this.settings && this.section !== 'about' && this.section !== 'troubleshoot' && this.section !== 'voice') {
          Column() {
            LoadingProgress().width(28).height(28).color(this.theme.textSecondary)
          }.width('100%').padding(32).alignItems(HorizontalAlign.Center)
        } else if (!this.section) {
          this.rootMenu()
        } else if (this.section === 'appearance') {
          this.appearanceView()
        } else if (this.section === 'terminal') {
          this.terminalView()
        } else if (this.section === 'terminal-keys') {
          OrcaTerminalKeys({ keys: this.settings?.terminalKeys ?? [], smartRail: this.settings?.smartRail ?? false,
            theme: this.theme, save: this.onSaveTerminalKeys })
        } else if (this.section === 'chat') {
          this.chatView()
        } else if (this.section === 'browser') {
          this.browserView()
        } else if (this.section === 'notifications') {
          this.notificationsView()
        } else if (this.section === 'voice') {
          this.voiceView()
        } else if (this.section === 'troubleshoot') {
          this.troubleshootView()
        } else {
          this.aboutView()
        }
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 8, bottom: 32 })
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .layoutWeight(1)
    .align(Alignment.TopStart)
    .scrollBar(BarState.Off)
  }
}
