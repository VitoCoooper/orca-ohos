import { showOrcaAlertDialog } from '../theme/OrcaAlertDialog'
import { common } from '@kit.AbilityKit'
import { DesktopItem, McpApp, McpDiscoveredServer, McpHeader, McpInventory, McpLoginSession, McpLoginView, McpProblem, McpServer, McpSession, openDeviceLink } from '../orca/mobile'
import { ORCA_DARK_THEME, OrcaTheme, orcaIconTint } from '../theme/OrcaTheme'
import { OrcaButtonStyle, orcaButton } from '../theme/OrcaButtonStyle'

@Component
export struct OrcaMcp {
  session?: McpSession
  @Prop theme: OrcaTheme = ORCA_DARK_THEME
  @Prop @Watch('back') backRequest: number = 0
  onExit: () => void = () => {}
  @State private discovered: McpDiscoveredServer[] = []
  @State private restartable: number = 0
  @State private notice: string = ''
  @State private importError: string = ''
  @State private servers: McpServer[] = []
  @State private problems: McpProblem[] = []
  @State private checking: boolean = false
  @State private checkFailed: boolean = false
  @State private selected?: McpServer = undefined
  @State private details: DesktopItem[] = []
  @State private inventory?: McpInventory = undefined
  @State private adding: boolean = false
  @State private custom: boolean = false
  @State private apps: McpApp[] = []
  @State private appQuery: string = ''
  @State private appCategory: number = 0
  @State private app?: McpApp = undefined
  @State private appPlace: string = ''
  @State private appToken: string = ''
  @State private source: string = ''
  @State private preview: DesktopItem[] = []
  @State private headers: McpHeader[] = []
  @State private headersOpen: boolean = false
  @State private headerKey: string = ''
  @State private headerValue: string = ''
  @State private loginOpen: boolean = false
  @State private login?: McpLoginView = undefined
  @State private loginAddress: string = ''
  @State private loginBusy: boolean = false
  @State private loginError: string = ''
  private loginSession?: McpLoginSession
  @State private busy: boolean = false
  @State private error: string = ''
  private alive: boolean = false
  private checkedServers: string = ''

  aboutToAppear(): void { this.alive = true; this.load() }
  aboutToDisappear(): void { this.alive = false; this.closeLogin(); this.session?.dispose() }

  private back(): void {
    if (this.loginOpen) { this.closeLogin(); return }
    if (this.busy) return
    this.error = ''
    if (this.headersOpen) {
      this.headersOpen = false
      this.headerKey = ''
      this.headerValue = ''
      return
    }
    if (this.adding) {
      if (this.app || this.custom) {
        this.custom = false
        this.app = undefined
        this.appToken = ''
        this.source = ''
        this.preview = []
        this.headers = []
      } else this.adding = false
    } else if (this.selected) {
      this.selected = undefined
      this.details = []
    } else this.onExit()
  }

  private async load(): Promise<void> {
    if (!this.session || this.busy) return
    this.busy = true
    this.error = ''
    try {
      const rows = await this.session.list()
      if (!this.alive) return
      this.servers = rows
      const ids = rows.filter((row: McpServer) => !row.signIn).map((row: McpServer) => row.id).sort().join('\n')
      if (ids && ids !== this.checkedServers) this.checkServers(ids)
      if (!ids) { this.checkedServers = ''; this.problems = []; this.checkFailed = false }
      if (this.selected) this.selected = rows.find((row) => row.id === this.selected?.id)
      if (this.selected) await this.readDetails(this.selected.id)
      else await this.loadDiscovery()
      await this.loadRestartable()
    } catch (error) { if (this.alive) this.error = (error as Error).message }
    finally { if (this.alive) this.busy = false }
  }

  private async checkServers(ids: string = this.checkedServers): Promise<void> {
    const session = this.session
    if (!session || !ids) return
    this.checkedServers = ids
    this.checking = true
    this.checkFailed = false
    try {
      const problems = await session.problems()
      if (this.alive && ids === this.checkedServers) this.problems = problems
    } catch {
      if (this.alive && ids === this.checkedServers) this.checkFailed = true
    } finally { if (this.alive && ids === this.checkedServers) this.checking = false }
  }

