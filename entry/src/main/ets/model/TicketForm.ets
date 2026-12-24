import { common } from '@kit.AbilityKit'
import { image } from '@kit.ImageKit'
import { Journal } from './Journal'
import { Draft, Film, Movie } from './Library'
import { TicketReader, TicketReview } from './TicketReader'
import { archivePath, captureTicket, discardFile, loadTicket, pasteTicket, savePhoto, selectTicket } from './TicketPhotos'

const labels: Record<string, string> = {
  'title': '片名', 'date': '日期', 'cinema': '影院', 'hall': '影厅', 'seat': '座位', 'region': '地区',
  'special': '特效厅', 'format': '制式', 'priceText': '票价', 'note': '备注'
}

export function fieldList(fields: string[]): string {
  return Object.keys(labels).filter((key: string): boolean => fields.includes(key))
    .map((key: string): string => labels[key]).join('、')
}

@ObservedV2
export class TicketForm {
  @Trace draft: Draft = new Draft()
  @Trace editingId: string = ''
  @Trace before?: Draft
  @Trace picture?: image.PixelMap
  @Trace archive: boolean = true
  @Trace replaced: boolean = false
  @Trace removed: boolean = false
  @Trace progress: string = ''
  @Trace notice: string = ''
  @Trace engine: string = ''
  @Trace review?: TicketReview
  @Trace pending?: Movie
  @Trace saving: boolean = false
  private reader?: TicketReader

  get adding(): boolean { return !this.editingId || this.before !== undefined }

  get fields(): Record<string, string> {
    return (this.before ? this.review?.completion?.fields : this.review?.fields) ?? {}
  }

  get marks(): Record<string, string> {
    const marks: Record<string, string> = {}
    const fields = this.fields
    const d = this.draft
    const values: Record<string, string> = {
      'title': d.title, 'date': d.date, 'cinema': d.cinema, 'hall': d.hall, 'seat': d.seat, 'region': d.region, 'special': d.special,
      'format': d.format, 'priceText': d.priceText, 'note': d.note
    }
    for (const key of Object.keys(values)) {
      if (fields[key] === values[key].trim() && (key !== 'priceText' || d.currency === fields['currency'])) {
        marks[key] = this.review?.doubtful.includes(key) ? '?' : '✓'
      }
    }
    return marks
  }

  async open(film: Film, directory: string): Promise<void> {
    this.editingId = film.record.id
    this.draft = new Draft(film)
    try {
      const photo = await loadTicket(archivePath(directory, this.editingId))
      if (!this.removed && !this.replaced) { this.picture = photo }
    } catch {}
  }

  remove(): void {
    this.picture = undefined
    this.removed = true
    this.replaced = false
  }

  complete(journal: Journal): void {
    if (this.before) {
      this.draft = this.before
      this.before = undefined
      this.editingId = ''
      return
    }
    const match = this.review?.completion
    if (!match) { return }
    const film = journal.byId.get(match.original.id)
    if (!film || film.record.updatedAt !== match.original.updatedAt) {
      journal.problem = '原记录已更改，请重新识别后补全。'
      return
    }
    this.before = this.draft
    this.editingId = film.record.id
    this.draft = new Draft(film)
    this.draft.fill(match.fields)
  }

  cancel(): void {
    this.reader?.cancel()
    this.reader = undefined
    this.progress = ''
    this.notice = '已取消识别，可手动填写或重识。'
  }

  private async source(action: string, host: common.UIAbilityContext, path: string): Promise<image.PixelMap | undefined> {
    if (action === 'share') {
      try { return await loadTicket(path) } finally { await discardFile(path) }
    }
    if (action === 'camera') { return captureTicket(host) }
    if (action === 'paste') { return pasteTicket() }
    if (action === 'album') { return selectTicket() }
    return this.picture
  }

  async start(action: string, host: common.UIAbilityContext, journal: Journal, path: string = ''): Promise<void> {
    if (this.saving || this.pending || this.progress) { return }
    this.progress = '正在读取图片…'
    this.notice = ''
    const reader = new TicketReader()
    this.reader = reader
    try {
      const pixels = await this.source(action, host, path)
      if (!pixels || reader.cancelled) { return }
      this.picture = pixels
      if (!this.adding) {
        this.removed = false
        this.replaced = true
        return
      }
      if (this.before) { this.complete(journal) }
      this.review = undefined
      this.engine = ''
      const scan = await journal.readTicket(reader, pixels, (s: string): void => {
        if (!reader.cancelled) { this.progress = s }
      })
      if (!scan || reader.cancelled) { return }
      this.engine = scan.engine
      this.notice = scan.notice
      if (Object.keys(scan.review.fields).length) {
        this.review = scan.review
        this.draft.fill(scan.review.fields)
      }
    } catch {
      if (reader.cancelled) { return }
      if (action === 'paste') { this.notice = '剪贴板里没有可读取的图片。' }
      else if (action === 'camera') { this.notice = '暂时无法拍摄，请从相册选择或手动填写。' }
      else { this.notice = '未能读取这张票，请换一张或手动填写。' }
    } finally {
      if (this.reader === reader) { this.progress = ''; this.reader = undefined }
    }
  }

  async finish(saved: Movie, directory: string, journal: Journal, skip: boolean): Promise<boolean> {
    this.saving = true
    if (!skip && (this.removed || (this.picture && (this.replaced || (this.adding && this.archive))))) {
      try {
        await savePhoto(directory, saved.id, this.removed ? undefined : this.picture)
        journal.photoRevision++
      } catch {
        this.pending = saved
        this.saving = false
        return false
      }
    }
    this.pending = undefined
    if (this.review) {
      try { await journal.learnAliases(this.review, saved) }
      catch { journal.problem = '记录已保存，但未记住票面别名。请检查可用空间。' }
    }
    this.saving = false
    return true
  }
}
