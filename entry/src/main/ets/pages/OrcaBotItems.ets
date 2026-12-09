import { showOrcaAlertDialog } from '../theme/OrcaAlertDialog'
import { BotChatsSession, BotDestination, BotItemActivityAnswer, BotItemDetails, BotItemEvent, BotItemOption, BotItemQuestion, BotItemRow, BotItemSelection, BotItemsSession, ChatAttachment, ChatImage, DesktopItem } from '../orca/mobile'
import { ORCA_DARK_THEME, OrcaTheme } from '../theme/OrcaTheme'
import { showOrcaActionSheet } from '../theme/OrcaActionSheet'
import { OrcaMarkdown } from './OrcaMarkdown'
import { OrcaBotChats } from './OrcaBotChats'
import { OrcaChatImage } from './OrcaChatImage'

@Component
export struct OrcaBotItems {
  session?: BotItemsSession
  chats?: BotChatsSession
  @Prop online: boolean = false
  initialTab: string = 'items'
  openFiles?: () => void
  @Prop name: string = ''
  @Prop theme: OrcaTheme = ORCA_DARK_THEME
  @Prop @Watch('back') backRequest: number = 0
  onExit: () => void = () => {}
  onChat: (destination: BotDestination) => void = () => {}
  @State private items: BotItemRow[] = []
  @State private groups: DesktopItem[] = []
  @State private statuses: DesktopItem[] = []
  @State private checked: string[] = []
  @State private tab: string = 'items'
  @State private next: string = ''
  @State private uid: string = ''
  @State private page?: BotItemDetails = undefined
  @State private busy: boolean = false
  @State private error: string = ''
  @State private draft: string = ''
  @State private answer: string = ''
  @State private selections: BotItemSelection[] = []
  @State private otherOpen: number[] = []
  @State private step: number = 0
  @State private askFolded: boolean = false
  @State private photos: ChatAttachment[] = []
  @State private status: string = ''
  @State private note: string = ''
  @State private skills: DesktopItem[] = []
  private commentInput = new TextAreaController()
  private commentCaret: number = 0
  private skillRead: number = 0
  private visible: boolean = false

  aboutToAppear(): void { this.visible = true; this.tab = this.initialTab; if (this.tab === 'items') void this.loadList() }
  aboutToDisappear(): void { this.visible = false; this.session?.clearAttachments() }

  private back(): void {
    if (this.busy) return
    if (this.status) { this.status = ''; this.note = ''; return }
    if (this.checked.length) { this.checked = []; return }
    if (!this.uid) { this.onExit(); return }
    if (this.draft.trim() || this.photos.length) {
      showOrcaAlertDialog(this.getUIContext(), { title: '放弃留言和照片？', message: '未发送的回答会保留。',
        primaryButton: { value: '继续编辑', action: () => {} },
        secondaryButton: { value: '放弃', action: () => this.closeItem() } })
    } else this.closeItem()
  }

  private closeItem(): void {
    this.session?.clearAttachments()
    this.skillRead += 1
    this.skills = []
    this.commentCaret = 0
    this.photos = []
    this.uid = ''; this.page = undefined; this.draft = ''; this.answer = ''; this.resetAsk(); void this.loadList()
  }

  private resetAsk(): void { this.selections = []; this.otherOpen = []; this.step = 0; this.askFolded = false }

  private hasAnswers(index: number = -1): boolean {
    return this.selections.some((row) => (index < 0 || row.index === index) && (row.picks.length > 0 || !!row.other.trim()))
  }

  private hasPick(question: number, option: number): boolean {
    return this.selections.find((row) => row.index === question)?.picks.includes(option) === true
  }

  private saveSelection(index: number, picks: number[], other: string): void {
    const selection: BotItemSelection = { index, picks, other }
    this.selections = [...this.selections.filter((row) => row.index !== index), selection]
    this.saveAnswer()
  }

