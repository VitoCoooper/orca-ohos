import { orcaButton } from '../theme/OrcaButtonStyle'
import { showOrcaAlertDialog } from '../theme/OrcaAlertDialog'
import { DesktopItem, PullRequestCheck, PullRequestComment, PullRequestDiffLine, PullRequestEdit, PullRequestFile,
  PullRequestInfo, PullRequestSession, PullRequestSnapshot } from '../orca/mobile'
import { OrcaMarkdown } from './OrcaMarkdown'
import { pasteboard } from '@kit.BasicServicesKit'

class DiffLines implements IDataSource {
  private lines: PullRequestDiffLine[]
  constructor(lines: PullRequestDiffLine[] = []) { this.lines = lines }
  totalCount(): number { return this.lines.length }
  getData(index: number): PullRequestDiffLine { return this.lines[index] }
  registerDataChangeListener(_listener: DataChangeListener): void {}
  unregisterDataChangeListener(_listener: DataChangeListener): void {}
}

@Component
export struct OrcaPullRequest {
  session?: PullRequestSession
  @Prop @Watch('back') backRequest: number = 0
  @Prop color: string = '#F0F0F0'
  @Prop muted: string = '#A3A3A3'
  @Prop surface: string = '#1E1E1E'
  onExit: () => void = () => {}
  onLink: (url: string) => void = () => {}
  @State private snapshot?: PullRequestSnapshot = undefined
  @State private pane: string = 'overview'
  @State private busy: boolean = false
  @State private refreshed: boolean = false
  @State private notice: string = ''
  @State private file?: PullRequestFile = undefined
  @State private check?: PullRequestCheck = undefined
  @State private detail: string = ''
  @State private diff?: DiffLines = undefined
  @State private reviewers: DesktopItem[] = []
  @State private filter: string = ''
  @State private editor?: PullRequestEdit = undefined
  @State private draft: string = ''
  @State private endLine: string = ''
  @State private uncertain: boolean = false
  @State private mergeMode: string = ''
  private editorToken: number = 0
  private revision: number = 0

  aboutToAppear(): void { this.reload(false) }
  aboutToDisappear(): void { this.revision += 1; this.session?.dispose() }

  private basePane(): string {
    if (this.pane === 'file') return 'files'
    if (this.pane === 'check') return 'checks'
    if (this.pane === 'reviewers') return 'overview'
    return this.pane
  }

  private show(pane: string): void {
    if (this.busy) return
    this.pane = pane
    if (!this.uncertain) this.notice = ''
    this.mergeMode = ''
  }

  private back(): void {
    if (this.busy) return
    if (this.editor) {
      if (this.draft === (this.editor.text ?? '') && !this.endLine) this.editor = undefined
      else showOrcaAlertDialog(this.getUIContext(), { message: '舍弃这次编辑？',
        primaryButton: { value: '继续编辑', action: () => {} },
        secondaryButton: { value: '舍弃', action: () => { this.editor = undefined } } })
      return
    }
    if (this.mergeMode) { this.mergeMode = ''; return }
    if (this.pane === 'overview') this.onExit()
    else this.show(this.pane === this.basePane() ? 'overview' : this.basePane())
  }

  private async reload(refresh: boolean, preserveDraft: boolean = false): Promise<void> {
    if (!this.session || this.busy) return
    const epoch = ++this.revision
    this.busy = true
    this.refreshed = false
    if (!preserveDraft) this.notice = ''
    try {
      const snapshot = await this.session.load(refresh)
      if (epoch !== this.revision) return
      this.snapshot = snapshot
      this.refreshed = true
      this.pane = snapshot.review ? this.basePane() : 'overview'
    } catch (error) {
      if (epoch === this.revision) this.notice = (error as Error).message || '无法读取 PR。'
    } finally {
      if (epoch === this.revision) this.busy = false
    }
  }

  private async openDetail(pane: string, file?: PullRequestFile, check?: PullRequestCheck): Promise<void> {
    if (!this.session || !this.snapshot || this.busy || !this.refreshed) return
    this.show(pane)
    const token = this.snapshot.token
    const epoch = ++this.revision
    this.busy = true
    this.file = file
    this.check = check
    this.detail = ''
    this.diff = undefined
    this.reviewers = []
    this.filter = ''
    try {
      if (file) {
        const diff = await this.session.file(token, file.path)
        if (epoch !== this.revision) return
        this.diff = new DiffLines(diff.lines)
        this.detail = diff.message
      } else if (check) {
        const details = await this.session.check(token, check.id)
        if (epoch === this.revision) this.detail = details
      } else {
        const people = await this.session.people(token)
        if (epoch === this.revision) this.reviewers = people
      }
    } catch (error) {
      if (epoch === this.revision) this.notice = (error as Error).message || '无法读取详情。'
    } finally {
      if (epoch === this.revision) this.busy = false
    }
  }

