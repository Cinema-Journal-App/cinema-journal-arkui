import { window } from '@kit.ArkUI'
import { fileIo as fs } from '@kit.CoreFileKit'

// 只装入性能测试包，按一次连续滚动记录相邻重绘帧的 VSYNC 间隔和布局耗时。
class ScrollFrames {
  private active: boolean = false
  private previous: number = 0
  private intervals: number[] = []
  private layouts: number[] = []

  private output: string = ''

  observe(stage: window.Window, directory: string): void {
    this.output = directory + '/scroll.txt'
    const file = fs.openSync(this.output, fs.OpenMode.CREATE | fs.OpenMode.TRUNC | fs.OpenMode.WRITE_ONLY)
    fs.closeSync(file)
    stage.on('frameMetricsMeasured', (frame: window.FrameMetrics): void => {
      if (!this.active) { return }
      if (this.previous > 0) {
        this.intervals.push(Math.round((frame.vsyncTimestamp - this.previous) / 1000))
      }
      this.previous = frame.vsyncTimestamp
      this.layouts.push(Math.round(frame.layoutMeasureDuration / 1000))
    })
  }

  start(): void {
    if (this.active) { return }
    this.active = true
    this.intervals = []
    this.layouts = []
    this.previous = 0
  }

  stop(tickets: boolean): void {
    this.active = false
    const key = tickets ? 'tickets' : 'wall'
    const file = fs.openSync(this.output, fs.OpenMode.APPEND | fs.OpenMode.WRITE_ONLY)
    const result = key + ' dt ' + this.intervals.join(',') + '\n' + key + ' layout ' + this.layouts.join(',') + '\n'
    fs.writeSync(file.fd, result)
    fs.closeSync(file)
  }
}

export const frames: ScrollFrames = new ScrollFrames()
