import { common, Want } from '@kit.AbilityKit'
import { util } from '@kit.ArkTS'
import { fileIo } from '@kit.CoreFileKit'
import { systemShare } from '@kit.ShareKit'
import { discardFile } from './TicketPhotos'

class TicketInbox {
  private pending: string[] = []
  private root: string = ''
  private serial: Promise<void> = Promise.resolve()
  changed?: () => void
  failed: boolean = false

  get count(): number { return this.pending.length }
  take(): string | undefined { return this.pending.shift() }

  open(host: common.UIAbilityContext): void {
    this.root = host.cacheDir + '/IncomingTickets'
    this.serial = this.restore()
  }

  private async restore(): Promise<void> {
    try {
      if (!await fileIo.access(this.root)) { return }
      const names = await fileIo.listFile(this.root)
      this.pending = names.filter((name: string): boolean => name.endsWith('.ticket')).sort()
        .map((name: string): string => this.root + '/' + name)
    } catch { this.failed = true }
    this.changed?.()
  }

  receive(want: Want): void {
    if (want.action !== 'ohos.want.action.sendData') { return }
    this.serial = this.serial.then(async (): Promise<void> => {
      const shared = await systemShare.getSharedData(want)
      const uri = shared.getRecords()[0]?.uri
      if (!uri) { throw new Error('未收到图片') }
      await this.enqueue(uri)
    }).catch((): void => { this.failed = true; this.changed?.() })
  }

  private async enqueue(uri: string): Promise<void> {
    const path = this.root + '/' + Date.now() + '-' + util.generateRandomUUID() + '.ticket'
    try {
      if (!await fileIo.access(this.root)) { await fileIo.mkdir(this.root) }
      const input = await fileIo.open(uri, fileIo.OpenMode.READ_ONLY)
      try { await fileIo.copyFile(input.fd, path + '.part') }
      finally { await fileIo.close(input) }
      await fileIo.rename(path + '.part', path)
    } catch {
      await discardFile(path + '.part')
      throw new Error('无法暂存图片')
    }
    this.pending.push(path)
    this.changed?.()
  }
}

export const inbox = new TicketInbox()