  private serverStatus(server: McpServer): string {
    const issue = this.problems.find((row: McpProblem) => row.id === server.id)?.kind
    if (server.signIn && server.signIn !== 'signed-in' || issue === 'sign-in') return '需要登录'
    if (issue === 'failed') return '服务无法启动'
    if (issue === 'unconfirmed') return '无法确认服务状态'
    return server.plugin || (server.transport === 'command' ? '命令' : 'HTTP')
  }

  private async loadDiscovery(): Promise<void> {
    this.importError = ''
    this.discovered = []
    try {
      const rows = await this.session?.discover()
      if (this.alive && rows) this.discovered = rows
    } catch (error) { if (this.alive) this.importError = (error as Error).message }
  }

  private async loadRestartable(): Promise<void> {
    const count = await this.session?.staleSessions().catch(() => 0)
    if (this.alive) this.restartable = count ?? 0
  }

  private async importServer(row: McpDiscoveredServer, move: boolean): Promise<void> {
    if (!this.session || this.busy) return
    this.busy = true
    this.error = ''
    try {
      await this.session.importServer(row.id, move, row.agents)
      if (this.alive) {
        this.notice = '更改将应用到新会话。'
        this.busy = false
        await this.load()
      }
    } catch (error) { if (this.alive) this.error = (error as Error).message }
    finally { if (this.alive) this.busy = false }
  }

  private async restart(count: number): Promise<void> {
    if (!this.session || this.busy) return
    this.busy = true
    this.error = ''
    try {
      const result = await this.session.restartSessions(count)
      if (this.alive) this.notice = `已重启 ${result.restarted} 个会话，跳过 ${result.skipped} 个。`
    } catch (error) { if (this.alive) this.error = (error as Error).message }
    finally {
      if (this.alive) { await this.loadRestartable(); this.busy = false }
    }
  }

  private confirmRestart(): void {
    const count = this.restartable
    if (count <= 0) return
    showOrcaAlertDialog(this.getUIContext(), { message: `重启 ${count} 个使用旧配置的会话？`,
      primaryButton: { value: '取消', action: () => {} }, secondaryButton: { value: '重启', action: () => { this.restart(count) } } })
  }

  private closeLogin(): void {
    this.loginSession?.dispose()
    this.loginSession = undefined
    this.loginOpen = false
    this.login = undefined
    this.loginAddress = ''
    this.loginError = ''
    this.loginBusy = false
  }

  private async openLoginLink(url: string): Promise<void> {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext | undefined
    if (!context || !await openDeviceLink(context, url)) {
      if (this.alive && this.loginOpen) this.loginError = '无法打开登录页面。'
    }
  }

  private startLogin(): void {
    const server = this.selected
    if (!server || !this.session) return
    this.closeLogin()
    this.loginOpen = true
    this.login = { state: 'starting', url: '', message: '' }
    try {
      this.loginSession = this.session.signIn(server.id, (view: McpLoginView) => {
        if (!this.alive || !this.loginOpen || this.selected?.id !== server.id) return
        const first = this.login?.state === 'starting' && view.state === 'waiting'
        this.login = view
        if (first && view.url) this.openLoginLink(view.url)
        if (view.state === 'done') {
          this.closeLogin()
          this.notice = '已登录'
          this.load()
        }
      })
    } catch (error) { this.login = { state: 'failed', url: '', message: (error as Error).message } }
  }

  private async finishLogin(): Promise<void> {
    const session = this.loginSession
    if (!session || this.loginBusy || !this.loginAddress.trim()) return
    this.loginBusy = true
    this.loginError = ''
    try {
      await session.finish(this.loginAddress)
      if (this.loginSession === session) this.loginAddress = ''
    } catch (error) {
      if (this.loginSession === session) this.loginError = (error as Error).message
    } finally { if (this.loginSession === session) this.loginBusy = false }
  }

  private async readDetails(id: string): Promise<void> {
    if (!this.session) return
    const inventory = this.session.inventory()
    const details = this.session.details(id).catch((): DesktopItem[] => [])
    const result = await inventory
    const fields = await details
    if (this.alive && this.selected?.id === id) {
      this.inventory = result
      this.details = fields
    }
  }

