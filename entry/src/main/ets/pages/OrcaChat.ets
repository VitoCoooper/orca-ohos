import { showOrcaAlertDialog } from '../theme/OrcaAlertDialog'
import { ChatTail } from '../orca/ChatTail'
import pasteboard from '@ohos.pasteboard'
import { ChatAccountUsage, ChatAnswer, ChatAttachment, ChatGoal, ChatImage, ChatMcpRow, ChatMcpView, ChatOption, ChatPrompt, ChatQueueEdit, ChatQueueImage, ChatRow, ChatSession, ChatSnapshot, ChatTool, ChatUsageLimit, appendNativeChatQuote, formatNativeChatQuote, TerminalTranscriptSession,
  botMentionDisplay, ChatBotMention, chatFileMention, ChatMail, ChatMailDestination, ChatQueuedMessage, ChatSelection, DesktopItem, draftAfterShownEdit,
  ChatFileTarget, draftOffset, HomeUsageMeter, insertChatFileMention, shownOffset, vibrate } from '../orca/mobile'
import { ORCA_DARK_THEME, OrcaTheme } from '../theme/OrcaTheme'
import { showOrcaActionSheet } from '../theme/OrcaActionSheet'
import { OrcaButtonStyle, orcaButton } from '../theme/OrcaButtonStyle'
import { OrcaMarkdown } from './OrcaMarkdown'
import { OrcaChatImage } from './OrcaChatImage'
import { OrcaImagePreview } from './OrcaImagePreview'
import { OrcaChatPrompt } from './OrcaChatPrompt'
import { OrcaGoogleSetupChoice } from './OrcaGoogleSetupChoice'
import { OrcaChatToolDetail } from './OrcaChatToolDetail'
import { OrcaUsageMeter } from './OrcaUsageMeter'

class ChatRows implements IDataSource {
  private rows: ChatRow[] = []
  private listeners = new Set<DataChangeListener>()

  totalCount(): number { return this.rows.length }
  getData(index: number): ChatRow { return this.rows[index] }
  registerDataChangeListener(listener: DataChangeListener): void { this.listeners.add(listener) }
  unregisterDataChangeListener(listener: DataChangeListener): void { this.listeners.delete(listener) }

  apply(rows: ChatRow[]): void {
    const previous = this.rows
    this.rows = rows
    const firstId = previous[0]?.id
    const addedBefore = firstId === undefined ? 0 : rows.findIndex((row) => row.id === firstId)
    if (addedBefore < 0 || previous.some((row, index) => row.id !== rows[index + addedBefore]?.id)) {
      this.listeners.forEach((listener) => listener.onDataReloaded())
      return
    }
    for (let index = 0; index < rows.length; index++) {
      const prior = previous[index - addedBefore]
      if (!prior) this.listeners.forEach((listener) => listener.onDataAdd(index))
      else if (prior.revision !== rows[index].revision || prior.canFork !== rows[index].canFork || prior.continueTurnId !== rows[index].continueTurnId ||
        prior.toolKey !== rows[index].toolKey || prior.eventKey !== rows[index].eventKey || prior.title !== rows[index].title || prior.collapsible !== rows[index].collapsible ||
        (prior.mail?.queueId && (prior.text !== rows[index].text || prior.mail.canSend !== rows[index].mail?.canSend ||
          prior.mail.canEdit !== rows[index].mail?.canEdit))) {
        this.listeners.forEach((listener) => listener.onDataChange(index))
      }
    }
  }
}

@Component
export struct OrcaChat {
  @Prop @Watch('updateRows') snapshot?: ChatSnapshot = undefined
  @Prop @Watch('restoreDraft') chat?: ChatSession = undefined
  @Prop @Watch('restoreDraft') terminalChat?: TerminalTranscriptSession = undefined
  onTerminal: () => void = () => {}
  @Prop sessionKey: string = ''
  @Prop @Watch('changeSession') paneEpoch: number = 0
  @Prop @Watch('goBack') backRequest: number = 0
  @Prop @Watch('applyPrefill') initialDraft: string = ''
  @Prop @Watch('checkForeground') foreground: boolean = true
  @Prop color: string = '#F0F0F0'
  @Prop muted: string = '#A3A3A3'
  @Prop surface: string = '#1E1E1E'
  @Prop theme: OrcaTheme = ORCA_DARK_THEME
  @Prop fontSize: number = 14
  @Prop fontFace: string = 'sans-serif'
  @Prop lineHeight: number = 21
  @State private draft: string = ''
  @State private sending: boolean = false
  @State private sendError: string = ''
  @State private openTools: string[] = []
  @State private visibleRows: number = 0
  @State private tail: ChatTail = new ChatTail()
  private viewportHeight: number = 0
  @State private attachments: ChatAttachment[] = []
  @State private pendingAttachment?: ChatAttachment = undefined
  @State private attachmentPreview?: ChatAttachment = undefined
  @State private addToMessageOpen: boolean = false
  @State private attachmentPreviewOpen: boolean = false
  private afterAddToMessage: () => void = () => {}
  @State private dictating: boolean = false
  @State private startingVoice: boolean = false
  @State private voicePreview: string = ''
  @State private showOptions: boolean = false
  @State private optionsBusy: boolean = false
  @State private optionRows: ChatOption[] = []
  @State private optionNotice: string = ''
  @State private commands: DesktopItem[] = []
  @State private commandsOpenedFromSheet: boolean = false
  @State private commandsLoading: boolean = false
  @State private commandNotice: string = ''
  @State private skillMenuOpen: boolean = false
  @State private skillsOpenedFromSheet: boolean = false
  @State private fileQuery: string | null = null
  @State private fileMatches: DesktopItem[] = []
  @State private fileLoading: boolean = false
  @State private fileError: string = ''
  @State private botMatches: ChatBotMention[] = []
  @State private botDrill?: ChatBotMention = undefined
  @State private botLoading: boolean = false
  @State private botError: string = ''
  private botPrefix: string = ''
  private botTrigger: number = -1
  @State private queueBusy: boolean = false
  @State private queueEditing: string = ''
  @State private queueEditText: string = ''
  @State private queueEditImages: ChatQueueImage[] = []
  @State private canEditQueueImages: boolean = false
  @State private goalExpanded: boolean = false
  @State private goalEditing: boolean = false
  @State private goalDraft: string = ''
  @State private mcpOpen: boolean = false
  @State private mcpView?: ChatMcpView = undefined
  @State private mcpBusy: boolean = false
  @State private mcpError: string = ''
  @State private mcpCallback: string = ''
  private mcpEpoch: number = 0
  @State private usageOpen: boolean = false
  @State private usageBusy: boolean = false
  @State private usageError: string = ''
  @State private usage?: ChatAccountUsage = undefined
  private usageEpoch: number = 0
  onFork: (sessionId: string) => void = () => {}
  onSwitchAccount: () => void = () => {}
  onFontSizeChange: (size: number) => void = () => {}
  report: (message: string) => void = () => {}
  private pinchStartSize: number = 14
  private pinchLastSize: number = 14
  onLink: (value: string) => void = () => {}
  onFile: (target: ChatFileTarget) => void = () => {}
  onMail: (target: ChatMailDestination) => void = () => {}
  onPrefill: (session: string, draft: string) => void = () => {}
  onBack: () => void = () => {}
  private rows = new ChatRows()
  private scroller = new Scroller()
  private voiceEpoch: number = 0
  private commandEpoch: number = 0
  private fileEpoch: number = 0
  private fileTimer: number = -1
  private caret: number = 0
  private shownSelection: ChatSelection = { start: 0, end: 0 }
  private draftInput = new TextAreaController()
  private queueInput = new TextAreaController()
  private queueCaret: number = 0
  private draftRevision: number = 0
  private mailRequest: number = 0

  aboutToAppear(): void { this.updateRows(); this.restoreDraft() }

  private restoreDraft(): void {
    const epoch = this.paneEpoch
    const revision = this.draftRevision
    void Promise.resolve().then(async () => {
      const chat = this.chat ?? this.terminalChat
      if (!chat || epoch !== this.paneEpoch || revision !== this.draftRevision) return
      if (this.initialDraft) { this.applyPrefill(); return }
      try {
        let sent = false
        const text = await chat.readDraft(() => {
          sent = true
          if (epoch === this.paneEpoch && revision === this.draftRevision && chat === (this.chat ?? this.terminalChat)) {
            this.changeDraft('', false)
          }
        })
        if (!sent && epoch === this.paneEpoch && revision === this.draftRevision && chat === (this.chat ?? this.terminalChat)) {
          this.draft = text
          this.placeCaret(text.length, false)
          if (this.isCommandMenu(text)) void this.readCommands()
        }
      } catch {
        if (epoch === this.paneEpoch && revision === this.draftRevision && chat === (this.chat ?? this.terminalChat)) {
          this.sendError = '无法读取本机草稿。'
        }
      }
    })
  }

  private saveDraft(value: string): void {
    const revision = ++this.draftRevision
    const chat = this.chat ?? this.terminalChat
    chat?.saveDraft(value).catch(() => {
      if (this.draftRevision === revision) this.sendError = '未能保存本机草稿。'
    })
  }

  private applyPrefill(): void {
    if (!this.initialDraft || !this.sessionKey || !this.chat) return
    const key = this.sessionKey
    const text = this.initialDraft
    this.draft = text
    this.placeCaret(text.length)
    this.saveDraft(text)
    setTimeout(() => this.onPrefill(key, text), 0)
  }
  aboutToDisappear(): void { this.draftRevision += 1; this.mailRequest += 1; this.cancelVoice(); this.commandEpoch += 1; this.closeFileMenu(); this.closeMcp(); this.closeUsage(); this.chat?.cancelQueueEdit() }

  private goBack(): void {
    if (this.usageOpen) { this.closeUsage(); return }
    if (this.commandsOpenedFromSheet) { this.commandsOpenedFromSheet = false; return }
    if (this.fileQuery !== null) { this.closeFileMenu(); return }
    if (this.queueEditing) { if (!this.queueBusy) this.closeQueueEdit(); return }
    if (this.mcpOpen) { this.closeMcp(); return }
    if (this.goalEditing) { if (!this.sending) this.goalEditing = false; return }
    if (this.showOptions) { this.showOptions = false; return }
    this.onBack()
  }

  private checkForeground(): void { if (!this.foreground) this.cancelVoice() }

  private async openChatFile(location: string): Promise<void> {
    const chat = this.chat ?? this.terminalChat
    const epoch = this.paneEpoch
    if (!chat || (!this.terminalChat && !this.snapshot?.canSend)) return
    const target = await chat.resolveFileLink(location).catch(() => null)
    if (epoch !== this.paneEpoch || chat !== (this.chat ?? this.terminalChat) || !this.foreground) return
    if (target) this.onFile(target)
    else this.report('桌面未确认此文件可打开。')
  }

  private async openMailSender(row: ChatRow, index: number): Promise<void> {
    const chat = this.chat
    const epoch = this.paneEpoch
    const request = ++this.mailRequest
    const current = () => this.chat === chat && this.paneEpoch === epoch && this.mailRequest === request && this.foreground
    if (!chat || !this.snapshot?.canSend) return
    try {
      const target = await chat.openMailSender(row.id, index, current)
      if (current()) this.onMail(target)
    } catch (error) { if (current()) this.report((error as Error).message || '无法打开发件人的会话。') }
  }

  private mailQueue(row: ChatRow, mail: ChatMail): ChatQueuedMessage {
    return { id: mail.queueId, text: row.text, images: row.images ?? [], hold: '', steer: this.snapshot?.working === true,
      canSend: mail.canSend, canEdit: mail.canEdit }
  }

  private cancelVoice(): void {
    this.voiceEpoch += 1
    if (this.dictating || this.startingVoice) void (this.chat ?? this.terminalChat)?.dictation.cancel()
    this.dictating = false
    this.startingVoice = false
    this.voicePreview = ''
  }

  private async voice(): Promise<void> {
    const chat = this.chat ?? this.terminalChat
    if (!chat || !this.foreground || this.startingVoice) return
    const epoch = ++this.voiceEpoch
    this.startingVoice = true
    this.sendError = ''
    try {
      if (this.dictating) {
        const fallback = this.voicePreview.trim()
        const text = (await chat.dictation.finish()).trim() || fallback
        if (epoch !== this.voiceEpoch) return
        this.dictating = false
        this.voicePreview = ''
        if (text) this.changeDraft(this.draft.trimEnd() ? `${this.draft.trimEnd()} ${text}` : text)
        else {
          this.sendError = '没有识别到文字，请靠近麦克风重试。'
          this.report('没有识别到文字。')
        }
      } else {
        this.voicePreview = ''
        await chat.dictation.start((text: string) => {
          if (epoch === this.voiceEpoch) this.voicePreview = text
        })
        if (epoch === this.voiceEpoch) this.dictating = true
      }
    } catch (error) {
      if (epoch !== this.voiceEpoch) return
      this.dictating = false
      this.voicePreview = ''
      const message = (error as Error).message || '无法进行语音转写。'
      this.sendError = message
      this.report(message)
    } finally { if (epoch === this.voiceEpoch) this.startingVoice = false }
  }

