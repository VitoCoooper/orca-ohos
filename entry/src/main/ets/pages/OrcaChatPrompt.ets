import { ChatAnswer, ChatChoice, ChatPrompt, ChatQuestion } from '../orca/mobile'
import { OrcaButtonStyle } from '../theme/OrcaButtonStyle'

@Component
export struct OrcaChatPrompt {
  @Prop @Watch('updatePrompt') prompt: ChatPrompt
  @Prop @Watch('updatePrompt') scope: string = ''
  @Prop busy: boolean = false
  @Prop color: string = '#F0F0F0'
  @Prop muted: string = '#A3A3A3'
  @Prop surface: string = '#1E1E1E'
  onApprove: (prompt: ChatPrompt, option: string) => void = () => {}
  onAnswer: (prompt: ChatPrompt, answers: ChatAnswer[]) => void = () => {}
  onCancel: (prompt: ChatPrompt) => void = () => {}
  @State private answers: ChatAnswer[] = []
  @State private expanded: boolean = true
  private promptKey: string = ''

  aboutToAppear(): void { this.updatePrompt() }

  private updatePrompt(): void {
    const key = JSON.stringify([this.scope, this.prompt.itemId, this.prompt.revision])
    if (this.promptKey === key) return
    this.promptKey = key
    this.expanded = true
    this.answers = this.prompt.questions.map((question): ChatAnswer => ({
      questionId: question.id, optionIds: [], other: question.initialValue || undefined
    }))
  }

  private setAnswer(question: ChatQuestion, option?: ChatChoice, other?: string): void {
    this.answers = this.answers.map((answer): ChatAnswer => {
      if (answer.questionId !== question.id) return answer
      if (!option) return { questionId: question.id, optionIds: question.multi ? answer.optionIds : [], other }
      const selected = answer.optionIds.includes(option.id)
      const optionIds = selected ? answer.optionIds.filter((id) => id !== option.id)
        : question.multi ? [...answer.optionIds, option.id] : [option.id]
      return { questionId: question.id, optionIds, other: question.multi ? answer.other : undefined }
    })
  }

  build() {
    Column({ space: 6 }) {
      Row({ space: 8 }) {
        Text(this.prompt.title).fontColor(this.color).fontSize(15).fontWeight(FontWeight.Medium).layoutWeight(1).maxLines(2)
        Button(this.expanded ? '收起' : '展开', { type: ButtonType.Normal })
          .attributeModifier(new OrcaButtonStyle(this.muted, Color.Transparent, 34, 13))
          .onClick(() => { this.expanded = !this.expanded })
      }.width('100%')
      if (this.expanded) {
        Scroll() {
          Column({ space: 7 }) {
            if (this.prompt.text) Text(this.prompt.text).fontColor(this.color).fontSize(13).copyOption(CopyOptions.LocalDevice)
            if (this.prompt.choices.length === 2) {
              Row({ space: 8 }) {
                ForEach(this.prompt.choices, (choice: ChatChoice, index: number) => {
                  Button(choice.label, { type: ButtonType.Normal })
                    .attributeModifier(new OrcaButtonStyle(
                      index === 1 ? this.surface : this.color,
                      index === 1 ? this.color : Color.Transparent,
                      42
                    ))
                    .layoutWeight(1)
                    .border(index === 0 ? { width: 0.5, color: this.muted } : { width: 0 })
                    .enabled(!this.busy)
                    .onClick(() => this.onApprove(this.prompt, choice.id))
                }, (choice: ChatChoice) => choice.id)
              }.width('100%')
              ForEach(this.prompt.choices, (choice: ChatChoice) => {
                if (choice.detail) Text(`${choice.label}：${choice.detail}`).fontColor(this.muted).fontSize(12)
              }, (choice: ChatChoice) => `detail:${choice.id}`)
            } else {
              ForEach(this.prompt.choices, (choice: ChatChoice) => {
                Button(choice.label, { type: ButtonType.Normal })
                  .attributeModifier(new OrcaButtonStyle(this.color, Color.Transparent, 40))
                  .width('100%').border({ width: 0.5, color: this.muted }).enabled(!this.busy)
                  .onClick(() => this.onApprove(this.prompt, choice.id))
                if (choice.detail) Text(choice.detail).fontColor(this.muted).fontSize(12)
              }, (choice: ChatChoice) => choice.id)
            }
            ForEach(this.prompt.questions, (question: ChatQuestion) => {
              Text(question.title).fontColor(this.color).fontSize(14).fontWeight(FontWeight.Medium)
              ForEach(question.choices, (choice: ChatChoice) => {
                Row({ space: 8 }) {
                  Checkbox({ name: choice.id, group: `${this.scope}:${question.id}` })
                    .select(this.answers.find((answer) => answer.questionId === question.id)?.optionIds.includes(choice.id) === true)
                    .width(30).height(30).enabled(!this.busy).accessibilityText(choice.label)
                    .onChange(() => this.setAnswer(question, choice))
                  Text(choice.label).fontColor(this.color).fontSize(13).enabled(!this.busy).onClick(() => this.setAnswer(question, choice))
                }.width('100%')
                if (choice.detail) Text(choice.detail).fontColor(this.muted).fontSize(12)
              }, (choice: ChatChoice) => choice.id)
              if (question.other) {
                TextArea({ text: this.answers.find((answer) => answer.questionId === question.id)?.other ?? '',
                  placeholder: question.placeholder || '其他回答' }).height(55).fontColor(this.color).enabled(!this.busy)
                  .onChange((value: string) => this.setAnswer(question, undefined, value))
              }
            }, (question: ChatQuestion) => `${this.promptKey}:${question.id}`)
            if (this.prompt.questions.length || this.prompt.canCancel) {
              Row({ space: 6 }) {
                Blank()
                if (this.prompt.canCancel) Button('取消', { type: ButtonType.Normal })
                  .attributeModifier(new OrcaButtonStyle(this.muted)).enabled(!this.busy).onClick(() => this.onCancel(this.prompt))
                if (this.prompt.questions.length) Button('提交回答', { type: ButtonType.Normal })
                  .attributeModifier(new OrcaButtonStyle(this.surface, this.color)).enabled(!this.busy)
                  .onClick(() => this.onAnswer(this.prompt, this.answers))
              }.width('100%')
            }
          }.width('100%').alignItems(HorizontalAlign.Start)
        }.width('100%').constraintSize({ maxHeight: 230 })
      }
    }.margin({ left: 10, right: 10 }).padding(10).borderRadius(12).backgroundColor(this.surface)
  }
}