  private async open(server: McpServer): Promise<void> {
    if (this.busy) return
    this.selected = server
    this.details = []
    this.inventory = undefined
    this.error = ''
    this.busy = true
    try { await this.readDetails(server.id) }
    catch (error) { if (this.alive) this.error = (error as Error).message }
    finally { if (this.alive) this.busy = false }
  }

  private async checkSource(): Promise<void> {
    if (!this.session || this.busy || !this.source.trim()) return
    const source = this.source
    this.busy = true
    this.error = ''
    try {
      const preview = await this.session.preview(source)
      if (!this.alive) return
      this.preview = preview
      if (!preview.length) this.error = '桌面未识别出可添加的服务。'
    } catch (error) { if (this.alive) this.error = (error as Error).message }
    finally { if (this.alive) this.busy = false }
  }

  private openCatalog(): void {
    this.apps = this.session?.catalog() ?? []
    this.appQuery = ''
    this.appCategory = 0
    this.error = ''
    this.adding = true
  }

  private matchedApps(): McpApp[] {
    const query = this.appQuery.trim().toLowerCase()
    const category = ['', 'coding', 'chat', 'monitoring', 'docs', 'more'][this.appCategory]
    return this.apps.filter((app: McpApp) => (!category || app.category === category) &&
      `${app.title} ${app.detail}`.toLowerCase().includes(query))
  }

  private pickApp(app: McpApp): void {
    if (this.busy) return
    if (app.addedId) {
      const existing = this.servers.find((row: McpServer) => row.id === app.addedId)
      if (existing) {
        this.adding = false
        this.open(existing)
        return
      }
    }
    this.error = ''
    if (app.header || app.placeLabel) {
      this.app = app
      this.appPlace = app.placeDefault
      this.appToken = ''
    } else this.addApp(app)
  }

  private async addApp(app: McpApp): Promise<void> {
    const session = this.session
    if (!session || this.busy) return
    this.busy = true
    this.error = ''
    try {
      const saved = await session.addApp(app.id, this.appPlace, this.appToken)
      if (!this.alive) return
      this.appToken = ''
      this.app = undefined
      this.adding = false
      this.servers = [...this.servers.filter((row: McpServer) => row.id !== saved.id), saved]
      this.busy = false
      await this.open(saved)
    } catch (error) { if (this.alive) this.error = (error as Error).message }
    finally { if (this.alive) this.busy = false }
  }

  private async add(): Promise<void> {
    if (!this.session || this.busy || !this.preview.length) return
    this.busy = true
    this.error = ''
    try {
      await this.session.add(this.source, this.headers)
      if (!this.alive) return
      this.adding = false
      this.custom = false
      this.source = ''
      this.preview = []
      this.headers = []
      this.busy = false
      await this.load()
    } catch (error) {
      if (this.alive) { this.preview = []; this.error = (error as Error).message }
    } finally { if (this.alive) this.busy = false }
  }

  private async remove(server: McpServer): Promise<void> {
    if (!this.session || this.busy) return
    this.busy = true
    this.error = ''
    try {
      await this.session.remove(server.id)
      if (!this.alive) return
      this.selected = undefined
      this.servers = this.servers.filter((row) => row.id !== server.id)
      await this.loadRestartable()
    } catch (error) { if (this.alive) this.error = (error as Error).message }
    finally { if (this.alive) this.busy = false }
  }

  private async change(write: () => Promise<McpServer>): Promise<void> {
    if (this.busy || !this.selected) return
    this.busy = true
    this.error = ''
    try {
      const saved = await write()
      if (!this.alive) return
      this.selected = saved
      this.servers = this.servers.map((row) => row.id === saved.id ? saved : row)
      this.notice = '更改将应用到新会话。'
      await this.loadRestartable()
    } catch (error) { if (this.alive) this.error = (error as Error).message }
    finally { if (this.alive) this.busy = false }
  }