  private saveAnswer(): void {
    if (this.page?.questionId) this.session?.saveAnswerDraft(this.uid, this.page.questionId, this.answer, this.selections)
  }

  private async refreshSkills(): Promise<void> {
    const request = ++this.skillRead
    const session = this.session
    const uid = this.uid
    this.skills = []
    if (!session || !uid || !this.online || this.busy || !session.skillQuery(this.draft, this.commentCaret)) return
    try {
      const rows = await session.skills(uid, this.draft, this.commentCaret)
      if (this.visible && this.uid === uid && this.skillRead === request) this.skills = rows
    } catch (error) {
      if (this.visible && this.uid === uid && this.skillRead === request) this.error = (error as Error).message
    }
  }

  private changeComment(value: string): void {
    if (value === this.draft) return
    let tail = 0
    while (tail < Math.min(value.length, this.draft.length) && value[value.length - 1 - tail] === this.draft[this.draft.length - 1 - tail]) tail += 1
    this.draft = value
    this.commentCaret = value.length - tail
    void this.refreshSkills()
  }

  private pickSkill(row: DesktopItem): void {
    if (this.busy || !this.online) return
    try {
      const picked = this.session?.pickSkill(this.uid, this.draft, this.commentCaret, row.id)
      if (!picked) return
      this.draft = picked.draft
      this.commentCaret = picked.caret
      this.skillRead += 1
      this.skills = []
      const uid = this.uid
      setTimeout(() => { if (this.visible && this.uid === uid) this.commentInput.caretPosition(picked.caret) }, 0)
    } catch (error) { this.error = (error as Error).message }
  }

  private togglePick(question: BotItemQuestion, option: number): void {
    const current = this.selections.find((row) => row.index === question.index)
    const picks = current?.picks ?? []
    if (!question.multi) this.otherOpen = this.otherOpen.filter((index) => index !== question.index)
    this.saveSelection(question.index, picks.includes(option) ? picks.filter((pick) => pick !== option)
      : question.multi ? [...picks, option] : [option], question.multi ? current?.other ?? '' : '')
  }

  private toggleOther(question: BotItemQuestion): void {
    const open = this.otherOpen.includes(question.index)
    this.otherOpen = open ? this.otherOpen.filter((index) => index !== question.index) : [...this.otherOpen, question.index]
    if (open || !question.multi) this.saveSelection(question.index, question.multi
      ? this.selections.find((row) => row.index === question.index)?.picks ?? [] : [], '')
  }

  private addPhoto(): void {
    const uid = this.uid
    if (!uid || !this.online || !this.page?.canAttach) return
    void this.run(async () => {
      const photo = await this.session?.attach(uid)
      if (photo && this.visible && this.uid === uid) this.photos = [...this.photos, photo]
    })
  }

  private async run(action: () => Promise<void>): Promise<void> {
    if (this.busy) return
    this.busy = true
    this.error = ''
    try { await action() }
    catch (error) { if (this.visible) this.error = (error as Error).message || '无法读取待办。' }
    finally { if (this.visible) this.busy = false }
  }

  private async loadList(cursor: string = ''): Promise<void> {
    await this.run(() => this.readList(cursor))
  }

  private async readList(cursor: string = ''): Promise<void> {
    const result = await this.session?.list(cursor)
    if (!result || !this.visible) return
    this.items = cursor ? [...this.items.filter((row) => !result.items.some((item) => item.uid === row.uid)), ...result.items] : result.items
    this.groups = result.groups
    this.statuses = result.statuses
    this.next = result.next
    this.checked = this.checked.filter((uid) => this.items.some((row) => row.uid === uid))
  }

  private toggle(uid: string): void {
    if (this.busy) return
    if (this.checked.includes(uid)) this.checked = this.checked.filter((value) => value !== uid)
    else if (this.checked.length < 200) this.checked = [...this.checked, uid]
  }

