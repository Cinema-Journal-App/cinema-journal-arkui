import { common } from '@kit.AbilityKit'
import { fileIo, picker } from '@kit.CoreFileKit'
import { taskpool, util } from '@kit.ArkTS'
import { core } from './Core'
import { BackupOptions, Credentials, fullOptions, FullOptions, publicOptions } from './Accounts'

interface ParsedDocument {
  records: Object[]
  tombstones: Object[]
  dropped: number
  posters: Record<string, Object>
  cinemaCorrections: Record<string, Object>
  settings: FullOptions | null
  isFullBackup: boolean
}

export interface ImportPreview {
  parsed: string
  typeName: string
  count: number
  dropped: number
  posters: number
  corrections: number
  tombstones: number
  hasSettings: boolean
  incomingKeys: string[]
}

export function summary(preview: ImportPreview, syncing: boolean): string {
  let message = '有效 ' + preview.count + ' 场，跳过无效记录 ' + preview.dropped + ' 条。'
  if (preview.posters + preview.corrections + preview.tombstones > 0) {
    message += '\n海报匹配 ' + preview.posters + ' 条，影院校正 ' + preview.corrections + ' 条，删除标记 ' +
      preview.tombstones + ' 条。'
  }
  if (preview.hasSettings) { message += '\n两种方式都会恢复备份中的设置。' }
  if (preview.incomingKeys.length > 0) {
    message += '本机的 ' + preview.incomingKeys.join(' / ') + ' Key 将被替换' + (syncing ? '，并参与下次同步。' : '。')
  }
  return message
}

