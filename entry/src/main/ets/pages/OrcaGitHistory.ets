import { orcaButton } from '../theme/OrcaButtonStyle'
import { pasteboard } from '@kit.BasicServicesKit'
import { GitCommitDetail, GitCommitFile, GitHistoryRow, GitHistorySession } from '../orca/mobile'
import { ORCA_DARK_THEME, OrcaTheme, orcaIconTint } from '../theme/OrcaTheme'

@Component
export struct OrcaGitHistory {
  session?: GitHistorySession
  @Prop theme: OrcaTheme = ORCA_DARK_THEME
  @Prop @Watch('back') backRequest: number = 0
  onExit: () => void = () => {}
  onLink: (url: string) => void = () => {}
  @State private rows: GitHistoryRow[] = []
  @State private more: boolean = false
  @State private commit?: GitHistoryRow = undefined
  @State private detail?: GitCommitDetail = undefined
  @State private file?: GitCommitFile = undefined
  @State private diff: string = ''
  @State private busy: boolean = false
  @State private error: string = ''
  private request: number = 0

  aboutToAppear(): void { this.load(false) }
  aboutToDisappear(): void { this.request += 1 }

  private back(): void {
    this.request += 1
    this.error = ''
    this.busy = false
    if (this.file) { this.file = undefined; return }
    if (this.commit) { this.commit = undefined; return }
    this.onExit()
  }

  private async load(next: boolean): Promise<void> {
    if (!this.session || this.busy) return
    const request = ++this.request
    this.busy = true
    this.error = ''
    try {
      const page = await this.session.list(next)
      if (request === this.request) { this.rows = page.rows; this.more = page.hasMore }
    } catch (error) { if (request === this.request) this.error = (error as Error).message }
    finally { if (request === this.request) this.busy = false }
  }

  private async open(commit: GitHistoryRow): Promise<void> {
    if (!this.session || this.busy) return
    const request = ++this.request
    this.commit = commit
    this.detail = undefined
    this.error = ''
    this.busy = true
    try {
      const detail = await this.session.detail(commit.id)
      if (request === this.request) this.detail = detail
    } catch (error) { if (request === this.request) this.error = (error as Error).message }
    finally { if (request === this.request) this.busy = false }
  }

  private async openFile(file: GitCommitFile): Promise<void> {
    if (!this.session || !this.commit || !this.detail || this.busy) return
    const request = ++this.request
    this.file = file
    this.diff = ''
    this.error = ''
    this.busy = true
    try {
      const diff = await this.session.diff(this.commit.id,
        this.detail.hasParent ? this.detail.parent : this.commit.parentId, file)
      if (request === this.request) this.diff = diff
    } catch (error) { if (request === this.request) this.error = (error as Error).message }
    finally { if (request === this.request) this.busy = false }
  }