  private rowMenu(item: BotItemRow): void {
    if (this.busy || this.checked.length) return
    showOrcaActionSheet(this.getUIContext(), { title: item.title, message: '', sheets: [
      { title: '打开', action: () => this.openItem(item.uid) },
      { title: '选择', action: () => this.toggle(item.uid) },
      { title: '移至', action: () => { this.toggle(item.uid); this.chooseMove() } }
    ] }, this.theme)
  }

  private chooseMove(): void {
    const choices = this.statuses.filter((status) => this.items.some((row) => this.checked.includes(row.uid) && row.status !== status.id))
    if (!choices.length) return
    showOrcaActionSheet(this.getUIContext(), { title: '移至', message: '', sheets: choices
      .map((row: DesktopItem): SheetInfo => ({ title: row.title, action: () => { this.status = row.id; this.note = '' } })) }, this.theme)
  }

  private async move(): Promise<void> {
    if (!this.session || !this.status || !this.checked.length) return
    await this.run(async () => {
      await this.session?.move(this.checked.slice(), this.status, this.note)
      this.checked = []; this.status = ''; this.note = ''
      await this.readList()
    })
  }

  private async readItem(uid: string, before: string = ''): Promise<void> {
    const result = await this.session?.show(uid, before)
    if (!result || !this.visible || this.uid !== uid) return
    if (this.page?.questionId && this.page.questionId !== result.questionId && this.answer.trim()) {
      this.error = '提问已更新。旧回答未发送，已保留为留言草稿。'
      this.draft = [this.draft, this.answer].filter((text) => !!text.trim()).join('\n\n')
      this.answer = ''
    }
    if (this.page?.questionId !== result.questionId) this.resetAsk()
    else {
      const selected = this.page?.questions[this.step]?.index
      this.step = Math.max(0, result.questions.findIndex((question) => question.index === selected))
    }
    this.answer = result.answerDraft
    this.selections = result.selections
    this.otherOpen = result.selections.filter((row) => !!row.other).map((row) => row.index)
    this.page = result
  }

  private async openItem(uid: string, before: string = ''): Promise<void> {
    if (this.busy) return
    this.uid = uid
    await this.run(() => this.readItem(uid, before))
  }

  private async write(action: string, until: number | null = null): Promise<void> {
    const uid = this.uid
    const session = this.session
    if (!uid || !session || !this.page) return
    await this.run(async () => {
      if (action === 'comment') {
        await session.comment(uid, this.draft, '', this.photos.map((photo) => photo.id))
        this.draft = ''; this.photos = []; this.skills = []; this.commentCaret = 0; this.skillRead += 1
      }
      else if (action === 'answer' || action === 'ask') {
        const questionId = this.page?.questionId
        if (!questionId) return
        const images = this.photos.map((photo) => photo.id)
        if (action === 'ask') await session.answer(uid, questionId, this.selections, images)
        else await session.comment(uid, this.answer, questionId, images)
        this.resetAsk()
        this.answer = ''
        this.photos = []
      }
      else if (action === 'status') { await session.status(uid, this.status, this.note); this.status = ''; this.note = '' }
      else await session.snooze(uid, until)
      await this.readItem(uid)
    })
  }

  private chooseStatus(page: BotItemDetails): void {
    showOrcaActionSheet(this.getUIContext(), { title: '更改状态', message: '', sheets: page.statuses.filter((row) => row.id !== page.item.status)
      .map((row: DesktopItem): SheetInfo => ({ title: row.title, action: () => { this.status = row.id; this.note = '' } })) }, this.theme)
  }

  private chooseSnooze(item: BotItemRow): void {
    if (item.snoozedUntil > Date.now()) { void this.write('snooze'); return }
    showOrcaActionSheet(this.getUIContext(), { title: '稍后提醒', message: '', sheets: [
      { title: '1 小时后', action: () => this.write('snooze', Date.now() + 3600000) },
      { title: '明天', action: () => {
        const tomorrow = new Date()
        tomorrow.setDate(tomorrow.getDate() + 1)
        tomorrow.setHours(9, 0, 0, 0)
        void this.write('snooze', tomorrow.getTime())
      } }
    ] }, this.theme)
  }

