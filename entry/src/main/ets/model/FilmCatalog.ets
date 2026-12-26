import { taskpool } from '@kit.ArkTS'
import { fileIo, fileUri } from '@kit.CoreFileKit'
import { core } from './Core'
import { PosterMatch } from './Library'
import { downloadCover, FilmRequest, requestFilm } from './FilmNetwork'

export interface Candidate {
  match: PosterMatch
  originalTitle: string
  overview: string
}

export interface FilmRating {
  source: string
  value: string
  detail: string
}

export interface FilmCard {
  facts: string
  countries: string[]
  directors: string
  cast: string
  originalTitle: string
  tagline: string
  overview: string
  ratings: FilmRating[]
  douban: string
  imdb: string | null
  tmdb: string | null
}

export interface DetailsState {
  card: FilmCard
  loaded: boolean
  refreshing: boolean
  error: string
}

interface PosterJob {
  key: string
  title: string
  year: number
}

interface BestPoster {
  best: PosterMatch | null
}

interface IdFields {
  imdbID: string | null
}

interface FilmDetails {
  info: IdFields
}

interface CachedFilm {
  time: number
  json: string
}

export function filmProblem(message: string, service: string): string {
  if (message.includes('InvalidAPIKey')) { return service + ' Key 无效，请到设置中检查。' }
  if (message.includes('LimitReached')) { return service + ' 今日额度已用完，请稍后重试。' }
  return service + ' 暂时无法连接，请检查网络后重试。'
}

@Concurrent
function missingPosters(input: string): PosterJob[] {
  return JSON.parse(core.postersToMatch(input)) as PosterJob[]
}

@ObservedV2
export class PosterMatcher {
  @Trace invalid: boolean = false
  private key: string = ''
  private pending: string = ''
  private running: boolean = false
  private commit: (key: string, matches: Record<string, PosterMatch | null>) => Promise<void>

  constructor(commit: (key: string, matches: Record<string, PosterMatch | null>) => Promise<void>) {
    this.commit = commit
  }

  enqueue(input: string, key: string, retry: boolean = false): void {
    if (this.key !== key || retry) {
      this.invalid = false
      this.key = key
      this.pending = ''
    }
    if (this.invalid || !key) { return }
    this.pending = input
    if (!this.running) { this.runQueue() }
  }

  private async search(job: PosterJob, key: string): Promise<BestPoster | undefined> {
    try {
      const response = await requestFilm({ action: 'search', key: key, title: job.title, year: job.year })
      return JSON.parse(response) as BestPoster
    } catch (error) {
      if (this.key === key && (error as Error).message?.includes('InvalidAPIKey')) { this.invalid = true }
      return undefined
    }
  }

  private async runQueue(): Promise<void> {
    this.running = true
    try {
      while (this.pending && !this.invalid) {
        const key = this.key
        const raw = this.pending
        this.pending = ''
        const queue = await taskpool.execute(missingPosters, raw) as PosterJob[]
        let patch: Record<string, PosterMatch | null> = {}
        let lastWrite = Date.now()
        for (let start = 0; start < queue.length && !this.invalid && !this.pending && this.key === key; start += 3) {
          const jobs = queue.slice(start, start + 3)
          const results = await Promise.all(jobs.map((job: PosterJob): Promise<BestPoster | undefined> => this.search(job, key)))
          if (this.key !== key) { break }
          results.forEach((result: BestPoster | undefined, index: number): void => {
            if (result) { patch[jobs[index].key] = result.best }
          })
          if (Object.keys(patch).length && Date.now() - lastWrite >= 700) {
            await this.commit(key, patch)
            patch = {}
            lastWrite = Date.now()
          }
        }
        if (this.key === key && Object.keys(patch).length) { await this.commit(key, patch) }
      }
    } catch {
      console.warn('海报自动匹配未完成')
    } finally {
      this.running = false
    }
  }
}

async function cache(path: string, data: string | ArrayBuffer): Promise<void> {
  try {
    const dir = path.slice(0, path.lastIndexOf('/'))
    if (!await fileIo.access(dir)) {
      // 同一批海报可能同时首次写入该尺寸目录。
      try { await fileIo.mkdir(dir, true) } catch {
        if (!await fileIo.access(dir)) { throw new Error('无法创建缓存目录') }
      }
    }
    const tmp = path + '.tmp'
    const file = await fileIo.open(tmp, fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC | fileIo.OpenMode.WRITE_ONLY)
    try {
      const n = await fileIo.write(file.fd, data)
      if (typeof data !== 'string' && n !== data.byteLength) { throw new Error('WriteFailed') }
    } finally {
      await fileIo.close(file)
    }
    await fileIo.rename(tmp, path)
  } catch {
    throw new Error('未能写入影片缓存')
  }
}

async function cachedInfo(path: string): Promise<CachedFilm | undefined> {
  try {
    const result = JSON.parse(await fileIo.readText(path)) as CachedFilm
    JSON.parse(result.json)
    return result
  } catch {
    return undefined
  }
}

function stale(cached: CachedFilm | undefined, days: number): boolean {
  return !cached || Date.now() - cached.time > days * 86400000
}

function imdbId(details?: CachedFilm): string {
  return details ? (JSON.parse(details.json) as FilmDetails).info.imdbID ?? '' : ''
}

