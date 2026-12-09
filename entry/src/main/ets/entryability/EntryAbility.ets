import { Configuration, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit'
import { window } from '@kit.ArkUI'
import { deviceInfo } from '@kit.BasicServicesKit'
import { launchIntents } from './LaunchIntents'

const PC_DECOR_HEIGHT = 52
const PC_FALLBACK_RIGHT_INSET = 148
const PC_TITLE_BUTTON_GAP = 8

export default class EntryAbility extends UIAbility {
  private mainWindow?: window.Window
  private readonly isPc: boolean = deviceInfo.deviceType === '2in1'
  private readonly onTitleButtonRectChange = (rect: window.TitleButtonRect): void => {
    this.syncTitleInsets(rect)
  }
  private readonly onWindowStatusChange = (_status: window.WindowStatusType): void => {
    this.syncTitleInsets()
  }

  private receiveIntent(want: Want): void {
    if (want.uri?.startsWith('orca://') && want.uri.length <= 32768) launchIntents.submit(want.uri)
  }

  private applyDecorButtonStyle(win: window.Window | undefined, colorMode?: ConfigurationConstant.ColorMode): void {
    if (!win || !this.isPc) return
    const mode = colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT
      ? ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT
      : ConfigurationConstant.ColorMode.COLOR_MODE_DARK
    try {
      win.setDecorButtonStyle({ colorMode: mode })
    } catch {
      // Decor button styling is best-effort on 2in1 devices.
    }
  }

  private syncTitleInsets(rect?: window.TitleButtonRect): void {
    const win = this.mainWindow
    if (!win || !this.isPc) {
      AppStorage.setOrCreate('orcaTitleRightInset', 0)
      AppStorage.setOrCreate('orcaTitleBarHeight', 0)
      return
    }
    let status: window.WindowStatusType = window.WindowStatusType.UNDEFINED
    try {
      status = win.getWindowStatus()
    } catch {
      // Ignore if window status is unavailable.
    }
    if (status === window.WindowStatusType.FULL_SCREEN) {
      AppStorage.setOrCreate('orcaTitleRightInset', 0)
      AppStorage.setOrCreate('orcaTitleBarHeight', 0)
      return
    }
    let area: window.TitleButtonRect | undefined = rect
    if (!area) {
      try {
        area = win.getTitleButtonRect()
      } catch {
        area = undefined
      }
    }
    let decorHeight = PC_DECOR_HEIGHT
    try {
      const height = win.getWindowDecorHeight()
      if (height >= 37 && height <= 112) decorHeight = height
    } catch {
      // Keep default decor height.
    }
    if (area && area.width > 0) {
      const inset = Math.ceil(Math.max(0, area.right) + area.width + PC_TITLE_BUTTON_GAP)
      const barHeight = Math.max(decorHeight, Math.ceil(Math.max(0, area.top) + area.height))
      AppStorage.setOrCreate('orcaTitleRightInset', inset)
      AppStorage.setOrCreate('orcaTitleBarHeight', barHeight)
    } else if (rect !== undefined) {
      AppStorage.setOrCreate('orcaTitleRightInset', 0)
      AppStorage.setOrCreate('orcaTitleBarHeight', 0)
    } else {
      AppStorage.setOrCreate('orcaTitleRightInset', PC_FALLBACK_RIGHT_INSET)
      AppStorage.setOrCreate('orcaTitleBarHeight', decorHeight)
    }
  }

  private configurePcWindow(win?: window.Window): void {
    if (!win || !this.isPc) return
    try { win.setWindowDecorVisible(false) } catch {}
    try { win.setWindowDecorHeight(PC_DECOR_HEIGHT) } catch {}
    try { win.setWindowTitleMoveEnabled(true) } catch {}
    this.applyDecorButtonStyle(win, this.context.config.colorMode)
    try { win.on('windowTitleButtonRectChange', this.onTitleButtonRectChange) } catch {}
    try { win.on('windowStatusChange', this.onWindowStatusChange) } catch {}
    this.syncTitleInsets()
  }

  onCreate(want: Want): void { this.receiveIntent(want) }
  onNewWant(want: Want): void { this.receiveIntent(want) }
  onForeground(): void { AppStorage.setOrCreate('orcaForeground', true) }
  onBackground(): void { AppStorage.setOrCreate('orcaForeground', false) }

  onConfigurationUpdate(configuration: Configuration): void {
    AppStorage.setOrCreate('orcaDark', configuration.colorMode !== ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT)
    this.applyDecorButtonStyle(this.mainWindow, configuration.colorMode)
  }

  onWindowStageCreate(stage: window.WindowStage): void {
    this.onConfigurationUpdate(this.context.config)
    AppStorage.setOrCreate('orcaTitleRightInset', 0)
    AppStorage.setOrCreate('orcaTitleBarHeight', 0)
    let win: window.Window | undefined = undefined
    try {
      win = stage.getMainWindowSync()
      this.mainWindow = win
      if (this.isPc) {
        win.setWindowDecorVisible(false)
      }
    } catch {
      // Main window setup will retry after content loads if needed.
    }
    stage.loadContent('pages/OrcaHome', (err) => {
      if (err && err.code) return
      if (!this.mainWindow) {
        try { this.mainWindow = stage.getMainWindowSync() } catch {}
      }
      this.configurePcWindow(this.mainWindow)
    })
  }

  onWindowStageDestroy(): void {
    if (this.mainWindow && this.isPc) {
      try { this.mainWindow.off('windowTitleButtonRectChange', this.onTitleButtonRectChange) } catch {}
      try { this.mainWindow.off('windowStatusChange', this.onWindowStatusChange) } catch {}
    }
    this.mainWindow = undefined
  }
}
