import { taskpool } from '@kit.ArkTS'
import { core } from './Core'
import { Credentials, DavConfig } from './Accounts'
import { RemoteTransport } from './RemoteTransport'
import { KeyChanges } from './Transfer'

interface ConfigResponse {
  payload: Object
  accountChanged: boolean
  invalidateSync: boolean
  keysChanged: boolean
}

export interface ConfigChange {
  payload: string
  accountChanged: boolean
  invalidateSync: boolean
}

@Concurrent
function configure(input: string, old: string, config: string, tmdb: string, omdb: string): ConfigChange {
  const change = JSON.parse(core.applySyncConfig(input, old, config, tmdb, omdb)) as ConfigResponse
  return {
    payload: change.keysChanged ? JSON.stringify(change.payload) : input,
    accountChanged: change.accountChanged, invalidateSync: change.invalidateSync
  }
}

export async function applyConfig(input: string, keys: Credentials, config: DavConfig): Promise<ConfigChange> {
  try {
    return await taskpool.execute(configure, input, JSON.stringify(keys.sync), JSON.stringify(config),
      keys.tmdb, keys.omdb) as ConfigChange
  } catch {
    throw new Error('无法保存同步配置，请检查设置后重试。')
  }
}

@Concurrent
function updateKeys(input: string, changes: string): string {
  return core.updateApiKeys(input, changes, Date.now())
}

export async function editedKeys(input: string, old: Credentials, tmdb: string, omdb: string): Promise<string> {
  if (!old.sync?.syncAPIKeys || (old.tmdb === tmdb && old.omdb === omdb)) { return input }
  const changes: KeyChanges = {}
  if (old.tmdb !== tmdb) { changes.tmdb = tmdb }
  if (old.omdb !== omdb) { changes.omdb = omdb }
  try {
    return await taskpool.execute(updateKeys, input, JSON.stringify(changes)) as string
  } catch {
    throw new Error('无法保存影片服务 Key，原值已保留。')
  }
}

interface RemoteSlot {
  value: string
}
interface SyncedSlots {
  tmdb?: RemoteSlot
  omdb?: RemoteSlot
}
interface SyncedFields {
  apiKeys?: SyncedSlots
}

export interface SyncResult {
  payload: string
  tmdb: string
  omdb: string
  serverKey: string
  pending: boolean
}

@Concurrent
function reconcile(remote: string, current: string, syncKeys: boolean, tmdb: string, omdb: string): SyncResult {
  const finalData = core.mergeSyncPayloads(remote, current)
  const slots = syncKeys ? (JSON.parse(finalData) as SyncedFields).apiKeys : undefined
  const serverKey = core.syncPayloadKey(remote)
  return {
    payload: finalData, tmdb: slots?.tmdb?.value ?? tmdb, omdb: slots?.omdb?.value ?? omdb,
    serverKey: serverKey, pending: serverKey !== core.syncPayloadKey(finalData)
  }
}

export async function receive(remote: string, current: string, keys: Credentials): Promise<SyncResult> {
  try {
    return await taskpool.execute(reconcile, remote, current, keys.sync?.syncAPIKeys === true,
      keys.tmdb, keys.omdb) as SyncResult
  } catch {
    throw new Error('无法合并网盘内容，本机记录已保留。')
  }
}

@Concurrent
function pending(input: string, syncedKey: string): boolean {
  return core.syncPayloadKey(input) !== syncedKey
}

export async function needsPush(input: string, syncedKey: string | undefined): Promise<boolean> {
  if (syncedKey === undefined) { return true }
  try {
    return await taskpool.execute(pending, input, syncedKey) as boolean
  } catch {
    throw new Error('无法比较本机与网盘内容，请重新同步。')
  }
}

export class DavRequest {
  cancelled: boolean = false

  async send(config: DavConfig, input: string): Promise<string> {
    const client = new RemoteTransport()
    try {
      return await core.webdavSync(JSON.stringify(config), input, (s: string): Promise<string> => client.send(s),
        (): boolean => this.cancelled)
    } finally {
      client.close()
    }
  }
}

export function syncProblem(message: string): string {
  if (message.includes('BadURL')) { return '请检查 WebDAV 地址。' }
  if (/HTTP (401|403)/.test(message)) { return '网盘拒绝访问，请检查用户名、应用密码和目录权限。' }
  if (message.includes('HTTP 404')) { return '未找到 WebDAV 目录，请核对地址。' }
  if (message.includes('DecryptFailed') || message.includes('InvalidFormat')) {
    return '无法读取网盘数据，请核对同步口令或检查文件是否损坏。'
  }
  if (message.includes('SchemaTooNew')) { return '网盘数据来自更高版本，请先更新影见。' }
  if (message.includes('MissingVersion')) { return '网盘只读。服务器没有提供可用的 ETag，已停止上传，本机修改仍保留。' }
  if (message.includes('Conflict')) { return '网盘连续三次发生冲突，本机修改已保留，请重新同步。' }
  if (message.includes('Cancelled')) { return '同步已取消。' }
  const status = message.match(/HTTP \d{3}/)
  return status ? '网盘请求失败（' + status[0] + '），请稍后重试。' : '未能连接网盘，请检查网络和服务器地址后重试。'
}