  @Builder
  private action(label: string, callback: () => void) {
    Button(label, { type: ButtonType.Capsule }).fontSize(13).height(32)
      .fontColor(this.theme.textPrimary).backgroundColor(this.theme.bgRaised).enabled(!this.busy).onClick(callback)
  }

  @Builder
  private list() {
    ForEach(this.groups, (group: DesktopItem) => {
      if (this.items.some((row) => row.status === group.id)) {
        Text(group.title).fontSize(13).fontWeight(FontWeight.Medium).fontColor(this.theme.textSecondary).margin({ top: 8 })
        ForEach(this.items.filter((row) => row.status === group.id), (item: BotItemRow) => {
          Row({ space: 10 }) {
            if (this.checked.length) {
              Text(this.checked.includes(item.uid) ? '✓' : '○').width(22).fontColor(this.theme.textSecondary)
            }
            Column({ space: 4 }) {
              Text(`#${item.number}  ${item.title}`).fontSize(15).fontColor(this.theme.textPrimary)
              if (item.chat) Text(item.chat).fontSize(12).fontColor(this.theme.textMuted)
            }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          }.width('100%').padding(12).borderRadius(10).backgroundColor(this.theme.bgPanel)
            .accessibilitySelected(this.checked.includes(item.uid))
            .onClick(() => this.checked.length ? this.toggle(item.uid) : this.openItem(item.uid))
            .gesture(LongPressGesture().onAction(() => this.rowMenu(item)))
        }, (item: BotItemRow) => item.uid)
      }
    }, (group: DesktopItem) => group.id)
    if (!this.busy && !this.error && !this.items.length) Text('暂无待办').fontColor(this.theme.textMuted)
    if (this.next) this.action('加载更多已关闭待办', () => this.loadList(this.next))
  }

