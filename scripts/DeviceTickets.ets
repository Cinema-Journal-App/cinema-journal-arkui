import { fileIo } from '@kit.CoreFileKit'

// 与 TicketRecognition.ets 在测试包中合编。模拟器没有 Core Vision，只替换两次文字检测的结果。
async function ticketLines(name: string): Promise<textRecognition.TextRecognitionResult> {
  const path = '/data/storage/el2/base/haps/entry/cache/' + name + '.json'
  return JSON.parse(await fileIo.readText(path)) as textRecognition.TextRecognitionResult
}

export async function findCodes(pixels: image.PixelMap, cache: string): Promise<TicketBox[]> {
  let failure: string = ''
  try { failure = await fileIo.readText(cache + '/failure') } catch {}
  if (failure === 'detect') { throw new Error('测试检测失败') }
  if (failure === 'bounds') { return [{ x: 0, y: 0, width: 0, height: 10 }] }
  return scanCodes(pixels, cache)
}
