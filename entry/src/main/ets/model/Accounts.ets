import { asset } from '@kit.AssetStoreKit'
import { BusinessError } from '@kit.BasicServicesKit'
import { url, util } from '@kit.ArkTS'
import { core } from './Core'
import { RemoteTransport } from './RemoteTransport'

export interface DavConfig {
  url: string
  username: string
  password: string
  passphrase: string
  autoSync: boolean
  syncAPIKeys: boolean
}

export interface FilmProvider {
  id: string
  name: string
  shortName: string
  defaultModel: string
  models: string[]
  isCustom: boolean
}

export interface Credentials {
  sync: DavConfig | null
  tmdb: string
  omdb: string
  vision: Record<string, string>
}

export function emptyKeys(): Credentials {
  return { sync: null, tmdb: '', omdb: '', vision: {} }
}

export function allowedEndpoint(input: string): boolean {
  try {
    const endpoint = url.URL.parseURL(input.trim())
    const local = endpoint.hostname === '127.0.0.1' || endpoint.hostname === 'localhost'
    return (endpoint.protocol === 'https:' || (local && endpoint.protocol === 'http:')) &&
      !!endpoint.hostname && !endpoint.username && !endpoint.password && !endpoint.search && !endpoint.hash
  } catch {
    return false
  }
}

export interface TicketNames {
  titles: Record<string, string>
  cinemas: Record<string, string>
  halls: Record<string, string>
}

export interface BackupOptions {
  appearance?: string
  homeLayout?: string
  visionMode?: string
  visionProvider?: string
  visionModels?: Record<string, string>
  visionCustomBaseURL?: string
  ignoredCinemaMerges?: string[]
  ignoredTitleFixes?: string[]
  ignoredMatchReviews?: string[]
  ticketAliases?: TicketNames
}

export interface FullOptions extends BackupOptions {
  tmdbKey?: string
  omdbKey?: string
}

export function publicOptions(settings: BackupOptions): FullOptions {
  return {
    appearance: settings.appearance, homeLayout: settings.homeLayout,
    visionMode: settings.visionMode, visionProvider: settings.visionProvider,
    visionCustomBaseURL: settings.visionCustomBaseURL, visionModels: settings.visionModels,
    ignoredCinemaMerges: settings.ignoredCinemaMerges, ignoredTitleFixes: settings.ignoredTitleFixes,
    ignoredMatchReviews: settings.ignoredMatchReviews, ticketAliases: settings.ticketAliases
  }
}

export function fullOptions(settings: BackupOptions, keys: Credentials): FullOptions {
  const full: FullOptions = publicOptions(settings)
  if (keys.tmdb.length > 0) { full.tmdbKey = keys.tmdb }
  if (keys.omdb.length > 0) { full.omdbKey = keys.omdb }
  return full
}

// 凭据按用途分槽。安全存储不可用时终止加载，只有明确的 NOT_FOUND 表示未配置。
export class AccountStore {
  private providers: FilmProvider[]

  constructor(providers: FilmProvider[]) {
    this.providers = providers
  }

  private query(name: string): asset.AssetMap {
    const fields: asset.AssetMap = new Map<asset.Tag, asset.Value>()
    fields.set(asset.Tag.ALIAS, util.TextEncoder.create().encodeInto('yingjian.' + name))
    return fields
  }

