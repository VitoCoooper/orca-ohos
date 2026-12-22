import { ComponentContent, UIContext } from '@kit.ArkUI'
import { OrcaTheme, resolveOrcaTheme } from './OrcaTheme'

export interface OrcaActionSheetOptions {
  title?: string
  message?: string
  sheets: SheetInfo[]
}

class OrcaActionSheetParams {
  title: string
  message: string
  sheets: SheetInfo[]
  theme: OrcaTheme
  close: () => void

  constructor(title: string, message: string, sheets: SheetInfo[], theme: OrcaTheme, close: () => void) {
    this.title = title
    this.message = message
    this.sheets = sheets
    this.theme = theme
    this.close = close
  }
}

function isDestructiveTitle(title: string | Resource): boolean {
  if (typeof title !== 'string') return false
  return title.startsWith('移除') || title.startsWith('删除') || title.startsWith('断开') || title.startsWith('清空') || title.startsWith('Force Push')
}

@Builder
function orcaActionSheetBuilder(params: OrcaActionSheetParams) {
  Column() {
    Row()
      .width(36)
      .height(4)
      .borderRadius(2)
      .backgroundColor(params.theme.borderSubtle)
      .margin({ top: 10, bottom: 8 })

    if (params.title || params.message) {
      Column({ space: 4 }) {
        if (params.title) {
          Text(params.title)
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor(params.theme.textPrimary)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
        if (params.message) {
          Text(params.message)
            .fontSize(13)
            .fontColor(params.theme.textSecondary)
            .maxLines(3)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
      }
      .width('100%')
      .padding({ left: 6, right: 6, top: 4, bottom: 14 })
      .alignItems(HorizontalAlign.Start)
    }

    Scroll() {
      Column() {
        ForEach(params.sheets, (item: SheetInfo, index: number) => {
          Column() {
            Row() {
              Text(item.title)
                .fontSize(16)
                .fontColor(isDestructiveTitle(item.title) ? params.theme.statusRed : params.theme.textPrimary)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
            }
            .width('100%')
            .height(52)
            .padding({ left: 16, right: 16 })
            .alignItems(VerticalAlign.Center)
            .stateStyles({
              pressed: { .backgroundColor(params.theme.bgRaised) },
              normal: { .backgroundColor(Color.Transparent) }
            })
            .onClick(() => {
              params.close()
              item.action()
            })

            if (index < params.sheets.length - 1) {
              Divider()
                .strokeWidth(0.5)
                .color(params.theme.borderSubtle)
                .margin({ left: 16 })
            }
          }
          .width('100%')
        }, (item: SheetInfo, index: number) => `${index}:${String(item.title)}`)
      }
      .width('100%')
      .backgroundColor(params.theme.sheetGroup)
      .borderRadius(16)
      .clip(true)
    }
    .width('100%')
    .constraintSize({ maxHeight: 380 })
    .scrollBar(BarState.Off)

    Row() {
      Text('取消')
        .fontSize(16)
        .fontWeight(FontWeight.Medium)
        .fontColor(params.theme.textPrimary)
    }
    .width('100%')
    .height(50)
    .margin({ top: 10 })
    .borderRadius(16)
    .backgroundColor(params.theme.sheetGroup)
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
    .stateStyles({
      pressed: { .backgroundColor(params.theme.bgRaised) },
      normal: { .backgroundColor(params.theme.sheetGroup) }
    })
    .onClick(() => params.close())
  }
  .width('100%')
  .constraintSize({ maxWidth: 480 })
  .padding({ left: 16, right: 16, bottom: 20 })
  .borderRadius({ topLeft: 24, topRight: 24, bottomLeft: 0, bottomRight: 0 })
  .backgroundColor(params.theme.sheetSurface)
  .alignItems(HorizontalAlign.Center)
  .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
}

export function showOrcaActionSheet(uiContext: UIContext, options: OrcaActionSheetOptions, theme?: OrcaTheme): void {
  if (!options.sheets.length) return
  const resolved = theme ?? resolveOrcaTheme(AppStorage.get<boolean>('orcaEffectiveDark') ?? AppStorage.get<boolean>('orcaDark') ?? true)
  const prompt = uiContext.getPromptAction()
  let closed = false
  let content: ComponentContent<OrcaActionSheetParams> | undefined = undefined
  const close = (): void => {
    if (closed || !content) return
    closed = true
    const current = content
    content = undefined
    prompt.closeCustomDialog(current).catch(() => {})
  }
  const params = new OrcaActionSheetParams(
    options.title ?? '',
    options.message ?? '',
    options.sheets,
    resolved,
    close
  )
  content = new ComponentContent(uiContext, wrapBuilder(orcaActionSheetBuilder), params)
  prompt.openCustomDialog(content, {
    alignment: DialogAlignment.Bottom,
    autoCancel: true,
    isModal: true,
    maskColor: '#66000000',
    onDidDisappear: () => {
      closed = true
      content = undefined
    }
  }).catch(() => {
    closed = true
    content = undefined
  })
}