@Concurrent
function inspect(uri: string): ImportPreview {
  let text = ''
  try {
    const file = fileIo.openSync(uri, fileIo.OpenMode.READ_ONLY)
    try {
      const size = fileIo.statSync(file.fd).size
      const bytes = new ArrayBuffer(size)
      if (size > 0 && fileIo.readSync(file.fd, bytes) !== size) { throw new Error('ReadFailed') }
      text = util.TextDecoder.create('utf-8').decodeToString(new Uint8Array(bytes))
    } finally {
      fileIo.closeSync(file)
    }
  } catch {
    throw new Error('无法读取所选文件。')
  }
  const suffix = uri.split('.').pop()?.toLowerCase() ?? ''
  const parsed = core.parseImport(text, suffix)
  const root = JSON.parse(parsed) as ParsedDocument
  const names: string[] = []
  if (root.settings?.tmdbKey) { names.push('TMDB') }
  if (root.settings?.omdbKey) { names.push('OMDb') }
  const typeName = root.isFullBackup ? '影见完整备份' :
    (suffix === 'csv' || !/^[\s\uFEFF]*[[{]/.test(text) ? 'CSV 表格' : 'JSON 记录')
  return {
    parsed: parsed, typeName: typeName, count: root.records.length, dropped: root.dropped,
    posters: Object.keys(root.posters).length, corrections: Object.keys(root.cinemaCorrections).length,
    tombstones: root.tombstones.length, hasSettings: !!root.settings, incomingKeys: names
  }
}

export async function pickDocument(host: common.UIAbilityContext): Promise<ImportPreview | undefined> {
  const options = new picker.DocumentSelectOptions()
  options.maxSelectNumber = 1
  options.fileSuffixFilters = ['备份与记录|.json,.csv', '全部文件|.*']
  const selected = await new picker.DocumentViewPicker(host).select(options)
  if (!selected.length) { return undefined }
  return readDocument(selected[0])
}

export async function readDocument(uri: string): Promise<ImportPreview> {
  let preview: ImportPreview
  try {
    preview = await taskpool.execute(inspect, uri) as ImportPreview
  } catch (e) {
    const text = (e as Error).message ?? ''
    if (text.includes('SchemaTooNew')) { throw new Error('文件来自更高版本，请更新影见后再导入。') }
    if (text.includes('InvalidFormat')) { throw new Error('无法识别文件。请选择影见完整备份、JSON 或 CSV。') }
    throw new Error('无法读取所选文件，请确认文件可用后重试。')
  }
  if (!preview.hasSettings && preview.count + preview.corrections + preview.posters + preview.tombstones === 0) {
    throw new Error('文件里没有可导入的有效数据。')
  }
  return preview
}

interface StoredRows {
  records: Object[]
}

@Concurrent
function exportFile(uri: string, mode: string, snapshot: string, settings: string): void {
  let output = ''
  if (mode === 'backup') {
    output = core.exportFullBackup(snapshot, settings)
  } else {
    const rows = JSON.stringify((JSON.parse(snapshot) as StoredRows).records)
    output = mode === 'csv' ? core.exportCsv(rows) : core.exportJson(rows)
  }
  const bytes = util.TextEncoder.create().encodeInto(output)
  try {
    const file = fileIo.openSync(uri, fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC)
    try {
      if (fileIo.writeSync(file.fd, bytes.buffer) !== bytes.byteLength) { throw new Error('WriteFailed') }
    } finally {
      fileIo.closeSync(file)
    }
  } catch {
    throw new Error('文件写入失败。')
  }
}

export async function saveDocument(uri: string, mode: string, snapshot: string,
  settings: BackupOptions, keys: Credentials): Promise<void> {
  try {
    const options = mode === 'backup' ? JSON.stringify(fullOptions(settings, keys)) : ''
    await taskpool.execute(exportFile, uri, mode, snapshot, options)
  } catch {
    throw new Error('文件保存失败，请检查目标位置和可用空间。')
  }
}

export async function chooseLocation(host: common.UIAbilityContext, name: string): Promise<string> {
  const options = new picker.DocumentSaveOptions()
  options.newFileNames = [name]
  const targets = await new picker.DocumentViewPicker(host).save(options)
  return targets[0] ?? ''
}

interface ImportResponse {
  payload: Object
  added: number
  skipped: number
  settings: FullOptions | null
}

export interface KeyChanges {
  tmdb?: string
  omdb?: string
}

interface AppliedOptions {
  settings: FullOptions
  keepGateway: boolean
  keyChanges: KeyChanges
}

export interface Imported {
  payload: string
  options: BackupOptions
  keys: KeyChanges
  changed: boolean
  notice: string
}

@Concurrent
function resolveImport(input: string, parsed: string, replace: boolean, dropped: number,
  current: string, custom: boolean, syncKeys: boolean): Imported {
  const now = Date.now()
  const incoming = JSON.parse(replace ? core.replacePayload(input, parsed, now) :
    core.mergeImport(input, parsed, now)) as ImportResponse
  let next = JSON.stringify(incoming.payload)
  let settings = JSON.parse(current) as FullOptions
  let changes: KeyChanges = {}
  let message = replace ? '已替换为 ' + incoming.added + ' 场。' :
    '新增 ' + incoming.added + ' 场，跳过重复 ' + incoming.skipped + ' 场。'
  if (dropped > 0) { message += '另有 ' + dropped + ' 条无效记录。' }
  if (incoming.settings) {
    const applied = JSON.parse(core.applyPreferences(current, JSON.stringify(incoming.settings), custom)) as AppliedOptions
    settings = applied.settings
    changes = applied.keyChanges
    if (applied.keepGateway) { message += '已保留本机自定义网关。' }
    if (syncKeys && (changes.tmdb !== undefined || changes.omdb !== undefined)) {
      next = core.updateApiKeys(next, JSON.stringify(changes), now)
    }
  }
  return {
    payload: next, options: publicOptions(settings), keys: changes, notice: message,
    changed: core.syncPayloadKey(input) !== core.syncPayloadKey(next)
  }
}

export async function applyDocument(input: string, preview: ImportPreview, replace: boolean,
  options: BackupOptions, credentials: Credentials): Promise<Imported> {
  try {
    return await taskpool.execute(resolveImport, input, preview.parsed, replace, preview.dropped,
      JSON.stringify(fullOptions(options, credentials)), !!credentials.vision['custom'], credentials.sync?.syncAPIKeys === true) as Imported
  } catch {
    throw new Error('无法导入这份文件，本机片库已保留。')
  }
}