  private async copySha(): Promise<void> {
    if (!this.commit) return
    const request = this.request
    try { await pasteboard.getSystemPasteboard().setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, this.commit.id)) }
    catch { if (request === this.request) this.error = '无法复制 SHA。' }
  }

  @Builder
  private stats(added: number, removed: number) {
    Row({ space: 6 }) {
      if (added) Text(`+${added}`).fontSize(12).fontColor(this.theme.statusGreen)
      if (removed) Text(`−${removed}`).fontSize(12).fontColor(this.theme.statusRed)
    }
  }

  @Builder
  private commitList() {
    List({ space: 1 }) {
      ForEach(this.rows, (row: GitHistoryRow) => {
        ListItem() {
          Row({ space: 8 }) {
            Column({ space: 4 }) {
              Text(row.subject).fontSize(16).fontColor(this.theme.textPrimary).maxLines(2)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              Text([row.shortId, row.author, row.relativeTime].filter((item) => !!item).join(' · '))
                .fontSize(13).fontColor(this.theme.textSecondary).maxLines(1)
            }.layoutWeight(1).alignItems(HorizontalAlign.Start)
            this.stats(row.insertions, row.deletions)
            Image($r('app.media.ic_chevron_right')).width(16).height(16).colorFilter(orcaIconTint(this.theme.textMuted))
          }.width('100%').padding(14).backgroundColor(this.theme.bgPanel).onClick(() => this.open(row))
        }
      }, (row: GitHistoryRow) => row.id)
      if (this.more) ListItem() { Button('加载更多').attributeModifier(orcaButton()).enabled(!this.busy).onClick(() => this.load(true)).margin(8) }
      if (!this.busy && !this.error && !this.rows.length) ListItem() {
        Text('暂无提交').fontSize(15).fontColor(this.theme.textSecondary).padding(16)
      }
    }.width('100%').layoutWeight(1).padding({ left: 16, right: 16 }).scrollBar(BarState.Off)
  }

  @Builder
  private commitBody(commit: GitHistoryRow) {
    Scroll() {
      Column({ space: 12 }) {
        Text(commit.subject).fontSize(19).fontWeight(FontWeight.Medium).fontColor(this.theme.textPrimary).width('100%')
        Text([commit.author, commit.relativeTime].filter((item) => !!item).join(' · '))
          .fontSize(13).fontColor(this.theme.textSecondary).width('100%')
        Text(commit.shortId).fontSize(13).fontFamily('monospace').fontColor(this.theme.textMuted).width('100%')
        if (commit.message && commit.message !== commit.subject) {
          Text(commit.message).fontSize(14).fontColor(this.theme.textPrimary).copyOption(CopyOptions.LocalDevice).width('100%')
        }
        Row({ space: 8 }) {
          Button('复制 SHA').attributeModifier(orcaButton()).fontSize(13).onClick(() => this.copySha())
          if (this.detail?.url) Button('在浏览器打开').attributeModifier(orcaButton()).fontSize(13).onClick(() => { if (this.detail?.url) this.onLink(this.detail.url) })
        }.width('100%')
        if (this.detail) {
          Text(`改动文件 · ${this.detail.files.length}`).fontSize(14).fontColor(this.theme.textSecondary).width('100%')
          Column() {
            ForEach(this.detail.files, (file: GitCommitFile, index: number) => {
              if (index > 0) Divider().strokeWidth(0.5).color(this.theme.borderSubtle)
              Row({ space: 8 }) {
                Text(file.oldPath ? `${file.oldPath} → ${file.path}` : file.path)
                  .fontSize(14).fontColor(this.theme.textPrimary).layoutWeight(1).maxLines(2)
                this.stats(file.added, file.removed)
                Image($r('app.media.ic_chevron_right')).width(16).height(16).colorFilter(orcaIconTint(this.theme.textMuted))
              }.width('100%').padding(12).onClick(() => this.openFile(file))
            }, (file: GitCommitFile) => file.path)
          }.width('100%').backgroundColor(this.theme.bgPanel).borderRadius(12).clip(true)
        }
      }.width('100%').padding({ left: 16, right: 16, bottom: 24 })
    }.width('100%').layoutWeight(1).align(Alignment.TopStart)
  }

  build() {
    Column() {
      Row({ space: 8 }) {
        Button({ type: ButtonType.Normal }) {
          Image($r('app.media.ic_chevron_left')).width(20).height(20).colorFilter(orcaIconTint(this.theme.textPrimary))
        }.width(42).height(42).backgroundColor(Color.Transparent).padding(0).accessibilityText('返回').onClick(() => this.back())
        Text(this.file?.path ?? (this.commit ? '提交详情' : '提交历史')).fontSize(18).fontWeight(FontWeight.Medium)
          .fontColor(this.theme.textPrimary).layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      }.height(52).width('100%').padding({ left: 6, right: 16 })
      if (this.error) {
        Row({ space: 8 }) {
          Text(this.error).fontSize(13).fontColor(this.theme.statusRed).layoutWeight(1)
          Button('重试').attributeModifier(orcaButton()).fontSize(13).onClick(() => {
            if (this.file) this.openFile(this.file)
            else if (this.commit) this.open(this.commit)
            else this.load(false)
          })
        }.width('100%').padding(12)
      }
      if (this.file) {
        Scroll() {
          Text(this.diff || (this.busy || this.error ? '' : '没有可显示的差异。')).fontSize(13).fontFamily('monospace')
            .fontColor(this.theme.textPrimary).width('100%').padding(12).copyOption(CopyOptions.LocalDevice)
        }.width('100%').layoutWeight(1).align(Alignment.TopStart)
      } else if (this.commit) {
        this.commitBody(this.commit)
      } else {
        this.commitList()
      }
      if (this.busy) LoadingProgress().width(24).height(24).color(this.theme.textSecondary).margin(8)
    }.width('100%').layoutWeight(1)
  }
}
