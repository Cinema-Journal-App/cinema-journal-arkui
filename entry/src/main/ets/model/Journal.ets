import { common, ConfigurationConstant } from '@kit.AbilityKit'
import { WindowInsets } from './WindowLayout'
import { preferences } from '@kit.ArkData'
import { Change, Cinema, Deleted, Draft, Edition, Film, Library, LibraryStore, localDay, Movie, PosterMatch, Prepared, RecordOptions } from './Library'
import { CinemaEdit, CinemaPreview, Venue, VenueDesk, VenueFilter, VenueTask, CinemaPoint,
  applyLocation, venueList, previewCinema } from './Venues'
import { FilmStatistics, statistics } from './Statistics'
import { PlaceSearch } from './PlaceSearch'
import { core } from './Core'
import { applyFilmChange, FilmChange, photoIDs, previewTitles, SearchFilter, searchRecords, SearchResults,
  TitleChange, TitleDesk, titleReport } from './Discovery'
import { FilmCatalog, PosterMatcher } from './FilmCatalog'
import { inbox } from './TicketInbox'
import { savePhoto } from './TicketPhotos'
import { TicketReader, TicketResult, TicketReview } from './TicketReader'
import { image } from '@kit.ImageKit'
import { AccountStore, allowedEndpoint, BackupOptions, Credentials, DavConfig, emptyKeys, publicOptions, TicketNames } from './Accounts'
import { applyDocument, chooseLocation, ImportPreview, pickDocument, saveDocument } from './Transfer'
import { applyConfig, DavRequest, editedKeys, needsPush, receive, syncProblem } from './Sync'

export const themeNames: string[] = ['跟随系统', '浅色', '深色']
const themeValues: string[] = ['system', 'light', 'dark']

export function setAppearance(host: common.UIAbilityContext, appearance: string): void {
  try {
    host.getApplicationContext().setColorMode(appearance === '深色' ? ConfigurationConstant.ColorMode.COLOR_MODE_DARK :
      (appearance === '浅色' ? ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT : ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET))
  } catch {
    console.warn('无法切换外观')
  }
}

@ObservedV2
export class Journal {
  readonly routes: NavPathStack = new NavPathStack()
  @Trace appearance: string = themeNames[0]
  @Trace tickets: boolean = false
  @Trace reduced: boolean = false
  readonly insets: WindowInsets = new WindowInsets()

  @Computed
  get largeWindow(): boolean { return this.insets.largeWindow }

  @Computed
  get panelBottom(): number { return this.largeWindow ? 0 : this.insets.bottom }

  @Trace reading: boolean = false
  @Trace foreground: boolean = true
  @Trace busy: boolean = false
  @Trace loaded: boolean = false
  @Trace problem: string = ''
  @Trace undoable: Deleted | null = null
  @Trace anchor: string = ''
  @Trace pages: Film[] = []
  @Trace seed: number = 0
  @Trace library: Library = {
    items: [], sections: [], featured: [], canShuffle: false, cinemas: [], regions: [], formats: [], regionCount: 0, cinemaCount: 0
  }
  options: RecordOptions = JSON.parse(core.recordOptions()) as RecordOptions
  @Trace keys: Credentials = emptyKeys()
  @Trace settings: BackupOptions = {}
  @Trace syncing: boolean = false
  @Trace syncError: string = ''
  @Trace pending: boolean = false
  @Trace syncedAt: number = 0
  @Trace notice: string = ''
  @Trace preview?: ImportPreview
  private readonly accounts: AccountStore = new AccountStore(this.options.providers)
  private syncedKey?: string
  private active?: DavRequest
  private lastPull: number = 0
  private autoTimer: number = -1
  private tail: Promise<void> = Promise.resolve()
  private disposed: boolean = false
  @Trace byId: Map<string, Film> = new Map<string, Film>()
  byCinema: Map<string, Cinema> = new Map<string, Cinema>()
  visitGroup: string = ''
  visitIDs: string[] = []
  shareYear: number = 0
  shareID: string = ''
  reel: Film[] = []
  reelStart: number = 0
  shuffle: boolean = false
  selected: string = ''
  scoped: boolean = false
  origin: string = ''
  @Trace lifting: string = ''
  @Trace tearing: string = ''
  @Trace selectedCinema: string = ''
  readonly locator: PlaceSearch
  venueTask?: VenueTask
  posterTitle: string = ''
  titleNames: string[] = []
  titleTarget: string = ''
  readonly catalog: FilmCatalog
  readonly matcher: PosterMatcher
  editing?: Film
  initialAction: string = ''
  sharedFile: string = ''
  @Trace waiting: number = 0
  @Trace photoRevision: number = 0
  private day: string = ''
  private expiry: number = -1
  private store: LibraryStore
  private host: common.UIAbilityContext
  private prefs?: preferences.Preferences

