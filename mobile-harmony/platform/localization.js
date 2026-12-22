import i18n from '@ohos.i18n'

export function getLocales() {
  const tag = i18n.System?.getAppPreferredLanguage?.() || i18n.System?.getSystemLanguage?.() || 'zh-CN'
  return [{ languageTag: tag, languageCode: tag.split('-')[0] }]
}

export function useLocales() {
  return getLocales()
}