  private setAgent(server: McpServer, item: DesktopItem): void {
    const session = this.session
    if (!session || this.busy) return
    const enabled = server.agentsOff.includes(item.id)
    const apply = (allowed: boolean): void => { this.change(() => session.agent(server.id, item.id, enabled, allowed)) }
    if (!enabled || item.enabled) { apply(false); return }
    showOrcaAlertDialog(this.getUIContext(), { message: `允许桌面 Orca 更新 ${item.title} 的 MCP 设置？`,
      primaryButton: { value: '取消', action: () => {} }, secondaryButton: { value: '允许', action: () => apply(true) } })
  }

  private setWorkspace(server: McpServer, key: string): void {
    const session = this.session
    if (session) this.change(() => session.workspace(server.id, key))
  }

  @Builder
  private row(title: string, detail: string, icon: Resource | undefined, action: () => void) {
    Row({ space: 10 }) {
      Column({ space: 3 }) {
        Text(title).fontSize(16).fontColor(this.theme.textPrimary).maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (detail) Text(detail).fontSize(13).fontColor(this.theme.textSecondary).maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      if (icon) Image(icon).width(16).height(16).colorFilter(orcaIconTint(this.theme.textSecondary))
    }.width('100%').padding(14).backgroundColor(this.theme.bgPanel).onClick(action)
  }

  @Builder
  private serverPage(server: McpServer) {
    Column({ space: 12 }) {
      this.row(server.name, this.serverStatus(server), undefined, () => {})
      if (server.signIn && !server.plugin) {
        if (server.signIn === 'signed-in') {
          Button('退出登录').attributeModifier(orcaButton()).enabled(!this.busy).onClick(() => {
            showOrcaAlertDialog(this.getUIContext(), { message: `退出「${server.name}」的登录？`,
              primaryButton: { value: '取消', action: () => {} }, secondaryButton: { value: '退出', action: () => {
                const session = this.session
                if (session) this.change(() => session.signOut(server.id))
              } } })
          })
        } else Button(server.signIn === 'lost' ? '重新登录' : '登录').attributeModifier(orcaButton()).enabled(!this.busy).onClick(() => this.startLogin())
      }
      if (this.details.length) {
        Text('配置项').fontSize(13).fontColor(this.theme.textSecondary).width('100%')
        ForEach(this.details, (item: DesktopItem) => { this.row(item.title, item.detail, undefined, () => {}) }, (item: DesktopItem) => item.id)
      }
      if (this.inventory?.agents.length) {
        Text('智能体').fontSize(13).fontColor(this.theme.textSecondary).width('100%')
        ForEach(this.inventory.agents, (item: DesktopItem) => {
          this.row(item.title, server.agentsOff.includes(item.id) ? '已关闭' : '已启用', undefined,
            () => this.setAgent(server, item))
        }, (item: DesktopItem) => JSON.stringify([item.id, server.agentsOff.includes(item.id)]))
      }
      if (this.inventory) {
        Text('工作区').fontSize(13).fontColor(this.theme.textSecondary).width('100%')
        this.row('所有工作区', server.workspaces.later && !server.workspaces.off.length ? '已选择' : '', undefined,
          () => this.setWorkspace(server, ''))
        ForEach(this.inventory.choices, (item: DesktopItem) => {
          this.row(item.title, server.workspaces.on.includes(item.id) ||
            (server.workspaces.later && !server.workspaces.off.includes(item.id)) ? '已启用' : '已关闭', undefined,
            () => this.setWorkspace(server, item.id))
        }, (item: DesktopItem) => JSON.stringify([item.id, server.workspaces]))
        if (this.inventory.partial) Text('有些智能体或工作区暂不可用。').fontSize(13).fontColor(this.theme.textMuted)
      }
      if (server.transport === 'command') {
        Row() {
          Text('跨智能体共享一个进程').fontSize(15).fontColor(this.theme.textPrimary).layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: server.shared }).enabled(!this.busy).onChange((value: boolean) => {
            const session = this.session
            if (session && value !== server.shared) this.change(() => session.shared(server.id, value))
          })
        }.width('100%').padding(14).backgroundColor(this.theme.bgPanel)
      }
      if (!server.plugin) Button('移除服务').attributeModifier(orcaButton('danger')).fontColor(this.theme.statusRed).enabled(!this.busy).onClick(() => {
        showOrcaAlertDialog(this.getUIContext(), { title: `移除 MCP 服务「${server.name}」？`, message: '正在使用此服务的会话可能失去访问。已保存的配置或登录也可能被移除。',
          primaryButton: { value: '取消', action: () => {} }, secondaryButton: { value: '移除', action: () => { this.remove(server) } } })
      })
    }.width('100%')
  }

  @Builder
  private appList() {
    Column({ space: 10 }) {
      this.row('自定义服务', '', $r('app.media.ic_chevron_right'), () => {
        if (!this.busy) { this.custom = true; this.error = '' }
      })
      Row({ space: 8 }) {
        TextInput({ text: this.appQuery, placeholder: '搜索应用' }).fontColor(this.theme.textPrimary)
          .backgroundColor(this.theme.bgPanel).layoutWeight(1).onChange((value: string) => this.appQuery = value)
        Select([{ value: '全部' }, { value: '编程' }, { value: '聊天' }, { value: '监控' }, { value: '文档和项目' }, { value: '更多' }])
          .selected(this.appCategory).onSelect((index: number) => this.appCategory = index)
      }.width('100%')
      ForEach(this.matchedApps(), (app: McpApp) => {
        this.row(app.title, app.addedId ? `${app.detail} · 已添加` : app.detail,
          $r('app.media.ic_chevron_right'), () => this.pickApp(app))
      }, (app: McpApp) => app.id)
      if (!this.matchedApps().length) Text('没有匹配的应用。').fontColor(this.theme.textSecondary)
    }.width('100%')
  }

  @Builder
  private appSetup(app: McpApp) {
    Column({ space: 12 }) {
      Text(app.detail).fontColor(this.theme.textSecondary).fontSize(14).width('100%')
      if (app.places.length) {
        Select(app.places.map((site: DesktopItem): SelectOption => ({ value: site.title })))
          .selected(app.places.findIndex((site: DesktopItem) => site.id === this.appPlace))
          .enabled(!this.busy).onSelect((index: number) => this.appPlace = app.places[index].id)
      } else if (app.placeLabel) {
        TextInput({ text: this.appPlace, placeholder: app.placeLabel }).type(InputType.URL).enabled(!this.busy)
          .fontColor(this.theme.textPrimary).backgroundColor(this.theme.bgPanel).onChange((value: string) => this.appPlace = value)
      }
      if (app.header) {
        TextInput({ text: this.appToken, placeholder: '访问令牌' }).type(InputType.Password).enabled(!this.busy)
          .fontColor(this.theme.textPrimary).backgroundColor(this.theme.bgPanel).onChange((value: string) => this.appToken = value)
      }
      Button('添加').attributeModifier(orcaButton()).enabled(!this.busy && (!app.header || !!this.appToken.trim())).onClick(() => this.addApp(app))
    }.width('100%')
  }

  @Builder
  private headerPage() {
    Column({ space: 10 }) {
      ForEach(this.headers, (header: McpHeader) => {
        Row() {
          Text(header.key).fontColor(this.theme.textPrimary).layoutWeight(1)
          Button('移除').onClick(() => this.headers = this.headers.filter((row: McpHeader) => row.key !== header.key))
        }.width('100%')
      }, (header: McpHeader) => header.key)
      TextInput({ text: this.headerKey, placeholder: '请求头名称' }).fontColor(this.theme.textPrimary)
        .backgroundColor(this.theme.bgPanel).onChange((value: string) => this.headerKey = value)
      TextInput({ text: this.headerValue, placeholder: '请求头值' }).type(InputType.Password).fontColor(this.theme.textPrimary)
        .backgroundColor(this.theme.bgPanel).onChange((value: string) => this.headerValue = value)
      Button('保存请求头').attributeModifier(orcaButton()).enabled(!!this.headerKey.trim() && !!this.headerValue.trim()).onClick(() => {
        const key = this.headerKey.trim()
        const header: McpHeader = { key: key, value: this.headerValue }
        this.headers = [...this.headers.filter((row: McpHeader) => row.key.toLowerCase() !== key.toLowerCase()), header]
        this.headerKey = ''
        this.headerValue = ''
      })
      Button('完成').attributeModifier(orcaButton('primary')).onClick(() => this.back())
    }.width('100%')
  }

  @Builder
  private addPage() {
    Column({ space: 12 }) {
      TextArea({ text: this.source, placeholder: 'URL、启动命令或 MCP 配置' }).width('100%').height(144)
        .fontColor(this.theme.textPrimary).backgroundColor(this.theme.bgPanel).enabled(!this.busy)
        .onChange((value: string) => { this.source = value; this.preview = []; this.headers = []; this.error = '' })
      if (/^https?:\/\/\S+$/i.test(this.source.trim())) {
        this.row('HTTP 请求头', this.headers.length ? `${this.headers.length} 个` : '', $r('app.media.ic_chevron_right'), () => {
          if (!this.busy) this.headersOpen = true
        })
      }
      ForEach(this.preview, (item: DesktopItem) => {
        this.row(item.title, item.detail, undefined, () => {})
      }, (item: DesktopItem) => item.id)
      Button(this.preview.length ? '添加' : '预览').attributeModifier(orcaButton()).enabled(!this.busy && !!this.source.trim()).onClick(() => {
        if (this.preview.length) this.add()
        else this.checkSource()
      })
    }.width('100%')
  }

  @Builder
  private discoveredRow(row: McpDiscoveredServer) {
    Column({ space: 6 }) {
      Text(row.title).fontSize(16).fontColor(this.theme.textPrimary).width('100%')
      if (row.agents.length) Text(row.agents.join('、')).fontSize(13).fontColor(this.theme.textSecondary).width('100%')
      Row({ space: 8 }) {
        Button('复制到 Orca').attributeModifier(orcaButton()).fontSize(13).enabled(!this.busy).onClick(() => this.importServer(row, false))
        if (row.movable) Button('移到 Orca').attributeModifier(orcaButton()).fontSize(13).enabled(!this.busy).onClick(() => {
          showOrcaAlertDialog(this.getUIContext(), { title: `移动「${row.title}」？`,
            message: `桌面 Orca 将从 ${row.agents.join('、')} 的设置中移除此条目并保留备份。`,
            primaryButton: { value: '取消', action: () => {} },
            secondaryButton: { value: '移动', action: () => { this.importServer(row, true) } } })
        })
      }.width('100%')
    }.width('100%').padding(14).backgroundColor(this.theme.bgPanel).borderRadius(12)
  }

  @Builder
  private loginPage() {
    Column({ space: 12 }) {
      Text(`登录 ${this.selected?.name ?? ''}`).fontSize(18).fontColor(this.theme.textPrimary).width('100%')
      Text('在浏览器登录并授权。最后的页面可能无法加载，复制地址后粘贴到这里。')
        .fontSize(14).fontColor(this.theme.textSecondary).width('100%')
      if (this.login?.state === 'starting' || this.login?.state === 'finishing' || this.loginBusy) {
        LoadingProgress().width(24).height(24).color(this.theme.textSecondary)
      }
      if (this.login?.state === 'waiting') {
        Button('重新打开登录页面').attributeModifier(orcaButton()).onClick(() => {
          const url = this.login?.url
          if (url) this.openLoginLink(url)
        })
        TextInput({ text: this.loginAddress, placeholder: '粘贴跳转后的地址' }).type(InputType.URL)
          .fontColor(this.theme.textPrimary).backgroundColor(this.theme.sheetGroup).enabled(!this.loginBusy)
          .onChange((value: string) => { this.loginAddress = value })
        Button('完成').attributeModifier(orcaButton('primary')).enabled(!this.loginBusy && !!this.loginAddress.trim()).onClick(() => this.finishLogin())
      }
      if (this.login?.message) Text(this.login?.message).fontSize(14).fontColor(this.theme.textSecondary).width('100%')
      if (this.loginError) Text(this.loginError).fontSize(14).fontColor(this.theme.statusRed).width('100%')
      if (this.login?.state === 'failed') Button('重试').attributeModifier(orcaButton()).onClick(() => this.startLogin())
      Button('取消').attributeModifier(orcaButton()).onClick(() => this.closeLogin())
    }.width('100%')
  }

  build() {
    Column() {
      Row({ space: 8 }) {
        Button({ type: ButtonType.Normal }) {
          Image($r('app.media.ic_chevron_left')).width(20).height(20).colorFilter(orcaIconTint(this.theme.textPrimary))
        }.width(42).height(42).padding(0).backgroundColor(Color.Transparent).accessibilityText('返回').onClick(() => this.back())
        Text(this.loginOpen ? '登录' : this.headersOpen ? 'HTTP 请求头' : this.adding ? this.app?.title ?? (this.custom ? '自定义服务' : '添加 MCP 服务') :
          this.selected?.name ?? 'MCP 服务').fontSize(18).fontWeight(FontWeight.Medium)
          .fontColor(this.theme.textPrimary).layoutWeight(1).maxLines(1)
        if (!this.loginOpen && !this.adding && !this.selected) {
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.plus')).fontSize(18).fontColor([this.theme.textPrimary])
          }.width(40).height(40).backgroundColor(this.theme.bgRaised).accessibilityText('添加')
            .enabled(!this.busy).onClick(() => this.openCatalog())
        }
        if (!this.loginOpen && !this.adding) {
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.arrow_clockwise')).fontSize(18).fontColor([this.theme.textSecondary])
          }.width(40).height(40).backgroundColor(Color.Transparent).accessibilityText('刷新')
            .enabled(!this.busy).onClick(() => this.load())
        }
      }.height(52).width('100%').padding({ left: 6, right: 16 })
      Scroll() {
        Column({ space: 12 }) {
          if (this.error) Text(this.error).fontSize(13).fontColor(this.theme.statusRed).width('100%')
          if (this.notice) Text(this.notice).fontSize(13).fontColor(this.theme.textSecondary).width('100%')
          if (!this.loginOpen && !this.adding && this.restartable > 0) Button(`重启 ${this.restartable} 个会话`, { type: ButtonType.Normal })
            .attributeModifier(new OrcaButtonStyle(this.theme.textPrimary, this.theme.bgRaised, 36, 13))
            .enabled(!this.busy).onClick(() => this.confirmRestart())
          if (this.loginOpen) this.loginPage()
          else if (this.adding && this.app) this.appSetup(this.app)
          else if (this.headersOpen) this.headerPage()
          else if (this.adding && this.custom) this.addPage()
          else if (this.adding) this.appList()
          else if (this.selected) this.serverPage(this.selected)
          else {
            ForEach(this.servers, (server: McpServer) => {
              this.row(server.name, this.serverStatus(server),
                $r('app.media.ic_chevron_right'), () => this.open(server))
            }, (server: McpServer) => JSON.stringify(server))
            if (this.checking) Text('正在检查 MCP 服务…').fontSize(13).fontColor(this.theme.textSecondary)
            else if (this.checkFailed) Button('重试服务检查', { type: ButtonType.Normal })
              .attributeModifier(new OrcaButtonStyle(this.theme.textPrimary, this.theme.bgRaised)).onClick(() => this.checkServers())
            if (!this.servers.length && !this.discovered.length && !this.busy && !this.error) {
              Text('暂无 MCP 服务').fontSize(15).fontColor(this.theme.textSecondary)
            }
            if (this.importError) Text(this.importError).fontSize(13).fontColor(this.theme.textSecondary)
            if (this.discovered.length) Text('在智能体设置中发现').fontSize(13).fontColor(this.theme.textSecondary).width('100%')
            ForEach(this.discovered, (row: McpDiscoveredServer) => { this.discoveredRow(row) }, (row: McpDiscoveredServer) => row.id)
          }
          if (this.busy) LoadingProgress().width(24).height(24).color(this.theme.textSecondary)
        }.width('100%').constraintSize({ maxWidth: 700 }).padding({ left: 16, right: 16, bottom: 24 })
      }.width('100%').layoutWeight(1).align(Alignment.Top).scrollBar(BarState.Off)
    }.width('100%').layoutWeight(1)
  }
}