  constructor(host: common.UIAbilityContext) {
    this.host = host
    this.locator = new PlaceSearch(host)
    this.catalog = new FilmCatalog(host.cacheDir)
    this.matcher = new PosterMatcher((key: string, matches: Record<string, PosterMatch | null>): Promise<void> => {
      return this.serial(async (): Promise<void> => {
        if (this.disposed || key !== this.keys.tmdb) { return }
        try {
          await this.cleanup({ action: 'matchMissing', matches: matches })
        } catch (e) {
          this.problem = (e as Error).message
        }
      })
    })
    this.store = new LibraryStore(host.filesDir)
    inbox.changed = (): void => this.nextTicket()
    try {
      this.prefs = preferences.getPreferencesSync(host, { name: 'journal' })
      this.tickets = this.prefs.getSync('tickets', false) as boolean
      this.appearance = this.prefs.getSync('appearance', themeNames[0]) as string
      this.reduced = this.prefs.getSync('reduced', false) as boolean
    } catch {
      console.warn('无法读取显示偏好，使用默认布局')
    }
  }

  private async remember(key: string, value: string | boolean): Promise<void> {
    try {
      this.prefs?.putSync(key, value)
      await this.prefs?.flush()
    } catch {
      this.problem = '显示偏好未能保存，本次仍然有效。'
    }
  }

  changeTheme(name: string): void {
    if (this.busy) { return }
    this.appearance = name
    setAppearance(this.host, name)
    this.remember('appearance', name)
  }

  toggleLayout(): void {
    if (this.busy) { return }
    this.tickets = !this.tickets
    this.remember('tickets', this.tickets)
  }

  toggleMotion(): void {
    this.reduced = !this.reduced
    this.remember('reduced', this.reduced)
  }

  private async publish(seed: number, change?: Change): Promise<Edition> {
    const day = localDay()
    const edition = await this.store.read(day, seed, change, this.loaded ? undefined : this.keys)
    this.show(edition, day, seed)
    if (change) { this.changed(); this.matchMissing() }
    return edition
  }

  private show(edition: Edition, day: string, seed: number): void {
    const films = new Map<string, Film>()
    edition.library.items.forEach((film: Film): void => { films.set(film.record.id, film) })
    this.byId = films
    this.byCinema.clear()
    edition.library.cinemas.forEach((c: Cinema): void => { this.byCinema.set(c.name, c) })
    this.options = edition.options
    this.library = edition.library
    if (this.pages.length > 0) {
      const position = this.pages.findIndex((f: Film): boolean => f.record.id === this.selected)
      this.pages = this.pages.filter((f: Film): boolean => this.byId.has(f.record.id))
        .map((f: Film): Film => this.byId.get(f.record.id)!)
      if (!this.byId.has(this.selected)) {
        const nearest = Math.max(0, Math.min(position, this.pages.length - 1))
        this.selected = this.pages[nearest]?.record.id ?? ''
      }
      if (!edition.deletion && this.pages.length === 0) { this.routes.removeByName('detail') }
    }
    this.day = day
    this.seed = seed
    this.loaded = true
  }

  private serial(work: () => Promise<void>): Promise<void> {
    const job = this.tail.then(work)
    this.tail = job.catch((): void => {})
    return job
  }

  private async run(work: () => Promise<void>): Promise<boolean> {
    if (this.busy) { return false }
    this.problem = ''
    this.busy = true
    try {
      await this.serial(work)
      return true
    } catch (error) {
      this.problem = (error as Error).message
      return false
    } finally {
      this.busy = false
      this.nextTicket()
    }
  }

  load(): void {
    this.run(async (): Promise<void> => {
      this.keys = await this.accounts.load()
      try {
        this.settings = JSON.parse(this.prefs?.getSync('options', '{}') as string ?? '{}') as BackupOptions
        this.syncedAt = (this.prefs?.getSync('lastSync', 0) as number) ?? 0
      } catch {
        throw new Error('无法读取本机设置，原文件已保留。')
      }
      await this.publish(0)
      this.matchMissing()
      this.onActive()
    })
  }

