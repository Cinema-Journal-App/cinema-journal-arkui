import { common, Want } from '@kit.AbilityKit'
import { taskpool } from '@kit.ArkTS'
import { window } from '@kit.ArkUI'
import { fileIo as fs } from '@kit.CoreFileKit'
import { hidebug, hilog } from '@kit.PerformanceAnalysisKit'

@Concurrent
function samplePss(): number {
  return Number(hidebug.getPss())
}

interface Sample {
  tag: string
  stage: string
  hits: number
  firstFrameMs: number
  elapsedMs: number
  peakPssKiB: number
  frames: number
  intervals: number
  within16667us: number
  overBudgetFrames: number
  slowFrames: number
  maxIntervalMs: number
  vsyncP95Ms: number
  layoutP95Ms: number
  maxLayoutMs: number
}

function maxOf(values: number[]): number {
  let top = 0
  for (const v of values) {
    if (v > top) { top = v }
  }
  return top
}

function percentile(values: number[]): number {
  values.sort((left: number, right: number): number => left - right)
  return (values[Math.ceil(values.length * 0.95) - 1] ?? 0) / 1000
}

// 仅装入测量包。每段记录一次汇总，帧回调中不读文件。
class Benchmark {
  private phase: string = ''
  private startTime: number = 0
  private firstFrame: boolean = false
  private previous: number = 0
  private intervals: number[] = []
  private layouts: number[] = []
  private peak: number = 0
  private sampling: boolean = false
  private clock: number = 0
  private tag: string = ''
  private firstFrameMs: number = -1
  query: number = 0

  setup(host: common.UIAbilityContext, want: Want): void {
    this.tag = String(want.parameters?.['stamp'] ?? '')
    const count = Number(want.parameters?.['seed'] ?? 0)
    if (count === 1000 || count === 5000) {
      const bytes = host.resourceManager.getRawFileContentSync(count + '.json')
      const file = fs.openSync(host.filesDir + '/snapshot.json', fs.OpenMode.CREATE | fs.OpenMode.TRUNC | fs.OpenMode.WRITE_ONLY)
      fs.writeSync(file.fd, bytes.buffer)
      fs.closeSync(file)
    }
  }

  observe(stage: window.Window): void {
    this.start('cold')
    stage.on('frameMetricsMeasured', (frame: window.FrameMetrics): void => {
      if (this.phase === '') { return }
      if (this.firstFrameMs < 0) { this.firstFrameMs = Date.now() - this.startTime }
      if (this.previous > 0) {
        this.intervals.push(Math.round((frame.vsyncTimestamp - this.previous) / 1000))
      }
      this.previous = frame.vsyncTimestamp
      this.layouts.push(Math.round(frame.layoutMeasureDuration / 1000))
      if (this.firstFrame) { this.finish() }
    })
  }

  isActive(name: string): boolean {
    return this.phase === name
  }

  ready(expected: string = ''): void {
    if (this.phase !== '' && (expected === '' || this.phase === expected)) { this.firstFrame = true }
  }

  private async memory(): Promise<void> {
    if (this.sampling) { return }
    this.sampling = true
    const stage = this.startTime
    const value = await taskpool.execute(samplePss) as number
    if (this.phase !== '' && stage === this.startTime) { this.peak = Math.max(this.peak, value) }
    this.sampling = false
  }

  // 开新段时丢弃未完成的旧段（如被连续快拨或手势中途打断的段），不发出半段样本，保证样本名与实际完成动作一一对应。
  start(name: string): void {
    if (this.phase !== '') {
      clearInterval(this.clock)
      this.phase = ''
      this.firstFrame = false
    }
    this.phase = name
    this.firstFrame = false
    this.startTime = Date.now()
    this.intervals = []
    this.layouts = []
    this.previous = 0
    this.peak = 0
    this.firstFrameMs = -1
    this.memory()
    this.clock = setInterval((): void => { this.memory() }, 100)
  }

  finish(expectedOrHits: string | number = ''): void {
    const expected = typeof expectedOrHits === 'string' ? expectedOrHits : ''
    if (this.phase === '' || (expected !== '' && this.phase !== expected)) { return }
    clearInterval(this.clock)
    const end = Date.now()
    const report: Sample = {
      tag: this.tag, stage: this.phase, hits: typeof expectedOrHits === 'number' ? expectedOrHits : 0,
      firstFrameMs: this.firstFrameMs < 0 ? end - this.startTime : this.firstFrameMs,
      elapsedMs: end - (this.phase === 'cold' ? Number(this.tag) : this.startTime),
      peakPssKiB: this.peak, frames: this.layouts.length, intervals: this.intervals.length,
      within16667us: this.intervals.filter((us: number): boolean => us <= 16667).length,
      overBudgetFrames: this.intervals.filter((us: number): boolean => us > 16667).length,
      slowFrames: this.intervals.filter((us: number): boolean => us > 32000).length,
      maxIntervalMs: maxOf(this.intervals) / 1000,
      vsyncP95Ms: percentile(this.intervals), layoutP95Ms: percentile(this.layouts),
      maxLayoutMs: maxOf(this.layouts) / 1000
    }
    this.phase = ''
    this.firstFrame = false
    this.firstFrameMs = -1
    try {
      report.peakPssKiB = Math.max(report.peakPssKiB, Number(hidebug.getPss()))
    } catch (e) {}
    // 同步立即写出日志，保证 Python 轮询到样本的时刻与阶段完成严格对齐，不存在异步 PSS 排队延迟。
    hilog.warn(0, 'YJBench', 'sample %{public}s', JSON.stringify(report))
  }
}

export const bench = new Benchmark()
