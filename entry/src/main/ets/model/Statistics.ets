import { taskpool } from '@kit.ArkTS'
import { Film, Library, Movie, RecordOptions } from './Library'
import { core } from './Core'

export interface Spend {
  currency: string
  total: number
  count: number
  average: number
}

export interface TrendPoint {
  month?: number
  year?: number
  count: number
  cnySpend: number
}

export interface FormatPart {
  category: string
  count: number
  share: number
  colorHex: number
}

export interface CinemaRank {
  name: string
  chain: string
  region: string
  count: number
  logo?: string
}

export interface Rewatch {
  title: string
  count: number
  recordIDs: string[]
}

export interface Comparison {
  previousYear: number
  maxMonth: number
  count: number
  previousCount: number
  cnySpend: number
  previousCNYSpend: number
  countDelta: number
  countPercent: number | null
  spendDelta: number
  spendPercent: number | null
}

export interface PeakDay {
  month: number
  day: number
  count: number
}

export interface FilmStatistics {
  selectedYear: number | null
  totalScreenings: number
  uniqueFilms: number
  uniqueCinemas: number
  uniqueRegions: number
  spending: Spend[]
  yearlyTrend: TrendPoint[]
  monthlyTrend: TrendPoint[]
  formats: FormatPart[]
  topCinemas: CinemaRank[]
  rewatched: Rewatch[]
  yoy: Comparison | null
  dayCounts: Record<string, number>
  activeDays: number
  busiestDay: PeakDay | null
}

interface StatsInput { records: Movie[] }

@Concurrent
function computeReport(input: string, year: number): FilmStatistics {
  const records = (JSON.parse(input) as StatsInput).records
  const report = JSON.parse(core.computeStats(JSON.stringify(records), year > 0 ? year : null)) as FilmStatistics
  if (report.yoy && !report.yoy.previousCount && !report.yoy.previousCNYSpend) { report.yoy = null }
  return report
}

export async function statistics(input: string, library: Library, year: number): Promise<FilmStatistics> {
  let result: FilmStatistics
  try {
    result = await taskpool.execute(computeReport, input, year) as FilmStatistics
  } catch {
    throw new Error('无法读取观影统计')
  }
  // 一次遍历建立首个匹配影院的品牌索引，避免榜单逐项线性扫描片库。
  const firstLogo = new Map<string, string | undefined>()
  for (const film of library.items) {
    const key = film.record.cinema + '\n' + film.record.region.trim()
    if (!firstLogo.has(key)) { firstLogo.set(key, film.print.chainLogo ?? undefined) }
  }
  result.topCinemas.forEach((rank: CinemaRank): void => {
    rank.logo = firstLogo.get(rank.name + '\n' + rank.region)
  })
  return result
}

export function amount(item: Spend, options: RecordOptions, average: boolean = false): string {
  const label = options.currencyNames[options.currencies.indexOf(item.currency)]?.split(' ')[1] ?? item.currency + ' '
  const n = average ? Math.round(item.average * 10) / 10 : item.total
  if (Math.abs(n - Math.round(n)) < 0.0000001) { return label + Math.round(n) }
  return label + n.toFixed(average ? 1 : 2)
}

export function changeLabel(n: number, percent: number | null, unit: string = ''): string {
  if (!n) { return '持平' }
  return (n > 0 ? '↑' : '↓') + unit + Math.abs(n) +
    (percent === null ? '' : ' (' + (percent > 0 ? '+' : '') + percent + '%)')
}

export function period(y: Comparison): string {
  return '较 ' + y.previousYear + ' 年同期（1–' + y.maxMonth + ' 月）'
}

export function heat(n: number): number {
  return n === 0 ? 0 : n === 1 ? .42 : n === 2 ? .72 : 1
}

export function daysInMonth(year: number, month: number): number {
  return new Date(year, month, 0).getDate()
}

export function rgb(code: number): string { return '#' + (code & 0xffffff).toString(16).padStart(6, '0') }
