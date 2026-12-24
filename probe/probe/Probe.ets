import { common, Want } from '@kit.AbilityKit'
import { BusinessError } from '@kit.BasicServicesKit'
import { textRecognition } from '@kit.CoreVisionKit'
import { systemShare } from '@kit.ShareKit'
import { detectBarcode, scanBarcode, scanCore } from '@kit.ScanKit'
import { site } from '@kit.MapKit'
import { image } from '@kit.ImageKit'
import { fileIo } from '@kit.CoreFileKit'
import { example } from './TicketFile'
import * as core from 'libyingjian_ohos.so'

interface Box {
  x: number
  y: number
  width: number
  height: number
  text?: string
}

interface Parsed {
  fullText: string
}

function bounds(x: number[], y: number[]): Box {
  const left = Math.min(...x)
  const top = Math.min(...y)
  return { x: left, y: top, width: Math.max(...x) - left, height: Math.max(...y) - top }
}

function describe(error: BusinessError): string {
  return String(error.code) + '  ' + error.message
}

async function locateCodes(uri: string): Promise<Box[]> {
  const codes = await detectBarcode.decode({uri: uri}, {scanTypes: [scanCore.ScanType.ALL], enableMultiMode: true})
  const boxes: Box[] = []
  for (const code of codes) {
    const r = code.scanCodeRect
    if (r) {
      boxes.push({ x: r.left, y: r.top, width: r.right - r.left, height: r.bottom - r.top })
    } else if (code.cornerPoints && code.cornerPoints.length > 0) {
      boxes.push(bounds(code.cornerPoints.map((p: scanBarcode.Point): number => p.x),
        code.cornerPoints.map((p: scanBarcode.Point): number => p.y)))
    }
  }
  return boxes
}

async function maskedImage(uri: string, boxes: Box[]): Promise<image.PixelMap> {
  const fd = await fileIo.open(uri, fileIo.OpenMode.READ_ONLY)
  const source = image.createImageSource(fd.fd)
  try {
    const pixels = await source.createPixelMap({ editable: true, desiredPixelFormat: image.PixelMapFormat.RGBA_8888 })
    const info = await pixels.getImageInfo()
    for (const box of boxes) {
      const margin = Math.ceil(Math.max(box.width, box.height) * 0.08)
      const left = Math.max(0, box.x - margin)
      const top = Math.max(0, box.y - margin)
      const w = Math.min(info.size.width, box.x + box.width + margin) - left
      const h = Math.min(info.size.height, box.y + box.height + margin) - top
      if (w < 1 || h < 1) { continue }
      const blank = new Uint8Array(w * h * 4)
      blank.fill(255)
      await pixels.writePixels({ pixels: blank.buffer, offset: 0, stride: w * 4,
        region: { size: { width: w, height: h }, x: left, y: top } })
    }
    return pixels
  } finally {
    await source.release()
    await fileIo.close(fd)
  }
}

async function readLines(uri: string, boxes: Box[]): Promise<string> {
  const pixels = await maskedImage(uri, boxes)
  let ready = false
  try {
    ready = await textRecognition.init()
    if (!ready) { return '文字识别服务未就绪' }
    const result = await textRecognition.recognizeText({ pixelMap: pixels })
    const lines: Box[] = []
    for (const block of result.blocks) {
      for (const line of block.lines) {
        const box = bounds(line.cornerPoints.map((p: textRecognition.PixelPoint): number => p.x),
          line.cornerPoints.map((p: textRecognition.PixelPoint): number => p.y))
        box.text = line.value
        lines.push(box)
      }
    }
    const parsed = JSON.parse(core.parseTicketOcr(JSON.stringify(lines), '[]', '2026.12.22')) as Parsed
    return lines.length + ' 行\n' + parsed.fullText
  } finally {
    await pixels.release()
    if (ready) { await textRecognition.release() }
  }
}

@ObservedV2
export class ProbeModel {
  @Trace inputLabel: string = '等待样票'
  @Trace barcodes: string = '尚未识码'
  @Trace ocr: string = '尚未识字'
  @Trace maps: string = '尚未查询'
  @Trace working: boolean = false

  async share(want: Want, via: string): Promise<void> {
    try {
      const data = await systemShare.getSharedData(want)
      const uri = data.getRecords()[0]?.uri
      if (!uri) { this.inputLabel = '没有收到图片'; return }
      this.inputLabel = '系统分享 · ' + via
      await this.process(uri)
    } catch (err) { this.inputLabel = describe(err as BusinessError) }
  }

  async sample(host: common.UIAbilityContext): Promise<void> {
    this.inputLabel = '本机样票'
    try {
      await this.process(await example(host))
    } catch (err) { this.inputLabel = describe(err as BusinessError) }
  }

  private async process(uri: string): Promise<void> {
    if (this.working) { return }
    this.working = true
    this.barcodes = '正在识码'
    this.ocr = '等待读取'
    let boxes: Box[] = []
    try {
      boxes = await locateCodes(uri)
      this.barcodes = boxes.length + ' 个码框\n' + JSON.stringify(boxes)
    } catch (err) {
      this.barcodes = describe(err as BusinessError)
    }
    try {
      this.ocr = await readLines(uri, boxes)
    } catch (err) {
      this.ocr = describe(err as BusinessError)
    } finally {
      this.working = false
    }
  }

  async search(host: common.UIAbilityContext): Promise<void> {
    this.maps = '查询中'
    try {
      const result = await site.searchByText(host, {
        query: '中国电影资料馆', location: { latitude: 39.953, longitude: 116.37 }, radius: 5000, language: 'zh'
      })
      this.maps = '北京 · ' + result.totalCount + ' 个候选'
    } catch (err) { this.maps = describe(err as BusinessError) }
  }
}

export const probe: ProbeModel = new ProbeModel()