  private canWrite(): boolean { return !this.busy && this.refreshed && !this.uncertain }

  private edit(request: PullRequestEdit): void {
    if (!this.canWrite() || !this.snapshot) return
    this.editorToken = this.snapshot.token
    this.draft = request.text ?? ''
    this.endLine = ''
    this.editor = request
  }

  private confirm(message: string, button: string, request: PullRequestEdit): void {
    if (!this.canWrite() || !this.snapshot) return
    const token = this.snapshot.token
    showOrcaAlertDialog(this.getUIContext(), { message, primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: button, action: () => this.write(token, request) } })
  }

  private async write(token: number, request: PullRequestEdit): Promise<void> {
    if (!this.session || token !== this.snapshot?.token || !this.canWrite()) return
    const epoch = ++this.revision
    this.busy = true
    this.notice = ''
    try {
      const warning = await this.session.write(token, request)
      if (epoch !== this.revision) return
      this.mergeMode = ''
      this.busy = false
      this.notice = warning
      this.uncertain = !!warning
      if (!warning) this.editor = undefined
      this.reload(true, !!warning)
    } catch (error) {
      if (epoch === this.revision) this.notice = (error as Error).message || '操作未成功。'
    } finally {
      if (epoch === this.revision) this.busy = false
    }
  }

  private submit(): void {
    const request = this.editor
    if (!request) return
    if (request.action === 'line' && this.endLine && !/^\d+$/.test(this.endLine)) {
      this.notice = '请输入有效的结束行号。'
      return
    }
    this.write(this.editorToken, { action: request.action, text: this.draft, path: request.path, commentId: request.commentId,
      startLine: request.line, line: this.endLine ? Number(this.endLine) : request.line })
  }

  private async copyDraft(): Promise<void> {
    try {
      await pasteboard.getSystemPasteboard().setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, this.draft))
      this.editor = undefined
    } catch (error) { this.notice = (error as Error).message || '无法复制内容。' }
  }

  private reviewersMatching(): DesktopItem[] {
    const search = this.filter.trim().toLowerCase()
    return this.reviewers.filter((person) => `${person.title} ${person.detail}`.toLowerCase().includes(search))
  }

  private editorLabel(action: string): string {
    switch (action) {
      case 'link': return '关联 PR 编号'
      case 'title': return '编辑标题'
      case 'body': return '编辑说明'
      case 'reply': return '回复线程'
      case 'line': return '行评论'
      case 'edit-comment': return '编辑评论'
      default: return '添加评论'
    }
  }

  @Builder
  chip(label: string, click: () => void, enabled: boolean = true) {
    Button(label).height(36).fontSize(13).backgroundColor(this.surface).fontColor(this.color)
      .enabled(enabled && !this.busy).onClick(click)
  }

  @Builder
  label(title: string, subtitle: string = '') {
    Column({ space: 5 }) {
      Text(title).fontColor(this.color).fontSize(16).width('100%')
      if (subtitle) Text(subtitle).fontColor(this.muted).fontSize(12).width('100%')
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  @Builder
  overview(pr: PullRequestInfo) {
    Scroll() {
      Column({ space: 14 }) {
        this.label(`#${pr.number}  ${pr.title}`, `${pr.stateLabel} · ${pr.repo}\n${pr.refs}`)
        if (pr.detailsError) Text(pr.detailsError).fontColor(this.muted).fontSize(13)
        if (pr.body) OrcaMarkdown({ content: pr.body, color: this.color, surface: this.surface, onLink: this.onLink })
        Row({ space: 7 }) {
          this.chip('打开 GitHub', () => this.onLink(pr.url))
          this.chip('审阅者', () => this.openDetail('reviewers'), this.refreshed)
          if (pr.canMerge) this.chip('合并', () => this.mergeMode = 'merge', this.canWrite())
        }.width('100%')
        if (pr.mergeHint) Text(pr.mergeHint).fontColor(this.muted).fontSize(13)
        if (this.mergeMode) {
          Column({ space: 6 }) {
            ForEach(pr.mergeMethods, (method: DesktopItem) => {
              this.chip(method.title, () => this.confirm(`对 #${pr.number} 使用${method.title}？`, '确定',
                { action: this.mergeMode, method: method.id }), this.canWrite())
            }, (method: DesktopItem) => method.id)
          }.alignItems(HorizontalAlign.Start)
        }
        Scroll() {
          Row({ space: 6 }) {
            this.chip('改标题', () => this.edit({ action: 'title', text: pr.title }), this.canWrite())
            this.chip('改说明', () => this.edit({ action: 'body', text: pr.body }), this.canWrite() && pr.hasDetails)
            if (pr.state === 'open' || pr.state === 'draft') {
              this.chip(pr.state === 'draft' ? '标为可评审' : '转为草稿',
                () => this.confirm(`更改 #${pr.number} 的草稿状态？`, '确定', { action: pr.state === 'draft' ? 'ready' : 'draft' }), this.canWrite())
              this.chip('关闭', () => this.confirm(`关闭 #${pr.number}？`, '关闭', { action: 'close' }), this.canWrite())
            }
            if (pr.state === 'closed') this.chip('重新打开', () => this.confirm(`重新打开 #${pr.number}？`, '打开', { action: 'reopen' }), this.canWrite())
            if (pr.canAutoMerge) this.chip(pr.autoMerge ? '关闭自动合并' : '自动合并', () => {
              if (pr.autoMerge) this.confirm(`关闭 #${pr.number} 的自动合并？`, '关闭', { action: 'auto' })
              else this.mergeMode = 'auto'
            }, this.canWrite())
            if (pr.linked) this.chip('解除关联', () => this.confirm(`解除当前工作区与 #${pr.number} 的关联？`, '解除', { action: 'unlink' }), this.canWrite())
          }.padding({ bottom: 4 })
        }.scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off).width('100%')
      }.width('100%').alignItems(HorizontalAlign.Start).padding(12)
    }.width('100%').layoutWeight(1).align(Alignment.TopStart)
  }

  @Builder
  fileList(pr: PullRequestInfo) {
    List({ space: 5 }) {
      ForEach(pr.files, (file: PullRequestFile) => {
        ListItem() {
          Row({ space: 6 }) {
            Column() { this.label(file.path, `${file.status}   +${file.added}  −${file.removed}`) }
              .layoutWeight(1).onClick(() => this.openDetail('file', file))
            if (file.canView) this.chip(file.viewed === 'VIEWED' ? '已看' : '标为已看', () => {
              this.write(this.snapshot?.token ?? 0, { action: 'viewed', path: file.path })
            }, this.canWrite())
          }.padding(11).width('100%')
        }
      }, (file: PullRequestFile) => `${file.path}:${file.viewed}:${file.added}:${file.removed}`)
      if (!pr.files.length) ListItem() { Text(pr.filesError || pr.detailsError || '没有变更文件。').fontColor(this.muted).padding(12) }
    }.width('100%').layoutWeight(1)
  }

  @Builder
  fileDiff() {
    Text(this.file?.path ?? '').fontColor(this.color).fontSize(15).width('100%').padding(10)
    if (this.detail) Text(this.detail).fontColor(this.muted).width('100%').padding(10)
    List() {
      if (this.diff) LazyForEach(this.diff, (line: PullRequestDiffLine) => {
        ListItem() {
          Row({ space: 5 }) {
            Text(`${line.oldLine || ' '} ${line.newLine || ' '} ${line.kind === 'add' ? '+' : line.kind === 'delete' ? '−' : ' '}`)
              .fontFamily('monospace').fontSize(11).fontColor(this.muted)
            Text(line.text || ' ').fontFamily('monospace').fontSize(12).fontColor(this.color)
              .copyOption(CopyOptions.LocalDevice).layoutWeight(1)
            if (line.commentable) Button('＋').fontSize(12).height(28).accessibilityText(`在第 ${line.newLine} 行评论`)
              .enabled(this.canWrite()).onClick(() => this.edit({ action: 'line', path: this.file?.path, line: line.newLine }))
          }.width('100%').padding({ left: 6, right: 6, top: 2, bottom: 2 })
            .backgroundColor(line.kind === 'add' ? '#342E8B57' : line.kind === 'delete' ? '#34D04946' : Color.Transparent)
        }
      }, (line: PullRequestDiffLine, index: number) => `${index}:${line.newLine}:${line.oldLine}`)
    }.width('100%').layoutWeight(1)
  }

  @Builder
  discussion(pr: PullRequestInfo) {
    if (pr.canComment) this.chip('添加评论', () => this.edit({ action: 'comment' }), this.canWrite())
    List({ space: 8 }) {
      ForEach(pr.comments, (comment: PullRequestComment) => {
        ListItem() {
          Column({ space: 8 }) {
            this.label(comment.author, comment.path ? `${comment.path}:${comment.line || '文件'}${comment.outdated ? ' · 已过时' : ''}` : comment.time)
            OrcaMarkdown({ content: comment.body, color: this.color, surface: this.surface, onLink: this.onLink })
            ForEach(comment.replies, (reply: DesktopItem) => {
              Column({ space: 4 }) {
                Text(reply.title).fontSize(12).fontColor(this.muted)
                OrcaMarkdown({ content: reply.detail, color: this.color, surface: this.surface, onLink: this.onLink })
              }.width('100%').alignItems(HorizontalAlign.Start).padding({ left: 10 })
            }, (reply: DesktopItem) => `${reply.id}:${reply.detail}`)
            if (comment.thread) {
              Row({ space: 6 }) {
                this.chip('回复', () => this.edit({ action: 'reply', commentId: comment.id }), this.canWrite())
                this.chip(comment.resolved ? '重新打开线程' : '标为已解决', () => {
                  this.write(this.snapshot?.token ?? 0, { action: 'resolve', commentId: comment.id })
                }, this.canWrite())
              }
            } else if (comment.editable) {
              Row({ space: 6 }) {
                this.chip('编辑', () => this.edit({ action: 'edit-comment', commentId: comment.id, text: comment.body }), this.canWrite())
                this.chip('删除', () => this.confirm('删除这条 GitHub 评论？', '删除', { action: 'delete-comment', commentId: comment.id }), this.canWrite())
              }
            }
          }.width('100%').padding(10).backgroundColor(this.surface).borderRadius(8).alignItems(HorizontalAlign.Start)
        }
      }, (comment: PullRequestComment) => `${comment.thread}:${comment.id}`)
      if (!pr.comments.length) ListItem() { Text(pr.detailsError || '还没有评论。').fontColor(this.muted).padding(10) }
    }.width('100%').layoutWeight(1).padding(8)
  }

  @Builder
  checks(pr: PullRequestInfo) {
    if (pr.checks.length) {
      Row({ space: 6 }) {
        this.chip('重跑失败项', () => this.confirm('重跑当前 PR 的失败检查？', '重跑', { action: 'rerun-failed' }), this.canWrite())
        this.chip('重跑全部', () => this.confirm('重跑当前 PR 的全部检查？', '重跑', { action: 'rerun' }), this.canWrite())
      }.width('100%').padding(10)
    }
    List() {
      ForEach(pr.checks, (check: PullRequestCheck) => {
        ListItem() { Column() { this.label(check.title, check.detail) }.padding(12).onClick(() => this.openDetail('check', undefined, check)) }
      }, (check: PullRequestCheck) => `${check.id}:${check.title}:${check.detail}`)
      if (!pr.checks.length) ListItem() { Text(pr.checksError || '暂无检查记录。').fontColor(this.muted).padding(12) }
    }.width('100%').layoutWeight(1)
  }

  @Builder
  reviewersView(pr: PullRequestInfo) {
    if (pr.reviewers.length || pr.reviews.length) {
      List({ space: 6 }) {
        ForEach(pr.reviewers, (person: DesktopItem) => {
          ListItem() {
            Row({ space: 4 }) {
              Column() { this.label(person.title, '已请求评审') }.layoutWeight(1)
              this.chip('移除请求', () => this.confirm(`移除对 ${person.title} 的评审请求？`, '移除',
                { action: 'remove-reviewer', text: person.id }), this.canWrite())
            }
          }
        }, (person: DesktopItem) => person.id)
        ForEach(pr.reviews, (person: DesktopItem) => {
          ListItem() { this.label(person.title, person.detail) }
        }, (person: DesktopItem) => `${person.id}:${person.detail}`)
      }.width('100%').constraintSize({ maxHeight: 180 })
    }
    TextInput({ text: this.filter, placeholder: '搜索可邀请的审阅者' }).fontColor(this.color).backgroundColor(this.surface)
      .margin(8).onChange((text: string) => { this.filter = text })
    List() {
      ForEach(this.reviewersMatching(), (person: DesktopItem) => {
        ListItem() {
          Row({ space: 6 }) {
            Column() { this.label(person.title, person.detail) }.layoutWeight(1)
            this.chip('请求评审', () => this.confirm(`请 ${person.title} 评审 #${pr.number}？`, '请求',
              { action: 'request', text: person.id }), this.canWrite())
          }.padding(8)
        }
      }, (person: DesktopItem) => person.id)
    }.width('100%').layoutWeight(1)
  }

  @Builder
  editorView(request: PullRequestEdit) {
    Column({ space: 8 }) {
      this.label(this.editorLabel(request.action), request.action === 'line' ? `${request.path ?? ''}:${request.line ?? 0}` : '')
      TextArea({ text: this.draft, placeholder: request.action === 'link' ? '例如 123' : '输入文字' })
        .fontColor(this.color).backgroundColor(this.surface).height(110).onChange((text: string) => this.draft = text)
      if (request.action === 'line') {
        TextInput({ text: this.endLine, placeholder: '结束行号（单行可留空）' }).type(InputType.Number)
          .fontColor(this.color).backgroundColor(this.surface).onChange((text: string) => this.endLine = text)
      }
      Row({ space: 8 }) {
        this.chip('返回', () => this.back())
        if (this.uncertain) this.chip('复制并关闭', () => this.copyDraft())
        else Button('提交').attributeModifier(orcaButton('primary')).enabled(this.canWrite() && (request.action === 'body' || this.draft.trim().length > 0))
          .onClick(() => this.submit())
      }
    }.padding(12).width('100%').alignItems(HorizontalAlign.Start)
  }

  @Builder
  reviewView(pr: PullRequestInfo) {
    if (this.pane === 'overview') this.overview(pr)
    else if (this.pane === 'files') this.fileList(pr)
    else if (this.pane === 'comments') this.discussion(pr)
    else if (this.pane === 'checks') this.checks(pr)
    else if (this.pane === 'file') this.fileDiff()
    else if (this.pane === 'reviewers') this.reviewersView(pr)
    else if (this.pane === 'check') {
      Row({ space: 6 }) {
        Column() { this.label(this.check?.title ?? '检查', this.check?.detail ?? '') }.layoutWeight(1)
        if (this.check?.url) this.chip('在 GitHub 查看', () => this.onLink(this.check?.url ?? ''))
      }.padding(10)
      Scroll() { Text(this.detail).fontColor(this.color).fontSize(13).copyOption(CopyOptions.LocalDevice).width('100%').padding(10) }
        .layoutWeight(1).width('100%').align(Alignment.TopStart)
    }
  }

  build() {
    Column({ space: 4 }) {
      Row({ space: 6 }) {
        this.chip('返回', () => this.back())
        Text(this.snapshot?.review ? `PR #${this.snapshot.review.number}` : 'Pull Request').fontColor(this.color).fontSize(17).layoutWeight(1)
        if (!this.editor) {
          this.chip('刷新', () => {
            if (this.uncertain) {
              showOrcaAlertDialog(this.getUIContext(), { message: '已核对上次操作结果？',
                primaryButton: { value: '继续核对', action: () => this.reload(true, true) },
                secondaryButton: { value: '已核对', action: () => { this.uncertain = false; this.reload(true) } } })
            } else this.reload(true)
          })
        }
      }.width('100%').padding(8)
      if (this.editor) this.editorView(this.editor)
      if (this.snapshot?.review) {
        if (!this.editor) {
          Row({ space: 6 }) {
            this.chip('概览', () => this.show('overview'), this.pane !== 'overview')
            this.chip('文件', () => this.show('files'), this.pane !== 'files')
            this.chip('评论', () => this.show('comments'), this.pane !== 'comments')
            this.chip('检查', () => this.show('checks'), this.pane !== 'checks')
          }.width('100%').padding({ left: 8, right: 8 })
        }
        this.reviewView(this.snapshot.review)
      } else if (this.snapshot && !this.busy && !this.editor) {
        Column({ space: 8 }) {
          this.label('这个分支没有关联 PR。', this.snapshot.branch)
          this.chip('关联已有 PR', () => this.edit({ action: 'link' }), this.canWrite())
        }.width('100%').padding(12).alignItems(HorizontalAlign.Start)
      }
      if (this.busy) LoadingProgress().width(24).height(24).margin(4)
      if (this.notice) Text(this.notice).fontColor(this.color).backgroundColor(this.surface).width('100%').fontSize(13).padding(8)
    }.width('100%').layoutWeight(1)
  }
}