  refresh(shuffle: boolean = false): void {
    if (!this.loaded || (!shuffle && localDay() === this.day)) { return }
    this.run(async (): Promise<void> => { await this.publish(shuffle ? this.seed + 1 : 0) })
  }

  private push(name: string): void {
    this.routes.pushPath({ name: name }, !this.reduced)
  }

  async photos(): Promise<string[]> {
    return (await photoIDs(this.host.filesDir)).filter((id: string): boolean => this.byId.has(id))
  }

  results(filter: SearchFilter): Promise<SearchResults> {
    return searchRecords(this.store.data, filter)
  }

  titles(query: string): Promise<TitleDesk> {
    return titleReport(this.store.data, query)
  }

  previewTitle(names: string[], target: string): Promise<TitleChange> {
    return previewTitles(this.store.data, names, target)
  }

  statistics(year: number): Promise<FilmStatistics> {
    return statistics(this.store.data, this.library, year)
  }

  visits(title: string, ids: string[]): void {
    if (this.busy) { return }
    this.visitGroup = title
    this.visitIDs = ids
    this.push('visits')
  }

  share(id: string, year: number = 0): void {
    if (this.busy) { return }
    this.shareID = id
    this.shareYear = year
    this.push('share')
  }

  play(year: number = 0, start: string = '', shuffle: boolean = false): void {
    if (this.busy) { return }
    this.reel = year ? this.library.items.filter((f: Film): boolean => f.viewingYear === year) : this.library.items
    if (!this.reel.length) { return }
    this.reelStart = Math.max(0, this.reel.findIndex((f: Film): boolean => f.record.id === start))
    this.shuffle = shuffle
    this.push('screening')
  }

  cinema(name: string): void {
    if (this.busy) { return }
    this.selectedCinema = name
    this.push('cinema')
  }

  venues(filter: VenueFilter): Promise<VenueDesk> {
    return venueList(this.store.data, filter)
  }

  reviseCinema(venue: Venue, change: string, names: string[] = [venue.name]): void {
    if (this.busy) { return }
    this.venueTask = { change: change, venue: venue, names: names }
    this.push('changeCinema')
  }

  cinemaPreview(edit: CinemaEdit): Promise<CinemaPreview> {
    return previewCinema(this.store.data, edit)
  }

  async changeCinema(edit: CinemaEdit, preview: CinemaPreview): Promise<void> {
    const ok = await this.run(async (): Promise<void> => {
      const next = await this.cinemaPreview(edit)
      if (JSON.stringify(next) !== JSON.stringify(preview)) { throw new Error('场次或位置已更新，请重新确认。') }
      await this.cleanup(edit)
      this.selectedCinema = preview.key
    })
    if (ok) { this.back() }
  }

  async correctLocation(venue: Venue, point: CinemaPoint | null): Promise<void> {
    const ok = await this.run(async (): Promise<void> => {
      const input = await applyLocation(this.store.data, venue, point)
      await this.persist(input, this.keys, undefined, this.syncedAt, true)
      this.changed()
    })
    if (ok) { this.back() }
  }

  ignoreCinema(id?: string): void {
    this.run(async (): Promise<void> => {
      const settings = this.capture()
      settings.ignoredCinemaMerges = id ? (settings.ignoredCinemaMerges ?? []).concat([id]) : undefined
      await this.persist(this.store.data, this.keys, settings)
    })
  }

  pickPoster(title: string): void {
    if (this.busy) { return }
    this.posterTitle = title
    this.push('poster')
  }

  editTitle(names: string[], target: string): void {
    if (this.busy) { return }
    this.titleNames = names
    this.titleTarget = target
    this.push('rename')
  }

  matchMissing(retry: boolean = false): void {
    this.matcher.enqueue(this.store.data, this.keys.tmdb, retry)
  }

  private async cleanup(action: FilmChange): Promise<void> {
    const input = await applyFilmChange(this.store.data, action)
    if (input === this.store.data) { return }
    await this.persist(input, this.keys, undefined, this.syncedAt, true)
    this.changed()
  }

  async choosePoster(title: string, match: PosterMatch | null): Promise<void> {
    const ok = await this.run(async (): Promise<void> => {
      await this.cleanup({ action: 'setPoster', title: title, match: match })
    })
    if (ok) { this.back() }
  }

  async rename(titles: string[], target: string): Promise<void> {
    const ok = await this.run(async (): Promise<void> => {
      await this.cleanup({ action: 'unifyTitles', titles: titles, target: target })
      this.matchMissing()
    })
    if (ok) { this.back() }
  }

