import { ComponentContent, UIContext } from '@kit.ArkUI'
import { OrcaTheme, resolveOrcaTheme } from './OrcaTheme'

export interface OrcaDialogButton {
  value: string
  fontColor?: ResourceColor
  action: () => void
}

export interface OrcaAlertDialogOptions {
  title?: string
  message: string
  primaryButton?: OrcaDialogButton
  secondaryButton?: OrcaDialogButton
}

class OrcaAlertDialogParams {
  title: string
  message: string
  primaryButton?: OrcaDialogButton
  secondaryButton?: OrcaDialogButton
  theme: OrcaTheme
  close: () => void

  constructor(
    title: string,
    message: string,
    primaryButton: OrcaDialogButton | undefined,
    secondaryButton: OrcaDialogButton | undefined,
    theme: OrcaTheme,
    close: () => void
  ) {
    this.title = title
    this.message = message
    this.primaryButton = primaryButton
    this.secondaryButton = secondaryButton
    this.theme = theme
    this.close = close
  }
}

function isDestructiveButton(button?: OrcaDialogButton): boolean {
  if (!button) return false
  if (button.fontColor !== undefined) return true
  const text = button.value
  return text.startsWith('删除') || text.startsWith('移除') || text.startsWith('断开') ||
    text.startsWith('一并删除') || text.startsWith('放弃') || text.startsWith('舍弃') ||
    text.startsWith('取消等待') || text.startsWith('关闭') || text.startsWith('清空')
}

@Builder
function orcaAlertDialogBuilder(params: OrcaAlertDialogParams) {
  Column({ space: 14 }) {
    if (params.title) {
      Text(params.title)
        .fontSize(17)
        .fontWeight(FontWeight.Medium)
        .fontColor(params.theme.textPrimary)
        .width('100%')
    }
    if (params.message) {
      Text(params.message)
        .fontSize(params.title ? 14 : 16)
        .lineHeight(params.title ? 20 : 22)
        .fontColor(params.title ? params.theme.textSecondary : params.theme.textPrimary)
        .width('100%')
    }
    Row({ space: 10 }) {
      if (params.primaryButton) {
        Row() {
          Text(params.primaryButton.value)
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(params.theme.textSecondary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .height(44)
        .padding({ left: 10, right: 10 })
        .borderRadius(12)
        .backgroundColor(params.theme.bgRaised)
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .onClick(() => {
          params.close()
          params.primaryButton?.action()
        })
      }
      if (params.secondaryButton) {
        Row() {
          Text(params.secondaryButton.value)
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(isDestructiveButton(params.secondaryButton) ? params.theme.onAccent : params.theme.primaryButtonFg)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .height(44)
        .padding({ left: 10, right: 10 })
        .borderRadius(12)
        .backgroundColor(isDestructiveButton(params.secondaryButton) ? params.theme.statusRed : params.theme.primaryButtonBg)
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .onClick(() => {
          params.close()
          params.secondaryButton?.action()
        })
      }
    }
    .width('100%')
    .margin({ top: 4 })
  }
  .width('86%')
  .constraintSize({ maxWidth: 360 })
  .padding(20)
  .borderRadius(20)
  .backgroundColor(params.theme.sheetGroup)
  .border({ width: 1, color: params.theme.floatingCardBorder })
}

export function showOrcaAlertDialog(uiContext: UIContext, options: OrcaAlertDialogOptions, theme?: OrcaTheme): void {
  const resolved = theme ?? resolveOrcaTheme(AppStorage.get<boolean>('orcaEffectiveDark') ?? AppStorage.get<boolean>('orcaDark') ?? true)
  const prompt = uiContext.getPromptAction()
  let closed = false
  let content: ComponentContent<OrcaAlertDialogParams> | undefined = undefined
  const close = (): void => {
    if (closed || !content) return
    closed = true
    const current = content
    content = undefined
    prompt.closeCustomDialog(current).catch(() => {})
  }
  const params = new OrcaAlertDialogParams(
    options.title ?? '',
    options.message,
    options.primaryButton,
    options.secondaryButton,
    resolved,
    close
  )
  content = new ComponentContent(uiContext, wrapBuilder(orcaAlertDialogBuilder), params)
  prompt.openCustomDialog(content, {
    alignment: DialogAlignment.Center,
    autoCancel: true,
    isModal: true,
    maskColor: '#73000000',
    onDidDisappear: () => {
      closed = true
      content = undefined
    }
  }).catch(() => {
    closed = true
    content = undefined
  })
}
