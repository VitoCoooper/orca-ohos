import { showOrcaAlertDialog } from '../theme/OrcaAlertDialog'
import { image } from '@kit.ImageKit'
import { BrowserCertificate, BrowserDialog, BrowserFeatures, BrowserPrompt, BrowserSession, BrowserZoom, DesktopConnection,
  SessionTab, WorkspaceRow } from '../orca/mobile'

@Component
export struct OrcaBrowser {
  @Prop desktop?: DesktopConnection = undefined
  @Prop workspace?: WorkspaceRow = undefined
  @Prop @Watch('setup') tab?: SessionTab = undefined
  @Prop @Watch('setup') foreground: boolean = true
  @Prop @Watch('focusNewAddress') focusAddress: boolean = false
  @Prop color: string = '#F0F0F0'
  @Prop muted: string = '#A3A3A3'
  @Prop surface: string = '#1E1E1E'
  onExternal: (url: string) => void = () => {}
  onAddressFocus: () => void = () => {}
  @State private pixels?: image.PixelMap = undefined
  @State private dialog?: BrowserDialog = undefined
  @State private dialogText: string = ''
  @State private pagePrompt?: BrowserPrompt = undefined
  @State private username: string = ''
  @State private password: string = ''
  @State private features?: BrowserFeatures = undefined
  @State private zoom: BrowserZoom = { scale: 1, offsetX: 0, offsetY: 0 }
  @State private address: string = ''
  @State private addressEdit: boolean = false
  @State private pageText: string = ''
  @State private typing: boolean = false
  @State private viewMode: string = 'web'
  @State private busy: boolean = false
  @State private streamNotice: string = ''
  @State private commandNotice: string = ''
  @State private downloadNotice: string = ''
  private browser?: BrowserSession
  private paneWidth: number = 0
  private paneHeight: number = 0
  private measured: string = ''
  private generation: number = 0
  private resizeTimer: number = -1
  private currentUrl: string = ''
  private addressFocusTimer: number = -1
  private panX: number = 0
  private panY: number = 0
  private downloadTimer: number = -1

  aboutToDisappear(): void {
    clearTimeout(this.resizeTimer)
    clearTimeout(this.downloadTimer)
    this.close()
  }

  private close(): void {
    this.generation += 1
    this.measured = ''
    this.pixels = undefined
    this.dialog = undefined
    this.updatePrompt(null)
    this.browser?.dispose()
    this.browser = undefined
    this.features = undefined
    this.zoom = { scale: 1, offsetX: 0, offsetY: 0 }
    this.busy = false
  }

  private setup(): void {
    clearTimeout(this.resizeTimer)
    if (!this.foreground) { this.close(); return }
    const tab = this.tab
    if (tab?.url && tab.url !== this.currentUrl) this.updateAddress(tab.url)
    if (!tab?.browserPageId || this.paneWidth < 1 || this.paneHeight < 1) return
    const measured = `${tab.browserPageId}:${this.paneWidth}:${this.paneHeight}:${this.viewMode}`
    if (this.measured === measured) return
    // Dock and keyboard movement generate a series of sizes. Keep the desktop viewport while typing.
    if (this.browser && (this.addressEdit || this.typing || this.dialog?.kind === 'prompt' || this.pagePrompt?.kind === 'http-auth')) return
    this.close()
    const generation = this.generation
    const context = this.getUIContext()
    const density = context.vp2px(100) / 100
    this.streamNotice = ''
    this.commandNotice = ''
    try {
      const row = this.workspace
      if (!row || !this.desktop) return
      this.browser = this.desktop.browser(row, tab, this.paneWidth, this.paneHeight, density, this.viewMode, {
        frame: (pixels: image.PixelMap) => { if (generation === this.generation) this.pixels = pixels },
        page: (url: string) => { if (generation === this.generation) this.updateAddress(url) },
        dialog: (dialog: BrowserDialog | null) => {
          if (generation !== this.generation) return
          if (dialog && (!this.dialog || dialog.message !== this.dialog.message || dialog.kind !== this.dialog.kind)) {
            this.dialogText = dialog.value
          }
          this.dialog = dialog ?? undefined
        },
        prompt: (value: BrowserPrompt | null) => { if (generation === this.generation) this.updatePrompt(value) },
        status: (notice: string) => { if (generation === this.generation) this.showDownload(notice) },
        features: (value: BrowserFeatures) => { if (generation === this.generation) this.features = value },
        zoom: (value: BrowserZoom) => { if (generation === this.generation) this.zoom = value },
        error: (notice: string) => { if (generation === this.generation) this.streamNotice = notice }
      })
      this.measured = measured
    } catch (error) { this.streamNotice = (error as Error).message }
  }