  @Builder
  private detail(page: BotItemDetails) {
    Text(`#${page.item.number}  ${page.item.title}`).fontSize(20).fontWeight(FontWeight.Medium).fontColor(this.theme.textPrimary)
    if (page.item.description) OrcaMarkdown({ content: page.item.description, color: this.theme.textPrimary, surface: this.theme.bgPanel })
    Row({ space: 8 }) {
      this.action(page.item.label, () => this.chooseStatus(page))
      if (page.item.status !== 'done' && page.item.status !== 'canceled') {
        this.action(page.item.snoozedUntil > Date.now() ? '恢复提醒' : '稍后提醒', () => this.chooseSnooze(page.item))
      }
      if (!this.draft.trim() && !this.answer.trim() && !this.hasAnswers() && !this.photos.length && !this.status) {
        this.action('查看对话', () => this.run(async () => {
          const destination = await this.session?.chat(page.item.uid)
          if (this.visible && destination) this.onChat(destination)
        }))
      }
    }.width('100%')
    if (page.item.wait) Text(page.item.wait).fontSize(14).fontColor(this.theme.textSecondary)
    if (page.item.closeNote) Text(page.item.closeNote).fontSize(14).fontColor(this.theme.textSecondary)
    if (page.item.doneMeans) Text(`完成条件：${page.item.doneMeans}`).fontSize(14).fontColor(this.theme.textSecondary)
    if (page.canAttach && this.online) this.action('＋ 相册', () => this.addPhoto())
    ForEach(this.photos, (photo: ChatAttachment) => {
      Row({ space: 8 }) {
        Text(photo.name).fontSize(13).fontColor(this.theme.textSecondary).layoutWeight(1).maxLines(1)
        this.action('移除', () => {
          this.session?.removeAttachment(photo.id)
          this.photos = this.photos.filter((item) => item.id !== photo.id)
        })
      }.width('100%')
    }, (photo: ChatAttachment) => photo.id)
    if (page.questionId && !page.questions.length) {
      Column({ space: 8 }) {
        Text('需要你回答').fontSize(13).fontWeight(FontWeight.Medium).fontColor(this.theme.textSecondary)
        OrcaMarkdown({ content: page.item.question, color: this.theme.textPrimary, surface: this.theme.bgPanel })
        TextArea({ text: this.answer, placeholder: '填写回答…' }).fontColor(this.theme.textPrimary).backgroundColor(this.theme.bgPanel)
          .constraintSize({ minHeight: 42, maxHeight: 150 }).maxLength(8000).enabled(!this.busy && this.online)
          .onChange((value: string) => { this.answer = value; this.saveAnswer() })
        if ((this.answer.trim() || this.photos.length) && this.online) this.action('发送回答', () => this.write('answer'))
      }.width('100%').alignItems(HorizontalAlign.Start).padding(12).borderRadius(10).backgroundColor(this.theme.bgRaised)
    }
    if (this.status) this.moveConfirmation()
    Text('活动').fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.theme.textSecondary).margin({ top: 8 })
    if (page.earlier) this.action('加载更早活动', () => this.openItem(page.item.uid, page.earlier))
    ForEach(page.events, (event: BotItemEvent) => {
      Column({ space: 4 }) {
        Text(`${event.title} · ${new Date(event.at).toLocaleString()}`).fontSize(12).fontColor(this.theme.textSecondary)
        if (event.quote) Text(event.quote).fontSize(12).fontColor(this.theme.textMuted).padding({ left: 8 })
        if (event.detail) OrcaMarkdown({ content: event.detail, color: this.theme.textPrimary, surface: this.theme.bgPanel })
        ForEach(event.answers, (row: BotItemActivityAnswer) => {
          Column({ space: 2 }) {
            OrcaMarkdown({ content: row.question, color: this.theme.textPrimary, surface: this.theme.bgPanel })
            if (row.answer) OrcaMarkdown({ content: row.answer, color: this.theme.textSecondary, surface: this.theme.bgPanel })
          }.width('100%').alignItems(HorizontalAlign.Start).padding({ left: 8 })
        }, (row: BotItemActivityAnswer) => String(row.index))
        ForEach(event.images, (image: ChatImage) => {
          OrcaChatImage({ item: image, color: this.theme.textPrimary, surface: this.theme.bgPanel,
            readImage: (path: string) => this.session?.readImage(page.item.uid, path) ?? Promise.resolve('') })
        }, (image: ChatImage) => image.path)
      }.alignItems(HorizontalAlign.Start).width('100%')
    }, (event: BotItemEvent) => event.id)
  }

  @Builder
  private commentBox(page: BotItemDetails) {
    if (page.canCommentSeparately || this.draft.trim()) {
      if (this.online && this.skills.length) Scroll() {
        Column() {
          ForEach(this.skills, (row: DesktopItem) => {
            Row({ space: 8 }) {
              Text(row.title).fontSize(14).fontColor(this.theme.textPrimary)
              if (row.detail) Text(row.detail).layoutWeight(1).fontSize(12).fontColor(this.theme.textSecondary).maxLines(1)
            }.width('100%').padding(8).accessibilityRole(AccessibilityRoleType.BUTTON).onClick(() => this.pickSkill(row))
          }, (row: DesktopItem) => row.id)
        }.width('100%')
      }.width('100%').constraintSize({ maxHeight: 144 }).backgroundColor(this.theme.bgPanel)
      TextArea({ text: this.draft, placeholder: '写留言…', controller: this.commentInput }).fontColor(this.theme.textPrimary).backgroundColor(this.theme.bgPanel)
        .constraintSize({ minHeight: 42, maxHeight: 150 }).maxLength(8000).enabled(!this.busy)
        .onChange((value: string) => this.changeComment(value)).onTextSelectionChange((start: number, end: number) => {
          const caret = start === end ? end : 0
          if (caret !== this.commentCaret) { this.commentCaret = caret; void this.refreshSkills() }
        })
      if (page.canCommentSeparately && (this.draft.trim() || this.photos.length) && this.online) this.action('发送留言', () => this.write('comment'))
    }
  }

  @Builder
  private askCard(questions: BotItemQuestion[], question: BotItemQuestion) {
    Column({ space: 8 }) {
      if (questions.length > 1) {
        Scroll() {
          Row({ space: 6 }) {
            ForEach(questions, (row: BotItemQuestion, at: number) => {
              Button(`第 ${at + 1} 题${this.hasAnswers(row.index) ? ' ✓' : ''}`).fontSize(12).height(30)
                .backgroundColor(this.step === at ? this.theme.bgRaised : Color.Transparent).fontColor(this.theme.textPrimary)
                .accessibilitySelected(this.step === at).enabled(!this.busy).onClick(() => { this.step = at })
            }, (row: BotItemQuestion) => `${row.index}`)
          }
        }.scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off).width('100%')
      }
      Scroll() {
        Column({ space: 8 }) {
          Row({ space: 8 }) {
            Text(question.title).fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.theme.textPrimary).layoutWeight(1)
            Button('⌄').height(30).backgroundColor(Color.Transparent).fontColor(this.theme.textSecondary)
              .accessibilityText('折叠问题').enabled(!this.busy).onClick(() => { this.askFolded = true })
          }.width('100%')
          ForEach(question.options, (option: BotItemOption) => {
            Row({ space: 8 }) {
              Text(this.hasPick(question.index, option.index) ? '✓' : question.multi ? '□' : '○')
                .width(22).fontColor(this.theme.textSecondary)
              Column({ space: 4 }) {
                Text(option.title + (option.recommended ? ' · 推荐' : '')).fontColor(this.theme.textPrimary).fontSize(14)
                if (option.detail) Text(option.detail).fontColor(this.theme.textSecondary).fontSize(13)
              }.layoutWeight(1).alignItems(HorizontalAlign.Start)
            }.width('100%').padding(8).borderRadius(8).backgroundColor(this.theme.bgRaised)
              .accessibilitySelected(this.hasPick(question.index, option.index)).enabled(!this.busy)
              .onClick(() => this.togglePick(question, option.index))
          }, (option: BotItemOption) => `${question.index}:${option.index}`)
          if (question.options.length) {
            this.action(this.otherOpen.includes(question.index) ? '✓ 其他…' : '其他…', () => this.toggleOther(question))
          }
          if (!question.options.length || this.otherOpen.includes(question.index)) {
            TextArea({ text: this.selections.find((row) => row.index === question.index)?.other ?? '', placeholder: '填写回答…' })
              .fontColor(this.theme.textPrimary).backgroundColor(this.theme.bgRaised).maxLength(8000).enabled(!this.busy)
              .constraintSize({ minHeight: 42, maxHeight: 120 }).onChange((value: string) => {
                this.saveSelection(question.index, this.selections.find((row) => row.index === question.index)?.picks ?? [], value)
              })
          }
        }.width('100%').alignItems(HorizontalAlign.Start)
      }.width('100%').align(Alignment.TopStart).constraintSize({ maxHeight: 224 })
      Row({ space: 8 }) {
        this.action('暂不回答', () => { this.askFolded = true })
        Text(questions.length > 1 ? `${this.step + 1}/${questions.length}` : '')
          .fontSize(12).fontColor(this.theme.textSecondary).layoutWeight(1).textAlign(TextAlign.Center)
        if (this.step + 1 < questions.length) this.action(this.hasAnswers(question.index) ? '下一题' : '跳过', () => { this.step++ })
        else {
          Button('发送').height(32).fontSize(13).fontColor(this.theme.bgBase).backgroundColor(this.theme.textPrimary)
            .enabled(!this.busy && this.online && this.hasAnswers()).onClick(() => { void this.write('ask') })
        }
      }.width('100%')
    }.width('100%').padding(12).borderRadius(12).backgroundColor(this.theme.bgPanel)
  }

  @Builder
  private detailComposer(page: BotItemDetails) {
    Column({ space: 8 }) {
      if (page.questions.length && !this.askFolded && this.online) {
        this.askCard(page.questions, page.questions[this.step])
      } else {
        if (page.questions.length) this.action(page.questions[0].title, () => { this.askFolded = false })
        this.commentBox(page)
      }
    }.width('100%').alignItems(HorizontalAlign.Start).padding({ left: 14, right: 14, bottom: 8 })
  }

  @Builder
  private moveConfirmation() {
    Column({ space: 8 }) {
      Text(this.statuses.find((row) => row.id === this.status)?.title ?? '').fontColor(this.theme.textPrimary)
      if (this.status === 'waiting' || this.status === 'canceled') {
        TextInput({ text: this.note, placeholder: this.status === 'waiting' ? '等待什么？' : '原因（可选）' })
          .fontColor(this.theme.textPrimary).backgroundColor(this.theme.bgPanel).maxLength(200)
          .enabled(!this.busy).onChange((text: string) => { this.note = text })
      }
      Row({ space: 8 }) {
        this.action('取消', () => { this.status = ''; this.note = '' })
        this.action('确认', () => this.uid ? this.write('status') : this.move())
      }
    }.alignItems(HorizontalAlign.Start).width('100%')
  }

  build() {
    Column() {
      Row({ space: 10 }) {
        this.action('返回', () => this.back())
        Text(this.uid ? '待办详情' : this.name).fontSize(17).fontWeight(FontWeight.Medium).fontColor(this.theme.textPrimary).layoutWeight(1)
        if (this.tab === 'items') this.action('刷新', () => this.uid ? this.openItem(this.uid) : this.loadList())
      }.padding(12).width('100%')
      if (!this.uid && this.chats) {
        Row({ space: 6 }) {
          ForEach(this.openFiles ? ['items', 'chats', 'files'] : ['items', 'chats'], (item: string) => {
            Button(item === 'items' ? '待办' : item === 'chats' ? '对话' : '文件').layoutWeight(1).height(34).fontSize(14)
              .backgroundColor(item === this.tab ? this.theme.bgRaised : Color.Transparent).fontColor(this.theme.textPrimary)
              .enabled(!this.busy).accessibilitySelected(item === this.tab).onClick(() => {
                this.checked = []; this.status = ''; this.note = ''
                if (item === 'files') this.openFiles?.()
                else { this.tab = item; if (item === 'items') void this.loadList() }
              })
          }, (item: string) => item)
        }.width('100%').padding({ left: 14, right: 14, bottom: 4 })
      }
      if (this.tab === 'chats') {
        OrcaBotChats({ session: this.chats, theme: this.theme, online: this.online, onOpen: this.onChat })
      } else {
      Scroll() {
        Column({ space: 10 }) {
          if (this.page) this.detail(this.page)
          else if (!this.uid) this.list()
          if (this.busy) LoadingProgress().width(24).height(24)
          if (this.error) Text(this.error).fontSize(13).fontColor(this.theme.statusRed).width('100%')
        }.width('100%').alignItems(HorizontalAlign.Start).padding(14)
      }.layoutWeight(1).width('100%').align(Alignment.TopStart)
      if (this.page) this.detailComposer(this.page)
      if (!this.uid && this.checked.length) {
        Column({ space: 8 }) {
          if (this.status) this.moveConfirmation()
          Row({ space: 8 }) {
            Text(`已选 ${this.checked.length} 项`).fontColor(this.theme.textPrimary).layoutWeight(1)
            this.action('移至', () => this.chooseMove())
            this.action('×', () => { this.checked = []; this.status = ''; this.note = '' })
          }.width('100%')
        }.padding(12).margin({ left: 12, right: 12, bottom: 8 }).borderRadius(22).backgroundColor(this.theme.bgPanel)
      }
      }
    }.width('100%').layoutWeight(1)
  }
}