  private async read(name: string): Promise<string> {
    const fields = this.query(name)
    fields.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL)
    try {
      const result = await asset.query(fields)
      const secret = result[0].get(asset.Tag.SECRET) as Uint8Array
      return util.TextDecoder.create('utf-8').decodeToString(secret)
    } catch (err) {
      if ((err as BusinessError).code === asset.ErrorCode.NOT_FOUND) { return '' }
      throw new Error('暂时无法读取安全存储，请解锁设备后重试。')
    }
  }

  private async set(name: string, secret: string): Promise<void> {
    const fields = this.query(name)
    try {
      if (secret.length === 0) {
        await asset.remove(fields)
        return
      }
      fields.set(asset.Tag.SECRET, util.TextEncoder.create().encodeInto(secret))
      fields.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_UNLOCKED)
      fields.set(asset.Tag.SYNC_TYPE, asset.SyncType.NEVER)
      fields.set(asset.Tag.CONFLICT_RESOLUTION, asset.ConflictResolution.OVERWRITE)
      await asset.add(fields)
    } catch (error) {
      if (!secret && (error as BusinessError).code === asset.ErrorCode.NOT_FOUND) { return }
      throw new Error('安全存储写入失败，请检查设备解锁状态和凭据长度。')
    }
  }

  async load(): Promise<Credentials> {
    const names: string[] = ['sync', 'tmdb', 'omdb']
    this.providers.forEach((p: FilmProvider): void => { names.push('vision.' + p.id) })
    const data = await Promise.all(names.map((n: string): Promise<string> => this.read(n)))
    const result = emptyKeys()
    if (data[0].length > 0) {
      try { result.sync = JSON.parse(data[0]) as DavConfig }
      catch { throw new Error('无法读取同步配置，安全存储原值已保留。') }
    }
    result.tmdb = data[1]
    result.omdb = data[2]
    this.providers.forEach((p: FilmProvider, i: number): void => {
      if (data[i + 3]) { result.vision[p.id] = data[i + 3] }
    })
    return result
  }

  private slots(keys: Credentials): Record<string, string> {
    const entries: Record<string, string> = {
      'sync': keys.sync ? JSON.stringify(keys.sync) : '', 'tmdb': keys.tmdb, 'omdb': keys.omdb
    }
    this.providers.forEach((p: FilmProvider): void => { entries['vision.' + p.id] = keys.vision[p.id] ?? '' })
    return entries
  }

  async save(old: Credentials, updated: Credentials): Promise<void> {
    const before = this.slots(old)
    const after = this.slots(updated)
    const written: string[] = []
    try {
      for (const name of Object.keys(after)) {
        if (after[name] !== before[name]) {
          await this.set(name, after[name])
          written.push(name)
        }
      }
    } catch (error) {
      try {
        for (const name of written.reverse()) { await this.set(name, before[name]) }
      } catch {
        throw new Error('未能还原全部凭据，请解锁设备并重新核对。')
      }
      throw error as Error
    }
  }
}

export interface ReaderConfig {
  provider: string
  baseURL?: string
  apiKey: string
  model: string
}

interface ServiceCheck {
  action: string
  key?: string
  config?: ReaderConfig
}

interface CheckResponse {
  status: string
  message: string
}

interface ModelResponse {
  check: CheckResponse
  models: string[]
}

export interface ServiceResult {
  failed: boolean
  message: string
  models: string[]
}

export async function checkService(action: string, key: string, config?: ReaderConfig): Promise<ServiceResult> {
  const client = new RemoteTransport()
  try {
    const request: ServiceCheck = config ? { action: action, config: config } : { action: action, key: key.trim() }
    const raw = await core.serviceRequest(JSON.stringify(request), (s: string): Promise<string> => client.send(s))
    const list = config ? JSON.parse(raw) as ModelResponse : undefined
    const result = list ? list.check : JSON.parse(raw) as CheckResponse
    const failed = result.status === 'failed'
    let message = result.message
    if (failed && !message.startsWith('TMDB') && !message.startsWith('OMDb') && !message.startsWith('这是 v4')) {
      message = message === 'HTTP 401' || message === 'HTTP 403' ? '服务商拒绝了这个 Key。' : '未通过验证，请检查网络、地址与 Key。'
    }
    return { failed: failed, message: message, models: list?.models ?? [] }
  } catch {
    return { failed: true, message: '未能连接服务，请检查网络后重试。', models: [] }
  } finally {
    client.close()
  }
}