  ignoreTitle(id?: string): void {
    this.run(async (): Promise<void> => {
      const settings = this.capture()
      if (id) {
        settings.ignoredTitleFixes = (settings.ignoredTitleFixes ?? []).concat([id])
      } else {
        settings.ignoredTitleFixes = undefined
        settings.ignoredMatchReviews = undefined
      }
      await this.persist(this.store.data, this.keys, settings)
    })
  }

  open(film: Film, subset?: Film[], origin: string = 'wall-'): void {
    if (this.busy || !this.byId.has(film.record.id)) { return }
    this.scoped = subset !== undefined
    this.pages = subset ?? this.library.items
    this.selected = film.record.id
    this.origin = origin
    this.routes.pushPath({ name: 'detail' }, false)
  }

  edit(film?: Film, action: string = '', sharedFile: string = ''): void {
    if (this.busy) { return }
    this.editing = film
    this.initialAction = action
    this.sharedFile = sharedFile
    this.push('editor')
  }

  nextTicket(): void {
    this.waiting = inbox.count
    if (!this.loaded || this.busy || this.disposed) { return }
    if (inbox.failed) {
      inbox.failed = false
      this.problem = '无法读取分享的图片，请重新分享或从相册选择。'
    }
    if (!inbox.count || this.routes.getAllPathName().includes('editor')) { return }
    this.edit(undefined, 'share', inbox.take())
    this.waiting = inbox.count
  }

  readTicket(reader: TicketReader, pixels: image.PixelMap, progress: (s: string) => void): Promise<TicketResult | undefined> {
    return reader.read(pixels, this.host.cacheDir, this.settings, this.keys, this.options.providers,
      this.library.regions, this.store.data, progress)
  }

  async learnAliases(review: TicketReview, saved: Movie): Promise<void> {
    await this.serial(async (): Promise<void> => {
      const settings = this.capture()
      const old = settings.ticketAliases ? JSON.stringify(settings.ticketAliases) : '{}'
      const next = core.learnTicketAliases(old, JSON.stringify(review.recognized), JSON.stringify(saved))
      if (next === old) { return }
      settings.ticketAliases = JSON.parse(next) as TicketNames
      await this.persist(this.store.data, this.keys, settings)
    })
  }

  back(): void {
    if (!this.busy) { this.routes.pop(!this.reduced) }
  }

  async save(draft: Draft, id: string, confirmed: boolean,
    onDuplicate: (existing: Movie) => void, onSaved: (saved: Movie) => void): Promise<void> {
    if (draft.title.trim().length === 0) { return }
    let result: Prepared | undefined
    let saved: Movie | undefined
    const ok = await this.run(async (): Promise<void> => {
      if (id && !this.byId.has(id)) { throw new Error('这场记录已在其他设备删除。请将草稿另存为新场次。') }
      const prepared = await this.store.prepare(draft, id)
      result = prepared
      if (prepared.duplicate && !confirmed) { return }
      const edition = await this.publish(this.seed, { action: 'save', record: prepared.record })
      saved = this.byId.get(edition.changedId)?.record
    })
    if (ok && result) {
      if (result.duplicate && !confirmed) { onDuplicate(result.duplicate) }
      else if (saved) { onSaved(saved) }
    }
  }

  async remove(id: string): Promise<void> {
    const ok = await this.run(async (): Promise<void> => {
      const removed = await this.publish(this.seed, { action: 'delete', id: id })
      this.dismissUndo()
      this.undoable = removed.deletion
    })
    if (ok) {
      this.selected = ''
      if (this.routes.getAllPathName().includes('detail')) { this.back() }
      this.expiry = setTimeout((): void => { this.dismissUndo() }, 6000)
    }
  }

  dismissUndo(): void {
    clearTimeout(this.expiry)
    const id = this.undoable?.record.id
    this.undoable = null
    if (!id) { return }
    this.serial(async (): Promise<void> => {
      // 撤销、导入或同步已恢复同一场时，原图继续跟随记录。
      if (this.byId.has(id)) { return }
      try {
        await savePhoto(this.host.filesDir, id)
        this.photoRevision++
      } catch {
        this.problem = '记录已删除，但未能移除本机票根原图。'
      }
    })
  }

  undo(): void {
    const deleted = this.undoable
    if (deleted === null) { return }
    this.run(async (): Promise<void> => {
      await this.publish(this.seed, { action: 'undo', deletion: deleted })
      this.dismissUndo()
      if (this.routes.size() === 0) { this.anchor = deleted.record.id }
    })
  }