export class FilmCatalog {
  private directory: string
  private inFlight: Map<string, Promise<CachedFilm>> = new Map<string, Promise<CachedFilm>>()

  constructor(cacheDir: string) { this.directory = cacheDir + '/FilmInfo/' }

  private async fetch(path: string, req: FilmRequest): Promise<CachedFilm> {
    const cached: CachedFilm = { time: Date.now(), json: await requestFilm(req) }
    try {
      await cache(path, JSON.stringify(cached))
    } catch {
      console.warn('影片资料仅供本次查看')
    }
    return cached
  }

  private async request(path: string, req: FilmRequest): Promise<CachedFilm> {
    const token = path + '\n' + req.key
    const current = this.inFlight.get(token)
    if (current) { return current }
    const response = this.fetch(path, req)
    this.inFlight.set(token, response)
    try { return await response } finally { this.inFlight.delete(token) }
  }

  async details(title: string, id: number, tmdb: string, omdb: string, show: (state: DetailsState) => void): Promise<void> {
    const file = this.directory + 'tmdb-' + id + '.json'
    let info = id > 0 ? await cachedInfo(file) : undefined
    let imdb = imdbId(info)
    let extra = imdb ? await cachedInfo(this.directory + 'omdb-' + imdb + '.json') : undefined
    let error = ''
    const publish = (loading: boolean): void => {
      const card = JSON.parse(core.filmCard(title, id, info?.json ?? 'null', extra?.json ?? 'null')) as FilmCard
      show({ card: card, loaded: !!info, refreshing: loading, error: error })
    }
    if (id > 0 && tmdb && stale(info, 14)) {
      publish(true)
      try {
        info = await this.request(file, { action: 'details', key: tmdb, id: id })
        const updated = imdbId(info)
        if (imdb !== updated) {
          imdb = updated
          extra = imdb ? await cachedInfo(this.directory + 'omdb-' + imdb + '.json') : undefined
        }
      } catch (e) {
        error = filmProblem((e as Error).message ?? '', 'TMDB')
      }
    }
    if (imdb && omdb && stale(extra, 3)) {
      publish(true)
      try {
        extra = await this.request(this.directory + 'omdb-' + imdb + '.json', {
          action: 'ratings', key: omdb, imdbId: imdb
        })
      } catch (e) {
        if (!error) { error = filmProblem((e as Error).message ?? '', 'OMDb') }
      }
    }
    publish(false)
  }
}

const uriCache = new Map<string, string>()
const images = new Map<string, Promise<string>>()
const waiting: Array<() => void> = []
let downloads = 0

export function cachedCoverUri(cacheDir: string, path: string, pixels: number): string {
  if (!path || !path.startsWith('/') || path.slice(1).includes('/')) { return '' }
  const sizes: number[] = [pixels, 342, 500, 154]
  const seen = new Set<number>()
  const base = cacheDir + '/Posters/'
  for (const size of sizes) {
    if (seen.has(size)) { continue }
    seen.add(size)
    const key = size + ':' + path
    const hit = uriCache.get(key)
    if (hit) { return hit }
    const local = base + 'w' + size + path
    try {
      if (fileIo.accessSync(local)) {
        const uri = fileUri.getUriFromPath(local)
        uriCache.set(key, uri)
        if (size >= pixels) { uriCache.set(pixels + ':' + path, uri) }
        return uri
      }
    } catch {
      // 未缓存或暂不可读时继续检查其他尺寸。
    }
  }
  return ''
}

async function fetchImage(path: string, name: string): Promise<string> {
  if (downloads >= 4) { await new Promise<void>((ready: () => void): void => { waiting.push(ready) }) }
  downloads++
  try {
    const bytes = await downloadCover('https://image.tmdb.org/t/p/' + name)
    await cache(path, bytes)
    return fileUri.getUriFromPath(path)
  } finally {
    downloads--
    waiting.shift()?.()
  }
}

export async function coverImage(cacheDir: string, path: string, pixels: number, show: (src: string) => void): Promise<void> {
  if (!path.startsWith('/') || path.slice(1).includes('/')) { return }
  const ready = uriCache.get(pixels + ':' + path)
  if (ready) { show(ready); return }
  const base = cacheDir + '/Posters/'
  const name = 'w' + pixels + path
  const file = base + name
  try {
    const sizes = new Set<number>([pixels, 342, 500, 154])
    for (const size of sizes) {
      const local = base + 'w' + size + path
      if (await fileIo.access(local)) {
        const uri = fileUri.getUriFromPath(local)
        uriCache.set(size + ':' + path, uri)
        if (size >= pixels) { uriCache.set(pixels + ':' + path, uri) }
        show(uri)
        if (size >= pixels) { return }
        break
      }
    }
    let current = images.get(file)
    if (!current) {
      current = fetchImage(file, name)
      images.set(file, current)
      try {
        const uri = await current
        uriCache.set(pixels + ':' + path, uri)
        show(uri)
      } finally { images.delete(file) }
    } else {
      const uri = await current
      uriCache.set(pixels + ':' + path, uri)
      show(uri)
    }
  } catch {
    // 保留小图或文字封面。
  }
}
