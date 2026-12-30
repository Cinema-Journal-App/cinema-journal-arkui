import { taskpool } from '@kit.ArkTS'
import { core } from './Core'
import { Credentials, FilmProvider } from './Accounts'

export function localDay(day: Date = new Date()): string {
  return String(day.getFullYear()).padStart(4, '0') + '.' + String(day.getMonth() + 1).padStart(2, '0') +
    '.' + String(day.getDate()).padStart(2, '0')
}

export interface RecordCustomField {
  name: string
  value: string
}

export interface Movie {
  id: string
  title: string
  date: string
  cinema: string
  hall: string
  seat: string
  region: string
  special: string | null
  format: string
  price: number | null
  currency: string
  note: string | null
  customFields?: RecordCustomField[]
  year: number
  updatedAt: number
}

export interface TicketPrint {
  chainLogo: string | null
  filmLogo: string | null
  hallLogo: string | null
  primaryLogo: string | null
  merged: boolean
  listTint: string
  summarySounds: string[]
  soundLogos: string[]
  dimension: string | null
  extra: string | null
  variant: string | null
  category: string
  tint: string
  filmColor: string
  hallColor: string
}

export interface PosterMatch {
  id: number
  title: string
  poster: string | null
  year: number | null
}

export interface Film {
  poster: PosterMatch | null
  posterUpdatedAt: number | null
  posterCaption: string
  record: Movie
  ordinal: number
  yearOrdinal: number
  viewingYear: number
  month: number
  upcoming: boolean
  relativeDate: string | null
  fullDate: string
  spokenDate: string
  spokenPrice: string
  shortDate: string
  shortFormat: string
  placeLine: string
  priceLabel: string
  priceText: string
  ticketNumber: string
  print: TicketPrint
  posterText: string
  vertical: boolean
  topColor: string
  bottomColor: string
}

export function spokenSummary(film: Film): string {
  const cinema = film.record.cinema
  return [film.record.title, film.upcoming ? '待看' : '', film.spokenDate,
    cinema === '?' || cinema === '？' ? '' : cinema, film.record.format, '票价' + film.spokenPrice]
    .filter((part: string): boolean => part.length > 0).join('，')
}

export interface YearBlock {
  year: number
  start: number
  count: number
  spendLabel: string
}

export interface Feature {
  id: string
  label: string
  caption: string
}

export interface Cinema {
  key: string
  label: string
  name: string
  region: string
  halls: string[]
}

export interface Library {
  items: Film[]
  sections: YearBlock[]
  featured: Feature[]
  canShuffle: boolean
  cinemas: Cinema[]
  regionByCinema: Record<string, string>
  customFieldNames?: string[]
  regions: string[]
  formats: string[]
  regionCount: number
  cinemaCount: number
}

export interface RecordOptions {
  formats: string[]
  specialHalls: string[]
  currencies: string[]
  currencyNames: string[]
  providers: FilmProvider[]
}

@ObservedV2
export class DraftField {
  private static nextId: number = 0
  readonly id: number = ++DraftField.nextId
  @Trace name: string = ''
  @Trace value: string = ''

  constructor(name: string, value: string = '') {
    this.name = name
    this.value = value
  }

  get incomplete(): boolean {
    return (this.name.trim().length === 0) !== (this.value.trim().length === 0)
  }
}

@ObservedV2
export class Draft {
  @Trace title: string = ''
  @Trace date: string = localDay()
  @Trace cinema: string = ''
  @Trace hall: string = ''
  @Trace seat: string = ''
  @Trace region: string = ''
  @Trace format: string = '2D'
  @Trace special: string = ''
  @Trace priceText: string = ''
  @Trace currency: string = 'CNY'
  @Trace note: string = ''
  @Trace customFields: DraftField[] = []

  fill(fields: Record<string, string>): void {
    this.title = fields['title'] ?? this.title
    this.date = fields['date'] ?? this.date
    this.cinema = fields['cinema'] ?? this.cinema
    this.region = fields['region'] ?? this.region
    this.hall = fields['hall'] ?? this.hall
    this.seat = fields['seat'] ?? this.seat
    this.format = fields['format'] ?? this.format
    this.special = fields['special'] ?? this.special
    this.priceText = fields['priceText'] ?? this.priceText
    this.currency = fields['currency'] ?? this.currency
    this.note = fields['note'] ?? this.note
  }