  private updateRows(): void {
    this.applyVisibleRows()
    this.pinToTail()
  }

  private pinToTail(): void {
    if (this.tail.following && this.visibleRows && this.viewportHeight > 0) {
      this.scroller.scrollToIndex(this.visibleRows - 1, false, ScrollAlign.END)
    }
  }

  private jumpToTail(): void {
    this.tail.jump()
    this.pinToTail()
  }

  private measureTail(byReader: boolean): void {
    if (!this.visibleRows || this.viewportHeight <= 0) return
    // 最后一行可能高于整个视口。看见这一行并不代表已读到底部。
    try {
      const rect = this.scroller.getItemRect(this.visibleRows - 1)
      const remaining = this.scroller.isAtEnd() ? 0 :
        rect.height > 0 ? rect.y + rect.height - this.viewportHeight : Infinity
      this.tail.measure(remaining, byReader)
    } catch {
      // 切换会话时列表可能已解绑，保留上次滚动意图。
    }
  }

  private applyVisibleRows(): void {
    const items = (this.snapshot?.items ?? []).filter((row) => !row.folded || this.openTools.includes(`turn:${row.turnKey}`))
    this.visibleRows = items.length
    this.rows.apply(items)
  }

  private changeSession(): void {
    this.cancelVoice()
    this.draftRevision += 1
    this.openTools = []
    this.draft = ''
    this.sending = false
    this.sendError = ''
    this.queueBusy = false
    this.queueEditing = ''
    this.queueEditText = ''
    this.queueEditImages = []
    this.canEditQueueImages = false
    this.jumpToTail()
    this.attachments = []
    this.pendingAttachment = undefined
    this.attachmentPreview = undefined
    this.attachmentPreviewOpen = false
    this.addToMessageOpen = false
    this.afterAddToMessage = () => {}
    this.showOptions = false
    this.optionsBusy = false
    this.optionRows = []
    this.optionNotice = ''
    this.commandEpoch += 1
    this.commands = []
    this.commandsOpenedFromSheet = false
    this.commandsLoading = false
    this.commandNotice = ''
    this.closeFileMenu()
    this.placeCaret(0, false)
    this.goalExpanded = false
    this.goalEditing = false
    this.goalDraft = ''
    this.closeMcp()
    this.closeUsage()
    this.restoreDraft()
  }

  private async queueAction(action: string, id: string = '', neighbor: string = ''): Promise<void> {
    const chat = this.chat
    if (!chat || this.queueBusy || this.sending || !this.snapshot?.canSend) return
    const key = this.sessionKey
    this.queueBusy = true
    try { await chat.queueAction(action, id, neighbor) }
    catch (error) { if (this.sessionKey === key && this.chat === chat) this.report((error as Error).message) }
    finally { if (this.sessionKey === key && this.chat === chat) this.queueBusy = false }
  }