  private updateAddress(url: string): void {
    if (url !== this.currentUrl) this.browser?.resetZoom()
    this.currentUrl = url
    if (!this.addressEdit) this.address = url === 'about:blank' ? '' : url
  }

  private focusNewAddress(): void {
    clearTimeout(this.addressFocusTimer)
    if (!this.focusAddress || !this.foreground) return
    this.addressFocusTimer = setTimeout(() => {
      if (!this.focusAddress || !this.foreground) return
      if (focusControl.requestFocus('orca-browser-address')) this.onAddressFocus()
    }, 400)
  }

  private updatePrompt(value: BrowserPrompt | null): void {
    if (value?.requestId === this.pagePrompt?.requestId) return
    this.username = ''
    this.password = ''
    this.pagePrompt = value ?? undefined
  }

  private showDownload(notice: string): void {
    clearTimeout(this.downloadTimer)
    this.downloadNotice = notice
    this.downloadTimer = setTimeout(() => { this.downloadNotice = '' }, 10000)
  }

  private async respond(allow: boolean): Promise<void> {
    const prompt = this.pagePrompt
    const browser = this.browser
    if (!prompt || !browser || this.busy || (allow && !prompt.canAllow)) return
    const generation = this.generation
    this.commandNotice = ''
    this.busy = true
    try { await browser.respond(prompt.requestId, allow, this.username, this.password) }
    catch (error) { if (generation === this.generation) this.commandNotice = (error as Error).message }
    finally { if (generation === this.generation) this.busy = false }
  }

