import { taskpool } from '@kit.ArkTS'
import { fileIo } from '@kit.CoreFileKit'
import { core } from './Core'
import { PosterMatch } from './Library'

export interface SearchFilter {
  query: string
  year?: number
  region?: string
  formatCategory?: string
  cinema?: string
  onlyWithPhoto?: boolean
  photoIDs?: string[]
  sort: string
}

export interface CinemaHit {
  name: string
  region: string
  visits: number
  id: string
}

export interface SearchResults {
  ids: string[]
  cinemas: CinemaHit[]
}

export interface TitleSummary {
  title: string
  count: number
  id: string
}

export interface TitleFix {
  id: string
  reason: string
  titles: string[]
  suggested: string
}

export interface TitleReview {
  id: string
  title: string
  match: PosterMatch
}

export interface TitleDesk {
  titles: TitleSummary[]
  fixes: TitleFix[]
  reviews: TitleReview[]
}

export interface TitleChange {
  target: string
  affected: number
  existing: number
  total: number
}

export interface FilmChange {
  action: string
  titles?: string[]
  target?: string
  title?: string
  match?: PosterMatch | null
  matches?: Record<string, PosterMatch | null>
}

export async function photoIDs(directory: string): Promise<string[]> {
  try {
    const names = await fileIo.listFile(directory + '/TicketPhotos')
    return names.filter((s: string): boolean => s.endsWith('.jpg')).map((s: string): string => decodeURIComponent(s.slice(0, -4)))
  } catch {
    return []
  }
}

@Concurrent
function search(input: string, filter: string): SearchResults {
  return JSON.parse(core.searchLibrary(input, filter)) as SearchResults
}

@Concurrent
function report(input: string, query: string): TitleDesk {
  return JSON.parse(core.titleDesk(input, query)) as TitleDesk
}

@Concurrent
function preview(input: string, titles: string, target: string): TitleChange {
  return JSON.parse(core.previewTitleChange(input, titles, target)) as TitleChange
}

@Concurrent
function apply(input: string, change: string): string {
  return core.applyCleanup(input, change, Date.now())
}

export async function searchRecords(input: string, filter: SearchFilter): Promise<SearchResults> {
  try {
    return await taskpool.execute(search, input, JSON.stringify(filter)) as SearchResults
  } catch {
    throw new Error('搜索未完成，请稍后重试。')
  }
}

export async function titleReport(input: string, query: string): Promise<TitleDesk> {
  try {
    return await taskpool.execute(report, input, query) as TitleDesk
  } catch {
    throw new Error('无法读取片名建议，请稍后重试。')
  }
}

export async function previewTitles(input: string, names: string[], target: string): Promise<TitleChange> {
  try {
    return await taskpool.execute(preview, input, JSON.stringify(names), target) as TitleChange
  } catch {
    throw new Error('无法统计改名场次，请稍后重试。')
  }
}

export async function applyFilmChange(input: string, change: FilmChange): Promise<string> {
  try {
    return await taskpool.execute(apply, input, JSON.stringify(change)) as string
  } catch {
    throw new Error('未能更新海报或片名，请稍后重试。')
  }
}