  panel(name: string): void {
    if (this.busy) { return }
    this.notice = ''
    this.push(name)
  }

  private capture(): BackupOptions {
    const options = publicOptions(this.settings)
    options.appearance = themeValues[themeNames.indexOf(this.appearance)] ?? 'system'
    options.homeLayout = this.tickets ? 'tickets' : 'wall'
    return options
  }

  private async writeOptions(options: BackupOptions | undefined, at: number): Promise<void> {
    const prefs = this.prefs
    if (!prefs) { throw new Error('无法打开本机偏好设置。') }
    try {
      if (options) {
        const theme = themeNames[themeValues.indexOf(options.appearance ?? 'system')] ?? themeNames[0]
        prefs.putSync('options', JSON.stringify(publicOptions(options)))
        prefs.putSync('appearance', theme)
        prefs.putSync('tickets', options.homeLayout === 'tickets')
      }
      prefs.putSync('lastSync', at)
      await prefs.flush()
    } catch {
      throw new Error('设置保存失败，请检查可用空间后重试。')
    }
  }

  // 准备新片库后再写安全存储和显示偏好，快照原子替换成功才更新界面。
  private async persist(input: string, keys: Credentials, settings?: BackupOptions,
    at: number = this.syncedAt, rebuild: boolean = false): Promise<void> {
    const day = localDay()
    const edition = rebuild ? await this.store.preview(input, day, this.seed) : undefined
    const old = settings ? this.capture() : undefined
    const updateOptions = !!settings || at !== this.syncedAt
    await this.accounts.save(this.keys, keys)
    try {
      if (updateOptions) { await this.writeOptions(settings, at) }
      await this.store.save(input)
    } catch {
      let restored = true
      if (updateOptions) {
        try { await this.writeOptions(old, this.syncedAt) } catch { restored = false }
      }
      await this.accounts.save(keys, this.keys)
      throw new Error(restored ? '未能保存更改，请检查可用空间后重试。' : '未能还原全部设置，请检查空间并重新核对。')
    }
    this.keys = keys
    this.syncedAt = at
    if (settings) {
      this.settings = settings
      this.tickets = settings.homeLayout === 'tickets'
      const theme = themeNames[themeValues.indexOf(settings.appearance ?? 'system')] ?? themeNames[0]
      if (this.appearance !== theme) {
        this.appearance = theme
        setAppearance(this.host, theme)
      }
    }
    if (edition) { this.show(edition, day, this.seed) }
  }

  async saveMovieKeys(tmdb?: string, omdb?: string): Promise<void> {
    const ok = await this.run(async (): Promise<void> => {
      const next: Credentials = {
        sync: this.keys.sync, vision: this.keys.vision, tmdb: tmdb?.trim() ?? this.keys.tmdb, omdb: omdb?.trim() ?? this.keys.omdb
      }
      const input = await editedKeys(this.store.data, this.keys, next.tmdb, next.omdb)
      const changed = input !== this.store.data
      await this.persist(input, next)
      if (changed) { this.changed() }
      this.matchMissing(true)
    })
    if (ok) { this.back() }
  }

  async saveVision(mode: string, provider: string, base: string, models: Record<string, string>,
    secrets: Record<string, string>): Promise<void> {
    const ok = await this.run(async (): Promise<void> => {
      const settings = this.capture()
      settings.visionProvider = provider
      settings.visionMode = mode
      settings.visionCustomBaseURL = base.trim()
      settings.visionModels = models
      const next: Credentials = { sync: this.keys.sync, tmdb: this.keys.tmdb, omdb: this.keys.omdb, vision: secrets }
      await this.persist(this.store.data, next, settings)
    })
    if (ok) { this.back() }
  }

  async configure(config: DavConfig, now: boolean): Promise<void> {
    const ok = await this.run(async (): Promise<void> => {
      if (!allowedEndpoint(config.url)) { throw new Error('请填写完整的 HTTPS 目录地址，用户名和密码请单独填写。') }
      const result = await applyConfig(this.store.data, this.keys, config)
      if (result.invalidateSync && this.active) { this.active.cancelled = true }
      const next: Credentials = { sync: config, tmdb: this.keys.tmdb, omdb: this.keys.omdb, vision: this.keys.vision }
      await this.persist(result.payload, next, undefined, result.accountChanged ? 0 : this.syncedAt)
      if (!config.autoSync || result.invalidateSync) { clearTimeout(this.autoTimer) }
      if (result.invalidateSync) {
        this.syncedKey = undefined
        this.lastPull = 0
        this.pending = true
      }
      this.syncError = ''
    })
    if (!ok) { return }
    if (now) {
      this.syncNow()
    } else {
      this.back()
      if (config.autoSync) { this.schedule(false) }
    }
  }