  constructor(film?: Film) {
    if (!film) { return }
    const m = film.record
    this.title = m.title
    this.date = m.date
    this.cinema = m.cinema
    this.hall = m.hall
    this.seat = m.seat
    this.region = m.region
    this.format = m.format
    this.special = m.special ?? ''
    this.priceText = film.priceText
    this.currency = m.currency
    this.note = m.note ?? ''
    this.customFields = (m.customFields ?? []).map((f: RecordCustomField): DraftField => new DraftField(f.name, f.value))
  }
}

export interface Deleted {
  record: Movie
  deletedAt: number
}

export interface Change {
  action: string
  record?: Movie
  id?: string
  deletion?: Deleted
}

interface Mutation {
  id: string
  changed: boolean
  deletion: Deleted | null
  payloadJson: string
}

export interface Prepared {
  record: Movie
  duplicate: Movie | null
}

export interface Edition {
  changedId: string
  payload: string
  library: Library
  options: RecordOptions
  deletion: Deleted | null
}

// 快照原文只在存储和工作线程之间传递。落盘成功才把新片库交给页面。
@Concurrent
function buildEdition(directory: string, input: string, action: string, day: string, seed: number,
  syncKeys: boolean, tmdb: string, omdb: string): Edition {
  let payload = input.length > 0 ? input : core.localStoreLoad(directory, syncKeys, tmdb, omdb)
  let deletion: Deleted | null = null
  let changed: boolean = false
  let changedId = ''
  if (action.length > 0) {
    const update = JSON.parse(core.applyRecordChange(payload, action, Date.now())) as Mutation
    changedId = update.id
    deletion = update.deletion
    changed = update.changed
    payload = update.payloadJson
  }
  const library = JSON.parse(core.buildLibrary(payload, day, seed)) as Library
  const options = JSON.parse(core.recordOptions()) as RecordOptions
  if (changed) { core.localStoreSave(directory, payload) }
  return { changedId: changedId, payload: payload, library: library, options: options, deletion: deletion }
}

@Concurrent
function prepare(input: string, draft: string, editing: string): Prepared {
  return JSON.parse(core.prepareRecord(input, draft, editing)) as Prepared
}

@Concurrent
function storeSnapshot(directory: string, input: string): void {
  core.localStoreSave(directory, input)
}

export class LibraryStore {
  private payload: string = ''
  private files: string
  constructor(directory: string) {
    this.files = directory
  }

  get data(): string { return this.payload }

  async preview(next: string, day: string, seed: number): Promise<Edition> {
    try {
      return await taskpool.execute(buildEdition, this.files, next, '', day, seed, false, '', '') as Edition
    } catch {
      throw new Error('无法生成片库预览，本机记录已保留。')
    }
  }

  async save(next: string): Promise<void> {
    if (next === this.payload) { return }
    try {
      await taskpool.execute(storeSnapshot, this.files, next)
      this.payload = next
    } catch {
      throw new Error('未能保存更改，请检查可用空间后重试。')
    }
  }

  async read(day: string, seed: number, change?: Change, keys?: Credentials): Promise<Edition> {
    try {
      const edition = await taskpool.execute(buildEdition, this.files, this.payload,
        change ? JSON.stringify(change) : '', day, seed, keys?.sync?.syncAPIKeys === true,
        keys?.tmdb ?? '', keys?.omdb ?? '') as Edition
      this.payload = edition.payload
      return edition
    } catch (error) {
      const message = (error as Error).message ?? String(error)
      if (message.includes('SchemaTooNew')) {
        throw new Error('这份存档由新版影见创建，请更新应用后再读取。')
      }
      if (change) { throw new Error('未能保存更改，请检查可用空间后重试。') }
      throw new Error(message.includes('InvalidFormat') ? '存档格式无法识别。原文件已保留，请检查后重试。' :
        '未能读取片库，原文件已保留。')
    }
  }

  async prepare(draft: Draft, id: string): Promise<Prepared> {
    let prepared: Prepared
    try {
      prepared = await taskpool.execute(prepare, this.payload, JSON.stringify(draft,
        ['title', 'date', 'cinema', 'hall', 'seat', 'region', 'special', 'format', 'priceText', 'currency', 'note',
          'customFields', 'name', 'value']), id) as Prepared
    } catch {
      throw new Error('请检查片名和日期后重试。')
    }
    const filled = draft.customFields.filter((f: DraftField): boolean =>
      f.name.trim().length > 0 || f.value.trim().length > 0).length
    if ((prepared.record.customFields?.length ?? 0) !== filled) {
      throw new Error('当前版本无法完整保存自定义栏。请先复制填写的内容，再更新影见。')
    }
    return prepared
  }
}
