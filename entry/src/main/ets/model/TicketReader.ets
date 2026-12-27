import { taskpool, util } from '@kit.ArkTS'
import { image } from '@kit.ImageKit'
import { core } from './Core'
import { allowedEndpoint, BackupOptions, Credentials, FilmProvider, ReaderConfig } from './Accounts'
import { Movie, localDay } from './Library'
import { RemoteTransport } from './RemoteTransport'
import { fitTicket } from './TicketPhotos'
import { TicketBox, TicketReading, findCodes, coverCodes, readLines } from './TicketRecognition'

interface ParsedOCR {
  fullText: string
  draft: Object
}

interface ReadTicketRequest {
  action: string
  config: ReaderConfig
  jpegBase64: string
  ocrText: string
  today: string
}

interface TicketRecords {
  records: Movie[]
}

interface CinemaAdvice {
  kind: string
  name: string
}

interface Completion {
  original: Movie
  fields: Record<string, string>
}

export interface TicketReview {
  source: string
  recognized: Object
  fields: Record<string, string>
  doubtful: string[]
  cinemaNote: CinemaAdvice | null
  rememberedSpecial: boolean
  completion: Completion | null
  rewatch: number
}

export interface TicketResult {
  review: TicketReview
  engine: string
  notice: string
}

@Concurrent
function resolve(local: string, cloud: string, payload: string, aliases: string): TicketReview {
  const records = (JSON.parse(payload) as TicketRecords).records
  return JSON.parse(core.resolveTicketDraft(local, cloud, JSON.stringify(records), aliases)) as TicketReview
}

function problem(reason: string): string {
  if (reason.includes('InvalidAPIKey') || reason.includes('HTTP 403')) { return '识票 Key 无效，请检查识别设置' }
  if (reason.includes('ModelNotFound')) { return '模型不可用，请检查识别设置' }
  if (reason.includes('HTTP 429')) { return '云端请求过于频繁' }
  if (reason.includes('NoResult') || reason.includes('Unparsable')) { return '云端没有读出这张票' }
  return '云端未能完成识别，请检查网络后重试'
}

async function uploadJPEG(pixels: image.PixelMap): Promise<string> {
  await fitTicket(pixels, 1600)
  const packer = image.createImagePacker()
  try {
    const jpeg = await packer.packToData(pixels, { format: 'image/jpeg', quality: 92, needsPackProperties: false })
    return await new util.Base64Helper().encodeToString(new Uint8Array(jpeg))
  } catch {
    throw new Error('无法压缩上传图片')
  } finally { await packer.release() }
}

export class TicketReader {
  cancelled: boolean = false
  private remote?: RemoteTransport

  cancel(): void {
    this.cancelled = true
    this.remote?.close()
    this.remote = undefined
  }

  private async request(input: ReadTicketRequest): Promise<string> {
    const client = new RemoteTransport()
    this.remote = client
    try {
      return await core.serviceRequest(JSON.stringify(input), (s: string): Promise<string> => {
        if (this.cancelled) { return Promise.reject(new Error('已取消识别')) }
        return client.send(s)
      })
    } finally {
      this.remote?.close()
      this.remote = undefined
    }
  }

  async read(original: image.PixelMap, cache: string, preferences: BackupOptions, keys: Credentials,
    providers: FilmProvider[], regions: string[], payload: string, progress: (s: string) => void): Promise<TicketResult | undefined> {
    const cloud = preferences.visionMode === 'cloud'
    const service = providers.find((p: FilmProvider): boolean => p.id === (preferences.visionProvider ?? 'deepseek'))
    const key = keys.vision[service?.id ?? '']?.trim() ?? ''
    const model = preferences.visionModels?.[service?.id ?? '']?.trim() || service?.defaultModel || ''
    const today = localDay()
    let notice = ''
    if (cloud) {
      if (!service) { notice = '请选择识票服务商' }
      else if (service.isCustom && !allowedEndpoint(preferences.visionCustomBaseURL ?? '')) { notice = '请检查自定义接口地址' }
      else if (!key) { notice = '请填写 ' + service.shortName + ' 的 API Key' }
      else if (!model) { notice = '请填写模型名称' }
    }

    progress('正在读取票面文字…')
    let reading: TicketReading = { aligned: [], original: [] }
    let boxes: TicketBox[] = []
    let jpeg: string = ''
    let localFailed: boolean = false
    let pixels: image.PixelMap | undefined
    try {
      pixels = await original.clone()
      try {
        boxes = await findCodes(pixels, cache)
        await coverCodes(pixels, boxes, false)
      } catch {
        if (cloud && !notice) { notice = '票码遮盖失败，图片未上传' }
      }
      if (this.cancelled) { return undefined }
      try { reading = await readLines(pixels) } catch { localFailed = true }
      if (this.cancelled) { return undefined }
      if (cloud && !notice) {
        try {
          await coverCodes(pixels, boxes, true)
          jpeg = await uploadJPEG(pixels)
        } catch { notice = '图片处理失败，图片未上传' }
      }
    } catch {
      throw new Error('图片处理失败，请换一张或手动填写。')
    } finally { await pixels?.release() }

    if (this.cancelled) { return undefined }
    // 识票相对首行计算片名位置。码框和图片仍用原始像素坐标。
    const lines = reading.aligned
    if (lines.length) {
      const top = Math.min(...lines.map((line: TicketBox): number => line.y))
      for (const line of lines) { line.y -= top }
    }
    const input = reading.original.length ? JSON.stringify(reading) : JSON.stringify(lines)
    const local = JSON.parse(core.parseTicketOcr(input, JSON.stringify(regions), today)) as ParsedOCR
    let response: string = 'null'
    if (jpeg && service) {
      progress('正在使用 ' + model + ' 识别…')
      const config: ReaderConfig = {
        provider: service.id, model: model, apiKey: key,
        baseURL: service.isCustom ? preferences.visionCustomBaseURL?.trim() : undefined
      }
      try {
        response = await this.request({ action: 'readTicket', config: config, today: today, ocrText: local.fullText, jpegBase64: jpeg })
      } catch (error) { notice = problem((error as Error).message ?? '') }
    }
    if (this.cancelled) { return undefined }
    let review: TicketReview
    try {
      review = await taskpool.execute(resolve, JSON.stringify(local.draft), response, payload,
        preferences.ticketAliases ? JSON.stringify(preferences.ticketAliases) : '{}') as TicketReview
    } catch { throw new Error('未能核对票面内容，请重新识别。') }
    if (review.source === 'local') {
      if (cloud && !notice) { notice = '云端没有读出这张票' }
      if (localFailed) { notice += (notice ? '。' : '') + '本机文字识别暂不可用' }
    }
    const engine = review.source === 'cloud' ? service?.shortName + ' · ' + model : '本机规则'
    return { review: review, engine: engine, notice: notice }
  }
}