  private confirmQueueDelete(row: ChatQueuedMessage): void {
    const key = this.sessionKey
    showOrcaAlertDialog(this.getUIContext(), { title: '删除排队消息？', message: row.text || '图片消息',
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: '删除', action: () => { if (key === this.sessionKey) this.queueAction('delete', row.id) } } })
  }

  private async editQueue(row: ChatQueuedMessage): Promise<void> {
    const chat = this.chat
    if (!chat || this.queueBusy || this.queueEditing) return
    const key = this.sessionKey
    this.queueBusy = true
    try {
      const edit = await chat.beginQueueEdit(row.id)
      if (this.sessionKey === key && this.chat === chat) {
        this.closeFileMenu()
        this.queueEditing = row.id
        this.applyQueueEdit(edit)
      }
    } catch (error) { if (this.sessionKey === key && this.chat === chat) this.report((error as Error).message) }
    finally { if (this.sessionKey === key && this.chat === chat) this.queueBusy = false }
  }

  private applyQueueEdit(edit: ChatQueueEdit): void {
    this.closeFileMenu()
    this.queueEditText = edit.text
    this.queueCaret = edit.text.length
    this.queueEditImages = edit.images
    this.canEditQueueImages = edit.canEditImages
  }

  private removeQueueImage(image: ChatQueueImage): void {
    if (!this.chat || !this.queueEditing || this.queueBusy) return
    try { this.applyQueueEdit(this.chat.removeQueueImage(this.queueEditing, image.id, this.queueEditText)) }
    catch (error) { this.report((error as Error).message) }
  }

  private async addQueueImage(source: string): Promise<void> {
    const chat = this.chat
    const id = this.queueEditing
    const key = this.sessionKey
    if (!chat || !id || this.queueBusy || !this.canEditQueueImages) return
    this.queueBusy = true
    try {
      const edit = await chat.addQueueImage(id, source, this.queueEditText)
      if (this.sessionKey === key && this.chat === chat && this.queueEditing === id) this.applyQueueEdit(edit)
    } catch (error) {
      if (this.sessionKey === key && this.chat === chat) this.report((error as Error).message)
    } finally { if (this.sessionKey === key && this.chat === chat) this.queueBusy = false }
  }

  private chooseQueueImage(): void {
    showOrcaActionSheet(this.getUIContext(), { title: '添加图片', message: '', sheets: [
      { title: '从相册选择', action: () => this.addQueueImage('library') },
      { title: '从文件选择', action: () => this.addQueueImage('files') }
    ] }, this.theme)
  }

  private closeQueueEdit(): void {
    this.chat?.cancelQueueEdit()
    this.closeFileMenu()
    this.queueEditing = ''
    this.queueEditText = ''
    this.queueEditImages = []
    this.canEditQueueImages = false
  }

  private async saveQueueEdit(): Promise<void> {
    const chat = this.chat
    if (!chat || !this.queueEditing || this.queueBusy || !this.snapshot?.canSend) return
    const key = this.sessionKey
    this.queueBusy = true
    try {
      await chat.saveQueueEdit(this.queueEditing, this.queueEditText)
      if (this.sessionKey === key && this.chat === chat) this.closeQueueEdit()
    } catch (error) { if (this.sessionKey === key && this.chat === chat) this.report((error as Error).message) }
    finally { if (this.sessionKey === key && this.chat === chat) this.queueBusy = false }
  }

  @Builder
  private queueTray(rows: ChatQueuedMessage[]) {
    Scroll() {
      Column({ space: 6 }) {
        Row({ space: 6 }) {
          Text(this.snapshot?.queuePaused ? `队列已暂停 · ${rows.length}` : `排队消息 · ${rows.length}`)
            .fontSize(13).fontColor(this.theme.textSecondary).layoutWeight(1)
          if (rows.length >= 2 && (this.snapshot?.canSendAllQueue || this.snapshot?.queueSendAllBlock)) {
            Button('全部发送', { type: ButtonType.Normal })
              .attributeModifier(new OrcaButtonStyle(
                this.snapshot?.canSendAllQueue ? this.theme.primaryButtonFg : this.theme.textMuted,
                this.snapshot?.canSendAllQueue ? this.theme.primaryButtonBg : this.theme.bgRaised,
                32,
                13
              ))
              .enabled(this.snapshot?.canSendAllQueue === true && !this.queueBusy && !this.sending)
              .onClick(() => this.queueAction('sendAll'))
          }
          if (this.snapshot?.queuePaused) Button('恢复队列', { type: ButtonType.Normal })
            .attributeModifier(new OrcaButtonStyle(this.theme.textPrimary, this.theme.bgRaised, 32, 13))
            .enabled(!this.queueBusy && !this.sending).onClick(() => this.queueAction('resume'))
        }.width('100%')
        ForEach(rows, (row: ChatQueuedMessage, index: number) => {
          Column({ space: 5 }) {
            Text(row.text || (row.images.length ? `${row.images.length} 张图片` : '消息')).fontSize(14).fontColor(this.theme.textPrimary)
              .maxLines(3).width('100%')
            if (row.text && row.images.length) Text(`${row.images.length} 张图片`).fontSize(12).fontColor(this.theme.textSecondary)
            if (row.hold === 'paused' || row.hold === 'returned') {
              Text('等待重试').fontSize(12).fontColor(this.theme.textSecondary)
            }
            Flex({ wrap: FlexWrap.Wrap }) {
              Button(row.steer ? '引导' : '立即发送', { type: ButtonType.Normal })
                .attributeModifier(new OrcaButtonStyle(this.theme.textPrimary, this.theme.bgRaised, 32, 13))
                .enabled(row.canSend && !this.queueBusy && !this.sending).onClick(() => this.queueAction('send', row.id))
              if (row.canEdit) Button('编辑', { type: ButtonType.Normal })
                .attributeModifier(new OrcaButtonStyle(this.theme.textSecondary, Color.Transparent, 32, 13))
                .enabled(!this.queueBusy && !this.sending).onClick(() => this.editQueue(row))
              if (this.snapshot?.canMoveQueue && index > 0) Button('上移', { type: ButtonType.Normal })
                .attributeModifier(new OrcaButtonStyle(this.theme.textSecondary, Color.Transparent, 32, 13))
                .enabled(!this.queueBusy && !this.sending).onClick(() => this.queueAction('up', row.id, rows[index - 1].id))
              if (this.snapshot?.canMoveQueue && index + 1 < rows.length) Button('下移', { type: ButtonType.Normal })
                .attributeModifier(new OrcaButtonStyle(this.theme.textSecondary, Color.Transparent, 32, 13))
                .enabled(!this.queueBusy && !this.sending).onClick(() => this.queueAction('down', row.id, rows[index + 1].id))
              Button('删除', { type: ButtonType.Normal })
                .attributeModifier(new OrcaButtonStyle(this.theme.statusRed, Color.Transparent, 32, 13))
                .enabled(!this.queueBusy && !this.sending).onClick(() => this.confirmQueueDelete(row))
            }.width('100%')
          }.alignItems(HorizontalAlign.Start).width('100%').padding(8).backgroundColor(this.theme.chatPanel).borderRadius(10)
        }, (row: ChatQueuedMessage, index: number) => JSON.stringify([row.id, index, row.text, row.hold, row.canSend, row.steer, row.canEdit, row.images.length]))
      }.width('100%').padding(8).alignItems(HorizontalAlign.Start)
    }.width('100%').constraintSize({ maxHeight: 180 }).align(Alignment.TopStart)
  }

  private isCommandMenu(value: string): boolean { return /^\/\S*$/.test(value) }

  private placeCaret(caret: number, move: boolean = true): void {
    this.caret = caret
    const position = shownOffset(botMentionDisplay(this.draft), caret)
    this.shownSelection = { start: position, end: position }
    if (!move) return
    const revision = this.draftRevision
    const epoch = this.paneEpoch
    setTimeout(() => {
      if (revision === this.draftRevision && epoch === this.paneEpoch) this.draftInput.caretPosition(position)
    }, 0)
  }

  private editShownDraft(value: string): void {
    const display = botMentionDisplay(this.draft)
    if (value === display.text) return
    this.commandsOpenedFromSheet = false
    const edit = draftAfterShownEdit(this.draft, display, value, this.shownSelection)
    this.changeDraft(edit.draft, true, edit.caret, botMentionDisplay(edit.draft).text !== value)
  }

  private changeDraft(value: string, persist: boolean = true, caret: number = value.length, moveCaret: boolean = true): void {
    const hadMenu = this.isCommandMenu(this.draft)
    if (value !== this.draft) {
      if (persist) this.saveDraft(value)
      else this.draftRevision += 1
    }
    this.draft = value
    this.placeCaret(caret, moveCaret)
    this.updateFileMenu()
    if (this.isCommandMenu(value)) {
      if (!hadMenu) this.readCommands()
    } else {
      this.commandEpoch += 1
      this.commandsLoading = false
      this.commandNotice = ''
    }
  }

  private changeQueueText(value: string): void {
    if (value !== this.queueEditText) {
      let tail = 0
      while (tail < Math.min(this.queueEditText.length, value.length) &&
        this.queueEditText[this.queueEditText.length - 1 - tail] === value[value.length - 1 - tail]) tail += 1
      this.queueCaret = value.length - tail
    }
    this.queueEditText = value
    this.updateFileMenu()
  }

  private closeFileMenu(): void {
    this.botDrill = undefined
    this.clearFileMenuRows()
  }

  private clearFileMenuRows(): void {
    clearTimeout(this.fileTimer)
    this.fileEpoch += 1
    this.fileQuery = null
    this.skillMenuOpen = false
    this.skillsOpenedFromSheet = false
    this.fileLoading = false
    this.fileMatches = []
    this.fileError = ''
    this.botMatches = []
    this.botLoading = false
    this.botError = ''
  }

  private updateFileMenu(force: boolean = false): void {
    const chat = this.chat
    const editing = this.queueEditing
    const text = editing ? this.queueEditText : this.draft
    const caret = editing ? this.queueCaret : this.caret
    const skill = (editing ? chat?.queueSkillQuery(text, caret) : chat?.skillQuery(text, caret)) ?? null
    let mention = editing ? null : chat?.mentionQuery(text, caret, this.botDrill ? this.botPrefix : undefined) ?? null
    if (this.botDrill && (mention === null || !mention.startsWith(this.botPrefix) || caret - mention.length - 1 !== this.botTrigger)) {
      this.botDrill = undefined
      force = true
      mention = editing ? null : chat?.mentionQuery(text, caret) ?? null
    }
    const file = chatFileMention(text, caret)
    const query = skill ?? mention ?? file
    if (query === this.fileQuery && (skill !== null) === this.skillMenuOpen && !force) return
    const skillsOnly = this.skillsOpenedFromSheet && !editing && skill !== null
    this.clearFileMenuRows()
    if (!chat || query === null) return
    this.skillsOpenedFromSheet = skillsOnly
    const ticket = this.fileEpoch
    const drill = this.botDrill
    this.fileQuery = query
    this.skillMenuOpen = skill !== null
    this.fileLoading = !drill && (skill !== null || file !== null)
    this.botLoading = !editing && skill === null
    this.fileTimer = setTimeout(() => {
      if (!drill && (skill !== null || file !== null)) {
        const read = skill === null ? chat.findFiles(file ?? '') :
          editing ? chat.queueSkills(editing, text, caret) : chat.skills(text, caret)
        read.then((rows: DesktopItem[]) => {
          if (this.fileEpoch === ticket) this.fileMatches = rows
        }).catch((error: Error) => {
          if (this.fileEpoch === ticket) this.fileError = error.message
        }).finally(() => { if (this.fileEpoch === ticket) this.fileLoading = false })
      }
      if (!editing && skill === null) chat.mentionBots(query, drill?.botId ?? '', this.botPrefix).then((rows: ChatBotMention[]) => {
        if (this.fileEpoch === ticket) this.botMatches = rows
      }).catch((error: Error) => {
        if (this.fileEpoch === ticket && drill) this.botError = error.message
      }).finally(() => { if (this.fileEpoch === ticket) this.botLoading = false })
    }, 120)
  }

  private openBotMentions(bot: ChatBotMention): void {
    const query = this.chat?.mentionQuery(this.draft, this.caret) ?? null
    if (!bot.chats || query === null || query !== this.fileQuery) return
    this.botDrill = bot
    this.botPrefix = query
    this.botTrigger = this.caret - query.length - 1
    this.updateFileMenu(true)
  }

  private pickBotMention(bot: ChatBotMention): void {
    const chat = this.chat
    if (!chat || this.sending || !bot.enabled) return
    const drill = this.botDrill
    const prefix = drill ? this.botPrefix : undefined
    const query = chat.mentionQuery(this.draft, this.caret, prefix)
    if (query === null || query !== this.fileQuery || (drill && this.caret - query.length - 1 !== this.botTrigger)) return
    if (bot.own) { this.openBotMentions(bot); return }
    try {
      const next = chat.pickMention(this.draft, this.caret, bot.id, prefix)
      this.closeFileMenu()
      if (next.draft !== this.draft) this.changeDraft(next.draft, true, next.caret)
    } catch (error) { this.report((error as Error).message) }
  }

  private pickFile(file: DesktopItem): void {
    if (this.sending || this.queueBusy || this.fileQuery === null) return
    if (this.queueEditing) {
      const chat = this.chat
      const text = this.queueEditText
      const caret = this.queueCaret
      const query = this.skillMenuOpen ? chat?.queueSkillQuery(text, caret) : chatFileMention(text, caret)
      if (!chat || query !== this.fileQuery) return
      try {
        const next = this.skillMenuOpen ? chat.pickQueueSkill(this.queueEditing, text, caret, file.id) : insertChatFileMention(text, caret, file.id)
        this.closeFileMenu()
        this.queueEditText = next.draft
        this.queueCaret = next.caret
        setTimeout(() => this.queueInput.caretPosition(next.caret), 0)
      } catch (error) { this.report((error as Error).message) }
      return
    }
    if (this.skillMenuOpen) {
      const chat = this.chat
      if (!chat || file.enabled === false || chat.skillQuery(this.draft, this.caret) !== this.fileQuery) return
      try {
        const next = chat.pickSkill(this.draft, this.caret, file.id)
        this.closeFileMenu()
        this.focusComposer()
        if (this.draft === next.draft) this.saveDraft(next.draft)
        this.changeDraft(next.draft, true, next.caret)
      } catch (error) { this.report((error as Error).message) }
      return
    }
    if (chatFileMention(this.draft, this.caret) !== this.fileQuery) return
    const next = insertChatFileMention(this.draft, this.caret, file.id)
    this.closeFileMenu()
    this.changeDraft(next.draft, true, next.caret)
  }

  @Builder
  private fileMenu() {
    Scroll() {
      Column({ space: 6 }) {
        if (this.botDrill) {
          Text(`‹  ${this.botDrill.title}`).fontColor(this.theme.textSecondary).fontSize(14).width('100%').padding(8)
            .accessibilityDescription('返回 Bot 列表').onClick(() => { this.botDrill = undefined; this.updateFileMenu(true) })
        }
        ForEach(this.botMatches, (bot: ChatBotMention) => {
          Row({ space: 8 }) {
            Column({ space: 2 }) {
              Text(bot.title).fontColor(bot.enabled ? this.theme.textPrimary : this.theme.textMuted).fontSize(14).maxLines(1)
              if (bot.detail) Text(bot.detail).fontColor(this.theme.textSecondary).fontSize(12).maxLines(1)
            }.alignItems(HorizontalAlign.Start).layoutWeight(1).padding(8).enabled(bot.enabled).onClick(() => this.pickBotMention(bot))
            if (bot.chats) Text('›').fontColor(this.theme.textSecondary).fontSize(18).padding(8)
              .accessibilityDescription(`查看 ${bot.title} 的对话`).onClick(() => this.openBotMentions(bot))
          }.width('100%')
        }, (bot: ChatBotMention) => bot.id)
        if (this.botDrill) {
          if (this.botLoading) LoadingProgress().width(22).height(22)
          else if (this.botError) {
            Text(this.botError).fontColor(this.theme.textSecondary).fontSize(13)
            this.inlineAction('重试', true, () => this.updateFileMenu(true))
          } else if (!this.botMatches.length) Text('没有匹配的对话').fontColor(this.theme.textSecondary).fontSize(13)
        } else if (this.fileLoading || (this.botLoading && !this.fileMatches.length)) LoadingProgress().width(22).height(22)
        else if (this.fileError) {
          Text(this.fileError).fontColor(this.theme.textSecondary).fontSize(13)
          this.inlineAction('重试', true, () => this.updateFileMenu(true))
        } else if (!this.fileMatches.length && !this.botMatches.length) Text(this.skillMenuOpen ? '没有匹配的技能' : '没有匹配的文件').fontColor(this.theme.textSecondary).fontSize(13)
        this.suggestionRows()
      }.width('100%').padding(8).alignItems(HorizontalAlign.Start)
    }.constraintSize({ maxHeight: 190 }).width('100%').backgroundColor(this.theme.bgPanel).borderRadius(8)
  }

  @Builder
  private suggestionRows() {
    ForEach(this.fileMatches, (file: DesktopItem) => {
      Column({ space: 3 }) {
        Text(file.title).fontColor(file.enabled === false ? this.theme.textMuted : this.theme.textPrimary)
          .fontSize(14).width('100%').maxLines(2)
        if (this.skillMenuOpen && file.detail) {
          Text(file.detail).fontSize(12).fontColor(this.theme.textMuted).width('100%').maxLines(2)
        }
      }.width('100%').padding(8).enabled(file.enabled !== false)
        .accessibilityDescription(this.skillMenuOpen ? '插入技能' : '插入文件引用').onClick(() => this.pickFile(file))
    }, (file: DesktopItem) => JSON.stringify(file))
  }

  private async readCommands(): Promise<void> {
    const chat = this.chat ?? this.terminalChat
    if (!chat || this.commandsLoading) return
    const at = ++this.commandEpoch
    this.commandsLoading = true
    this.commandNotice = ''
    try {
      const commands = await chat.commands()
      if (this.commandEpoch !== at) return
      this.commands = commands
    } catch (error) { if (this.commandEpoch === at) this.commandNotice = (error as Error).message }
    finally { if (this.commandEpoch === at) this.commandsLoading = false }
  }

  private commandMatches(): DesktopItem[] {
    const query = this.commandsOpenedFromSheet ? '' : this.draft.slice(1).toLowerCase()
    if (this.terminalChat) return this.commands.filter((row) => row.id.toLowerCase().startsWith(query))
    const options: DesktopItem[] = this.snapshot?.canFork
      ? [{ id: 'fork', title: '/fork', detail: '从最近的回复分叉' }, ...this.commands.filter((row: DesktopItem) => row.id !== 'fork')]
      : this.commands
    const rows: DesktopItem[] = this.snapshot?.canUseMcp ? [{ id: 'mcp', title: '/mcp', detail: '查看和管理此会话的 MCP 服务' },
      ...options.filter((row: DesktopItem) => row.id !== 'mcp')] : options
    const commands = rows.filter((row: DesktopItem) => row.id !== 'usage')
    if (this.snapshot?.canReadUsage) commands.push({ id: 'usage', title: '/usage', detail: '查看此会话使用的 Codex 账户及额度' })
    return commands.filter((row: DesktopItem) => row.id.toLowerCase().startsWith(query))
  }

  private async readOptions(row?: ChatOption, choice?: DesktopItem, present: boolean = true): Promise<void> {
    const chat = this.chat ?? this.terminalChat
    const terminal = this.terminalChat
    const epoch = this.paneEpoch
    if (!chat || this.optionsBusy || this.sending) return
    if (present) this.showOptions = true
    this.optionsBusy = true
    this.optionNotice = ''
    try {
      if (terminal && row) {
        const result = await terminal.setOption(row.id, choice?.id ?? '')
        if (epoch !== this.paneEpoch || terminal !== this.terminalChat) return
        this.optionRows = result.options
        if (result.showTerminal && this.foreground) this.onTerminal()
      } else {
        const options = row && choice && this.chat ? await this.chat.chooseOption(row.id, choice.id) : await chat.options()
        if (epoch === this.paneEpoch && chat === (this.chat ?? this.terminalChat)) this.optionRows = options
      }
    } catch (error) {
      if (epoch === this.paneEpoch && chat === (this.chat ?? this.terminalChat)) {
        this.optionRows = []
        if (present) this.optionNotice = (error as Error).message || '无法读取对话设置。'
        else if (row) this.sendError = (error as Error).message || '无法更新 Plan 模式。'
      }
    } finally { if (epoch === this.paneEpoch && chat === (this.chat ?? this.terminalChat)) this.optionsBusy = false }
  }

  private async operate(action: string, prompt?: ChatPrompt, optionId: string = '', answers: ChatAnswer[] = []): Promise<void> {
    const chat = this.chat
    const terminal = this.terminalChat
    const key = this.sessionKey
    const epoch = this.paneEpoch
    if ((!chat && !terminal) || this.sending) return
    this.sending = true
    try {
      if (action === 'older') { this.tail.following = false; await (chat ?? terminal)?.older() }
      else if (action === 'stop') await (chat ?? terminal)?.stop()
      else if (action === 'continue') await chat?.continueInterrupted(optionId)
      else if (action === 'continueLimit') await chat?.continueUsageLimit(optionId)
      else if (prompt && action === 'approve') await (chat ?? terminal)?.approve(prompt.itemId, prompt.revision, optionId)
      else if (prompt && action === 'answer') await (chat ?? terminal)?.answer(prompt.itemId, prompt.revision, answers)
      else if (prompt && action === 'cancelPrompt') await chat?.cancelPrompt(prompt.itemId, prompt.revision, prompt.kind)
    } catch (error) {
      if (key === this.sessionKey && epoch === this.paneEpoch) this.report((error as Error).message)
    } finally { if (key === this.sessionKey && epoch === this.paneEpoch) this.sending = false }
  }

  private async fork(itemId: string): Promise<void> {
    const chat = this.chat
    const epoch = this.paneEpoch
    const revision = this.draftRevision
    if (!chat || this.sending) return
    this.sending = true
    try {
      const sessionId = await chat.fork(itemId)
      if (epoch === this.paneEpoch && this.chat === chat) {
        if (!itemId && revision === this.draftRevision && this.draft.trim() === '/fork') this.changeDraft('')
        this.onFork(sessionId)
      }
    } catch (error) {
      if (epoch === this.paneEpoch && this.chat === chat) this.report((error as Error).message)
    } finally { if (epoch === this.paneEpoch && this.chat === chat) this.sending = false }
  }

  private async send(): Promise<void> {
    const chat = this.chat
    const text = this.draft
    const epoch = this.paneEpoch
    const revision = this.draftRevision
    const terminal = this.terminalChat
    if (terminal) {
      if (!this.snapshot?.canSend || this.sending || (!text.trim() && !this.attachments.length)) return
      this.sending = true
      this.sendError = ''
      try {
        const showTerminal = await terminal.send(text, this.attachments.map((file) => file.id))
        if (epoch === this.paneEpoch && terminal === this.terminalChat) {
          this.jumpToTail()
          if (revision === this.draftRevision) this.changeDraft('', false)
          this.attachments = []
          if (showTerminal && this.foreground) this.onTerminal()
        }
      } catch (error) {
        if (epoch === this.paneEpoch && terminal === this.terminalChat) this.sendError = (error as Error).message
      } finally { if (epoch === this.paneEpoch && terminal === this.terminalChat) this.sending = false }
      return
    }
    if (!chat || !this.snapshot?.canSend || this.sending || !text.trim() && !this.attachments.length) return
    this.sendError = ''
    const skillMessage = chat.isSkillMessage(text)
    if (!skillMessage && text.trim().toLowerCase() === '/usage' && this.snapshot.canReadUsage) {
      if (this.attachments.length) { this.report('请先移除附件，再查看用量。'); return }
      this.changeDraft('')
      this.usageOpen = true
      void this.readUsage()
      return
    }
    if (!skillMessage && text.trim().toLowerCase() === '/mcp' && this.snapshot.canUseMcp) {
      if (this.attachments.length) { this.report('请先移除附件，再打开 MCP。'); return }
      this.mcpOpen = true
      this.changeDraft('')
      this.updateMcp('status')
      return
    }
    if (!skillMessage && text.trim().toLowerCase() === '/goal' && this.snapshot.canSetGoal && !this.attachments.length) {
      this.editGoal()
      this.changeDraft('')
      return
    }
    if (!skillMessage && text.trim() === '/fork' && this.snapshot.canFork && !this.attachments.length) {
      await this.fork('')
      return
    }
    this.sending = true
    try {
      const command = text.startsWith('/') ? await chat.command(text, this.attachments.length > 0) : undefined
      if (epoch !== this.paneEpoch || chat !== this.chat) return
      if (command?.handled) {
        if (revision === this.draftRevision && this.draft === text) this.changeDraft('')
        if (command.sessionId) this.onFork(command.sessionId)
        else if (command.picker) { this.sending = false; await this.readOptions() }
        return
      }
      if (revision !== this.draftRevision) return
      const files = this.attachments.map((file) => file.id)
      await chat.send(text, files, () => {
        if (epoch !== this.paneEpoch || chat !== this.chat || revision !== this.draftRevision || this.draft !== text) return
        this.sendError = ''
        this.changeDraft('', false)
        this.attachments = this.attachments.filter((file) => !files.includes(file.id))
      })
      if (epoch === this.paneEpoch && chat === this.chat) {
        this.jumpToTail()
        if (revision === this.draftRevision && this.draft === text) this.changeDraft('', false)
        this.attachments = []
      }
    } catch (error) {
      if (epoch === this.paneEpoch && chat === this.chat && revision === this.draftRevision) {
        this.sendError = (error as Error).message || '未能发送消息。'
      }
    } finally { if (epoch === this.paneEpoch && chat === this.chat) this.sending = false }
  }

  private closeUsage(): void {
    this.usageEpoch += 1
    this.usageOpen = false
    this.usageBusy = false
    this.usageError = ''
    this.usage = undefined
  }

  private async readUsage(): Promise<void> {
    const chat = this.chat
    if (!chat || this.usageBusy || !this.usageOpen) return
    const epoch = ++this.usageEpoch
    this.usageBusy = true
    this.usageError = ''
    try {
      const result = await chat.accountUsage()
      if (epoch === this.usageEpoch) this.usage = result
    } catch (error) {
      if (epoch === this.usageEpoch) this.usageError = (error as Error).message || '无法读取 Codex 用量。'
    } finally { if (epoch === this.usageEpoch) this.usageBusy = false }
  }

  @Builder
  private sheetHeader(title: string, close: () => void) {
    Row() {
      Blank().width(40)
      Text(title).fontSize(17).fontWeight(FontWeight.Medium).fontColor(this.theme.textPrimary)
        .textAlign(TextAlign.Center).layoutWeight(1).maxLines(1)
      Button({ type: ButtonType.Circle }) {
        SymbolGlyph($r('sys.symbol.xmark')).fontSize(15).fontColor([this.theme.textPrimary])
      }.width(40).height(40).backgroundColor(this.theme.translucentFill).accessibilityText('关闭').onClick(close)
    }.width('100%').height(52)
  }

  @Builder
  private inlineAction(label: string, enabled: boolean, action: () => void, primary: boolean = false) {
    Button(label, { type: ButtonType.Normal })
      .attributeModifier(new OrcaButtonStyle(primary ? this.theme.primaryButtonFg : this.theme.textPrimary,
        primary ? this.theme.primaryButtonBg : this.theme.bgRaised, 34, 13))
      .enabled(enabled).onClick(action)
  }

  @Builder
  private usageSheet() {
    Column({ space: 12 }) {
      this.sheetHeader('Codex 用量', () => this.closeUsage())
      if (this.usageBusy) {
        Row({ space: 8 }) {
          LoadingProgress().width(18).height(18)
          Text('正在读取 Codex 用量…').fontSize(14).fontColor(this.theme.textMuted)
        }
      } else if (this.usageError) {
        Text(this.usageError).fontSize(14).fontColor(this.theme.statusRed)
        this.inlineAction('重试', true, () => this.readUsage())
      } else if (this.usage) {
        if (this.usage.account) {
          Text('此会话使用的账户').fontSize(13).fontColor(this.theme.textMuted)
          Text(this.usage.account).fontSize(15).fontColor(this.theme.textPrimary).maxLines(1)
        }
        ForEach(this.usage.meters, (meter: HomeUsageMeter, index: number) => {
          OrcaUsageMeter({ meter, now: Date.now(), theme: this.theme })
        }, (meter: HomeUsageMeter, index: number) => `${meter.label}:${index}`)
        if (this.usage.note) Text(this.usage.note).fontSize(14).fontColor(this.theme.textSecondary)
        else if (!this.usage.meters.length) Text('暂无用量数据。').fontSize(14).fontColor(this.theme.textMuted)
      }
    }.width('100%').padding(16).alignItems(HorizontalAlign.Start)
  }

  private closeMcp(): void {
    this.mcpEpoch += 1
    this.mcpOpen = false
    this.mcpView = undefined
    this.mcpBusy = false
    this.mcpError = ''
    this.mcpCallback = ''
  }

  private async updateMcp(action: string, server: string = '', value: string = ''): Promise<void> {
    const chat = this.chat
    if (!chat || !this.mcpOpen || this.mcpBusy) return
    const at = ++this.mcpEpoch
    this.mcpBusy = true
    this.mcpError = ''
    try {
      const view = await chat.mcp(action, server, value)
      if (at !== this.mcpEpoch) return
      this.mcpView = view
      if (action === 'signIn' && view.signIn) this.onLink(view.signIn.url)
      if (action === 'finishSignIn') this.mcpCallback = ''
    } catch (error) { if (at === this.mcpEpoch) this.mcpError = (error as Error).message }
    finally { if (at === this.mcpEpoch) this.mcpBusy = false }
  }

  private mcpStatus(status: string): string {
    switch (status) {
      case 'connected': return '已连接'
      case 'pending': return '正在连接'
      case 'needs-auth': return '需要登录'
      case 'failed': return '连接失败'
      case 'disabled': return '已关闭'
      case 'not-started': return '尚未连接'
      default: return '状态未上报'
    }
  }

  @Builder
  private mcpTray() {
    Column({ space: 5 }) {
      Row({ space: 6 }) {
        Text('MCP 服务').fontSize(15).fontColor(this.theme.textPrimary).layoutWeight(1)
        if (this.mcpBusy) LoadingProgress().width(18).height(18)
        Button('刷新', { type: ButtonType.Normal })
          .attributeModifier(new OrcaButtonStyle(this.theme.textPrimary, this.theme.bgRaised, 34, 13))
          .enabled(!this.mcpBusy).onClick(() => this.updateMcp('status'))
        this.inlineAction('关闭', true, () => this.closeMcp())
      }.width('100%')
      if (this.mcpError) Text(this.mcpError).fontSize(12).fontColor(this.theme.statusRed).width('100%')
      if (this.mcpView?.idle) Text('发送下一条消息后，Agent 会连接这些服务。').fontSize(12).fontColor(this.theme.textMuted)
      else if (this.mcpView?.rows.length === 0) Text('此会话没有配置 MCP 服务。').fontSize(12).fontColor(this.theme.textMuted)
      Scroll() {
        Column({ space: 6 }) {
          ForEach(this.mcpView?.rows ?? [], (row: ChatMcpRow) => {
            Column({ space: 4 }) {
              Row() {
                Text(row.title).fontSize(14).fontColor(this.theme.textPrimary).layoutWeight(1)
                if (row.canToggle) Toggle({ type: ToggleType.Switch, isOn: row.status !== 'disabled' })
                  .enabled(!this.mcpBusy).onChange((enabled: boolean) => {
                    if (enabled !== (row.status !== 'disabled')) this.updateMcp('toggle', row.id, String(enabled))
                  })
              }.width('100%')
              Text(row.detail ? `${this.mcpStatus(row.status)} · ${row.detail}` : this.mcpStatus(row.status))
                .fontSize(12).fontColor(this.theme.textMuted).width('100%')
              Row({ space: 6 }) {
                if (row.canSignIn) {
                  Button('登录', { type: ButtonType.Normal })
                    .attributeModifier(new OrcaButtonStyle(this.theme.textPrimary, this.theme.bgRaised, 34, 13))
                    .enabled(!this.mcpBusy).onClick(() => this.updateMcp('signIn', row.id))
                }
                if (row.canReconnect) {
                  Button('重连', { type: ButtonType.Normal })
                    .attributeModifier(new OrcaButtonStyle(this.theme.textPrimary, this.theme.bgRaised, 34, 13))
                    .enabled(!this.mcpBusy).onClick(() => this.updateMcp('reconnect', row.id))
                }
              }.width('100%')
            }.width('100%').padding(6)
          }, (row: ChatMcpRow) => JSON.stringify(row))
        }.width('100%')
      }.width('100%').constraintSize({ maxHeight: 160 })
      if (this.mcpView?.signIn?.finish === 'callback') {
        Row({ space: 6 }) {
          TextInput({ text: this.mcpCallback, placeholder: '粘贴登录后的地址' }).type(InputType.URL)
            .layoutWeight(1).height(36).fontSize(14).fontColor(this.theme.textPrimary).backgroundColor(this.theme.sheetGroup)
            .enabled(!this.mcpBusy).onChange((text: string) => this.mcpCallback = text)
          Button('完成', { type: ButtonType.Normal })
            .attributeModifier(new OrcaButtonStyle(this.theme.primaryButtonFg, this.theme.primaryButtonBg, 34, 13))
            .enabled(!this.mcpBusy && !!this.mcpCallback.trim()).onClick(() => {
              this.updateMcp('finishSignIn', this.mcpView?.signIn?.server ?? '', this.mcpCallback.trim())
            })
        }.width('100%')
      }
    }.width('100%').padding(10).backgroundColor(this.theme.bgPanel).borderRadius(12)
  }

  private editGoal(): void {
    this.goalDraft = this.snapshot?.goal?.objective ?? ''
    this.goalEditing = true
  }

  private async updateGoal(action: string): Promise<void> {
    const chat = this.chat
    const key = this.sessionKey
    if (!chat || this.sending || !this.snapshot?.canSend) return
    this.sending = true
    try {
      await chat.goal(action, this.goalDraft)
      if (key === this.sessionKey) this.goalEditing = false
    } catch (error) { if (key === this.sessionKey) this.report((error as Error).message) }
    finally { if (key === this.sessionKey) this.sending = false }
  }

  private goalStatus(status: string): string {
    switch (status) {
      case 'active': return '进行中'
      case 'paused': return '已暂停'
      case 'complete': return '已完成'
      case 'blocked': return '受阻'
      case 'usageLimited': return '已达到用量限制'
      case 'budgetLimited': return '已达到预算限制'
      default: return status
    }
  }

  @Builder
  private goalStrip(goal: ChatGoal) {
    Column({ space: 6 }) {
      Row({ space: 8 }) {
        Text(goal.objective).fontSize(14).fontColor(this.theme.textPrimary).layoutWeight(1).maxLines(this.goalExpanded ? 12 : 1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.goalStatus(goal.status)).fontSize(12).fontColor(this.theme.textMuted)
      }.width('100%').onClick(() => this.goalExpanded = !this.goalExpanded)
      if (this.goalExpanded) {
        Text(`${goal.tokensUsed.toLocaleString()} tokens · ${Math.floor(goal.timeUsedSeconds / 60)} 分钟`)
          .fontColor(this.theme.textMuted).fontSize(12).width('100%')
        Row({ space: 8 }) {
          if (goal.editable) {
            Button('编辑目标', { type: ButtonType.Normal })
              .attributeModifier(new OrcaButtonStyle(this.theme.textPrimary, this.theme.bgRaised, 34, 13))
              .enabled(!this.sending).onClick(() => this.editGoal())
          }
          if (goal.editable && goal.status === 'active') {
            Button('暂停', { type: ButtonType.Normal })
              .attributeModifier(new OrcaButtonStyle(this.theme.textPrimary, this.theme.bgRaised, 34, 13))
              .enabled(!this.sending).onClick(() => this.updateGoal('pause'))
          }
          if (goal.canResume && ['paused', 'blocked', 'usageLimited', 'budgetLimited'].includes(goal.status)) {
            Button('继续', { type: ButtonType.Normal })
              .attributeModifier(new OrcaButtonStyle(this.theme.textPrimary, this.theme.bgRaised, 34, 13))
              .enabled(!this.sending).onClick(() => this.updateGoal('resume'))
          }
          if (goal.clearable) {
            Button('清除', { type: ButtonType.Normal })
              .attributeModifier(new OrcaButtonStyle(this.theme.textPrimary, this.theme.bgRaised, 34, 13))
              .enabled(!this.sending).onClick(() => {
                const key = this.sessionKey
                showOrcaAlertDialog(this.getUIContext(), { message: '清除当前目标？',
                  primaryButton: { value: '取消', action: () => {} },
                  secondaryButton: { value: '清除', action: () => { if (key === this.sessionKey) this.updateGoal('clear') } } })
              })
          }
        }.width('100%')
      }
    }.width('100%').padding(10).backgroundColor(this.theme.bgPanel).borderRadius(12)
  }

  @Builder
  private commandMenu() {
    Scroll() {
      Column() {
        ForEach(this.commandMatches(), (row: DesktopItem) => {
          Column({ space: 3 }) {
            Text(row.title).fontSize(14).fontColor(this.theme.textPrimary).width('100%')
            if (row.detail) Text(row.detail).fontSize(12).fontColor(this.theme.textMuted).width('100%').maxLines(2)
          }.width('100%').padding({ left: 12, right: 12, top: 7, bottom: 7 })
            .onClick(() => {
              if (this.sending) return
              const existing = this.commandsOpenedFromSheet ? this.draft.trimStart() : ''
              this.commandsOpenedFromSheet = false
              this.focusComposer()
              const next = `${row.title} ${existing}`
              this.chat?.pickCommand()
              if (this.draft === next && this.chat) this.saveDraft(next)
              this.changeDraft(next, true, row.title.length + 1)
            })
        }, (row: DesktopItem) => row.id)
        if (!this.commandsOpenedFromSheet && this.skillMenuOpen) {
          if (this.fileLoading) LoadingProgress().width(22).height(22).margin(8)
          else if (this.fileError) {
            Text(this.fileError).fontSize(12).fontColor(this.theme.textMuted).padding(8)
            this.inlineAction('重试', true, () => this.updateFileMenu(true))
          } else if (this.fileMatches.length) {
            Text('技能').fontSize(12).fontColor(this.theme.textMuted).width('100%').padding(8)
            this.suggestionRows()
          }
        }
        if (this.commandsLoading) LoadingProgress().width(22).height(22).margin(8)
        else if (this.commandNotice) {
          Text(this.commandNotice).fontSize(12).fontColor(this.theme.textMuted).padding(8)
          this.inlineAction('重试', true, () => this.readCommands())
        } else if (this.commandsOpenedFromSheet && !this.commandMatches().length) {
          Text('此会话没有可用命令')
            .fontSize(13).fontColor(this.theme.textMuted).padding(12).width('100%')
        }
      }.width('100%')
    }.width('100%').constraintSize({ maxHeight: 190 }).backgroundColor(this.theme.bgPanel).borderRadius(14)
  }

  private async attach(source: string): Promise<void> {
    const chat = this.chat ?? this.terminalChat
    if (!chat || this.sending || !this.snapshot?.canSend) return
    const epoch = this.paneEpoch
    this.sending = true
    this.sendError = ''
    try {
      const file = await chat.attach(source, (selected: ChatAttachment) => {
        if (epoch === this.paneEpoch && chat === (this.chat ?? this.terminalChat)) this.pendingAttachment = selected
      })
      if (epoch !== this.paneEpoch || chat !== (this.chat ?? this.terminalChat)) return
      if (file) this.attachments = [...this.attachments, file]
      else if (source === 'clipboard') this.sendError = '剪贴板中没有可用的图片。'
    } catch (error) {
      if (epoch === this.paneEpoch && chat === (this.chat ?? this.terminalChat)) this.sendError = (error as Error).message || '无法添加附件。'
    } finally {
      if (epoch === this.paneEpoch && chat === (this.chat ?? this.terminalChat)) {
        this.pendingAttachment = undefined
        this.sending = false
      }
    }
  }

  private pasteImage(text: string, event: PasteEvent): void {
    if (text || this.sending || !this.snapshot?.canSend) return
    try {
      if (!pasteboard.getSystemPasteboard().hasDataType(pasteboard.MIMETYPE_PIXELMAP)) return
      event.preventDefault?.()
      void this.attach('clipboard')
    } catch {}
  }

  private chooseAttachment(): void {
    try { this.getUIContext().getFocusController().clearFocus() } catch {}
    if (this.terminalChat) void this.attach('library')
    else {
      this.addToMessageOpen = true
      void this.readOptions(undefined, undefined, false)
    }
  }

  private closeAddToMessage(action: () => void): void {
    const epoch = this.paneEpoch
    this.afterAddToMessage = () => { if (epoch === this.paneEpoch && this.foreground) action() }
    this.addToMessageOpen = false
  }

  private openWorkspaceMention(): void {
    this.commandsOpenedFromSheet = false
    const before = this.draft.slice(0, this.caret)
    const prefix = !before || /\s$/.test(before) ? '@' : ' @'
    this.focusComposer()
    this.changeDraft(before + prefix + this.draft.slice(this.caret), true, before.length + prefix.length)
  }

  private focusComposer(): void {
    try { this.getUIContext().getFocusController().requestFocus('orca-chat-composer') } catch {}
  }

  private openSkillPicker(): void {
    this.closeFileMenu()
    this.commandsOpenedFromSheet = false
    this.skillsOpenedFromSheet = true
    const rest = this.chat?.isSkillMessage(this.draft) ? this.draft.replace(/^\S+\s*/, '') : this.draft.trimStart()
    this.focusComposer()
    this.changeDraft(rest ? `/ ${rest}` : '/', true, 1)
  }

  private openSlashPicker(): void {
    this.closeFileMenu()
    this.commandsOpenedFromSheet = true
    void this.readCommands()
  }

  private planOption(): ChatOption | undefined {
    return this.optionRows.find((row: ChatOption) => row.id === 'interactionMode' &&
      row.choices.some((choice: DesktopItem) => choice.id === 'plan') && row.choices.some((choice: DesktopItem) => choice.id === 'default'))
  }

  private setPlanMode(on: boolean): void {
    const row = this.planOption()
    const choice = row?.choices.find((item: DesktopItem) => item.id === (on ? 'plan' : 'default'))
    if (row?.enabled && choice && choice.id !== row.value) void this.readOptions(row, choice, false)
  }

  @Builder
  private addMessageRow(label: string, icon: Resource, action: () => void, navigates: boolean = false) {
    Row({ space: 12 }) {
      SymbolGlyph(icon).fontSize(16).fontColor([this.theme.textSecondary])
      Text(label).fontSize(15).fontColor(this.theme.textPrimary).layoutWeight(1)
      if (navigates) SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(13).fontColor([this.theme.textMuted])
    }.width('100%').height(48).padding({ left: 14, right: 14 })
      .accessibilityRole(AccessibilityRoleType.BUTTON).onClick(() => this.closeAddToMessage(action))
  }

  @Builder
  private addToMessageSheet() {
    Column({ space: 12 }) {
      this.sheetHeader('添加到消息', () => this.addToMessageOpen = false)
      Column() {
        this.addMessageRow('照片', $r('sys.symbol.picture'), () => { void this.attach('library') })
        Divider().color(this.theme.borderSubtle).margin({ left: 42 })
        this.addMessageRow('文件', $r('sys.symbol.paperclip'), () => { void this.attach('files') })
        Divider().color(this.theme.borderSubtle).margin({ left: 42 })
        this.addMessageRow('粘贴图片', $r('sys.symbol.doc'), () => { void this.attach('clipboard') })
      }.width('100%').backgroundColor(this.theme.sheetGroup).borderRadius(14)
      Column() {
        this.addMessageRow('工作区文件', $r('sys.symbol.at'), () => this.openWorkspaceMention(), true)
        Divider().color(this.theme.borderSubtle).margin({ left: 42 })
        this.addMessageRow('技能', $r('sys.symbol.archivebox'), () => this.openSkillPicker(), true)
        Divider().color(this.theme.borderSubtle).margin({ left: 42 })
        this.addMessageRow('命令', $r('sys.symbol.code_square'), () => this.openSlashPicker(), true)
      }.width('100%').backgroundColor(this.theme.sheetGroup).borderRadius(14)
      if (this.planOption() || (this.snapshot?.canSetGoal && !this.snapshot?.goal)) {
        Column() {
          if (this.planOption()) {
            Row({ space: 12 }) {
              SymbolGlyph($r('sys.symbol.doc_text')).fontSize(16).fontColor([this.theme.textSecondary])
              Text('先制定计划').fontSize(15).fontColor(this.theme.textPrimary).layoutWeight(1)
              Toggle({ type: ToggleType.Switch, isOn: this.planOption()?.value === 'plan' })
                .accessibilityText('先制定计划').width(46).height(26).selectedColor(this.theme.accentBlue)
                .enabled(this.planOption()?.enabled === true && !this.optionsBusy && this.snapshot?.canSend === true)
                .onChange((on: boolean) => this.setPlanMode(on))
            }.width('100%').height(48).padding({ left: 14, right: 14 })
          }
          if (this.snapshot?.canSetGoal && !this.snapshot?.goal) {
            if (this.planOption()) Divider().color(this.theme.borderSubtle).margin({ left: 42 })
            this.addMessageRow('设定目标', $r('sys.symbol.flag'), () => this.editGoal(), true)
          }
        }.width('100%').backgroundColor(this.theme.sheetGroup).borderRadius(14)
      }
    }.width('100%').padding({ left: 16, right: 16, bottom: 16 })
  }

  @Builder
  private attachmentCard(file: ChatAttachment, pending: boolean) {
    Stack({ alignContent: Alignment.TopEnd }) {
      if (file.image) {
        Stack() {
          if (file.previewUri) {
            Image(file.previewUri).objectFit(ImageFit.Cover).width(58).height(58).borderRadius(10)
              .accessibilityText(`预览 ${file.name}`).onClick(() => {
                this.attachmentPreview = file
                this.attachmentPreviewOpen = true
              })
          } else {
            SymbolGlyph($r('sys.symbol.picture')).fontSize(20).fontColor([this.theme.textSecondary])
              .accessibilityText(file.name)
          }
        }.width(58).height(58).borderRadius(10).backgroundColor(this.theme.composerControl)
      } else {
        Row({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.doc')).fontSize(17).fontColor([this.theme.textSecondary])
          Column({ space: 2 }) {
            Text(file.name).fontSize(13).fontColor(this.theme.textPrimary).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(`${Math.max(1, Math.round((file.byteLength ?? 0) / 1024))} KB`).fontSize(11).fontColor(this.theme.textMuted)
          }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        }.width(160).height(58).padding({ left: 10, right: 21 }).borderRadius(10).backgroundColor(this.theme.composerControl)
      }
      if (pending) {
        Stack() { LoadingProgress().width(22).height(22).color(Color.White) }
          .width(file.image ? 58 : 160).height(58).borderRadius(10).backgroundColor('#73000000')
          .accessibilityText(`正在上传 ${file.name}`)
      } else {
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.xmark')).fontSize(11).fontColor([this.theme.textPrimary])
        }.width(22).height(22).backgroundColor(this.theme.bgRaised).translate({ x: 4, y: -4 })
          .accessibilityText(`移除附件 ${file.name}`).enabled(!this.sending).onClick(() => {
            (this.chat ?? this.terminalChat)?.removeAttachment(file.id)
            this.attachments = this.attachments.filter((item) => item.id !== file.id)
          })
      }
    }
  }

  @Builder
  private pendingImagePreview() {
    Column() {
      this.sheetHeader(this.attachmentPreview?.name ?? '', () => this.attachmentPreviewOpen = false)
      OrcaImagePreview({ source: this.attachmentPreview?.previewUri ?? '', label: this.attachmentPreview?.name ?? '',
        onFailure: () => { this.attachmentPreviewOpen = false; this.sendError = '无法预览此图片。' } })
    }.width('100%').height('100%').padding({ left: 16, right: 16, bottom: 12 })
  }

  @Builder
  optionPanel() {
    Scroll() {
      Column({ space: 8 }) {
        this.sheetHeader(this.terminalChat ? '对话设置' : '模型与权限', () => this.showOptions = false)
        ForEach(this.optionRows, (row: ChatOption) => {
          Column({ space: 4 }) {
            Row({ space: 8 }) {
              Text(row.title).fontSize(15).fontColor(this.color).layoutWeight(1)
              if (row.action) {
                Button(row.action, { type: ButtonType.Normal })
                  .attributeModifier(new OrcaButtonStyle(this.theme.textPrimary, this.theme.bgRaised, 34, 13))
                  .enabled(row.enabled === true && !this.optionsBusy && this.snapshot?.canSend === true)
                  .onClick(() => this.readOptions(row))
              } else if (row.choices.length) {
                Select(row.choices.map((choice: DesktopItem): SelectOption => ({ value: choice.title })))
                  .selected(row.choices.findIndex((choice: DesktopItem) => choice.id === row.value))
                  .value(row.choices.find((choice: DesktopItem) => choice.id === row.value)?.title ?? (row.value || '请选择'))
                  .height(34).font({ size: 13 }).fontColor(this.theme.textPrimary).backgroundColor(this.theme.bgRaised)
                  .optionFontColor(this.theme.textPrimary).menuBackgroundColor(this.theme.sheetGroup)
                  .constraintSize({ maxWidth: '64%' }).enabled(row.enabled === true && !this.optionsBusy && this.snapshot?.canSend === true)
                  .onSelect((index: number) => this.readOptions(row, row.choices[index]))
              } else if (row.value) Text(row.value).fontSize(13).fontColor(this.muted).maxLines(2).constraintSize({ maxWidth: '64%' })
            }.width('100%')
            if (row.action && row.value) Text(row.value).fontSize(13).fontColor(this.muted)
            if (row.detail) Text(row.detail).fontSize(12).fontColor(this.muted)
          }.width('100%').padding({ left: 12, right: 12, top: 8, bottom: 8 }).alignItems(HorizontalAlign.Start)
            .backgroundColor(this.theme.sheetGroup).borderRadius(12)
        }, (row: ChatOption) => `${row.id}:${row.value}:${row.action ?? ''}:${row.detail}:${row.enabled}:${row.choices.map((choice) => choice.id).join(',')}`)
        if (this.optionsBusy) LoadingProgress().width(24).height(24)
        else if (this.optionNotice) {
          Text(this.optionNotice).fontColor(this.muted).fontSize(13)
          Button('重试', { type: ButtonType.Normal })
            .attributeModifier(new OrcaButtonStyle(this.theme.textPrimary, this.theme.bgRaised, 34, 13))
            .enabled(this.snapshot?.canSend === true).onClick(() => this.readOptions())
        }
        else if (!this.optionRows.length) Text('这个 Agent 没有返回可配置选项。').fontColor(this.muted).fontSize(13)
      }.width('100%').padding({ left: 16, right: 16, bottom: 16 }).alignItems(HorizontalAlign.Start)
    }.width('100%').constraintSize({ maxHeight: 420 }).scrollBar(BarState.Off).align(Alignment.TopStart)
  }

  @Builder
  private toolGroup(row: ChatRow) {
    Column({ space: 2 }) {
      Row({ space: 8 }) {
        SymbolGlyph($r('sys.symbol.wrench_and_screwdriver')).fontSize(15).fontColor([this.theme.textMuted])
        Text(row.title).fontSize(this.fontSize).fontColor(this.theme.textSecondary).layoutWeight(1).maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        this.toolCaret(row.id)
      }.width('100%').padding({ top: 6, bottom: 6 }).accessibilityRole(AccessibilityRoleType.BUTTON)
        .accessibilityDescription(this.openTools.includes(row.id) ? '收起工具调用' : '展开工具调用')
        .onClick(() => this.toggleTool(row.id))
      if (this.openTools.includes(row.id)) {
        Column({ space: 3 }) {
          ForEach(row.tools ?? [], (tool: ChatTool) => {
            Column({ space: 4 }) {
              Row({ space: 6 }) {
                if (tool.kind === 'command') Text('>_').fontFamily('monospace').fontSize(12).fontColor(this.theme.textMuted)
                else SymbolGlyph($r('sys.symbol.doc_text')).fontSize(14).fontColor([this.theme.textMuted])
                if (tool.verb) Text(tool.verb).fontSize(13).fontColor(this.theme.textMuted)
                Text(tool.title).fontSize(13).fontColor(this.theme.textPrimary).layoutWeight(1).maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                if (tool.added) Text(`+${tool.added}`).fontSize(12).fontColor(this.theme.statusGreen)
                if (tool.removed) Text(`-${tool.removed}`).fontSize(12).fontColor(this.theme.statusRed)
                if (tool.status) Text(tool.status).fontSize(11).fontColor(tool.failed ? this.theme.statusRed : this.theme.textMuted)
                if (tool.output || tool.command || tool.path || tool.fullId) this.toolCaret(tool.id)
              }.width('100%').padding({ top: 5, bottom: 5 }).accessibilityRole(AccessibilityRoleType.BUTTON)
                .accessibilityDescription(this.openTools.includes(tool.id) ? '收起详情' : '展开详情')
                .onClick(() => { if (tool.output || tool.command || tool.path || tool.fullId) this.toggleTool(tool.id) })
              if (this.openTools.includes(tool.id)) {
                OrcaChatToolDetail({ tool, chat: this.chat, theme: this.theme })
              }
            }.width('100%')
          }, (tool: ChatTool) => tool.id)
        }.width('100%').padding({ left: 10 }).border({ width: { left: 1 }, color: this.theme.borderSubtle })
      }
    }.width('100%').padding({ left: 14, right: 14 })
  }

  @Builder
  private toolCaret(id: string) {
    SymbolGlyph(this.openTools.includes(id) ? $r('sys.symbol.chevron_down') : $r('sys.symbol.chevron_right'))
      .fontSize(12).fontColor([this.theme.textMuted])
  }

  private toggleTool(id: string): void {
    this.openTools = this.openTools.includes(id) ? this.openTools.filter((value) => value !== id) : [...this.openTools.slice(-199), id]
    if (id.startsWith('turn:')) this.applyVisibleRows()
  }

  @Builder
  private turnStatus(row: ChatRow) {
    Row({ space: 6 }) {
      Text(row.title).fontSize(this.fontSize).fontColor(this.theme.textMuted)
      if (row.collapsible) this.toolCaret(row.id)
    }.width('100%').padding({ left: 14, right: 14, top: 5, bottom: 5 })
      .border({ width: { bottom: 0.5 }, color: this.theme.borderSubtle })
      .accessibilityDescription(row.collapsible ? (this.openTools.includes(row.id) ? '收起工作过程' : '展开工作过程') : '')
      .onClick(() => { if (row.collapsible) this.toggleTool(row.id) })
  }

  @Builder
  private messageContent(row: ChatRow) {
      if (row.text && (row.kind === 'agent-mail' || (row.kind === 'message' && row.role !== 'user'))) {
        OrcaMarkdown({ content: row.text, chat: true, visuals: row.role === 'assistant', color: this.theme.textPrimary, surface: this.theme.chatPanel, fontSize: this.fontSize,
          fontFace: this.fontFace, lineHeight: this.lineHeight, onLink: this.onLink,
          fileRevision: this.snapshot?.canSend && !this.snapshot?.working ? `${this.paneEpoch}:${this.snapshot?.fileRevision ?? 0}` : '',
          checkFile: (location: string) => (this.chat ?? this.terminalChat)?.checkFileLink(location) ?? Promise.resolve(''),
          onFile: (location: string) => { void this.openChatFile(location) },
          readImage: (path: string) => (this.chat ?? this.terminalChat)?.readImage(path) ?? Promise.resolve(''),
          readVisual: (file: string) => this.chat?.readVisual(file) ?? Promise.resolve(null),
          readWebhookCard: (hookId: string) => this.chat?.readWebhookCard(hookId) ?? Promise.resolve(null),
          copyWebhookCard: (hookId: string, wanted: () => boolean) => this.chat?.copyWebhookCard(hookId, wanted) ?? Promise.resolve(false),
          actOnImage: (uri: string, operation: string, isCurrent: () => boolean) => (this.chat ?? this.terminalChat)?.actOnImage(uri, operation, isCurrent) ?? Promise.resolve(false) })
      } else if (row.text) {
        Text(row.text).fontColor(this.theme.textPrimary).fontSize(this.fontSize).lineHeight(this.lineHeight)
          .fontFamily('sans-serif').copyOption(CopyOptions.LocalDevice)
      }
      ForEach(row.images ?? [], (item: ChatImage) => {
        OrcaChatImage({ item, color: this.theme.textPrimary, surface: this.theme.chatPanel,
          readImage: (path: string) => (this.chat ?? this.terminalChat)?.readImage(path) ?? Promise.resolve(''),
          actOnImage: (uri: string, operation: string, isCurrent: () => boolean) => (this.chat ?? this.terminalChat)?.actOnImage(uri, operation, isCurrent) ?? Promise.resolve(false) })
      }, (_item: ChatImage, index: number) => String(index))
  }

  @Builder
  private mailCard(row: ChatRow, mail: ChatMail) {
    Column({ space: 6 }) {
      Row({ space: 8 }) {
        Text('◇').fontSize(15).fontColor(this.theme.textMuted)
        Column({ space: 3 }) {
          Text(`${row.title}${mail.queueId ? ' · 尚未发送' : ''}${row.mergedEvents?.length ? ` · ${row.mergedEvents.length + 1} 条` : ''}`)
            .fontSize(13).fontWeight(FontWeight.Medium).fontColor(this.theme.textSecondary)
          if (mail.preview) Text(mail.preview).fontSize(13).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis }).fontColor(this.theme.textMuted)
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          .accessibilityDescription(this.openTools.includes(row.id) ? '收起邮件' : '展开邮件').onClick(() => this.toggleTool(row.id))
        if (mail.senders.length === 1 && mail.senders[0].enabled) {
          Button('↗', { type: ButtonType.Normal }).fontSize(14).width(32).height(30).backgroundColor(Color.Transparent)
            .fontColor(this.theme.textPrimary).enabled(this.snapshot?.canSend === true)
            .accessibilityText(`打开 ${mail.senders[0].title} 的会话`).onClick(() => this.openMailSender(row, 0))
        }
        if (mail.at > 0) Text(new Date(mail.at).toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' }))
          .fontColor(this.theme.textMuted).fontSize(11)
      }.width('100%')
      if (this.openTools.includes(row.id)) {
        if (mail.senders.length > 1) ForEach(mail.senders, (sender: DesktopItem, index: number) => {
          Button(sender.detail ? `${sender.title} · ${sender.detail} ↗` : `${sender.title} ↗`).attributeModifier(orcaButton())
            .fontSize(12).enabled(this.snapshot?.canSend === true && sender.enabled !== false).onClick(() => this.openMailSender(row, index))
        }, (sender: DesktopItem) => sender.id)
        this.messageContent(row)
        this.earlierEvents(row)
      }
      if (mail.queueId && this.queueEditing !== mail.queueId) {
        Row({ space: 6 }) {
          Button(this.snapshot?.working ? '转向' : '立即发送').attributeModifier(orcaButton()).fontSize(12).height(30)
            .enabled(mail.canSend && !this.queueBusy && !this.sending && !this.queueEditing).onClick(() => this.queueAction('send', mail.queueId))
          if (mail.canEdit) Button('编辑').attributeModifier(orcaButton()).fontSize(12).height(30).enabled(!this.queueBusy && !this.queueEditing)
            .onClick(() => this.editQueue(this.mailQueue(row, mail)))
          Button('删除').attributeModifier(orcaButton('danger')).fontSize(12).height(30).enabled(!this.queueBusy && !this.queueEditing)
            .onClick(() => this.confirmQueueDelete(this.mailQueue(row, mail)))
        }
      }
    }.width('100%').alignItems(HorizontalAlign.Start).padding({ left: 10, right: 8, top: 8, bottom: 8 })
  }

  @Builder
  private earlierEvents(row: ChatRow) {
    ForEach(row.mergedEvents ?? [], (event: ChatRow) => {
      Column({ space: 4 }) {
        Text(event.title).fontSize(12).fontColor(this.theme.textMuted)
        this.messageContent(event)
        ForEach(event.mail?.senders ?? [], (sender: DesktopItem, index: number) => {
          if (sender.enabled !== false) Button(`${sender.title} ↗`).attributeModifier(orcaButton()).fontSize(12)
            .enabled(this.snapshot?.canSend === true).onClick(() => this.openMailSender(event, index))
        }, (sender: DesktopItem) => sender.id)
      }.width('100%').alignItems(HorizontalAlign.Start).padding({ left: 8, top: 4 })
    }, (event: ChatRow) => event.id)
  }

  private copyMessageText(text: string): void {
    if (!text) return
    pasteboard.getSystemPasteboard().setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text))
      .then(() => { this.report('已复制消息') })
      .catch(() => { this.report('无法复制消息，请重试。') })
  }

  private quoteMessageText(text: string): void {
    if (!text.trim() || this.sending || this.queueEditing || !this.snapshot?.canSend) return
    vibrate('selection')
    this.commandsOpenedFromSheet = false
    this.focusComposer()
    this.changeDraft(appendNativeChatQuote(this.draft, formatNativeChatQuote(text)))
  }

  private usageLimitMeta(limit: ChatUsageLimit): string {
    const parts: string[] = []
    if (limit.limitedAccount) parts.push(`${limit.limitedAccount} 额度已耗尽`)
    const shownAt = limit.autoContinue || limit.limitedAccount ? (limit.continueAt || limit.resetsAt) : limit.resetsAt
    if (shownAt > 0) {
      if (Date.now() >= shownAt) parts.push('已到重置时间')
      else {
        const d = new Date(shownAt)
        const hh = `${d.getHours()}`.padStart(2, '0')
        const mm = `${d.getMinutes()}`.padStart(2, '0')
        parts.push(`预计 ${hh}:${mm} 重置`)
      }
    }
    if (limit.autoContinue === 'scheduled') parts.push('自动续跑已安排')
    else if (limit.autoContinue === 'cancelled') parts.push('已取消自动续跑')
    return parts.join(' · ')
  }

  private canContinueUsageLimitNow(limit: ChatUsageLimit): boolean {
    if (!limit.resetsAt) return true
    const targetAt = limit.limitedAccount && limit.continueAt > 0
      ? limit.continueAt
      : (limit.continueAt > 0 ? Math.min(limit.resetsAt, limit.continueAt) : limit.resetsAt)
    return Date.now() >= targetAt
  }

  @Builder
  usageLimitBanner() {
    if (this.snapshot?.usageLimit) {
      Column({ space: 8 }) {
        Row({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.exclamationmark_triangle')).fontSize(16)
            .fontColor([this.canContinueUsageLimitNow(this.snapshot.usageLimit) ? this.theme.textMuted : this.theme.statusAmber])
          Column({ space: 2 }) {
            Text('已达到用量限制').fontSize(13).fontWeight(FontWeight.Medium).fontColor(this.theme.textPrimary)
            if (this.usageLimitMeta(this.snapshot.usageLimit)) {
              Text(this.usageLimitMeta(this.snapshot.usageLimit)).fontSize(12).fontColor(this.theme.textSecondary)
                .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
            }
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        }.width('100%')
        if (this.canContinueUsageLimitNow(this.snapshot.usageLimit) || this.snapshot.usageLimit.canSwitchAccount) {
          Row({ space: 8 }) {
            if (this.canContinueUsageLimitNow(this.snapshot.usageLimit)) {
              Button('继续', { type: ButtonType.Normal })
                .attributeModifier(new OrcaButtonStyle(this.theme.primaryButtonFg, this.theme.primaryButtonBg, 32, 13))
                .enabled(!this.sending)
                .onClick(() => {
                  const id = this.snapshot?.usageLimit?.turnItemId ?? ''
                  if (id) this.operate('continueLimit', undefined, id)
                })
            }
            if (this.snapshot.usageLimit.canSwitchAccount) {
              Button('切换账号', { type: ButtonType.Normal })
                .attributeModifier(new OrcaButtonStyle(this.theme.textPrimary, this.theme.bgRaised, 32, 13))
                .enabled(!this.sending).onClick(() => this.onSwitchAccount())
            }
          }.width('100%')
        }
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 10, bottom: 10 })
      .borderRadius(12)
      .backgroundColor(this.theme.chatPanel)
      .border({ width: 0.5, color: this.theme.inputBorder })
    }
  }

  private openMessageActions(row: ChatRow): void {
    const sheets: SheetInfo[] = []
    if (row.text) {
      sheets.push({ title: '复制文本', action: () => this.copyMessageText(row.text) })
    }
    if (row.role === 'assistant' && row.text && this.snapshot?.canSend && !this.sending && !this.queueEditing) {
      const epoch = this.paneEpoch
      sheets.push({ title: '引用回复', action: () => { if (epoch === this.paneEpoch) this.quoteMessageText(row.text) } })
    }
    if (row.role === 'user' && row.text && this.snapshot?.canSend === true && !this.sending) {
      sheets.push({ title: '填回输入框', action: () => { this.changeDraft(row.text) } })
    }
    if (row.canFork && !this.sending) {
      sheets.push({ title: '从此回复分叉', action: () => this.fork(row.id) })
    }
    if (!sheets.length) return
    showOrcaActionSheet(this.getUIContext(), { title: row.role === 'user' ? '消息' : '回复', message: '', sheets }, this.theme)
  }

  @Builder
  message(row: ChatRow) {
    Column({ space: 5 }) {
      if (row.title) Text(row.title).fontColor(this.theme.textMuted).fontSize(12).fontWeight(FontWeight.Medium)
      this.messageContent(row)
      if (row.mergedEvents?.length) {
        Button(this.openTools.includes(row.id) ? '收起' : `展开 ${row.mergedEvents.length} 条记录`).attributeModifier(orcaButton())
          .fontSize(12).height(28).onClick(() => this.toggleTool(row.id))
        if (this.openTools.includes(row.id)) this.earlierEvents(row)
      }
      if (row.canFork || (row.role === 'assistant' && row.text)) {
        Row({ space: 12 }) {
          if (row.text) {
            Button('复制', { type: ButtonType.Normal }).fontSize(12).fontColor(this.theme.textMuted)
              .backgroundColor(Color.Transparent).padding(4).onClick(() => this.copyMessageText(row.text))
          }
          if (row.role === 'assistant' && row.text && this.snapshot?.canSend && !this.queueEditing) {
            Button('引用', { type: ButtonType.Normal }).fontSize(12).fontColor(this.theme.textMuted)
              .backgroundColor(Color.Transparent).padding(4).enabled(!this.sending).onClick(() => this.quoteMessageText(row.text))
          }
          if (row.canFork) {
            Button('从此回复分叉', { type: ButtonType.Normal }).fontSize(12).fontColor(this.theme.textSecondary)
              .backgroundColor(Color.Transparent).padding(4).enabled(!this.sending).onClick(() => this.fork(row.id))
          }
        }
      }
    }
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 14, right: 14, top: 10, bottom: 10 })
    .borderRadius(16)
    .backgroundColor(row.role === 'user' ? this.theme.chatUserSurface : Color.Transparent)
    .border(row.role === 'user' ? { width: 0.5, color: this.theme.chatUserBorder } : { width: 0 })
    .gesture(LongPressGesture().onAction(() => this.openMessageActions(row)))
  }

  build() {
    Column() {
      if (this.snapshot?.cachedAt) {
        Text(`本机副本 · ${new Date(this.snapshot?.cachedAt ?? 0).toLocaleString()}`).fontColor(this.theme.textMuted).fontSize(12)
          .width('100%').padding({ left: 12, right: 12, top: 6 })
      }
      if (this.snapshot?.readError) {
        Row({ space: 8 }) {
          Text(this.snapshot.readError).fontColor(this.theme.statusRed).fontSize(13).layoutWeight(1)
          Button('重试').attributeModifier(orcaButton()).fontSize(12).height(32).onClick(() => (this.chat ?? this.terminalChat)?.retryRead())
        }.width('100%').padding({ left: 12, right: 12, top: 6 })
      }
      if (this.snapshot?.hasOlder) {
        Row() {
          Text('加载更早消息').fontSize(12).fontWeight(FontWeight.Medium).fontColor(this.theme.textSecondary)
        }
        .height(32)
        .padding({ left: 14, right: 14 })
        .margin({ top: 6 })
        .borderRadius(999)
        .backgroundColor(this.theme.bgRaised)
        .enabled(!this.sending)
        .onClick(() => this.operate('older'))
      }
      Stack({ alignContent: Alignment.BottomEnd }) {
        List({ scroller: this.scroller }) {
          LazyForEach(this.rows, (row: ChatRow) => {
            ListItem() {
              Row() {
                if (row.kind === 'turn-status') {
                  this.turnStatus(row)
                } else if (row.tools) {
                  this.toolGroup(row)
                } else if (row.mail) {
                  this.mailCard(row, row.mail)
                } else if (row.googleChoice) {
                  OrcaGoogleSetupChoice({ chat: this.chat, itemId: row.id, kind: row.googleChoice,
                    fallback: row.text, foreground: this.foreground, theme: this.theme })
                } else if (row.notice) {
                  Column({ space: 8 }) {
                    Text(row.text).fontSize(13).fontColor(this.theme.textSecondary).copyOption(CopyOptions.LocalDevice)
                    if (row.continueTurnId) {
                      Row({ space: 6 }) {
                        SymbolGlyph($r('sys.symbol.play_fill')).fontSize(12).fontColor([this.theme.textSecondary])
                        Text('继续').fontSize(13).fontColor(this.theme.textPrimary)
                      }.height(30).padding({ left: 10, right: 10 }).borderRadius(999).backgroundColor(this.theme.bgRaised)
                        .enabled(!this.sending).accessibilityText('继续这轮对话').onClick(() => this.operate('continue', undefined, row.continueTurnId))
                    }
                  }.alignItems(HorizontalAlign.Start)
                } else this.message(row)
              }.width('100%')
                .justifyContent(row.role === 'user' ? FlexAlign.End : FlexAlign.Start)
                .padding({ left: 12, right: 12, top: 4, bottom: 4 })
                .onSizeChange(() => {
                  if (this.visibleRows && row.id === this.rows.getData(this.visibleRows - 1)?.id) {
                    if (this.tail.following) this.pinToTail()
                    else this.measureTail(false)
                  }
                })
            }
          }, (row: ChatRow) => `${row.id}:${row.revision}:${row.canFork}:${row.toolKey ?? ''}:${row.eventKey ?? ''}:${row.collapsible ?? false}:${row.kind === 'turn-status' ? row.title : ''}:${row.continueTurnId ?? ''}`)
        }.width('100%').height('100%').cachedCount(5).maintainVisibleContentPosition(true)
          .onSizeChange((_old: SizeOptions, size: SizeOptions) => {
            this.viewportHeight = Number(size.height)
            this.pinToTail()
          })
          .onDidScroll((_offset: number, state: ScrollState) => this.measureTail(state !== ScrollState.Idle))
          .onScrollIndex(() => this.measureTail(false))
        if (this.tail.showLatest && this.visibleRows) {
          Row({ space: 4 }) {
            SymbolGlyph($r('sys.symbol.chevron_down')).fontSize(14).fontColor([this.theme.primaryButtonFg])
            Text('最新').fontSize(12).fontWeight(FontWeight.Medium).fontColor(this.theme.primaryButtonFg)
          }
          .height(32)
          .padding({ left: 12, right: 12 })
          .borderRadius(999)
          .backgroundColor(this.theme.primaryButtonBg)
          .margin(12)
          .onClick(() => this.jumpToTail())
        }
        if (!this.snapshot?.items.length && !this.snapshot?.readError) {
          Text(this.snapshot?.emptyLabel ?? (this.snapshot?.canSend ? '开始对话' : '正在同步对话…')).fontColor(this.theme.textMuted).fontSize(14)
            .align(Alignment.Center).width('100%').height('100%').textAlign(TextAlign.Center)
        }
      }.width('100%').layoutWeight(1)
        .priorityGesture(
          PinchGesture({ fingers: 2 })
            .onActionStart(() => {
              this.pinchStartSize = this.fontSize
              this.pinchLastSize = this.fontSize
            })
            .onActionUpdate((event: GestureEvent) => {
              const next = Math.min(28, Math.max(11, Math.round(this.pinchStartSize * event.scale)))
              if (next !== this.pinchLastSize) {
                this.pinchLastSize = next
                this.fontSize = next
              }
            })
            .onActionEnd(() => {
              this.onFontSizeChange(this.pinchLastSize)
            })
        )
      if (this.snapshot?.prompt) {
        OrcaChatPrompt({ prompt: this.snapshot.prompt, scope: this.sessionKey, busy: this.sending, color: this.color,
          muted: this.muted, surface: this.surface, onApprove: (prompt, option) => this.operate('approve', prompt, option),
          onAnswer: (prompt, answers) => this.operate('answer', prompt, '', answers), onCancel: (prompt) => this.operate('cancelPrompt', prompt) })
      }
      if (this.attachments.length || this.pendingAttachment) {
        Scroll() {
          Row({ space: 8 }) {
            ForEach(this.attachments, (file: ChatAttachment) => {
              this.attachmentCard(file, false)
            }, (file: ChatAttachment) => file.id)
            if (this.pendingAttachment) this.attachmentCard(this.pendingAttachment, true)
          }.padding({ left: 12, right: 12, top: 5, bottom: 6 })
        }.width('100%').align(Alignment.TopStart).scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off)
          .bindSheet($$this.attachmentPreviewOpen, this.pendingImagePreview(), { height: SheetSize.LARGE,
            showClose: false, backgroundColor: this.theme.sheetSurface, onDisappear: () => this.attachmentPreview = undefined })
      }
      Column({ space: 8 }) {
        if (this.queueEditing) {
          Text('编辑排队消息').fontColor(this.theme.textPrimary).fontSize(14).width('100%')
          if (this.fileQuery !== null) this.fileMenu()
          TextArea({ text: this.queueEditText, controller: this.queueInput }).fontColor(this.theme.textPrimary).backgroundColor(this.theme.chatPanel)
            .height(80).enabled(!this.queueBusy).onChange((text: string) => this.changeQueueText(text))
            .onTextSelectionChange((start: number, end: number) => {
              this.queueCaret = Math.min(end, this.queueEditText.length)
              if (start === end) this.updateFileMenu()
              else this.closeFileMenu()
            })
          if (this.queueEditImages.length) {
            Scroll() {
              Row({ space: 8 }) {
                ForEach(this.queueEditImages, (image: ChatQueueImage) => {
                  Column({ space: 4 }) {
                    OrcaChatImage({ item: image, color: this.theme.textPrimary, surface: this.theme.chatPanel,
                      thumbnailHeight: 64, readImage: (path: string) => this.chat?.readImage(path) ?? Promise.resolve(''),
                      actOnImage: (uri: string, operation: string, isCurrent: () => boolean) => this.chat?.actOnImage(uri, operation, isCurrent) ?? Promise.resolve(false) })
                    if (this.canEditQueueImages) Button('移除').attributeModifier(orcaButton('danger')).fontSize(12).height(28)
                      .accessibilityText(`移除 ${image.label}`).enabled(!this.queueBusy).onClick(() => this.removeQueueImage(image))
                  }.width(100)
                }, (image: ChatQueueImage) => image.id)
              }.padding({ left: 6, right: 6 })
            }.width('100%').scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off)
          }
          Row({ space: 6 }) {
            if (this.canEditQueueImages) {
              Button('添加图片', { type: ButtonType.Normal })
                .attributeModifier(new OrcaButtonStyle(this.theme.textPrimary, this.theme.bgRaised, 34, 13))
                .enabled(!this.queueBusy && this.snapshot?.canSend === true).onClick(() => this.chooseQueueImage())
            }
            Blank()
            Button('取消', { type: ButtonType.Normal })
              .attributeModifier(new OrcaButtonStyle(this.theme.textPrimary, this.theme.bgRaised, 34, 13))
              .enabled(!this.queueBusy).onClick(() => this.closeQueueEdit())
            Button('保存', { type: ButtonType.Normal })
              .attributeModifier(new OrcaButtonStyle(this.theme.primaryButtonFg, this.theme.primaryButtonBg, 34, 13))
              .enabled(!this.queueBusy && this.snapshot?.canSend === true).onClick(() => this.saveQueueEdit())
          }.width('100%')
        } else if (this.snapshot?.queue?.length) this.queueTray(this.snapshot.queue)
        if (this.snapshot?.usageLimit) this.usageLimitBanner()
        if (this.mcpOpen) this.mcpTray()
        if (this.goalEditing) {
          TextArea({ text: this.goalDraft, placeholder: '输入会话目标' }).fontColor(this.theme.textPrimary)
            .backgroundColor(this.theme.bgPanel).height(78).maxLength(4000).enabled(!this.sending)
            .onChange((value: string) => this.goalDraft = value)
          Row({ space: 8 }) {
            Blank()
            Button('取消', { type: ButtonType.Normal })
              .attributeModifier(new OrcaButtonStyle(this.theme.textPrimary, this.theme.bgRaised, 34, 13))
              .enabled(!this.sending).onClick(() => this.goalEditing = false)
            Button('设定目标', { type: ButtonType.Normal })
              .attributeModifier(new OrcaButtonStyle(this.theme.primaryButtonFg, this.theme.primaryButtonBg, 34, 13))
              .enabled(!this.sending && !!this.goalDraft.trim() && this.snapshot?.canSetGoal === true)
              .onClick(() => this.updateGoal('set'))
          }.width('100%')
        } else if (this.snapshot?.goal) this.goalStrip(this.snapshot.goal)
        if (!this.queueEditing && !this.skillsOpenedFromSheet && (this.commandsOpenedFromSheet || this.isCommandMenu(this.draft))) this.commandMenu()
        else if (!this.queueEditing && this.fileQuery !== null) this.fileMenu()
        if (this.dictating || this.startingVoice) {
          Row({ space: 8 }) {
            if (this.startingVoice) {
              LoadingProgress().width(14).height(14).color(this.theme.accentBlue)
            } else {
              Row()
                .width(8)
                .height(8)
                .borderRadius(4)
                .backgroundColor(this.theme.statusRed)
            }
            Text(this.voicePreview
              ? this.voicePreview
              : (this.startingVoice ? '正在启动语音识别…' : '正在聆听，说完点右侧 ✓ 结束'))
              .fontSize(13)
              .fontColor(this.voicePreview ? this.theme.textPrimary : this.theme.textSecondary)
              .maxLines(3)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
            Text('取消')
              .fontSize(12.5)
              .fontColor(this.theme.textMuted)
              .padding({ left: 6, right: 4, top: 2, bottom: 2 })
              .accessibilityRole(AccessibilityRoleType.BUTTON)
              .onClick(() => this.cancelVoice())
          }
          .width('100%')
          .padding({ left: 10, right: 10, top: 8, bottom: 8 })
          .borderRadius(10)
          .backgroundColor(this.theme.bgPanel)
          .alignItems(VerticalAlign.Center)
        }
        if (this.sendError) {
          Text(this.sendError).fontSize(12).fontColor(this.theme.statusRed).width('100%')
        }
        TextArea({ text: botMentionDisplay(this.draft).text, placeholder: this.snapshot?.inputHint || '给 Agent 发消息…', controller: this.draftInput })
          .id('orca-chat-composer')
          .fontSize(15)
          .fontColor(this.theme.textPrimary)
          .placeholderColor(this.theme.textMuted)
          .backgroundColor(Color.Transparent)
          .constraintSize({ minHeight: 40, maxHeight: 120 })
          .padding({ left: 6, right: 6, top: 6, bottom: 2 })
          .enabled(!this.queueEditing)
          .onPaste((text: string, event: PasteEvent) => this.pasteImage(text, event))
          .onChange((value: string) => this.editShownDraft(value))
          .onTextSelectionChange((start: number, end: number) => {
            const display = botMentionDisplay(this.draft)
            this.shownSelection = { start: Math.min(start, display.text.length), end: Math.min(end, display.text.length) }
            this.caret = draftOffset(display, this.shownSelection.end)
            if (start === end) this.updateFileMenu()
            else this.closeFileMenu()
          })
        Row({ space: 8 }) {
          Row() {
            SymbolGlyph($r('sys.symbol.plus')).fontSize(18).fontColor([this.theme.textSecondary])
          }
          .width(34)
          .height(34)
          .borderRadius(999)
          .backgroundColor(this.theme.composerControl)
          .justifyContent(FlexAlign.Center)
          .accessibilityText(this.terminalChat ? '附加图片' : '添加到消息')
          .enabled(this.snapshot?.canSend === true && !this.sending)
          .opacity(this.snapshot?.canSend === true && !this.sending ? 1 : 0.4)
          .onClick(() => this.chooseAttachment())
          .bindSheet($$this.addToMessageOpen, this.addToMessageSheet(), {
            height: SheetSize.FIT_CONTENT, preferType: SheetType.BOTTOM, backgroundColor: this.theme.sheetSurface, showClose: false,
            onDisappear: () => {
              const action = this.afterAddToMessage
              this.afterAddToMessage = () => {}
              action()
            }
          })

          if (this.terminalChat) {
            Text('切换到终端').fontSize(12).fontColor(this.theme.textSecondary).height(34)
              .padding({ left: 10, right: 10 }).borderRadius(999).backgroundColor(this.theme.composerControl)
              .accessibilityRole(AccessibilityRoleType.BUTTON).onClick(() => this.onTerminal())
          }
          if (!this.terminalChat || this.snapshot?.canConfigure) {
            Row({ space: 4 }) {
              SymbolGlyph($r('sys.symbol.gearshape')).fontSize(14).fontColor([this.theme.textSecondary])
              Text(this.terminalChat ? '对话设置' : '模型与权限').fontSize(12).fontColor(this.theme.textSecondary)
            }
            .height(34)
            .padding({ left: 10, right: 10 })
            .borderRadius(999)
            .backgroundColor(this.theme.composerControl)
            .enabled(!this.sending && this.snapshot?.canSend === true)
            .opacity(this.snapshot?.canSend === true ? 1 : 0.4)
            .accessibilityRole(AccessibilityRoleType.BUTTON).onClick(() => {
              try { this.getUIContext().getFocusController().clearFocus() } catch {}
              void this.readOptions()
            })
            .bindSheet($$this.showOptions, this.optionPanel(), {
              height: SheetSize.FIT_CONTENT, preferType: SheetType.BOTTOM, showClose: false, backgroundColor: this.theme.sheetSurface
            })
          }

          Blank()

          Row() {
            SymbolGlyph(this.dictating ? $r('sys.symbol.checkmark') : $r('sys.symbol.mic'))
              .fontSize(17)
              .fontColor([this.dictating ? this.theme.onAccent : this.theme.textSecondary])
          }
          .width(34)
          .height(34)
          .borderRadius(999)
          .backgroundColor(this.dictating ? this.theme.accentBlue : this.theme.composerControl)
          .justifyContent(FlexAlign.Center)
          .accessibilityText(this.dictating ? '完成语音转写' : '语音输入')
          .enabled(!this.startingVoice && (this.dictating || this.snapshot?.canSend === true))
          .opacity(!this.startingVoice && (this.dictating || this.snapshot?.canSend === true) ? 1 : 0.4)
          .onClick(() => this.voice())

          if (this.snapshot?.canStop ?? this.snapshot?.working) {
            Row() {
              SymbolGlyph($r('sys.symbol.stop_circle_fill')).fontSize(18).fontColor([this.theme.statusRed])
            }
            .width(34)
            .height(34)
            .borderRadius(999)
            .backgroundColor(this.theme.composerControl)
            .justifyContent(FlexAlign.Center)
            .accessibilityText('停止')
            .enabled(!this.sending)
            .onClick(() => this.operate('stop'))
          }

          Row() {
            SymbolGlyph($r('sys.symbol.paperplane_fill')).fontSize(16).fontColor([this.theme.primaryButtonFg])
          }
          .width(34)
          .height(34)
          .borderRadius(999)
          .backgroundColor(this.theme.primaryButtonBg)
          .justifyContent(FlexAlign.Center)
          .accessibilityText('发送')
          .enabled(this.snapshot?.canSend === true && !this.sending && !this.optionsBusy && (this.draft.trim().length > 0 || this.attachments.length > 0))
          .opacity(this.snapshot?.canSend === true && !this.sending && !this.optionsBusy && (this.draft.trim().length > 0 || this.attachments.length > 0) ? 1 : 0.35)
          .onClick(() => this.send())
          .bindSheet($$this.usageOpen, this.usageSheet(), {
            height: SheetSize.FIT_CONTENT, showClose: false, backgroundColor: this.theme.sheetSurface,
            onDisappear: () => this.closeUsage()
          })
        }.width('100%').alignItems(VerticalAlign.Center)
      }
      .padding({ left: 12, right: 12, top: 8, bottom: 10 })
      .alignSelf(ItemAlign.Stretch)
      .margin({ left: 12, right: 12, bottom: 10, top: 4 })
      .borderRadius(24)
      .backgroundColor(this.theme.composerSurface)
      .border({ width: 1, color: this.theme.composerBorder })
    }.width('100%').layoutWeight(1).backgroundColor(this.theme.chatCanvas)
  }
}