  async chooseImport(): Promise<void> {
    this.notice = ''
    try {
      this.preview = await pickDocument(this.host)
      if (this.preview) { this.push('import') }
    } catch (e) {
      const message = (e as Error).message ?? ''
      this.problem = /文件|无法读取|无法识别/.test(message) ? message : '无法打开文件选择器。'
    }
  }

  async importRecords(replace: boolean): Promise<void> {
    const file = this.preview
    if (!file) { return }
    const ok = await this.run(async (): Promise<void> => {
      const result = await applyDocument(this.store.data, file, replace, this.capture(), this.keys)
      const next: Credentials = {
        sync: this.keys.sync, tmdb: result.keys.tmdb ?? this.keys.tmdb,
        omdb: result.keys.omdb ?? this.keys.omdb, vision: this.keys.vision
      }
      await this.persist(result.payload, next, result.options, this.syncedAt, true)
      this.dismissUndo()
      this.notice = result.notice
      this.anchor = this.library.items[0]?.record.id ?? ''
      if (result.changed) { this.changed() }
      this.matchMissing()
    })
    if (ok) { this.back() }
  }

  async exportRecords(mode: string): Promise<void> {
    this.notice = ''
    const prefix = mode === 'backup' ? '影见完整备份' : '观影数据库'
    const name = prefix + '_' + localDay().replace(/\./g, '') + (mode === 'csv' ? '.csv' : '.json')
    let location = ''
    try { location = await chooseLocation(this.host, name) }
    catch { this.problem = '无法选择保存位置。' }
    if (!location) { return }
    await this.run(async (): Promise<void> => {
      await saveDocument(location, mode, this.store.data, this.capture(), this.keys)
      this.notice = '已导出' + prefix + '。'
    })
  }

  onActive(): void {
    if (!this.loaded || !this.keys.sync?.autoSync) { return }
    const now = Date.now()
    if (now - this.lastPull < 60000) { return }
    this.lastPull = now
    this.schedule(true, 0)
  }

  private changed(): void {
    if (!this.keys.sync) { return }
    this.pending = true
    this.schedule(false)
  }

  private schedule(force: boolean, delay: number = 5000): void {
    if (!this.keys.sync?.autoSync || this.disposed) { return }
    clearTimeout(this.autoTimer)
    this.autoTimer = setTimeout((): void => {
      this.autoTimer = -1
      if (!this.keys.sync?.autoSync) { return }
      if (this.syncing) { this.schedule(force) }
      else { this.startSync(force) }
    }, delay)
  }

  syncNow(): void {
    clearTimeout(this.autoTimer)
    this.autoTimer = -1
    this.startSync(true)
  }

  private async startSync(force: boolean): Promise<void> {
    if (this.syncing || this.disposed || !this.keys.sync) { return }
    this.syncing = true
    this.syncError = ''
    const request = new DavRequest()
    this.active = request
    try {
      await this.tail
      const config = this.keys.sync
      if (request.cancelled || !config) { return }
      const input = this.store.data
      if (!force && !await needsPush(input, this.syncedKey)) {
        if (this.store.data === input) { this.pending = false }
        return
      }
      if (request.cancelled) { return }
      const remote = await request.send(config, input)
      await this.serial(async (): Promise<void> => {
        if (request.cancelled) { return }
        const result = await receive(remote, this.store.data, this.keys)
        const next: Credentials = {
          sync: this.keys.sync, vision: this.keys.vision, tmdb: result.tmdb, omdb: result.omdb
        }
        await this.persist(result.payload, next, undefined, Date.now(), true)
        this.matchMissing()
        this.syncedKey = result.serverKey
        this.pending = result.pending
        if (this.pending && this.autoTimer < 0) { this.schedule(false) }
      })
    } catch (error) {
      if (!request.cancelled) {
        const msg = (error as Error).message ?? ''
        this.syncError = /安全存储|未能保存|未能还原|无法合并|无法比较|无法生成/.test(msg) ? msg : syncProblem(msg)
      }
    } finally {
      this.active = undefined
      this.syncing = false
    }
  }

  dispose(): void {
    this.disposed = true
    inbox.changed = undefined
    this.matcher.enqueue('', '')
    if (this.active) { this.active.cancelled = true }
    this.dismissUndo()
    clearTimeout(this.autoTimer)
  }
}