  private confirmCertificate(failure: BrowserCertificate): void {
    const generation = this.generation
    const browser = this.browser
    if (!browser || !this.features?.certificateTrust || !failure.canProceed || failure.browserPageId !== this.tab?.browserPageId) return
    showOrcaAlertDialog(this.getUIContext(), { message: `证书未通过验证。继续打开 ${failure.origin}？`,
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: '继续打开', action: () => {
        if (this.generation !== generation || this.tab?.certificate?.challengeId !== failure.challengeId || this.busy) return
        this.busy = true
        this.commandNotice = ''
        browser.certificate(failure.challengeId).catch((error: Error) => {
          if (this.generation === generation) this.commandNotice = error.message
        }).finally(() => { if (this.generation === generation) this.busy = false })
      } } })
  }

  private async command(action: string): Promise<void> {
    const browser = this.browser
    if (!browser || this.busy || !this.foreground) return
    const generation = this.generation
    this.busy = true
    this.commandNotice = ''
    try {
      switch (action) {
        case 'open':
          await browser.navigate(this.address)
          if (generation !== this.generation) return
          this.addressEdit = false
          this.address = this.currentUrl
          break
        case 'back': await browser.back(); break
        case 'forward': await browser.forward(); break
        case 'reload': await browser.reload(); break
        case 'hard-reload': await browser.reload(true); break
        case 'stop': await browser.stop(); break
        case 'insert': {
          const text = this.pageText
          if (!text) break
          await browser.insert(text)
          if (generation === this.generation && text === this.pageText) this.pageText = ''
          break
        }
        case 'accept': await browser.answer(true, this.dialogText); break
        case 'dismiss': await browser.answer(false, ''); break
        default: await browser.key(action)
      }
    } catch (error) {
      if (generation === this.generation) this.commandNotice = (error as Error).message || '桌面浏览器未确认操作。'
    } finally {
      if (generation === this.generation) this.busy = false
    }
  }

  private tap(event: GestureEvent, button: string): void {
    const finger = event.fingerList[0]
    if (!finger || !this.browser || !this.pixels || this.dialog || this.pagePrompt || this.tab?.certificate || !this.foreground) return
    const generation = this.generation
    this.browser.tap(finger.localX, finger.localY, button).catch((error: Error) => {
      if (generation === this.generation) this.commandNotice = error.message
    })
  }

  private pinchImage(event: GestureEvent, start: boolean): void {
    const a = event.fingerList[0]
    const b = event.fingerList[1]
    if (a && b && this.foreground && !this.dialog && !this.pagePrompt && !this.tab?.certificate) {
      this.browser?.pinch(a.localX, a.localY, b.localX, b.localY, start)
    }
  }

  @Builder
  tool(label: string, action: () => void, enabled: boolean = true) {
    Button(label).height(36).fontSize(13).backgroundColor(this.surface).fontColor(this.color)
      .enabled(enabled).onClick(action)
  }

  @Builder
  promptView(prompt: BrowserPrompt) {
    Column({ space: 8 }) {
      if (prompt.origin) Text(prompt.origin).fontColor(this.muted).maxLines(2)
      Text(prompt.message).fontColor(this.color)
      if (prompt.kind === 'http-auth') {
        TextInput({ text: this.username, placeholder: '用户名' }).fontColor(this.color).enabled(!this.busy)
          .onChange((value: string) => this.username = value)
        TextInput({ text: this.password, placeholder: '密码' }).type(InputType.Password).fontColor(this.color).enabled(!this.busy)
          .onChange((value: string) => this.password = value)
      }
      Row({ space: 8 }) {
        this.tool(prompt.kind === 'site-permission' ? '阻止' : '取消', () => this.respond(false), !this.busy)
        if (prompt.canAllow) Button(prompt.kind === 'http-auth' ? '登录' : prompt.kind === 'external-app' ? '打开' : '允许')
          .enabled(!this.busy).onClick(() => this.respond(true))
      }
    }.padding(16).width('90%').backgroundColor(this.surface).borderRadius(14)
  }

  build() {
    Column({ space: 6 }) {
      Stack() {
        if (this.pixels) {
          Image(this.pixels).width('100%').height('100%').objectFit(ImageFit.Contain)
            .scale({ x: this.zoom.scale, y: this.zoom.scale }).translate({ x: this.zoom.offsetX, y: this.zoom.offsetY })
            .accessibilityText('桌面浏览器画面')
        } else if (!this.streamNotice) {
          LoadingProgress().width(30).height(30)
        }
        if (this.dialog) {
          Column({ space: 8 }) {
            if (this.dialog.origin) Text(this.dialog.origin).fontColor(this.muted).maxLines(2)
            Text(this.dialog.message).fontColor(this.color)
            if (this.dialog.kind === 'prompt') {
              TextInput({ text: this.dialogText }).fontColor(this.color)
                .onChange((value: string) => { this.dialogText = value })
            }
            Row({ space: 8 }) {
              if (this.dialog.kind !== 'alert') this.tool('取消', () => this.command('dismiss'), !this.busy)
              Button('确认').enabled(!this.busy).onClick(() => this.command('accept'))
            }
          }.padding(16).width('90%').backgroundColor(this.surface).borderRadius(14)
        } else if (this.pagePrompt) {
          this.promptView(this.pagePrompt)
        } else if (this.tab?.certificate) {
          Column({ space: 8 }) {
            Text('证书未通过验证').fontSize(16).fontColor(this.color)
            Text(this.tab.certificate.origin).fontColor(this.color)
            Text(this.tab.certificate.error).fontSize(13).fontColor(this.muted)
            if (this.tab.certificate.canProceed && this.features?.certificateTrust) {
              this.tool('继续打开…', () => { if (this.tab?.certificate) this.confirmCertificate(this.tab.certificate) }, !this.busy)
            }
          }.padding(16).width('90%').backgroundColor(this.surface).borderRadius(14)
        } else if (this.tab?.loadError) {
          Column({ space: 8 }) {
            Text(this.tab.loadError).fontColor(this.color).maxLines(4)
            this.tool('重试', () => this.command('reload'), !this.busy)
          }.padding(16).width('90%').backgroundColor(this.surface).borderRadius(14)
        }
      }.width('100%').layoutWeight(1).clip(true).backgroundColor('#141414')
        .onAreaChange((_previous: Area, area: Area) => {
          this.paneWidth = Math.round(Number(area.width))
          this.paneHeight = Math.round(Number(area.height))
          this.browser?.viewport(this.paneWidth, this.paneHeight)
          clearTimeout(this.resizeTimer)
          this.resizeTimer = setTimeout(() => this.setup(), 220)
        })
        .gesture(GestureGroup(GestureMode.Exclusive,
          PinchGesture({ fingers: 2 }).onActionStart((event: GestureEvent) => this.pinchImage(event, true))
            .onActionUpdate((event: GestureEvent) => this.pinchImage(event, false)),
          PanGesture().onActionStart(() => { this.panX = 0; this.panY = 0 })
            .onActionUpdate((event: GestureEvent) => {
              const finger = event.fingerList[0]
              if (finger && this.browser && !this.dialog && !this.pagePrompt && !this.tab?.certificate && this.foreground) {
                this.browser.scroll(finger.localX, finger.localY, event.offsetX - this.panX, event.offsetY - this.panY)
              }
              this.panX = event.offsetX
              this.panY = event.offsetY
            }),
          LongPressGesture().onAction((event: GestureEvent) => this.tap(event, 'right')),
          TapGesture().onAction((event: GestureEvent) => this.tap(event, 'left'))
        ))
      if (this.streamNotice) {
        Row({ space: 8 }) {
          Text(this.streamNotice).fontColor(this.muted).fontSize(13).layoutWeight(1)
          this.tool('重接画面', () => { this.close(); this.setup() })
        }.padding({ left: 8, right: 8 }).width('100%')
      }
      if (this.commandNotice) Text(this.commandNotice).fontColor(this.muted).fontSize(13).padding(8)
      if (this.downloadNotice) Text(this.downloadNotice).fontColor(this.color).fontSize(13).padding(8)
      if (this.typing) {
        Row({ space: 6 }) {
          TextInput({ text: this.pageText, placeholder: '向网页输入文字' }).fontColor(this.color)
            .backgroundColor(this.surface).layoutWeight(1).onChange((value: string) => this.pageText = value)
            .onSubmit(() => this.command('insert'))
          this.tool('键入', () => this.command('insert'), !this.busy)
          this.tool('回车', () => this.command('Enter'), !this.busy)
          this.tool('键盘', () => { this.typing = false; this.setup() })
        }.padding({ left: 8, right: 8 }).width('100%')
      }
      Row({ space: 6 }) {
        TextInput({ text: this.address, placeholder: '搜索或输入地址' }).type(InputType.URL)
          .id('orca-browser-address').onAppear(() => this.focusNewAddress())
          .onDisAppear(() => clearTimeout(this.addressFocusTimer))
          .fontColor(this.color).backgroundColor(this.surface).layoutWeight(1).enterKeyType(EnterKeyType.Go)
          .onChange((value: string) => { this.addressEdit = true; this.address = value })
          .onSubmit(() => this.command('open'))
        this.tool('前往', () => this.command('open'), !this.busy)
      }.padding({ left: 8, right: 8 }).width('100%')
      Scroll() {
        Row({ space: 6 }) {
          this.tool('上一页', () => this.command('back'), !this.busy)
          this.tool('下一页', () => this.command('forward'), !this.busy)
          this.tool(this.tab?.loading && this.features?.stop ? '停止' : '刷新',
            () => this.command(this.tab?.loading && this.features?.stop ? 'stop' : 'reload'), !this.busy)
          if (this.features?.hardReload) this.tool('强制刷新', () => this.command('hard-reload'), !this.busy)
          if (this.zoom.scale > 1) this.tool('还原缩放', () => this.browser?.resetZoom())
          this.tool('键盘', () => { this.typing = !this.typing; this.setup() })
          this.tool(this.viewMode === 'mobile' ? '桌面网站' : '移动网站', () => {
            this.viewMode = this.viewMode === 'mobile' ? 'web' : 'mobile'
            this.addressEdit = false
            this.typing = false
            this.setup()
          }, !this.dialog && !this.pagePrompt)
          this.tool('手机浏览器', () => this.onExternal(this.currentUrl))
        }.padding({ left: 8, right: 8, bottom: 6 })
      }.width('100%').scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off)
    }.width('100%').layoutWeight(1)
  }
}
