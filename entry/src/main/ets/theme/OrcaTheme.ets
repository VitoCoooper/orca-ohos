import { common2D, drawing } from '@kit.ArkGraphics2D'

export interface OrcaTheme {
  readonly dark: boolean
  readonly bgBase: string
  readonly bgPanel: string
  readonly bgRaised: string
  readonly borderSubtle: string
  readonly groupedPage: string
  readonly sheetSurface: string
  readonly sheetGroup: string
  readonly translucentFill: string
  readonly composerSurface: string
  readonly composerBorder: string
  readonly composerControl: string
  readonly floatingCardBorder: string
  readonly inputBorder: string
  readonly chatCanvas: string
  readonly chatPanel: string
  readonly chatUserSurface: string
  readonly chatUserBorder: string
  readonly textPrimary: string
  readonly textSecondary: string
  readonly textMuted: string
  readonly accentBlue: string
  readonly onAccent: string
  readonly statusGreen: string
  readonly statusAmber: string
  readonly statusRed: string
  readonly gitDecorationModified: string
  readonly agentQuestion: string
  readonly agentQuestionText: string
  readonly agentQuestionTint: string
  readonly mergeGreen: string
  readonly terminalBg: string
  readonly terminalKeyBg: string
  readonly terminalFg: string
  readonly primaryButtonBg: string
  readonly primaryButtonFg: string
}

export const ORCA_DARK_THEME: OrcaTheme = {
  dark: true,
  bgBase: '#0A0A0A',
  bgPanel: '#171717',
  bgRaised: '#262626',
  borderSubtle: '#1F1F1F',
  groupedPage: '#0A0A0A',
  sheetSurface: '#171717',
  sheetGroup: '#262626',
  translucentFill: '#2E2E32',
  composerSurface: '#1F1F1F',
  composerBorder: '#2C2C2E',
  composerControl: '#262626',
  floatingCardBorder: '#333336',
  inputBorder: '#737373',
  chatCanvas: '#161616',
  chatPanel: '#262626',
  chatUserSurface: '#262626',
  chatUserBorder: '#323232',
  textPrimary: '#FAFAFA',
  textSecondary: '#ACACAC',
  textMuted: '#898989',
  accentBlue: '#3276F2',
  onAccent: '#FFFFFF',
  statusGreen: '#86EFAC',
  statusAmber: '#EAB308',
  statusRed: '#FF6568',
  gitDecorationModified: '#e2c08d',
  agentQuestion: '#F97316',
  agentQuestionText: '#FDBA74',
  agentQuestionTint: '#2B1B10',
  mergeGreen: '#16A34A',
  terminalBg: '#1A1B26',
  terminalKeyBg: '#242636',
  terminalFg: '#E6E8F0',
  primaryButtonBg: '#E5E5E5',
  primaryButtonFg: '#0A0A0A'
}

export const ORCA_LIGHT_THEME: OrcaTheme = {
  dark: false,
  bgBase: '#FFFFFF',
  bgPanel: '#FAFAFA',
  bgRaised: '#F5F5F5',
  borderSubtle: '#E5E5E5',
  groupedPage: '#F5F5F5',
  sheetSurface: '#F5F5F5',
  sheetGroup: '#FFFFFF',
  translucentFill: '#E5E5EA',
  composerSurface: '#FFFFFF',
  composerBorder: '#DCDCE0',
  composerControl: '#F5F5F5',
  floatingCardBorder: '#D8D8DC',
  inputBorder: '#737373',
  chatCanvas: '#FFFFFF',
  chatPanel: '#FAFAFA',
  chatUserSurface: '#F5F5F5',
  chatUserBorder: '#E5E5EA',
  textPrimary: '#0A0A0A',
  textSecondary: '#696969',
  textMuted: '#696969',
  accentBlue: '#225BE3',
  onAccent: '#FFFFFF',
  statusGreen: '#147638',
  statusAmber: '#CA8A04',
  statusRed: '#E40014',
  gitDecorationModified: '#895503',
  agentQuestion: '#EA580C',
  agentQuestionText: '#C2410C',
  agentQuestionTint: '#FFF1E8',
  mergeGreen: '#16A34A',
  terminalBg: '#1A1B26',
  terminalKeyBg: '#242636',
  terminalFg: '#E6E8F0',
  primaryButtonBg: '#171717',
  primaryButtonFg: '#FFFFFF'
}

export function resolveOrcaTheme(dark: boolean): OrcaTheme {
  return dark ? ORCA_DARK_THEME : ORCA_LIGHT_THEME
}

const iconTintCache = new Map<string, drawing.ColorFilter>()

export function orcaIconTint(hex: string): drawing.ColorFilter {
  const cached = iconTintCache.get(hex)
  if (cached) return cached
  const clean = hex.startsWith('#') ? hex.slice(1) : hex
  const parsed = parseInt(clean.length === 6 ? clean : 'FAFAFA', 16)
  const color: common2D.Color = {
    alpha: 255,
    red: (parsed >> 16) & 0xff,
    green: (parsed >> 8) & 0xff,
    blue: parsed & 0xff
  }
  const filter = drawing.ColorFilter.createBlendModeColorFilter(color, drawing.BlendMode.SRC_IN)
  iconTintCache.set(hex, filter)
  return filter
}
